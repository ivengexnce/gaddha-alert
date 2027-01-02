"""Navigation helpers: OSM Nominatim geocode, OSRM turn-by-turn routing,
corridor pothole matching, and privacy-gated blurred report media storage.

Zero paid API keys required. External geocoding/routing calls degrade cleanly
with honest fallback messages when offline.
"""
from __future__ import annotations

import json
import math
import pathlib
import urllib.parse
import urllib.request
import uuid
from typing import Any

from .geo import haversine_m
from .plus_code import encode_plus_code

ALLOWED_IMAGE_MIMES: dict[str, str] = {
    "image/jpeg": ".jpg",
    "image/jpg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
}
MAX_IMAGE_BYTES = 5 * 1024 * 1024  # 5 MB
UPLOADS_DIR = pathlib.Path(__file__).resolve().parent.parent / "uploads"


def geocode_place(query: str, limit: int = 5, timeout_s: float = 5.0) -> dict[str, Any]:
    q = query.strip()
    if len(q) < 2:
        return {"items": [], "source": "nominatim_osm"}
    params = urllib.parse.urlencode(
        {"q": q, "format": "jsonv2", "limit": str(limit), "addressdetails": "1"}
    )
    url = f"https://nominatim.openstreetmap.org/search?{params}"
    req = urllib.request.Request(
        url, headers={"User-Agent": "GaddhaAlertPrototype/0.1 (road-safety-demo)"}
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            raw = json.loads(resp.read().decode("utf-8"))
        items = [
            {
                "display_name": row.get("display_name", q),
                "lat": float(row["lat"]),
                "lon": float(row["lon"]),
                "type": row.get("type"),
                "road_name": (row.get("address") or {}).get("road") or row.get("name"),
            }
            for row in raw
        ]
        return {"items": items, "source": "nominatim_osm", "offline": False}
    except Exception as exc:
        return {
            "items": [],
            "source": "nominatim_unavailable",
            "offline": True,
            "message": f"Search unavailable ({type(exc).__name__}).",
        }


def _point_to_segment_projection(
    plat: float, plon: float, alat: float, alon: float, blat: float, blon: float
) -> tuple[float, float]:
    """Equirectangular local projection returning (perp_dist_m, along_seg_m)."""
    cos_lat = max(math.cos(math.radians(plat)), 0.01)
    mx = (plon - alon) * 111_000.0 * cos_lat
    my = (plat - alat) * 111_000.0
    dx = (blon - alon) * 111_000.0 * cos_lat
    dy = (blat - alat) * 111_000.0
    seg_len_sq = dx * dx + dy * dy
    if seg_len_sq < 1e-6:
        return math.hypot(mx, my), 0.0
    t = max(0.0, min(1.0, (mx * dx + my * dy) / seg_len_sq))
    cx = t * dx
    cy = t * dy
    seg_len = math.sqrt(seg_len_sq)
    return math.hypot(mx - cx, my - cy), t * seg_len


def _severity_weight(severity: str | None) -> int:
    return {"critical": 4, "high": 3, "medium": 2, "low": 1}.get(str(severity or "low"), 1)


def find_hazards_along_route(
    polyline: list[list[float]],  # [[lat, lon], ...]
    potholes: list[dict[str, Any]],
    corridor_m: float = 35.0,
) -> list[dict[str, Any]]:
    """Return non-repaired potholes within `corridor_m` of route polyline, ordered by route distance."""
    if len(polyline) < 2 or not potholes:
        return []

    cum_m = [0.0]
    for i in range(1, len(polyline)):
        cum_m.append(
            cum_m[-1]
            + haversine_m(polyline[i - 1][0], polyline[i - 1][1], polyline[i][0], polyline[i][1])
        )

    matched: list[dict[str, Any]] = []
    for p in potholes:
        if p.get("status") == "repaired":
            continue
        plat, plon = float(p["lat"]), float(p["lon"])
        best_dist = float("inf")
        best_along_m = 0.0
        for i in range(len(polyline) - 1):
            a_lat, a_lon = polyline[i]
            b_lat, b_lon = polyline[i + 1]
            d, along_seg = _point_to_segment_projection(plat, plon, a_lat, a_lon, b_lat, b_lon)
            if d < best_dist:
                best_dist = d
                best_along_m = cum_m[i] + along_seg
        if best_dist <= corridor_m:
            matched.append(
                {
                    **p,
                    "plus_code": p.get("plus_code") or encode_plus_code(plat, plon),
                    "distance_from_start_m": round(best_along_m, 1),
                    "distance_from_route_m": round(best_dist, 1),
                }
            )
    matched.sort(key=lambda item: item["distance_from_start_m"])
    return matched


def _format_instruction(step: dict[str, Any]) -> str:
    man = step.get("maneuver") or {}
    mtype = str(man.get("type", "continue")).replace("_", " ").capitalize()
    mod = man.get("modifier")
    name = step.get("name") or ""
    if mtype == "Arrive":
        return "Arrive at destination"
    if mtype == "Depart":
        return f"Head {mod} on {name}".strip() if mod and name else (f"Start on {name}" if name else "Start route")
    if mod and name:
        return f"{mtype} {mod} onto {name}"
    if name:
        return f"{mtype} onto {name}"
    return f"{mtype} {mod}".strip() if mod else mtype


def _parse_osrm_route(
    rt: dict[str, Any],
    start_lat: float,
    start_lon: float,
    osrm_profile: str,
    potholes: list[dict[str, Any]],
    index: int,
) -> dict[str, Any]:
    coords = rt["geometry"]["coordinates"]  # [lon, lat]
    polyline = [[float(c[1]), float(c[0])] for c in coords]
    steps: list[dict[str, Any]] = []
    for leg in rt.get("legs") or []:
        for st in leg.get("steps") or []:
            loc = (st.get("maneuver") or {}).get("location") or [start_lon, start_lat]
            steps.append(
                {
                    "instruction": _format_instruction(st),
                    "road_name": st.get("name") or "",
                    "distance_m": round(float(st.get("distance", 0.0)), 1),
                    "duration_s": round(float(st.get("duration", 0.0)), 1),
                    "maneuver_type": (st.get("maneuver") or {}).get("type", "continue"),
                    "modifier": (st.get("maneuver") or {}).get("modifier"),
                    "lat": float(loc[1]),
                    "lon": float(loc[0]),
                }
            )
    hazards = find_hazards_along_route(polyline, potholes)
    hazard_score = sum(_severity_weight(h.get("severity")) for h in hazards)
    rating = "caution" if len(hazards) >= 3 else ("moderate" if hazards else "clear")
    return {
        "route_index": index,
        "label": "Fastest" if index == 0 else f"Alt {index}",
        "source": "osrm_live",
        "profile": osrm_profile,
        "distance_m": round(float(rt.get("distance", 0.0)), 1),
        "duration_s": round(float(rt.get("duration", 0.0)), 1),
        "polyline": polyline,
        "steps": steps,
        "hazards": hazards,
        "hazard_count": len(hazards),
        "hazard_score": hazard_score,
        "road_condition": rating,
    }


def _label_route_alternatives(parsed: list[dict[str, Any]]) -> list[dict[str, Any]]:
    if not parsed:
        return parsed
    fastest = min(parsed, key=lambda r: r["duration_s"])
    safest = min(parsed, key=lambda r: (r["hazard_score"], r["hazard_count"], r["duration_s"]))
    for i, r in enumerate(parsed):
        if r is safest and r is fastest and len(parsed) > 1:
            r["label"] = "Fastest · Fewest potholes"
        elif r is fastest:
            r["label"] = "Fastest"
        elif r is safest and (r["hazard_score"] < fastest["hazard_score"] or r["hazard_count"] < fastest["hazard_count"]):
            r["label"] = "Fewest potholes"
        else:
            r["label"] = f"Alt {i + 1}"
    return parsed


def compute_route(
    start_lat: float,
    start_lon: float,
    end_lat: float,
    end_lon: float,
    potholes: list[dict[str, Any]],
    profile: str = "driving",
    timeout_s: float = 6.0,
) -> dict[str, Any]:
    osrm_profile = "cycling" if profile == "scooter" or profile == "cycling" else "driving"
    url = (
        f"https://router.project-osrm.org/route/v1/{osrm_profile}/"
        f"{start_lon:.6f},{start_lat:.6f};{end_lon:.6f},{end_lat:.6f}"
        f"?overview=full&geometries=geojson&steps=true&alternatives=true"
    )
    req = urllib.request.Request(
        url, headers={"User-Agent": "GaddhaAlertPrototype/0.1 (road-safety-demo)"}
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        routes = (data.get("routes") or [])[:3]
        if not routes:
            raise ValueError("No route found")
        parsed = _label_route_alternatives(
            [_parse_osrm_route(rt, start_lat, start_lon, osrm_profile, potholes, i) for i, rt in enumerate(routes)]
        )
        primary = dict(parsed[0])
        primary["destination_plus_code"] = encode_plus_code(end_lat, end_lon)
        primary["alternatives"] = parsed
        return primary
    except Exception as exc:
        # Honest straight-line fallback clearly tagged offline_fallback
        fallback_line = [[start_lat, start_lon], [end_lat, end_lon]]
        dist = haversine_m(start_lat, start_lon, end_lat, end_lon)
        est_speed_ms = 6.5 if osrm_profile == "cycling" else 8.3
        hazards = find_hazards_along_route(fallback_line, potholes, corridor_m=60.0)
        hazard_score = sum(_severity_weight(h.get("severity")) for h in hazards)
        fallback = {
            "route_index": 0,
            "label": "Offline preview",
            "source": "offline_fallback",
            "profile": osrm_profile,
            "distance_m": round(dist, 1),
            "duration_s": round(dist / est_speed_ms, 1),
            "polyline": fallback_line,
            "steps": [
                {
                    "instruction": "Live routing unavailable — follow straight-line bearing to destination",
                    "road_name": "",
                    "distance_m": round(dist, 1),
                    "duration_s": round(dist / est_speed_ms, 1),
                    "maneuver_type": "depart",
                    "modifier": None,
                    "lat": start_lat,
                    "lon": start_lon,
                },
                {
                    "instruction": "Arrive at destination",
                    "road_name": "",
                    "distance_m": 0.0,
                    "duration_s": 0.0,
                    "maneuver_type": "arrive",
                    "modifier": None,
                    "lat": end_lat,
                    "lon": end_lon,
                },
            ],
            "hazards": hazards,
            "hazard_count": len(hazards),
            "hazard_score": hazard_score,
            "road_condition": "caution" if len(hazards) >= 3 else ("moderate" if hazards else "clear"),
            "fallback_reason": f"OSRM unavailable ({type(exc).__name__})",
        }
        return {
            **fallback,
            "destination_plus_code": encode_plus_code(end_lat, end_lon),
            "alternatives": [fallback],
        }


def _matches_magic_bytes(content: bytes, mime: str) -> bool:
    if mime in {"image/jpeg", "image/jpg"}:
        return content.startswith(b"\xff\xd8\xff")
    if mime == "image/png":
        return content.startswith(b"\x89PNG\r\n\x1a\n")
    if mime == "image/webp":
        return len(content) >= 12 and content[:4] == b"RIFF" and content[8:12] == b"WEBP"
    return False


def save_report_image(
    report_id: str,
    content: bytes,
    content_type: str,
) -> tuple[str, str]:
    """Validate UUID, MIME, binary signature, and size before persisting under uploads/."""
    try:
        safe_id = str(uuid.UUID(report_id))
    except ValueError as exc:
        raise ValueError("Invalid report_id UUID.") from exc
    mime = content_type.split(";", 1)[0].strip().lower()
    if mime not in ALLOWED_IMAGE_MIMES:
        raise ValueError(f"Unsupported image MIME type: {mime}. Allowed: JPEG, PNG, WebP.")
    if len(content) == 0:
        raise ValueError("Empty image upload.")
    if len(content) > MAX_IMAGE_BYTES:
        raise OverflowError("Image exceeds maximum allowed size of 5 MB.")
    if not _matches_magic_bytes(content, mime):
        raise ValueError("File signature does not match declared image MIME type.")
    UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
    ext = ALLOWED_IMAGE_MIMES[mime]
    filename = f"{safe_id}{ext}"
    target = (UPLOADS_DIR / filename).resolve()
    if target.parent != UPLOADS_DIR.resolve():
        raise ValueError("Invalid storage path.")
    target.write_bytes(content)
    return filename, mime
