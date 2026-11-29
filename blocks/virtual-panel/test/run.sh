#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
read -r count off on leds x_lut y_lut < <(PYTHONPATH="$root/gateware" PYTHONDONTWRITEBYTECODE=1 python3 - "$root" "${1:-}" <<'PY'
import sys
from pathlib import Path
from panel_art import build_art, load_layout, pack_axis

root, mode = sys.argv[1:]
layout = load_layout(Path(root) / "examples/layouts/three_by_two.json" if mode == "grid" else None)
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
