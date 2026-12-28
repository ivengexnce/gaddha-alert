# Gaddha Alert — Web Operations Console (`web/frontend/`)

React + TypeScript + Vite console with a **Live 3D Map** (MapLibre GL pitched 3D extruded hazard columns + risk heatmap + optional Google Maps 3D key integration), pothole triage, simulated complaints & repair verification Kanban, device registry, and privacy-safe report export.

## Run Instructions
```powershell
cd web/frontend
npm install
npm run dev
```
By default Vite proxies `/api` to `http://127.0.0.1:8000` (start `web/backend` first). For custom URLs or optional Google Maps 3D key, copy `.env.example` to `.env`.

## Checks
```powershell
npm run typecheck
npm run build
```

## Notes
- No hardcoded passwords or API keys.
- Displays `SAMPLE DATA` and `SIMULATED AUTHORITY` badges when seeded/simulated data is active.
- Supports Light/Dark mode and English / Hindi / Marathi UI labels.
