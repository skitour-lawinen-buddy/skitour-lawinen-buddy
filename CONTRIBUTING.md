# Contributing

Thanks for helping! Ideas, bug reports, field photos, translations and code are all welcome.
German and English are both fine.

## Ways to help (no code needed)

- **Test on the mountain.** Take a photo of the watch with the place and time and post it in
  [Discussions › Field reports](../../discussions). Photos of wrong values are the most valuable.
- **Vote on ideas.** 👍 on a discussion moves it up the list.
- **Ask your avalanche service for a licence.** Some regions are not in the public app yet because we have no
  permission to show their bulletin. See issues labelled `licence`.

## Build

1. Install the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) (9.3 or newer) and a developer key.
2. `tools/build.sh <device> [<test view>]`, for example `JUNGLE=pub.jungle tools/build.sh fenix847mm`.
   The key path comes from `SKIMATE_KEY` (default `~/.Garmin/developer_key.der`). Never commit keys.
3. Run the `.prg` in the Connect IQ simulator, inside a Backcountry Ski activity.
   Test views 1–7 show the hints and screens without GPS (see the header of `tools/build.sh`).

Editions: `monkey.jungle` = Dev, `lab.jungle` = the app in the store, `pub.jungle` = spare listing with its own app ID, not published. They differ only in name,
icon, app ID and `Edition.PUB` (public editions get only bulletins with a confirmed licence).

Server: `python3 server/skimate_api.py` (standard library only, port `SKIMATE_API_PORT`, default 8781).
`GET /bulletin?lat=..&lon=..[&pub=1]`, `GET /area?lat=..&lon=..[&pub=1]`, `GET /terrain?lat=..&lon=..`, `GET /tile?lat=..&lon=..`.

## Pull requests

- One topic per pull request, small is beautiful.
- Screens must fit on round 240–466 px displays, readable in sunlight and with gloves (buttons, no touch).
- Never make the watch look safer than the bulletin. When in doubt, show less.
- New data sources only with a written licence that allows public display (see `docs/DATA_SOURCES.md`).
- Each pull request gets simulator screenshots on fēnix 7 and fēnix 8 47 mm; check that they look right.

## AI assistants welcome

You may use Claude, ChatGPT, Copilot or any other assistant. Our rules:

1. **A human is responsible.** You open the issue or pull request yourself and you understand every line.
2. **Say which tool helped**, in one line at the end of the pull request.
3. **No unattended agents** opening issues, comments or pull requests in bulk.
4. Your assistant reads [AGENTS.md](AGENTS.md) for build, conventions and safety rules.

To let your assistant read discussions and issues, connect the
[GitHub MCP server](https://github.com/github/github-mcp-server) (works with Claude, ChatGPT, VS Code, Cursor).
