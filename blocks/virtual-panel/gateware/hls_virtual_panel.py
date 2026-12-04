"""FPGA-owned ILI9486 and XPT2046 panel on Tang Primer 25K Dock J6."""
import os
from pathlib import Path

from litex.build.generic_platform import IOStandard, Pins, Subsignal
from litex.gen import LiteXModule
from litex.soc.interconnect import stream
from migen import Cat, ClockSignal, Constant, If, Instance, Mux, ResetSignal, Signal

from panel_spi import build_display, build_touch

from panel_art import LENS_SIZE, build_art, build_parts_art, grid_layout, pack, part_height, part_windows, raw_bounds

RTL = Path(__file__).resolve().parent / "rtl"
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
            count = len(switches)
            bounds = [raw_bounds(part) for part in switches]
            limits = {
                f"p_{key}": Constant(pack((bound[index] for bound in bounds), 12), 12 * count)
                for index, key in enumerate(("X_MIN", "X_MAX", "Y_MIN", "Y_MAX"))
            }
            self.specials += [
                Instance(
                    "xpt2046_poll",
                    i_clk=ClockSignal(), i_rst=ResetSignal(), i_grant=lcd_idle,
                    i_miso=pads.miso, o_request=touch_request, o_cs_n=pads.touch_cs_n,
                    o_sclk=tp_sclk, o_mosi=tp_mosi, o_sample_valid=sample_valid,
                    o_down=down, o_raw_x=raw_x, o_raw_y=raw_y,
                ),
                Instance(
                    "touch_switches", p_COUNT=count,
                    p_SLIDES=Constant(pack((part["kind"] == "slide" for part in switches), 1), count),
                    i_clk=ClockSignal(), i_rst=ResetSignal(), i_sample_valid=sample_valid,
                    i_down=down, i_raw_x=raw_x, i_raw_y=raw_y, o_levels=switch_levels, **limits,
                ),
            ]
            for source in build_touch(
                    generated, half_period=max(1, (frequency + 2_999_999) // 3_000_000),
                    poll_interval=max(1, frequency // 200)):
                platform.add_source(str(source))
        else:
            self.comb += [pads.touch_cs_n.eq(1), touch_request.eq(0),
                          pads.sclk.eq(lcd_sclk), pads.mosi.eq(lcd_mosi)]

        art = build / "virtual_panel_art.mem"
        count, starts = build_parts_art(art, PARTS) if PARTS else build_art(art, LAYOUT)
        platform.add_verilog_include_path(str(RTL))
        for source in build_display(
                generated, ticks_per_ms=frequency // 1000,
                spi_half_period=max(1, (frequency + 24_999_999) // 25_000_000), art_words=count):
            platform.add_source(str(source))

        slots = len(windows)
        geometry = {
            f"p_{key}": Constant(pack((window[index] for window in windows), bits), bits * slots)
            for index, (key, bits) in enumerate(
                (("LED_X", 9), ("LED_Y", 9), ("WIDTHS", 6), ("HEIGHTS", 6), ("STYLES", 2)))
        }
        self.specials += Instance(
            "virtual_led_panel", p_ART_FILE=str(art), p_ART_WORDS=count,
            p_SPRITES=Constant(pack(starts[1:], 16), 128),
            p_LED_COUNT=slots, p_POSITION_BITS=max(1, (slots - 1).bit_length()),
            i_clk=ClockSignal(), i_rst=ResetSignal(), i_led_levels=levels, i_pause=touch_request,
            o_idle=lcd_idle, o_sclk=lcd_sclk, o_mosi=lcd_mosi,
            o_lcd_cs_n=pads.lcd_cs_n, o_lcd_dc=pads.lcd_dc, o_lcd_rst_n=pads.lcd_rst_n,
            **geometry,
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
