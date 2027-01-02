# Models (`models/`)

Home for exported pothole and face/plate-blur model artifacts (`.onnx`, `.pt`, `.pth`, `.hef`, `.tflite`, `.engine`) and evaluation metadata.

> **Git rule:** Binary model weights are **gitignored** (only this `README.md` is tracked). Record licence, source dataset, hash, and measured metrics before promoting any weight file.

## Planned Artifacts
| Slot | Purpose | Licence Policy | Status |
|---|---|---|---|
| `pothole_detector.onnx` | Primary road-damage detector (exported from `ai/training/`) | **Apache-2.0 preferred**; current prototype uses `yolo11n.pt` (`AGPL-3.0`, Ultralytics) on RDD2022 India D40 (`CC BY-SA 4.0`) | Trained (20 epochs, val mAP50 `0.415`, test mAP50 `0.4191`; see `metrics.json`) |
| `face_plate_blur.onnx` | Privacy anonymiser for `web/backend/app/privacy_blur.py` & `apps/device/` | Verify model licence before bundling | Not added yet |

## Training Pipeline
See [../ai/training/README.md](../ai/training/README.md) and [../ai/training/train_apache2.md](../ai/training/train_apache2.md).
