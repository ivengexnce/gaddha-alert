"""Pydantic v2 request/response contracts matching /api/v1 specification."""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, Field, field_validator

ReportSource = Literal["camera", "jolt", "manual", "both"]
RoadClass = Literal[
    "national_highway",
    "state_highway",
    "city_road",
    "urban_road",
    "suburban_road",
    "village_road",
    "unknown",
]
PotholeStatus = Literal[
    "pending",
    "confirmed",
    "reported",
    "in_repair",
    "awaiting_verification",
    "repaired",
    "reopened",
]
UserRole = Literal["rider", "driver", "officer", "admin"]
DeviceKind = Literal["phone_prototype", "external_pi", "simulator"]


class LoginRequest(BaseModel):
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=1, max_length=256)


class ReportIn(BaseModel):
    report_id: UUID
    device_id: UUID
    captured_at: datetime
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    gps_accuracy_m: float = Field(ge=0)
    heading_deg: float | None = Field(default=None, ge=0, lt=360)
    speed_kmph: float | None = Field(default=None, ge=0)
    confidence: float = Field(ge=0, le=1)
    depth_estimate_cm: float | None = Field(default=None, gt=0, lt=200)
    source: ReportSource
    blur_status: Literal["blurred_on_device", "blurred_server", "no_image"] = "no_image"
    road_name_hint: str | None = Field(default=None, max_length=160)
    road_class_hint: RoadClass | None = None
    is_sample: bool = False

    @field_validator("captured_at")
    @classmethod
    def check_not_future(cls, v: datetime) -> datetime:
        ts = v if v.tzinfo is not None else v.replace(tzinfo=timezone.utc)
        delta_s = (ts - datetime.now(timezone.utc)).total_seconds()
        if delta_s > 300:
            raise ValueError("captured_at cannot be more than 5 minutes in the future")
        return ts.astimezone(timezone.utc)


class StatusUpdateIn(BaseModel):
    status: PotholeStatus
    reason: str | None = Field(default=None, max_length=500)
    road_owner_id: UUID | str | None = None
    contractor_name: str | None = Field(default=None, max_length=120)
    warranty_end_date: str | None = Field(default=None, max_length=32)


class RoadClassOverrideIn(BaseModel):
    road_class: RoadClass
    road_name: str | None = Field(default=None, max_length=160)
    reason: str | None = Field(default=None, max_length=300)


class RepairEvidenceIn(BaseModel):
    notes: str | None = Field(default=None, max_length=500)
    storage_key: str = Field(min_length=3, max_length=300)


class DeviceCreateIn(BaseModel):
    label: str = Field(min_length=2, max_length=80)
    kind: DeviceKind = "phone_prototype"
    firmware_version: str | None = Field(default=None, max_length=40)
    model_version: str | None = Field(default=None, max_length=40)


class FlagReportIn(BaseModel):
    is_false_report: bool
    reason: str = Field(min_length=3, max_length=300)


class DeletionRequestIn(BaseModel):
    scope: str = Field(default="account_and_devices", max_length=80)
