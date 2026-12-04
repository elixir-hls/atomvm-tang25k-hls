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
export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$root/../../../elixir-hls}}"
python3 "$root/gateware/panel_spi.py" "$work/spi" display --ticks-per-ms 1 --spi-half-period 1 --art-words "$count" --spi-gap 2
if [ "${1:-}" = compare ]; then
    sed -e 's/module virtual_led_panel /module virtual_led_panel_reference /' \
        -e 's/lcd_spi_word #/lcd_spi_word_reference #/' "$rtl/virtual_led_panel.v" > reference.v
    sed 's/module lcd_spi_word /module lcd_spi_word_reference /' "$rtl/lcd_spi_word.v" > spi_reference.v
    iverilog -g2012 -s panel_cycle_tb -I "$rtl" -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
        -o panel_cycle_tb "$root/test/panel_cycle_tb.v" reference.v spi_reference.v "$work/spi/"*.v "$work/spi/"*.sv \
        "$root/gateware/ehls/"{virtual_led_panel,lcd_spi_word}_portmap.v
    vvp panel_cycle_tb
    exit
fi
iverilog -g2012 -s panel_tb -I "$rtl" -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
  -DLED_COUNT="$leds" -DLED_X="$x_lut" -DLED_Y="$y_lut" \
  -o panel_tb "$root/test/panel_tb.v" "$work/spi/"*.v "$work/spi/"*.sv \
  "$root/gateware/ehls/"{virtual_led_panel,lcd_spi_word}_portmap.v
vvp panel_tb
