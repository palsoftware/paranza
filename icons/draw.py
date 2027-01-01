#!/usr/bin/env python3
# Copyright (C) 2026 palsoftware
# SPDX-License-Identifier: GPL-3.0-only
# With an additional term about the attribution: see NOTICE
"""Draw the icons of Paranza and of its Companion: two boats with one rope, side by side.

Usage: icons/draw.py. It writes Resources/Paranza.icns and companion/res; then build both apps again.
"""
import pathlib, subprocess, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
INK, CORAL, LIGHT, SHADE = "#15171C", "#FF9D79", "#FFC3A8", "#E9744F"
SEA, WAVE, CREAM, WOOD, ROPE = "#12707F", "#2C8C9C", "#F5E4C0", "#DCC392", "#D9A963"
NIGHT, DAY = ("#34373F", "#121318"), ("#E4F5FF", "#A9D8EC")
WHITE, SILVER, BLUE = "#FFFFFF", "#D5D9E0", "#3B6CF6"

# The same as Mascot.swift, with a light and a shade
OCTOPUS = [
    "    lll###    ", "  ll########  ", " l########### ", " l########### ", " ############ ", " ############ ",
    " ###########s ", " ###########s ", "  ########ss  ", "############ss", "## ## ## ## ##", "#  ## ## ##  #",
]


class Picture:
    """Layers of square pixels, each with one color"""
    def __init__(self):
        self.layers = []

    def put(self, cells, color):
        if self.layers and self.layers[-1][0] == color: # one path for each color, without seams
            self.layers[-1][1].update(cells)
        else:
            self.layers.append((color, set(cells)))

    def rect(self, x, y, w, h, color, round=False):
        self.put([(x + i, y + j) for i in range(w) for j in range(h)
                  if not (round and i in (0, w - 1) and j in (0, h - 1))], color)

    def cut(self, bottom):
        self.layers = [(c, {p for p in cells if p[1] <= bottom}) for c, cells in self.layers]

    def paths(self, unit, left, top):
        for color, cells in self.layers:
            d = ""
            for y in sorted({p[1] for p in cells}):
                row = sorted(p[0] for p in cells if p[1] == y)
                start = 0
                for i in range(1, len(row) + 1):
                    if i == len(row) or row[i] != row[i - 1] + 1:
                        w = (i - start) * unit
                        d += f"M{left + row[start] * unit:.6g},{top + y * unit:.6g}h{w:.6g}v{unit:.6g}h{-w:.6g}z"
                        start = i
            if d:
                yield color, d


def octopus(picture, x, y, eyes, double=True):
    cells = {(i, j): {"#": CORAL, "l": LIGHT, "s": SHADE}[c]
             for j, line in enumerate(OCTOPUS) for i, c in enumerate(line) if c != " "}
    cells |= {(e + i, 3 + j): INK for e in (eyes - 1, eyes + 5) for i in range(2) for j in range(3)}
    if double: # Scale2x: twice the resolution, with softer steps
        small, cells = cells, {}
        for i in range(-1, 15):
            for j in range(-1, 13):
                up, right, left, down = (small.get(p) for p in ((i, j - 1), (i + 1, j), (i - 1, j), (i, j + 1)))
                for n, (a, b, c, d) in enumerate(((left, up, down, right), (up, right, left, down),
                                                 (down, left, right, up), (right, down, up, left))):
                    color = a if a == b and a != c and b != d else small.get((i, j))
                    if color:
                        cells[2 * i + n % 2, 2 * j + n // 2] = color
    picture.put([(x + i, y + j) for i, j in cells], CORAL)
    for color in (LIGHT, SHADE, INK):
        picture.put([(x + i, y + j) for (i, j), c in cells.items() if c == color], color)


def boat(picture, x, y, width, rope, legs):
    """rope: 1 to the right, -1 to the left. legs: where the octopus is."""
    picture.cut(y)
    inset = [0, 0, 0, 1, 1, 2, 2, 3, 4, 5, 7, 9]
    for j in range(1, 12):
        picture.rect(x + inset[j], y + j, width - 2 * inset[j], 1, CREAM)
    for end in (x - 1, x + width - 3):
        picture.rect(end, y - 2, 4, 3, CREAM)
    for j in (4, 5, 6):
        picture.rect(x + inset[j], y + j, width - 2 * inset[j], 1, WAVE)
    for j in (9, 10, 11):
        picture.rect(x + inset[j], y + j, width - 2 * inset[j], 1, WOOD)
    picture.rect(x + 1, y + 1, width - 2, 1, "#FFF6DF")
    picture.rect(-14, y + 10, 92, 50, SEA)
    picture.put([(i, y + 9) for i in range(-14, 78) if (i - x) % 13 < 6 and not x + 4 <= i < x + width - 4], SEA)
    for row, shift in ((15, 0), (20, 9), (25, 4)):
        picture.put([(i, y + row) for i in range(-14, 78) if (i + shift) % 19 < 6], WAVE)
    start = x + width if rope > 0 else x - 2
    for i, down in enumerate([0, 1, 2, 3, 4] + [4] * 14):
        picture.rect(start + i * rope, y - 1 + down, 1, 2, ROPE)
    for dx, h in ((3, 6), (9, 8), (15, 6)): # over the side of the boat
        picture.rect(legs + dx, y, 4, h, CORAL)
        picture.rect(legs + dx + (dx > 3), y + h, 3, 1, CORAL)
        picture.rect(legs + dx + 3, y + 2, 1, h - 2, SHADE)


def paranza():
    """56 x 56: a MacBook, then the octopus"""
    p, x, y, deck = Picture(), 6, 14, 34
    p.put([(9, 7), (22, 4), (40, 9), (49, 5), (31, 11)], "#8A93A6")
    p.rect(x, y, 25, 20, SILVER, round=True)
    p.rect(x + 1, y + 1, 23, 18, INK)
    p.rect(x + 2, y + 2, 21, 16, BLUE)
    p.rect(x + 2, y + 9, 21, 9, "#6E5BEE")
    p.rect(x + 2, y + 14, 21, 4, "#B45BD9")
    p.rect(x + 2, y + 2, 21, 2, "#BFD2FF")
    p.rect(x + 10, y + 2, 5, 2, INK)
    p.rect(x + 4, y + 6, 11, 7, WHITE)
    p.rect(x + 4, y + 6, 11, 2, "#DDE1E8")
    for i, color in enumerate(("#FF5F57", "#FEBC2E", "#28C840")):
        p.rect(x + 5 + 2 * i, y + 6, 1, 1, color)
    p.rect(x + 5, y + 9, 7, 1, "#B9C0CC")
    p.rect(x + 5, y + 11, 5, 1, "#B9C0CC")
    p.rect(x + 4, y + 15, 16, 3, "#E6DDF7")
    for i, color in enumerate(("#2F8BFF", "#28C840", "#FEBC2E", "#FF5F57", INK)):
        p.rect(x + 5 + 3 * i, y + 15, 2, 2, color)
    p.rect(x - 1, deck, 28, 2, "#F2F4F7")
    p.rect(x + 9, deck, 7, 1, "#AEB5C0")
    octopus(p, 27, deck - 17, 5)
    p.rect(21, deck - 2, 9, 3, CORAL)
    p.rect(20, deck - 3, 3, 3, CORAL)
    p.rect(23, deck, 6, 1, SHADE)
    boat(p, 3, deck, 50, 1, 29)
    return p


def paranza28():
    """28 x 28, for 32 pixels"""
    p = Picture()
    p.rect(2, 7, 12, 10, SILVER, round=True)
    p.rect(3, 8, 10, 8, INK)
    p.rect(4, 9, 8, 6, BLUE)
    p.rect(4, 13, 8, 2, "#B45BD9")
    p.rect(5, 10, 4, 2, WHITE)
    octopus(p, 13, 8, 5, double=False)
    p.cut(16)
    p.rect(2, 17, 13, 1, "#F2F4F7")
    p.rect(14, 17, 12, 1, CORAL)
    p.rect(1, 18, 26, 1, CREAM)
    p.rect(2, 19, 24, 1, WAVE)
    p.rect(3, 20, 22, 1, CREAM)
    for x, h in ((15, 2), (19, 3), (23, 2)):
        p.rect(x, 18, 2, h, CORAL)
    p.rect(-1, 21, 30, 8, SEA)
    return p


def paranza14():
    """14 x 14, for 16 pixels"""
    p = Picture()
    p.rect(1, 3, 6, 5, SILVER)
    p.rect(2, 4, 4, 3, BLUE)
    p.rect(8, 2, 4, 1, CORAL)
    p.rect(7, 3, 6, 5, CORAL)
    p.rect(8, 4, 1, 2, INK)
    p.rect(11, 4, 1, 2, INK)
    p.rect(1, 8, 12, 1, CREAM)
    p.rect(2, 9, 10, 1, CREAM)
    p.rect(-1, 10, 16, 5, SEA)
    return p


def companion():
    """The octopus, then an Android phone. The launcher shows the middle: 55 x 55"""
    p, x, y, deck = Picture(), 32, 12, 34
    p.rect(x, y, 15, 25, "#4A4F5A", round=True)
    p.rect(x + 1, y + 1, 13, 23, INK, round=True)
    p.rect(x + 2, y + 2, 11, 21, "#3DDC84")
    p.rect(x + 2, y + 2, 11, 8, "#7BEBAE")
    p.rect(x + 7, y + 3, 1, 1, INK)
    p.rect(x + 3, y + 6, 9, 2, WHITE)
    for i in range(6):
        p.rect(x + 3 + i % 3 * 3, y + 12 + i // 3 * 3, 2, 2, "#0F6474" if i % 2 else WHITE)
    octopus(p, 6, deck - 17, 4)
    p.rect(27, deck - 2, 10, 3, CORAL)
    p.rect(36, deck - 3, 3, 3, CORAL)
    p.rect(29, deck, 8, 1, SHADE)
    boat(p, 7, deck, 42, -1, 8)
    return p


def one_color(picture):
    """For the themed icons of Android: the eyes, the screen and the sea are holes, and a gap divides the octopus"""
    seen = {p: color for color, cells in picture.layers for p in cells}
    body = {p for p, c in seen.items() if c in (CORAL, LIGHT, SHADE)}
    rest = {p for p, c in seen.items() if c in (CREAM, WOOD, "#FFF6DF", "#4A4F5A", ROPE)}
    rest |= {(x, y) for (x, y), c in seen.items() if c == INK and x > 31} # the frame of the phone, not the eyes
    near = {(x + i, y + j) for x, y in body for i in (-1, 0, 1) for j in (-1, 0, 1)}
    result = Picture()
    result.put(body | (rest - near), WHITE)
    return result


def mac_svg(picture, size, margin):
    """A tile with round corners. size: how many pixels the picture has on each side"""
    side = 1024 - 2 * margin
    radius = side * 0.2257
    shadow = "".join(f'<rect x="{margin - i}" y="{margin + 12 - i}" width="{side + 2 * i}" height="{side + 2 * i}" '
                     f'rx="{radius + i}" opacity=".035"/>' for i in (2, 5, 9, 13)) if size == 56 else ""
    tile = f'<rect x="{margin}" y="{margin}" width="{side}" height="{side}" rx="{radius}"'
    body = "".join(f'<path fill="{c}" d="{d}"/>' for c, d in picture.paths(side / size, margin, margin))
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024"><defs>'
            f'<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{NIGHT[0]}"/>'
            f'<stop offset="1" stop-color="{NIGHT[1]}"/></linearGradient><clipPath id="tile">{tile}/></clipPath></defs>'
            f'{shadow}<g clip-path="url(#tile)">{tile} fill="url(#sky)"/>{body}</g></svg>')


def drawable(content):
    return ('<?xml version="1.0" encoding="utf-8"?>\n<!-- Written by icons/draw.py -->\n'
            '<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt"\n'
            '    android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n'
            f'{content}</vector>\n')


def vector(picture):
    return drawable("".join(f'    <path android:fillColor="{c}" android:pathData="{d}" />\n'
                            for c, d in picture.paths(1.3, 18, 18)))


RENDER = """
import AppKit
let a = CommandLine.arguments, size = Int(a[3])!
let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
NSImage(contentsOfFile: a[1])!.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
"""


def main():
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        (folder / "render.swift").write_text(RENDER)
        subprocess.run(["swiftc", folder / "render.swift", "-o", folder / "render"], check=True)
        iconset = folder / "Paranza.iconset"
        iconset.mkdir()
        for points in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                pixels = points * scale
                # The small ones have their own picture, with a margin of whole pixels
                svg = (mac_svg(paranza14(), 14, 64) if pixels == 16 else
                       mac_svg(paranza28(), 28, 64) if pixels == 32 else mac_svg(paranza(), 56, 100))
                (folder / "icon.svg").write_text(svg)
                name = f"icon_{points}x{points}{'@2x' if scale == 2 else ''}.png"
                subprocess.run([folder / "render", folder / "icon.svg", iconset / name, str(pixels)], check=True)
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", ROOT / "Resources/Paranza.icns"], check=True)

    res = ROOT / "companion/res"
    (res / "drawable").mkdir(parents=True, exist_ok=True)
    (res / "mipmap-anydpi").mkdir(exist_ok=True)
    picture = companion()
    (res / "drawable/icon_foreground.xml").write_text(vector(picture))
    (res / "drawable/icon_monochrome.xml").write_text(vector(one_color(picture)))
    (res / "drawable/icon_background.xml").write_text(drawable(
        '    <path android:pathData="M0,0h108v108h-108z">\n        <aapt:attr name="android:fillColor">\n'
        f'            <gradient android:type="linear" android:startY="0" android:endY="108" android:startX="54" '
        f'android:endX="54"\n                android:startColor="{DAY[0]}" android:endColor="{DAY[1]}" />\n'
        '        </aapt:attr>\n    </path>\n'))
    (res / "mipmap-anydpi/icon.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<!-- Written by icons/draw.py -->\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        + "".join(f'    <{part} android:drawable="@drawable/icon_{part}" />\n'
                  for part in ("background", "foreground", "monochrome")) + '</adaptive-icon>\n')


if __name__ == "__main__":
    main()
