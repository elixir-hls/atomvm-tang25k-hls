#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
source "$root/test/compile.sh"

compile_panel '[parts: [push: [kind: :push, at: {200, 60}], mode: [kind: :slide, at: {200, 160}]]]' 9000000
python3 "$root/test/wiring.py" "$work/build/hw" touch
mapfile -t sources < sources.list
iverilog -g2012 -s touch_tb -o touch_tb "$root/test/touch_tb.v" panel_touch.v "${sources[@]}"
vvp touch_tb

compile_panel '[parts: [digit: [kind: :seven_seg, at: {200, 56}, label: "MODE"], lamp: [kind: :led, at: {100, 190}], push: [kind: :push, at: {300, 190}]]]' 100000
art="$(python3 "$root/test/wiring.py" "$work/build/hw" parts)"
read -r count led_off led_on digit_off digit_on push_off <<< "$art"
mapfile -t sources < sources.list
iverilog -g2012 -s part_windows_tb -DART_WORDS="$count" -DLED_OFF="$led_off" -DLED_ON="$led_on" \
    -DDIGIT_OFF="$digit_off" -DDIGIT_ON="$digit_on" -DPUSH_OFF="$push_off" \
    -o part_windows_tb "$root/test/part_windows_tb.v" virtual_led_panel.v "${sources[@]}"
vvp part_windows_tb
