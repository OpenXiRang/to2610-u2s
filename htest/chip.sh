#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
O=$(realpath -m "$1")
rm -rf "$O"
mkdir -p "$O"
A=${CHIP_ASIC:-$O/asic}
[ -s "$A/report.json" ] || $XIRANG asic to2610-u2s --no-run -o "$A"
iverilog -g2012 -o "$O/sim.vvp" "$A/to2610_u2s.v" htest/u2stb.v
vvp "$O/sim.vvp" | tee "$O/sim.log"
grep -q '^PASS to2610-u2s:' "$O/sim.log"
