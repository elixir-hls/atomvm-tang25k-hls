"""Build RGB565 screen art offline for the FPGA's run-length ROM."""
from itertools import groupby
import json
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


def load_layout(path):
    if path is None:
        return DEFAULT_LAYOUT
    data = json.loads(Path(path).read_text())
    if not isinstance(data, dict) or set(data) != {"columns", "rows"}:
        raise ValueError('expected an object with "columns" and "rows"')
    return grid_layout(data["columns"], data["rows"])


def pack_axis(layout, axis):
    return sum(point[axis] << (9 * index) for index, point in enumerate(layout))


def background(layout, off):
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
    for x, y in layout:
        for dy in range(LENS_SIZE):
            start = (y + dy) * WIDTH + x
            pixels[start:start + LENS_SIZE] = off[dy * LENS_SIZE:(dy + 1) * LENS_SIZE]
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
    images = (background(layout, off), off, on)
    words, starts = [], []
    for image in images:
        starts.append(len(words))
        words.extend(encode(image))
    Path(output).write_text("".join(f"{word:08x}\n" for word in words))
    return len(words), starts
