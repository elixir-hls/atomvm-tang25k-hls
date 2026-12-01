"""Build RGB565 screen art offline for the FPGA's run-length ROM."""
from itertools import groupby
from math import hypot
from pathlib import Path

WIDTH, HEIGHT = 480, 320
LENS_SIZE = 48
MAX_COLUMNS, MAX_ROWS = WIDTH // LENS_SIZE, HEIGHT // LENS_SIZE
SURFACE = (20, 30, 46)


def rgb565(rgb):
    r, g, b = rgb
    return (r >> 3) << 11 | (g >> 2) << 5 | b >> 3


def grid_layout(columns, rows):
    if type(columns) is not int or not 1 <= columns <= MAX_COLUMNS:
        raise ValueError(f"columns must be an integer from 1 to {MAX_COLUMNS}")
    if type(rows) is not int or not 1 <= rows <= MAX_ROWS:
        raise ValueError(f"rows must be an integer from 1 to {MAX_ROWS}")

    pitch_x = min(56, WIDTH // columns)
    pitch_y = min(56, HEIGHT // rows)
    left = (WIDTH - ((columns - 1) * pitch_x + LENS_SIZE)) // 2
    top = (HEIGHT - ((rows - 1) * pitch_y + LENS_SIZE)) // 2
    return tuple((left + col * pitch_x, top + row * pitch_y)
                 for row in range(rows) for col in range(columns))


DEFAULT_LAYOUT = grid_layout(8, 1)


def pack(values, bits):
    return sum(value << (bits * index) for index, value in enumerate(values))


def pack_axis(layout, axis):
    return pack((point[axis] for point in layout), 9)


def background(layout):
    xs, ys = zip(*layout)
    left, right = max(0, min(xs) - 12), min(WIDTH, max(xs) + LENS_SIZE + 12)
    top, bottom = max(0, min(ys) - 24), min(HEIGHT, max(ys) + LENS_SIZE + 24)
    pixels = [(9, 15, 25)] * (WIDTH * HEIGHT)
    for y in range(top, bottom):
        start = y * WIDTH + left
        row = [SURFACE] * (right - left)
        if y in (top, bottom - 1):
            row = [(58, 79, 106)] * len(row)
        else:
            row[0] = row[-1] = (58, 79, 106)
        pixels[start:start + len(row)] = row
    return pixels


def lens(x, y, lit):
    x, y = (x + 0.5) * 64 / LENS_SIZE - 0.5, (y + 0.5) * 64 / LENS_SIZE - 0.5
    radius = hypot(x - 31.5, y - 31.5)
    if radius >= 31:
        return SURFACE
    if radius >= 27:
        shade = 35 + (63 - int(y))
        return shade, shade + 7, shade + 15
    if radius >= 24:
        return (25, 14, 20)
    glow = max(0, 24 - int(radius))
    highlight = max(0, 10 - int(hypot(x - 24, y - 22)))
    if lit:
        return min(255, 155 + 4 * glow + 8 * highlight), 19 + 2 * glow + 16 * highlight, 23 + 12 * highlight
    return 50 + glow + 8 * highlight, 13 + 4 * highlight, 21 + 5 * highlight


def encode(pixels):
    for color, group in groupby(map(rgb565, pixels)):
        count = sum(1 for _ in group)
        while count:
            run = min(count, 65536)
            yield ((run - 1) << 16) | color
            count -= run


def build_art(output, layout=DEFAULT_LAYOUT):
    off = [lens(x, y, False) for y in range(LENS_SIZE) for x in range(LENS_SIZE)]
    on = (lens(x, y, True) for y in range(LENS_SIZE) for x in range(LENS_SIZE))
    images = (background(layout), off, on)
    words, starts = [], []
    for image in images:
        starts.append(len(words))
        words.extend(encode(image))
    Path(output).write_text("".join(f"{word:08x}\n" for word in words))
    return len(words), starts


# Each rectangle is an independent display bit, ordered a, b, c, d, e, f, g, dp.
SEGMENTS = (
    (11, 4, 24, 4), (35, 8, 4, 14), (35, 26, 4, 14), (11, 40, 24, 4),
    (7, 26, 4, 14), (7, 8, 4, 14), (11, 22, 24, 4), (41, 40, 4, 4),
)
STYLES = {"led": 0, "push": 1, "slide": 2, "seven_seg": 3}


def part_windows(part):
    x, y = part["x"], part["y"]
    style = STYLES[part["kind"]]
    if part["kind"] == "seven_seg":
        return [(x + dx, y + dy, w, h, style) for dx, dy, w, h in SEGMENTS]
    return [(x, y, LENS_SIZE, LENS_SIZE, style)]


def switch_pixel(x, y, style, lit):
    back = (10, 17, 26)
    edge = (83, 110, 130)
    if style == 1:
        radius = hypot(x - 23.5, y - 23.5)
        if radius >= 21:
            return SURFACE
        if radius >= 17:
            return edge
        return (41, 136, 191) if lit else (41, 65, 86)
    if not (4 <= x < 44 and 11 <= y < 37):
        return SURFACE
    if x in (4, 43) or y in (11, 36):
        return edge
    knob = 26 if lit else 8
    if knob <= x < knob + 14 and 15 <= y < 33:
        return (101, 204, 135) if lit else (179, 192, 199)
    return back


def build_parts_art(output, parts):
    layout = [(part["x"], part["y"]) for part in parts]
    images = [background(layout)]
    images += [[lens(x, y, lit) for y in range(48) for x in range(48)] for lit in (False, True)]
    images += [[switch_pixel(x, y, style, lit) for y in range(48) for x in range(48)]
               for style in (1, 2) for lit in (False, True)]
    words, starts = [], []
    for pixels in images:
        starts.append(len(words))
        words.extend(encode(pixels))
    for rgb in ((54, 24, 33), (249, 45, 66)):
        starts.append(len(words))
        words.append((65535 << 16) | rgb565(rgb))
    Path(output).write_text("".join(f"{word:08x}\n" for word in words))
    return len(words), starts


def raw_bounds(part):
    # Same calibration as the existing XPT2046 LCD driver. X follows raw Y.
    def screen_x(raw):
        return max(0, min(WIDTH - 1, 40 + int((3610 - raw) * 400 / 3110)))

    def screen_y(raw):
        return max(0, min(HEIGHT - 1, 40 + int((raw - 665) * 240 / 2735)))

    xs = [raw for raw in range(4096) if part["y"] <= screen_y(raw) < part["y"] + LENS_SIZE]
    ys = [raw for raw in range(4096) if part["x"] <= screen_x(raw) < part["x"] + LENS_SIZE]
    return min(xs), max(xs), min(ys), max(ys)
