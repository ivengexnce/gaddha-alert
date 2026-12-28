# Phase 1 — Screens, Design System & User Flows

> **Status:** Design specification only (Phase 1). No UI code built yet.
> **Core loop:** `Detect -> Warn -> Report -> Verify -> Repair -> Track`
> **Safety framing:** This system **helps reduce accident risk**. Never claim it "prevents accidents".

---

## 1. Design System & Accessibility Spec

### 1.1 Colour Tokens (Light & Dark Mode, WCAG AA >= 4.5:1 text / >= 3:1 large UI)

Never convey meaning by colour alone — every status and alert pairs **colour + distinct icon + text label**.

| Token | Role | Light Mode | Dark Mode | Non-Colour Cue |
|---|---|---|---|---|
| `primary` | Brand, active nav, safe controls | `#0F5C5C` (Deep Teal) | `#3BA9A9` | Bold label / underline |
| `primary-container` | Active pills, highlights | `#D6EFEF` | `#163B3B` | Border + icon |
| `bg` | Page background | `#F6F8F8` | `#0B1212` | — |
| `surface` | Cards, sheets, panels | `#FFFFFF` | `#131E1E` | 1 px hairline border |
| `text-primary` | Main body & headings | `#101A1A` | `#EDF4F4` | — |
| `text-muted` | Secondary metadata | `#475858` | `#9EB2B2` | — |
| `warning` | Pothole caution, stale GPS | `#B45309` (Amber) | `#F59E0B` | Triangle icon + `"CAUTION"` |
| `warning-container` | Caution banner fill | `#FEF3C7` | `#3B2606` | Thick left stripe |
| `danger` | Serious hazard / imminent hit / failed upload | `#B91C1C` (Red, reserved) | `#F87171` | Octagon icon + `"DANGER"` |
| `danger-container` | Serious hazard banner fill | `#FEE2E2` | `#3B1010` | High-contrast border |
| `success` | Verified repair, online, synced | `#166534` | `#4ADE80` | Check icon + label |
| `neutral` | Offline, unknown owner, pending | `#475569` | `#94A3B8` | Dashed border + icon |

### 1.2 Ergonomics, Sunlight & Motion Safety
- **Ride screen buttons:** minimum `56 x 56 dp` touch target (`64 dp` preferred for Pause/Mute/Manual Report), spaced >= `12 dp` apart.
- **Sunlight readability:** high-contrast bold typography (`>= 20 sp` telemetry, `>= 28 sp` alert headline), no low-contrast grey text on light backgrounds, minimal glassmorphism/gradients.
- **Moving lock:** when GPS speed `>= 10 km/h` (configurable in prototype settings), detailed tabs (`Map` editing, `Reports` list/detail, `Settings`) show a full-screen lock overlay: *"Stopped only. Slow to a halt to view details."* Emergency `Back to Ride` and `Stop Ride` stay >= `56 dp`.
- **Alert discipline:** audio + large visual banner. Scooter mode prefers short, high-clarity Bluetooth/helmet audio cues + minimal glance UI (no touch required). Car/fleet mode suppresses repeated alerts for the same pothole within cooldown (`30 s` or until passed).
- **Mandatory alert wording:**
  - Mapped or visible pothole ahead: **`"Pothole zone ahead. Slow down."`**
  - Never instruct the user to swerve or change lanes.
  - Water-filled / low-visibility caution (future tested mode): *"Low visibility — caution ahead. Slow down."*

### 1.3 Internationalisation (i18n)
- **Default locale:** English (`en`).
- **Ready for:** Hindi (`hi`), Marathi (`mr`).
- All UI strings, alert TTS templates, and status labels use ARB keys (`app/lib/l10n/app_{en,hi,mr}.arb`) and JSON namespaces (`web/frontend/src/locales/{en,hi,mr}/common.json`). Never hardcode user-facing text.
- Layout budget: allow +35% horizontal/vertical expansion for Devanagari script wrapping.

### 1.4 Standard UI States (Required on Every Data Screen)
| State | Presentation |
|---|---|
| `loading` | Skeleton matching final layout (no blank flash); ARIA `aria-busy="true"` |
| `empty` | Icon + plain reason + single primary action (e.g. "No reports yet — start a ride or run simulation") |
| `error` | Inline or banner error with human message, reference code, and `Retry` button |
| `offline` | Persistent amber/neutral top bar with pending queue count; local reads still work |
| `permission-denied` | Clear explanation of *why* Camera/GPS/Motion is needed, what still works without it (e.g. GPS-only warnings), and `Open Settings` CTA |
| `locked-while-moving` | App only: blocks non-ride tabs while speed `>= 10 km/h` |

---

## 2. Mobile App Screens (`app/` — Flutter, Android First)

Bottom navigation tabs (4 tabs): **`Ride`**, **`Map`**, **`Reports`**, **`Settings`**.

> **Prototype notice:** In the final product, the external handlebar/dash device detects potholes. During Phase 2 prototyping, the phone uses its own camera, GPS, and motion sensor (plus ride simulation), clearly labeled `"Prototype Mode — Phone Sensors"` or `"SIMULATION — Sample Data"`.

| ID | Screen | Tab / Route | Key Elements | Required States |
|---|---|---|---|---|
| A1 | Welcome & Consent | Onboarding | Product pitch ("helps reduce accident risk"), plain-language privacy summary (face/plate blur, data deletion), `en/hi/mr` picker, explicit consent checkbox | Loading, error |
| A2 | Sensor Permissions | Onboarding / Modal | Separate cards for Location (GPS), Camera, Motion Sensors, Audio/Notifications. Explains fallback when Camera denied | Permission-denied (per sensor) |
| A3 | Sign In / Device Link | Auth | Email/token login (no hardcoded secrets), prototype device registration or link to external device | Loading, error, offline |
| A4 | **Ride** *(Home)* | Tab 1: `Ride` | **Single large alert card** (`"Pothole zone ahead. Slow down."` + severity icon + text), distance to hazard (`m`), current speed (`km/h`), GPS accuracy pill, camera/sensor status pill, offline queue badge, Start/Stop Ride (`>= 56 px`), Manual Flag (`>= 56 px`), Mute toggle (`>= 56 px`), Simulation toggle *(clearly badged `SAMPLE/SIM`)* | Idle, scanning, warning (amber), danger (red), offline, GPS-lost, camera-denied |
| A5 | **Map** | Tab 2: `Map` | Live pothole pins (shape + icon + colour by status), current location & heading cone, filter chips (All / Confirmed / In Repair / Repaired), tap pin -> bottom sheet with status, confidence, photo (blurred), `"Sample data"` badge if seeded | Loading, empty, error, offline (cached tiles/pins), **locked-while-moving** |
| A6 | Pothole Detail Sheet | Modal from A5/A7 | Status timeline, source (`camera`/`jolt`/`manual`/`both`), `depth_estimate_cm` (or `"Not measured"`), blurred thumbnail, assigned road owner (or `Manual Review`), distance | Loading, error, offline |
| A7 | **Reports** | Tab 3: `Reports` | Two sections: **Sync Queue** (pending offline/failed uploads with retry) and **Submitted** (server status + idempotent `report_id` short code). Manual Retry All button | Loading, empty, error, offline, **locked-while-moving** |
| A8 | Report Detail | Push from A7 | Full metadata, retry/delete local queued item, upload error reason, verification outcome | Loading, error, offline |
| A9 | **Settings** | Tab 4: `Settings` | Mode (`Prototype: Phone Sensors` / `Simulation` / `External Device`), Rider Profile (`Scooter` / `Car/Fleet` — changes alert spacing & voice verbosity), Language (`en` / `hi` / `mr`), Theme (`System` / `Light` / `Dark`), Alert thresholds & Moving Lock toggle (prototype debug only), Connected Device info, **Privacy & Data Deletion** (`Export` / `Delete My Data` with confirmation), Disclaimers & About | Loading, error, offline, **locked-while-moving** |
| A10 | Data Deletion Confirm | Modal from A9 | Explains what is deleted (account links, personal device telemetry) vs anonymised road hazard pins, destructive confirm (`>= 56 px`), server confirmation receipt | Loading, error, offline |

---

## 3. Web Dashboard Screens (`web/frontend/` — React + TypeScript + MapLibre)

Left sidebar navigation (6 items): **`Overview`**, **`Map`**, **`Potholes`**, **`Repairs`**, **`Devices`**, **`Reports`**.

> **Authority disclaimer:** No government API is assumed. All authority routing, complaint IDs, and officer workflows operate against a **Simulated Authority** clearly badged `"Simulated Authority"` in the UI.

| ID | Screen | Sidebar / Route | Primary Role | Key Elements | Required States |
|---|---|---|---|---|---|
| W1 | Sign In | `/login` | Officer, Admin | Email + password auth (JWT/session), role indicator, non-secret env config | Loading, error |
| W2 | **Overview** | Sidebar 1: `/overview` | Officer, Admin | KPI cards (Pending, Confirmed, Awaiting Verification, Reopened, Active Devices — **only real DB counts, `SAMPLE DATA` badge when seeded**), recent activity feed, quick-filter links, road-owner unknown review alert | Loading, empty, error, offline |
| W3 | **Map** | Sidebar 2: `/map` | Officer, Admin | Full-viewport MapLibre GL map (light/dark basemap), clustered pothole markers (icon + colour by status), bounding-box viewport query (`GET /potholes?bbox=`), status/source/owner/date filters, slide-over detail drawer | Loading, empty, error, offline, permission-denied (optional geolocation) |
| W4 | **Potholes** | Sidebar 3: `/potholes` | Officer, Admin | Sortable/filterable table (ID, location, status, confidence, reports count, road owner, `updated_at`), bulk status filter, `Manual Review` queue tab for unknown road owners | Loading, empty, error, offline |
| W5 | Pothole Detail Drawer / Page | `/potholes/:id` | Officer, Admin | Blurred evidence gallery, map snippet, merged report list (`report_id`, `device_id`, `source`, `gps_accuracy_m`), status transition actions (`PATCH /potholes/{id}/status` — authority only, valid transitions only), audit history timeline, Mark False Report (Admin) | Loading, error, offline, 403 forbidden |
| W6 | **Repairs** | Sidebar 4: `/repairs` | Officer | Kanban/queue grouped by `reported`, `in_repair`, `awaiting_verification`, `repaired`, `reopened`. Repair photo upload (simulated authority), Verify / Reject buttons (requires reason on reject), road-owner assignment | Loading, empty, error, offline |
| W7 | **Devices** | Sidebar 5: `/devices` | Admin | Registered devices table (`device_id`, type: `phone_prototype`/`external_pi`, owner role, last seen, firmware/model version, active/revoked toggle), register new device token modal (shown once) | Loading, empty, error, offline, 403 forbidden |
| W8 | **Reports** | Sidebar 6: `/reports` | Admin, Officer | Raw incoming report stream (idempotency trace, duplicate merge target, `camera`/`jolt`/`manual`/`both`, blur status), filter by false/flagged, export CSV (privacy-safe), privacy deletion request log (Admin) | Loading, empty, error, offline |

---

## 4. User Flows

### 4.1 Scooter Rider / Car Driver — Ride & Warning Flow
```mermaid
flowchart TD
    A["Open Ride tab"] --> B{"Consent & permissions OK?"}
    B -->|No| P["Show Permission-Denied sheet + GPS fallback info"]
    B -->|Yes| C["Start Ride or Simulation"]
    C --> D["GPS checks cached pothole map ahead"]
    C --> E["Camera + Motion sensor active"]
    D -->|Known pothole within speed/heading cone| W["Large visual + TTS: Pothole zone ahead. Slow down."]
    E -->|New pothole detected| W
    E -->|Detection or Jolt| R["Blur faces/plates locally + create report with UUID report_id"]
    R --> Q{"Network available?"}
    Q -->|No| S["Save in local offline queue"]
    S -->|On reconnect| T["POST /api/v1/reports (idempotent retry)"]
    Q -->|Yes| T
    T --> U{"201 Created or 200 Duplicate-OK?"}
    U -->|Yes| V["Mark synced in Reports tab"]
    U -->|No / 5xx| S
```

- **Direction & speed filter:** warn only if pothole bearing is within `±35°` of vehicle heading and distance <= `warning_distance_m(speed_kmph)` (baseline formula using `1.5 s` reaction + `4 m/s²` braking estimate, capped and tuned during Phase 2/6 field tests).
- **Scooter vs Car:** Scooter = higher-priority audio cue + larger single alert + moving lock enforced; Car/fleet = deduplicated single alert per hazard zone to avoid alert fatigue.
- **Hidden/water-filled pothole:** camera may miss it -> jolt recorded on impact -> cannot warn current vehicle -> uploaded to warn later vehicles.

### 4.2 Duplicate Merging & Second-Device Confirmation
```mermaid
sequenceDiagram
    participant D1 as Device 1
    participant D2 as Device 2
    participant API as FastAPI + PostGIS
    participant O as Simulated Authority Officer

    D1->>API: POST /api/v1/reports (report_id=R1)
    API->>API: No pothole within 10 m -> create pothole P1 (pending)
    API-->>D1: 201 Created (P1, pending)

    D1->>API: POST /api/v1/reports (report_id=R1 retry)
    API-->>D1: 200 OK (idempotent, no duplicate created)

    D2->>API: POST /api/v1/reports (report_id=R2, <= 10 m from P1)
    API->>API: Merge into P1; distinct device_id count >= 2 -> confirmed
    API->>API: Route to road owner or manual_review
    API-->>D2: 201 Created (P1, confirmed)

    O->>API: PATCH /api/v1/potholes/P1/status (reported)
    O->>API: PATCH /api/v1/potholes/P1/status (in_repair)
    O->>API: PATCH /api/v1/potholes/P1/status (awaiting_verification + photo)
    O->>API: PATCH /api/v1/potholes/P1/status (repaired)
```

### 4.3 Road Officer — Review, Repair & Reopen
```mermaid
flowchart TD
    A["Confirmed pothole in Potholes tab"] --> B{"Road owner matched?"}
    B -->|No| M["Manual Review queue -> assign owner"]
    B -->|Yes| C["Mark reported (Simulated Authority ref)"]
    M --> C
    C --> D["Mark in_repair"]
    D --> E["Upload repair photo -> awaiting_verification"]
    E --> F{"Officer verifies photo"}
    F -->|Reject + reason| D
    F -->|Approve| G["Mark repaired"]
    G --> H{"New distinct report <= 10 m after repair?"}
    H -->|Yes| R["Auto-flag reopened -> returns to queue"]
    H -->|No| G
```

### 4.4 Admin — Devices & False Reports
1. Admin opens `Devices` -> registers device (`phone_prototype` or `external_pi`) -> API generates secret token (shown once, stored hashed).
2. Admin inspects `Reports` -> flags false positive -> removes report weight from pothole confidence (or revokes noisy/compromised device).
3. Admin reviews `Data Deletion` log to confirm erasure requests completed.

---

## 5. Copy & Safety Rules Checklist (All Screens)
- [ ] Uses *"helps reduce accident risk"*, never *"prevents accidents"*.
- [ ] Alert copy is strictly *"Pothole zone ahead. Slow down."* — never *"swerve"*, *"dodge"*, or *"turn left/right"*.
- [ ] Rain, fog, night, and water-filled detection labelled as **targets to test** until measured.
- [ ] No claimed accuracy percentages without reproducible test data attached.
- [ ] Sample/simulated data visibly tagged (`SAMPLE DATA` / `SIMULATION`).
- [ ] Privacy notice covers face & plate blurring, explicit permissions, and data deletion.
