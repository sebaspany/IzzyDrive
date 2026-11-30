#!/usr/bin/env python3
"""Extract face crops from driver-vigilance video clips into a labelled image dataset.

Expected source layout (the unzipped UTA-RLDD Kaggle dataset):

    <source>/
        Fold1_part1/Fold1_part1/01/0.mov, 5.mov, 10.mov
        Fold1_part1/Fold1_part1/04/0.mp4, 5.mp4, 10.mp4
        Folder1_part1/01_0.mp4, 01_5.mp4, 01_10.mp4, ...
        Folder1_part2/...
        ...
        Folder4_part2/...

<source> is searched recursively for .mp4 and .mov files. The class is taken
from the filename stem, either a number on its own or a trailing `_<number>`:

    0 or *_0   -> alert
    5 or *_5   -> low_vigilant
    10 or *_10 -> drowsy

Videos with any other suffix are skipped with a warning.

Output layout:

    <output>/
        alert/alert_000000.jpg ...
        low_vigilant/low_vigilant_000000.jpg ...
        drowsy/drowsy_000000.jpg ...
        labels.csv              (filename,class,source_clip)
        completed_clips.txt     (clips fully processed; used by --skip-existing)
        prepare_dataset.log     (per-frame skip log)
"""

from __future__ import annotations

import argparse
import csv
import logging
import re
import sys
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from tqdm import tqdm

CLASSES = ("alert", "low_vigilant", "drowsy")
SUFFIX_TO_CLASS = {0: "alert", 5: "low_vigilant", 10: "drowsy"}
CLASS_SUFFIX_PATTERN = re.compile(r"(?:^|_)(\d+)$")
VIDEO_EXTENSIONS = {".mp4", ".mov"}
LABELS_FILENAME = "labels.csv"
COMPLETED_CLIPS_FILENAME = "completed_clips.txt"
LABEL_COLUMNS = ("filename", "class", "source_clip")

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DETECTOR_MODEL = REPO_ROOT / "models" / "blaze_face_short_range.tflite"
DETECTOR_MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/face_detector/"
    "blaze_face_short_range/float16/latest/blaze_face_short_range.tflite"
)

log = logging.getLogger("prepare_dataset")


class TqdmLoggingHandler(logging.Handler):
    """Console handler that does not break tqdm progress bars."""

    def emit(self, record: logging.LogRecord) -> None:
        try:
            tqdm.write(self.format(record), file=sys.stderr)
        except Exception:
            self.handleError(record)


def setup_logging(log_file: Path | None, quiet: bool) -> None:
    log.setLevel(logging.DEBUG)
    log.handlers.clear()
    console = TqdmLoggingHandler()
    console.setLevel(logging.WARNING if quiet else logging.INFO)
    console.setFormatter(logging.Formatter("%(levelname)s: %(message)s"))
    log.addHandler(console)
    if log_file is not None:
        log_file.parent.mkdir(parents=True, exist_ok=True)
        file_handler = logging.FileHandler(log_file, mode="a", encoding="utf-8")
        file_handler.setLevel(logging.DEBUG)
        file_handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s: %(message)s"))
        log.addHandler(file_handler)


# --------------------------------------------------------------------------- #
# Face detection
# --------------------------------------------------------------------------- #


def ensure_detector_model(path: Path) -> Path:
    if path.is_file():
        return path
    log.info("Downloading BlazeFace short-range model to %s", path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".part")
    urllib.request.urlretrieve(DETECTOR_MODEL_URL, tmp)
    tmp.replace(path)
    return path


class FaceDetector:
    """MediaPipe face detector: Tasks API first, legacy `mp.solutions` as fallback.

    `detect(rgb)` returns the highest-scoring face as a pixel box
    `(x, y, w, h)`, or None when no face is found.
    """

    def __init__(self, model_path: Path, min_confidence: float = 0.5):
        self.backend: str
        self._detector = None
        self._legacy = None
        try:
            self._init_tasks(model_path, min_confidence)
            self.backend = "tasks"
        except Exception as tasks_error:  # noqa: BLE001 - any failure triggers the fallback
            log.warning("MediaPipe Tasks FaceDetector setup failed (%s); trying legacy API", tasks_error)
            try:
                self._init_legacy(min_confidence)
                self.backend = "legacy"
            except Exception as legacy_error:  # noqa: BLE001
                raise RuntimeError(
                    "Could not initialise a MediaPipe face detector.\n"
                    f"  Tasks API error:  {tasks_error}\n"
                    f"  Legacy API error: {legacy_error}"
                ) from legacy_error
        log.info("Using MediaPipe face detection backend: %s", self.backend)

    def _init_tasks(self, model_path: Path, min_confidence: float) -> None:
        import mediapipe as mp
        from mediapipe.tasks import python
        from mediapipe.tasks.python import vision

        model_path = ensure_detector_model(model_path)
        options = vision.FaceDetectorOptions(
            base_options=python.BaseOptions(model_asset_path=str(model_path)),
            running_mode=vision.RunningMode.IMAGE,
            min_detection_confidence=min_confidence,
        )
        self._mp = mp
        self._detector = vision.FaceDetector.create_from_options(options)

    def _init_legacy(self, min_confidence: float) -> None:
        import mediapipe as mp

        self._legacy = mp.solutions.face_detection.FaceDetection(
            model_selection=0,  # short-range model
            min_detection_confidence=min_confidence,
        )

    def detect(self, rgb: np.ndarray) -> tuple[int, int, int, int] | None:
        height, width = rgb.shape[:2]
        if self._detector is not None:
            mp_image = self._mp.Image(image_format=self._mp.ImageFormat.SRGB, data=np.ascontiguousarray(rgb))
            result = self._detector.detect(mp_image)
            if not result.detections:
                return None
            best = max(result.detections, key=lambda d: d.categories[0].score if d.categories else 0.0)
            box = best.bounding_box
            return int(box.origin_x), int(box.origin_y), int(box.width), int(box.height)

        result = self._legacy.process(rgb)
        if not result.detections:
            return None
        best = max(result.detections, key=lambda d: d.score[0] if d.score else 0.0)
        rel = best.location_data.relative_bounding_box
        return (
            int(rel.xmin * width),
            int(rel.ymin * height),
            int(rel.width * width),
            int(rel.height * height),
        )

    def close(self) -> None:
        if self._detector is not None:
            self._detector.close()
        if self._legacy is not None:
            self._legacy.close()


def crop_face(
    rgb: np.ndarray, box: tuple[int, int, int, int], padding: float, output_size: int
) -> Image.Image | None:
    height, width = rgb.shape[:2]
    x, y, w, h = box
    pad_x, pad_y = int(round(w * padding)), int(round(h * padding))
    x0, y0 = max(0, x - pad_x), max(0, y - pad_y)
    x1, y1 = min(width, x + w + pad_x), min(height, y + h + pad_y)
    if x1 <= x0 or y1 <= y0:
        return None
    crop = Image.fromarray(rgb[y0:y1, x0:x1])
    return crop.resize((output_size, output_size), Image.Resampling.BILINEAR)


# --------------------------------------------------------------------------- #
# Dataset discovery / bookkeeping
# --------------------------------------------------------------------------- #


def discover_clips(source: Path, max_clips: int | None) -> dict[str, list[Path]]:
    """Group videos by the class encoded in their filename stem."""
    plan: dict[str, list[Path]] = {cls: [] for cls in CLASSES}
    videos = sorted(p for p in source.rglob("*") if p.is_file() and p.suffix.lower() in VIDEO_EXTENSIONS)
    for clip in videos:
        match = CLASS_SUFFIX_PATTERN.search(clip.stem)
        cls = SUFFIX_TO_CLASS.get(int(match.group(1))) if match else None
        if cls is None:
            log.warning("Skipping %s: filename does not map to a class (expected 0, 5, 10 or a suffix _0, _5, _10)",
                        clip.relative_to(source).as_posix())
            continue
        plan[cls].append(clip)
    if max_clips:
        plan = {cls: clips[:max_clips] for cls, clips in plan.items()}
    return {cls: clips for cls, clips in plan.items() if clips}


def load_existing_labels(labels_path: Path, completed_path: Path) -> tuple[set[str], dict[str, int]]:
    """Return fully processed clips and the next free frame index per class.

    Rows from clips that were interrupted mid-way (not listed in `completed_path`)
    are dropped from labels.csv so those clips are reprocessed from the start.
    """
    next_index: dict[str, int] = defaultdict(int)
    rows: list[dict[str, str]] = []
    if labels_path.is_file():
        with labels_path.open(newline="", encoding="utf-8") as f:
            rows = list(csv.DictReader(f))

    if completed_path.is_file():
        completed = {line.strip() for line in completed_path.read_text(encoding="utf-8").splitlines() if line.strip()}
    else:
        completed = {row["source_clip"] for row in rows}
        if rows:
            log.warning("%s not found; treating every clip in %s as complete", completed_path, labels_path)
            tmp_manifest = completed_path.with_suffix(".txt.tmp")
            tmp_manifest.write_text("".join(f"{clip}\n" for clip in sorted(completed)), encoding="utf-8")
            tmp_manifest.replace(completed_path)
    kept = [row for row in rows if row["source_clip"] in completed]
    if len(kept) != len(rows):
        dropped_clips = {row["source_clip"] for row in rows} - completed
        log.info("Dropping %d row(s) from %d unfinished clip(s); they will be reprocessed",
                 len(rows) - len(kept), len(dropped_clips))
        tmp_path = labels_path.with_suffix(".csv.tmp")
        with tmp_path.open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=LABEL_COLUMNS)
            writer.writeheader()
            writer.writerows(kept)
        tmp_path.replace(labels_path)

    pattern = re.compile(r"_(\d+)\.jpg$")
    for row in kept:
        match = pattern.search(row["filename"])
        if match:
            next_index[row["class"]] = max(next_index[row["class"]], int(match.group(1)) + 1)
    return completed, next_index


def clip_metadata(cap: cv2.VideoCapture, clip: Path, frame_interval: float) -> tuple[float, int, int]:
    fps = cap.get(cv2.CAP_PROP_FPS)
    if not fps or fps <= 0 or np.isnan(fps):
        log.warning("%s: invalid FPS reported (%s); assuming 30", clip, fps)
        fps = 30.0
    frame_step = max(1, int(round(fps * frame_interval)))
    total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
    return fps, frame_step, total_frames


# --------------------------------------------------------------------------- #
# Processing
# --------------------------------------------------------------------------- #


def process_clip(
    clip: Path,
    clip_id: str,
    cls: str,
    detector: FaceDetector,
    args: argparse.Namespace,
    class_out_dir: Path,
    writer: csv.writer,
    next_index: dict[str, int],
    stats: dict[str, Counter],
) -> bool:
    cap = cv2.VideoCapture(str(clip))
    if not cap.isOpened():
        log.warning("SKIP clip %s: could not open video", clip_id)
        stats[cls]["clips_failed"] += 1
        return False

    fps, frame_step, total_frames = clip_metadata(cap, clip, args.frame_interval)
    expected = (total_frames + frame_step - 1) // frame_step if total_frames else None
    frame_bar = tqdm(total=expected, desc=f"  {clip.name}", unit="frame", leave=False)

    frame_idx = 0
    sampled = 0
    try:
        while True:
            if frame_idx % frame_step != 0:
                if not cap.grab():
                    break
                frame_idx += 1
                continue

            ok, bgr = cap.read()
            if not ok:
                break
            timestamp = frame_idx / fps
            frame_bar.update(1)
            sampled += 1
            stats[cls]["frames_sampled"] += 1

            rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
            box = detector.detect(rgb)
            if box is None:
                log.info("SKIP %s frame=%d t=%.2fs: no face detected", clip_id, frame_idx, timestamp)
                stats[cls]["skipped_no_face"] += 1
                frame_idx += 1
                continue

            face = crop_face(rgb, box, args.padding, args.output_size)
            if face is None:
                log.info("SKIP %s frame=%d t=%.2fs: empty crop for box %s", clip_id, frame_idx, timestamp, box)
                stats[cls]["skipped_bad_crop"] += 1
                frame_idx += 1
                continue

            filename = f"{cls}_{next_index[cls]:06d}.jpg"
            next_index[cls] += 1
            face.save(class_out_dir / filename, format="JPEG", quality=args.jpeg_quality)
            writer.writerow([filename, cls, clip_id])
            stats[cls]["frames_saved"] += 1
            frame_idx += 1
    finally:
        frame_bar.close()
        cap.release()
    if sampled == 0:
        log.warning("SKIP clip %s: no frames could be decoded", clip_id)
        stats[cls]["clips_failed"] += 1
        return False
    stats[cls]["clips_processed"] += 1
    return True


def dry_run(plan: dict[str, list[Path]], args: argparse.Namespace) -> None:
    print("\nDry run: no frames will be extracted or written.\n")
    total_frames = 0
    for cls, clips in plan.items():
        cls_frames = 0
        for clip in clips:
            cap = cv2.VideoCapture(str(clip))
            if not cap.isOpened():
                log.warning("Could not open %s", clip)
                continue
            _, frame_step, n_frames = clip_metadata(cap, clip, args.frame_interval)
            cap.release()
            cls_frames += (n_frames + frame_step - 1) // frame_step if n_frames else 0
        total_frames += cls_frames
        print(f"  {cls:<14} clips={len(clips):<6} sampled frames (upper bound)={cls_frames}")
    print(f"\n  Total sampled frames (before face filtering): {total_frames}")
    print(f"  Rough disk estimate at ~15 KB/frame: {total_frames * 15 / 1024:.1f} MB")


def print_summary(stats: dict[str, Counter]) -> None:
    columns = (
        "clips_processed",
        "clips_skipped_existing",
        "clips_failed",
        "frames_sampled",
        "frames_saved",
        "skipped_no_face",
        "skipped_bad_crop",
    )
    print("\nPer-class summary")
    width = max(len(c) for c in columns) + 2
    header = f"{'class':<14}" + "".join(f"{c:>{width}}" for c in columns)
    print(header)
    print("-" * len(header))
    totals: Counter = Counter()
    for cls in CLASSES:
        row = stats.get(cls, Counter())
        totals.update(row)
        print(f"{cls:<14}" + "".join(f"{row[c]:>{width}}" for c in columns))
    print("-" * len(header))
    print(f"{'total':<14}" + "".join(f"{totals[c]:>{width}}" for c in columns))


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--source", type=Path, default=REPO_ROOT / "data" / "raw",
                        help="Unzipped UTA-RLDD folder; searched recursively for .mp4 and .mov files named "
                             "0, 5, 10 or ending in _0, _5, _10 (default: %(default)s)")
    parser.add_argument("--output", type=Path, default=REPO_ROOT / "data" / "frames",
                        help="Output folder for face crops and labels.csv (default: %(default)s)")
    parser.add_argument("--frame-interval", type=float, default=0.5,
                        help="Seconds between sampled frames (default: %(default)s)")
    parser.add_argument("--padding", type=float, default=0.2,
                        help="Padding added on each side of the face box, as a fraction of its size (default: %(default)s)")
    parser.add_argument("--output-size", type=int, default=224,
                        help="Side length in pixels of the saved square crops (default: %(default)s)")
    parser.add_argument("--max-clips-per-class", type=int, default=None,
                        help="Only process the first N clips (sorted by path) of each class")
    parser.add_argument("--dry-run", action="store_true",
                        help="List clips and estimate frame counts without extracting anything")
    parser.add_argument("--skip-existing", action="store_true",
                        help="Resume: keep existing labels.csv and skip clips that finished processing "
                             "(tracked in completed_clips.txt). "
                             "Without this flag labels.csv is recreated from scratch.")
    parser.add_argument("--detector-model", type=Path, default=DEFAULT_DETECTOR_MODEL,
                        help="Path to blaze_face_short_range.tflite; downloaded there if missing (default: %(default)s)")
    parser.add_argument("--min-confidence", type=float, default=0.5,
                        help="Minimum face detection confidence (default: %(default)s)")
    parser.add_argument("--jpeg-quality", type=int, default=90,
                        help="JPEG quality for saved crops (default: %(default)s)")
    parser.add_argument("--quiet", action="store_true",
                        help="Only write per-frame skip messages to the log file, not the console")
    args = parser.parse_args(argv)
    if args.frame_interval <= 0:
        parser.error("--frame-interval must be > 0")
    if args.padding < 0:
        parser.error("--padding must be >= 0")
    if args.output_size <= 0:
        parser.error("--output-size must be > 0")
    if args.max_clips_per_class is not None and args.max_clips_per_class <= 0:
        parser.error("--max-clips-per-class must be > 0")
    return args


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    source: Path = args.source.expanduser().resolve()
    output: Path = args.output.expanduser().resolve()
    setup_logging(None if args.dry_run else output / "prepare_dataset.log", args.quiet)

    if not source.is_dir():
        log.error("Source folder does not exist: %s", source)
        return 1

    plan = discover_clips(source, args.max_clips_per_class)
    missing = [c for c in CLASSES if c not in plan]
    if missing:
        log.warning("No clips found under %s for class(es): %s", source, ", ".join(missing))
    if not plan:
        log.error("No .mp4 or .mov clips named 0, 5, 10 or ending in _0, _5, _10 found under %s", source)
        return 1
    for cls, clips in plan.items():
        log.info("%s: %d clip(s)", cls, len(clips))

    if args.dry_run:
        dry_run(plan, args)
        return 0

    labels_path = output / LABELS_FILENAME
    completed_path = output / COMPLETED_CLIPS_FILENAME
    if args.skip_existing:
        processed_clips, next_index = load_existing_labels(labels_path, completed_path)
        if processed_clips:
            log.info("Resuming: %d clip(s) already completed", len(processed_clips))
    else:
        processed_clips, next_index = set(), defaultdict(int)

    for cls in plan:
        (output / cls).mkdir(parents=True, exist_ok=True)

    write_header = not (args.skip_existing and labels_path.is_file())
    stats: dict[str, Counter] = defaultdict(Counter)
    detector = FaceDetector(args.detector_model, args.min_confidence)
    try:
        mode = "w" if write_header else "a"
        with labels_path.open(mode, newline="", encoding="utf-8") as f, \
                completed_path.open(mode if args.skip_existing else "w", encoding="utf-8") as done:
            writer = csv.writer(f)
            if write_header:
                writer.writerow(LABEL_COLUMNS)
            for cls, clips in plan.items():
                for clip in tqdm(clips, desc=cls, unit="clip"):
                    clip_id = clip.relative_to(source).as_posix()
                    if clip_id in processed_clips:
                        stats[cls]["clips_skipped_existing"] += 1
                        continue
                    finished = process_clip(clip, clip_id, cls, detector, args, output / cls, writer, next_index, stats)
                    f.flush()
                    if finished:
                        done.write(clip_id + "\n")
                        done.flush()
    finally:
        detector.close()

    print_summary(stats)
    print(f"\nLabels: {labels_path}\nSkip log: {output / 'prepare_dataset.log'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
