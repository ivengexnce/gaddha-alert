# Gaddha Alert — AI-Based Smart Pothole Detection, Accident Risk Reduction & Road Mapping System

**Mini Project · Project Requirements Document (v2) & Repository Guide**

> **Detect → Warn → Report → Verify → Repair → Track**
>
> This system **helps reduce accident risk** for cars and electric scooters. It does **not** guarantee accident prevention. Alert copy is strictly **`"Pothole zone ahead. Slow down."`** — never *"swerve"*.

![How the pothole device works on the road](system-diagram.svg)

---

## Contents

- [1. Overview](#1-overview)
- [2. Problem Statement](#2-problem-statement)
- [3. Solution](#3-solution)
- [4. Detection and Warning by Condition](#4-detection-and-warning-by-condition)
- [5. System Workflow](#5-system-workflow)
- [6. Duplicate Verification](#6-duplicate-verification)
- [7. Pothole Lifecycle](#7-pothole-lifecycle)
- [8. Report Contents](#8-report-contents)
- [9. Functional Requirements](#9-functional-requirements)
- [10. Road Ownership](#10-road-ownership)
- [11. Repairs and Citizen Action](#11-repairs-and-citizen-action)
- [12. Existing Work and Our Focus](#12-existing-work-and-our-focus)
- [13. Test Plan](#13-test-plan)
- [14. Risks](#14-risks)
- [15. Repository Structure & Status](#15-repository-structure--status)
- [16. Engineering Documentation](#16-engineering-documentation)
- [17. API Snapshot (`/api/v1`)](#17-api-snapshot-apiv1)
- [18. Quick Start](#18-quick-start)
- [19. Dataset & Model Licences](#19-dataset--model-licences)
- [20. Verification Status](#20-verification-status)
- [21. Privacy, Safety & Disclaimers](#21-privacy-safety--disclaimers)

---

## 1. Overview

Our own vehicle-mounted device detects potholes automatically, warns the driver or rider, generates a report and sends it to a central system. The system maps each pothole, routes it to the road owner and tracks whether the repair holds.

**One-line pitch:** a device that finds potholes, warns road users and checks whether repairs hold.

### Objectives
1. Detect potholes automatically using the device.
2. Warn about mapped and visible potholes, including in difficult weather.
3. Generate and send reports without user action.
4. Help reduce accident risk.
5. Track repairs and detect potholes that return.

---

## 2. Problem Statement

- Potholes and damaged roads cause accidents and sudden braking.
- Rain, muddy water, fog, darkness and night glare hide potholes, loose gravel and broken edges.
- Manual inspection is slow, and road damage is poorly tracked.
- Repeated, poor-quality repairs and weak contractor tracking waste limited budgets.
- Overloaded trucks wear roads much faster.
- Responsibility is split between several road authorities.

---

## 3. Solution

| Part | Role |
|---|---|
| **External device** | Detects potholes, warns, generates and sends reports |
| **Companion app** | Map, navigation and report history (no pothole detection in final product; phone sensors + ride simulation used for prototyping only) |
| **Central system** | Matches duplicates, routes complaints, tracks repairs |
| **Authority dashboard** | Repair status, live 3D map, and verification |

### Device components
Camera, motion sensors, GPS, speaker, voice assistant, maps/navigation, LED screen, processing unit and a data connection.

**Prototype priority:** camera, motion sensors, GPS, speaker and processing unit first. Screen, voice assistant and navigation later.

### Proposed first users
Buses, municipal vehicles and delivery fleets, since they repeat routes. This still needs validation with real users and buyers.

---

## 4. Detection and Warning by Condition

These are **targets to be tested**, not proven capabilities. No unmeasured accuracy is claimed.

| Condition | Approach | Main limitation |
|---|---|---|
| Day | Camera detection | Shadows and patches can cause false alarms |
| Darkness | Low-light camera, added light, night training data | Glare and limited range |
| Rain | Sealed hooded lens, rain data, multi-frame check | Drops and reflections |
| Fog | Measure real camera range, test other sensors | Visibility may be too short for a useful warning |
| Water-filled | Suspicious-patch detection, map and jolt history | Camera cannot judge depth |

**Fallback:** GPS warnings for mapped potholes do not depend on the camera. They cannot cover potholes nobody has recorded, and GPS error means the alert should say `"Pothole zone ahead. Slow down."`

---

## 5. System Workflow

```mermaid
flowchart TD
    A["Vehicle moving"] --> B["GPS checks stored map"]
    A --> C["Camera and motion sensors"]
    B -->|Known pothole ahead| W["Voice and screen warning"]
    C --> D{"Pothole detected?"}
    D -->|No| A
    D -->|Yes| W
    D -->|Yes| E["Generate report"]
    E --> F{"Network available?"}
    F -->|No| G["Store on device"]
    G --> F
    F -->|Yes| H["Send to central system"]
    H --> I{"Duplicate?"}
    I -->|Yes| J["Add as evidence"]
    I -->|No| K["Create pending report"]
```

A jolt is felt on impact, so it cannot warn the current vehicle. It helps warn later ones.

### When Vehicle 1 has a pothole ahead

| Case | What the device does |
|---|---|
| Already on the map | Warns from GPS in advance, like any later vehicle, then checks with the camera. |
| New and visible | Camera detects it, sounds an immediate `"Pothole zone ahead. Slow down."` alert, then reports it. |
| New but hidden | No advance warning. The motion sensor records the hit and later vehicles are warned. |

The alert is generated on the device, so it does not wait for the server.

**Timing limit (estimate):** assuming 1.5 s reaction time and 4 m/s² braking, slowing to 20 km/h takes about 56 m from 60 km/h, but about 17 m from 30 km/h. A camera may not detect a new pothole far enough ahead at higher speeds. Test the real detection range.

---

## 6. Duplicate Verification

```mermaid
sequenceDiagram
    participant V1 as Vehicle 1
    participant V2 as Vehicle 2
    participant S as System
    participant A as Road Authority (Simulated)
    V1->>S: New pothole report
    S->>S: Mark as Pending
    V2->>S: Report at same location (<= 10 m, GPS acc <= 30 m)
    S->>S: Match and mark Confirmed
    S->>A: File one complaint
    A->>S: Repair image
    S->>S: Verify repair
```

A later vehicle not detecting the pothole does not close it on its own.

---

## 7. Pothole Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Pending
    Pending --> Confirmed: Second report
    Confirmed --> Reported: Complaint filed
    Reported --> InRepair: Work starts
    InRepair --> AwaitingVerification: Image uploaded
    AwaitingVerification --> Repaired: Verified
    AwaitingVerification --> InRepair: Rejected
    Repaired --> Reopened: Detected again
    Reopened --> Reported: Complaint refiled
```

---

## 8. Report Contents

Exact GPS location (with accuracy), date and time, blurred image, estimated depth (nullable), sensor reading, detection confidence, heading, speed, source (`camera | jolt | manual | both`), device ID, idempotent `report_id`, and status.

---

## 9. Functional Requirements

| ID | Requirement |
|---|---|
| F1 | Detect potholes on the device, without waiting for the network. |
| F2 | Warn by voice for mapped or visible potholes. |
| F3 | Create reports automatically. |
| F4 | Store reports offline and send them when connected. |
| F5 | Show potholes on a live map. |
| F6 | Merge duplicate reports (start radius: 10 m). |
| F7 | Route complaints to the road owner (manual review when unknown). |
| F8 | Track repair, contractor and repeat failure. |
| F9 | Blur faces and number plates. |

---

## 10. Road Ownership

No live government API is assumed; routing and complaints currently run against a clearly badged **Simulated Authority**.

| Road | Authority |
|---|---|
| National Highways | NHAI or relevant central agency |
| State Highways | State PWD |
| City roads | Municipal corporation (BMC in Mumbai) |
| Village and suburban roads | Local body, to be confirmed by location |

---

## 11. Repairs and Citizen Action

Mumbai timelines from team notes, **not yet verified**:

| Issue | Time |
|---|---|
| Highway pothole | 24–48 hours |
| Unstable slope | 2–7 days |
| Cracks | 7–15 days |
| Rutting | 15–30 days |

The noted 5–10 year contractor liability depends on the contract and must be checked. Citizens can log geotagged complaints, keep photos and keep medical bills for compensation claims.

---

## 12. Existing Work and Our Focus

NHAI already uses AI dashcam monitoring on national highways. Our proposed focus is city roads, on-device warnings and independent checks of whether repairs hold.

---

## 13. Test Plan

Build and test in this order: **day → night → rain → fog**.

For each condition, record:
- Potholes caught and missed
- False alarms
- Warning time at different speeds
- Depth estimation error

**Demo:** drive a known route, then show a warning for a mapped pothole with the camera covered.

---

## 14. Risks

| Risk | Response |
|---|---|
| Poor visibility | Map fallback and honest test results |
| Water, dust, vibration, power | Sealed casing, secure mount, vehicle power |
| Distraction | Short voice alerts and moving lock (`>= 10 km/h`) |
| False complaints | Second distinct-device report and photo verification |
| Cost and buyer unclear | Price the parts and interview fleets and civic bodies |

---

## 15. Repository Structure & Status

```text
gaddha-alert/
  apps/
    mobile/           # Flutter Android prototype (Ride, Map & Nav, Reports, Settings, offline queue)
    device/           # Raspberry Pi 5 + AI accelerator edge runtime & detector tests
  web/
    backend/          # Python FastAPI (/api/v1), PostGIS SQL schema, SQLite dev mode, pytest suite
    frontend/         # React + TypeScript + Vite + lazy-loaded MapLibre GL Live 3D Map
  ai/
    training/         # RDD2022 prep, VOC->YOLO converter, Apache-2.0 guide, test matrix
  models/             # Exported model weights (.onnx/.pt/.hef/.tflite gitignored) + README
  data/               # Local datasets & split manifests (gitignored) + README
  docs/               # Phase 1 UX, data model, API contract & build plan
  architecture.md     # System architecture & live 3D map strategy
  database.md         # PostGIS schema, indexes & spatial merge rules
  security.md         # Auth, RBAC, privacy, blurring & secrets baseline
  AGENTS.md           # Repo engineering, audit & safety rules
  RUN.md              # Master copy-paste PowerShell run guide
  system-diagram.svg  # Road workflow diagram
  README.md           # This document
```

| Module | Stack | Current Status |
|---|---|---|
| `web/backend/` | Python, FastAPI, PostgreSQL + PostGIS schema (`sqlite_dev` local fallback) | Core API, security headers, login `429`, magic-byte upload checks & blur trust gate verified (`pytest` `10 passed`). `opencv-python-headless` listed in `requirements.txt` (pending install in `.venv`); PostGIS extension absent in local `D:\psql` (PG 19.0). |
| `web/frontend/` | React 18, TypeScript, Vite, MapLibre GL `^5.24.1` (3D columns + heatmap + optional heading toggle) | Split command-center Sign-In, focal Home Hero, pure-SVG Donut Ring + mnemonic road-class charts, concentric radii, built cleanly (`npm audit`: `0 vulnerabilities`). |
| `apps/mobile/` | Flutter `3.50.4` (Dart `3.14.4`), Android first, `en`/`hi`/`mr` ARB, SQLite queue | `_deleteDataFlow` context fix, `HazardMonitorService` disk cache + `START_NOT_STICKY`, `TTS_SERVICE` manifest query, Gradle `3G/1G`, `flutter test` (`14 passed`), APK built. |
| `apps/device/` | Python on Raspberry Pi 5 + AI accelerator, OpenCV | `detector.py` (refuses fake output without ONNX weights) + `pytest` unit tests. |
| `ai/training/` | Python dataset & training pipeline | `prepare_rdd2022.py` + `voc_to_yolo.py` verified on `1,530` real RDD2022 India `D40` images (`3,187` boxes, `0` skipped). |
| `models/` | Exported model weights (gitignored) | Placeholder [models/README.md](models/README.md) — ready for Apache-2.0 exported weights. |
| `data/` | Local datasets & manifests (gitignored) | Contains `rdd2022_manifest.json` + `rdd2022_d40_yolo/` locally (gitignored). |

---

## 16. Engineering Documentation

- [RUN.md](RUN.md) — **single copy-paste command guide** to run Backend, Web, Emulator, Physical Phone, Tests, and Phase 5 prep.
- [architecture.md](architecture.md) — system boundaries, component responsibilities, 3D map strategy, data flows.
- [database.md](database.md) — ER diagram, PostGIS enums/tables/GiST indexes, merge/confirmation/reopen rules.
- [security.md](security.md) — threat model, RBAC matrix, JWT/device tokens, privacy & deletion rules.
- [docs/01-screens-and-flows.md](docs/01-screens-and-flows.md) — screen inventory, design tokens (WCAG AA, deep teal/amber/red, light & dark), user flows.
- [docs/02-data-model-and-api.md](docs/02-data-model-and-api.md) — detailed REST contract & state machine.
- [docs/03-architecture-and-plan.md](docs/03-architecture-and-plan.md) — Phase 2–7 build plan & risk matrix.

---

## 17. API Snapshot (`/api/v1`)

All endpoints require Bearer auth (`JWT` or hashed device token) except `/api/v1/health` and `/api/v1/auth/login`.

| Method & Path | Access | Notes |
|---|---|---|
| `GET /api/v1/health` | Public | Reports `storage_mode` (`sqlite_dev` / `postgis`) & `simulated_authority` |
| `POST /api/v1/auth/login` | Public | Returns short-lived Bearer JWT |
| `POST /api/v1/reports` | Device / Admin / Rider device | Idempotent on `report_id` (`200` on replay); `10 m` merge; `<= 30 m` accuracy gate |
| `GET /api/v1/potholes?bbox=&updated_since=` | Authenticated | Viewport + incremental offline sync |
| `GET /api/v1/potholes/{id}` | Authenticated | Details, history, merged reports, repair evidence |
| `PATCH /api/v1/potholes/{id}/status` | **Officer / Admin only (`403` otherwise)** | Enforces lifecycle transitions (`409` on illegal jump or missing repair photo) |
| `POST /api/v1/potholes/{id}/repair-evidence` | Officer / Admin | Required before `awaiting_verification` |
| `GET / POST /api/v1/devices`, `POST .../revoke` | Own / Admin | One-time device token shown on create, stored SHA-256 hashed |
| `GET /api/v1/reports`, `POST /api/v1/reports/{id}/flag` | Officer / Admin (flag: Admin) | False-report flagging recalculates pothole counts |
| `GET /api/v1/analytics/overview` | Officer / Admin | Live DB KPIs |
| `POST /api/v1/me/data-deletion` | Authenticated user | Creates deletion request and revokes linked devices |

Statuses: `pending`, `confirmed`, `reported`, `in_repair`, `awaiting_verification`, `repaired`, `reopened`.

---

## 18. Quick Start

See **[RUN.md](RUN.md)** for complete step-by-step commands (including physical phone LAN setup, DB reset, APK install, tests, and troubleshooting).

### Backend (`web/backend/`)
```powershell
cd web/backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:ALLOW_SAMPLE_SEED="true"
$env:DATABASE_URL="sqlite:///./data/gaddha_dev.sqlite"
uvicorn app.main:app --reload --port 8000
```
*Dev-only sample passwords and device tokens are generated at runtime and printed once to stdout — never hardcoded.*

### Web Frontend (`web/frontend/`)
```powershell
cd web/frontend
npm install
npm run dev
```
Open `http://localhost:5173`. Vite proxies `/api` to `http://127.0.0.1:8000`. Leave `VITE_GOOGLE_MAPS_API_KEY` blank in `.env` to use zero-key MapLibre GL 3D.

### Flutter App (`apps/mobile/` — requires Flutter 3.22+ & Android SDK)
```powershell
cd apps/mobile
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000 --dart-define=DEVICE_TOKEN=<printed_token> --dart-define=DEVICE_ID=00000000-0000-4000-8000-000000000001
```

---

## 19. Dataset & Model Licences

| Asset | Licence | Key Obligation / Risk |
|---|---|---|
| **RDD2022** / `vidishbijalwan/rdd2022-india-pothole-d40` (`D40` pothole subset) | **CC BY-SA 4.0** | Attribution mandatory; share-alike applies to remixed/redistributed datasets. Verify exact archive licence before publishing. |
| **Ultralytics YOLO** (v8, v11, etc.) | **AGPL-3.0** | Commercial closed-source distribution or hosted use requires open-sourcing or an Enterprise licence. |
| **Apache-2.0 alternatives** (`YOLOX`, `RTMDet`, `RT-DETRv2`, `RF-DETR`, `D-FINE`) | **Apache-2.0** | Commercial closed-source friendly; evaluate against Pi 5 AI accelerator export support in Phase 5. |

---

## 20. Verification Status

| Check | Status | Measured Result |
|---|---|---|
| `web/frontend`: `tsc --noEmit && vite build` | `PASSED` | Built in `6.11 s` (`index` JS `211.94 kB` / gzip `65.02 kB`, CSS `24.86 kB`; lazy `LiveMap3D` JS `1,078.40 kB`, CSS `69.94 kB`) |
| `web/frontend`: `npm audit --audit-level=low` | `PASSED` | `found 0 vulnerabilities` (upgraded `maplibre-gl` to `^5.24.1`) |
| `web/backend`: `pytest -v` | `PASSED` | `10 passed, 1 warning in 1.98s` (auth/401, idempotency, 10 m merge, accuracy gate, 2-device confirm, RBAC `403`, transitions `409`, evidence gate, reopen, road routing, privacy blur gate, untrusted `blurred_on_device` downgrade, security headers, SQLi, upload magic bytes/UUID, login `429`) |
| `web/backend`: live login (`officer` / `admin` from `.env`) | `PASSED` | `HTTP 200 OK` after fixing `seed.py` empty-users check |
| `apps/mobile/`: `flutter test` | `PASSED` | `00:01 +14: All tests passed!` (`camera_analyzer`, `navigation`, `sensor_gyro`, `warning_engine`, `widget_test` incl. `concentricRadius`) |
| `apps/mobile/`: `flutter analyze --no-fatal-infos lib/main.dart` | `PASSED` | `0` errors (`3` pre-existing deprecation `info` notices) |
| `apps/mobile/`: `flutter build apk --debug` | `PASSED` (pre-move) | `√ Built build\app\outputs\flutter-apk\app-debug.apk` (`90.8s`); re-run in `apps/mobile/` after folder move |
| `web/backend`: real OpenCV face/plate blur | `PARTIAL` (safe fail-closed) | `opencv-python-headless 5.1.0` installed, **but ships `0` Haar XML cascades** (`CV2_DATA_FILES: []`). Gate safely returns `pending` (`403`) until face+plate models/XMLs are supplied |
| `ai/training/prepare_rdd2022.py` + `voc_to_yolo.py` | `PASSED` | `1,530` paired `720×720` images, `3,187` `D40` boxes, `0` skipped (`1,071 / 229 / 230` split) |
| Secret scan & backend AST unused-import scan | `PASSED` | `0` hardcoded secrets; `0` unused imports |
| Live PostgreSQL + PostGIS adapter | `NOT VERIFIED` | `D:\psql` (PG 19.0) is running with `pgcrypto`, **but `postgis` is not installed** |
| Live Google Maps 3D Tiles | `NOT VERIFIED` | No `VITE_GOOGLE_MAPS_API_KEY` set; MapLibre GL 3D active by default |
| Live Web browser screenshots | `NOT VERIFIED` | Chrome remote debugging disabled (`DevToolsActivePort` missing) |

---

## 21. Privacy, Safety & Disclaimers

- **Safety wording:** This project *helps reduce accident risk*; never claim it *prevents accidents*. In-ride alerts say `"Pothole zone ahead. Slow down."` — never *"swerve"*.
- **Privacy:** Faces and number plates must be blurred before upload/display, sensor permissions require explicit consent, and users can request data deletion via `/api/v1/me/data-deletion`.
- **Sample & simulated data:** All seeded rows set `is_sample = true` and render `SAMPLE DATA` badges. Authority workflows display `SIMULATED AUTHORITY`.
- **Secrets:** Never commit `.env`, API keys, passwords, raw datasets (`data/`), or `kaggle.json`.
