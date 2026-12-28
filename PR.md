# AI-Based Smart Pothole Detection, Accident Risk Reduction & Road Mapping System

**Mini Project · Project Requirements Document · Version 2**

> **Detect → Warn → Report → Verify → Repair → Track**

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

![How the pothole device works on the road](system-diagram.svg)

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
| **Companion app** | Map, navigation and report history (no pothole detection) |
| **Central system** | Matches duplicates, routes complaints, tracks repairs |
| **Authority dashboard** | Repair status and verification |

### Device components
Camera, motion sensors, GPS, speaker, voice assistant, maps/navigation, LED screen, processing unit and a data connection.

**Prototype priority:** camera, motion sensors, GPS, speaker and processing unit first. Screen, voice assistant and navigation later.

### Proposed first users
Buses, municipal vehicles and delivery fleets, since they repeat routes. This still needs validation with real users and buyers.

---

## 4. Detection and Warning by Condition

These are **targets to be tested**, not proven capabilities.

| Condition | Approach | Main limitation |
|---|---|---|
| Day | Camera detection | Shadows and patches can cause false alarms |
| Darkness | Low-light camera, added light, night training data | Glare and limited range |
| Rain | Sealed hooded lens, rain data, multi-frame check | Drops and reflections |
| Fog | Measure real camera range, test other sensors | Visibility may be too short for a useful warning |
| Water-filled | Suspicious-patch detection, map and jolt history | Camera cannot judge depth |

**Fallback:** GPS warnings for mapped potholes do not depend on the camera. They cannot cover potholes nobody has recorded, and GPS error means the alert should say "pothole zone ahead".

---

## 5. System Workflow

```mermaid
flowchart TD
    A[Vehicle moving] --> B[GPS checks stored map]
    A --> C[Camera and motion sensors]
    B -->|Known pothole ahead| W[Voice and screen warning]
    C --> D{Pothole detected?}
    D -->|No| A
    D -->|Yes| W
    D -->|Yes| E[Generate report]
    E --> F{Network available?}
    F -->|No| G[Store on device]
    G --> F
    F -->|Yes| H[Send to central system]
    H --> I{Duplicate?}
    I -->|Yes| J[Add as evidence]
    I -->|No| K[Create pending report]
```

A jolt is felt on impact, so it cannot warn the current vehicle. It helps warn later ones.

### When Vehicle 1 has a pothole ahead

| Case | What the device does |
|---|---|
| Already on the map | Warns from GPS in advance, like any later vehicle, then checks with the camera. |
| New and visible | Camera detects it, sounds an immediate "Pothole, slow down" alert, then reports it. |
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
    participant A as Road Authority
    V1->>S: New pothole report
    S->>S: Mark as Pending
    V2->>S: Report at same location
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
    InRepair --> Verification: Image uploaded
    Verification --> Repaired: Verified
    Verification --> InRepair: Rejected
    Repaired --> Reopened: Detected again
    Reopened --> Reported: Complaint refiled
```

---

## 8. Report Contents

Exact GPS location (with accuracy), date and time, image, estimated depth, sensor reading, detection confidence, device ID and status.

---

## 9. Functional Requirements

| ID | Requirement |
|---|---|
| F1 | Detect potholes on the device, without waiting for the network. |
| F2 | Warn by voice for mapped or visible potholes. |
| F3 | Create reports automatically. |
| F4 | Store reports offline and send them when connected. |
| F5 | Show potholes on a live map. |
| F6 | Merge duplicate reports. |
| F7 | Route complaints to the road owner. |
| F8 | Track repair, contractor and repeat failure. |
| F9 | Blur faces and number plates. |

---

## 10. Road Ownership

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
| Distraction | Short voice alerts |
| False complaints | Second report and verification |
| Cost and buyer unclear | Price the parts and interview fleets and civic bodies |

The technology stack will be decided later.
