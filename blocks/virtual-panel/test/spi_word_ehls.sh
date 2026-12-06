#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
source "$root/test/compile.sh"
sed 's/module lcd_spi_word /module lcd_spi_word_reference /' \
    "$root/test/reference/lcd_spi_word.v" > reference.v
for period in 1 2 5; do
    compile_panel '[]' "$((period * 25000000))"
    python3 "$root/test/wiring.py" "$work/build/hw" spi
    mapfile -t sources < sources.list
    iverilog -g2012 -s spi_word_tb -Pspi_word_tb.HALF_PERIOD="$period" \
        -o sim "$root/test/spi_word_tb.v" reference.v lcd_spi_word.v "${sources[@]}"
    vvp sim
done
