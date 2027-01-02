"""Automated API tests covering core invariants, RBAC, spatial merge, and safety rules."""
from __future__ import annotations

import uuid
from datetime import datetime, timezone

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.security import generate_device_token, hash_password


def _make_client():
    cfg = Settings(
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-secret-only-not-for-prod-1234567890",
        jwt_expire_minutes=30,
        merge_radius_m=10.0,
        max_confirm_gps_acc_m=30.0,
        allowed_origins=["http://localhost:5173"],
        allow_sample_seed=False,
        is_ephemeral_secret=False,
    )
    app = create_app(cfg)
    db = app.state.db
    d1_raw, d1_hash = generate_device_token()
    d2_raw, d2_hash = generate_device_token()
    d1_id = str(uuid.uuid4())
    d2_id = str(uuid.uuid4())
    now = datetime.now(timezone.utc).isoformat()
    with db.connect() as conn:
        conn.execute(
            "INSERT INTO users (id, email, password_hash, full_name, role, created_at) VALUES (?,?,?,?,?,?)",
            ("u-admin", "admin@test.local", hash_password("pass-admin"), "Admin", "admin", now),
        )
        conn.execute(
            "INSERT INTO users (id, email, password_hash, full_name, role, created_at) VALUES (?,?,?,?,?,?)",
            ("u-officer", "officer@test.local", hash_password("pass-officer"), "Officer", "officer", now),
        )
        conn.execute(
            "INSERT INTO users (id, email, password_hash, full_name, role, created_at) VALUES (?,?,?,?,?,?)",
            ("u-rider", "rider@test.local", hash_password("pass-rider"), "Rider", "rider", now),
        )
        conn.execute(
            "INSERT INTO devices (id, owner_user_id, kind, label, token_hash, is_active, created_at) VALUES (?,?,?,?,?,1,?)",
            (d1_id, "u-rider", "phone_prototype", "Phone 1", d1_hash, now),
        )
        conn.execute(
            "INSERT INTO devices (id, owner_user_id, kind, label, token_hash, is_active, created_at) VALUES (?,?,?,?,?,1,?)",
            (d2_id, "u-rider", "external_pi", "Pi 2", d2_hash, now),
        )
    return TestClient(app), {"d1": (d1_id, d1_raw), "d2": (d2_id, d2_raw)}


def _login(client: TestClient, email: str, password: str) -> str:
    res = client.post("/api/v1/auth/login", json={"email": email, "password": password})
    assert res.status_code == 200
    return res.json()["access_token"]


def _report_payload(device_id: str, lat: float, lon: float, report_id: str | None = None, acc: float = 5.0):
    return {
        "report_id": report_id or str(uuid.uuid4()),
        "device_id": device_id,
        "captured_at": datetime.now(timezone.utc).isoformat(),
        "lat": lat,
        "lon": lon,
        "gps_accuracy_m": acc,
        "heading_deg": 10.0,
        "speed_kmph": 28.0,
        "confidence": 0.85,
        "depth_estimate_cm": None,
        "source": "camera",
    }


def test_health_and_unauthenticated_rejection():
    client, _ = _make_client()
    h = client.get("/api/v1/health")
    assert h.status_code == 200
    assert h.json()["storage_mode"] == "sqlite_dev"
    assert h.json()["simulated_authority"] is True

    assert client.get("/api/v1/potholes").status_code == 401


def test_idempotency_merge_10m_and_second_device_confirm():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    d2_id, d2_tok = devs["d2"]
    rid = str(uuid.uuid4())

    r1 = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07600, 72.87770, report_id=rid),
    )
    assert r1.status_code == 201
    assert r1.json()["status"] == "pending"
    assert r1.json()["duplicate"] is False
    pid = r1.json()["pothole_id"]

    # Repeat same report_id -> 200 OK, no duplicate
    r1_dup = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07600, 72.87770, report_id=rid),
    )
    assert r1_dup.status_code == 200
    assert r1_dup.json()["duplicate"] is True
    assert r1_dup.json()["pothole_id"] == pid

    # Poor GPS accuracy from second device does not auto-confirm
    r2_poor = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d2_tok}"},
        json=_report_payload(d2_id, 19.07602, 72.87771, acc=55.0),
    )
    assert r2_poor.status_code == 201
    assert r2_poor.json()["merged"] is True
    assert r2_poor.json()["status"] == "pending"

    # Accurate fix from second device within 10 m -> confirmed
    r2_good = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d2_tok}"},
        json=_report_payload(d2_id, 19.07602, 72.87771, acc=6.0),
    )
    assert r2_good.status_code == 201
    assert r2_good.json()["merged"] is True
    assert r2_good.json()["status"] == "confirmed"
    assert r2_good.json()["distinct_device_count"] == 2


def test_rbac_transitions_evidence_and_reopen():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    d2_id, d2_tok = devs["d2"]
    rider_tok = _login(client, "rider@test.local", "pass-rider")
    officer_tok = _login(client, "officer@test.local", "pass-officer")

    pid = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07600, 72.87770),
    ).json()["pothole_id"]

    # Rider and device cannot change status
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {rider_tok}"},
        json={"status": "reported"},
    ).status_code == 403
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json={"status": "reported"},
    ).status_code == 403

    # Illegal jump pending -> repaired returns 409
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "repaired"},
    ).status_code == 409

    # Walk legal transitions
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "reported", "reason": "Simulated complaint filed"},
    ).status_code == 200
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "in_repair"},
    ).status_code == 200
    # Missing photo blocks awaiting_verification
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "awaiting_verification"},
    ).status_code == 409
    # Add evidence -> verify -> repaired
    ev = client.post(
        f"/api/v1/potholes/{pid}/repair-evidence",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"storage_key": "blurred/repair-001.jpg", "notes": "Patched surface"},
    )
    assert ev.status_code == 201
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "awaiting_verification"},
    ).status_code == 200
    assert client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "repaired", "reason": "Photo approved"},
    ).status_code == 200

    # New valid report after repair reopens pothole
    reopen = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d2_tok}"},
        json=_report_payload(d2_id, 19.07601, 72.87771, acc=5.0),
    )
    assert reopen.status_code == 201
    assert reopen.json()["status"] == "reopened"


def test_bbox_validation_device_mismatch_and_deletion():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    d2_id, _ = devs["d2"]
    rider_tok = _login(client, "rider@test.local", "pass-rider")

    assert client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d2_id, 19.076, 72.877),
    ).status_code == 403

    assert client.get(
        "/api/v1/potholes?bbox=bad",
        headers={"Authorization": f"Bearer {rider_tok}"},
    ).status_code == 400

    del_res = client.post(
        "/api/v1/me/data-deletion",
        headers={"Authorization": f"Bearer {rider_tok}"},
        json={"scope": "account_and_devices"},
    )
    assert del_res.status_code == 202
    # Linked device token revoked after deletion request
    assert client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.076, 72.877),
    ).status_code == 401


def test_road_classification_auto_routing_and_override():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    officer_tok = _login(client, "officer@test.local", "pass-officer")

    classes_res = client.get("/api/v1/road-classes")
    assert classes_res.status_code == 200
    keys = {c["key"] for c in classes_res.json()["items"]}
    assert {"national_highway", "state_highway", "city_road", "urban_road", "suburban_road", "village_road", "unknown"}.issubset(keys)

    # Report on NH-48 auto-classifies to national_highway & NHAI_SIM
    p_nh = _report_payload(d1_id, 19.0752, 72.8768)
    p_nh["road_name_hint"] = "NH-48 Western Express Highway"
    r_nh = client.post("/api/v1/reports", headers={"Authorization": f"Bearer {d1_tok}"}, json=p_nh)
    assert r_nh.status_code == 201
    assert r_nh.json()["road_class"] == "national_highway"
    assert r_nh.json()["needs_manual_owner_review"] is False
    assert r_nh.json()["road_color"] == "#2563EB"

    # Unknown location routes to manual review
    p_unk = _report_payload(d1_id, 19.0600, 72.8500)
    r_unk = client.post("/api/v1/reports", headers={"Authorization": f"Bearer {d1_tok}"}, json=p_unk)
    assert r_unk.status_code == 201
    assert r_unk.json()["road_class"] == "unknown"
    assert r_unk.json()["needs_manual_owner_review"] is True
    unk_pid = r_unk.json()["pothole_id"]

    # Officer overrides road class to village_road
    ov = client.patch(
        f"/api/v1/potholes/{unk_pid}/road-class",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"road_class": "village_road", "road_name": "Kheda Gaon Link", "reason": "Verified field map"},
    )
    assert ov.status_code == 200
    assert ov.json()["road_class"] == "village_road"
    assert ov.json()["needs_manual_owner_review"] is False
    assert ov.json()["road_color"] == "#65A30D"

    # Filter potholes by road_class
    filt = client.get(
        "/api/v1/potholes?road_class=national_highway",
        headers={"Authorization": f"Bearer {officer_tok}"},
    )
    assert filt.status_code == 200
    assert all(i["road_class"] == "national_highway" for i in filt.json()["items"])

    # Analytics overview includes road class & department breakdown
    an = client.get("/api/v1/analytics/overview", headers={"Authorization": f"Bearer {officer_tok}"})
    assert an.status_code == 200
    assert an.json()["by_road_class"]["national_highway"] >= 1
    assert an.json()["by_road_class"]["village_road"] >= 1

    # Automated batch routing endpoint runs cleanly for officers/admins
    ar = client.post("/api/v1/potholes/auto-route?use_live=false", headers={"Authorization": f"Bearer {officer_tok}"})
    assert ar.status_code == 200
    assert {"checked", "routed", "still_unclassified"}.issubset(ar.json().keys())


def test_media_privacy_gate_and_corridor_hazard_matching():
    from app.navigation import find_hazards_along_route

    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    rid = str(uuid.uuid4())
    res = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07645, 72.87773, report_id=rid),
    )
    assert res.status_code == 201
    pid = res.json()["pothole_id"]

    # Reject bad MIME type
    bad = client.post(
        f"/api/v1/reports/{rid}/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
        files={"file": ("note.txt", b"hello", "text/plain")},
        data={"blur_status": "blurred_on_device"},
    )
    assert bad.status_code == 415

    # Upload with blur_status=failed -> MUST be blocked (403) on GET
    tiny_png = (
        b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
        b"\x08\x06\x00\x00\x00\x1f\x15c4\x00\x00\x00\rIDATx\x9cc`\x00\x00\x00"
        b"\x02\x00\x01H\xaf\xa4q\x00\x00\x00\x00IEND\xaeB`\x82"
    )
    up_fail = client.post(
        f"/api/v1/reports/{rid}/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
        files={"file": ("p.png", tiny_png, "image/png")},
        data={"blur_status": "failed"},
    )
    assert up_fail.status_code == 201
    assert up_fail.json()["image_url"] is None
    assert client.get(
        f"/api/v1/reports/{rid}/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
    ).status_code == 403

    # Upload a structurally valid PNG (with untrusted blur_status=blurred_on_device)
    # Security contract: server MUST NOT blindly serve it unless real blur ran.
    import struct, zlib
    def _png_chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    valid_png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 2, 0, 0, 0))
        + _png_chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00\x00\xff\x00\x00\x00\x00\x00\xff\xff\xff"))
        + _png_chunk(b"IEND", b"")
    )
    up_untrusted = client.post(
        f"/api/v1/reports/{rid}/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
        files={"file": ("p.png", valid_png, "image/png")},
        data={"blur_status": "blurred_on_device"},
    )
    assert up_untrusted.status_code == 201
    bs = up_untrusted.json()["blur_status"]
    if bs in {"pending", "failed"}:
        assert up_untrusted.json()["image_url"] is None
        assert client.get(
            f"/api/v1/reports/{rid}/image",
            headers={"Authorization": f"Bearer {d1_tok}"},
        ).status_code == 403
    else:
        assert bs == "blurred_server"
        assert client.get(
            f"/api/v1/reports/{rid}/image",
            headers={"Authorization": f"Bearer {d1_tok}"},
        ).status_code == 200

    # Clean up test file from uploads/
    from app.navigation import UPLOADS_DIR
    test_img = UPLOADS_DIR / f"{rid}.png"
    if test_img.exists():
        test_img.unlink()

    # Corridor hazard matcher catches pothole near route, ignores far one
    hits = find_hazards_along_route(
        [[19.0760, 72.8774], [19.0770, 72.8782]],
        [
            {"id": "near", "lat": 19.0765, "lon": 72.8778, "status": "confirmed"},
            {"id": "far", "lat": 19.0900, "lon": 72.8900, "status": "confirmed"},
            {"id": "fixed", "lat": 19.0765, "lon": 72.8778, "status": "repaired"},
        ],
        corridor_m=35.0,
    )
    assert [h["id"] for h in hits] == ["near"]
    assert "plus_code" in hits[0] and "+" in hits[0]["plus_code"]
    assert 40.0 < hits[0]["distance_from_start_m"] < 90.0


def test_plus_code_and_route_alternative_labeling():
    from app.navigation import _label_route_alternatives
    from app.plus_code import encode_plus_code

    # Known Open Location Code reference: Merlion Fountain, Singapore
    assert encode_plus_code(1.286785, 103.854503) == "6PH57VP3+PR"
    assert "+" in encode_plus_code(19.076452, 72.877729)

    labeled = _label_route_alternatives(
        [
            {"route_index": 0, "duration_s": 300.0, "hazard_count": 4, "hazard_score": 10},
            {"route_index": 1, "duration_s": 360.0, "hazard_count": 1, "hazard_score": 2},
            {"route_index": 2, "duration_s": 420.0, "hazard_count": 3, "hazard_score": 6},
        ]
    )
    assert labeled[0]["label"] == "Fastest"
    assert labeled[1]["label"] == "Fewest potholes"
    assert labeled[2]["label"] == "Alt 3"


def test_repair_photo_upload_persists_and_is_rbac_protected():
    import struct, zlib
    from app.navigation import UPLOADS_DIR

    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    d2_id, d2_tok = devs["d2"]
    rider_tok = _login(client, "rider@test.local", "pass-rider")
    officer_tok = _login(client, "officer@test.local", "pass-officer")

    r1 = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07645, 72.87773),
    )
    pid = r1.json()["pothole_id"]
    client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d2_tok}"},
        json=_report_payload(d2_id, 19.07646, 72.87774),
    )
    client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "reported"},
    )
    client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "in_repair"},
    )

    def _chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    valid_png = (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 2, 0, 0, 0))
        + _chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00\x00\xff\x00\x00\x00\x00\x00\xff\xff\xff"))
        + _chunk(b"IEND", b"")
    )

    up = client.post(
        f"/api/v1/potholes/{pid}/repair-evidence/upload",
        headers={"Authorization": f"Bearer {officer_tok}"},
        files={"file": ("repair.png", valid_png, "image/png")},
        data={"notes": "Cold-mix patch completed"},
    )
    assert up.status_code == 201
    ev_id = up.json()["id"]
    img_url = up.json()["image_url"]
    assert img_url == f"/api/v1/repair-evidence/{ev_id}/image"

    # Detail fetch returns saved evidence with real image_url
    detail = client.get(f"/api/v1/potholes/{pid}", headers={"Authorization": f"Bearer {officer_tok}"})
    assert detail.status_code == 200
    assert detail.json()["repair_evidence"][0]["image_url"] == img_url

    # Rider cannot read officer-only repair preview; officer can
    assert client.get(img_url, headers={"Authorization": f"Bearer {rider_tok}"}).status_code == 403
    assert client.get(img_url, headers={"Authorization": f"Bearer {officer_tok}"}).status_code == 200

    # Status transition to awaiting_verification succeeds now that real evidence exists
    mv = client.patch(
        f"/api/v1/potholes/{pid}/status",
        headers={"Authorization": f"Bearer {officer_tok}"},
        json={"status": "awaiting_verification"},
    )
    assert mv.status_code == 200
    assert mv.json()["status"] == "awaiting_verification"

    # Clean up test file
    saved = UPLOADS_DIR / up.json()["storage_key"]
    if saved.exists():
        saved.unlink()


def test_in_app_device_provisioning():
    client, _ = _make_client()
    rider_tok = _login(client, "rider@test.local", "pass-rider")
    prov = client.post(
        "/api/v1/auth/register-device",
        headers={"Authorization": f"Bearer {rider_tok}"},
        json={"label": "Rider Phone App", "kind": "phone_prototype"},
    )
    assert prov.status_code == 201
    did = prov.json()["device_id"]
    dtok = prov.json()["device_token"]

    rep = client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {dtok}"},
        json=_report_payload(did, 19.07645, 72.87773),
    )
    assert rep.status_code == 201
    assert rep.json()["pothole_id"]


def test_security_headers_and_sqli_safety():
    client, _ = _make_client()
    rider_tok = _login(client, "rider@test.local", "pass-rider")
    h = client.get("/api/v1/health")
    assert h.status_code == 200
    assert h.headers["x-content-type-options"] == "nosniff"
    assert h.headers["x-frame-options"] == "DENY"
    assert h.headers["referrer-policy"] == "strict-origin-when-cross-origin"

    # Parameterized SQLi probe returns empty list, never errors or leaks rows
    sqli = client.get(
        "/api/v1/potholes?status=pending%27%20OR%20%271%27=%271",
        headers={"Authorization": f"Bearer {rider_tok}"},
    )
    assert sqli.status_code == 200
    assert sqli.json()["items"] == []


def test_upload_rejects_spoofed_magic_bytes_and_bad_uuid():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    rid = str(uuid.uuid4())
    assert client.post(
        "/api/v1/reports",
        headers={"Authorization": f"Bearer {d1_tok}"},
        json=_report_payload(d1_id, 19.07645, 72.87773, report_id=rid),
    ).status_code == 201

    # HTML disguised as image/jpeg must be rejected (415)
    bad = client.post(
        f"/api/v1/reports/{rid}/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
        files={"file": ("evil.jpg", b"<script>alert(1)</script>", "image/jpeg")},
        data={"blur_status": "blurred_on_device"},
    )
    assert bad.status_code == 415

    # Path traversal report_id rejected (404 or 415)
    trav = client.post(
        "/api/v1/reports/..%2Fevil/image",
        headers={"Authorization": f"Bearer {d1_tok}"},
        files={"file": ("a.png", b"\x89PNG\r\n\x1a\n1234", "image/png")},
        data={"blur_status": "blurred_on_device"},
    )
    assert trav.status_code in {404, 415}


def test_login_rate_limiting_returns_429():
    client, _ = _make_client()
    for _ in range(10):
        res = client.post("/api/v1/auth/login", json={"email": "admin@test.local", "password": "wrong"})
        assert res.status_code == 401
        assert res.headers.get("cache-control") == "no-store"
    blocked = client.post("/api/v1/auth/login", json={"email": "admin@test.local", "password": "wrong"})
    assert blocked.status_code == 429


def test_public_report_status_lookup_is_zero_pii():
    client, devs = _make_client()
    d1_id, d1_tok = devs["d1"]
    payload = _report_payload(d1_id, 19.07645, 72.87773)
    rid = payload["report_id"]
    created = client.post("/api/v1/reports", headers={"Authorization": f"Bearer {d1_tok}"}, json=payload)
    assert created.status_code == 201

    # Invalid UUID -> 400
    assert client.get("/api/v1/public/reports/not-a-uuid/status").status_code == 400
    # Missing valid UUID -> 404
    assert client.get("/api/v1/public/reports/00000000-0000-4000-8000-000000000099/status").status_code == 404
    # Valid report_id without auth -> 200 and zero PII
    pub = client.get(f"/api/v1/public/reports/{rid}/status")
    assert pub.status_code == 200
    data = pub.json()
    assert data["report_id"] == rid
    assert data["status"] == "pending"
    assert data["simulated_authority"] is True
    assert "+" in data["plus_code"]
    assert "device_id" not in data
    assert "owner_user_id" not in data
    assert "email" not in data



