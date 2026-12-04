"""Connect the generated panel controllers to LiteX signals and the image ROM."""
from pathlib import Path
import re

from migen import Array, Case, Cat, ClockSignal, Constant, If, Instance, Memory, Module, Mux, ResetSignal, Signal


def lcd_spi_word(start, pair, word, busy, sclk, mosi):
    return Instance("ehls_spi_word", i_sys_clk=ClockSignal(), i_sys_rst=ResetSignal(),
                    i_command=Cat(start, pair, word), o_pins=Cat(busy, sclk, mosi))


def xpt2046_poll(grant, miso, request, cs_n, sclk, mosi, sample_valid, down, raw_x, raw_y):
    return Instance("ehls_xpt2046_poll", i_sys_clk=ClockSignal(), i_sys_rst=ResetSignal(),
                    i_command=Cat(grant, miso),
                    o_pins=Cat(request, cs_n, sclk, mosi, sample_valid, down, raw_x, raw_y))


class TouchSwitchWiring(Module):
    def __init__(self, bounds, slides, sample_valid, down, raw_x, raw_y, levels):
        hit = Signal(32)
        pushes = Signal(32)
        toggles = Signal(32)
        for i, (x_min, x_max, y_min, y_max) in enumerate(bounds):
            self.comb += [
                hit[i].eq((raw_x >= x_min) & (raw_x <= x_max)
                          & (raw_y >= y_min) & (raw_y <= y_max)),
                levels[i].eq(toggles[i] if slides[i] else pushes[i]),
            ]
        if len(bounds) < len(hit):
            self.comb += hit[len(bounds):].eq(0)
        self.specials += Instance(
            "ehls_touch_switches", i_sys_clk=ClockSignal(), i_sys_rst=ResetSignal(),
            i_command=Cat(sample_valid, down, hit), o_pins=Cat(pushes, toggles),
        )


def lcd_init_table():
    # The reference Verilog test uses the same ILI9486 command table.
    source = Path(__file__).with_name("rtl") / "lcd_panel_init.vh"
    entries = []
    for line in source.read_text().splitlines():
        code = line.split("//", 1)[0].strip()
        if not code:
            continue
        match = re.fullmatch(r"7'd(\d+): init_entry = \{2'd([0-3]), 8'h([0-9a-fA-F]{2})\};", code)
        if match is None or int(match[1]) != len(entries):
            raise ValueError(f"Invalid LCD initialization entry: {line}")
        entries.append(Constant((int(match[2]) << 8) | int(match[3], 16), 10))
    return Array([*entries, Constant(3 << 8, 10)])


class DisplayWiring(Module):
    # Phase values exported by the EHLS renderer.
    INIT, SETUP, WINDOW, RUN, IDLE = 2, 4, 5, 7, 10

    def __init__(self, windows, sprites, art, levels, pause, idle, sclk, mosi, cs_n, dc, rst_n):
        state = Signal(4)
        init_index = Signal(7)
        window_index = Signal(4)
        background, booting, turn_on = Signal(), Signal(), Signal()
        boot_slot, window_slot, scan_slot = (Signal(8) for _ in range(3))
        art_addr = Signal(32)
        start, pair, busy, mark_drawn = Signal(), Signal(), Signal(), Signal()
        word = Signal(32)
        slot = Signal(8)
        payload = Signal(36)
        drawn = Signal(len(windows))
        displayed = Signal()

        rom = Memory(32, len(art), init=art, name="virtual_panel_art")
        read = rom.get_port()
        self.specials += rom, read
        self.comb += read.adr.eq(art_addr)

        last_slot = len(windows) - 1
        led_on = Array(levels[i] for i in range(len(windows)))[scan_slot]
        slot_on = ~booting & led_on
        # Geometry is fixed by the layout. Select coordinates and pixel counts at runtime.
        x_start = Array(Constant(x, 9) for x, y, w, h, style in windows)
        x_end = Array(Constant(x + w - 1, 9) for x, y, w, h, style in windows)
        y_start = Array(Constant(y, 9) for x, y, w, h, style in windows)
        y_end = Array(Constant(y + h - 1, 9) for x, y, w, h, style in windows)
        pixels = Array(Constant(w * h, 12) for x, y, w, h, style in windows)
        styles = Array(Constant(style, 2) for x, y, w, h, style in windows)
        sprites = [*sprites, *([0] * (8 - len(sprites)))]
        sprite_start = Array(Constant(address, 16) for address in sprites)[Cat(slot_on, styles[slot])]

        self.comb += [
            slot.eq(Mux(booting, boot_slot, scan_slot)),
            displayed.eq(Mux(mark_drawn & (window_slot == scan_slot), turn_on,
                             Array(drawn[i] for i in range(len(windows)))[scan_slot])),
            idle.eq(state == self.IDLE),
            Case(state, {
                self.INIT: payload.eq(lcd_init_table()[init_index]),
                self.SETUP: payload.eq(Cat(pixels[slot], sprite_start)),
                self.WINDOW: payload.eq(Cat(x_start[window_slot], x_end[window_slot],
                                            y_start[window_slot], y_end[window_slot])),
                self.RUN: payload.eq(read.dat_r),
                "default": payload.eq(0),
            }),
        ]
        for i in range(len(windows)):
            self.sync += If(mark_drawn & (window_slot == i), drawn[i].eq(turn_on))

        self.specials += [
            lcd_spi_word(start, pair, word, busy, sclk, mosi),
            Instance(
                "ehls_virtual_led_panel", i_sys_clk=ClockSignal(), i_sys_rst=ResetSignal(),
                i_command=Cat(busy, pause, slot_on, led_on != displayed,
                              boot_slot == last_slot, scan_slot == last_slot, payload),
                o_pins=Cat(state, init_index, window_index, background, booting, turn_on,
                           boot_slot, window_slot, scan_slot, art_addr, start, pair, word,
                           cs_n, dc, rst_n, mark_drawn),
            ),
        ]
