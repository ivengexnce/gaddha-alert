"""Minimal zero-dependency Open Location Code (Plus Code) encoder.

Spec: base-20 alphabet, 10 significant digits (~14 m x 14 m cell, standard Plus Code),
with optional 11th refinement digit (~2.8 m x 3.5 m). Zero network calls, zero keys.
"""
from __future__ import annotations

_ALPHABET = "23456789CFGHJMPQRVWX"
_PAIR_RESOLUTIONS = (20.0, 1.0, 0.05, 0.0025, 0.000125)
_SEPARATOR = "+"
_SEPARATOR_POS = 8


def encode_plus_code(lat: float, lon: float, code_length: int = 10) -> str:
    """Encode WGS-84 (lat, lon) to a full Plus Code string (e.g. '6PH57VP3+PR')."""
    lat = max(-90.0, min(90.0, float(lat)))
    if lat == 90.0:
        lat -= 0.000125 / 2.0
    # Normalize longitude into [-180, 180)
    lon = ((float(lon) + 180.0) % 360.0) - 180.0

    adj_lat = lat + 90.0
    adj_lon = lon + 180.0

    code: list[str] = []
    pairs = min(5, max(1, code_length // 2))
    for i in range(pairs):
        res = _PAIR_RESOLUTIONS[i]
        lat_digit = int(adj_lat // res)
        lon_digit = int(adj_lon // res)
        adj_lat -= lat_digit * res
        adj_lon -= lon_digit * res
        code.append(_ALPHABET[min(19, max(0, lat_digit))])
        code.append(_ALPHABET[min(19, max(0, lon_digit))])
        if len(code) == _SEPARATOR_POS:
            code.append(_SEPARATOR)

    if len(code) < _SEPARATOR_POS:
        code.extend("0" * (_SEPARATOR_POS - len(code)))
        code.append(_SEPARATOR)

    if code_length >= 11:
        res_lat = _PAIR_RESOLUTIONS[-1] / 5.0
        res_lon = _PAIR_RESOLUTIONS[-1] / 4.0
        row = min(4, max(0, int(adj_lat // res_lat)))
        col = min(3, max(0, int(adj_lon // res_lon)))
        code.append(_ALPHABET[row * 4 + col])

    return "".join(code)
