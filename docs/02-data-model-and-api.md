# Phase 1 — Data Model & API Contract

> **Status:** Specification only (Phase 1). No migrations or backend code created yet.
> **Database:** PostgreSQL 16+ with PostGIS 3.4+ (`SRID 4326`).
> **API:** JSON over HTTPS (HTTP only for local dev), base path `/api/v1`. Auth required on all endpoints except `/health` and `/auth/login`.

---

## 1. Entity-Relationship Diagram

```mermaid
erDiagram
    USERS ||--o{ DEVICES : owns
    USERS ||--o{ STATUS_HISTORY : changes
    USERS ||--o{ DELETION_REQUESTS : submits
    ROAD_OWNERS ||--o{ POTHOLES : assigned_to
    ROAD_OWNERS ||--o{ USERS : employs
    POTHOLES ||--o{ REPORTS : aggregates
    POTHOLES ||--o{ STATUS_HISTORY : tracks
    POTHOLES ||--o{ REPAIR_EVIDENCE : verifies
    DEVICES ||--o{ REPORTS : sends
    REPORT_MEDIA ||--|| REPORTS : attaches
```

---

## 2. Database Schema (PostgreSQL + PostGIS)

### 2.1 Enums
```sql
CREATE TYPE user_role AS ENUM ('rider', 'driver', 'officer', 'admin');
CREATE TYPE device_kind AS ENUM ('phone_prototype', 'external_pi', 'simulator');
CREATE TYPE report_source AS ENUM ('camera', 'jolt', 'manual', 'both');
CREATE TYPE pothole_status AS ENUM (
  'pending',
  'confirmed',
  'reported',
  'in_repair',
  'awaiting_verification',
  'repaired',
  'reopened'
);
CREATE TYPE blur_status AS ENUM ('blurred_on_device', 'blurred_server', 'pending', 'no_image', 'failed');
CREATE TYPE road_owner_type AS ENUM ('nhai_sim', 'state_pwd_sim', 'municipal_sim', 'local_body_sim', 'manual_review');
```

### 2.2 Core Tables

| Table | Purpose & Key Columns | Indexes / Constraints |
|---|---|---|
| `users` | `id UUID PK`, `email TEXT UNIQUE NOT NULL`, `password_hash TEXT NOT NULL`, `role user_role NOT NULL`, `road_owner_id UUID NULL FK`, `preferred_locale TEXT DEFAULT 'en' CHECK IN ('en','hi','mr')`, `consent_accepted_at TIMESTAMPTZ`, `is_sample BOOLEAN DEFAULT false`, `created_at TIMESTAMPTZ`, `deleted_at TIMESTAMPTZ NULL` | Partial index on `email WHERE deleted_at IS NULL` |
| `devices` | `id UUID PK` (`device_id`), `owner_user_id UUID NULL FK`, `kind device_kind NOT NULL`, `label TEXT`, `token_hash TEXT NOT NULL`, `firmware_version TEXT`, `model_version TEXT`, `is_active BOOLEAN DEFAULT true`, `last_seen_at TIMESTAMPTZ`, `is_sample BOOLEAN DEFAULT false`, `created_at TIMESTAMPTZ` | Index on `owner_user_id`, `is_active` |
| `road_owners` | `id UUID PK`, `code TEXT UNIQUE`, `name TEXT NOT NULL`, `owner_type road_owner_type NOT NULL`, `is_simulated BOOLEAN NOT NULL DEFAULT true`, `jurisdiction GEOGRAPHY(MultiPolygon, 4326) NULL` | GiST on `jurisdiction` (when polygons loaded; fallback = `manual_review`) |
| `potholes` | `id UUID PK`, `location GEOGRAPHY(Point, 4326) NOT NULL`, `status pothole_status NOT NULL DEFAULT 'pending'`, `road_owner_id UUID NULL FK`, `needs_manual_owner_review BOOLEAN NOT NULL DEFAULT true`, `distinct_device_count INT NOT NULL DEFAULT 1`, `report_count INT NOT NULL DEFAULT 1`, `latest_confidence REAL NOT NULL CHECK (0 <= latest_confidence AND latest_confidence <= 1)`, `depth_estimate_cm REAL NULL CHECK (depth_estimate_cm > 0 AND depth_estimate_cm < 200)`, `avg_heading_deg REAL NULL CHECK (0 <= avg_heading_deg AND avg_heading_deg < 360)`, `simulated_complaint_ref TEXT NULL`, `repaired_at TIMESTAMPTZ NULL`, `is_sample BOOLEAN NOT NULL DEFAULT false`, `created_at TIMESTAMPTZ NOT NULL`, `updated_at TIMESTAMPTZ NOT NULL` | **GiST** on `location`, btree on `(updated_at)`, btree on `(status)`, btree on `(road_owner_id)` |
| `reports` | `report_id UUID PK` *(client-generated idempotency key)*, `pothole_id UUID NOT NULL FK -> potholes`, `device_id UUID NOT NULL FK -> devices`, `captured_at TIMESTAMPTZ NOT NULL`, `received_at TIMESTAMPTZ NOT NULL DEFAULT now()`, `location GEOGRAPHY(Point, 4326) NOT NULL`, `lat DOUBLE PRECISION NOT NULL CHECK (-90<=lat AND lat<=90)`, `lon DOUBLE PRECISION NOT NULL CHECK (-180<=lon AND lon<=180)`, `gps_accuracy_m REAL NOT NULL CHECK (gps_accuracy_m >= 0)`, `heading_deg REAL NULL CHECK (0<=heading_deg AND heading_deg<360)`, `speed_kmph REAL NULL CHECK (speed_kmph >= 0)`, `confidence REAL NOT NULL CHECK (0<=confidence AND confidence<=1)`, `depth_estimate_cm REAL NULL`, `source report_source NOT NULL`, `is_false_report BOOLEAN NOT NULL DEFAULT false`, `is_sample BOOLEAN NOT NULL DEFAULT false` | **PK `report_id` guarantees no duplicate reports**, GiST on `location`, btree on `(pothole_id, captured_at DESC)`, btree on `(device_id, captured_at DESC)` |
| `report_media` | `id UUID PK`, `report_id UUID UNIQUE FK -> reports ON DELETE CASCADE`, `storage_key TEXT NOT NULL`, `mime_type TEXT NOT NULL`, `size_bytes INT NOT NULL`, `blur_status blur_status NOT NULL`, `expires_at TIMESTAMPTZ NULL`, `created_at TIMESTAMPTZ NOT NULL` | Never store unblurred images permanently; reject/quarantine `blur_status = 'failed'` |
| `repair_evidence` | `id UUID PK`, `pothole_id UUID NOT NULL FK -> potholes`, `uploaded_by UUID NOT NULL FK -> users`, `storage_key TEXT NOT NULL`, `notes TEXT`, `verified_by UUID NULL FK -> users`, `decision TEXT CHECK IN ('pending','approved','rejected')`, `decision_reason TEXT`, `created_at TIMESTAMPTZ`, `decided_at TIMESTAMPTZ NULL` | Index on `(pothole_id, created_at DESC)` |
| `status_history` | `id BIGSERIAL PK`, `pothole_id UUID NOT NULL FK -> potholes`, `from_status pothole_status NULL`, `to_status pothole_status NOT NULL`, `changed_by_user_id UUID NULL FK -> users`, `changed_by_device_id UUID NULL FK -> devices`, `reason TEXT`, `created_at TIMESTAMPTZ NOT NULL DEFAULT now()` | Append-only audit log; index on `(pothole_id, created_at DESC)` |
| `deletion_requests` | `id UUID PK`, `user_id UUID NOT NULL FK`, `requested_at TIMESTAMPTZ`, `processed_at TIMESTAMPTZ NULL`, `status TEXT CHECK IN ('pending','completed','failed')`, `scope TEXT` | Satisfies privacy data-deletion rule |

### 2.3 Future-Ready Fields (Not Built in Core)
Keep core schema lean. Phase 7 (Advanced Features) adds via **new reversible migrations** only:
- `severity_level` (derived from depth + confidence + traffic once validated)
- `contractors`, `warranty_end_date` (contractor & warranty tracking)
- `confidence_decay_at` (decay job)
- `device_health_events` (uptime, thermal, storage alerts)
- `weather_condition` (caution alerts, after testing)

---

## 3. Core Algorithms (Exact Rules — No Fake Logic)

1. **Idempotency (`report_id`):**
   - Client generates UUIDv4 `report_id` once before queueing.
   - `INSERT INTO reports (...) VALUES (...) ON CONFLICT (report_id) DO NOTHING`.
   - If conflict occurs: return `200 OK` with existing `{ report_id, pothole_id, status, duplicate: true }` — **never insert a second row or double-increment counts**.
2. **Duplicate Merging (configurable `MERGE_RADIUS_M = 10`):**
   - Inside a DB transaction (with row lock / advisory lock on quantized grid cell to prevent race conditions):
   - Query nearest pothole within `ST_DWithin(p.location, new_point, MERGE_RADIUS_M)` (start: `10 m`).
   - Also check `gps_accuracy_m`: reports with `gps_accuracy_m > 30 m` are accepted as `pending` **but flagged** and do not auto-confirm existing potholes until a sharper fix (`<= 30 m`) agrees.
   - If match found: link report to existing `pothole_id`; recompute centroid (`ST_Centroid` weighted average of non-false reports), `report_count`, and `distinct_device_count`.
   - If no match: create new `potholes` row with `status = 'pending'`.
3. **Second-Device Confirmation:**
   - When `distinct_device_count >= 2` (excluding `is_false_report = true` and poor-accuracy reports `> 30 m`) and status is `pending` -> auto-transition to `confirmed`, append `status_history`.
4. **Reopening After Repair:**
   - When status is `repaired` and a **new** valid report (`captured_at > repaired_at`, `gps_accuracy_m <= 30 m`) lands within `MERGE_RADIUS_M` -> transition to `reopened`, append `status_history`.
   - A later vehicle *not* detecting a pothole never auto-closes it.
5. **Road-Owner Routing:**
   - Lookup `ST_Covers(ro.jurisdiction, pothole.location)`.
   - If exactly 1 polygon matches -> assign `road_owner_id`, `needs_manual_owner_review = false`.
   - If 0 or >1 polygons match (or polygons not yet loaded) -> `road_owner_id = NULL`, `needs_manual_owner_review = true`.
6. **Status Transition Machine (Server-Enforced):**
   ```
   pending -> confirmed (system or authority) | reported (authority override w/ reason)
   confirmed -> reported
   reported -> in_repair
   in_repair -> awaiting_verification (requires repair photo)
   awaiting_verification -> repaired (approve) | in_repair (reject w/ reason)
   repaired -> reopened (system on new report or authority w/ reason)
   reopened -> reported | in_repair
   ```
   Any other transition returns `409 Conflict`.

---

## 4. REST API Contract (`/api/v1`)

### 4.1 Authentication & RBAC
- **Devices (`app` prototype, `device/` Pi):** `Authorization: Bearer <device_token>` (opaque 256-bit token hashed with Argon2/SHA-256 in DB; rotatable/revocable).
- **Users (`web/frontend/`, `app` user session):** Short-lived JWT access token (`HS256`/`RS256` from env secret — **never hardcoded**) + refresh token.

| Endpoint | `rider`/`driver` | `device` | `officer` | `admin` |
|---|---|---|---|---|
| `POST /api/v1/reports` | Yes (via linked device) | Yes | No | Yes (testing) |
| `GET /api/v1/potholes` | Yes | Yes (map sync) | Yes | Yes |
| `GET /api/v1/potholes/{id}` | Yes | Yes | Yes | Yes |
| `PATCH /api/v1/potholes/{id}/status` | **403** | **403** | Yes | Yes |
| Supporting: `/auth/*` | Public login / self | — | Public login / self | Public login / self |
| Supporting: `/devices/*` | Own only | Self heartbeat | Read | Full CRUD + revoke |
| Supporting: `/me/data-deletion` | Self | — | Self | Admin process |
| Supporting: `/reports/{id}/flag` | — | — | — | Yes |
| Supporting: `/potholes/{id}/repair-evidence` | — | — | Yes | Yes |

### 4.2 Required Core Endpoints

#### `POST /api/v1/reports`
Accepts `multipart/form-data` (when uploading `image` file) or `application/json` (when `image` is omitted/null or base64 — Phase 3 picks multipart + optional JSON schema). Required fields:

| Field | Type | Constraints | Notes |
|---|---|---|---|
| `report_id` | UUID string | Required | Client-generated idempotency key |
| `device_id` | UUID string | Required | Must match authenticated device |
| `captured_at` | ISO-8601 UTC | Required | Reject > 5 min in future |
| `lat` | float | `-90..90` | WGS84 |
| `lon` | float | `-180..180` | WGS84 |
| `gps_accuracy_m` | float | `>= 0` | Horizontal accuracy estimate |
| `heading_deg` | float \| null | `0..359.99` | Direction of travel |
| `speed_kmph` | float \| null | `>= 0` | Vehicle speed at capture |
| `confidence` | float | `0..1` | Detection confidence (model or manual=`1.0`) |
| `depth_estimate_cm` | float \| null | `>0..200` or `null` | Nullable; never fabricate |
| `source` | enum | `camera \| jolt \| manual \| both` | Detection origin |
| `image` | file \| null | JPEG/PNG/WebP, max `5 MB` | Must be blurred on device or blurred server-side before public read |

- **201 Created** (new report):
  ```json
  {
    "report_id": "550e8400-e29b-41d4-a716-446655440000",
    "pothole_id": "11111111-2222-3333-4444-555555555555",
    "status": "pending",
    "merged": false,
    "duplicate": false,
    "distinct_device_count": 1,
    "needs_manual_owner_review": true
  }
  ```
- **200 OK** (repeated `report_id`): same shape with `"duplicate": true`.
- **Errors:** `400/422` validation, `401` unauthenticated, `403` device mismatch/revoked, `413` image > 5 MB, `415` bad MIME type, `429` rate limit.

#### `GET /api/v1/potholes?bbox=&updated_since=&status=&limit=`
- `bbox`: `minLon,minLat,maxLon,maxLat` (validated, max area guard to prevent scraping entire DB).
- `updated_since`: ISO-8601 UTC timestamp for incremental offline map sync.
- `limit`: default `200`, max `1000`.
- **200 OK:**
  ```json
  {
    "items": [
      {
        "id": "11111111-2222-3333-4444-555555555555",
        "lat": 19.076,
        "lon": 72.8777,
        "status": "confirmed",
        "distinct_device_count": 2,
        "report_count": 3,
        "latest_confidence": 0.84,
        "depth_estimate_cm": null,
        "road_owner": null,
        "needs_manual_owner_review": true,
        "is_sample": true,
        "updated_at": "2026-12-28T08:00:00Z"
      }
    ],
    "next_updated_since": "2026-12-28T08:00:00Z",
    "has_more": false
  }
  ```

#### `GET /api/v1/potholes/{id}`
Returns full pothole object + `status_history[]`, `repair_evidence[]`, `simulated_complaint_ref`, and sanitised `reports[]` (no raw unblurred image URLs, no personal emails). `404` if missing.

#### `PATCH /api/v1/potholes/{id}/status` *(authority only: `officer`, `admin`)*
Request:
```json
{
  "status": "in_repair",
  "reason": "Simulated municipal crew assigned",
  "road_owner_id": null
}
```
- **200 OK:** updated pothole summary + new `status_history` entry.
- **403 Forbidden:** non-authority roles (`rider`, `driver`, `device`).
- **409 Conflict:** illegal status transition or missing repair evidence when moving to `awaiting_verification`.

### 4.3 Standard Error Envelope
```json
{
  "error": {
    "code": "INVALID_TRANSITION",
    "message": "Cannot move pothole from pending directly to repaired.",
    "request_id": "req_01H..."
  }
}
```

### 4.4 Privacy & Data Rules
- **Face & plate blurring:** On-device blur preferred (`blurred_on_device`). If image arrives unblurred, backend stores in private quarantine and runs server-side blur before serving; images with `blur_status = 'failed'` are never served to clients.
- **Retention & deletion:** `POST /api/v1/me/data-deletion` removes PII/device linkage and creates an auditable tombstone; anonymised road-condition coordinates may remain unless full erasure is requested.
- **No secrets in code:** DB URL, JWT secret, storage creds loaded strictly from environment variables (`.env.example` with placeholders only).
- **Sample data labeling:** Seeded rows set `is_sample = true`; UI displays `SAMPLE DATA` badge whenever `is_sample` is true.
