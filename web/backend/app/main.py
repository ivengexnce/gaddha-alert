"""FastAPI backend for Gaddha Alert (/api/v1)."""
from __future__ import annotations

import time
import uuid
from collections import defaultdict, deque
from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse

from .config import Settings, load_settings
from .db import Database, utc_now_iso
from .geo import parse_bbox
from .navigation import MAX_IMAGE_BYTES, UPLOADS_DIR, compute_route, geocode_place, save_report_image
from .plus_code import encode_plus_code
from .privacy_blur import attempt_server_blur
from .road_classifier import ROAD_CLASSES, ROAD_CLASS_MAP, classify_road, lookup_osm_road, snap_to_nearest_road
from .schemas import (
    DeletionRequestIn,
    DeviceCreateIn,
    FlagReportIn,
    LoginRequest,
    RepairEvidenceIn,
    ReportIn,
    RoadClassOverrideIn,
    StatusUpdateIn,
)
from .security import create_jwt, decode_jwt, generate_device_token, hash_token, verify_password
from .seed import seed_sample_data


@dataclass
class Actor:
    kind: str  # "user" | "device"
    id: str
    role: str  # "rider" | "driver" | "officer" | "admin" | "device"
    email: str | None = None


def _error(status_code: int, code: str, message: str) -> HTTPException:
    return HTTPException(
        status_code=status_code,
        detail={"error": {"code": code, "message": message, "request_id": uuid.uuid4().hex[:12]}},
    )


def create_app(settings: Settings | None = None) -> FastAPI:
    cfg = settings or load_settings()
    db = Database(cfg.database_url, cfg.merge_radius_m, cfg.max_confirm_gps_acc_m, cfg.auto_map_match)
    if cfg.allow_sample_seed:
        seed_sample_data(db)

    app = FastAPI(title="Gaddha Alert API", version="0.1.0")
    app.state.settings = cfg
    app.state.db = db
    login_failures: dict[str, deque[float]] = defaultdict(deque)
    LOGIN_MAX_FAILS = 10
    LOGIN_WINDOW_S = 60.0

    @app.middleware("http")
    async def security_headers_middleware(request: Request, call_next):
        response = await call_next(request)
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("X-Frame-Options", "DENY")
        response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
        response.headers.setdefault("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
        if request.url.path.startswith("/api/v1/auth/") or request.url.path.endswith("/image"):
            response.headers["Cache-Control"] = "no-store"
        return response

    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.allowed_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

    @app.exception_handler(HTTPException)
    async def http_exc_handler(_req: Request, exc: HTTPException):
        content = exc.detail if isinstance(exc.detail, dict) and "error" in exc.detail else {
            "error": {"code": "HTTP_ERROR", "message": str(exc.detail), "request_id": uuid.uuid4().hex[:12]}
        }
        return JSONResponse(status_code=exc.status_code, content=content)

    def get_actor(authorization: Annotated[str | None, Header()] = None) -> Actor:
        if not authorization or not authorization.startswith("Bearer "):
            raise _error(status.HTTP_401_UNAUTHORIZED, "UNAUTHENTICATED", "Bearer token required.")
        token = authorization.removeprefix("Bearer ").strip()
        if not token:
            raise _error(status.HTTP_401_UNAUTHORIZED, "UNAUTHENTICATED", "Empty bearer token.")

        payload = decode_jwt(token, cfg.jwt_secret_key)
        if payload is not None:
            with db.connect() as conn:
                user = conn.execute(
                    "SELECT id, email, role FROM users WHERE id = ? AND deleted_at IS NULL",
                    (payload.get("sub"),),
                ).fetchone()
            if user is None:
                raise _error(status.HTTP_401_UNAUTHORIZED, "INVALID_TOKEN", "User no longer active.")
            return Actor(kind="user", id=user["id"], role=user["role"], email=user["email"])

        th = hash_token(token)
        with db.connect() as conn:
            dev = conn.execute(
                "SELECT id, is_active FROM devices WHERE token_hash = ?", (th,)
            ).fetchone()
        if dev is None or not dev["is_active"]:
            raise _error(status.HTTP_401_UNAUTHORIZED, "INVALID_TOKEN", "Invalid or revoked token.")
        return Actor(kind="device", id=dev["id"], role="device")

    def require_roles(*roles: str):
        def _checker(actor: Actor = Depends(get_actor)) -> Actor:
            if actor.role not in roles:
                raise _error(status.HTTP_403_FORBIDDEN, "FORBIDDEN", "Insufficient permissions.")
            return actor
        return _checker

    @app.get("/api/v1/health")
    def health():
        return {
            "status": "ok",
            "storage_mode": db.storage_mode,
            "simulated_authority": True,
            "sample_seed_enabled": cfg.allow_sample_seed,
            "ephemeral_jwt_secret": cfg.is_ephemeral_secret,
        }

    @app.post("/api/v1/auth/login")
    def login(body: LoginRequest, request: Request):
        client_ip = request.client.host if request.client else "unknown"
        bucket_key = f"{client_ip}:{body.email.strip().lower()}"
        now_ts = time.monotonic()
        dq = login_failures[bucket_key]
        while dq and now_ts - dq[0] > LOGIN_WINDOW_S:
            dq.popleft()
        if len(dq) >= LOGIN_MAX_FAILS:
            raise _error(
                status.HTTP_429_TOO_MANY_REQUESTS,
                "RATE_LIMITED",
                "Too many failed sign-in attempts. Wait 60 seconds and retry.",
            )
        with db.connect() as conn:
            user = conn.execute(
                "SELECT * FROM users WHERE lower(email) = lower(?) AND deleted_at IS NULL",
                (body.email,),
            ).fetchone()
        if user is None or not verify_password(body.password, user["password_hash"]):
            dq.append(now_ts)
            raise _error(status.HTTP_401_UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid email or password.")
        dq.clear()
        token = create_jwt(
            {"sub": user["id"], "role": user["role"], "email": user["email"]},
            cfg.jwt_secret_key,
            cfg.jwt_expire_minutes,
        )
        return {
            "access_token": token,
            "token_type": "bearer",
            "user": {
                "id": user["id"],
                "email": user["email"],
                "full_name": user["full_name"],
                "role": user["role"],
                "is_sample": bool(user["is_sample"]),
            },
        }

    @app.post("/api/v1/auth/register-device", status_code=201)
    def register_my_device(body: DeviceCreateIn, actor: Actor = Depends(get_actor)):
        """Allow an authenticated user (rider/driver/admin) to provision their phone in-app."""
        if actor.kind != "user":
            raise _error(status.HTTP_403_FORBIDDEN, "FORBIDDEN", "User login required to register a device.")
        did = str(uuid.uuid4())
        raw_token, token_hash = generate_device_token()
        now = utc_now_iso()
        with db.connect() as conn:
            conn.execute(
                """
                INSERT INTO devices (id, owner_user_id, kind, label, token_hash, firmware_version, model_version, is_active, is_sample, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, 1, 0, ?)
                """,
                (did, actor.id, body.kind, body.label, token_hash, body.firmware_version, body.model_version, now),
            )
        return {
            "device_id": did,
            "label": body.label,
            "kind": body.kind,
            "device_token": raw_token,
            "warning": "Stored hashed server-side; save locally in app secure/preferences storage.",
        }

    @app.post("/api/v1/reports")
    def create_report(body: ReportIn, actor: Actor = Depends(get_actor)):
        if actor.role == "officer":
            raise _error(status.HTTP_403_FORBIDDEN, "FORBIDDEN", "Officers cannot submit sensor reports.")
        if actor.kind == "device" and str(body.device_id) != actor.id:
            raise _error(status.HTTP_403_FORBIDDEN, "DEVICE_MISMATCH", "device_id does not match token.")
        with db.connect() as conn:
            dev = conn.execute(
                "SELECT id, is_active FROM devices WHERE id = ?", (str(body.device_id),)
            ).fetchone()
        if dev is None or not dev["is_active"]:
            raise _error(status.HTTP_403_FORBIDDEN, "INVALID_DEVICE", "Device not registered or revoked.")

        result, is_dup = db.ingest_report(body.model_dump())
        return JSONResponse(status_code=200 if is_dup else 201, content=result)

    @app.get("/api/v1/road-classes")
    def list_road_classes():
        """Canonical road-class colors, labels & department mapping shared by App & Web."""
        return {"items": ROAD_CLASSES}

    @app.get("/api/v1/road-classify/lookup")
    def classify_location(
        lat: float = Query(ge=-90, le=90),
        lon: float = Query(ge=-180, le=180),
        road_name: str | None = Query(default=None, max_length=160),
        live: bool = Query(default=False),
        _actor: Actor = Depends(get_actor),
    ):
        if live and not road_name:
            return lookup_osm_road(lat, lon)
        return {**classify_road(lat, lon, road_name_hint=road_name).to_dict(), "live_lookup": False}

    @app.get("/api/v1/road-snap")
    def road_snap(
        lat: float = Query(ge=-90, le=90),
        lon: float = Query(ge=-180, le=180),
        _actor: Actor = Depends(get_actor),
    ):
        return snap_to_nearest_road(lat, lon)

    @app.get("/api/v1/geocode")
    def geocode(
        q: str = Query(min_length=2, max_length=160),
        limit: int = Query(default=5, ge=1, le=10),
        _actor: Actor = Depends(get_actor),
    ):
        return geocode_place(q, limit=limit)

    @app.get("/api/v1/route")
    def get_route(
        start_lat: float = Query(ge=-90, le=90),
        start_lon: float = Query(ge=-180, le=180),
        end_lat: float = Query(ge=-90, le=90),
        end_lon: float = Query(ge=-180, le=180),
        profile: str = Query(default="driving"),
        _actor: Actor = Depends(get_actor),
    ):
        with db.connect() as conn:
            rows = conn.execute(
                """
                SELECT p.*, ro.name AS road_owner_name,
                       (SELECT rm.report_id FROM reports rr
                        JOIN report_media rm ON rm.report_id = rr.report_id
                        WHERE rr.pothole_id = p.id
                          AND rm.blur_status IN ('blurred_on_device','blurred_server')
                        ORDER BY rr.captured_at DESC LIMIT 1) AS preview_report_id
                FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE p.status != 'repaired'
                """
            ).fetchall()
        potholes = [
            {
                "id": r["id"],
                "lat": r["lat"],
                "lon": r["lon"],
                "plus_code": encode_plus_code(r["lat"], r["lon"]),
                "status": r["status"],
                "severity": r["severity"],
                "road_class": r["road_class"],
                "road_name": r["road_name"],
                "road_color": ROAD_CLASS_MAP.get(r["road_class"], ROAD_CLASS_MAP["unknown"])["color"],
                "latest_confidence": r["latest_confidence"],
                "depth_estimate_cm": r["depth_estimate_cm"],
                "avg_heading_deg": r["avg_heading_deg"],
                "image_url": f"/api/v1/reports/{r['preview_report_id']}/image" if r["preview_report_id"] else None,
            }
            for r in rows
        ]
        return compute_route(start_lat, start_lon, end_lat, end_lon, potholes, profile=profile)

    @app.post("/api/v1/reports/{report_id}/image", status_code=201)
    async def upload_report_image(
        report_id: str,
        file: UploadFile = File(...),
        blur_status: str = Form(default="pending"),
        actor: Actor = Depends(get_actor),
    ):
        if actor.role == "officer":
            raise _error(status.HTTP_403_FORBIDDEN, "FORBIDDEN", "Officers cannot upload sensor report media.")
        if blur_status not in {"blurred_on_device", "blurred_server", "pending", "failed"}:
            raise _error(status.HTTP_400_BAD_REQUEST, "INVALID_BLUR_STATUS", "Invalid blur_status.")
        with db.connect() as conn:
            rep = conn.execute(
                "SELECT report_id, device_id FROM reports WHERE report_id = ?", (report_id,)
            ).fetchone()
        if rep is None:
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Report not found.")
        if actor.kind == "device" and rep["device_id"] != actor.id:
            raise _error(status.HTTP_403_FORBIDDEN, "DEVICE_MISMATCH", "report belongs to another device.")
        # Cap buffered bytes at MAX_IMAGE_BYTES + 1 to prevent unbounded RAM usage DoS
        content = await file.read(MAX_IMAGE_BYTES + 1)
        try:
            storage_key, mime = save_report_image(report_id, content, file.content_type or "")
        except OverflowError as exc:
            raise _error(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "FILE_TOO_LARGE", str(exc))
        except ValueError as exc:
            raise _error(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "INVALID_MEDIA", str(exc))
        # Security: never blindly trust client-declared `blurred_on_device` unless explicitly opted in
        # via ALLOW_TRUST_ON_DEVICE_BLUR=true (for verified hardware attestation).
        if blur_status == "blurred_on_device" and not cfg.trust_client_blur:
            blur_status = "pending"
        if blur_status == "pending":
            blur_status = attempt_server_blur(UPLOADS_DIR / storage_key)
        now = utc_now_iso()
        with db.connect() as conn:
            conn.execute(
                """
                INSERT INTO report_media (id, report_id, storage_key, mime_type, size_bytes, blur_status, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(report_id) DO UPDATE SET
                  storage_key=excluded.storage_key, mime_type=excluded.mime_type,
                  size_bytes=excluded.size_bytes, blur_status=excluded.blur_status
                """,
                (str(uuid.uuid4()), report_id, storage_key, mime, len(content), blur_status, now),
            )
            conn.execute("UPDATE reports SET blur_status = ? WHERE report_id = ?", (blur_status, report_id))
        return {
            "report_id": report_id,
            "blur_status": blur_status,
            "image_url": f"/api/v1/reports/{report_id}/image" if blur_status in {"blurred_on_device", "blurred_server"} else None,
            "size_bytes": len(content),
        }

    @app.get("/api/v1/reports/{report_id}/image")
    def get_report_image(report_id: str, _actor: Actor = Depends(get_actor)):
        with db.connect() as conn:
            media = conn.execute(
                "SELECT storage_key, mime_type, blur_status FROM report_media WHERE report_id = ?",
                (report_id,),
            ).fetchone()
        if media is None:
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "No image attached to this report.")
        if media["blur_status"] not in {"blurred_on_device", "blurred_server"}:
            raise _error(
                status.HTTP_403_FORBIDDEN,
                "MEDIA_NOT_BLURRED",
                "Image blocked until faces and number plates are blurred.",
            )
        path = (UPLOADS_DIR / media["storage_key"]).resolve()
        if path.parent != UPLOADS_DIR.resolve() or not path.is_file():
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Stored image missing.")
        return FileResponse(path, media_type=media["mime_type"])

    @app.get("/api/v1/potholes")
    def list_potholes(
        bbox: str | None = Query(default=None),
        updated_since: str | None = Query(default=None),
        status_filter: str | None = Query(default=None, alias="status"),
        road_class: str | None = Query(default=None),
        department_id: str | None = Query(default=None),
        limit: int = Query(default=200, ge=1, le=1000),
        _actor: Actor = Depends(get_actor),
    ):
        clauses = []
        params: list = []
        if bbox:
            try:
                min_lon, min_lat, max_lon, max_lat = parse_bbox(bbox)
            except ValueError as exc:
                raise _error(status.HTTP_400_BAD_REQUEST, "INVALID_BBOX", str(exc))
            clauses.append("p.lon BETWEEN ? AND ? AND p.lat BETWEEN ? AND ?")
            params.extend([min_lon, max_lon, min_lat, max_lat])
        if updated_since:
            clauses.append("p.updated_at > ?")
            params.append(updated_since)
        if status_filter:
            clauses.append("p.status = ?")
            params.append(status_filter)
        if road_class and road_class != "all":
            clauses.append("p.road_class = ?")
            params.append(road_class)
        if department_id and department_id != "all":
            if department_id == "manual_review":
                clauses.append("p.needs_manual_owner_review = 1")
            else:
                clauses.append("p.road_owner_id = ?")
                params.append(department_id)

        where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        sql = f"""
            SELECT p.*, ro.name AS road_owner_name,
                   (SELECT rm.report_id FROM reports rr
                    JOIN report_media rm ON rm.report_id = rr.report_id
                    WHERE rr.pothole_id = p.id
                      AND rm.blur_status IN ('blurred_on_device','blurred_server')
                    ORDER BY rr.captured_at DESC LIMIT 1) AS preview_report_id
            FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
            {where}
            ORDER BY p.updated_at DESC
            LIMIT ?
        """
        params.append(limit)
        with db.connect() as conn:
            rows = conn.execute(sql, params).fetchall()

        items = [
            {
                "id": r["id"],
                "lat": r["lat"],
                "lon": r["lon"],
                "plus_code": encode_plus_code(r["lat"], r["lon"]),
                "status": r["status"],
                "severity": r["severity"],
                "road_class": r["road_class"],
                "road_name": r["road_name"],
                "road_color": ROAD_CLASS_MAP.get(r["road_class"], ROAD_CLASS_MAP["unknown"])["color"],
                "classification_source": r["classification_source"],
                "classification_confidence": r["classification_confidence"],
                "road_owner_id": r["road_owner_id"],
                "road_owner_name": r["road_owner_name"],
                "needs_manual_owner_review": bool(r["needs_manual_owner_review"]),
                "distinct_device_count": r["distinct_device_count"],
                "report_count": r["report_count"],
                "latest_confidence": r["latest_confidence"],
                "depth_estimate_cm": r["depth_estimate_cm"],
                "avg_heading_deg": r["avg_heading_deg"],
                "image_url": f"/api/v1/reports/{r['preview_report_id']}/image" if r["preview_report_id"] else None,
                "simulated_complaint_ref": r["simulated_complaint_ref"],
                "contractor_name": r["contractor_name"],
                "warranty_end_date": r["warranty_end_date"],
                "is_sample": bool(r["is_sample"]),
                "created_at": r["created_at"],
                "updated_at": r["updated_at"],
            }
            for r in rows
        ]
        next_cursor = items[0]["updated_at"] if items else updated_since
        return {"items": items, "next_updated_since": next_cursor, "has_more": len(items) == limit}

    @app.get("/api/v1/potholes/{pothole_id}")
    def get_pothole(pothole_id: str, _actor: Actor = Depends(get_actor)):
        with db.connect() as conn:
            p = conn.execute(
                """
                SELECT p.*, ro.name AS road_owner_name
                FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE p.id = ?
                """,
                (pothole_id,),
            ).fetchone()
            if p is None:
                raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
            reports = conn.execute(
                """
                SELECT report_id, device_id, captured_at, lat, lon, gps_accuracy_m, speed_kmph,
                       confidence, depth_estimate_cm, source, blur_status,
                       road_class, road_name_hint, classification_source,
                       is_false_report, is_sample
                FROM reports WHERE pothole_id = ? ORDER BY captured_at DESC
                """,
                (pothole_id,),
            ).fetchall()
            history = conn.execute(
                "SELECT * FROM status_history WHERE pothole_id = ? ORDER BY created_at DESC",
                (pothole_id,),
            ).fetchall()
            evidence = conn.execute(
                "SELECT * FROM repair_evidence WHERE pothole_id = ? ORDER BY created_at DESC",
                (pothole_id,),
            ).fetchall()

        data = dict(p)
        data["plus_code"] = encode_plus_code(data["lat"], data["lon"])
        data["road_color"] = ROAD_CLASS_MAP.get(data.get("road_class", "unknown"), ROAD_CLASS_MAP["unknown"])["color"]
        data["needs_manual_owner_review"] = bool(data["needs_manual_owner_review"])
        data["is_sample"] = bool(data["is_sample"])
        blurred_rep = next(
            (r["report_id"] for r in reports if r["blur_status"] in {"blurred_on_device", "blurred_server"}),
            None,
        )
        with db.connect() as conn:
            has_media = (
                conn.execute(
                    "SELECT report_id FROM report_media WHERE report_id = ? AND blur_status IN ('blurred_on_device','blurred_server')",
                    (blurred_rep,),
                ).fetchone()
                if blurred_rep
                else None
            )
        data["image_url"] = f"/api/v1/reports/{has_media['report_id']}/image" if has_media else None
        data["reports"] = [dict(r) for r in reports]
        data["status_history"] = [dict(h) for h in history]
        ev_rows = []
        for e in evidence:
            ed = dict(e)
            sk = str(ed.get("storage_key") or "")
            ed["image_url"] = (
                f"/api/v1/repair-evidence/{ed['id']}/image"
                if sk.startswith("repairs/") and (UPLOADS_DIR / sk).is_file()
                else None
            )
            ev_rows.append(ed)
        data["repair_evidence"] = ev_rows
        return data

    @app.post("/api/v1/potholes/auto-route")
    def batch_auto_route(
        use_live: bool = Query(default=True),
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        return db.auto_route_unclassified(user_id=actor.id, use_live=use_live)

    @app.post("/api/v1/potholes/{pothole_id}/auto-route")
    def single_auto_route(
        pothole_id: str,
        use_live: bool = Query(default=True),
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        updated = db.auto_route_pothole(pothole_id, user_id=actor.id, use_live=use_live)
        if updated is None:
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
        updated["road_color"] = ROAD_CLASS_MAP.get(updated["road_class"], ROAD_CLASS_MAP["unknown"])["color"]
        updated["needs_manual_owner_review"] = bool(updated["needs_manual_owner_review"])
        updated["is_sample"] = bool(updated["is_sample"])
        return updated

    @app.patch("/api/v1/potholes/{pothole_id}/road-class")
    def patch_road_class(
        pothole_id: str,
        body: RoadClassOverrideIn,
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        updated = db.override_road_class(
            pothole_id=pothole_id,
            road_class=body.road_class,
            user_id=actor.id,
            road_name=body.road_name,
            reason=body.reason,
        )
        if updated is None:
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
        updated["road_color"] = ROAD_CLASS_MAP.get(updated["road_class"], ROAD_CLASS_MAP["unknown"])["color"]
        updated["needs_manual_owner_review"] = bool(updated["needs_manual_owner_review"])
        updated["is_sample"] = bool(updated["is_sample"])
        return updated

    @app.patch("/api/v1/potholes/{pothole_id}/status")
    def patch_status(
        pothole_id: str,
        body: StatusUpdateIn,
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        outcome, payload = db.transition_status(
            pothole_id=pothole_id,
            target_status=body.status,
            user_id=actor.id,
            reason=body.reason,
            road_owner_id=str(body.road_owner_id) if body.road_owner_id else None,
            contractor_name=body.contractor_name,
            warranty_end_date=body.warranty_end_date,
        )
        if outcome == "not_found":
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
        if outcome == "conflict":
            raise _error(status.HTTP_409_CONFLICT, "INVALID_TRANSITION", payload["message"])
        payload["road_color"] = ROAD_CLASS_MAP.get(payload.get("road_class", "unknown"), ROAD_CLASS_MAP["unknown"])["color"]
        payload["needs_manual_owner_review"] = bool(payload["needs_manual_owner_review"])
        payload["is_sample"] = bool(payload["is_sample"])
        return payload

    @app.post("/api/v1/potholes/{pothole_id}/repair-evidence", status_code=201)
    def add_repair_evidence(
        pothole_id: str,
        body: RepairEvidenceIn,
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        eid = str(uuid.uuid4())
        now = utc_now_iso()
        with db.connect() as conn:
            exists = conn.execute("SELECT id FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
            if exists is None:
                raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
            conn.execute(
                """
                INSERT INTO repair_evidence (id, pothole_id, uploaded_by, storage_key, notes, decision, created_at)
                VALUES (?, ?, ?, ?, ?, 'pending', ?)
                """,
                (eid, pothole_id, actor.id, body.storage_key, body.notes, now),
            )
        return {"id": eid, "pothole_id": pothole_id, "decision": "pending", "created_at": now}

    @app.post("/api/v1/potholes/{pothole_id}/repair-evidence/upload", status_code=201)
    async def upload_repair_evidence_photo(
        pothole_id: str,
        file: UploadFile = File(...),
        notes: str = Form(default=""),
        actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        with db.connect() as conn:
            exists = conn.execute("SELECT id FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
        if exists is None:
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Pothole not found.")
        eid = str(uuid.uuid4())
        content = await file.read(MAX_IMAGE_BYTES + 1)
        try:
            filename, mime = save_report_image(eid, content, file.content_type or "")
        except OverflowError as exc:
            raise _error(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "FILE_TOO_LARGE", str(exc))
        except ValueError as exc:
            raise _error(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "INVALID_MEDIA", str(exc))
        repairs_dir = (UPLOADS_DIR / "repairs").resolve()
        repairs_dir.mkdir(parents=True, exist_ok=True)
        src = (UPLOADS_DIR / filename).resolve()
        dst = (repairs_dir / filename).resolve()
        src.replace(dst)
        blur_status = attempt_server_blur(dst)
        storage_key = f"repairs/{filename}"
        now = utc_now_iso()
        with db.connect() as conn:
            conn.execute(
                """
                INSERT INTO repair_evidence (id, pothole_id, uploaded_by, storage_key, notes, decision, created_at)
                VALUES (?, ?, ?, ?, ?, 'pending', ?)
                """,
                (eid, pothole_id, actor.id, storage_key, notes.strip() or None, now),
            )
        return {
            "id": eid,
            "pothole_id": pothole_id,
            "storage_key": storage_key,
            "mime_type": mime,
            "size_bytes": len(content),
            "blur_status": blur_status,
            "notes": notes.strip() or None,
            "decision": "pending",
            "image_url": f"/api/v1/repair-evidence/{eid}/image",
            "created_at": now,
        }

    @app.get("/api/v1/repair-evidence/{evidence_id}/image")
    def get_repair_evidence_image(
        evidence_id: str,
        _actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        with db.connect() as conn:
            ev = conn.execute(
                "SELECT storage_key FROM repair_evidence WHERE id = ?", (evidence_id,)
            ).fetchone()
        if ev is None or not str(ev["storage_key"]).startswith("repairs/"):
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Repair photo not found.")
        path = (UPLOADS_DIR / ev["storage_key"]).resolve()
        repairs_dir = (UPLOADS_DIR / "repairs").resolve()
        if path.parent != repairs_dir or not path.is_file():
            raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Stored repair photo missing.")
        ext_mime = {".jpg": "image/jpeg", ".png": "image/png", ".webp": "image/webp"}
        return FileResponse(path, media_type=ext_mime.get(path.suffix.lower(), "application/octet-stream"))

    @app.get("/api/v1/road-owners")
    def list_road_owners(_actor: Actor = Depends(get_actor)):
        with db.connect() as conn:
            rows = conn.execute("SELECT * FROM road_owners ORDER BY name").fetchall()
        return {"items": [dict(r) for r in rows]}

    @app.get("/api/v1/devices")
    def list_devices(actor: Actor = Depends(get_actor)):
        with db.connect() as conn:
            if actor.role in {"admin", "officer"}:
                rows = conn.execute(
                    """
                    SELECT id, owner_user_id, kind, label, firmware_version, model_version,
                           battery_pct, last_temp_c, storage_free_pct, is_active, last_seen_at, is_sample, created_at
                    FROM devices ORDER BY created_at DESC
                    """
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT id, owner_user_id, kind, label, firmware_version, model_version,
                           battery_pct, last_temp_c, storage_free_pct, is_active, last_seen_at, is_sample, created_at
                    FROM devices WHERE owner_user_id = ? OR id = ? ORDER BY created_at DESC
                    """,
                    (actor.id, actor.id),
                ).fetchall()
        return {"items": [dict(r) for r in rows]}

    @app.post("/api/v1/devices", status_code=201)
    def create_device(body: DeviceCreateIn, actor: Actor = Depends(require_roles("admin"))):
        did = str(uuid.uuid4())
        raw_token, token_hash = generate_device_token()
        now = utc_now_iso()
        with db.connect() as conn:
            conn.execute(
                """
                INSERT INTO devices (id, owner_user_id, kind, label, token_hash, firmware_version, model_version, is_active, is_sample, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, 1, 0, ?)
                """,
                (did, actor.id, body.kind, body.label, token_hash, body.firmware_version, body.model_version, now),
            )
        return {
            "id": did,
            "label": body.label,
            "kind": body.kind,
            "device_token": raw_token,  # Shown once; stored hashed
            "warning": "Store this token securely. It will not be shown again.",
        }

    @app.post("/api/v1/devices/{device_id}/revoke")
    def revoke_device(device_id: str, _actor: Actor = Depends(require_roles("admin"))):
        with db.connect() as conn:
            res = conn.execute("UPDATE devices SET is_active = 0 WHERE id = ?", (device_id,))
            if res.rowcount == 0:
                raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Device not found.")
        return {"id": device_id, "is_active": False}

    @app.get("/api/v1/reports")
    def list_reports(
        limit: int = Query(default=100, ge=1, le=500),
        _actor: Actor = Depends(require_roles("officer", "admin")),
    ):
        with db.connect() as conn:
            rows = conn.execute(
                """
                SELECT r.*, d.label AS device_label
                FROM reports r LEFT JOIN devices d ON d.id = r.device_id
                ORDER BY r.received_at DESC LIMIT ?
                """,
                (limit,),
            ).fetchall()
        return {"items": [dict(r) for r in rows]}

    @app.get("/api/v1/public/reports/{report_id}/status")
    def public_report_status(report_id: str):
        """Read-only, zero-PII status lookup by Report ID (no login required)."""
        try:
            normalized = str(uuid.UUID(report_id))
        except ValueError:
            raise _error(status.HTTP_400_BAD_REQUEST, "INVALID_REPORT_ID", "report_id must be a valid UUID.")

        with db.connect() as conn:
            row = conn.execute(
                """
                SELECT r.report_id, r.pothole_id, r.source, r.captured_at, r.is_sample AS report_is_sample,
                       r.road_name_hint, p.lat, p.lon, p.status, p.severity, p.road_class,
                       p.simulated_complaint_ref, p.report_count, p.distinct_device_count,
                       p.updated_at, p.is_sample, ro.name AS road_owner_name
                FROM reports r
                JOIN potholes p ON p.id = r.pothole_id
                LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE r.report_id = ?
                """,
                (normalized,),
            ).fetchone()
            if row is None:
                raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "No report found for that Report ID.")
            history = conn.execute(
                "SELECT to_status, created_at FROM status_history WHERE pothole_id = ? ORDER BY created_at ASC",
                (row["pothole_id"],),
            ).fetchall()

        road_class = row["road_class"] or "unknown"
        road_meta = ROAD_CLASS_MAP.get(road_class, ROAD_CLASS_MAP["unknown"])
        return {
            "report_id": row["report_id"],
            "pothole_id": row["pothole_id"],
            "status": row["status"],
            "severity": row["severity"],
            "road_class": road_class,
            "road_color": road_meta["color"],
            "road_name": row["road_name_hint"],
            "road_owner_name": row["road_owner_name"],
            "simulated_complaint_ref": row["simulated_complaint_ref"],
            "plus_code": encode_plus_code(row["lat"], row["lon"]),
            "source": row["source"],
            "captured_at": row["captured_at"],
            "updated_at": row["updated_at"],
            "report_count": row["report_count"],
            "distinct_device_count": row["distinct_device_count"],
            "is_sample": bool(row["is_sample"] or row["report_is_sample"]),
            "simulated_authority": True,
            "status_timeline": [{"status": h["to_status"], "at": h["created_at"]} for h in history],
        }

    @app.post("/api/v1/reports/{report_id}/flag")
    def flag_report(
        report_id: str,
        body: FlagReportIn,
        _actor: Actor = Depends(require_roles("admin")),
    ):
        now = utc_now_iso()
        with db.connect() as conn:
            row = conn.execute("SELECT pothole_id FROM reports WHERE report_id = ?", (report_id,)).fetchone()
            if row is None:
                raise _error(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "Report not found.")
            conn.execute(
                "UPDATE reports SET is_false_report = ? WHERE report_id = ?",
                (1 if body.is_false_report else 0, report_id),
            )
            db._recompute_pothole(conn, row["pothole_id"], now)
        return {"report_id": report_id, "is_false_report": body.is_false_report, "reason": body.reason}

    @app.get("/api/v1/analytics/overview")
    def analytics_overview(_actor: Actor = Depends(require_roles("officer", "admin"))):
        with db.connect() as conn:
            by_status = {
                r["status"]: r["c"]
                for r in conn.execute("SELECT status, COUNT(*) AS c FROM potholes GROUP BY status").fetchall()
            }
            by_road_class = {
                r["road_class"]: r["c"]
                for r in conn.execute("SELECT road_class, COUNT(*) AS c FROM potholes GROUP BY road_class").fetchall()
            }
            by_severity = {
                r["severity"]: r["c"]
                for r in conn.execute("SELECT severity, COUNT(*) AS c FROM potholes GROUP BY severity").fetchall()
            }
            dept_rows = conn.execute(
                """
                SELECT COALESCE(ro.id, 'manual_review') AS department_id,
                       COALESCE(ro.name, 'Manual Review Queue') AS department_name,
                       p.road_class,
                       p.status,
                       COUNT(*) AS cnt
                FROM potholes p
                LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                GROUP BY department_id, department_name, p.road_class, p.status
                """
            ).fetchall()
            total_potholes = int(conn.execute("SELECT COUNT(*) AS c FROM potholes").fetchone()["c"])
            manual_review = int(
                conn.execute("SELECT COUNT(*) AS c FROM potholes WHERE needs_manual_owner_review = 1").fetchone()["c"]
            )
            active_devices = int(
                conn.execute("SELECT COUNT(*) AS c FROM devices WHERE is_active = 1").fetchone()["c"]
            )
            total_reports = int(conn.execute("SELECT COUNT(*) AS c FROM reports").fetchone()["c"])
            has_sample = bool(
                conn.execute("SELECT EXISTS(SELECT 1 FROM potholes WHERE is_sample = 1) AS s").fetchone()["s"]
            )
        return {
            "total_potholes": total_potholes,
            "by_status": by_status,
            "by_road_class": by_road_class,
            "by_severity": by_severity,
            "department_matrix": [dict(r) for r in dept_rows],
            "manual_review_count": manual_review,
            "active_devices": active_devices,
            "total_reports": total_reports,
            "has_sample_data": has_sample,
            "simulated_authority": True,
            "storage_mode": db.storage_mode,
        }

    @app.post("/api/v1/me/data-deletion", status_code=202)
    def request_data_deletion(body: DeletionRequestIn, actor: Actor = Depends(get_actor)):
        if actor.kind != "user":
            raise _error(status.HTTP_403_FORBIDDEN, "FORBIDDEN", "User session required.")
        req_id = str(uuid.uuid4())
        now = utc_now_iso()
        with db.connect() as conn:
            conn.execute(
                """
                INSERT INTO deletion_requests (id, user_id, requested_at, processed_at, status, scope)
                VALUES (?, ?, ?, NULL, 'pending', ?)
                """,
                (req_id, actor.id, now, body.scope),
            )
            conn.execute("UPDATE devices SET is_active = 0 WHERE owner_user_id = ?", (actor.id,))
        return {"request_id": req_id, "status": "pending", "scope": body.scope}

    return app


app = create_app()
