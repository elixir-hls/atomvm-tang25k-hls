#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
read -r count off on leds x_lut y_lut < <(PYTHONPATH="$root/gateware" PYTHONDONTWRITEBYTECODE=1 python3 - "${1:-}" <<'PY'
import sys
from panel_art import DEFAULT_LAYOUT, build_art, grid_layout, pack_axis

layout = grid_layout(3, 2) if sys.argv[1] == "grid" else DEFAULT_LAYOUT
count, (_, off, on) = build_art("panel_art.mem", layout)
bits = 9 * len(layout)
print(count, off, on, len(layout), *(f"{bits}'h{pack_axis(layout, axis):x}" for axis in (0, 1)))
PY
)
rtl="$root/gateware/rtl"
iverilog -g2012 -s panel_tb -I "$rtl" -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
  -DLED_COUNT="$leds" -DLED_X="$x_lut" -DLED_Y="$y_lut" \
  -o panel_tb "$root/test/panel_tb.v" "$rtl/"*.v
vvp panel_tb
