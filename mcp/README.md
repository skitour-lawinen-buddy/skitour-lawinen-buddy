# Frag die Uhr · Ask the Watch (MCP)

An [MCP](https://modelcontextprotocol.io) server that lets your AI assistant see what the watch would show at any
place in the Alps. Plan a tour with Claude or ChatGPT and ask: *"What does the bulletin say for the Kalkkögel today,
and how steep is it around 47.20, 11.25?"*

| Tool | What you get |
|---|---|
| `avalanche_bulletin` | Danger level, avalanche problems with aspects and elevations, publisher and licence |
| `slope_angle` | Slope and aspect at the point, steepest slope above that could reach it, 25 × 25 slope map |

Only bulletins from warning services with a licence for public display. Standard library only, no install.

## Use ours

Add `https://ski-api-178-104-192-41.sslip.io/mcp` as a remote MCP server (Streamable HTTP, no login). No position or question is
stored, see [PRIVACY.md](../PRIVACY.md).

## Use it locally (Claude Desktop, Claude Code, Cursor, ...)

```json
{
  "mcpServers": {
    "frag-die-uhr": { "command": "python3", "args": ["/path/to/skitour-lawinen-buddy/mcp/frag_die_uhr.py"] }
  }
}
```

Claude Code: `claude mcp add frag-die-uhr -- python3 mcp/frag_die_uhr.py`

## Run it as a remote server

`python3 mcp/frag_die_uhr.py --http 8790` serves Streamable HTTP (JSON responses) on `POST /mcp`, bound to
localhost; put a reverse proxy with TLS in front. `SKIMATE_API` points to another API server.

> Same rule as on the watch: for information only. The answers never say that a slope is safe.

## Ideas to build

A `watch_preview` tool that returns a real simulator image of the watch at a place, a tour check along a GPX track,
the nearest bulletin outside a region. Pick one in the [discussions](../../../discussions).
