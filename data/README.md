# Data (`data/`)

Local storage for raw/prepared datasets and split manifests.

> **Git rule:** Everything inside `data/` except this `README.md` is **gitignored** — never commit raw images, XML/TXT labels, or `kaggle.json`.

## Current Local Contents (Generated via `ai/training/`)
- `rdd2022_manifest.json` — grouped 70/15/15 split (`1,071` / `229` / `230`) for `vidishbijalwan/rdd2022-india-pothole-d40` (**CC BY-SA 4.0**).
- `rdd2022_d40_yolo/` — single-class `D40 -> pothole (0)` YOLO dataset (`1,530` images, `3,187` boxes, `0` skipped).

## Regenerate
```powershell
python ai/training/prepare_rdd2022.py --download
python ai/training/voc_to_yolo.py
```
