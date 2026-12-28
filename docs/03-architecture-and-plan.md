# Phase 1 — System Architecture, Licences, Risks & Build Plan

> **Status:** Planning document only (Phase 1). Waiting for approval before Phase 2.
> **Repo root note:** Active workspace is `d:\github_repos\gaddha-alert`, which serves as `pothole-system/` root (avoiding a redundant nested `pothole-system/` folder).

---

## 1. Architecture Overview

App, web frontend, and external device communicate **only** with the FastAPI backend over `/api/v1` (JSON/multipart over HTTPS). None talk directly to PostgreSQL or storage.

```mermaid
flowchart LR
    DEV["device/ (Pi 5 + AI Hat + Camera + IMU + GPS + Speaker)"] -->|HTTPS /api/v1 + Device Token| API["web/backend/ (FastAPI)"]
    APP["app/ (Flutter Android Prototype + Ride Sim)"] -->|HTTPS /api/v1 + JWT/Device Token| API
    WEB["web/frontend/ (React + TS + MapLibre)"] -->|HTTPS /api/v1 + JWT| API
    API --> DB[("PostgreSQL + PostGIS")]
    API --> OBJ["Private Object Storage (Blurred Images)"]
    API --> SIM["Simulated Authority Module (No Gov API Assumed)"]
```

---

## 2. Repository Folder Layout

```text
gaddha-alert/            # project root (equivalent to pothole-system/)
  app/                   # Phase 2: Flutter (Android first), i18n (en/hi/mr), ride sim
  web/
    backend/             # Phase 3: Python, FastAPI, SQLAlchemy/psycopg, Alembic, PostGIS
    frontend/            # Phase 4: React, TypeScript, Vite, MapLibre GL
  device/                # Phase 5/6: Python, OpenCV, AI detector (Pi 5 + AI accelerator)
  docs/                  # Phase 1 specs (this folder)
  README.md              # Project overview & requirements
```

> **Note:** Existing `README.md` line 25 references `system-diagram.svg`, which is not present in the repo yet. Remove or add the SVG in a later cleanup once approved.

---

## 3. Dataset & Model Licence Flags (CRITICAL)

Verified before model selection:

| Asset | Licence | Risk / Constraint | Decision Required Before Phase 5 |
|---|---|---|---|
| **RDD2022** dataset | **CC BY-SA 4.0** (some mirrors note CC BY 4.0 — verify exact upstream archive downloaded) | Attribution mandatory; Share-Alike applies if remixed/redistributed dataset is published | Verify exact archive licence; keep our own field footage cleanly separated if proprietary |
| **Ultralytics YOLO** (v8, v11, etc.) | **AGPL-3.0** | Copyleft: commercial closed-source distribution or hosted use requires open-sourcing code **or** buying an Enterprise licence | **Flagged.** Either open-source under AGPL-3.0, buy licence, **or** use an **Apache-2.0** detector |
| Apache-2.0 alternatives | **Apache-2.0** | Commercial closed-source friendly | Evaluate `YOLOX` (Nano/Tiny), `RTMDet`, `RT-DETRv2`, `RF-DETR` (Nano–Large), or `D-FINE` against Pi 5 accelerator export support (ONNX / Hailo / TFLite) |

---

## 4. Technical Risks & Honest Unknowns

| Risk | Status | Mitigation |
|---|---|---|
| Rain, fog, night, water-filled potholes | **Unmeasured targets to test** | Never claim accuracy numbers before field testing. Test in order: **day -> night -> rain -> fog**. GPS fallback covers previously mapped potholes only. |
| Stopping distance vs camera range | Estimate only | `README.md` notes ~56 m to slow 60→20 km/h vs ~17 m from 30→20 km/h (1.5 s reaction, 4 m/s² braking). Measure actual camera detection range on scooter & car mounts before promising warning lead times. |
| GPS error vs 10 m merge radius | Open tuning parameter | Consumer phone GPS can drift 5–20 m under trees/flyovers. Start `MERGE_RADIUS_M = 10` (configurable), gate confirmation on `gps_accuracy_m <= 30`, say *"Pothole zone ahead. Slow down."* |
| Government APIs | **Do not exist / not assumed** | Use a clearly labelled **Simulated Authority** workflow in backend + web. Road-owner polygons optional; missing/ambiguous falls back to `manual_review`. |
| Privacy & PII | Must enforce before field use | Blur faces & number plates on-device (with server safety fallback), ask explicit sensor permissions, offer data deletion, keep secrets in env vars. |
| Raspberry Pi 5 + AI accelerator thermals/power | Hardware unverified | Verify exact accelerator SKU (e.g. Hailo-8L/8, Coral, etc.) and enclosure heat/vibration/voltage before Phase 6. |

---

## 5. Build Plan (Phases 2–7)

Each phase ends with: automated tests run, exact run instructions, explicit report of **Works / Fails / Not Verified**. No fake logic to make unfinished features look complete.

| Phase | Scope | Exit Criteria & Verification |
|---|---|---|
| **1 (Current)** | Screen list, design system, user flows, PostGIS schema, `/api/v1` contract, architecture & risk plan | User reviews and approves `docs/01`, `02`, `03` |
| **2. App Prototype** | `app/` Flutter Android project: light/dark deep-teal theme, `en` + `hi`/`mr` ARB scaffolding, 4 tabs (`Ride`, `Map`, `Reports`, `Settings`), all required UI states, moving lock (`>= 10 km/h`), >=56 px buttons, phone GPS/camera/motion hooks, **local SQLite offline queue**, **clearly labelled Ride Simulation** (fake route + sample potholes, no fake backend success) | `flutter analyze`, widget tests (ride screen, moving lock, states, alert wording, offline queue), Android build check (or `NOT VERIFIED` if SDK/device absent) |
| **3. Backend & DB** | `web/backend/` FastAPI + PostgreSQL/PostGIS + Alembic migrations, auth (JWT + hashed device tokens), RBAC, exact `/api/v1` endpoints, idempotent `report_id`, 10 m merge, 2-device confirmation, reopen rule, `manual_review` owner routing, simulated authority, server-side blur check, data deletion endpoint, `.env.example`, clearly tagged seed script | `pytest` unit + integration tests (idempotency, spatial merge, race/distinct-device, transitions, RBAC 403, bbox filter, validation, deletion), Docker Compose startup or exact `NOT VERIFIED` note |
| **4. Web Frontend** | `web/frontend/` React + TypeScript + Vite + MapLibre GL: light/dark theme, i18n setup (`en` + `hi`/`mr`), 6 sidebar routes (`Overview`, `Map`, `Potholes`, `Repairs`, `Devices`, `Reports`), real API integration, all states, `SAMPLE DATA` & `Simulated Authority` badges | `tsc --noEmit`, ESLint, `npm run build`, component/Playwright smoke tests against backend |
| **5. AI Model** | Dataset prep & licence log (`RDD2022` + own footage), train/eval split (no leakage across video clips), baseline detector benchmark (Apache-2.0 candidate vs Ultralytics licence decision), face/plate blur pipeline, Day/Night/Rain/Fog test matrix template | Reproducible metrics table (precision/recall/mAP/latency **measured**, never invented), ONNX/accelerator export check |
| **6. Device Software** | `device/` Python service for Pi 5 + AI accelerator: camera capture, IMU jolt listener, GPS NMEA reader, speed/heading alert engine + speaker TTS (*"Pothole zone ahead. Slow down."*), on-device blur, offline SQLite queue + idempotent sync to `/api/v1/reports` | Unit tests on mocked sensors, queue persistence/retry test; hardware camera/IMU/GPS/thermal checks marked `NOT VERIFIED` until run on Pi 5 |
| **7. Advanced Features** | *Only after core passes end-to-end:* severity levels, risk heatmap, camera+jolt confidence fusion, confidence decay, contractor & warranty tracking, route road-condition preview, fleet dashboard, weekly reports, weather caution alerts, device health alerts | Each feature gets migration + API + UI + tests individually |

---

## 6. Deferred Advanced Features (Out of Scope Until Phase 7)
1. Severity levels
2. Risk heatmap
3. Camera + jolt combined confidence score
4. Confidence decay over time
5. Contractor & warranty tracking
6. Route road-condition preview
7. Fleet dashboard
8. Weekly summary reports
9. Weather caution alerts
10. Device health alerts

---

## 7. Security & Hygiene Baseline (All Phases)
- Zero hardcoded secrets, tokens, or passwords; `.env` gitignored, `.env.example` committed with placeholders.
- Strict input validation (bbox size limit, UUID validation, image MIME & 5 MB cap, rate limiting on `POST /reports`).
- Parameterized SQL only; RBAC enforced server-side on every mutation.
- Append-only `status_history` audit log.
- Face/plate blur gate before any media URL is exposed.
- No fake pass-throughs: unimplemented features throw explicit errors or stay visibly marked out-of-scope.
