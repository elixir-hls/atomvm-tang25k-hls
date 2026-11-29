"""Boot keyboard events from the Dock's USB-A port."""
from pathlib import Path

from migen import Cat, ClockDomain, ClockDomainsRenamer, ClockSignal, Instance, ResetSignal, Signal
from migen.fhdl.specials import Tristate
from migen.genlib.fifo import AsyncFIFO
from litex.gen import LiteXModule
from litex.soc.cores.clock.gowin_gw5a import GW5APLL
from litex.soc.interconnect import stream

RTL = Path(__file__).resolve().parent / "rtl"


class HidKeyEvents(LiteXModule):
    source_width = 9
    source_signed = False

    def __init__(self, soc, enable):
        platform = soc.platform
        pads = platform.request("usb")
        self.cd_hid_usb = ClockDomain("hid_usb")
        self.pll = GW5APLL(devicename=platform.devicename, device=platform.device, name="hid_usb_pll")
        self.pll.register_clkin(ClockSignal("por"), 50e6)
        self.comb += self.pll.reset.eq(ResetSignal())
        self.pll.create_clkout(self.cd_hid_usb, 60e6, margin=0)
        platform.extra_sdc = getattr(platform, "extra_sdc", []) + [
            "create_clock -name hid_usb -period 16.6667 [get_pins {hid_usb_pll/CLKOUT0}]",
            "set_clock_groups -asynchronous -group [get_clocks {hid_usb}]",
        ]

        clk, reset = ClockSignal("hid_usb"), ResetSignal("hid_usb")
        dp_in, dm_in, dp_out, dm_out, oe = (Signal() for _ in range(5))
        rom_addr, rom_data, rom_en = Signal(10), Signal(4), Signal()
        keys = [Signal(8) for _ in range(6)]
        modifiers, report = Signal(8), Signal()
        self.specials += [
            Tristate(pads.d_p, dp_out, oe & ~reset, dp_in),
            Tristate(pads.d_n, dm_out, oe & ~reset, dm_in),
            Instance(
                "hid_rom", p_INIT_FILE=str(RTL / "upstream" / "usb_hid_host_rom.mem"),
                i_clk=clk, i_en=rom_en, i_addr=rom_addr, o_data=rom_data,
            ),
            Instance(
                "usb_hid_host", p_FULL_SPEED=1, p_KEYBOARD_SUPPORT=1,
                p_MOUSE_SUPPORT=0, p_GAME_SUPPORT=0,
                i_clk=clk, i_reset=reset, i_cs=1,
                i_usb_dp_i=dp_in, i_usb_dm_i=dm_in, o_usb_dp_o=dp_out,
                o_usb_dm_o=dm_out, o_usb_oe=oe,
                o_rom_addr=rom_addr, o_rom_en=rom_en, i_rom_dout=rom_data,
                o_full_report=report, o_key_modifiers=modifiers,
                **{f"o_key_{i}": key for i, key in enumerate(keys)},
            ),
        ]

        # Raw Boot Keyboard snapshot in the hid_usb clock domain.
        self.report = report
        self.keys = Cat(*keys)

        self.fifo = fifo = ClockDomainsRenamer({"write": "hid_usb", "read": "sys"})(AsyncFIFO(9, 32))
        valid, event = Signal(), Signal(9)
        self.specials += Instance(
            "hid_key_events", i_clk=clk, i_rst=reset, i_report=report,
            i_keys=self.keys, i_modifiers=modifiers, o_valid=valid,
            i_ready=fifo.writable, o_event_word=event,
        )
        self.source = stream.Endpoint([("data", 32)])
        self.comb += [
            fifo.din.eq(event),
            fifo.we.eq(valid & fifo.writable),
            self.source.data.eq(fifo.dout),
            self.source.valid.eq(fifo.readable & enable),
            fifo.re.eq(fifo.readable & (self.source.ready | ~enable)),
        ]
        for file in ("hid_key_events.v", "hid_rom.v", "upstream/usb_hid_host.v"):
            platform.add_source(str(RTL / file))


BLOCKS = {"hid_key_events": HidKeyEvents}
PERIPHERALS = {}
