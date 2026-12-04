"""Generate simulation top modules from the same wiring used by the SoC."""
import sys

from migen import ClockDomain, Instance, Module, Signal
from migen.fhdl import verilog

from panel_art import DEFAULT_LAYOUT, LENS_SIZE, build_art, grid_layout, pack_axis
from panel_wiring import DisplayWiring, TouchSwitchWiring, lcd_spi_word, xpt2046_poll


def write_top(name, wiring, ports):
    top = Module()
    top.clock_domains.cd_sys = ClockDomain("sys")
    top.cd_sys.clk = Signal(name="clk")
    top.cd_sys.rst = Signal(name="rst")
    if isinstance(wiring, Instance):
        top.specials += wiring
    else:
        top.submodules.wiring = wiring
    verilog.convert(top, {*ports, top.cd_sys.clk, top.cd_sys.rst}, name=name).write(f"{name}.v")


def signals(*ports):
    return [Signal(width, name=name) for name, width in ports]


def write_display(windows, sprites, art):
    ports = signals(("led_levels", len(windows)), ("pause", 1), ("idle", 1), ("sclk", 1),
                    ("mosi", 1), ("lcd_cs_n", 1), ("lcd_dc", 1), ("lcd_rst_n", 1))
    write_top("virtual_led_panel", DisplayWiring(windows, sprites, art, *ports), ports)


def write_grid(layout):
    count, (_, off, on) = build_art("panel_art.mem", layout)
    with open("panel_art.mem") as mem:
        words = [int(line, 16) for line in mem]
    windows = [(x, y, LENS_SIZE, LENS_SIZE, 0) for x, y in layout]
    write_display(windows, [off, on], words)
    bits = 9 * len(layout)
    print(count, off, on, len(layout), *(f"{bits}'h{pack_axis(layout, axis):x}" for axis in (0, 1)))


mode = sys.argv[1]
if mode == "spi":
    ports = signals(("start", 1), ("pair", 1), ("word", 32), ("busy", 1), ("sclk", 1), ("mosi", 1))
    write_top("lcd_spi_word", lcd_spi_word(*ports), ports)
elif mode == "touch":
    ports = signals(("grant", 1), ("miso", 1), ("request", 1), ("cs_n", 1), ("sclk", 1),
                    ("mosi", 1), ("sample_valid", 1), ("down", 1), ("raw_x", 12), ("raw_y", 12))
    write_top("xpt2046_poll", xpt2046_poll(*ports), ports)
    ports = signals(("sample_valid", 1), ("down", 1), ("raw_x", 12), ("raw_y", 12), ("levels", 2))
    bounds = [(100, 200, 100, 200), (300, 400, 100, 200)]
    write_top("touch_switches", TouchSwitchWiring(bounds, [False, True], *ports), ports)
elif mode == "parts":
    windows = [(211, 60, 24, 4, 3), (100, 190, 48, 48, 1), (300, 190, 48, 48, 2)]
    words = [0xffff0000, 0xffff0000, (153600 - 2 * 65536 - 1) << 16]
    words += [0xffff0000 | color for color in range(3, 12)]
    write_display(windows, list(range(3, 11)), words)
else:
    write_grid(grid_layout(3, 2) if mode == "grid" else DEFAULT_LAYOUT)
