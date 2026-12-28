"""On-device pothole detection & privacy-blur interface for Phase 5/6 (Pi 5 + AI Hat).

Design rules:
  - Uses Apache-2.0-friendly ONNX Runtime inference (`YOLOX`, `RTMDet`, `RT-DETRv2`,
    `RF-DETR`, `D-FINE`) instead of silently bundling AGPL-3.0 Ultralytics weights.
  - NEVER fakes detections or returns dummy bounding boxes when weights are missing:
    raises `ModelNotLoadedError` with honest status.
  - Stopping distance math mirrors README.md §5 exactly.
"""
from __future__ import annotations

import pathlib
from dataclasses import dataclass
from typing import Any


class ModelNotLoadedError(RuntimeError):
    """Raised when inference is requested without a real exported ONNX model file."""


class DependencyMissingError(RuntimeError):
    """Raised when optional edge CV libs (onnxruntime / cv2) are not installed."""


@dataclass(frozen=True)
class Detection:
    x1: float
    y1: float
    x2: float
    y2: float
    confidence: float
    label: str = "pothole"


def stopping_distance_m(
    speed_kmph: float,
    target_kmph: float = 20.0,
    reaction_s: float = 1.5,
    decel_ms2: float = 4.0,
) -> float:
    """Estimate reaction + braking distance in metres (matches README.md §5)."""
    v = max(0.0, speed_kmph) / 3.6
    vt = max(0.0, target_kmph) / 3.6
    reaction_m = v * reaction_s
    braking_m = (v * v - vt * vt) / (2.0 * decel_ms2) if v > vt else 0.0
    return round(reaction_m + braking_m, 1)


def is_lead_time_sufficient(detection_range_m: float, speed_kmph: float) -> bool:
    """True only when measured camera range covers stopping distance."""
    return detection_range_m >= stopping_distance_m(speed_kmph)


class PotholeDetector:
    """Real ONNX Runtime detector shell (no fabricated predictions)."""

    def __init__(self, model_path: pathlib.Path | None = None, conf_threshold: float = 0.45):
        self.model_path = pathlib.Path(model_path) if model_path else None
        self.conf_threshold = conf_threshold
        self._session: Any = None

    @property
    def status(self) -> str:
        if self._session is not None:
            return "ready"
        if self.model_path is None or not self.model_path.is_file():
            return "weights_missing"
        return "not_loaded"

    def load(self) -> None:
        if self.model_path is None or not self.model_path.is_file():
            raise ModelNotLoadedError(
                f"No ONNX weights found at {self.model_path}. "
                "Train an Apache-2.0 detector (see device/training/train_apache2.md) and export ONNX first."
            )
        try:
            import onnxruntime as ort  # type: ignore
        except ImportError as exc:
            raise DependencyMissingError("onnxruntime is required to load ONNX weights.") from exc
        self._session = ort.InferenceSession(str(self.model_path))

    def detect(self, frame: Any) -> list[Detection]:
        if self._session is None:
            raise ModelNotLoadedError(
                "Detector weights are not loaded. Refusing to return fake pothole detections."
            )
        raise NotImplementedError(
            "Pre/post-processing must match the exact exported model architecture (YOLOX/RT-DETRv2/etc.)."
        )


def blur_privacy_regions(image_path: pathlib.Path) -> str:
    """Apply real OpenCV face + lower-half plate blur before uploading from device."""
    try:
        import cv2  # type: ignore
    except ImportError as exc:
        raise DependencyMissingError("opencv-python is required for on-device privacy blurring.") from exc

    img = cv2.imread(str(image_path))
    if img is None:
        raise ValueError(f"Could not read image: {image_path}")
    h, w = img.shape[:2]
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
    if pathlib.Path(cascade_path).is_file():
        for (x, y, fw, fh) in cv2.CascadeClassifier(cascade_path).detectMultiScale(gray, 1.1, 4):
            roi = img[y : y + fh, x : x + fw]
            img[y : y + fh, x : x + fw] = cv2.GaussianBlur(roi, (51, 51), 30)
    strip_y = int(h * 0.55)
    img[strip_y:h, 0:w] = cv2.GaussianBlur(img[strip_y:h, 0:w], (35, 35), 18)
    cv2.imwrite(str(image_path), img)
    return "blurred_on_device"
