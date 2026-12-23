# Architecture

```
Watch (Connect IQ data field)          Server (Python, stdlib only)            Public data
──────────────────────────────         ──────────────────────────────          ─────────────────────────
SkimateField.compute()  ── GPS ──►  GET /area?lat&lon[&pub=1]      ──►  EAWS regions (GeoJSON)
                                       41×41 grid of regions, 500 m,        CAAMLv6 bulletins
                                       with all their bulletins (a1)
                        ── GPS ──►  GET /terrain?lat&lon            ──►  Copernicus DEM GLO-30 (COG,
                                       25×25 grid, 25 m, format v2          HTTP range requests)
                        ── GPS ──►  GET /tile?lat&lon               ──►  Copernicus DEM GLO-30
                                       80×80 grid, 50 m, format k1
SkimateField.onUpdate() ◄─ JSON ──
  main view, hints, slope map, climb
```

## Watch
- **Data field** inside Garmin's Backcountry Ski: Garmin records, we display. No own activity, no FIT writing.
- `SkimateField.mc` decides which screen shows: main view, bulletin hint (new region or day), slope hint (≥30° now,
  ahead or above), wet-snow hint, slope map when standing, climb view.
- `Bulletin.mc` decodes format v1: level low/high, elevation border, up to 3 problems with aspect bitmask.
- `Area.mc` picks the bulletin for the current position from the area around the last download (format a1: a grid of region
  numbers and one format v1 bulletin per region). It runs every second, so changing regions works without reception.
- `Terrain.mc` decodes format v2 (3 characters per cell: slope, aspect, steepest slope above that can reach the cell).
- `Tiles.mc` keeps slope angles for use without reception: fixed tiles of about 4 km, one character per cell (steepest of
  its four 25 m cells, `-` = no data). The watch loads its own tile and the eight around it, keeps up to twelve and drops
  the farthest. Tiles have no aspect, no slope above and no map.
- `Horizon.mc` draws the views: terrain above the line (slope gauge 0-60°, the slope ahead drawn as an angle), the official
  bulletin below it. Fonts are the scalable fonts of the watch, sized relative to the display.
- `Draw.mc` keeps text inside the round display (chord fitting). `TestCases.mc` + `DebugCfg.mc` give fixed test
  screens for the simulator (`tools/build.sh <device> <view> <case>`).
- The area is refreshed hourly or after 4 km (retry after 2 min on error) and stored on the watch. Without connection its
  bulletins are used until they expire. Outside the area, or without a position, the watch shows no danger level.
- Without a bulletin, and at danger level 5, the slope hint starts at 30°. A request without an answer is given up after 60 s. Terrain is fetched after 90 m, at most every 15 s. The map is only shown within 105 m of the grid centre,
  so it never shows cells without data as flat ground.

## Editions
Same code, three `*.jungle` files: Dev (`monkey.jungle`), the app in the store (`lab.jungle`), a spare listing that is not published (`pub.jungle`).
`edition/<name>/Edition.mc` sets `PUB`: public editions ask the server for licensed services only.

## Server
- `server/skimate_api.py`: HTTP server, region lookup (point in polygon, longest prefix wins), bulletin fetch and
  compression, caches (regions 7 days, bulletins 15 min), 60 requests/min per address.
- `server/terrain.py`: fetches only the needed DEM blocks, caches them on disk, computes slope, aspect and the
  "slope above" run-out estimate.
