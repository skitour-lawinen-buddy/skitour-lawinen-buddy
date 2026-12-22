# AGENTS.md

Guidance for AI coding agents working on this repository.

## Project
Garmin Connect IQ data field (Monkey C) for Garmin's Backcountry Ski activity, plus a small Python server.
- `source/` shared watch code: `SkimateField.mc` (views, hints), `Bulletin.mc` (bulletin format v1),
  `Terrain.mc` (slope grid v2), `SlopeMap.mc`, `Climb.mc`, `Draw.mc` (layout helpers), `TestCases.mc`.
- `edition/{dev,lab,pub}/` name, icon, settings and `Edition.PUB` per store listing.
- `neigung/` separate inclinometer watch app (dev only).
- `server/` `skimate_api.py` (EAWS regions + CAAMLv6 bulletins), `terrain.py` (Copernicus DEM GLO-30).
- Code comments are in German; new comments may be German or English.

## Build and check
- `tools/build.sh <device> [<test view 0-7>] [<case>]`; `JUNGLE=lab.jungle|pub.jungle` for other editions.
- Data fields have 128 KB memory on many watches and a small stack: split big draw functions, avoid large arrays.
- API level ≥ 5 for web requests in data fields.
- After any visible change, render in the simulator on at least `fenix7` and `fenix847mm`.

## Safety rules (must follow)
- Never show a danger level, colour or hint based on a bulletin that is not for the current position.
- Never word anything as "safe". Hints describe terrain and bulletin, they do not give advice to go.
- Always show the source of a bulletin. Expired bulletins must look expired.
- Do not add data sources without a licence that allows public display; only `PUBLIC_OK` regions reach the public app.

## Never
- Commit signing keys, `.env`, tokens or personal data.
- Change app IDs (UUIDs) in the manifests; they are tied to published store listings.
- Open issues or pull requests without a human reviewing them (see CONTRIBUTING.md).
