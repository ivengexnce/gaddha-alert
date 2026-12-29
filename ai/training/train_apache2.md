# Phase 5 Training Guide — Apache-2.0 Detector on RDD2022 India D40

> **No metrics are claimed here.** Record measured Precision, Recall, mAP@50, and edge latency inside [test_matrix.csv](test_matrix.csv) only after running real evaluation.

## 1. Licences (Check Before Shipping)
- **Dataset:** `vidishbijalwan/rdd2022-india-pothole-d40` (subset of RDD2022, class `D40` potholes) — **CC BY-SA 4.0** (attribution + Share-Alike on remixed datasets).
- **Recommended commercial-safe detectors (Apache-2.0):** `YOLOX` (Nano/Tiny), `RTMDet`, `RT-DETRv2`, `RF-DETR` (Nano–Large), `D-FINE`.
- **Copyleft warning:** **Ultralytics YOLO (`v8`/`v11`) is AGPL-3.0** — requires open-sourcing or an Enterprise licence for closed-source commercial deployment.

## 2. Step-by-Step Pipeline
1. **Download & split outside git** (never commit raw images):
   ```bash
   python ai/training/prepare_rdd2022.py --download --manifest data/rdd2022_manifest.json
   ```
2. **Collect held-out own field footage** for Mumbai/local roads in order: **day → night → rain → fog → water-filled**. Keep strictly separated from training to avoid video-frame leakage.
3. **Train Apache-2.0 baseline** (e.g. `YOLOX-Nano` or `RT-DETRv2-S`), export to ONNX (`models/pothole_detector.onnx`), and plug path into `apps/device/detector.py`.
4. **Measure real detection range (m)** vs `stopping_distance_m(speed_kmph)` (`~17 m` at `30 km/h`, `~56 m` at `60 km/h`).
5. **Convert to Pi 5 AI accelerator format** (e.g. Hailo HEF / TFLite INT8) and re-verify mAP drop against fixed held-out images.
