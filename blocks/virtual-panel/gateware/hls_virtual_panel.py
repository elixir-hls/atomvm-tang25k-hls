"""FPGA-owned ILI9486 display on Tang Primer 25K Dock J6."""
from pathlib import Path

from litex.build.generic_platform import IOStandard, Pins, Subsignal
from litex.gen import LiteXModule
from migen import ClockSignal, Constant, Instance, ResetSignal

from panel_art import build_art, pack_axis

RTL = Path(__file__).resolve().parent / "rtl"


class VirtualLedPanel(LiteXModule):
    def __init__(self, platform, position, build_dir, layout):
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
        art = (Path(build_dir) / "panel_art.mem").resolve()
        count, (_, off, on) = build_art(art, layout)
        platform.add_verilog_include_path(str(RTL))
        for name in ("virtual_led_panel.v", "lcd_spi_word.v"):
            platform.add_source(str(RTL / name))
        self.specials += Instance(
            "virtual_led_panel",
            p_ART_FILE=str(art), p_ART_WORDS=count, p_OFF_START=off, p_ON_START=on,
            p_LED_COUNT=len(layout), p_POSITION_BITS=len(position),
            p_LED_X=Constant(pack_axis(layout, 0), 9 * len(layout)),
            p_LED_Y=Constant(pack_axis(layout, 1), 9 * len(layout)),
            i_clk=ClockSignal(), i_rst=ResetSignal(), i_position=position,
            o_sclk=pads.sclk, o_mosi=pads.mosi, o_lcd_cs_n=pads.lcd_cs_n,
            o_lcd_dc=pads.lcd_dc, o_lcd_rst_n=pads.lcd_rst_n,
        )
