"""Database repository layer.

Production target: PostgreSQL 16 + PostGIS 3.4 (sql/001_postgis_schema.sql).
Local zero-Docker dev/test mode: SQLite with exact schema parity, report_id PK
idempotency, and Haversine 10 m merge. storage_mode is exposed in /api/v1/health.
"""
from __future__ import annotations

import math
import pathlib
import sqlite3
import threading
import uuid
from contextlib import contextmanager
from datetime import datetime, timezone
from typing import Iterator

from .geo import haversine_m, severity_from_report
from .road_classifier import ROAD_CLASSES, ROAD_CLASS_MAP, auto_classify_and_route
from .state_machine import can_transition


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


class Database:
    def __init__(
        self,
        database_url: str,
        merge_radius_m: float = 10.0,
        max_confirm_gps_acc_m: float = 30.0,
        auto_map_match: bool = False,
    ):
        self.database_url = database_url
        self.merge_radius_m = merge_radius_m
        self.max_confirm_acc_m = max_confirm_gps_acc_m
        self.auto_map_match = auto_map_match
        self._lock = threading.RLock()

        if database_url.startswith("sqlite:///"):
            raw_path = database_url.removeprefix("sqlite:///")
            self.storage_mode = "sqlite_dev"
            if raw_path == ":memory:":
                self._sqlite_path = ":memory:"
                self._shared_conn = sqlite3.connect(":memory:", check_same_thread=False)
                self._shared_conn.row_factory = sqlite3.Row
                self._shared_conn.execute("PRAGMA foreign_keys = ON;")
            else:
                path = pathlib.Path(raw_path)
                path.parent.mkdir(parents=True, exist_ok=True)
                self._sqlite_path = str(path)
                self._shared_conn = None
            self.init_schema()
        elif database_url.startswith("postgresql://") or database_url.startswith("postgres://"):
            self.storage_mode = "postgis"
            raise NotImplementedError(
                "Live PostGIS adapter requires PostgreSQL + PostGIS (not installed in this host). "
                "Apply sql/001_postgis_schema.sql and connect psycopg pool when deploying."
            )
        else:
            raise ValueError(f"Unsupported DATABASE_URL scheme: {database_url}")

    @contextmanager
    def connect(self) -> Iterator[sqlite3.Connection]:
        with self._lock:
            if self._shared_conn is not None:
                try:
                    yield self._shared_conn
                    self._shared_conn.commit()
                except Exception:
                    self._shared_conn.rollback()
                    raise
            else:
                conn = sqlite3.connect(self._sqlite_path, check_same_thread=False)
                conn.row_factory = sqlite3.Row
                conn.execute("PRAGMA foreign_keys = ON;")
                try:
                    yield conn
                    conn.commit()
                except Exception:
                    conn.rollback()
                    raise
                finally:
                    conn.close()

    def init_schema(self) -> None:
        with self.connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS road_owners (
                  id TEXT PRIMARY KEY,
                  code TEXT UNIQUE NOT NULL,
                  name TEXT NOT NULL,
                  owner_type TEXT NOT NULL,
                  is_simulated INTEGER NOT NULL DEFAULT 1
                );

                CREATE TABLE IF NOT EXISTS users (
                  id TEXT PRIMARY KEY,
                  email TEXT UNIQUE NOT NULL,
                  password_hash TEXT NOT NULL,
                  full_name TEXT NOT NULL,
                  role TEXT NOT NULL CHECK (role IN ('rider','driver','officer','admin')),
                  road_owner_id TEXT NULL REFERENCES road_owners(id),
                  preferred_locale TEXT NOT NULL DEFAULT 'en',
                  is_sample INTEGER NOT NULL DEFAULT 0,
                  created_at TEXT NOT NULL,
                  deleted_at TEXT NULL
                );

                CREATE TABLE IF NOT EXISTS devices (
                  id TEXT PRIMARY KEY,
                  owner_user_id TEXT NULL REFERENCES users(id),
                  kind TEXT NOT NULL CHECK (kind IN ('phone_prototype','external_pi','simulator')),
                  label TEXT NOT NULL,
                  token_hash TEXT NOT NULL,
                  firmware_version TEXT NULL,
                  model_version TEXT NULL,
                  battery_pct REAL NULL,
                  last_temp_c REAL NULL,
                  storage_free_pct REAL NULL,
                  is_active INTEGER NOT NULL DEFAULT 1,
                  last_seen_at TEXT NULL,
                  is_sample INTEGER NOT NULL DEFAULT 0,
                  created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS potholes (
                  id TEXT PRIMARY KEY,
                  lat REAL NOT NULL CHECK (lat >= -90 AND lat <= 90),
                  lon REAL NOT NULL CHECK (lon >= -180 AND lon <= 180),
                  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
                    'pending','confirmed','reported','in_repair',
                    'awaiting_verification','repaired','reopened'
                  )),
                  severity TEXT NOT NULL DEFAULT 'medium' CHECK (severity IN ('low','medium','high','critical')),
                  road_owner_id TEXT NULL REFERENCES road_owners(id),
                  needs_manual_owner_review INTEGER NOT NULL DEFAULT 1,
                  distinct_device_count INTEGER NOT NULL DEFAULT 1,
                  report_count INTEGER NOT NULL DEFAULT 1,
                  latest_confidence REAL NOT NULL CHECK (latest_confidence >= 0 AND latest_confidence <= 1),
                  depth_estimate_cm REAL NULL,
                  avg_heading_deg REAL NULL,
                  simulated_complaint_ref TEXT NULL,
                  contractor_name TEXT NULL,
                  warranty_end_date TEXT NULL,
                  repaired_at TEXT NULL,
                  last_report_at TEXT NOT NULL,
                  is_sample INTEGER NOT NULL DEFAULT 0,
                  created_at TEXT NOT NULL,
                  updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS reports (
                  report_id TEXT PRIMARY KEY,
                  pothole_id TEXT NOT NULL REFERENCES potholes(id),
                  device_id TEXT NOT NULL REFERENCES devices(id),
                  captured_at TEXT NOT NULL,
                  received_at TEXT NOT NULL,
                  lat REAL NOT NULL,
                  lon REAL NOT NULL,
                  gps_accuracy_m REAL NOT NULL,
                  heading_deg REAL NULL,
                  speed_kmph REAL NULL,
                  confidence REAL NOT NULL,
                  depth_estimate_cm REAL NULL,
                  source TEXT NOT NULL CHECK (source IN ('camera','jolt','manual','both')),
                  blur_status TEXT NOT NULL DEFAULT 'no_image',
                  is_false_report INTEGER NOT NULL DEFAULT 0,
                  is_sample INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE IF NOT EXISTS repair_evidence (
                  id TEXT PRIMARY KEY,
                  pothole_id TEXT NOT NULL REFERENCES potholes(id),
                  uploaded_by TEXT NOT NULL REFERENCES users(id),
                  storage_key TEXT NOT NULL,
                  notes TEXT NULL,
                  decision TEXT NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending','approved','rejected')),
                  verified_by TEXT NULL REFERENCES users(id),
                  decision_reason TEXT NULL,
                  created_at TEXT NOT NULL,
                  decided_at TEXT NULL
                );

                CREATE TABLE IF NOT EXISTS status_history (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  pothole_id TEXT NOT NULL REFERENCES potholes(id),
                  from_status TEXT NULL,
                  to_status TEXT NOT NULL,
                  changed_by_user_id TEXT NULL,
                  changed_by_device_id TEXT NULL,
                  reason TEXT NULL,
                  created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS deletion_requests (
                  id TEXT PRIMARY KEY,
                  user_id TEXT NOT NULL REFERENCES users(id),
                  requested_at TEXT NOT NULL,
                  processed_at TEXT NULL,
                  status TEXT NOT NULL CHECK (status IN ('pending','completed','failed')),
                  scope TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS report_media (
                  id TEXT PRIMARY KEY,
                  report_id TEXT UNIQUE NOT NULL REFERENCES reports(report_id) ON DELETE CASCADE,
                  storage_key TEXT NOT NULL,
                  mime_type TEXT NOT NULL,
                  size_bytes INTEGER NOT NULL,
                  blur_status TEXT NOT NULL CHECK (blur_status IN ('blurred_on_device','blurred_server','pending','no_image','failed')),
                  created_at TEXT NOT NULL
                );

                CREATE INDEX IF NOT EXISTS idx_potholes_updated ON potholes(updated_at DESC);
                CREATE INDEX IF NOT EXISTS idx_potholes_status ON potholes(status);
                CREATE INDEX IF NOT EXISTS idx_reports_pothole ON reports(pothole_id, captured_at DESC);
                CREATE INDEX IF NOT EXISTS idx_history_pothole ON status_history(pothole_id, created_at DESC);
                """
            )
            # Safe additive migrations for existing dev SQLite DBs
            self._ensure_column(conn, "potholes", "road_class", "TEXT NOT NULL DEFAULT 'unknown'")
            self._ensure_column(conn, "potholes", "road_name", "TEXT NULL")
            self._ensure_column(conn, "potholes", "classification_source", "TEXT NOT NULL DEFAULT 'unclassified'")
            self._ensure_column(conn, "potholes", "classification_confidence", "REAL NOT NULL DEFAULT 0.0")
            self._ensure_column(conn, "reports", "road_class", "TEXT NOT NULL DEFAULT 'unknown'")
            self._ensure_column(conn, "reports", "road_name_hint", "TEXT NULL")
            self._ensure_column(conn, "reports", "classification_source", "TEXT NOT NULL DEFAULT 'unclassified'")
            conn.execute("CREATE INDEX IF NOT EXISTS idx_potholes_road_class ON potholes(road_class);")
            # Ensure all 6 simulated road departments exist idempotently
            for rc in ROAD_CLASSES:
                if rc["department_id"]:
                    conn.execute(
                        """
                        INSERT OR IGNORE INTO road_owners (id, code, name, owner_type, is_simulated)
                        VALUES (?, ?, ?, ?, 1)
                        """,
                        (rc["department_id"], rc["department_code"], rc["department_name"], rc["owner_type"]),
                    )

    @staticmethod
    def _ensure_column(conn: sqlite3.Connection, table: str, column: str, definition: str) -> None:
        cols = {row["name"] for row in conn.execute(f"PRAGMA table_info({table})").fetchall()}
        if column not in cols:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {definition}")

    def ingest_report(self, data: dict) -> tuple[dict, bool]:
        """Atomically persist report with idempotency, 10 m merge, 2-device confirm, and reopen."""
        now = utc_now_iso()
        report_id = str(data["report_id"])
        device_id = str(data["device_id"])
        captured_at = data["captured_at"].isoformat() if hasattr(data["captured_at"], "isoformat") else str(data["captured_at"])
        lat = float(data["lat"])
        lon = float(data["lon"])
        acc = float(data["gps_accuracy_m"])
        conf = float(data["confidence"])
        depth = data.get("depth_estimate_cm")
        lat, lon, cls = auto_classify_and_route(
            lat=lat,
            lon=lon,
            road_name_hint=data.get("road_name_hint"),
            road_class_hint=data.get("road_class_hint"),
            use_live_map_match=self.auto_map_match,
        )

        with self.connect() as conn:
            existing = conn.execute(
                """
                SELECT r.report_id, r.pothole_id, p.status, p.distinct_device_count,
                       p.needs_manual_owner_review, p.road_class, p.road_name,
                       p.classification_source, p.classification_confidence
                FROM reports r JOIN potholes p ON p.id = r.pothole_id
                WHERE r.report_id = ?
                """,
                (report_id,),
            ).fetchone()
            if existing is not None:
                rmeta = ROAD_CLASS_MAP.get(existing["road_class"], ROAD_CLASS_MAP["unknown"])
                return (
                    {
                        "report_id": existing["report_id"],
                        "pothole_id": existing["pothole_id"],
                        "status": existing["status"],
                        "merged": False,
                        "duplicate": True,
                        "distinct_device_count": existing["distinct_device_count"],
                        "needs_manual_owner_review": bool(existing["needs_manual_owner_review"]),
                        "road_class": existing["road_class"],
                        "road_name": existing["road_name"],
                        "road_color": rmeta["color"],
                        "department_name": rmeta["department_name"],
                        "classification_source": existing["classification_source"],
                    },
                    True,
                )

            # Find nearest pothole within merge_radius_m (pre-filter by lat/lon box)
            lat_pad = (self.merge_radius_m * 1.5) / 111_000.0
            lon_pad = lat_pad / max(math.cos(math.radians(lat)), 0.01)
            candidates = conn.execute(
                """
                SELECT * FROM potholes
                WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?
                """,
                (lat - lat_pad, lat + lat_pad, lon - lon_pad, lon + lon_pad),
            ).fetchall()

            nearest = None
            best_dist = float("inf")
            for row in candidates:
                d = haversine_m(lat, lon, row["lat"], row["lon"])
                if d <= self.merge_radius_m and d < best_dist:
                    best_dist = d
                    nearest = row

            merged = nearest is not None
            if not merged:
                pothole_id = str(uuid.uuid4())
                severity = severity_from_report(depth, conf)
                conn.execute(
                    """
                    INSERT INTO potholes (
                      id, lat, lon, status, severity, road_owner_id,
                      needs_manual_owner_review, road_class, road_name,
                      classification_source, classification_confidence,
                      distinct_device_count, report_count,
                      latest_confidence, depth_estimate_cm, avg_heading_deg,
                      last_report_at, is_sample, created_at, updated_at
                    ) VALUES (?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?, ?, 1, 1, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        pothole_id,
                        lat,
                        lon,
                        severity,
                        cls.department_id,
                        1 if cls.needs_manual_owner_review else 0,
                        cls.road_class,
                        cls.road_name,
                        cls.classification_source,
                        cls.classification_confidence,
                        conf,
                        depth,
                        data.get("heading_deg"),
                        captured_at,
                        1 if data.get("is_sample") else 0,
                        now,
                        now,
                    ),
                )
                route_note = (
                    f"Initial report received — classified {cls.road_label} ({cls.classification_source})"
                )
                conn.execute(
                    """
                    INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_device_id, reason, created_at)
                    VALUES (?, NULL, 'pending', ?, ?, ?)
                    """,
                    (pothole_id, device_id, route_note, now),
                )
            else:
                pothole_id = nearest["id"]
                # Upgrade unknown road class if a later report carries a stronger classification
                if (
                    nearest["road_class"] == "unknown"
                    and cls.road_class != "unknown"
                ):
                    conn.execute(
                        """
                        UPDATE potholes
                        SET road_class = ?, road_name = COALESCE(road_name, ?),
                            road_owner_id = COALESCE(road_owner_id, ?),
                            needs_manual_owner_review = 0,
                            classification_source = ?, classification_confidence = ?
                        WHERE id = ?
                        """,
                        (
                            cls.road_class,
                            cls.road_name,
                            cls.department_id,
                            cls.classification_source,
                            cls.classification_confidence,
                            pothole_id,
                        ),
                    )

            conn.execute(
                """
                INSERT INTO reports (
                  report_id, pothole_id, device_id, captured_at, received_at,
                  lat, lon, gps_accuracy_m, heading_deg, speed_kmph,
                  confidence, depth_estimate_cm, source, blur_status,
                  road_class, road_name_hint, classification_source,
                  is_false_report, is_sample
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
                """,
                (
                    report_id,
                    pothole_id,
                    device_id,
                    captured_at,
                    now,
                    lat,
                    lon,
                    acc,
                    data.get("heading_deg"),
                    data.get("speed_kmph"),
                    conf,
                    depth,
                    data["source"],
                    data.get("blur_status", "no_image"),
                    cls.road_class,
                    data.get("road_name_hint"),
                    cls.classification_source,
                    1 if data.get("is_sample") else 0,
                ),
            )
            conn.execute("UPDATE devices SET last_seen_at = ? WHERE id = ?", (now, device_id))

            # Recompute pothole aggregate from non-false reports
            p = self._recompute_pothole(conn, pothole_id, now)
            status = p["status"]
            repaired_at = p["repaired_at"]

            # Second-device confirmation rule (accuracy gate <= 30 m)
            if status == "pending" and p["distinct_accurate_devices"] >= 2:
                conn.execute(
                    "UPDATE potholes SET status = 'confirmed', updated_at = ? WHERE id = ?",
                    (now, pothole_id),
                )
                rmeta = ROAD_CLASS_MAP.get(p["road_class"], ROAD_CLASS_MAP["unknown"])
                confirm_reason = (
                    f"Auto-confirmed by 2nd distinct device & auto-routed to {rmeta['department_name']}"
                )
                conn.execute(
                    """
                    INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_device_id, reason, created_at)
                    VALUES (?, 'pending', 'confirmed', ?, ?, ?)
                    """,
                    (pothole_id, device_id, confirm_reason, now),
                )
                status = "confirmed"
            # Reopen after repair rule
            elif (
                status == "repaired"
                and repaired_at is not None
                and captured_at > repaired_at
                and acc <= self.max_confirm_acc_m
            ):
                conn.execute(
                    "UPDATE potholes SET status = 'reopened', updated_at = ? WHERE id = ?",
                    (now, pothole_id),
                )
                conn.execute(
                    """
                    INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_device_id, reason, created_at)
                    VALUES (?, 'repaired', 'reopened', ?, 'New valid report detected after repair', ?)
                    """,
                    (pothole_id, device_id, now),
                )
                status = "reopened"

            updated = conn.execute("SELECT * FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
            umeta = ROAD_CLASS_MAP.get(updated["road_class"], ROAD_CLASS_MAP["unknown"])
            return (
                {
                    "report_id": report_id,
                    "pothole_id": pothole_id,
                    "status": updated["status"],
                    "merged": merged,
                    "duplicate": False,
                    "distinct_device_count": updated["distinct_device_count"],
                    "needs_manual_owner_review": bool(updated["needs_manual_owner_review"]),
                    "road_class": updated["road_class"],
                    "road_name": updated["road_name"],
                    "road_color": umeta["color"],
                    "department_name": umeta["department_name"],
                    "classification_source": updated["classification_source"],
                },
                False,
            )

    def _recompute_pothole(self, conn: sqlite3.Connection, pothole_id: str, now: str) -> dict:
        agg = conn.execute(
            """
            SELECT
              COUNT(*) AS report_count,
              COUNT(DISTINCT device_id) AS distinct_devices,
              AVG(lat) AS avg_lat,
              AVG(lon) AS avg_lon,
              MAX(confidence) AS max_conf,
              AVG(depth_estimate_cm) AS avg_depth,
              MAX(captured_at) AS last_at
            FROM reports
            WHERE pothole_id = ? AND is_false_report = 0
            """,
            (pothole_id,),
        ).fetchone()
        acc_row = conn.execute(
            """
            SELECT COUNT(DISTINCT device_id) AS acc_devices
            FROM reports
            WHERE pothole_id = ? AND is_false_report = 0 AND gps_accuracy_m <= ?
            """,
            (pothole_id, self.max_confirm_acc_m),
        ).fetchone()
        current = conn.execute("SELECT * FROM potholes WHERE id = ?", (pothole_id,)).fetchone()

        report_count = int(agg["report_count"] or 0)
        distinct_devices = int(agg["distinct_devices"] or 0)
        lat = float(agg["avg_lat"]) if agg["avg_lat"] is not None else float(current["lat"])
        lon = float(agg["avg_lon"]) if agg["avg_lon"] is not None else float(current["lon"])
        conf = float(agg["max_conf"]) if agg["max_conf"] is not None else float(current["latest_confidence"])
        depth = float(agg["avg_depth"]) if agg["avg_depth"] is not None else None
        last_at = agg["last_at"] or current["last_report_at"]
        severity = severity_from_report(depth, conf)

        conn.execute(
            """
            UPDATE potholes
            SET lat = ?, lon = ?, report_count = ?, distinct_device_count = ?,
                latest_confidence = ?, depth_estimate_cm = ?, severity = ?,
                last_report_at = ?, updated_at = ?
            WHERE id = ?
            """,
            (lat, lon, report_count, distinct_devices, conf, depth, severity, last_at, now, pothole_id),
        )
        return {
            "status": current["status"],
            "road_class": current["road_class"],
            "repaired_at": current["repaired_at"],
            "distinct_accurate_devices": int(acc_row["acc_devices"] or 0),
        }

    def auto_route_pothole(self, pothole_id: str, user_id: str | None = None, use_live: bool = True) -> dict | None:
        now = utc_now_iso()
        with self.connect() as conn:
            row = conn.execute("SELECT * FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
            if row is None:
                return None
            new_lat, new_lon, cls = auto_classify_and_route(
                lat=float(row["lat"]),
                lon=float(row["lon"]),
                road_name_hint=row["road_name"],
                use_live_map_match=use_live,
            )
            conn.execute(
                """
                UPDATE potholes
                SET lat = ?, lon = ?, road_class = ?, road_name = COALESCE(?, road_name),
                    road_owner_id = ?, needs_manual_owner_review = ?,
                    classification_source = ?, classification_confidence = ?, updated_at = ?
                WHERE id = ?
                """,
                (
                    new_lat,
                    new_lon,
                    cls.road_class,
                    cls.road_name,
                    cls.department_id,
                    1 if cls.needs_manual_owner_review else 0,
                    cls.classification_source,
                    cls.classification_confidence,
                    now,
                    pothole_id,
                ),
            )
            note = f"Auto-routed by system: {cls.road_label} -> {cls.department_name} ({cls.classification_source})"
            conn.execute(
                """
                INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_user_id, reason, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (pothole_id, row["status"], row["status"], user_id, note, now),
            )
            updated = conn.execute(
                """
                SELECT p.*, ro.name AS road_owner_name
                FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE p.id = ?
                """,
                (pothole_id,),
            ).fetchone()
            return dict(updated)

    def auto_route_unclassified(self, user_id: str | None = None, use_live: bool = True) -> dict:
        with self.connect() as conn:
            ids = [
                r["id"]
                for r in conn.execute(
                    "SELECT id FROM potholes WHERE road_class = 'unknown' OR needs_manual_owner_review = 1"
                ).fetchall()
            ]
        routed = 0
        still_unknown = 0
        for pid in ids:
            res = self.auto_route_pothole(pid, user_id=user_id, use_live=use_live)
            if res and not res["needs_manual_owner_review"]:
                routed += 1
            else:
                still_unknown += 1
        return {"checked": len(ids), "routed": routed, "still_unclassified": still_unknown}

    def override_road_class(
        self,
        pothole_id: str,
        road_class: str,
        user_id: str,
        road_name: str | None = None,
        reason: str | None = None,
    ) -> dict | None:
        now = utc_now_iso()
        meta = ROAD_CLASS_MAP.get(road_class, ROAD_CLASS_MAP["unknown"])
        with self.connect() as conn:
            row = conn.execute("SELECT * FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
            if row is None:
                return None
            new_name = road_name.strip() if road_name else row["road_name"]
            conn.execute(
                """
                UPDATE potholes
                SET road_class = ?, road_name = ?, road_owner_id = ?,
                    needs_manual_owner_review = ?, classification_source = 'manual',
                    classification_confidence = 1.0, updated_at = ?
                WHERE id = ?
                """,
                (
                    meta["key"],
                    new_name,
                    meta["department_id"],
                    1 if meta["key"] == "unknown" else 0,
                    now,
                    pothole_id,
                ),
            )
            note = f"Road classified as {meta['label']} ({meta['department_name']})"
            if reason:
                note = f"{note} — {reason}"
            conn.execute(
                """
                INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_user_id, reason, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (pothole_id, row["status"], row["status"], user_id, note, now),
            )
            updated = conn.execute(
                """
                SELECT p.*, ro.name AS road_owner_name
                FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE p.id = ?
                """,
                (pothole_id,),
            ).fetchone()
            return dict(updated)

    def transition_status(
        self,
        pothole_id: str,
        target_status: str,
        user_id: str,
        reason: str | None = None,
        road_owner_id: str | None = None,
        contractor_name: str | None = None,
        warranty_end_date: str | None = None,
    ) -> tuple[str, dict | None]:
        """Returns ('ok', row) | ('not_found', None) | ('conflict', msg)."""
        now = utc_now_iso()
        with self.connect() as conn:
            row = conn.execute("SELECT * FROM potholes WHERE id = ?", (pothole_id,)).fetchone()
            if row is None:
                return "not_found", None
            current = row["status"]
            if not can_transition(current, target_status):
                return "conflict", {
                    "message": f"Cannot move pothole from {current} directly to {target_status}."
                }
            if target_status == "awaiting_verification":
                ev = conn.execute(
                    "SELECT COUNT(*) AS c FROM repair_evidence WHERE pothole_id = ?",
                    (pothole_id,),
                ).fetchone()
                if int(ev["c"]) == 0:
                    return "conflict", {
                        "message": "Repair evidence photo is required before awaiting_verification."
                    }

            sim_ref = row["simulated_complaint_ref"]
            if target_status == "reported" and not sim_ref:
                sim_ref = f"SIM-{pothole_id[:8].upper()}"

            repaired_at = now if target_status == "repaired" else row["repaired_at"]
            new_owner = road_owner_id if road_owner_id is not None else row["road_owner_id"]
            manual_review = 0 if new_owner is not None else row["needs_manual_owner_review"]
            new_contractor = contractor_name if contractor_name is not None else row["contractor_name"]
            new_warranty = warranty_end_date if warranty_end_date is not None else row["warranty_end_date"]

            conn.execute(
                """
                UPDATE potholes
                SET status = ?, road_owner_id = ?, needs_manual_owner_review = ?,
                    simulated_complaint_ref = ?, contractor_name = ?, warranty_end_date = ?,
                    repaired_at = ?, updated_at = ?
                WHERE id = ?
                """,
                (
                    target_status,
                    new_owner,
                    manual_review,
                    sim_ref,
                    new_contractor,
                    new_warranty,
                    repaired_at,
                    now,
                    pothole_id,
                ),
            )
            if target_status == "repaired":
                conn.execute(
                    """
                    UPDATE repair_evidence
                    SET decision = 'approved', verified_by = ?, decision_reason = ?, decided_at = ?
                    WHERE pothole_id = ? AND decision = 'pending'
                    """,
                    (user_id, reason or "Verified repaired", now, pothole_id),
                )
            elif current == "awaiting_verification" and target_status == "in_repair":
                conn.execute(
                    """
                    UPDATE repair_evidence
                    SET decision = 'rejected', verified_by = ?, decision_reason = ?, decided_at = ?
                    WHERE pothole_id = ? AND decision = 'pending'
                    """,
                    (user_id, reason or "Repair rejected", now, pothole_id),
                )
            conn.execute(
                """
                INSERT INTO status_history (pothole_id, from_status, to_status, changed_by_user_id, reason, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (pothole_id, current, target_status, user_id, reason, now),
            )
            updated = conn.execute(
                """
                SELECT p.*, ro.name AS road_owner_name
                FROM potholes p LEFT JOIN road_owners ro ON ro.id = p.road_owner_id
                WHERE p.id = ?
                """,
                (pothole_id,),
            ).fetchone()
            return "ok", dict(updated)
