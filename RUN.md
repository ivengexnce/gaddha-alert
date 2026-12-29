# Run Guide — Whole System (`Gaddha Alert`)

Single copy-paste command reference for **PowerShell (Windows)** covering Backend, Web Dashboard, Flutter App (Emulator & Physical Phone), Tests, Builds, and Phase 5 AI Dataset Prep.

> **Never commit** `.env`, passwords, device tokens, `data/`, `uploads/`, or `kaggle.json`.

---

## 0. One-Time Setup & Environment Check

```powershell
# Find your PC's Wi-Fi IPv4 (needed for physical phone testing)
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } | Select-Object InterfaceAlias, IPAddress

# Check connected Android emulator / phone
D:\Android\Sdk\platform-tools\adb.exe devices

# Confirm Flutter is on PATH (reopen terminal or run this per session)
$env:Path = "D:\Android\flutter\bin;$env:Path"
flutter --version
```

---

## 1. Terminal 1 — Backend API (`web/backend/`, `0.0.0.0:8000`)

First-time venv install (includes `opencv-python-headless` for real face/plate blurring):
```powershell
cd D:\github_repos\gaddha-alert\web\backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

Copy env template once (if `.env` does not exist yet) and edit strong values:
```powershell
Copy-Item .env.example .env
```

Start backend:
```powershell
cd D:\github_repos\gaddha-alert\web\backend
.\.venv\Scripts\Activate.ps1
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

Reset dev SQLite DB *(only if you want a fresh seed using `SEED_ADMIN_PASSWORD` / `SEED_OFFICER_PASSWORD` from `.env` and fresh printed device tokens)*:
```powershell
# Stop uvicorn first (Ctrl+C)
Remove-Item D:\github_repos\gaddha-alert\web\backend\data\gaddha_dev.sqlite -Force -ErrorAction SilentlyContinue
```

> **Note:** On startup, `seed.py` seeds `admin@demo.local` and `officer@demo.local` using `.env` values (or prints random passwords if unset) plus `device #1 token=` and `device #2 token=`. Live backend health check: `http://127.0.0.1:8000/api/v1/health`.

---

## 2. Terminal 2 — Web Dashboard & Live 3D Map (`web/frontend/`, `http://localhost:5173`)

```powershell
cd D:\github_repos\gaddha-alert\web\frontend
npm install
npm run dev
```

Open **`http://localhost:5173`**. Sign in with `officer@demo.local` or `admin@demo.local` and the password from `web/backend/.env`.

---

## 3. Terminal 3 — Flutter App on Android Emulator (`emulator-5554`)

*(Use `http://10.0.2.2:8000` inside the emulator. Use a distinct `DEVICE_ID` + `DEVICE_TOKEN` from the physical phone so 2-device auto-confirmation works.)*

**Connected to backend:**
```powershell
$env:Path = "D:\Android\flutter\bin;$env:Path"
cd D:\github_repos\gaddha-alert\apps\mobile
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000 --dart-define=DEVICE_TOKEN=PASTE_TOKEN_1 --dart-define=DEVICE_ID=00000000-0000-4000-8000-000000000001
```

**Offline / Ride Simulation only:**
```powershell
$env:Path = "D:\Android\flutter\bin;$env:Path"
cd D:\github_repos\gaddha-alert\apps\mobile
flutter run -d emulator-5554
```

---

## 4. Terminal 4 — Flutter App on Physical Phone (LAN Wi-Fi)

> **Important:** Wait until Terminal 3 finishes installing before running Terminal 4 to avoid Gradle `buildLogic.lock` timeouts.

```powershell
$env:Path = "D:\Android\flutter\bin;$env:Path"
cd D:\github_repos\gaddha-alert\apps\mobile
flutter run -d PHONE_SERIAL_OR_IP --dart-define=API_BASE_URL=http://YOUR_PC_IP:8000 --dart-define=DEVICE_TOKEN=PASTE_TOKEN_2 --dart-define=DEVICE_ID=00000000-0000-4000-8000-000000000002
```

*(If you lost old tokens, mint new ones via Web Dashboard → **Devices** → **Register Device**.)*

---

## 5. Tests, Security Scans & Production Builds

```powershell
# Backend QA + security tests
cd D:\github_repos\gaddha-alert\web\backend
.\.venv\Scripts\pytest.exe -v

# Web frontend typecheck, build & npm security audit
cd D:\github_repos\gaddha-alert\web\frontend
npm run build
npm audit --audit-level=low

# Flutter static analysis, unit/widget tests & debug APK build
$env:Path = "D:\Android\flutter\bin;$env:Path"
cd D:\github_repos\gaddha-alert\apps\mobile
flutter gen-l10n
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

Install an already-built APK manually without rebuilding:
```powershell
D:\Android\Sdk\platform-tools\adb.exe -s emulator-5554 install -r D:\github_repos\gaddha-alert\apps\mobile\build\app\outputs\flutter-apk\app-debug.apk
D:\Android\Sdk\platform-tools\adb.exe -s emulator-5554 shell monkey -p com.example.gaddha_alert_app -c android.intent.category.LAUNCHER 1
```

---

## 6. Phase 5 — AI Dataset Prep (`RDD2022 India D40`, CC BY-SA 4.0)

```powershell
cd D:\github_repos\gaddha-alert
pip install kagglehub
python ai/training/prepare_rdd2022.py --download
python ai/training/voc_to_yolo.py
# Or inspect an existing local dataset folder:
python ai/training/prepare_rdd2022.py --dataset-dir D:\path\to\rdd2022
```

*(Outputs manifest to `data/rdd2022_manifest.json`, gitignored. Decide detector licence — Apache-2.0 `YOLOX`/`RTMDet`/`RT-DETRv2`/`RF-DETR`/`D-FINE` vs Ultralytics `AGPL-3.0` — before training.)*

---

## 7. Quick Troubleshooting

| Problem | Fix |
|---|---|
| `flutter : The term 'flutter' is not recognized` | Run `$env:Path = "D:\Android\flutter\bin;$env:Path"` or restart PowerShell/IDE |
| `Timeout waiting to lock build logic queue` (`buildLogic.lock`) | Run `cd D:\github_repos\gaddha-alert\apps\mobile\android; .\gradlew.bat --stop`, wait 2 s, delete `apps\mobile\android\.gradle\noVersion\buildLogic.lock`, retry |
| `Could not close incremental caches` (Kotlin on Windows) | Already mitigated via `kotlin.incremental=false` in `apps/mobile/android/gradle.properties`; if stale, remove `apps\mobile\build\*\kotlin` |
| `Android sdkmanager did not install ...` (`;` error) | Use `D:\Android\Sdk\cmdline-tools\latest\bin\android.exe --sdk=D:\Android\Sdk sdk install platforms/android-36 build-tools/28.0.3 ndk/28.2.13676358` |
| App gets `401 Unauthorized` on `/reports`, `/potholes`, `/route` | Relaunch with a valid `--dart-define=DEVICE_TOKEN=...` matching an active DB device |
| Uploaded photos return `403 MEDIA_NOT_BLURRED` | Expected until `opencv-python-headless` is installed (`pip install -r requirements.txt`) and face + plate cascades run cleanly |
| `Invalid email or password.` on Web Sign In | Check `SEED_OFFICER_PASSWORD` / `SEED_ADMIN_PASSWORD` in `web/backend/.env`; reset `gaddha_dev.sqlite` and restart `uvicorn` if DB was seeded before editing `.env` |
