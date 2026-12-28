"""Geographic helpers and bbox validation."""
from __future__ import annotations

import math

EARTH_RADIUS_M = 6_371_000.0
MAX_BBOX_SPAN_DEG = 5.0


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return EARTH_RADIUS_M * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def parse_bbox(raw: str) -> tuple[float, float, float, float]:
    parts = raw.split(",")
    if len(parts) != 4:
        raise ValueError("bbox must be minLon,minLat,maxLon,maxLat")
    min_lon, min_lat, max_lon, max_lat = (float(x.strip()) for x in parts)
    if not (-180 <= min_lon <= 180 and -180 <= max_lon <= 180):
        raise ValueError("longitude out of bounds")
    if not (-90 <= min_lat <= 90 and -90 <= max_lat <= 90):
        raise ValueError("latitude out of bounds")
    if min_lon >= max_lon or min_lat >= max_lat:
        raise ValueError("bbox min values must be less than max values")
    if (max_lon - min_lon) > MAX_BBOX_SPAN_DEG or (max_lat - min_lat) > MAX_BBOX_SPAN_DEG:
        raise ValueError(f"bbox span cannot exceed {MAX_BBOX_SPAN_DEG} degrees")
    return min_lon, min_lat, max_lon, max_lat


def severity_from_report(depth_cm: float | None, confidence: float) -> str:
    if depth_cm is not None:
        if depth_cm >= 12.0:
            return "critical"
        if depth_cm >= 7.0:
            return "high"
        if depth_cm >= 3.5:
            return "medium"
        return "low"
    if confidence >= 0.88:
        return "high"
    if confidence >= 0.6:
        return "medium"
    return "low"
