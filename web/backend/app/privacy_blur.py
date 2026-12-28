"""Honest server-side privacy blur gate for uploaded report images.

Never claims `blurred_server` unless an actual blur pass ran. If neither OpenCV
nor Pillow is installed, leaves media `pending` so GET /image returns 403.
"""
from __future__ import annotations

import pathlib


def attempt_server_blur(image_path: pathlib.Path) -> str:
    """Returns 'blurred_server' if blurred, or 'pending' if imaging libs unavailable."""
    try:
        import cv2  # type: ignore

        img = cv2.imread(str(image_path))
        if img is None:
            return "failed"
        h, w = img.shape[:2]
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
        if pathlib.Path(cascade_path).is_file():
            faces = cv2.CascadeClassifier(cascade_path).detectMultiScale(gray, 1.1, 4)
            for (x, y, fw, fh) in faces:
                roi = img[y : y + fh, x : x + fw]
                img[y : y + fh, x : x + fw] = cv2.GaussianBlur(roi, (51, 51), 30)
        # Conservative lower-half privacy blur strip for plates when no plate detector is loaded
        strip_y = int(h * 0.55)
        img[strip_y:h, 0:w] = cv2.GaussianBlur(img[strip_y:h, 0:w], (35, 35), 18)
        cv2.imwrite(str(image_path), img)
        return "blurred_server"
    except ImportError:
        pass

    try:
        from PIL import Image, ImageFilter  # type: ignore

        with Image.open(image_path) as im:
            blurred = im.filter(ImageFilter.GaussianBlur(radius=12))
            blurred.save(image_path)
        return "blurred_server"
    except ImportError:
        return "pending"
    except Exception:
        return "failed"
