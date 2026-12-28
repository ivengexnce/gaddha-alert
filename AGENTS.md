# Gaddha Alert — Repo Engineering Rules

Always apply `/code-audit` and `/token-optimizer` discipline:
- **Context efficiency:** Map first, read targeted line ranges, batch parallel lookups, keep edits and replies terse. Never read `node_modules/`, `.venv/`, `dist/`, `data/`, or binary files.
- **Audit discipline:** Remove unused code/waste only with proof; preserve API contracts, RBAC, DB schemas, and privacy controls (`security > speed`); never hardcode secrets or fake unbuilt features.
- **Honest verification:** Run relevant builds/tests after changes and label every check `PASSED`, `FAILED`, or `NOT VERIFIED` with raw measured numbers. Never invent metrics.
- **Product rules:** Say *"helps reduce accident risk"* (never *"prevents accidents"*); alert copy *"Pothole zone ahead. Slow down."* (never *"swerve"*); keep `SAMPLE DATA` / `SIMULATED AUTHORITY` badges; flag RDD2022 (`CC BY-SA 4.0`) and YOLO (`AGPL-3.0`) licences.
- **Concentric corner radius (UI rule):** `inner_radius = outer_radius - outer_border - padding` (e.g. `12 - 1 - 4 = 7`). For large padding, floor at `outer_radius / 2` (e.g. `min 6` for `12`); as gap reaches `2 × outer_radius`, transition smoothly back to the inner element's original radius.
