#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
source "$root/test/compile.sh"
mode="${1:-default}"
options='[initial: 1]'
if [ "$mode" = grid ]; then
    options='[columns: 3, rows: 2, initial: 1]'
elif [ "$mode" = compare ]; then
    options='[]'
fi
compile_panel "$options" 1000
layout="$(python3 "$root/test/wiring.py" "$work/build/hw" "$mode")"
read -r count off on leds x_lut y_lut <<< "$layout"
mapfile -t sources < sources.list
rtl="$root/test/reference"
if [ "$mode" = compare ]; then
    sed -e 's/module virtual_led_panel /module virtual_led_panel_reference /' \
        -e 's/lcd_spi_word #/lcd_spi_word_reference #/' "$rtl/virtual_led_panel.v" > reference.v
    sed 's/module lcd_spi_word /module lcd_spi_word_reference /' "$rtl/lcd_spi_word.v" > spi_reference.v
    iverilog -g2012 -s panel_cycle_tb -I "$rtl" -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
        -o panel_cycle_tb "$root/test/panel_cycle_tb.v" reference.v spi_reference.v virtual_led_panel.v "${sources[@]}"
    vvp panel_cycle_tb
else
    iverilog -g2012 -s panel_tb -DART_WORDS="$count" -DOFF_START="$off" -DON_START="$on" \
        -DLED_COUNT="$leds" -DLED_X="$x_lut" -DLED_Y="$y_lut" \
        -o panel_tb "$root/test/panel_tb.v" virtual_led_panel.v "${sources[@]}"
    vvp panel_tb
fi
