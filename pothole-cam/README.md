# Gaddha Alert — Live Pothole Camera (No Login)

Simple mobile-first web app using **OpenCV DNN + Kaggle RDD2022 YOLO ONNX model** (`../models/pothole_detector.onnx`) with dark frosted glassmorphism UI. No login, no database, just live camera detection.

## Run on PC
```powershell
web\backend\.venv\Scripts\python.exe pothole-cam\server.py
```

## Open Live Camera on Phone (Chrome — Wireless ADB)
Chrome requires `localhost` or `https://` for `getUserMedia` camera access. Using `adb reverse` gives you `http://localhost:8080` directly on your phone with zero SSL warnings:
```powershell
adb -s 192.168.0.102:38967 reverse tcp:8080 tcp:8080
```
Then open **`http://localhost:8080`** in Chrome on your phone and tap **Start Camera**.

## Notices & Licences
- **Safety copy:** Helps reduce accident risk. Alert copy: *"Pothole zone ahead. Slow down."*
- **Dataset:** RDD2022 India D40 (`CC BY-SA 4.0`).
- **Base model:** `yolo11n.pt` (`AGPL-3.0`, Ultralytics) exported to `models/pothole_detector.onnx` (loaded at runtime with pure OpenCV DNN).
