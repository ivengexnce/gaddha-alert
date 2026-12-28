# Phase 5 — AI Model Prep (`device/training/`)

## Dataset & Licence Tracking
- **Primary public baseline:** `vidishbijalwan/rdd2022-india-pothole-d40` (India `D40` pothole subset of RDD2022) — **CC BY-SA 4.0** (attribution required; share-alike applies to remixed/redistributed datasets).
- **Own field footage:** Keep separate as a held-out evaluation set across **day → night → rain → fog → water-filled**.
- **Model licence decision required before training:**
  - **Ultralytics YOLO (v8/v11/etc.):** `AGPL-3.0` (open-source or paid Enterprise licence required for commercial closed-source use).
  - **Commercial-friendly Apache-2.0 candidates:** `YOLOX` (Nano/Tiny), `RTMDet`, `RT-DETRv2`, `RF-DETR` (Nano–Large), `D-FINE`.

## Files
- [prepare_rdd2022.py](prepare_rdd2022.py) — downloads via `kagglehub` (optional) or reads a local directory, pairs image/label stems, creates a grouped 70/15/15 train/val/test manifest (`data/rdd2022_manifest.json`, gitignored).
- [voc_to_yolo.py](voc_to_yolo.py) — converts Pascal VOC XML annotations into single-class `D40 -> pothole (0)` YOLO labels + `data.yaml` under `data/rdd2022_d40_yolo/` (gitignored).
- [test_matrix.csv](test_matrix.csv) — blank evaluation table (fill **only** with reproducible measured runs; never invent accuracy numbers).

## Verified Dataset Snapshot (`vidishbijalwan/rdd2022-india-pothole-d40`, CC BY-SA 4.0)
- `1,530` paired `720×720` `.jpg` images (`0` unpaired, `0` corrupt XML objects).
- Raw XMLs contain `9` RDD2022 classes (`4,524` total boxes); `D40` (pothole) has **`3,187` boxes**.
- Filtered single-class YOLO split (`0` skipped boxes): `train` = `1,071` imgs / `2,242` boxes, `val` = `229` imgs / `468` boxes, `test` = `230` imgs / `477` boxes.
- Local GPU detected: `NVIDIA RTX A2000 Laptop GPU (4,096 MiB VRAM)`. *(PyTorch/ONNX not installed yet; Python 3.11/3.12 venv recommended for CUDA wheels.)*

## Run Instructions
```powershell
pip install kagglehub
python device/training/prepare_rdd2022.py --download
python device/training/voc_to_yolo.py
# Or inspect an already-downloaded folder:
python device/training/prepare_rdd2022.py --dataset-dir D:\path\to\rdd2022
```
*(Never commit `data/`, raw images, trained weights, or `kaggle.json`.)*
