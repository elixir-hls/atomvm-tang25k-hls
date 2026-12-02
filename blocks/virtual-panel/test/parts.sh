#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
rtl="$root/gateware/rtl"

iverilog -g2012 -s touch_tb -o touch_tb "$root/test/touch_tb.v" "$rtl/xpt2046_poll.v" "$rtl/touch_switches.v"
vvp touch_tb

python3 - <<'PY'
from pathlib import Path

words = [0xffff0000, 0xffff0000, ((153600 - 2 * 65536 - 1) << 16)]
words += [0xffff0000 | color for color in range(3, 12)]
Path("test_parts.mem").write_text("".join(f"{word:08x}\n" for word in words))
PY
iverilog -g2012 -s part_windows_tb -I "$rtl" -o part_windows_tb \
  "$root/test/part_windows_tb.v" "$rtl/virtual_led_panel.v" "$rtl/lcd_spi_word.v"
vvp part_windows_tb
