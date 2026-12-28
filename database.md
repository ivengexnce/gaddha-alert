# Database Design — Gaddha Alert

> **Production Target:** PostgreSQL 16+ with PostGIS 3.4+ (`SRID 4326`, `GEOGRAPHY` types for metre-accurate queries).
> **Local Dev / Test Fallback:** Explicit SQLite mode (`storage_mode: "sqlite_dev"`) with matching table names, `report_id` uniqueness, and Haversine `10 m` distance merge for machines without Docker/PostgreSQL. Production must use PostGIS.
> **Full API spec:** [docs/02-data-model-and-api.md](docs/02-data-model-and-api.md)

---

## 1. Entity-Relationship Diagram

```mermaid
erDiagram
    USERS ||--o{ DEVICES : owns
    USERS ||--o{ STATUS_HISTORY : records
    USERS ||--o{ DELETION_REQUESTS : requests
    ROAD_OWNERS ||--o{ POTHOLES : assigned_to
    ROAD_OWNERS ||--o{ USERS : employs
    POTHOLES ||--o{ REPORTS : aggregates
    POTHOLES ||--o{ STATUS_HISTORY : tracks
    POTHOLES ||--o{ REPAIR_EVIDENCE : verifies
    DEVICES ||--o{ REPORTS : submits
    REPORTS ||--o| REPORT_MEDIA : attaches
```

---

## 2. Core Enums

- `user_role`: `rider`, `driver`, `officer`, `admin`
- `device_kind`: `phone_prototype`, `external_pi`, `simulator`
- `report_source`: `camera`, `jolt`, `manual`, `both`
- `pothole_status`: `pending`, `confirmed`, `reported`, `in_repair`, `awaiting_verification`, `repaired`, `reopened`
- `blur_status`: `blurred_on_device`, `blurred_server`, `pending`, `no_image`, `failed`
- `road_owner_type`: `nhai_sim`, `state_pwd_sim`, `municipal_sim`, `local_body_sim`, `manual_review`
- `severity_level` *(derived preview / Phase 7 tuned)*: `low`, `medium`, `high`, `critical`

---

## 3. Core Tables & Constraints

### `users`
- `id UUID PK`, `email TEXT UNIQUE NOT NULL`, `password_hash TEXT NOT NULL`, `full_name TEXT`, `role user_role NOT NULL`
- `road_owner_id UUID NULL FK -> road_owners(id)`
- `preferred_locale TEXT NOT NULL DEFAULT 'en' CHECK (preferred_locale IN ('en','hi','mr'))`
- `consent_accepted_at TIMESTAMPTZ NULL`, `is_sample BOOLEAN NOT NULL DEFAULT false`
- `created_at TIMESTAMPTZ NOT NULL`, `deleted_at TIMESTAMPTZ NULL`

### `devices`
- `id UUID PK` (`device_id`), `owner_user_id UUID NULL FK -> users(id)`
- `kind device_kind NOT NULL`, `label TEXT NOT NULL`
- `token_hash TEXT NOT NULL` *(SHA-256/Argon2 hash; raw token shown once on creation)*
- `firmware_version TEXT NULL`, `model_version TEXT NULL`
- `battery_pct REAL NULL`, `last_temp_c REAL NULL`, `storage_free_pct REAL NULL` *(optional device-health telemetry)*
- `is_active BOOLEAN NOT NULL DEFAULT true`, `last_seen_at TIMESTAMPTZ NULL`
- `is_sample BOOLEAN NOT NULL DEFAULT false`, `created_at TIMESTAMPTZ NOT NULL`

### `road_owners`
- `id UUID PK`, `code TEXT UNIQUE NOT NULL`, `name TEXT NOT NULL`, `owner_type road_owner_type NOT NULL`
- `is_simulated BOOLEAN NOT NULL DEFAULT true`
- `jurisdiction GEOGRAPHY(MultiPolygon, 4326) NULL` *(PostGIS GiST indexed; `NULL` routes to manual review)*

### `potholes`
- `id UUID PK`
- `location GEOGRAPHY(Point, 4326) NOT NULL` *(PostGIS GiST)* + `lat DOUBLE PRECISION`, `lon DOUBLE PRECISION` for fast JSON serialization / SQLite dev
- `status pothole_status NOT NULL DEFAULT 'pending'`
- `severity severity_level NOT NULL DEFAULT 'medium'` *(computed transparently from depth/confidence when available; editable)*
- `road_owner_id UUID NULL FK -> road_owners(id)`
- `needs_manual_owner_review BOOLEAN NOT NULL DEFAULT true`
- `distinct_device_count INT NOT NULL DEFAULT 1 CHECK (distinct_device_count >= 0)`
- `report_count INT NOT NULL DEFAULT 1 CHECK (report_count >= 0)`
- `latest_confidence REAL NOT NULL CHECK (latest_confidence >= 0 AND latest_confidence <= 1)`
- `depth_estimate_cm REAL NULL CHECK (depth_estimate_cm > 0 AND depth_estimate_cm < 200)`
- `avg_heading_deg REAL NULL CHECK (avg_heading_deg >= 0 AND avg_heading_deg < 360)`
- `simulated_complaint_ref TEXT NULL`, `contractor_name TEXT NULL`, `warranty_end_date DATE NULL`
- `repaired_at TIMESTAMPTZ NULL`, `last_report_at TIMESTAMPTZ NOT NULL`
- `is_sample BOOLEAN NOT NULL DEFAULT false`, `created_at TIMESTAMPTZ NOT NULL`, `updated_at TIMESTAMPTZ NOT NULL`

### `reports`
- **`report_id UUID PK`** *(client-generated idempotency key — duplicate retries never create a second row)*
- `pothole_id UUID NOT NULL FK -> potholes(id)`
- `device_id UUID NOT NULL FK -> devices(id)`
- `captured_at TIMESTAMPTZ NOT NULL`, `received_at TIMESTAMPTZ NOT NULL DEFAULT now()`
- `location GEOGRAPHY(Point, 4326) NOT NULL` + `lat DOUBLE PRECISION`, `lon DOUBLE PRECISION`
- `gps_accuracy_m REAL NOT NULL CHECK (gps_accuracy_m >= 0)`
- `heading_deg REAL NULL CHECK (heading_deg >= 0 AND heading_deg < 360)`
- `speed_kmph REAL NULL CHECK (speed_kmph >= 0)`
- `confidence REAL NOT NULL CHECK (confidence >= 0 AND confidence <= 1)`
- `depth_estimate_cm REAL NULL CHECK (depth_estimate_cm > 0 AND depth_estimate_cm < 200)`
- `source report_source NOT NULL`
- `road_name_hint TEXT NULL`, `weather_hint TEXT NULL`
- `is_false_report BOOLEAN NOT NULL DEFAULT false`
- `is_sample BOOLEAN NOT NULL DEFAULT false`

### `report_media`
- `id UUID PK`, `report_id UUID UNIQUE FK -> reports(report_id) ON DELETE CASCADE`
- `storage_key TEXT NOT NULL`, `mime_type TEXT NOT NULL`, `size_bytes INT NOT NULL CHECK (size_bytes <= 5242880)`
- `blur_status blur_status NOT NULL`, `created_at TIMESTAMPTZ NOT NULL`, `expires_at TIMESTAMPTZ NULL`

### `repair_evidence`
- `id UUID PK`, `pothole_id UUID NOT NULL FK -> potholes(id)`
- `uploaded_by UUID NOT NULL FK -> users(id)`, `storage_key TEXT NOT NULL`, `notes TEXT`
- `decision TEXT NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending','approved','rejected'))`
- `verified_by UUID NULL FK -> users(id)`, `decision_reason TEXT NULL`
- `created_at TIMESTAMPTZ NOT NULL`, `decided_at TIMESTAMPTZ NULL`

### `status_history` *(Append-Only Audit Log)*
- `id BIGSERIAL PK`, `pothole_id UUID NOT NULL FK -> potholes(id)`
- `from_status pothole_status NULL`, `to_status pothole_status NOT NULL`
- `changed_by_user_id UUID NULL FK -> users(id)`, `changed_by_device_id UUID NULL FK -> devices(id)`
- `reason TEXT NULL`, `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`

### `deletion_requests`
- `id UUID PK`, `user_id UUID NOT NULL FK -> users(id)`
- `requested_at TIMESTAMPTZ NOT NULL`, `processed_at TIMESTAMPTZ NULL`
- `status TEXT NOT NULL CHECK (status IN ('pending','completed','failed'))`, `scope TEXT NOT NULL`

---

## 4. Spatial & Query Indexes (PostGIS)

```sql
CREATE INDEX idx_potholes_location_gist ON potholes USING GIST (location);
CREATE INDEX idx_potholes_updated_at ON potholes (updated_at DESC);
CREATE INDEX idx_potholes_status ON potholes (status);
CREATE INDEX idx_potholes_road_owner ON potholes (road_owner_id) WHERE road_owner_id IS NOT NULL;
CREATE INDEX idx_reports_location_gist ON reports USING GIST (location);
CREATE INDEX idx_reports_pothole_captured ON reports (pothole_id, captured_at DESC);
CREATE INDEX idx_reports_device_captured ON reports (device_id, captured_at DESC);
CREATE INDEX idx_status_history_pothole ON status_history (pothole_id, created_at DESC);
CREATE INDEX idx_road_owners_jurisdiction ON road_owners USING GIST (jurisdiction);
```

---

## 5. Spatial Merge, Confirmation & Reopen Rules

1. **Idempotency:** `INSERT ... ON CONFLICT (report_id) DO NOTHING`. Returns `200 OK` with `duplicate: true` and existing pothole state.
2. **Duplicate merge (`MERGE_RADIUS_M = 10`):**
   - PostGIS query: `ST_DWithin(p.location, ST_SetSRID(ST_MakePoint(:lon, :lat), 4326)::geography, :radius_m)` ordered by `ST_Distance`.
   - Use transactional row/advisory lock on quantized `(floor(lat*10000), floor(lon*10000))` to avoid concurrent duplicate pothole creation.
3. **Accuracy gate:** Reports with `gps_accuracy_m > 30` are stored as `pending` but cannot auto-confirm or auto-reopen until a sharper fix (`<= 30 m`) corroborates them.
4. **Second-device confirmation:** `COUNT(DISTINCT device_id)` among non-false reports with `gps_accuracy_m <= 30`. When `>= 2` and `status = 'pending'`, transition to `confirmed` and log `status_history`.
5. **Reopening:** If `status = 'repaired'` and a valid report (`captured_at > repaired_at`, `gps_accuracy_m <= 30`, not false) merges within `10 m`, transition to `reopened` and log `status_history`.
6. **Non-detection never auto-closes:** A vehicle driving past without detecting a pothole does not mark it repaired.

---

## 6. Migrations & Data Retention

- Production schema evolves only via versioned, reversible **Alembic** migrations (never destructive `DROP` without backup).
- Sample seed rows always set `is_sample = true` so they can be cleanly distinguished and purged (`DELETE FROM ... WHERE is_sample = true`).
- Raw unblurred images are never persisted; images with `blur_status = 'failed'` are quarantined and scheduled for deletion.
- Deletion requests unlink personal user/device metadata while preserving anonymised hazard coordinates unless full erasure is explicitly requested.
