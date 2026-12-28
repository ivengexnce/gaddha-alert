"""Automatic road classification & department routing engine.

Classifies incoming reports into:
  - national_highway  (NH / Expressway -> NHAI Highway, Simulated)
  - state_highway     (SH -> State PWD, Simulated)
  - city_road         (Municipal corporation arterial -> BMC/Municipal, Simulated)
  - urban_road        (Urban street/link -> Urban Local Body, Simulated)
  - suburban_road     (Suburban/colony/ward road -> Suburban Authority, Simulated)
  - village_road      (Rural/gram panchayat road -> Gram Panchayat / ZP, Simulated)
  - unknown           (Unclassified -> Manual Review Queue)

Honesty rule:
  No government GIS API is assumed. Offline classification uses transparent
  keyword rules + sample corridor bounding boxes (tagged `corridor_rule_sim`).
  Optional reverse lookup (`lookup_osm_road`) queries OpenStreetMap Nominatim
  only when explicitly requested by a user/officer, with strict timeout and
  graceful fallback.
"""
from __future__ import annotations

import json
import re
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any

ROAD_CLASSES: list[dict[str, Any]] = [
    {
        "key": "national_highway",
        "label": "National Highway",
        "short_label": "NH",
        "color": "#2563EB",
        "bg_light": "#DBEAFE",
        "bg_dark": "#172554",
        "department_id": "ro-nhai",
        "department_code": "NHAI_SIM",
        "department_name": "NHAI Highway (Simulated)",
        "owner_type": "nhai_sim",
        "sla_target": "24–48 h (unverified note)",
    },
    {
        "key": "state_highway",
        "label": "State Highway",
        "short_label": "SH",
        "color": "#15803D",
        "bg_light": "#DCFCE7",
        "bg_dark": "#052E16",
        "department_id": "ro-pwd",
        "department_code": "PWD_SIM",
        "department_name": "State PWD (Simulated)",
        "owner_type": "state_pwd_sim",
        "sla_target": "24–48 h (unverified note)",
    },
    {
        "key": "city_road",
        "label": "City Road",
        "short_label": "CITY",
        "color": "#0F766E",
        "bg_light": "#CCFBF1",
        "bg_dark": "#134E4A",
        "department_id": "ro-bmc",
        "department_code": "BMC_SIM",
        "department_name": "BMC Municipal (Simulated)",
        "owner_type": "municipal_sim",
        "sla_target": "48–72 h (target)",
    },
    {
        "key": "urban_road",
        "label": "Urban Road",
        "short_label": "URB",
        "color": "#7C3AED",
        "bg_light": "#EDE9FE",
        "bg_dark": "#2E1065",
        "department_id": "ro-urban",
        "department_code": "URBAN_SIM",
        "department_name": "Urban Local Body (Simulated)",
        "owner_type": "municipal_sim",
        "sla_target": "3–5 days (target)",
    },
    {
        "key": "suburban_road",
        "label": "Suburban Road",
        "short_label": "SUB",
        "color": "#EA580C",
        "bg_light": "#FFEDD5",
        "bg_dark": "#431407",
        "department_id": "ro-suburban",
        "department_code": "SUB_SIM",
        "department_name": "Suburban Ward / MMRDA (Simulated)",
        "owner_type": "local_body_sim",
        "sla_target": "5–7 days (target)",
    },
    {
        "key": "village_road",
        "label": "Village Road",
        "short_label": "VIL",
        "color": "#65A30D",
        "bg_light": "#ECFCCB",
        "bg_dark": "#1A2E05",
        "department_id": "ro-village",
        "department_code": "ZP_SIM",
        "department_name": "Gram Panchayat / ZP (Simulated)",
        "owner_type": "local_body_sim",
        "sla_target": "7–15 days (target)",
    },
    {
        "key": "unknown",
        "label": "Unclassified",
        "short_label": "?",
        "color": "#64748B",
        "bg_light": "#F1F5F9",
        "bg_dark": "#1E293B",
        "department_id": None,
        "department_code": "MANUAL",
        "department_name": "Manual Review Queue",
        "owner_type": "manual_review",
        "sla_target": "Pending routing",
    },
]

ROAD_CLASS_MAP: dict[str, dict[str, Any]] = {rc["key"]: rc for rc in ROAD_CLASSES}
ROAD_CLASS_KEYS = tuple(ROAD_CLASS_MAP.keys())

_KEYWORD_RULES: list[tuple[str, re.Pattern[str], float]] = [
    (
        "national_highway",
        re.compile(
            r"\b(nh[\s-]?\d+|national\s+highway|expressway|express\s+hwy|eeh|weh|mumbai[\s-]pune\s+exp|golden\s+quad)\b",
            re.I,
        ),
        0.92,
    ),
    (
        "state_highway",
        re.compile(
            r"\b(sh[\s-]?\d+|state\s+highway|state\s+hwy|jvlr|sion[\s-]panvel|ghodbunder)\b",
            re.I,
        ),
        0.88,
    ),
    (
        "village_road",
        re.compile(
            r"\b(village|gram|panchayat|gaon|kheda|taluka|rural|farm\s+road|pmgsy|zilla\s+parishad|zp\s+road)\b",
            re.I,
        ),
        0.86,
    ),
    (
        "suburban_road",
        re.compile(
            r"\b(suburb|suburban|colony|sector|phase\s+\d+|layout|township|enclave|extension|extn|ward\s+link)\b",
            re.I,
        ),
        0.80,
    ),
    (
        "city_road",
        re.compile(
            r"\b(bmc|municipal|corporation|flyover|junction|circle|chowk|main\s+road|lbs\s+marg|sv\s+road|bkc|ring\s+road)\b",
            re.I,
        ),
        0.82,
    ),
    (
        "urban_road",
        re.compile(
            r"\b(avenue|boulevard|street|lane|marg|rd\b|road\b|cross|market\s+rd|station\s+rd|link\s+road)\b",
            re.I,
        ),
        0.72,
    ),
]

# Sample corridor bounding boxes around Mumbai Metropolitan Region for dev/prototype routing.
# Tagged `corridor_rule_sim` — replace with PostGIS official jurisdiction polygons in production.
_SAMPLE_CORRIDORS: list[tuple[float, float, float, float, str, str, float]] = [
    # (min_lat, max_lat, min_lon, max_lon, road_class, label, confidence)
    (19.0750, 19.0762, 72.8758, 72.8778, "national_highway", "Eastern Express Hwy Corridor (Sim)", 0.78),
    (19.0774, 19.0789, 72.8780, 72.8805, "state_highway", "State Hwy Connector (Sim)", 0.75),
    (19.0762, 19.0774, 72.8770, 72.8786, "city_road", "Municipal City Arterial (Sim)", 0.76),
    (19.0736, 19.0750, 72.8752, 72.8774, "urban_road", "Urban Link Street (Sim)", 0.73),
    (19.0789, 19.0815, 72.8740, 72.8795, "suburban_road", "Suburban Ward Road (Sim)", 0.72),
    (19.0715, 19.0736, 72.8785, 72.8835, "village_road", "Rural / Village Approach (Sim)", 0.70),
]


@dataclass(frozen=True)
class ClassificationResult:
    road_class: str
    road_name: str | None
    road_color: str
    road_label: str
    department_id: str | None
    department_name: str
    needs_manual_owner_review: bool
    classification_source: str
    classification_confidence: float

    def to_dict(self) -> dict[str, Any]:
        return {
            "road_class": self.road_class,
            "road_name": self.road_name,
            "road_color": self.road_color,
            "road_label": self.road_label,
            "department_id": self.department_id,
            "department_name": self.department_name,
            "needs_manual_owner_review": self.needs_manual_owner_review,
            "classification_source": self.classification_source,
            "classification_confidence": round(self.classification_confidence, 2),
        }


def _make_result(
    road_class: str,
    road_name: str | None,
    source: str,
    confidence: float,
) -> ClassificationResult:
    meta = ROAD_CLASS_MAP.get(road_class, ROAD_CLASS_MAP["unknown"])
    key = meta["key"]
    return ClassificationResult(
        road_class=key,
        road_name=road_name,
        road_color=meta["color"],
        road_label=meta["label"],
        department_id=meta["department_id"],
        department_name=meta["department_name"],
        needs_manual_owner_review=key == "unknown",
        classification_source=source,
        classification_confidence=confidence,
    )


def classify_road(
    lat: float,
    lon: float,
    road_name_hint: str | None = None,
    road_class_hint: str | None = None,
) -> ClassificationResult:
    """Deterministic, fast, offline-safe classification for ingest & preview."""
    clean_name = road_name_hint.strip() if road_name_hint else None

    if road_class_hint and road_class_hint in ROAD_CLASS_MAP and road_class_hint != "unknown":
        return _make_result(road_class_hint, clean_name, "hint_rule", 0.90)

    if clean_name:
        for rclass, pattern, conf in _KEYWORD_RULES:
            if pattern.search(clean_name):
                return _make_result(rclass, clean_name, "hint_rule", conf)

    for min_lat, max_lat, min_lon, max_lon, rclass, label, conf in _SAMPLE_CORRIDORS:
        if min_lat <= lat <= max_lat and min_lon <= lon <= max_lon:
            return _make_result(rclass, clean_name or label, "corridor_rule_sim", conf)

    return _make_result("unknown", clean_name, "unclassified", 0.0)


def _osm_highway_to_road_class(highway_type: str | None, place_text: str) -> str:
    hw = (highway_type or "").lower()
    if hw in {"motorway", "motorway_link", "trunk", "trunk_link"}:
        return "national_highway"
    if hw in {"primary", "primary_link"}:
        return "state_highway"
    if hw in {"secondary", "secondary_link"}:
        return "city_road"
    if hw in {"tertiary", "tertiary_link", "living_street", "pedestrian"}:
        return "urban_road"
    if hw in {"residential"}:
        if re.search(r"village|gram|rural|taluka", place_text, re.I):
            return "village_road"
        return "suburban_road"
    if hw in {"unclassified", "track", "service"}:
        return "village_road"
    return "unknown"


def lookup_osm_road(lat: float, lon: float, timeout_s: float = 4.0) -> dict[str, Any]:
    """Optional live OpenStreetMap Nominatim lookup (called only on demand)."""
    qs = urllib.parse.urlencode(
        {"lat": f"{lat:.6f}", "lon": f"{lon:.6f}", "format": "jsonv2", "zoom": "18", "addressdetails": "1"}
    )
    url = f"https://nominatim.openstreetmap.org/reverse?{qs}"
    req = urllib.request.Request(url, headers={"User-Agent": "GaddhaAlertPrototype/0.1 (road-safety-demo)"})
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
        addr = payload.get("address") or {}
        road_name = addr.get("road") or payload.get("name") or addr.get("suburb")
        hw_type = payload.get("type") if payload.get("category") == "highway" else None
        place_text = " ".join(str(addr.get(k, "")) for k in ("village", "hamlet", "town", "suburb", "city", "county"))
        rclass = _osm_highway_to_road_class(hw_type, place_text)
        if rclass == "unknown" and road_name:
            fallback = classify_road(lat, lon, road_name_hint=road_name)
            return {
                **fallback.to_dict(),
                "display_name": payload.get("display_name"),
                "osm_type": hw_type,
                "live_lookup": True,
            }
        res = _make_result(rclass, road_name, "osm_reverse" if rclass != "unknown" else "unclassified", 0.84 if rclass != "unknown" else 0.0)
        return {
            **res.to_dict(),
            "display_name": payload.get("display_name"),
            "osm_type": hw_type,
            "live_lookup": True,
        }
    except Exception as exc:
        fallback = classify_road(lat, lon)
        return {
            **fallback.to_dict(),
            "display_name": None,
            "osm_type": None,
            "live_lookup": False,
            "fallback_reason": f"Live OSM lookup unavailable ({type(exc).__name__}); used offline rule.",
        }


def snap_to_nearest_road(lat: float, lon: float, timeout_s: float = 4.0) -> dict[str, Any]:
    """Snap a GPS coordinate onto the nearest drivable OSM road centerline via OSRM.

    Returns both original (raw) and snapped coordinates honestly, never fabricating
    a match when the routing service is unreachable.
    """
    url = f"https://router.project-osrm.org/nearest/v1/driving/{lon:.6f},{lat:.6f}?number=1"
    req = urllib.request.Request(url, headers={"User-Agent": "GaddhaAlertPrototype/0.1 (road-safety-demo)"})
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
        waypoints = payload.get("waypoints") or []
        if not waypoints:
            return {
                "snapped": False,
                "raw_lat": lat,
                "raw_lon": lon,
                "lat": lat,
                "lon": lon,
                "distance_m": 0.0,
                "road_name": None,
                "source": "osrm_no_match",
            }
        wp = waypoints[0]
        slon, slat = wp["location"]
        return {
            "snapped": True,
            "raw_lat": lat,
            "raw_lon": lon,
            "lat": float(slat),
            "lon": float(slon),
            "distance_m": round(float(wp.get("distance", 0.0)), 2),
            "road_name": wp.get("name") or None,
            "source": "osrm_osm_nearest",
        }
    except Exception as exc:
        return {
            "snapped": False,
            "raw_lat": lat,
            "raw_lon": lon,
            "lat": lat,
            "lon": lon,
            "distance_m": 0.0,
            "road_name": None,
            "source": "fallback_raw",
            "fallback_reason": f"Road snapping unavailable ({type(exc).__name__}); kept raw GPS.",
        }


def auto_classify_and_route(
    lat: float,
    lon: float,
    road_name_hint: str | None = None,
    road_class_hint: str | None = None,
    use_live_map_match: bool = False,
) -> tuple[float, float, ClassificationResult]:
    """Full automated road classification & department routing pipeline.

    1. Runs fast deterministic keyword/corridor rules first.
    2. When `use_live_map_match=True` and class is still `unknown` (or name missing),
       snaps to the nearest real OSM road via OSRM and checks OSM Nominatim `highway` tag.
    Returns `(effective_lat, effective_lon, ClassificationResult)`.
    """
    eff_lat, eff_lon = lat, lon
    fast = classify_road(lat, lon, road_name_hint=road_name_hint, road_class_hint=road_class_hint)
    if not use_live_map_match or (fast.road_class != "unknown" and fast.road_name):
        return eff_lat, eff_lon, fast

    snap = snap_to_nearest_road(lat, lon)
    if snap.get("snapped"):
        eff_lat, eff_lon = float(snap["lat"]), float(snap["lon"])
        road_name_hint = road_name_hint or snap.get("road_name")

    if fast.road_class == "unknown":
        live = lookup_osm_road(eff_lat, eff_lon)
        if live.get("road_class") and live["road_class"] != "unknown":
            return (
                eff_lat,
                eff_lon,
                _make_result(
                    live["road_class"],
                    live.get("road_name") or road_name_hint,
                    "auto_osrm_osm" if snap.get("snapped") else "osm_reverse",
                    float(live.get("classification_confidence", 0.84)),
                ),
            )
        if road_name_hint:
            hint_res = classify_road(eff_lat, eff_lon, road_name_hint=road_name_hint)
            if hint_res.road_class != "unknown":
                return eff_lat, eff_lon, hint_res

    return eff_lat, eff_lon, fast
