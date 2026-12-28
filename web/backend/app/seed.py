"""Dev-only sample seed data (all rows explicitly tagged is_sample = 1).

Never enable ALLOW_SAMPLE_SEED=true in production. No real credentials are hardcoded;
passwords come from env vars or generated at runtime and printed once to stdout.
"""
from __future__ import annotations

import os
import secrets
from datetime import datetime, timedelta, timezone

from .db import Database, utc_now_iso
from .security import generate_device_token, hash_password


def seed_sample_data(db: Database) -> None:
    with db.connect() as conn:
        existing_users = conn.execute("SELECT COUNT(*) AS c FROM users").fetchone()
        if int(existing_users["c"]) > 0:
            return

        now = utc_now_iso()
        owners = [
            ("ro-bmc", "BMC_SIM", "BMC Municipal (Simulated)", "municipal_sim"),
            ("ro-nhai", "NHAI_SIM", "NHAI Highway (Simulated)", "nhai_sim"),
            ("ro-pwd", "PWD_SIM", "State PWD (Simulated)", "state_pwd_sim"),
        ]
        for oid, code, name, otype in owners:
            conn.execute(
                "INSERT OR IGNORE INTO road_owners (id, code, name, owner_type, is_simulated) VALUES (?, ?, ?, ?, 1)",
                (oid, code, name, otype),
            )

        env_admin = os.getenv("SEED_ADMIN_PASSWORD", "").strip()
        env_officer = os.getenv("SEED_OFFICER_PASSWORD", "").strip()
        admin_pw = env_admin or secrets.token_urlsafe(12)
        officer_pw = env_officer or secrets.token_urlsafe(12)

        conn.execute(
            """
            INSERT INTO users (id, email, password_hash, full_name, role, road_owner_id, is_sample, created_at)
            VALUES (?, ?, ?, ?, 'admin', NULL, 1, ?)
            """,
            ("u-admin", "admin@demo.local", hash_password(admin_pw), "Sample Admin", now),
        )
        conn.execute(
            """
            INSERT INTO users (id, email, password_hash, full_name, role, road_owner_id, is_sample, created_at)
            VALUES (?, ?, ?, ?, 'officer', 'ro-bmc', 1, ?)
            """,
            ("u-officer", "officer@demo.local", hash_password(officer_pw), "Sample Road Officer", now),
        )

        raw_d1, h1 = generate_device_token()
        raw_d2, h2 = generate_device_token()
        conn.execute(
            """
            INSERT INTO devices (id, owner_user_id, kind, label, token_hash, firmware_version, model_version, battery_pct, last_temp_c, storage_free_pct, is_active, last_seen_at, is_sample, created_at)
            VALUES (?, 'u-admin', 'phone_prototype', 'Sim Scooter Phone #1', ?, '0.1.0-proto', 'sim-v1', 82, 34, 68, 1, ?, 1, ?)
            """,
            ("00000000-0000-4000-8000-000000000001", h1, now, now),
        )
        conn.execute(
            """
            INSERT INTO devices (id, owner_user_id, kind, label, token_hash, firmware_version, model_version, battery_pct, last_temp_c, storage_free_pct, is_active, last_seen_at, is_sample, created_at)
            VALUES (?, 'u-admin', 'external_pi', 'Sim Fleet Car Unit #2', ?, '0.1.0-pi', 'target-tbd', 95, 41, 74, 1, ?, 1, ?)
            """,
            ("00000000-0000-4000-8000-000000000002", h2, now, now),
        )
        print("[SEED] Sample accounts created (DEV ONLY):")
        print(f"  admin@demo.local   password={'<from .env SEED_ADMIN_PASSWORD>' if env_admin else admin_pw}")
        print(f"  officer@demo.local password={'<from .env SEED_OFFICER_PASSWORD>' if env_officer else officer_pw}")
        print(f"  device #1 token={raw_d1}")
        print(f"  device #2 token={raw_d2}")

    # Seed realistic Mumbai sample potholes snapped to real OSM road centerlines across all road classes
    base = datetime.now(timezone.utc) - timedelta(hours=3)
    samples = [
        ("10000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000001", 19.076452, 72.877729, 0.89, 10.5, "both", "Lal Bahadur Shastri Marg", base),
        ("10000000-0000-4000-8000-000000000002", "00000000-0000-4000-8000-000000000002", 19.076452, 72.877729, 0.84, 9.5, "camera", "Lal Bahadur Shastri Marg", base + timedelta(minutes=8)),
        ("10000000-0000-4000-8000-000000000003", "00000000-0000-4000-8000-000000000001", 19.077172, 72.878093, 0.72, None, "camera", "BKC Main Road", base + timedelta(minutes=15)),
        ("10000000-0000-4000-8000-000000000004", "00000000-0000-4000-8000-000000000001", 19.075129, 72.876822, 0.93, 13.0, "both", "NH-48 Eastern Express Hwy", base + timedelta(minutes=22)),
        ("10000000-0000-4000-8000-000000000005", "00000000-0000-4000-8000-000000000002", 19.075129, 72.876822, 0.86, 12.2, "camera", "NH-48 Eastern Express Hwy", base + timedelta(minutes=30)),
        ("10000000-0000-4000-8000-000000000006", "00000000-0000-4000-8000-000000000002", 19.078119, 72.878972, 0.79, 6.2, "jolt", "SH-42 Sion-Panvel State Hwy", base + timedelta(minutes=45)),
        ("10000000-0000-4000-8000-000000000007", "00000000-0000-4000-8000-000000000001", 19.074319, 72.876166, 0.74, 4.8, "camera", "Station Link Road", base + timedelta(minutes=52)),
        ("10000000-0000-4000-8000-000000000008", "00000000-0000-4000-8000-000000000002", 19.080977, 72.877536, 0.81, 7.4, "both", "Sector 4 Suburban Colony", base + timedelta(minutes=60)),
        ("10000000-0000-4000-8000-000000000009", "00000000-0000-4000-8000-000000000001", 19.072399, 72.880766, 0.70, 5.6, "jolt", "Gram Panchayat Approach Rd", base + timedelta(minutes=70)),
        ("10000000-0000-4000-8000-000000000010", "00000000-0000-4000-8000-000000000002", 19.069499, 72.872202, 0.65, None, "camera", "Avenue 3", base + timedelta(minutes=78)),
    ]
    for rid, did, lat, lon, conf, depth, src, rname, ts in samples:
        db.ingest_report(
            {
                "report_id": rid,
                "device_id": did,
                "captured_at": ts,
                "lat": lat,
                "lon": lon,
                "gps_accuracy_m": 6.5,
                "heading_deg": 12.0,
                "speed_kmph": 28.0,
                "confidence": conf,
                "depth_estimate_cm": depth,
                "source": src,
                "blur_status": "blurred_on_device" if src in {"camera", "both"} else "no_image",
                "road_name_hint": rname,
                "is_sample": True,
            }
        )
    # Assign one pothole to simulated reported + in_repair for Kanban preview
    with db.connect() as conn:
        rows = conn.execute("SELECT id FROM potholes WHERE status = 'confirmed' ORDER BY created_at").fetchall()
    if len(rows) >= 1:
        db.transition_status(rows[0]["id"], "reported", "u-officer", "Sample simulated complaint", "ro-bmc", "Sample Contractor A")
        db.transition_status(rows[0]["id"], "in_repair", "u-officer", "Sample crew dispatched", "ro-bmc", "Sample Contractor A")
