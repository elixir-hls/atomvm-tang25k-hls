#!/usr/bin/env bash
set -euo pipefail
panel="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export PYTHONPATH="$panel/gateware${PYTHONPATH:+:$PYTHONPATH}"
python3 "$panel/test/wiring.py" spi
export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$panel/../../../elixir-hls}}"

sed 's/module lcd_spi_word /module lcd_spi_word_reference /' \
    "$panel/gateware/rtl/lcd_spi_word.v" > "$work/reference.v"
for period in 1 2 5; do
    python3 "$panel/gateware/panel_spi.py" "$work" spi --half-period "$period"
    iverilog -g2012 -s spi_word_tb -Pspi_word_tb.HALF_PERIOD="$period" \
        -o "$work/sim" "$panel/test/spi_word_tb.v" "$work/reference.v" \
        "$work/lcd_spi_word.v" "$work/ehls_spi_word.v" "$work"/*.comb.sv
    vvp "$work/sim"
done
