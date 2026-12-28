"""Server-enforced pothole lifecycle transition machine."""
from __future__ import annotations

ALLOWED_STATUS_TRANSITIONS: dict[str, set[str]] = {
    "pending": {"confirmed", "reported"},
    "confirmed": {"reported"},
    "reported": {"in_repair"},
    "in_repair": {"awaiting_verification"},
    "awaiting_verification": {"repaired", "in_repair"},
    "repaired": {"reopened"},
    "reopened": {"reported", "in_repair"},
}

ALL_STATUSES = tuple(ALLOWED_STATUS_TRANSITIONS.keys())


def can_transition(current: str, target: str) -> bool:
    if current == target:
        return False
    return target in ALLOWED_STATUS_TRANSITIONS.get(current, set())
