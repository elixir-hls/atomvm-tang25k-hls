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
COMPACT_SEGMENTS = (
    (13, 2, 20, 4), (33, 6, 4, 10), (33, 20, 4, 10), (13, 30, 20, 4),
    (9, 20, 4, 10), (9, 6, 4, 10), (13, 16, 20, 4), (40, 30, 4, 4),
)
LABEL_TOP = 39

# Five-bit rows of a 5 × 7 font, from top to bottom.
GLYPHS = {
    "A": (14, 17, 17, 31, 17, 17, 17),
    "B": (30, 17, 17, 30, 17, 17, 30),
    "C": (14, 17, 16, 16, 16, 17, 14),
    "D": (30, 17, 17, 17, 17, 17, 30),
    "E": (31, 16, 16, 30, 16, 16, 31),
    "F": (31, 16, 16, 30, 16, 16, 16),
    "G": (14, 17, 16, 23, 17, 17, 15),
    "H": (17, 17, 17, 31, 17, 17, 17),
    "I": (14, 4, 4, 4, 4, 4, 14),
    "J": (7, 2, 2, 2, 2, 18, 12),
    "K": (17, 18, 20, 24, 20, 18, 17),
    "L": (16, 16, 16, 16, 16, 16, 31),
    "M": (17, 27, 21, 21, 17, 17, 17),
    "N": (17, 25, 21, 19, 17, 17, 17),
    "O": (14, 17, 17, 17, 17, 17, 14),
    "P": (30, 17, 17, 30, 16, 16, 16),
    "Q": (14, 17, 17, 17, 21, 18, 13),
    "R": (30, 17, 17, 30, 20, 18, 17),
    "S": (15, 16, 16, 14, 1, 1, 30),
    "T": (31, 4, 4, 4, 4, 4, 4),
    "U": (17, 17, 17, 17, 17, 17, 14),
    "V": (17, 17, 17, 17, 17, 10, 4),
    "W": (17, 17, 17, 21, 21, 21, 10),
    "X": (17, 17, 10, 4, 10, 17, 17),
    "Y": (17, 17, 10, 4, 4, 4, 4),
    "Z": (31, 1, 2, 4, 8, 16, 31),
    "0": (14, 17, 19, 21, 25, 17, 14),
    "1": (4, 12, 4, 4, 4, 4, 14),
    "2": (14, 17, 1, 2, 4, 8, 31),
    "3": (30, 1, 1, 14, 1, 1, 30),
    "4": (2, 6, 10, 18, 31, 2, 2),
    "5": (31, 16, 16, 30, 1, 1, 30),
    "6": (14, 16, 16, 30, 17, 17, 14),
    "7": (31, 1, 2, 4, 8, 8, 8),
    "8": (14, 17, 17, 14, 17, 17, 14),
    "9": (14, 17, 17, 15, 1, 1, 14),
    " ": (0, 0, 0, 0, 0, 0, 0),
    "-": (0, 0, 0, 31, 0, 0, 0),
    "_": (0, 0, 0, 0, 0, 0, 31),
    ".": (0, 0, 0, 0, 0, 6, 6),
}


def part_height(parts):
    return 36 if any(part.get("label") for part in parts) else LENS_SIZE


def paint_label(pixels, part):
    label = part.get("label", "")
    if not label:
        return
    left = part["x"] + (LENS_SIZE - (6 * len(label) - 1)) // 2
    for index, char in enumerate(label):
        for dy, row in enumerate(GLYPHS[char]):
            offset = (part["y"] + LABEL_TOP + dy) * WIDTH + left + 6 * index
            for dx in range(5):
                if row & (16 >> dx):
                    pixels[offset + dx] = (220, 233, 244)


STYLES = {"led": 0, "push": 1, "slide": 2, "seven_seg": 3}


def part_windows(part, height=LENS_SIZE):
    x, y = part["x"], part["y"]
    style = STYLES[part["kind"]]
    if part["kind"] == "seven_seg":
        segments = SEGMENTS if height == LENS_SIZE else COMPACT_SEGMENTS
        return [(x + dx, y + dy, w, h, style) for dx, dy, w, h in segments]
    return [(x, y, LENS_SIZE, height, style)]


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
    pixels = background(layout)
    for part in parts:
        paint_label(pixels, part)

    height = part_height(parts)
    images = [pixels]
    for style in range(3):
        for lit in (False, True):
            image = []
            for y in range(height):
                source_y = (y + 0.5) * LENS_SIZE / height - 0.5
                for x in range(LENS_SIZE):
                    # Keep circular widgets round in a shorter window.
                    source_x = x if style == 2 else (x - 23.5) * LENS_SIZE / height + 23.5
                    if style == 0:
                        pixel = lens(source_x, source_y, lit)
                    else:
                        pixel = switch_pixel(source_x, source_y, style, lit)
                    image.append(pixel)
            images.append(image)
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
