#!/usr/bin/env python3
"""CPU-free keyboard-to-virtual-LED bitstream for Tang Primer 25K Dock."""
import argparse
import os
from pathlib import Path
import subprocess
import sys

from litex.gen import LiteXModule
from litex_boards.targets.sipeed_tang_primer_25k import _CRG
from litex_boards.platforms.sipeed_tang_primer_25k import Platform
from migen import ClockSignal, Instance, ResetSignal, Signal
from migen.genlib.cdc import BusSynchronizer

BLOCK = Path(__file__).resolve().parents[1]
TARGET = BLOCK.parents[1]
sys.path[:0] = [str(BLOCK / "gateware"), str(BLOCK.parent / "hid" / "gateware")]
from hls_hid import HidKeyEvents
from hls_virtual_panel import RTL, VirtualLedPanel
from panel_art import load_layout


class KeyboardLed(LiteXModule):
    def __init__(self, output, layout):
        self.platform = Platform()
        self.crg = _CRG(self.platform, 50e6)
        self.keyboard = HidKeyEvents(self, enable=0)
        position_bits = max(1, (len(layout) - 1).bit_length())
        self.position_cdc = BusSynchronizer(position_bits, "hid_usb", "sys")
        self.platform.add_source(str(RTL / "hid_led_cursor.v"))
        self.specials += Instance(
            "hid_led_cursor", p_LED_COUNT=len(layout), p_POSITION_BITS=position_bits,
            i_clk=ClockSignal("hid_usb"), i_rst=ResetSignal("hid_usb"),
            i_report=self.keyboard.report, i_keys=self.keyboard.keys,
            o_position=self.position_cdc.i,
        )
        self.panel = VirtualLedPanel(self.platform, self.position_cdc.o, output, layout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=BLOCK / "build")
    parser.add_argument("--layout", type=Path, help="JSON file with the LED grid columns and rows")
    parser.add_argument("--generate-only", action="store_true")
    options = parser.parse_args()
    try:
        layout = load_layout(options.layout)
    except (OSError, ValueError) as error:
        parser.error(f"layout: {error}")
    output = options.output_dir.resolve()
    gateware = output / "gateware"
    gateware.mkdir(parents=True, exist_ok=True)

    # Apply the same Gowin timing-constraint hooks as the HLS target.
    backend = Path(os.environ.get("ELIXIR_HLS", TARGET.parent / "elixir-hls"))
    gowin_backend = backend / "priv/backend/gowin"
    sys.path.insert(0, str(gowin_backend))
    import gowin_litex

    top = KeyboardLed(gateware, layout)
    gowin_litex.setup(top)
    top.platform.build(top, build_dir=str(gateware), build_name="keyboard_led",
                       run=not options.generate_only)
    if not options.generate_only:
        subprocess.run([sys.executable, str(gowin_backend / "check_timing.py"), str(output)],
                       check=True)


if __name__ == "__main__":
    main()
