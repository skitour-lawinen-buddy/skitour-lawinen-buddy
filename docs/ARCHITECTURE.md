# Architecture

```
Watch (Connect IQ data field)          Server (Python, stdlib only)            Public data
──────────────────────────────         ──────────────────────────────          ─────────────────────────
SkimateField.compute()  ── GPS ──►  GET /bulletin?lat&lon[&pub=1]  ──►  EAWS regions (GeoJSON)
                                       find region, fetch CAAMLv6,          CAAMLv6 bulletins
                                       compress to format v1
                        ── GPS ──►  GET /terrain?lat&lon            ──►  Copernicus DEM GLO-30 (COG,
                                       25×25 grid, 25 m, format v2          HTTP range requests)
SkimateField.onUpdate() ◄─ JSON ──
  main view, hints, slope map, climb
```

## Watch
- **Data field** inside Garmin's Backcountry Ski: Garmin records, we display. No own activity, no FIT writing.
- `SkimateField.mc` decides which screen shows: main view, bulletin hint (new region or day), slope hint (≥30° now,
  ahead or above), wet-snow hint, slope map when standing, climb view.
- `Bulletin.mc` decodes format v1: level low/high, elevation border, up to 3 problems with aspect bitmask.
- `Terrain.mc` decodes format v2 (3 characters per cell: slope, aspect, steepest slope above that can reach the cell).
- `Draw.mc` keeps text inside the round display (chord fitting). `TestCases.mc` + `DebugCfg.mc` give fixed test
  screens for the simulator (`tools/build.sh <device> <view> <case>`).
- The bulletin is refreshed hourly (retry after 2 min on error) and stored on the watch; without connection the last
  bulletin is used until it expires. Terrain is fetched at most every 15 s.

## Editions
Same code, three `*.jungle` files: Dev (`monkey.jungle`), the app in the store (`lab.jungle`), a spare listing that is not published (`pub.jungle`).
`edition/<name>/Edition.mc` sets `PUB`: public editions ask the server for licensed services only.

## Server
- `server/skimate_api.py`: HTTP server, region lookup (point in polygon, longest prefix wins), bulletin fetch and
  compression, caches (regions 7 days, bulletins 15 min), 60 requests/min per address.
- `server/terrain.py`: fetches only the needed DEM blocks, caches them on disk, computes slope, aspect and the
  "slope above" run-out estimate.
