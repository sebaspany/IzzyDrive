# IzzyDrive

Driver vigilance classifier (`alert` / `low_vigilant` / `drowsy`) trained on face crops
extracted from video clips, exported to Core ML for on-device iOS inference.

## Layout

| Path | Purpose |
| --- | --- |
| `data-prep/prepare_dataset.py` | Samples frames from MP4 clips, detects/crops faces with MediaPipe, writes JPEGs + `labels.csv` |
| `training/train.py` | Fine-tunes a MobileNetV3-Small head, saves `models/best.pt`, exports `models/IzzyDrive.mlmodel` |
| `ios/` | SwiftUI iPhone app that runs the model on the front camera — see [`ios/README.md`](ios/README.md) |
| `models/` | Generated artifacts (checkpoints, Core ML model, BlazeFace detector) — git-ignored |

## Setup

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
```

## 1. Prepare the dataset

Point `--source` at the unzipped UTA-RLDD Kaggle folder. It is searched recursively for `.mp4`
and `.mov` files (extensions are case-insensitive). The class comes from the filename: `0` or a
suffix of `_0` → `alert`, `5` or `_5` → `low_vigilant`, and `10` or `_10` → `drowsy`.
For example, `Fold1_part1/Fold1_part1/01/0.mov` and `Folder1_part1/01_0.mp4` are both alert clips.
Videos with other filenames are skipped with a warning.

```bash
python data-prep/prepare_dataset.py --source /path/to/uta-rldd-unzipped-folder
```

- One frame is sampled every `--frame-interval` seconds (default `0.5`), using each clip's FPS.
- Faces are detected with the MediaPipe Tasks `FaceDetector` (BlazeFace short-range). The model is
  downloaded to `models/blaze_face_short_range.tflite` on first run; pass `--detector-model PATH` to use
  a local copy. If the Tasks API cannot be initialised, the legacy `mp.solutions.face_detection` API is
  tried instead (when available in the installed mediapipe).
- The face box is padded by `--padding` (default `0.2`) on each side, resized to `--output-size`
  (default `224`) and saved as `data/frames/<class>/<class>_000123.jpg`. Override with `--output`.
- Frames without a detected face are skipped and logged to the console and `data/frames/prepare_dataset.log`.
- `data/frames/labels.csv` has columns `filename,class,source_clip`; `source_clip` is the path relative
  to `--source`, e.g. `Folder1_part1/01_0.mp4`.

Useful flags: `--dry-run` (list clips and estimate frame counts only), `--max-clips-per-class N`
(quick experiments), `--skip-existing` (resume: keep `labels.csv` and skip clips already in it;
without it, `labels.csv` is rebuilt from scratch), `--quiet` (skip messages to the log file only).
Run with `--help` for all options.

## 2. Train and export

```bash
python training/train.py
```

- Reads `data/frames/labels.csv` (override with `--data`) and splits 80/20 **by participant**
  (`Folder1_part1/01_0.mp4` → participant `Folder1/01`), so no person appears in both train and val.
  A random frame-level split leaks each person's videos into validation and inflates accuracy
  (the model learns faces and rooms, not drowsiness); expect a lower but honest score.
- Training images get random 85–100% crops (plus flips and colour jitter) so the model tolerates
  small face-box differences between data-prep and the app.
- MobileNetV3-Small (ImageNet weights) with a frozen backbone and a single `nn.Linear` 3-class head;
  class-weighted cross-entropy, Adam `lr=1e-4`, batch size 32, up to 10 epochs, early stopping after
  3 epochs without validation-loss improvement.
- Saves the best checkpoint by validation accuracy to `models/best.pt`, then prints the confusion
  matrix and per-class precision/recall.
- Converts the best checkpoint to a Core ML neural-network model at `models/IzzyDrive.mlmodel`
  (`minimum_deployment_target=iOS14`). The model takes a 224x224 RGB image named `image`
  (normalisation is built in) and outputs a class label plus per-class probabilities. Use
  `--skip-coreml` to skip the export.
- If training has already completed but export needs to be retried, run
  `python training/train.py --export-only`. This reuses `models/best.pt` without loading the dataset
  or training again.

## 3. Run on iPhone

Open `ios/IzzyDrive.xcodeproj` in Xcode 15+. With `models/IzzyDrive.mlmodel` in place, the build
compiles it into the app and `runDrowsinessModel(image:)` runs it on-device; see
[`ios/README.md`](ios/README.md).

## Notes

- **Disk usage:** each saved frame is a 224x224 JPEG of roughly 10–30 KB. At 2 frames per second,
  a 1-minute clip yields up to ~120 frames (~2–4 MB). Total size scales linearly with clip count
  and length — e.g. 1,000 one-minute clips ≈ 120k frames ≈ 2–4 GB. Use `--dry-run` to see the frame
  count for your dataset before extracting. The source videos themselves are not copied.
- **CPU-only training:** no GPU is required. Only the small classifier head is trained, so CPU training
  is practical, just slower (data loading and the frozen backbone's forward pass dominate). A CUDA or
  Apple-silicon (MPS) device is used automatically if available; force one with `--device cpu|cuda|mps`.
- Running predictions on the converted model requires macOS. The `.mlmodel` neural-network export
  avoids the ML Program package blob writer, which may be unavailable in the training environment.
