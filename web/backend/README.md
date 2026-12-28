# Gaddha Alert — FastAPI Backend (`web/backend/`)

REST API (`/api/v1`) enforcing auth, RBAC, idempotent `report_id`, `10 m` duplicate merge, second-device confirmation, repair evidence gate, reopening, simulated authority routing, and data deletion.

## Run Locally (Zero-Docker SQLite Dev Mode)
```powershell
cd web/backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:ALLOW_SAMPLE_SEED="true"
$env:DATABASE_URL="sqlite:///./data/gaddha_dev.sqlite"
uvicorn app.main:app --reload --port 8000
```
Sample dev-only credentials and device tokens are generated at runtime and printed once to stdout (never hardcoded in source).

## Run Tests
```powershell
.\.venv\Scripts\pytest.exe -v
```
*(Latest observed: `10 passed, 1 warning`.)*

## Privacy Blur & Dev Notes
- `opencv-python-headless>=4.10.0` is listed in `requirements.txt` for real face + plate Haar cascade blurring (no bottom-45% or full-image blur). Without it, uploads stay `pending` and `GET /image` returns `403`.
- Untrusted client `blur_status="blurred_on_device"` is downgraded to `pending` unless `ALLOW_TRUST_ON_DEVICE_BLUR=true`.
- See [../../RUN.md](../../RUN.md) for full system commands.

## Production (PostgreSQL + PostGIS)
Apply [sql/001_postgis_schema.sql](sql/001_postgis_schema.sql) to PostgreSQL 16+ / PostGIS 3.4+, set `DATABASE_URL`, `JWT_SECRET_KEY`, `ALLOWED_ORIGINS`, and `ALLOW_SAMPLE_SEED=false`. Live PostGIS adapter wiring is marked `NOT VERIFIED` until Postgres/PostGIS is available.
