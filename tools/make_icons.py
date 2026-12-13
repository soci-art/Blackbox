#!/usr/bin/env python3
"""Blackbox 图标：亮色 / 暗色 / 着色三版，纯 Python 画，不依赖 PIL。

主图形是一条「中断的记录」——粗橙色的采样折线走到一半就断了，
断口右侧留一个孤立的方点，代表最后一次采样。网格是数据的底。

输出：
  Sources/Assets.xcassets/AppIcon.appiconset/icon-light-1024.png   (不透明)
  Sources/Assets.xcassets/AppIcon.appiconset/icon-dark-1024.png    (不透明)
  Sources/Assets.xcassets/AppIcon.appiconset/icon-tinted-1024.png  (透明底灰度)
"""

import math
import os
import struct
import zlib

SIZE = 1024
SS = 2  # 超采样倍数：2048² 内部缓冲，最后 2×2 平均到 1024

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "Sources/Assets.xcassets/AppIcon.appiconset")

W = SIZE * SS


def blank(alpha=0):
    return bytearray([0, 0, 0, alpha] * (W * W))


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def fill_gradient(buf, top, bottom):
    for y in range(W):
        color = lerp(top, bottom, y / (W - 1))
        row = bytes(color + (255,)) * W
        buf[y * W * 4:(y + 1) * W * 4] = row


def fill_rect(buf, x0, y0, x1, y1, color, alpha=255):
    r, g, b = color
    x0, y0 = max(0, int(round(x0))), max(0, int(round(y0)))
    x1, y1 = min(W, int(round(x1))), min(W, int(round(y1)))
    if x1 <= x0 or y1 <= y0:
        return
    row = bytes((r, g, b, alpha)) * (x1 - x0)
    for y in range(y0, y1):
        buf[(y * W + x0) * 4:(y * W + x1) * 4] = row


def blend_span(buf, y, x0, x1, color, alpha):
    """把一条水平 span 以 alpha 合成上去（alpha 0..1）。"""
    if x1 <= x0:
        return
    r, g, b = color
    base = (y * W) * 4
    for x in range(x0, x1):
        i = base + x * 4
        a = alpha
        if a >= 0.999:
            buf[i] = r
            buf[i + 1] = g
            buf[i + 2] = b
            buf[i + 3] = 255
        elif a > 0.002:
            buf[i] = int(buf[i] + (r - buf[i]) * a)
            buf[i + 1] = int(buf[i + 1] + (g - buf[i + 1]) * a)
            buf[i + 2] = int(buf[i + 2] + (b - buf[i + 2]) * a)
            buf[i + 3] = max(buf[i + 3], int(255 * a))


def stroke_polyline(buf, points, width, color, alpha=1.0):
    r = width / 2.0
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        minx = int(math.floor(min(ax, bx) - r - 1))
        maxx = int(math.ceil(max(ax, bx) + r + 1))
        miny = int(math.floor(min(ay, by) - r - 1))
        maxy = int(math.ceil(max(ay, by) + r + 1))
        dx, dy = bx - ax, by - ay
        length2 = dx * dx + dy * dy or 1.0
        for y in range(max(0, miny), min(W, maxy)):
            py = y + 0.5
            for x in range(max(0, minx), min(W, maxx)):
                px = x + 0.5
                t = ((px - ax) * dx + (py - ay) * dy) / length2
                t = 0.0 if t < 0 else (1.0 if t > 1 else t)
                cx, cy = ax + dx * t, ay + dy * t
                d = math.hypot(px - cx, py - cy)
                cover = r + 0.5 - d
                if cover > 0:
                    blend_span(buf, y, x, x + 1, color,
                               alpha * (1.0 if cover >= 1 else cover))


def fill_circle(buf, cx, cy, radius, color, alpha=1.0):
    for y in range(int(cy - radius - 1), int(cy + radius + 2)):
        if not (0 <= y < W):
            continue
        dy = y + 0.5 - cy
        if abs(dy) > radius:
            continue
        half = math.sqrt(max(0.0, radius * radius - dy * dy))
        x0, x1 = int(math.floor(cx - half)), int(math.ceil(cx + half))
        blend_span(buf, y, max(0, x0), min(W, x1), color, alpha)


def downsample(buf):
    out = bytearray()
    for y in range(0, W, SS):
        for x in range(0, W, SS):
            r = g = b = a = 0
            for dy in range(SS):
                for dx in range(SS):
                    i = ((y + dy) * W + (x + dx)) * 4
                    r += buf[i]
                    g += buf[i + 1]
                    b += buf[i + 2]
                    a += buf[i + 3]
            n = SS * SS
            out += bytes((r // n, g // n, b // n, a // n))
    return bytes(out)


def write_png(path, rgba, opaque):
    raw = bytearray()
    channels = 3 if opaque else 4
    stride = SIZE * channels
    for y in range(SIZE):
        raw.append(0)
        row = rgba[y * SIZE * 4:(y + 1) * SIZE * 4]
        if opaque:
            for x in range(SIZE):
                i = x * 4
                raw += bytes((row[i], row[i + 1], row[i + 2]))
        else:
            raw += row

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8,
                                      2 if opaque else 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(png)
    print(f"{os.path.basename(path)}  {len(png)} B")


# 图形几何（1024 坐标系，绘制时乘 SS）
TRACE = [(150, 620), (352, 620), (452, 430), (552, 760), (648, 620), (742, 620)]
LAST_DOT = (846, 620)
DOT_R = 44
STROKE = 76
GRID_Y = (300, 848)
GRID_X = (-4, 1028)


def draw(field_top, field_bottom, grid, trace, dot, opaque, bg_alpha=255,
         grid_alpha=0.12):
    buf = blank(0)
    if bg_alpha:
        fill_gradient(buf, field_top, field_bottom)
        if not opaque:
            # 透明底的彩色占位不会被用到，这里只在需要时抬高 alpha
            for y in range(W):
                for x in range(W):
                    buf[(y * W + x) * 4 + 3] = bg_alpha
    for y in GRID_Y:
        top, bottom = (y - 1.5) * SS, (y + 1.5) * SS
        for row in range(int(top), int(bottom)):
            blend_span(buf, row, 0, W, grid, grid_alpha)
    stroke_polyline(buf, [(x * SS, y * SS) for x, y in TRACE], STROKE * SS, trace)
    fill_circle(buf, LAST_DOT[0] * SS, LAST_DOT[1] * SS, DOT_R * SS, dot)
    return downsample(buf)


def main():
    os.makedirs(OUT, exist_ok=True)

    # 暗色：石墨底，暖橙记录线
    dark = draw((22, 24, 27), (12, 13, 15),
                (240, 238, 232), (255, 106, 51), (255, 106, 51),
                opaque=True, grid_alpha=0.13)
    write_png(os.path.join(OUT, "icon-dark-1024.png"), dark, True)

    # 亮色：纸白底，深橙
    light = draw((252, 249, 243), (233, 227, 214),
                 (30, 30, 33), (198, 74, 27), (198, 74, 27),
                 opaque=True, grid_alpha=0.11)
    write_png(os.path.join(OUT, "icon-light-1024.png"), light, True)

    # 着色：透明底，中性灰，系统会自己上色
    tinted = draw((0, 0, 0), (0, 0, 0), (70, 70, 72), (70, 70, 72), (70, 70, 72),
                  opaque=False, bg_alpha=0, grid_alpha=0.30)
    write_png(os.path.join(OUT, "icon-tinted-1024.png"), tinted, False)


if __name__ == "__main__":
    main()
