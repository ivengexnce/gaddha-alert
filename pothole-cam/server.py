"""No-login live pothole detection API using OpenCV DNN + Kaggle RDD2022 YOLO ONNX model.

Run with the existing backend venv:
  web\\backend\\.venv\\Scripts\\python.exe -m uvicorn pothole-cam.server:app --host 0.0.0.0 --port 8080
Or:
  cd pothole-cam && ..\\web\\backend\\.venv\\Scripts\\python.exe server.py
"""
from __future__ import annotations

import base64
import pathlib
import threading
import time
from typing import Any

import cv2
import numpy as np
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel

HERE = pathlib.Path(__file__).resolve().parent
REPO_ROOT = HERE.parent
MODEL_PATH = REPO_ROOT / "models" / "pothole_detector.onnx"
INPUT_SIZE = 640
MAX_IMAGE_BYTES = 10 * 1024 * 1024

app = FastAPI(title="Gaddha Alert Live Camera", version="1.0.0")

_NET_LOCK = threading.Lock()
_NET: cv2.dnn.Net | None = None


def _get_net() -> cv2.dnn.Net:
    global _NET
    if _NET is None:
        if not MODEL_PATH.is_file():
            raise RuntimeError(f"Model not found at {MODEL_PATH}")
        _NET = cv2.dnn.readNetFromONNX(str(MODEL_PATH))
    return _NET


def _letterbox(img: np.ndarray, size: int = INPUT_SIZE) -> tuple[np.ndarray, float, int, int]:
    h, w = img.shape[:2]
    scale = min(size / w, size / h)
    nw = int(round(w * scale))
    nh = int(round(h * scale))
    resized = cv2.resize(img, (nw, nh), interpolation=cv2.INTER_LINEAR)
    canvas = np.full((size, size, 3), 114, dtype=np.uint8)
    pad_x = (size - nw) // 2
    pad_y = (size - nh) // 2
    canvas[pad_y : pad_y + nh, pad_x : pad_x + nw] = resized
    return canvas, scale, pad_x, pad_y


def run_detection(img: np.ndarray, conf_thresh: float = 0.30, iou_thresh: float = 0.45) -> dict[str, Any]:
    h, w = img.shape[:2]
    t0 = time.perf_counter()
    canvas, scale, pad_x, pad_y = _letterbox(img, INPUT_SIZE)
    blob = cv2.dnn.blobFromImage(canvas, 1.0 / 255.0, (INPUT_SIZE, INPUT_SIZE), swapRB=True, crop=False)

    with _NET_LOCK:
        net = _get_net()
        net.setInput(blob)
        raw = net.forward()

    # Standard YOLO11n single-class output: (1, 5, 8400) -> (8400, 5) [cx, cy, bw, bh, conf]
    preds = np.squeeze(raw, axis=0)
    if preds.shape[0] < preds.shape[1]:
        preds = preds.T

    scores = preds[:, 4]
    mask = scores >= conf_thresh
    preds = preds[mask]
    scores = scores[mask]

    boxes_xywh: list[list[float]] = []
    confs: list[float] = []
    for row, score in zip(preds, scores):
        cx, cy, bw, bh = float(row[0]), float(row[1]), float(row[2]), float(row[3])
        x1 = (cx - bw / 2.0 - pad_x) / scale
        y1 = (cy - bh / 2.0 - pad_y) / scale
        rw = bw / scale
        rh = bh / scale
        boxes_xywh.append([x1, y1, rw, rh])
        confs.append(float(score))

    detections: list[dict[str, Any]] = []
    if boxes_xywh:
        indices = cv2.dnn.NMSBoxes(boxes_xywh, confs, conf_thresh, iou_thresh)
        if len(indices) > 0:
            for idx in np.array(indices).flatten().tolist():
                x1, y1, rw, rh = boxes_xywh[idx]
                nx1 = max(0.0, min(1.0, x1 / w))
                ny1 = max(0.0, min(1.0, y1 / h))
                nx2 = max(0.0, min(1.0, (x1 + rw) / w))
                ny2 = max(0.0, min(1.0, (y1 + rh) / h))
                detections.append(
                    {
                        "label": "pothole",
                        "confidence": round(confs[idx], 3),
                        "box": [round(nx1, 4), round(ny1, 4), round(nx2, 4), round(ny2, 4)],
                    }
                )
    detections.sort(key=lambda d: d["confidence"], reverse=True)
    latency_ms = round((time.perf_counter() - t0) * 1000.0, 1)
    return {
        "count": len(detections),
        "detections": detections,
        "inference_ms": latency_ms,
        "alert": "Pothole zone ahead. Slow down." if detections else None,
        "image_size": [w, h],
    }


def _decode_bytes(data: bytes) -> np.ndarray:
    if len(data) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image too large (max 10 MB).")
    arr = np.frombuffer(data, dtype=np.uint8)
    img = cv2.imdecode(arr, cv2.IMREAD_COLOR)
    if img is None:
        raise HTTPException(status_code=400, detail="Invalid image data.")
    return img


class Base64DetectRequest(BaseModel):
    image: str
    conf: float = 0.30
    iou: float = 0.45


@app.get("/")
def index() -> FileResponse:
    return FileResponse(HERE / "static" / "index.html")


@app.get("/health")
def health() -> JSONResponse:
    return JSONResponse(
        {
            "status": "ok",
            "model": MODEL_PATH.name,
            "model_exists": MODEL_PATH.is_file(),
            "runtime": f"OpenCV {cv2.__version__} DNN (no login)",
            "dataset": "RDD2022 India D40 (CC BY-SA 4.0)",
            "base_model_licence": "yolo11n.pt (AGPL-3.0, Ultralytics)",
        }
    )


@app.post("/detect")
async def detect_upload(
    file: UploadFile = File(...),
    conf: float = Form(0.30),
    iou: float = Form(0.45),
) -> JSONResponse:
    raw = await file.read()
    img = _decode_bytes(raw)
    conf_c = max(0.05, min(0.95, conf))
    iou_c = max(0.10, min(0.90, iou))
    return JSONResponse(run_detection(img, conf_thresh=conf_c, iou_thresh=iou_c))


@app.post("/detect-json")
def detect_json(payload: Base64DetectRequest) -> JSONResponse:
    raw_str = payload.image.split(",", 1)[1] if "," in payload.image else payload.image
    try:
        raw = base64.b64decode(raw_str)
    except Exception as exc:
        raise HTTPException(status_code=400, detail="Invalid base64 image.") from exc
    img = _decode_bytes(raw)
    conf_c = max(0.05, min(0.95, payload.conf))
    iou_c = max(0.10, min(0.90, payload.iou))
    return JSONResponse(run_detection(img, conf_thresh=conf_c, iou_thresh=iou_c))


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=8080)
