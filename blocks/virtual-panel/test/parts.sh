#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export PYTHONPATH="$root/gateware${PYTHONPATH:+:$PYTHONPATH}"

export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$root/../../../elixir-hls}}"
python3 "$root/gateware/panel_spi.py" "$work/touch" touch --half-period 2 --poll-interval 500
python3 "$root/test/wiring.py" touch
iverilog -g2012 -s touch_tb -o touch_tb "$root/test/touch_tb.v" \
    xpt2046_poll.v touch_switches.v "$work/touch/"*.v "$work/touch/"*.sv
vvp touch_tb

python3 "$root/test/wiring.py" parts
python3 "$root/gateware/panel_spi.py" "$work/display" display --ticks-per-ms 1 --spi-half-period 1 --art "$work/panel_art.mem" --spi-gap 1
iverilog -g2012 -s part_windows_tb -o part_windows_tb "$root/test/part_windows_tb.v" \
    virtual_led_panel.v "$work/display/"*.v "$work/display/"*.sv
vvp part_windows_tb
