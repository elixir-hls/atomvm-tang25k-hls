"""FPGA-owned ILI9486 and XPT2046 panel on Tang Primer 25K Dock J6."""
import os
from pathlib import Path

from litex.build.generic_platform import IOStandard, Pins, Subsignal
from litex.gen import LiteXModule
from litex.soc.interconnect import stream
from migen import Cat, Constant, If, Mux, Signal

from panel_spi import build_display, build_touch
from panel_wiring import DisplayWiring, TouchSwitchWiring, xpt2046_poll

from panel_art import LENS_SIZE, build_art, build_parts_art, grid_layout, part_height, part_windows, raw_bounds

LAYOUT = grid_layout(8, 1)
PARTS = []


def configure(options):
    global LAYOUT, PARTS
    LAYOUT = grid_layout(options.get("columns", 8), options.get("rows", 1))
    PARTS = options.get("parts", [])


class PanelHardware(LiteXModule):
    def __init__(self, soc, levels=None, level_outputs=()):
        platform = soc.platform
        frequency = int(soc.sys_clk_freq)
        self.inputs = {}
        self.outputs = {}
        switches = [part for part in PARTS if part["kind"] in ("push", "slide")]
        switch_levels = Signal(max(1, len(switches)))

        if PARTS:
            self.inputs = {part["name"]: switch_levels[i] for i, part in enumerate(switches)}
            signals = []
            windows = []
            height = part_height(PARTS)
            for part in PARTS:
                name = part["name"]
                drawing = part_windows(part, height)
                windows.extend(drawing)
                if name in self.inputs:
                    signals.append(self.inputs[name])
                elif name in level_outputs:
                    self.outputs[name] = Signal(len(drawing), name=f"panel_{name}")
                    signals.append(self.outputs[name])
                else:
                    signals.append(Constant(0, len(drawing)))
            levels = Cat(*signals)
        else:
            windows = [(x, y, LENS_SIZE, LENS_SIZE, 0) for x, y in LAYOUT]

        io = [
            Subsignal("sclk", Pins("j6:3")),
            Subsignal("mosi", Pins("j6:2")),
            Subsignal("lcd_cs_n", Pins("j6:1")),
            Subsignal("lcd_dc", Pins("j6:0")),
            Subsignal("lcd_rst_n", Pins("j6:4")),
            Subsignal("touch_cs_n", Pins("j6:6")),
        ]
        if switches:
            io.append(Subsignal("miso", Pins("j6:7")))
        platform.add_extension([("virtual_panel", 0, *io, IOStandard("LVCMOS33"))])
        pads = platform.request("virtual_panel")

        build = Path(os.environ.get("OUT", "build")).resolve()
        build.mkdir(parents=True, exist_ok=True)
        generated = build / "virtual_panel_rtl"

        lcd_idle, lcd_sclk, lcd_mosi, touch_request = Signal(), Signal(), Signal(), Signal()
        if switches:
            tp_sclk, tp_mosi, sample_valid, down = Signal(), Signal(), Signal(), Signal()
            raw_x, raw_y = Signal(12), Signal(12)
            self.comb += [
                pads.sclk.eq(Mux(pads.touch_cs_n, lcd_sclk, tp_sclk)),
                pads.mosi.eq(Mux(pads.touch_cs_n, lcd_mosi, tp_mosi)),
            ]
            self.specials += xpt2046_poll(
                lcd_idle, pads.miso, touch_request, pads.touch_cs_n, tp_sclk, tp_mosi,
                sample_valid, down, raw_x, raw_y,
            )
            self.submodules.touch = TouchSwitchWiring(
                [raw_bounds(part) for part in switches],
                [part["kind"] == "slide" for part in switches],
                sample_valid, down, raw_x, raw_y, switch_levels,
            )
            for source in build_touch(
                    generated, half_period=max(1, (frequency + 2_999_999) // 3_000_000),
                    poll_interval=max(1, frequency // 200)):
                platform.add_source(str(source))
        else:
            self.comb += [pads.touch_cs_n.eq(1), touch_request.eq(0),
                          pads.sclk.eq(lcd_sclk), pads.mosi.eq(lcd_mosi)]

        art = build / "virtual_panel_art.mem"
        count, starts = build_parts_art(art, PARTS) if PARTS else build_art(art, LAYOUT)
        for source in build_display(
                generated, ticks_per_ms=frequency // 1000,
                spi_half_period=max(1, (frequency + 24_999_999) // 25_000_000), art_words=count):
            platform.add_source(str(source))

        words = [int(word, 16) for word in art.read_text().splitlines()]
        self.submodules.display = DisplayWiring(
            windows, starts[1:], words, levels, touch_request, lcd_idle, lcd_sclk, lcd_mosi,
            pads.lcd_cs_n, pads.lcd_dc, pads.lcd_rst_n,
        )


class VirtualLedPanel(LiteXModule):
    """Stream adapter for the original row-major LED grid."""
    in_lane = 64

    def __init__(self, soc, enable, initial):
        self.sink = stream.Endpoint([("data", self.in_lane)])
        levels = Signal(len(LAYOUT), reset=initial)
        self.comb += self.sink.ready.eq(1)
        self.sync += If(enable & self.sink.valid, levels.eq(self.sink.data[:len(LAYOUT)]))
        self.panel = PanelHardware(soc, levels=levels)


def add_to_soc(soc, level_outputs=()):
    if PARTS:
        soc.virtual_panel = PanelHardware(soc, level_outputs=level_outputs)


def level_input(soc, name):
    return soc.virtual_panel.inputs[name]


def level_output(soc, name):
    return soc.virtual_panel.outputs[name]


BLOCKS = {"virtual_leds_out": VirtualLedPanel}
PERIPHERALS = {}
