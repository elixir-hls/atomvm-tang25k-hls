"""Expose the production EHLS package's pads, stream sink and named ports to Icarus."""
import json
import os
import sys
from pathlib import Path

from litex.build.generic_platform import GenericPlatform
from litex.gen import LiteXModule
from migen import Cat, ClockDomain, Signal
from migen.fhdl import verilog

sys.path.insert(0, str(Path(os.environ["ELIXIR_HLS"]) / "priv/backend/litex"))
sys.path.insert(0, str(Path(__file__).resolve().parent / "reference"))

from ehls_package import Package
from hls_wiring import LevelWiring
from panel_art import build_art, build_parts_art, grid_layout, pack_axis, part_windows


class TestSoC(LiteXModule):
    def __init__(self, hw, selected=None):
        self.cd_sys = ClockDomain("sys")
        self.cd_sys.clk = Signal(name="clk")
        self.cd_sys.rst = Signal(name="rst")
        self.sys_clk_freq = 50_000_000
        self.ports = [self.cd_sys.clk, self.cd_sys.rst]
        self.platform = GenericPlatform("sim", [], [("j6", "F5 G7 H8 H5 G5 G8 H7 J5")])
        self.sources = []
        self.platform.add_source = lambda path, **kwargs: self.sources.append(str(path))
        entry, = json.loads((hw / "packages.json").read_text())
        self.package = Package(entry)
        wirings = json.loads((hw / "wirings.json").read_text())
        if selected is not None:
            wirings = [w for w in wirings if w["name"].rsplit(".", 1)[1] in selected]
            assert len(wirings) == len(selected)
        outputs = {p["name"] for w in wirings for o in w["outputs"] for p in o["ports"]}
        self.package.add_to_soc(self, outputs)
        for index, wiring in enumerate(wirings):
            setattr(self, f"wiring{index}", LevelWiring(self, wiring, {entry["gateware"]: self.package}, hw))

    def port(self, name, width=1):
        signal = Signal(width, name=name)
        self.ports.append(signal)
        return signal

    def drive(self, endpoint, name):
        target = self.package.level_output(self, endpoint)
        self.comb += target.eq(self.port(name, len(target)))

    def read(self, endpoint, name):
        source = self.package.level_input(self, endpoint)
        self.comb += self.port(name, len(source)).eq(source)

    def pad(self, endpoint, name):
        pad = self.platform.lookup_request(f"{self.package.gateware}_{endpoint}")
        signal = self.port(name, len(pad))
        if self.package.endpoints[endpoint]["mode"] == "out":
            self.comb += signal.eq(pad)
        else:
            self.comb += pad.eq(signal)

    def lcd_pads(self):
        for endpoint, name in [
            ("vp_sclk", "sclk"), ("vp_mosi", "mosi"), ("vp_lcd_cs", "lcd_cs_n"),
            ("vp_dc", "lcd_dc"), ("vp_reset", "lcd_rst_n"), ("vp_touch_cs", "touch_cs_n"),
        ]:
            self.pad(endpoint, name)

    def export(self, name):
        verilog.convert(self, set(self.ports), name=name).write(f"{name}.v")
        Path("sources.list").write_text("".join(f"{path}\n" for path in dict.fromkeys(self.sources)))


hw, mode = Path(sys.argv[1]).resolve(), sys.argv[2]
if mode == "spi":
    top = TestSoC(hw, {"lcd_transmit"})
    for endpoint, name in [("vp_start", "start"), ("vp_pair", "pair"), ("vp_word", "word")]:
        top.drive(endpoint, name)
    for endpoint, name in [("vp_busy", "busy"), ("vp_lcd_clk", "sclk"), ("vp_lcd_data", "mosi")]:
        top.read(endpoint, name)
    top.export("lcd_spi_word")
elif mode == "touch":
    top = TestSoC(hw, {"touch_poll", "touch_switches", "touch_hit", "shared_pins", "switch_port_0", "switch_port_1"})
    top.drive("vp_idle", "grant")
    top.pad("vp_miso", "miso")
    for endpoint, name in [("vp_touch_cs", "cs_n"), ("vp_sclk", "sclk"), ("vp_mosi", "mosi")]:
        top.pad(endpoint, name)
    for endpoint, name in [
        ("vp_request", "request"), ("vp_sample", "sample_valid"), ("vp_down", "down"),
        ("vp_x", "raw_x"), ("vp_y", "raw_y"),
    ]:
        top.read(endpoint, name)
    top.comb += top.port("levels", 2).eq(Cat(*(top.package.level_input(top, n) for n in ("push", "mode"))))
    top.export("panel_touch")
else:
    top = TestSoC(hw)
    top.lcd_pads()
    top.read("vp_idle", "idle")
    if mode == "parts":
        top.drive("digit", "digit")
        top.drive("lamp", "lamp")
        top.pad("vp_miso", "miso")
        parts = [
            dict(kind="seven_seg", x=200, y=56, label="MODE"),
            dict(kind="led", x=100, y=190, label=""),
            dict(kind="push", x=300, y=190, label=""),
        ]
        count, starts = build_parts_art("panel_art.mem", parts)
        windows = [window for part in parts for window in part_windows(part, 36)]
        with open("part_windows.mem", "w") as output:
            for x, y, width, height, _ in windows:
                print(f"{x | (x + width - 1) << 9 | y << 18 | (y + height - 1) << 27:09x}", file=output)
        print(count, starts[1], starts[2], starts[7], starts[8], starts[3])
    else:
        layout = grid_layout(3, 2) if mode == "grid" else grid_layout(8, 1)
        count, (_, off, on) = build_art("panel_art.mem", layout)
        build_sink = top.package.BLOCKS["virtual_leds_out"]
        top.sink = build_sink(top, 1, 0 if mode == "compare" else 1)
        top.comb += [
            top.sink.sink.data.eq(top.port("led_levels", len(layout))),
            top.sink.sink.valid.eq(top.port("led_valid")),
        ]
        bits = 9 * len(layout)
        print(count, off, on, len(layout), *(f"{bits}'h{pack_axis(layout, axis):x}" for axis in (0, 1)))
    top.export("virtual_led_panel")
