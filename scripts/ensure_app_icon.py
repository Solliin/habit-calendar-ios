#!/usr/bin/env python3
"""Generates 1024x1024 iOS 18/26 AppIcon variants (Default, Dark/Glass, Tinted/Clear) in Python stdlib."""
import math
import struct
import zlib
from pathlib import Path

SIZE = 1024


def clamp01(value: float) -> float:
    if value <= 0.0:
        return 0.0
    if value >= 1.0:
        return 1.0
    return value


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp01((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def lerp_rgb(
    c1: tuple[float, float, float],
    c2: tuple[float, float, float],
    t: float,
) -> tuple[float, float, float]:
    t = clamp01(t)
    return (
        c1[0] + (c2[0] - c1[0]) * t,
        c1[1] + (c2[1] - c1[1]) * t,
        c1[2] + (c2[2] - c1[2]) * t,
    )


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack("!I", len(data))
        + tag
        + data
        + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def encode_png(raw: bytearray, has_alpha: bool) -> bytes:
    color_type = 6 if has_alpha else 2
    ihdr = struct.pack("!IIBBBBB", SIZE, SIZE, 8, color_type, 0, 0, 0)
    idat = zlib.compress(raw, level=6)
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", ihdr)
        + png_chunk(b"IDAT", idat)
        + png_chunk(b"IEND", b"")
    )


def render_streak_ring_icon(mode: str) -> bytes:
    """
    Renders Variant 4 ("Кольцо серии"):
    - default: Opaque 24-bit RGB, deep warm graphite (#1A1714) with subtle radial warmth (#241F1A),
      honey-amber open arc (#F0AE3E -> #DC8C1E), warm cream dot (#FAF6EE).
    - dark: Transparent 32-bit RGBA for iOS 18/26 Dark & Liquid Glass plates,
      luminous honey-amber arc (#F4B54A -> #E29424), warm white dot (#FFFDF8).
    - tinted: Transparent 32-bit RGBA pure grayscale for iOS 18/26 Tinted & Clear themes,
      soft light-gray arc (208) and pure white dot (255).
    """
    is_opaque = mode == "default"
    channels = 3 if is_opaque else 4
    row_stride = SIZE * channels + 1

    cx = SIZE * 0.5
    cy = SIZE * 0.5
    ring_r = 292.0
    stroke_half = 48.0
    dot_r = 62.0

    # Gap centered at 45 deg clockwise from 12 o'clock (top-right: -pi/4 in screen coords)
    gap_angle = -math.pi * 0.25
    gap_half = math.radians(34.0)
    cap1_angle = gap_angle + gap_half
    cap2_angle = gap_angle - gap_half

    cap1_x = cx + ring_r * math.cos(cap1_angle)
    cap1_y = cy + ring_r * math.sin(cap1_angle)
    cap2_x = cx + ring_r * math.cos(cap2_angle)
    cap2_y = cy + ring_r * math.sin(cap2_angle)

    dot_x = cx + ring_r * math.cos(gap_angle)
    dot_y = cy + ring_r * math.sin(gap_angle)

    cos_gap = math.cos(gap_angle)
    sin_gap = math.sin(gap_angle)
    cos_gap_half = math.cos(gap_half)

    if mode == "default":
        bg_outer = (26.0, 23.0, 20.0)   # #1A1714
        bg_inner = (36.0, 31.0, 26.0)   # #241F1A
        arc_top = (240.0, 174.0, 62.0)  # #F0AE3E
        arc_bot = (220.0, 140.0, 30.0)  # #DC8C1E
        dot_col = (250.0, 246.0, 238.0) # #FAF6EE
    elif mode == "dark":
        bg_outer = (0.0, 0.0, 0.0)
        bg_inner = (0.0, 0.0, 0.0)
        arc_top = (244.0, 181.0, 74.0)  # #F4B54A
        arc_bot = (226.0, 148.0, 36.0)  # #E29424
        dot_col = (255.0, 253.0, 248.0) # #FFFDF8
    else:  # tinted
        bg_outer = (0.0, 0.0, 0.0)
        bg_inner = (0.0, 0.0, 0.0)
        arc_top = (208.0, 208.0, 208.0)
        arc_bot = (208.0, 208.0, 208.0)
        dot_col = (255.0, 255.0, 255.0)

    outer_bound = ring_r + max(stroke_half, dot_r) + 4.0
    y_min = max(0, int(cy - outer_bound))
    y_max = min(SIZE - 1, int(cy + outer_bound) + 1)

    sqrt = math.sqrt
    raw = bytearray(row_stride * SIZE)

    for y in range(SIZE):
        row_offset = y * row_stride
        raw[row_offset] = 0
        py = y + 0.5
        dy = py - cy
        dy_sq = dy * dy

        t_arc = clamp01((py - (cy - ring_r - stroke_half)) / (2.0 * (ring_r + stroke_half)))
        ar, ag, ab = lerp_rgb(arc_top, arc_bot, t_arc)

        in_glyph_y = y_min <= y <= y_max
        pos = row_offset + 1

        for x in range(SIZE):
            px = x + 0.5
            dx = px - cx
            dist_sq = dx * dx + dy_sq

            if is_opaque:
                radial_t = 1.0 - smoothstep(40.0, 560.0, sqrt(dist_sq))
                br = bg_outer[0] + (bg_inner[0] - bg_outer[0]) * radial_t
                bg = bg_outer[1] + (bg_inner[1] - bg_outer[1]) * radial_t
                bb = bg_outer[2] + (bg_inner[2] - bg_outer[2]) * radial_t
            else:
                br = bg = bb = 0.0

            a_arc = 0.0
            a_dot = 0.0

            if in_glyph_y and dist_sq <= outer_bound * outer_bound:
                r = sqrt(dist_sq)
                # Signed distance to open circular arc with exact round caps
                if r > 1e-6:
                    dot_gap_dir = (dx * cos_gap + dy * sin_gap) / r
                else:
                    dot_gap_dir = 0.0

                if dot_gap_dir <= cos_gap_half:
                    d_arc = abs(r - ring_r) - stroke_half
                else:
                    d_c1 = sqrt((px - cap1_x) ** 2 + (py - cap1_y) ** 2) - stroke_half
                    d_c2 = sqrt((px - cap2_x) ** 2 + (py - cap2_y) ** 2) - stroke_half
                    d_arc = d_c1 if d_c1 < d_c2 else d_c2

                if d_arc < 1.0:
                    a_arc = clamp01(0.5 - d_arc)

                d_dot = sqrt((px - dot_x) ** 2 + (py - dot_y) ** 2) - dot_r
                if d_dot < 1.0:
                    a_dot = clamp01(0.5 - d_dot)

            if is_opaque:
                cr, cg, cb = br, bg, bb
                if a_arc > 0.0:
                    cr += (ar - cr) * a_arc
                    cg += (ag - cg) * a_arc
                    cb += (ab - cb) * a_arc
                if a_dot > 0.0:
                    cr += (dot_col[0] - cr) * a_dot
                    cg += (dot_col[1] - cg) * a_dot
                    cb += (dot_col[2] - cb) * a_dot
                raw[pos] = int(cr + 0.5)
                raw[pos + 1] = int(cg + 0.5)
                raw[pos + 2] = int(cb + 0.5)
            else:
                # Non-premultiplied RGBA with clean edge blend (arc and dot never overlap)
                total_a = a_arc + a_dot * (1.0 - a_arc)
                if total_a > 0.0:
                    w_arc = a_arc * (1.0 - a_dot)
                    w_dot = a_dot
                    w_sum = w_arc + w_dot
                    cr = (ar * w_arc + dot_col[0] * w_dot) / w_sum
                    cg = (ag * w_arc + dot_col[1] * w_dot) / w_sum
                    cb = (ab * w_arc + dot_col[2] * w_dot) / w_sum
                    raw[pos] = int(cr + 0.5)
                    raw[pos + 1] = int(cg + 0.5)
                    raw[pos + 2] = int(cb + 0.5)
                    raw[pos + 3] = int(clamp01(total_a) * 255.0 + 0.5)
                else:
                    raw[pos] = 0
                    raw[pos + 1] = 0
                    raw[pos + 2] = 0
                    raw[pos + 3] = 0

            pos += channels

    return encode_png(raw, has_alpha=not is_opaque)


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    iconset = root / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
    iconset.mkdir(parents=True, exist_ok=True)

    outputs = [
        ("AppIcon.png", "default"),
        ("AppIcon-Dark.png", "dark"),
        ("AppIcon-Tinted.png", "tinted"),
    ]
    for filename, mode in outputs:
        target = iconset / filename
        data = render_streak_ring_icon(mode)
        target.write_bytes(data)
        print(f"Generated {target} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
