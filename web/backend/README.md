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
pytest -v
```

## Production (PostgreSQL + PostGIS)
Apply [sql/001_postgis_schema.sql](sql/001_postgis_schema.sql) to PostgreSQL 16+ / PostGIS 3.4+, set `DATABASE_URL`, `JWT_SECRET_KEY`, `ALLOWED_ORIGINS`, and `ALLOW_SAMPLE_SEED=false`. Live PostGIS adapter wiring is marked `NOT VERIFIED` until Postgres/PostGIS is available.
