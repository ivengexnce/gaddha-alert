-- Production PostgreSQL 16+ / PostGIS 3.4+ schema for Gaddha Alert
-- Mirrors database.md. Do not apply destructively to existing data.

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

DO $$ BEGIN
  CREATE TYPE user_role AS ENUM ('rider', 'driver', 'officer', 'admin');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE device_kind AS ENUM ('phone_prototype', 'external_pi', 'simulator');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE report_source AS ENUM ('camera', 'jolt', 'manual', 'both');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE pothole_status AS ENUM (
    'pending', 'confirmed', 'reported', 'in_repair',
    'awaiting_verification', 'repaired', 'reopened'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE blur_status AS ENUM (
    'blurred_on_device', 'blurred_server', 'pending', 'no_image', 'failed'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE road_owner_type AS ENUM (
    'nhai_sim', 'state_pwd_sim', 'municipal_sim', 'local_body_sim', 'manual_review'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS road_owners (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT UNIQUE NOT NULL,
  name TEXT NOT NULL,
  owner_type road_owner_type NOT NULL,
  is_simulated BOOLEAN NOT NULL DEFAULT true,
  jurisdiction GEOGRAPHY(MultiPolygon, 4326) NULL
);
CREATE INDEX IF NOT EXISTS idx_road_owners_jurisdiction ON road_owners USING GIST (jurisdiction);

CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  role user_role NOT NULL,
  road_owner_id UUID NULL REFERENCES road_owners(id),
  preferred_locale TEXT NOT NULL DEFAULT 'en' CHECK (preferred_locale IN ('en', 'hi', 'mr')),
  consent_accepted_at TIMESTAMPTZ NULL,
  is_sample BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id UUID NULL REFERENCES users(id),
  kind device_kind NOT NULL,
  label TEXT NOT NULL,
  token_hash TEXT NOT NULL,
  firmware_version TEXT NULL,
  model_version TEXT NULL,
  battery_pct REAL NULL,
  last_temp_c REAL NULL,
  storage_free_pct REAL NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  last_seen_at TIMESTAMPTZ NULL,
  is_sample BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS potholes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  location GEOGRAPHY(Point, 4326) NOT NULL,
  lat DOUBLE PRECISION NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lon DOUBLE PRECISION NOT NULL CHECK (lon BETWEEN -180 AND 180),
  status pothole_status NOT NULL DEFAULT 'pending',
  severity TEXT NOT NULL DEFAULT 'medium' CHECK (severity IN ('low', 'medium', 'high', 'critical')),
  road_owner_id UUID NULL REFERENCES road_owners(id),
  needs_manual_owner_review BOOLEAN NOT NULL DEFAULT true,
  road_class TEXT NOT NULL DEFAULT 'unknown' CHECK (road_class IN (
    'national_highway','state_highway','city_road','urban_road','suburban_road','village_road','unknown'
  )),
  road_name TEXT NULL,
  classification_source TEXT NOT NULL DEFAULT 'unclassified',
  classification_confidence REAL NOT NULL DEFAULT 0.0 CHECK (classification_confidence BETWEEN 0 AND 1),
  distinct_device_count INT NOT NULL DEFAULT 1 CHECK (distinct_device_count >= 0),
  report_count INT NOT NULL DEFAULT 1 CHECK (report_count >= 0),
  latest_confidence REAL NOT NULL CHECK (latest_confidence BETWEEN 0 AND 1),
  depth_estimate_cm REAL NULL CHECK (depth_estimate_cm > 0 AND depth_estimate_cm < 200),
  avg_heading_deg REAL NULL CHECK (avg_heading_deg >= 0 AND avg_heading_deg < 360),
  simulated_complaint_ref TEXT NULL,
  contractor_name TEXT NULL,
  warranty_end_date DATE NULL,
  repaired_at TIMESTAMPTZ NULL,
  last_report_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_sample BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_potholes_location_gist ON potholes USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_potholes_updated_at ON potholes (updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_potholes_status ON potholes (status);

CREATE TABLE IF NOT EXISTS reports (
  report_id UUID PRIMARY KEY,
  pothole_id UUID NOT NULL REFERENCES potholes(id),
  device_id UUID NOT NULL REFERENCES devices(id),
  captured_at TIMESTAMPTZ NOT NULL,
  received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  location GEOGRAPHY(Point, 4326) NOT NULL,
  lat DOUBLE PRECISION NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lon DOUBLE PRECISION NOT NULL CHECK (lon BETWEEN -180 AND 180),
  gps_accuracy_m REAL NOT NULL CHECK (gps_accuracy_m >= 0),
  heading_deg REAL NULL CHECK (heading_deg >= 0 AND heading_deg < 360),
  speed_kmph REAL NULL CHECK (speed_kmph >= 0),
  confidence REAL NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  depth_estimate_cm REAL NULL CHECK (depth_estimate_cm > 0 AND depth_estimate_cm < 200),
  source report_source NOT NULL,
  is_false_report BOOLEAN NOT NULL DEFAULT false,
  is_sample BOOLEAN NOT NULL DEFAULT false
);
CREATE INDEX IF NOT EXISTS idx_reports_location_gist ON reports USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_reports_pothole_captured ON reports (pothole_id, captured_at DESC);

CREATE TABLE IF NOT EXISTS report_media (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id UUID UNIQUE NOT NULL REFERENCES reports(report_id) ON DELETE CASCADE,
  storage_key TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INT NOT NULL CHECK (size_bytes <= 5242880),
  blur_status blur_status NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS repair_evidence (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  pothole_id UUID NOT NULL REFERENCES potholes(id),
  uploaded_by UUID NOT NULL REFERENCES users(id),
  storage_key TEXT NOT NULL,
  notes TEXT NULL,
  decision TEXT NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending', 'approved', 'rejected')),
  verified_by UUID NULL REFERENCES users(id),
  decision_reason TEXT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  decided_at TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS status_history (
  id BIGSERIAL PRIMARY KEY,
  pothole_id UUID NOT NULL REFERENCES potholes(id),
  from_status pothole_status NULL,
  to_status pothole_status NOT NULL,
  changed_by_user_id UUID NULL REFERENCES users(id),
  changed_by_device_id UUID NULL REFERENCES devices(id),
  reason TEXT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS deletion_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  processed_at TIMESTAMPTZ NULL,
  status TEXT NOT NULL CHECK (status IN ('pending', 'completed', 'failed')),
  scope TEXT NOT NULL
);
