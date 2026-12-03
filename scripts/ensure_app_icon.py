#!/usr/bin/env python3
"""Generates a 1024x1024 opaque RGB AppIcon.png in Warm Soft Minimalism style using Python stdlib only."""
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


def dist_segment_sq(
    px: float, py: float, ax: float, ay: float, vx: float, vy: float, v_len_sq: float
) -> float:
    wx = px - ax
    wy = py - ay
    c1 = vx * wx + vy * wy
    if c1 <= 0.0:
        return wx * wx + wy * wy
    if v_len_sq <= c1:
        dx = px - (ax + vx)
        dy = py - (ay + vy)
        return dx * dx + dy * dy
    t = c1 / v_len_sq
    dx = px - (ax + t * vx)
    dy = py - (ay + t * vy)
    return dx * dx + dy * dy


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack("!I", len(data))
        + tag
        + data
        + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def render_icon_png() -> bytes:
    # Warm Soft Minimalism palette
    bg_top = (253.0, 251.0, 246.0)      # #FDFBF6 warm cream
    bg_bottom = (248.0, 234.0, 200.0)   # #F8EAC8 soft butter
    badge_top = (239.0, 173.0, 66.0)    # #EFAD42 luminous warm honey
    badge_bottom = (218.0, 141.0, 31.0) # #DA8D1F rich honey amber
    shadow_col = (188.0, 128.0, 44.0)   # warm amber shadow tint
    white = (255.0, 255.0, 255.0)

    cx = SIZE * 0.5
    cy = SIZE * 0.5
    badge_r = 326.0
    shadow_cy = cy + 20.0
    shadow_outer = badge_r + 54.0
    shadow_outer_sq = shadow_outer * shadow_outer
    badge_inner_safe = badge_r - 2.0

    # Optically centered crisp rounded checkmark inside the badge
    ax1, ay1 = 368.0, 524.0
    bx1, by1 = 466.0, 622.0
    bx2, by2 = 660.0, 420.0
    vx1, vy1 = bx1 - ax1, by1 - ay1
    v1_len_sq = vx1 * vx1 + vy1 * vy1
    vx2, vy2 = bx2 - bx1, by2 - by1
    v2_len_sq = vx2 * vx2 + vy2 * vy2
    chk_r = 43.0
    chk_r_outer_sq = (chk_r + 1.5) * (chk_r + 1.5)

    # Bounding boxes for fast C-speed row/span fills
    y_effect_min = max(0, int(min(cy - badge_r - 6, shadow_cy - shadow_outer - 2)))
    y_effect_max = min(SIZE - 1, int(max(cy + badge_r + 6, shadow_cy + shadow_outer + 2)))
    chk_x_min = int(min(ax1, bx1, bx2) - chk_r - 3)
    chk_x_max = int(max(ax1, bx1, bx2) + chk_r + 3)
    chk_y_min = int(min(ay1, by1, by2) - chk_r - 3)
    chk_y_max = int(max(ay1, by1, by2) + chk_r + 3)

    sqrt = math.sqrt
    raw = bytearray((SIZE * 3 + 1) * SIZE)
    row_stride = SIZE * 3 + 1

    for y in range(SIZE):
        row_offset = y * row_stride
        raw[row_offset] = 0  # PNG filter type 0 (None)
        py = y + 0.5
        t_bg = py / SIZE
        bg_r, bg_g, bg_b = lerp_rgb(bg_top, bg_bottom, t_bg)
        bg_px = bytes((int(bg_r + 0.5), int(bg_g + 0.5), int(bg_b + 0.5)))

        if y < y_effect_min or y > y_effect_max:
            raw[row_offset + 1 : row_offset + row_stride] = bg_px * SIZE
            continue

        # Subtle vertical honey gradient inside the badge
        t_badge = clamp01((py - (cy - badge_r)) / (2.0 * badge_r))
        bd_r, bd_g, bd_b = lerp_rgb(badge_top, badge_bottom, t_badge)
        bd_px = bytes((int(bd_r + 0.5), int(bd_g + 0.5), int(bd_b + 0.5)))

        dy = py - cy
        dy_sq = dy * dy
        sdy = py - shadow_cy
        sdy_sq = sdy * sdy

        # Horizontal extent where shadow or badge can affect pixels on this row
        max_dx_sq = max(
            shadow_outer_sq - sdy_sq,
            (badge_r + 2.0) * (badge_r + 2.0) - dy_sq,
        )
        if max_dx_sq <= 0.0:
            raw[row_offset + 1 : row_offset + row_stride] = bg_px * SIZE
            continue

        span_half = int(sqrt(max_dx_sq)) + 2
        x_start = max(0, int(cx) - span_half)
        x_end = min(SIZE, int(cx) + span_half)

        if x_start > 0:
            raw[row_offset + 1 : row_offset + 1 + x_start * 3] = bg_px * x_start
        if x_end < SIZE:
            tail = SIZE - x_end
            raw[row_offset + 1 + x_end * 3 : row_offset + row_stride] = bg_px * tail

        # Determine solid badge interior span to skip per-pixel math outside checkmark
        in_chk_y = chk_y_min <= y <= chk_y_max
        inner_dx_sq = badge_inner_safe * badge_inner_safe - dy_sq
        if inner_dx_sq > 0.0:
            inner_half = int(sqrt(inner_dx_sq)) - 1
            in_left = max(x_start, int(cx) - inner_half)
            in_right = min(x_end, int(cx) + inner_half)
        else:
            in_left = in_right = x_start

        def render_span(xs: int, xe: int) -> None:
            pos = row_offset + 1 + xs * 3
            for x in range(xs, xe):
                px = x + 0.5
                dx = px - cx
                dist_sq = dx * dx + dy_sq
                r = sqrt(dist_sq)

                # Base background + soft warm ambient shadow under badge
                cr, cg, cb = bg_r, bg_g, bg_b
                if r >= badge_r - 1.0:
                    s_dist_sq = dx * dx + sdy_sq
                    if s_dist_sq < shadow_outer_sq:
                        sr = sqrt(s_dist_sq)
                        if sr > badge_r - 24.0:
                            sh_alpha = (1.0 - smoothstep(badge_r - 24.0, shadow_outer, sr)) * 0.13
                            cr += (shadow_col[0] - cr) * sh_alpha
                            cg += (shadow_col[1] - cg) * sh_alpha
                            cb += (shadow_col[2] - cb) * sh_alpha

                # Centered honey-amber circular badge with crisp anti-aliasing
                d_badge = r - badge_r
                if d_badge < 1.0:
                    a_badge = clamp01(0.5 - d_badge)
                    cr += (bd_r - cr) * a_badge
                    cg += (bd_g - cg) * a_badge
                    cb += (bd_b - cb) * a_badge

                    # Crisp white rounded checkmark inside badge
                    if in_chk_y and chk_x_min <= x <= chk_x_max:
                        d1_sq = dist_segment_sq(px, py, ax1, ay1, vx1, vy1, v1_len_sq)
                        d2_sq = dist_segment_sq(px, py, bx1, by1, vx2, vy2, v2_len_sq)
                        d_min_sq = d1_sq if d1_sq < d2_sq else d2_sq
                        if d_min_sq < chk_r_outer_sq:
                            d_chk = sqrt(d_min_sq) - chk_r
                            if d_chk < 1.0:
                                a_chk = clamp01(0.5 - d_chk)
                                cr += (white[0] - cr) * a_chk
                                cg += (white[1] - cg) * a_chk
                                cb += (white[2] - cb) * a_chk

                raw[pos] = int(cr + 0.5)
                raw[pos + 1] = int(cg + 0.5)
                raw[pos + 2] = int(cb + 0.5)
                pos += 3

        if in_right > in_left:
            render_span(x_start, in_left)
            if in_chk_y:
                c_left = min(in_right, max(in_left, chk_x_min))
                c_right = max(c_left, min(in_right, chk_x_max + 1))
                if c_left > in_left:
                    raw[row_offset + 1 + in_left * 3 : row_offset + 1 + c_left * 3] = bd_px * (c_left - in_left)
                if c_right > c_left:
                    render_span(c_left, c_right)
                if in_right > c_right:
                    raw[row_offset + 1 + c_right * 3 : row_offset + 1 + in_right * 3] = bd_px * (in_right - c_right)
            else:
                raw[row_offset + 1 + in_left * 3 : row_offset + 1 + in_right * 3] = bd_px * (in_right - in_left)
            render_span(in_right, x_end)
        else:
            render_span(x_start, x_end)

    ihdr = struct.pack("!IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    idat = zlib.compress(raw, level=6)
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", ihdr)
        + png_chunk(b"IDAT", idat)
        + png_chunk(b"IEND", b"")
    )


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    target = root / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    data = render_icon_png()
    target.write_bytes(data)
    print(f"Generated {target} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
