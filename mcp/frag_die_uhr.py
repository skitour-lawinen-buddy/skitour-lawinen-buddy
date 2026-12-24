#!/usr/bin/env python3
"""Frag die Uhr / Ask the Watch: MCP server for Skitour Lawinen Buddy.

Lets any AI assistant (Claude, ChatGPT, ...) ask what the watch would show at a place:
avalanche bulletin of the region and slope angles around the point. Standard library only.

  stdio (Claude Desktop, Claude Code, ...):   python3 mcp/frag_die_uhr.py
  HTTP  (remote MCP, Streamable HTTP, JSON):  python3 mcp/frag_die_uhr.py --http 8790   -> POST /mcp

Data comes from the public API (SKIMATE_API, default: the server the watch uses), only licensed warning services.
"""
import json
import os
import sys
import urllib.parse
import urllib.request
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

API = os.environ.get("SKIMATE_API", "https://ski-api-178-104-192-41.sslip.io")
UA = "frag-die-uhr-mcp/1 (open source)"
PROTOCOL = "2025-06-18"
MAX_BATCH = 10
DISCLAIMER = ("For information only. The bulletin covers a region, not the single slope. Slope angles come from "
              "terrain data without snow: some slopes are shown as much less steep than they are. This does not detect avalanche danger "
              "and never says a slope is safe. It replaces neither the official avalanche bulletin nor your own assessment. Decide yourself, in the field.")

LEVEL = {1: "1 low", 2: "2 moderate", 3: "3 considerable", 4: "4 high", 5: "5 very high"}
PROBLEM = {"ns": "new snow", "ws": "wind slab", "pw": "persistent weak layers", "we": "wet snow",
           "gl": "gliding snow", "co": "cornices"}
# Services that ask for their full name and a link.
SOURCE_FULL = {"LWD Vorarlberg": "Lawinenwarndienst Vorarlberg, https://at-08.lawinen-warnung.eu"}
ASPECTS = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

LATLON = {"type": "object", "properties": {
    "lat": {"type": "number", "description": "Latitude in degrees (WGS84), e.g. 47.2"},
    "lon": {"type": "number", "description": "Longitude in degrees (WGS84), e.g. 11.4"}},
    "required": ["lat", "lon"]}
TOOLS = [
    {"name": "avalanche_bulletin",
     "title": "Avalanche bulletin at a place",
     "description": "Official avalanche bulletin for the warning region containing the point, as the watch shows it: "
                    "danger level (below/above an elevation), avalanche problems with aspects and elevations, "
                    "publisher and licence. Alps only, licensed services only.",
     "inputSchema": LATLON, "annotations": {"readOnlyHint": True, "openWorldHint": True}},
    {"name": "slope_angle",
     "title": "Slope angle around a place",
     "description": "Slope angle and aspect at the point from Copernicus DEM GLO-30, steepest slope above that could "
                    "release down to the point, and a 25 x 25 map (25 m cells, north up) of slopes >=30/35/40/45 deg, "
                    "the same map the watch shows when you stop.",
     "inputSchema": LATLON, "annotations": {"readOnlyHint": True, "openWorldHint": True}},
]


def _api(path, lat, lon, extra=""):
    q = urllib.parse.urlencode({"lat": lat, "lon": lon}) + extra
    req = urllib.request.Request(f"{API}/{path}?{q}", headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def _obj(v):
    """Missing, null or non-object JSON values become an empty object."""
    return v if isinstance(v, dict) else {}


def _time(t):
    return datetime.fromtimestamp(t, ZoneInfo("Europe/Vienna")).strftime("%d.%m.%Y %H:%M (Vienna time)")


def _aspects(mask):
    if mask == 0xFF:
        return "all aspects"
    return ", ".join(a for i, a in enumerate(ASPECTS) if mask & (1 << i))


def _elev(v):
    return "treeline" if v == "WG" else f"{v} m"


def bulletin_text(lat, lon):
    b = _api("bulletin", lat, lon, "&pub=1")
    err = b.get("err")
    if err == "region":
        return "No avalanche warning region at this point (outside the covered Alps)."
    if err == "lizenz":
        return (f"Region {b.get('reg')}: we have no licence yet to show this warning service's bulletin. "
                "Please read it on the warning service's own website.")
    if err == "bericht":
        return f"Region {b.get('reg')}: no bulletin published."
    # "day" is display text for the watch (for some services the time of issue), so the end always comes from "exp".
    until = _time(b["exp"]) if b.get("exp") else b["day"]
    lines = [f"Region: {b['name']} ({b['reg']}), valid until {until}" + (f", published {_time(b['pub'])}" if b.get("pub") else "")]
    if b.get("alt"):
        lines.append("WARNING: no bulletin for today, this is the most recent one.")
    if b["lo"] == b["hi"] or not b.get("bd"):
        lines.append(f"Danger level: {LEVEL.get(b['hi'], '?')}")
    else:
        lines.append(f"Danger level: {LEVEL.get(b['lo'], '?')} below {_elev(b['bd'])}, "
                     f"{LEVEL.get(b['hi'], '?')} above")
    # "xx" is a marker for old watch versions, always last: only the case "no problem given" matters here.
    problems = [p for p in b.get("p", []) if p["t"] != "xx"]
    for p in problems:
        rng = ""
        if p.get("lb") and p.get("ub"):
            rng = f", {_elev(p['lb'])} to {_elev(p['ub'])}"
        elif p.get("lb"):
            rng = f", above {_elev(p['lb'])}"
        elif p.get("ub"):
            rng = f", below {_elev(p['ub'])}"
        lines.append(f"Problem: {PROBLEM.get(p['t'], p['t'])}, {_aspects(p['a'])}{rng}")
    if not problems:
        lines.append("No avalanche problem given in the data, see the original bulletin.")
    src = b.get("src", "EAWS")
    lines.append(f"Source: {SOURCE_FULL.get(src, src)}" + (f", licence {b['lic']}" if b.get("lic") else ""))
    lines.append(DISCLAIMER)
    return "\n".join(lines)


def slope_text(lat, lon):
    g = _api("terrain", lat, lon)
    if g.get("err"):
        return "No terrain data at this point."
    n, s = g["n"], g["g"]
    cell = lambda j, i: s[3 * (j * n + i): 3 * (j * n + i) + 3]
    c = cell(n // 2, n // 2)
    slope, asp, above = ord(c[0]) - 48, c[1], ord(c[2]) - 48
    lines = [f"Elevation: {g['z']} m",
             f"Slope here: {slope} deg" + ("" if asp == "-" else f", facing {ASPECTS[ord(asp) - 48]}"),
             (f"Steepest slope above that could reach this point: {above} deg" if above else
              "No slope >=30 deg above that could reach this point (model estimate).")]
    mark = lambda v: "#" if v >= 45 else "X" if v >= 40 else "x" if v >= 35 else "+" if v >= 30 else "."
    rows = []
    for j in reversed(range(n)):  # north up
        rows.append("".join("O" if (j == n // 2 and i == n // 2) else mark(ord(cell(j, i)[0]) - 48) for i in range(n)))
    lines.append(f"Slope map, {g['step']} m cells, north up, O = point. "
                 "Legend: . <30  + 30-34  x 35-39  X 40-44  # >=45 deg")
    lines.append("```\n" + "\n".join(rows) + "\n```")
    lines.append("Terrain: Copernicus DEM GLO-30, (c) DLR e.V. 2010-2014 and (c) Airbus Defence and Space GmbH "
                 "2014-2018 provided under COPERNICUS by the European Union and ESA.")
    lines.append(DISCLAIMER)
    return "\n".join(lines)


def _call(name, args):
    lat, lon = float(args["lat"]), float(args["lon"])
    if not (-90 <= lat <= 90 and -180 <= lon <= 180):
        raise ValueError("lat/lon out of range")
    return {"avalanche_bulletin": bulletin_text, "slope_angle": slope_text}[name](lat, lon)


def handle(msg):
    """One JSON-RPC message -> response dict, or None for notifications."""
    if not isinstance(msg, dict):
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "invalid request"}}
    mid, method = msg.get("id"), msg.get("method")
    if mid is None:
        return None
    ok = lambda result: {"jsonrpc": "2.0", "id": mid, "result": result}
    if method == "initialize":
        return ok({"protocolVersion": _obj(msg.get("params")).get("protocolVersion", PROTOCOL),
                   "capabilities": {"tools": {}},
                   "serverInfo": {"name": "frag-die-uhr", "title": "Ask the Watch (Skitour Lawinen Buddy)",
                                  "version": "0.1.0"},
                   "instructions": "Ask what the ski touring watch would show at a place. " + DISCLAIMER})
    if method == "ping":
        return ok({})
    if method == "tools/list":
        return ok({"tools": TOOLS})
    if method == "tools/call":
        p = _obj(msg.get("params"))
        if p.get("name") not in ("avalanche_bulletin", "slope_angle"):
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": "unknown tool"}}
        try:
            return ok({"content": [{"type": "text", "text": _call(p.get("name"), _obj(p.get("arguments")))}]})
        except Exception as e:  # tool errors go back to the model, not as protocol errors
            return ok({"content": [{"type": "text", "text": f"Error: {e}"}], "isError": True})
    return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"method not found: {method}"}}


def serve_stdio():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            out = handle(json.loads(line))
        except json.JSONDecodeError:
            out = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "parse error"}}
        if out is not None:
            sys.stdout.write(json.dumps(out) + "\n")
            sys.stdout.flush()


class Http(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path.split("?")[0] != "/mcp":
            return self._send(404, {"error": "use POST /mcp"})
        try:
            body = json.loads(self.rfile.read(min(int(self.headers.get("Content-Length", 0)), 65536)))
        except (ValueError, json.JSONDecodeError):
            return self._send(400, {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "parse error"}})
        if isinstance(body, list):
            if len(body) > MAX_BATCH:
                return self._send(400, {"jsonrpc": "2.0", "id": None,
                                        "error": {"code": -32600, "message": f"batch larger than {MAX_BATCH}"}})
            out = [r for r in (handle(m) for m in body) if r is not None]
        else:
            out = handle(body)
        if not out:
            self.send_response(202)
            self.end_headers()
            return
        self._send(200, out)

    def do_GET(self):  # no server-initiated stream
        self._send(405, {"error": "POST /mcp"})

    def _send(self, code, obj):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--http":
        ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Http).serve_forever()
    else:
        serve_stdio()
