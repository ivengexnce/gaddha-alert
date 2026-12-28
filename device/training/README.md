# Phase 5 — AI Model Prep (`device/training/`)

## Dataset & Licence Tracking
- **Primary public baseline:** `vidishbijalwan/rdd2022-india-pothole-d40` (India `D40` pothole subset of RDD2022) — **CC BY-SA 4.0** (attribution required; share-alike applies to remixed/redistributed datasets).
- **Own field footage:** Keep separate as a held-out evaluation set across **day → night → rain → fog → water-filled**.
- **Model licence decision required before training:**
  - **Ultralytics YOLO (v8/v11/etc.):** `AGPL-3.0` (open-source or paid Enterprise licence required for commercial closed-source use).
  - **Commercial-friendly Apache-2.0 candidates:** `YOLOX` (Nano/Tiny), `RTMDet`, `RT-DETRv2`, `RF-DETR` (Nano–Large), `D-FINE`.

## Files
- [prepare_rdd2022.py](prepare_rdd2022.py) — downloads via `kagglehub` (optional) or reads a local directory, pairs image/label stems, creates a grouped 70/15/15 train/val/test manifest (`data/rdd2022_manifest.json`, gitignored).
- [test_matrix.csv](test_matrix.csv) — blank evaluation table (fill **only** with reproducible measured runs; never invent accuracy numbers).

## Run Instructions
```powershell
pip install kagglehub
python device/training/prepare_rdd2022.py --download
# Or inspect an already-downloaded folder:
python device/training/prepare_rdd2022.py --dataset-dir D:\path\to\rdd2022
```
*(Never commit `data/`, raw images, trained weights, or `kaggle.json`.)*
