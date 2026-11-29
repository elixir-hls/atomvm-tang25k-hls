"""FPGA-owned ILI9486 display on Tang Primer 25K Dock J6."""
import os
from pathlib import Path

from litex.build.generic_platform import IOStandard, Pins, Subsignal
from litex.gen import LiteXModule
from litex.soc.interconnect import stream
from migen import ClockSignal, Constant, If, Instance, ResetSignal, Signal

from panel_art import build_art, grid_layout, pack_axis

RTL = Path(__file__).resolve().parent / "rtl"
LAYOUT = grid_layout(8, 1)


def configure(options):
    global LAYOUT
    LAYOUT = grid_layout(options.get("columns", 8), options.get("rows", 1))


class VirtualLedPanel(LiteXModule):
    in_lane = 64

    def __init__(self, soc, enable, initial):
        layout = LAYOUT
        platform = soc.platform
        self.sink = stream.Endpoint([("data", self.in_lane)])
        led_count = len(layout)
        levels = Signal(led_count, reset=initial)
        self.comb += self.sink.ready.eq(1)
        self.sync += If(enable & self.sink.valid, levels.eq(self.sink.data[:led_count]))
        platform.add_extension([
            ("virtual_panel", 0,
             Subsignal("sclk", Pins("j6:3")),
             Subsignal("mosi", Pins("j6:2")),
             Subsignal("lcd_cs_n", Pins("j6:1")),
             Subsignal("lcd_dc", Pins("j6:0")),
             Subsignal("lcd_rst_n", Pins("j6:4")),
             Subsignal("touch_cs_n", Pins("j6:6")),
             IOStandard("LVCMOS33")),
        ])
        pads = platform.request("virtual_panel")
        self.comb += pads.touch_cs_n.eq(1)
        build = Path(os.environ.get("OUT", "build")).resolve()
        build.mkdir(parents=True, exist_ok=True)
        art = build / "virtual_panel_art.mem"
        count, (_, off, on) = build_art(art, layout)
        platform.add_verilog_include_path(str(RTL))
        for name in ("virtual_led_panel.v", "lcd_spi_word.v"):
            platform.add_source(str(RTL / name))
        self.specials += Instance(
            "virtual_led_panel",
            p_ART_FILE=str(art), p_ART_WORDS=count, p_OFF_START=off, p_ON_START=on,
            p_LED_COUNT=led_count, p_POSITION_BITS=max(1, (led_count - 1).bit_length()),
            p_LED_X=Constant(pack_axis(layout, 0), 9 * len(layout)),
            p_LED_Y=Constant(pack_axis(layout, 1), 9 * len(layout)),
            p_TICKS_PER_MS=int(soc.sys_clk_freq) // 1000,
            p_SPI_HALF_PERIOD=max(1, (int(soc.sys_clk_freq) + 24_999_999) // 25_000_000),
            i_clk=ClockSignal(), i_rst=ResetSignal(), i_led_levels=levels,
            o_sclk=pads.sclk, o_mosi=pads.mosi, o_lcd_cs_n=pads.lcd_cs_n,
            o_lcd_dc=pads.lcd_dc, o_lcd_rst_n=pads.lcd_rst_n,
        )


BLOCKS = {"virtual_leds_out": VirtualLedPanel}
PERIPHERALS = {}
