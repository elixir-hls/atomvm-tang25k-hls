#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export PYTHONPATH="$root/gateware${PYTHONPATH:+:$PYTHONPATH}"
read -r count off on leds x_lut y_lut < <(python3 "$root/test/wiring.py" "${1:-default}")
rtl="$root/gateware/rtl"
export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$root/../../../elixir-hls}}"
python3 "$root/gateware/panel_spi.py" "$work/spi" display --ticks-per-ms 1 --spi-half-period 1 --art "$work/panel_art.mem" --spi-gap 2
if [ "${1:-}" = compare ]; then
    sed -e 's/module virtual_led_panel /module virtual_led_panel_reference /' \
        -e 's/lcd_spi_word #/lcd_spi_word_reference #/' "$rtl/virtual_led_panel.v" > reference.v
    sed 's/module lcd_spi_word /module lcd_spi_word_reference /' "$rtl/lcd_spi_word.v" > spi_reference.v
    iverilog -g2012 -s panel_cycle_tb -I "$rtl" -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
        -o panel_cycle_tb "$root/test/panel_cycle_tb.v" reference.v spi_reference.v "$work/virtual_led_panel.v" "$work/spi/"*.v "$work/spi/"*.sv
    vvp panel_cycle_tb
    exit
fi
iverilog -g2012 -s panel_tb -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
  -DLED_COUNT="$leds" -DLED_X="$x_lut" -DLED_Y="$y_lut" \
  -o panel_tb "$root/test/panel_tb.v" virtual_led_panel.v "$work/spi/"*.v "$work/spi/"*.sv
vvp panel_tb
