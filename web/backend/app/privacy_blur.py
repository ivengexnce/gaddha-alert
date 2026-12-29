"""Honest server-side privacy blur gate for uploaded report images.

Design rules:
  - Never blur the bottom pothole region (destroys road-damage evidence).
  - Never blur the entire image with Pillow (destroys pothole evidence).
  - Only report `blurred_server` when actual OpenCV face + plate cascades run.
  - Otherwise return `pending` so GET /api/v1/reports/{id}/image blocks access (403).
"""
from __future__ import annotations

import pathlib


def attempt_server_blur(image_path: pathlib.Path) -> str:
    """Returns 'blurred_server' when face & plate cascades run, else 'pending' or 'failed'."""
    try:
        import cv2  # type: ignore
    except ImportError:
        return "pending"

    if not hasattr(cv2, "CascadeClassifier") or not hasattr(cv2, "data"):
        # OpenCV 5.x removed CascadeClassifier; fail closed until ONNX face+plate models are wired.
        return "pending"

    try:
        img = cv2.imread(str(image_path))
        if img is None:
            return "failed"

        face_xml = pathlib.Path(cv2.data.haarcascades) / "haarcascade_frontalface_default.xml"
        plate_xml = pathlib.Path(cv2.data.haarcascades) / "haarcascade_russian_plate_number.xml"
        if not face_xml.is_file() or not plate_xml.is_file():
            # Do not claim complete face+plate anonymisation if either detector is absent.
            return "pending"

        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        for cascade_path, scale, neighbors, min_size in (
            (face_xml, 1.1, 4, (24, 24)),
            (plate_xml, 1.1, 3, (30, 12)),
        ):
            boxes = cv2.CascadeClassifier(str(cascade_path)).detectMultiScale(
                gray,
                scaleFactor=scale,
                minNeighbors=neighbors,
                minSize=min_size,
            )
            for (x, y, w, h) in boxes:
                roi = img[y : y + h, x : x + w]
                if roi.size > 0:
                    img[y : y + h, x : x + w] = cv2.GaussianBlur(roi, (51, 51), 30)

        if not cv2.imwrite(str(image_path), img):
            return "failed"
        return "blurred_server"
    except Exception:
        return "failed"
