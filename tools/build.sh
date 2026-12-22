#!/usr/bin/env bash
# build.sh <geraet> [<testansicht 0-3>] [<prueffall 0-4>] -> bin/s<n>[c<fall>]-<geraet>.prg
# Ausgabeordner: BIN (Standard bin). Für Sim-Aufträge je Lauf einen eigenen Ordner nehmen, die Warteschlange liest später.
# Testansicht: 0 normal, 1 Bericht-Hinweis, 2 Hang-Hinweis (Fall 2: oberhalb), 3 Hauptansicht ohne Hinweise, 4 dieselbe dunkel,
# 5 Karte (braucht POS=1 und Server), 6 Nassschnee-Hinweis, 7 Aufstieg (Fall 1: ohne Strecke), 8 Start-Hinweis (Sim-Fotos).
# POS=1: feste Position statt GPS (echter Bericht im Sim).
# Ausgabe: JUNGLE=lab.jungle baut die offene Beta, pub.jungle die öffentliche App, Standard monkey.jungle = Dev.
# Signierschluessel: Pfad aus SKIMATE_KEY (Standard: Entwicklerschluessel unter ~/.Garmin), nur an monkeyc -y.
set -euo pipefail
cd "$(dirname "$0")/.."
dev=${1:?Geraet}; n=${2:-0}; c=${3:-0}
bin=${BIN:-bin}
out="$bin/s$n-$dev.prg"; [ "$c" != 0 ] && out="$bin/s${n}c$c-$dev.prg"
key=${SKIMATE_KEY:-$HOME/.Garmin/developer_key.der}
cfg=source/DebugCfg.mc; orig=$(cat "$cfg")
trap 'printf "%s\n" "$orig" > "$cfg"' EXIT
pos=false; [ "${POS:-0}" = 1 ] && pos=true
sed -i -e "s/const DEBUG_SCREEN = [0-9]*;/const DEBUG_SCREEN = $n;/" -e "s/const DEBUG_CASE = [0-9]*;/const DEBUG_CASE = $c;/" -e "s/const DEBUG_POS = [a-z]*;/const DEBUG_POS = $pos;/" "$cfg"
mkdir -p "$bin"
"${MONKEYC:-$HOME/.Garmin/ConnectIQ/Sdks/bin/monkeyc}" -f "${JUNGLE:-monkey.jungle}" -o "$out" -y "$key" -d "$dev" -w 2>&1 | grep -v "launcher icon" || true
[ -f "$out" ] && echo "$out"
