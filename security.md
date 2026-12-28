# Security & Privacy — Gaddha Alert

> **Principle:** `security > speed`. No hardcoded secrets, no unauthenticated mutations, no unblurred public media, no hidden bypasses.

---

## 1. Threat Model Summary

| Threat | Impact | Mitigation |
|---|---|---|
| Spoofed pothole spam / report flooding | False alerts, wasted municipal dispatch | Device bearer token auth, per-device rate limits, `gps_accuracy_m <= 30 m` gate, second-device confirmation, Admin false-report flag & device revocation |
| Duplicate replay attacks | Inflated report counts | Client UUIDv4 `report_id` primary key (`ON CONFLICT DO NOTHING`) |
| Unauthorized status manipulation | Fake "repaired" status hiding real hazards | Strict server-side RBAC (`PATCH /potholes/{id}/status` requires `officer` or `admin`; returns `403` otherwise) + transition state machine (`409` on illegal jump) |
| PII exposure (faces, licence plates, user locations) | Privacy/legal violation | On-device blurring preferred (`blurred_on_device`), server blur gate (`blur_status = 'failed'` never served), strip EXIF GPS/device metadata from served thumbnails, separate user identity from public hazard pins |
| Credential / API key leak | Account takeover, billing abuse | Environment variables only (`.env` gitignored, `.env.example` placeholders), hashed device tokens (SHA-256 of 256-bit random token), short-lived JWTs, no Google Maps key in source |
| SQL injection / oversized uploads / DoS | DB breach or exhaustion | Parameterized ORM/SQL only, bbox area cap, `limit <= 1000`, image MIME whitelist (`jpeg`/`png`/`webp`), `5 MB` upload limit |
| Distracted riding / unsafe guidance | Physical harm | Ride screen locks detail tabs at `>= 10 km/h`, buttons `>= 56 dp`, alert text strictly `"Pothole zone ahead. Slow down."` (never *"swerve"*), copy says *"helps reduce accident risk"* |

---

## 2. Authentication & Authorization (RBAC)

- **Users (`web/frontend/`, `app/`):** Signed JWT access tokens (`HS256` with strong env `JWT_SECRET_KEY`, `exp` <= 60 min in prod). Password hashing with **PBKDF2/scrypt/Argon2** (never plaintext or MD5/SHA-1).
- **Devices (`app/` prototype, `device/` Pi):** Opaque 256-bit bearer token generated once, stored only as a SHA-256 hash (`devices.token_hash`). Admin can revoke instantly (`is_active = false`).
- **Device binding:** `POST /api/v1/reports` rejects with `403` if payload `device_id` does not match the authenticated device token (unless caller is `admin`).

| Endpoint | `rider`/`driver` | `device` | `officer` | `admin` |
|---|---|---|---|---|
| `GET /api/v1/health` | Public | Public | Public | Public |
| `POST /api/v1/auth/login` | Public | — | Public | Public |
| `POST /api/v1/reports` | Via linked device | Yes | No | Yes |
| `GET /api/v1/potholes` | Yes | Yes | Yes | Yes |
| `GET /api/v1/potholes/{id}` | Yes | Yes | Yes | Yes |
| `PATCH /api/v1/potholes/{id}/status` | **403** | **403** | Yes | Yes |
| `POST /api/v1/potholes/{id}/repair-evidence` | **403** | **403** | Yes | Yes |
| `GET /api/v1/devices`, `POST /api/v1/devices`, revoke | Own only | Self heartbeat | Read | Full |
| `POST /api/v1/reports/{id}/flag` | **403** | **403** | **403** | Yes |
| `POST /api/v1/me/data-deletion` | Self | — | Self | Process all |

---

## 3. Transport, Input & Header Controls

- **HTTPS enforced** in staging/production (HSTS enabled at reverse proxy). Local HTTP allowed strictly for `localhost`/`127.0.0.1` development.
- **CORS:** Explicit allowlist via `ALLOWED_ORIGINS` env var (never `*` with credentials in production).
- **Input validation (Pydantic):**
  - `lat` in `[-90, 90]`, `lon` in `[-180, 180]`, `confidence` in `[0, 1]`, `depth_estimate_cm` in `(0, 200)` or `null`.
  - `heading_deg` in `[0, 360)`, `speed_kmph >= 0`, `gps_accuracy_m >= 0`.
  - `captured_at` rejected if `> 5 min` in the future.
  - `bbox` validated (`minLon < maxLon`, `minLat < maxLat`, max span cap `5°` in API to prevent scraping).
- **Error hygiene:** Return clean structured error envelopes with `request_id`; never leak stack traces, SQL, or secrets to clients.
- **Auditability:** Every pothole status change appends an immutable row to `status_history` recording `from_status`, `to_status`, actor (`user_id` or `device_id`), `reason`, and UTC timestamp.

---

## 4. Privacy & Compliance Rules

1. **Explicit consent:** Mobile app presents plain-language privacy notice and requires consent before enabling camera, GPS, or motion sensors.
2. **Graceful permission denial:** Denying Camera disables visual detection while GPS warnings for mapped potholes remain usable.
3. **Face & number plate blurring:** Blur before leaving the device (`blurred_on_device`). Unblurred uploads are quarantined server-side and never exposed via public URLs until blurred (`blurred_server`). Failed blur (`failed`) blocks display.
4. **Data deletion:** `POST /api/v1/me/data-deletion` records a request in `deletion_requests`, soft-deletes/anonymises user identity and revokes linked device tokens.
5. **No fake compliance claims:** Do not claim GDPR/DPDP legal certification or government security accreditation before formal legal review.

---

## 5. Secrets Management & Repo Hygiene

- `.gitignore` excludes `.env`, `.env.local`, `*.pem`, `*.key`, `kaggle.json`, `data/`, `uploads/`, `node_modules/`, `__pycache__/`, `.venv/`, build artifacts.
- Commit only `.env.example` files with empty/placeholder values.
- Rotate `JWT_SECRET_KEY`, database passwords, and `VITE_GOOGLE_MAPS_API_KEY` (if used) per environment; restrict any Google Maps browser key by **HTTP referrer** and **API allowlist**.
- AI/model dependencies: flag licence compliance (`RDD2022` CC BY-SA 4.0, Ultralytics YOLO AGPL-3.0 vs Apache-2.0 detectors).

---

## 6. Security Controls & Verification Checklist (Updated)

- [x] **No hardcoded secrets:** regex source scan returned `0` hits; `.env` gitignored; `seed.py` stops printing `.env` passwords.
- [x] **Dependency audit (`web/frontend`):** upgraded `maplibre-gl` `4.7.1` → `^5.24.1` (`GHSA-jrc7-96c5-q579` resolved; `npm audit`: `0 vulnerabilities`).
- [x] **Upload validation & DoS cap:** `upload_report_image` bounds reads to `5 MB + 1`, validates UUID `report_id`, MIME whitelist, and binary magic bytes (JPEG/PNG/WebP).
- [x] **Blur trust gate:** client `blur_status="blurred_on_device"` is **downgraded to `pending`** and run through OpenCV face+plate cascades unless `ALLOW_TRUST_ON_DEVICE_BLUR=true`. Never blurs bottom pothole strip or entire image; returns `pending` (`403`) if cascades are missing.
- [x] **HTTP security headers:** `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`, and `Cache-Control: no-store` on `/auth/*` and `/image`.
- [x] **Login rate limiting:** `10` failed attempts / `60 s` per `IP:email` → `429` (single-process; use Redis/proxy in multi-worker prod).
- [x] **Automated tests:** `pytest` `10 passed`; `flutter test` `14 passed`.
- [ ] **Open for production:** HTTPS + HSTS + CSP reverse proxy, live PostgreSQL/PostGIS + RLS, `opencv-python-headless` installed in runtime, HttpOnly cookie/refresh rotation, MFA for `admin`/`officer`.
