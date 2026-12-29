# Architecture — Gaddha Alert

> **Product:** AI-Based Smart Pothole Detection, Accident Risk Reduction & Road Mapping System
> **Loop:** `Detect -> Warn -> Report -> Verify -> Repair -> Track`
> **Safety framing:** This system **helps reduce accident risk**. It does not claim to prevent accidents.
> **Detailed companion specs:** [docs/01-screens-and-flows.md](docs/01-screens-and-flows.md) · [docs/02-data-model-and-api.md](docs/02-data-model-and-api.md) · [docs/03-architecture-and-plan.md](docs/03-architecture-and-plan.md)

---

## 1. High-Level System Architecture

All clients (`apps/mobile/`, `web/frontend/`, `apps/device/`) communicate **only** with the FastAPI backend over `/api/v1` (JSON/multipart over HTTPS). No client talks directly to the database or object storage.

```mermaid
flowchart LR
    subgraph Edge["Field & Prototyping Clients"]
        DEV["apps/device/ (Pi 5 + AI Accelerator, Camera, IMU, GPS, Speaker)"]
        APP["apps/mobile/ (Flutter Android Prototype: Phone Sensors + Ride Sim)"]
    end

    subgraph Cloud["Backend Platform (web/backend/)"]
        API["FastAPI REST API (/api/v1)"]
        AUTH["Auth & RBAC (JWT + Hashed Device Tokens)"]
        MERGE["Idempotent Report Ingest & 10 m Spatial Merge"]
        BLUR["Privacy Gate (Face/Plate Blur Verification)"]
        SIM["Simulated Authority Router (No Gov API Assumed)"]
        DB[("PostgreSQL 16 + PostGIS 3.4")]
        STORE["Private Object Storage (Blurred Media Only)"]
    end

    subgraph Web["Operations & Review (web/frontend/)"]
        UI["React + TypeScript + Vite"]
        MAP3D["Live 3D Map (MapLibre GL 3D Pitch/Buildings + Optional Google 3D Tiles via Env Key)"]
    end

    DEV -->|"HTTPS + Bearer Device Token"| API
    APP -->|"HTTPS + JWT / Device Token"| API
    UI -->|"HTTPS + JWT"| API
    UI --- MAP3D
    API --> AUTH
    API --> MERGE
    API --> BLUR
    API --> SIM
    MERGE --> DB
    BLUR --> STORE
```

---

## 2. Repository Structure

```text
gaddha-alert/
  apps/
    mobile/             # Flutter (Android first): Ride, Map & Nav, Reports, Settings, offline queue
    device/             # Raspberry Pi 5 + AI accelerator runtime & detector unit tests
  web/
    backend/            # Python FastAPI: /api/v1, PostGIS schema, auth/RBAC, merge & status engine
    frontend/           # React + TypeScript + Vite: Overview, Live 3D Map, Potholes, Repairs, Devices, Reports
  ai/
    training/           # Phase 5 dataset prep, VOC->YOLO conversion, eval matrix, training guide
  models/               # Exported model weights (gitignored) + README
  data/                 # Local datasets & manifests (gitignored) + README
  docs/                 # Phase 1 UX, data model, API contract & risk docs
  architecture.md       # This file
  database.md           # Database schema, PostGIS indexes & spatial rules
  security.md           # Auth, RBAC, privacy, blurring, secrets & threat model
  RUN.md                # Single copy-paste command guide
  README.md             # Project Requirements Document (PRD v2)
```

---

## 3. Component Responsibilities

| Component | Stack | Core Responsibility | Explicit Non-Responsibility |
|---|---|---|---|
| `apps/mobile/` | Flutter (Dart), Android first | Prototype detection (phone camera/GPS/IMU) & labelled Ride Simulation, large voice/visual warning (`"Pothole zone ahead. Slow down."`), local offline report queue, idempotent sync, moving lock (`>= 10 km/h`), `en`/`hi`/`mr` i18n | Not the final production hardware detector; never decides final authority repair verification |
| `web/frontend/` | React 19, TypeScript, Vite, MapLibre GL (+ optional Google Maps 3D via `VITE_GOOGLE_MAPS_API_KEY`) | Officer & Admin console: KPIs, live 3D map with pitched camera/extruded buildings & hazard markers, pothole triage, repair verification workflow, simulated complaints routing, device registry, raw report stream, risk heatmap (clearly marked when preview/sample) | Never embeds API keys in source; never calls DB directly; never claims real government API integration |
| `web/backend/` | Python, FastAPI, SQLAlchemy, PostGIS (optional SQLite dev adapter explicitly flagged) | Single API boundary (`/api/v1`), JWT + device token auth, RBAC, idempotent `report_id` ingest, `10 m` duplicate merge, 2-device confirmation, status state machine, reopen rule, simulated authority routing, data deletion | Never serves unblurred media; never fabricates AI depth or unmeasured weather accuracy |
| `apps/device/` | Python on Raspberry Pi 5 + AI accelerator, OpenCV | Final vehicle-mounted hardware: continuous capture, on-device blur, detector inference, IMU jolt capture, NMEA GPS, speaker TTS, offline queue | Deferred to Phase 6 after detector licence decision (`Apache-2.0` vs `AGPL-3.0`) |

---

## 4. Live 3D Map & Mnemonic Road Palette (No Hardcoded Keys)

1. **Default — Zero-Key Live 3D Map (`MapLibre GL ^5.24.1`):**
   - Pitched 3D camera (`pitch: 58°`, `bearing: -20°`), `canvasContextAttributes: { antialias: true }`, Esri `World_Imagery` capped at `maxzoom: 19` (labels `maxzoom: 17`) so high zoom smoothly scales real tiles instead of showing grey placeholders.
   - Optional **`Heading`** toggle (OFF by default; compact `±9 m / ±7 m` when enabled) so satellite tiles stay clean.
   - Mnemonic road-type colours synced across **Backend (`road_classifier.py`), Web (`types.ts`), and Flutter (`pothole.dart`)**: `NH` Blue `#2563EB`, `SH` Green `#15803D`, `CITY` Teal `#0F766E`, `URB` Violet `#7C3AED`, `SUB` Orange `#EA580C`, `VIL` Olive `#65A30D`, `?` Slate `#64748B`.
2. **Optional — Google Maps 3D Tiles / Vector 3D:**
   - Activated **only** when `VITE_GOOGLE_MAPS_API_KEY` is provided in `web/frontend/.env` (never committed).
3. **Android Background Monitoring (`HazardMonitorService.kt`):**
   - Persists cached pothole zones in `SharedPreferences`, catches Android 12–14 `SecurityException` / start restrictions cleanly, and uses `START_NOT_STICKY`.
4. **Master Run Guide:** See [RUN.md](RUN.md) for all startup, emulator, physical phone, test, and Phase 5 commands.

---

## 5. Key Data Flows

1. **On-Device Alert (zero server wait):** Vehicle speed & heading filter cached map potholes within `±35°` cone and dynamic braking distance (`1.5 s` reaction + `4 m/s²` braking estimate). Triggers `"Pothole zone ahead. Slow down."` — never *"swerve"*.
2. **Offline-First Reporting:** Client creates UUIDv4 `report_id`, writes to local queue, posts `POST /api/v1/reports` on reconnect. Server `ON CONFLICT (report_id)` prevents duplicates on retries.
3. **Duplicate Merge & Confirmation:** Reports within `10 m` (configurable `MERGE_RADIUS_M`) merge into one pothole. Second distinct device with `gps_accuracy_m <= 30 m` auto-transitions `pending -> confirmed`.
4. **Simulated Authority Repair Loop:** `confirmed -> reported -> in_repair -> awaiting_verification (photo required) -> repaired`. New valid report after `repaired_at` auto-transitions to `reopened`.
5. **AI & Dataset Licensing Boundary:** Dataset `vidishbijalwan/rdd2022-india-pothole-d40` (subset of RDD2022) is **CC BY-SA 4.0**. Ultralytics YOLO is **AGPL-3.0**. Production closed-source builds must evaluate **Apache-2.0** detectors (`YOLOX`, `RTMDet`, `RT-DETRv2`, `RF-DETR`, `D-FINE`) before Phase 5 training.

---

## 6. Runtime Constraints & Truthful Degradation

| Condition | Behaviour |
|---|---|
| No PostgreSQL/PostGIS in local dev | Backend supports explicit `DATABASE_URL=sqlite:///...` dev mode using Haversine `10 m` merge, clearly tagged `storage_mode: "sqlite_dev"` in `/api/v1/health`. Production requires PostGIS. |
| No `VITE_GOOGLE_MAPS_API_KEY` | Web uses MapLibre GL 3D style automatically with no errors. |
| Offline / poor network | App queues reports locally and serves cached pothole map; web displays persistent offline banner with retry. |
| Sample/seed data | Every seeded row carries `is_sample = true`; UI renders visible `SAMPLE DATA` / `SIMULATED AUTHORITY` badges. |
| Rain, fog, night, water-filled | Marked **targets to test**; no unmeasured accuracy figures displayed. |
