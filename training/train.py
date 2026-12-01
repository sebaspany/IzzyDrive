#!/usr/bin/env python3
"""Fine-tune a MobileNetV3-Small head on prepared face crops and export to Core ML.

Reads <data>/labels.csv produced by data-prep/prepare_dataset.py, trains a
3-class classifier (alert / low_vigilant / drowsy) on CPU or GPU, saves the
best checkpoint (by validation accuracy) to models/best.pt and converts it to
models/IzzyDrive.mlmodel (a Core ML neural-network model).
"""

from __future__ import annotations

import argparse
import copy
import random
import shutil
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import torch
from PIL import Image
from sklearn.metrics import classification_report, confusion_matrix
from sklearn.model_selection import GroupShuffleSplit
from sklearn.utils.class_weight import compute_class_weight
from torch import nn
from torch.utils.data import DataLoader, Dataset
from torchvision import transforms
from torchvision.models import MobileNet_V3_Small_Weights, mobilenet_v3_small
from tqdm import tqdm

CLASSES = ("alert", "low_vigilant", "drowsy")
IMAGENET_MEAN = (0.485, 0.456, 0.406)
IMAGENET_STD = (0.229, 0.224, 0.225)

REPO_ROOT = Path(__file__).resolve().parent.parent


class FaceFrameDataset(Dataset):
    def __init__(self, frame: pd.DataFrame, data_dir: Path, transform: transforms.Compose):
        self.paths = [data_dir / cls / name for name, cls in zip(frame["filename"], frame["class"])]
        self.labels = [CLASSES.index(cls) for cls in frame["class"]]
        self.transform = transform

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, idx: int):
        with Image.open(self.paths[idx]) as img:
            image = img.convert("RGB")
        return self.transform(image), self.labels[idx]


class CoreMLWrapper(nn.Module):
    """Takes RGB in [0, 1], applies ImageNet normalisation, returns class probabilities."""

    def __init__(self, model: nn.Module):
        super().__init__()
        self.model = model
        self.register_buffer("mean", torch.tensor(IMAGENET_MEAN).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(IMAGENET_STD).view(1, 3, 1, 1))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return torch.softmax(self.model((x - self.mean) / self.std), dim=1)


def set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)


def build_transforms(image_size: int) -> tuple[transforms.Compose, transforms.Compose]:
    normalize = transforms.Normalize(IMAGENET_MEAN, IMAGENET_STD)
    train_tf = transforms.Compose([
        # Random 85-100% crops with slight aspect/shift changes, so the model tolerates the small
        # differences between data-prep's MediaPipe face box and the app's (calibrated) Vision box.
        transforms.RandomResizedCrop((image_size, image_size), scale=(0.85, 1.0), ratio=(0.9, 1.1)),
        transforms.RandomHorizontalFlip(),
        transforms.ColorJitter(brightness=0.3, contrast=0.3, saturation=0.2, hue=0.02),
        transforms.ToTensor(),
        normalize,
    ])
    eval_tf = transforms.Compose([
        transforms.Resize((image_size, image_size)),
        transforms.ToTensor(),
        normalize,
    ])
    return train_tf, eval_tf


def build_model(num_classes: int, pretrained: bool = True) -> nn.Module:
    weights = MobileNet_V3_Small_Weights.DEFAULT if pretrained else None
    model = mobilenet_v3_small(weights=weights)
    for param in model.parameters():
        param.requires_grad = False
    in_features = model.classifier[0].in_features
    model.classifier = nn.Linear(in_features, num_classes)
    return model


def subject_id(source_clip: str) -> str:
    """Participant key for a clip: "Folder1_part1/01_0.mp4" and "Fold1_part2/01/10.mp4" -> "Folder1/01" / "Fold1/01".

    UTA-RLDD records the alert / low_vigilant / drowsy videos of each participant separately; all of
    them must land on the same side of the train/val split, or validation measures how well the
    model recognises people and rooms rather than drowsiness.
    """
    path = Path(source_clip)
    stem_person, sep, _ = path.stem.rpartition("_")
    # "01_10.mp4" names the person in the filename; nested "01/10.mp4" names them in the folder.
    person = stem_person if sep and stem_person else path.parent.name
    folds = [m.group(1) for part in path.parts[:-1] if (m := re.match(r"(fold(?:er)?\d+)", part, re.IGNORECASE))]
    fold = folds[-1] if folds else ""
    return f"{fold}/{person}" if fold and fold != person else person


def load_labels(labels_path: Path, data_dir: Path) -> pd.DataFrame:
    df = pd.read_csv(labels_path)
    expected = {"filename", "class", "source_clip"}
    if not expected.issubset(df.columns):
        raise ValueError(f"{labels_path} must have columns {sorted(expected)}, got {list(df.columns)}")
    unknown = sorted(set(df["class"]) - set(CLASSES))
    if unknown:
        raise ValueError(f"Unknown classes in {labels_path}: {unknown}")
    exists = [(data_dir / c / f).is_file() for f, c in zip(df["filename"], df["class"])]
    missing = len(df) - sum(exists)
    if missing:
        print(f"WARNING: {missing} file(s) listed in {labels_path} are missing on disk and will be ignored")
        df = df[exists].reset_index(drop=True)
    return df


def run_epoch(model, loader, criterion, device, optimizer=None, desc=""):
    training = optimizer is not None
    model.train(training)
    if training:
        model.features.eval()  # frozen backbone: keep BatchNorm running stats fixed
    total_loss, total_weight, correct, count = 0.0, 0.0, 0, 0
    all_preds, all_labels = [], []
    with torch.set_grad_enabled(training):
        for images, labels in tqdm(loader, desc=desc, unit="batch", leave=False):
            images, labels = images.to(device), labels.to(device)
            logits = model(images)
            loss = criterion(logits, labels)
            if training:
                optimizer.zero_grad()
                loss.backward()
                optimizer.step()
            preds = logits.argmax(dim=1)
            # Weighted CrossEntropyLoss averages over the batch's class weights, so accumulate
            # by the same weights to get an exact weighted mean over the whole epoch.
            batch_weight = criterion.weight[labels].sum().item() if criterion.weight is not None else labels.size(0)
            total_loss += loss.item() * batch_weight
            total_weight += batch_weight
            correct += (preds == labels).sum().item()
            count += labels.size(0)
            all_preds.append(preds.cpu())
            all_labels.append(labels.cpu())
    return (
        total_loss / total_weight if total_weight else 0.0,
        correct / max(count, 1),
        torch.cat(all_preds).numpy() if all_preds else np.array([]),
        torch.cat(all_labels).numpy() if all_labels else np.array([]),
    )


def export_coreml(model: nn.Module, image_size: int, output_path: Path) -> None:
    import coremltools as ct

    wrapper = CoreMLWrapper(copy.deepcopy(model).cpu()).eval()
    example = torch.rand(1, 3, image_size, image_size)
    with torch.no_grad():
        traced = torch.jit.trace(wrapper, example)

    mlmodel = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=example.shape, scale=1 / 255.0,
                             color_layout=ct.colorlayout.RGB)],
        classifier_config=ct.ClassifierConfig(list(CLASSES)),
        # iOS 14 selects the neural-network format, avoiding ML Program blob writing.
        minimum_deployment_target=ct.target.iOS14,
    )
    mlmodel.short_description = "IzzyDrive driver vigilance classifier (MobileNetV3-Small)"
    mlmodel.input_description["image"] = f"{image_size}x{image_size} RGB face crop"
    output_path.parent.mkdir(parents=True, exist_ok=True)
    if output_path.exists():
        shutil.rmtree(output_path) if output_path.is_dir() else output_path.unlink()
    mlmodel.save(str(output_path))


def export_saved_checkpoint(checkpoint_path: Path, output_path: Path, fallback_image_size: int) -> None:
    checkpoint = torch.load(checkpoint_path, map_location="cpu")
    if checkpoint.get("classes") != list(CLASSES):
        raise ValueError(f"{checkpoint_path} does not contain the expected classes: {list(CLASSES)}")
    model = build_model(len(CLASSES), pretrained=False)
    model.load_state_dict(checkpoint["model_state_dict"])
    image_size = int(checkpoint.get("image_size", fallback_image_size))
    export_coreml(model, image_size, output_path)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--data", type=Path, default=REPO_ROOT / "data" / "frames",
                        help="Prepared dataset folder containing labels.csv (default: %(default)s)")
    parser.add_argument("--labels", type=Path, default=None, help="Path to labels.csv (default: <data>/labels.csv)")
    parser.add_argument("--models-dir", type=Path, default=REPO_ROOT / "models",
                        help="Where best.pt and IzzyDrive.mlmodel are written (default: %(default)s)")
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch-size", type=int, default=32)
    parser.add_argument("--lr", type=float, default=1e-4)
    parser.add_argument("--patience", type=int, default=3,
                        help="Early stopping: epochs without val loss improvement (default: %(default)s)")
    parser.add_argument("--val-size", type=float, default=0.2)
    parser.add_argument("--image-size", type=int, default=224)
    parser.add_argument("--num-workers", type=int, default=2)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--device", default="auto", help="auto, cpu, cuda or mps (default: %(default)s)")
    export_group = parser.add_mutually_exclusive_group()
    export_group.add_argument("--skip-coreml", action="store_true", help="Skip the Core ML export step")
    export_group.add_argument("--export-only", action="store_true",
                              help="Export an existing best.pt without retraining")
    return parser.parse_args(argv)


def resolve_device(name: str) -> torch.device:
    if name != "auto":
        return torch.device(name)
    if torch.cuda.is_available():
        return torch.device("cuda")
    if getattr(torch.backends, "mps", None) and torch.backends.mps.is_available():
        return torch.device("mps")
    return torch.device("cpu")


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    set_seed(args.seed)
    data_dir = args.data.expanduser().resolve()
    labels_path = (args.labels or data_dir / "labels.csv").expanduser().resolve()
    models_dir = args.models_dir.expanduser().resolve()
    checkpoint_path = models_dir / "best.pt"
    coreml_path = models_dir / "IzzyDrive.mlmodel"

    if args.export_only:
        if not checkpoint_path.is_file():
            print(f"ERROR: {checkpoint_path} not found; train a model first.", file=sys.stderr)
            return 1
        print(f"Exporting existing checkpoint to Core ML: {coreml_path}")
        try:
            export_saved_checkpoint(checkpoint_path, coreml_path, args.image_size)
        except Exception as error:
            print(f"ERROR: Core ML export failed: {error}", file=sys.stderr)
            return 1
        print(f"Saved {coreml_path}")
        return 0

    if not labels_path.is_file():
        print(f"ERROR: {labels_path} not found. Run data-prep/prepare_dataset.py first.", file=sys.stderr)
        return 1

    df = load_labels(labels_path, data_dir)
    counts = df["class"].value_counts()
    print("Frames per class:\n" + "\n".join(f"  {c:<14} {counts.get(c, 0)}" for c in CLASSES))
    present = [c for c in CLASSES if counts.get(c, 0) > 0]
    if len(present) < len(CLASSES):
        print(f"WARNING: no frames for classes: {sorted(set(CLASSES) - set(present))}")

    groups = df["source_clip"].map(subject_id)
    if groups.nunique() < 2:
        print("ERROR: need at least two participants to split train/val by person.", file=sys.stderr)
        return 1
    splitter = GroupShuffleSplit(n_splits=1, test_size=args.val_size, random_state=args.seed)
    train_idx, val_idx = next(splitter.split(df, groups=groups))
    train_df, val_df = df.iloc[train_idx].reset_index(drop=True), df.iloc[val_idx].reset_index(drop=True)
    print(f"Train: {len(train_df)} frames from {groups.iloc[train_idx].nunique()} participants, "
          f"Val: {len(val_df)} frames from {groups.iloc[val_idx].nunique()} participants (no overlap)")
    val_counts = val_df["class"].value_counts()
    print("Val frames per class: " + ", ".join(f"{c}={val_counts.get(c, 0)}" for c in CLASSES))

    train_tf, eval_tf = build_transforms(args.image_size)
    device = resolve_device(args.device)
    pin = device.type == "cuda"
    train_loader = DataLoader(FaceFrameDataset(train_df, data_dir, train_tf), batch_size=args.batch_size,
                              shuffle=True, num_workers=args.num_workers, pin_memory=pin)
    val_loader = DataLoader(FaceFrameDataset(val_df, data_dir, eval_tf), batch_size=args.batch_size,
                            shuffle=False, num_workers=args.num_workers, pin_memory=pin)

    train_labels = np.array([CLASSES.index(c) for c in train_df["class"]])
    weights = np.ones(len(CLASSES), dtype=np.float32)
    present_idx = np.unique(train_labels)
    weights[present_idx] = compute_class_weight("balanced", classes=present_idx, y=train_labels)
    print("Class weights: " + ", ".join(f"{c}={w:.3f}" for c, w in zip(CLASSES, weights)))
    print(f"Device: {device}")

    model = build_model(len(CLASSES)).to(device)
    criterion = nn.CrossEntropyLoss(weight=torch.tensor(weights, device=device))
    optimizer = torch.optim.Adam(model.classifier.parameters(), lr=args.lr)

    best_val_acc, best_val_loss, epochs_without_improvement = -1.0, float("inf"), 0
    models_dir.mkdir(parents=True, exist_ok=True)
    for epoch in range(1, args.epochs + 1):
        train_loss, train_acc, _, _ = run_epoch(model, train_loader, criterion, device, optimizer,
                                                desc=f"Epoch {epoch} train")
        val_loss, val_acc, _, _ = run_epoch(model, val_loader, criterion, device, desc=f"Epoch {epoch} val")
        print(f"Epoch {epoch:2d}/{args.epochs}  train_loss={train_loss:.4f} train_acc={train_acc:.4f}  "
              f"val_loss={val_loss:.4f} val_acc={val_acc:.4f}")

        if val_acc > best_val_acc:
            best_val_acc = val_acc
            torch.save({
                "model_state_dict": model.state_dict(),
                "classes": list(CLASSES),
                "image_size": args.image_size,
                "mean": IMAGENET_MEAN,
                "std": IMAGENET_STD,
                "epoch": epoch,
                "val_acc": val_acc,
                "val_loss": val_loss,
            }, checkpoint_path)
            print(f"  Saved new best checkpoint (val_acc={val_acc:.4f}) to {checkpoint_path}")

        if val_loss < best_val_loss:
            best_val_loss, epochs_without_improvement = val_loss, 0
        else:
            epochs_without_improvement += 1
            if epochs_without_improvement >= args.patience:
                print(f"Early stopping: val loss has not improved for {args.patience} epochs")
                break

    checkpoint = torch.load(checkpoint_path, map_location=device)
    model.load_state_dict(checkpoint["model_state_dict"])
    print(f"\nLoaded best checkpoint from epoch {checkpoint['epoch']} (val_acc={checkpoint['val_acc']:.4f})")
    _, _, preds, labels = run_epoch(model, val_loader, criterion, device, desc="Final eval")

    label_ids = list(range(len(CLASSES)))
    cm = confusion_matrix(labels, preds, labels=label_ids)
    print("\nConfusion matrix (rows = true, cols = predicted):")
    print(pd.DataFrame(cm, index=CLASSES, columns=CLASSES).to_string())
    print("\nPer-class precision / recall:")
    print(classification_report(labels, preds, labels=label_ids, target_names=CLASSES, digits=4, zero_division=0))

    if args.skip_coreml:
        return 0
    print(f"Converting best checkpoint to Core ML: {coreml_path}")
    export_coreml(model, args.image_size, coreml_path)
    print(f"Saved {coreml_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
