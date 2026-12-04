#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
rtl="$root/gateware/rtl"

export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$root/../../../elixir-hls}}"
python3 "$root/gateware/panel_spi.py" "$work/touch" touch --half-period 2 --poll-interval 500
python3 "$root/gateware/panel_spi.py" "$work/display" display --ticks-per-ms 1 --spi-half-period 1 --art-words 12 --spi-gap 1
iverilog -g2012 -s touch_tb -o touch_tb "$root/test/touch_tb.v" \
    "$root/gateware/ehls/"{xpt2046_poll,touch_switches}_portmap.v "$work/touch/"*.v "$work/touch/"*.sv
vvp touch_tb

python3 - <<'PY'
from pathlib import Path

words = [0xffff0000, 0xffff0000, ((153600 - 2 * 65536 - 1) << 16)]
words += [0xffff0000 | color for color in range(3, 12)]
Path("test_parts.mem").write_text("".join(f"{word:08x}\n" for word in words))
PY
iverilog -g2012 -s part_windows_tb -I "$rtl" -o part_windows_tb \
  "$root/test/part_windows_tb.v" "$root/gateware/ehls/"{virtual_led_panel,lcd_spi_word}_portmap.v "$work/display/"*.v "$work/display/"*.sv
vvp part_windows_tb
