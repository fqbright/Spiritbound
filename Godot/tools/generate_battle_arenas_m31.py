#!/usr/bin/env python3
"""Milestone #031 Horizon-Grounded Xianxia Battle Arena Generator.

Generates 5 distinct painterly ink-wash & jade-gold portrait battle arenas (780x1688 JPEG)
with the horizon line cleanly grounded at y ~40% (between enemy feet and hero feet),
a calm receding perspective ground plane in the foreground, layered misty mountains,
and biome-specific Xianxia silhouettes (zero top-down maps, zero Western castles):
  0. battle_arena_0.jpg - Misty Bamboo Clearing (翠竹幽径)
  1. battle_arena_1.jpg - Jade Temple Courtyard (青玉古庭)
  2. battle_arena_2.jpg - Cloud-Sea Cliff Bridge (云海仙桥)
  3. battle_arena_3.jpg - Crimson Demon Pagoda (赤煞魔塔)
  4. battle_arena_4.jpg - Celestial Summit Altar (天道仙台)
"""

from __future__ import annotations
import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter

W = 780
H = 1688
HORIZON_Y = int(H * 0.40)  # 675 px — cleanly between enemy feet and hero feet


def _lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def _lerp_rgb(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    return (
        int(round(_lerp(c1[0], c2[0], t))),
        int(round(_lerp(c1[1], c2[1], t))),
        int(round(_lerp(c1[2], c2[2], t))),
    )


def _vertical_gradient(w: int, h: int, stops: list[tuple[float, tuple[int, int, int]]]) -> Image.Image:
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        pos = y / max(1, h - 1)
        c = stops[-1][1]
        for i in range(len(stops) - 1):
            p0, c0 = stops[i]
            p1, c1 = stops[i + 1]
            if p0 <= pos <= p1:
                local_t = (pos - p0) / max(1e-6, p1 - p0)
                c = _lerp_rgb(c0, c1, local_t)
                break
        for x in range(w):
            px[x, y] = c
    return img


def _add_radial_glow(
    base: Image.Image,
    cx: float,
    cy: float,
    radius_x: float,
    radius_y: float,
    color: tuple[int, int, int],
    max_alpha: int,
) -> None:
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    steps = 28
    for i in range(steps, 0, -1):
        frac = i / steps
        a = int(round(max_alpha * ((1.0 - frac) ** 1.9)))
        if a <= 0:
            continue
        rx = radius_x * frac
        ry = radius_y * frac
        draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=(color[0], color[1], color[2], a))
    layer = layer.filter(ImageFilter.GaussianBlur(radius=18))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _draw_mountain_range(
    base: Image.Image,
    y_base: int,
    amplitude: float,
    color: tuple[int, int, int],
    alpha: int,
    seed: int,
    peaks: int = 5,
    blur: float = 3.0,
) -> None:
    rng = random.Random(seed)
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    # Clip cleanly at HORIZON_Y so mountain silhouettes sit grounded on the horizon plane
    bottom_y = max(HORIZON_Y, y_base)
    pts: list[tuple[float, float]] = [(0, bottom_y)]
    # Compose layered asymmetric Xianxia karst peaks
    peak_centers = [rng.uniform(-0.08, 1.08) for _ in range(peaks + 2)]
    peak_widths = [rng.uniform(0.08, 0.22) for _ in range(peaks + 2)]
    peak_heights = [amplitude * rng.uniform(0.45, 1.05) for _ in range(peaks + 2)]
    for x in range(0, W + 8, 6):
        nx = x / W
        edge_lift = 0.62 + 0.38 * abs(nx - 0.5) * 2.0
        h_val = 0.0
        for pc, pw, ph in zip(peak_centers, peak_widths, peak_heights):
            d = (nx - pc) / pw
            h_val = max(h_val, ph * math.exp(-d * d * 1.45))
        # Subtle ink-brush rocky ridge modulation
        ridge = (
            math.sin(nx * 19.0 + seed) * (amplitude * 0.05)
            + math.sin(nx * 41.0 + seed * 1.7) * (amplitude * 0.025)
        )
        y = bottom_y - max(6.0, h_val * edge_lift + ridge)
        pts.append((x, y))
    pts.append((W, bottom_y))
    draw.polygon(pts, fill=(color[0], color[1], color[2], alpha))
    if blur > 0:
        layer = layer.filter(ImageFilter.GaussianBlur(radius=blur))
    # Mask strictly above HORIZON_Y + 6 so no blurred mountain skirt leaks onto the foreground floor
    mask = Image.new("L", base.size, 0)
    md = ImageDraw.Draw(mask)
    md.rectangle((0, 0, W, HORIZON_Y + 4), fill=255)
    clipped = Image.new("RGBA", base.size, (0, 0, 0, 0))
    clipped.paste(layer, (0, 0), mask)
    base.paste(Image.alpha_composite(base.convert("RGBA"), clipped).convert("RGB"))


def _draw_mist_band(
    base: Image.Image,
    y_center: int,
    thickness: int,
    color: tuple[int, int, int],
    alpha: int,
    seed: int,
) -> None:
    rng = random.Random(seed)
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    for _ in range(18):
        cx = rng.uniform(-80, W + 80)
        cy = y_center + rng.uniform(-thickness * 0.35, thickness * 0.35)
        rx = rng.uniform(140, 320)
        ry = rng.uniform(thickness * 0.25, thickness * 0.65)
        a = int(alpha * rng.uniform(0.35, 0.85))
        draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=(color[0], color[1], color[2], a))
    layer = layer.filter(ImageFilter.GaussianBlur(radius=34))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _draw_perspective_ground(
    base: Image.Image,
    horizon_y: int,
    line_color: tuple[int, int, int],
    line_alpha: int,
    tile_mode: str,
    ring_color: tuple[int, int, int] | None = None,
) -> None:
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    vx, vy = W * 0.5, float(horizon_y - 24)

    # Receding radial floor rays cleanly clipped to y >= horizon_y (starting below the horizon mist)
    if tile_mode in ("courtyard", "bridge", "pagoda", "altar"):
        ray_count = 9 if tile_mode != "bridge" else 7
        for i in range(ray_count):
            frac = (i / (ray_count - 1)) * 2.0 - 1.0  # -1..1
            spread = 1.55 if tile_mode != "bridge" else 0.95
            bx = W * 0.5 + frac * W * spread
            # Compute intersection at y = horizon_y + 18 so lines emerge gently out of the mist
            y_start = horizon_y + 18
            t_start = (y_start - vy) / max(1.0, H - vy)
            sx = _lerp(vx, bx, t_start)
            a = int(line_alpha * (1.0 - 0.35 * abs(frac)))
            draw.line((sx, y_start, bx, H), fill=(line_color[0], line_color[1], line_color[2], a), width=2)

    # Perspective-foreshortened horizontal stone bands
    rows = 12 if tile_mode != "clearing" else 7
    for r in range(1, rows + 1):
        t = (r / rows) ** 2.15
        y = int(round(_lerp(horizon_y + 6, H - 40, t)))
        a = int(line_alpha * (0.28 + 0.72 * t) * (0.55 if tile_mode == "clearing" else 1.0))
        draw.line((0, y, W, y), fill=(line_color[0], line_color[1], line_color[2], a), width=2 if t > 0.35 else 1)

    # Central arena ground ring / ceremonial formation circle in perspective (ellipse)
    if ring_color is not None:
        cy = int(horizon_y + (H - horizon_y) * 0.28)
        for rx, ry, a, w in [(290, 62, 52, 3), (245, 50, 36, 2), (175, 34, 28, 2)]:
            draw.ellipse((W * 0.5 - rx, cy - ry, W * 0.5 + rx, cy + ry), outline=(ring_color[0], ring_color[1], ring_color[2], a), width=w)

    layer = layer.filter(ImageFilter.GaussianBlur(radius=1.2))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _draw_pagoda_silhouette(
    draw: ImageDraw.ImageDraw,
    cx: float,
    base_y: float,
    scale: float,
    tiers: int,
    fill: tuple[int, int, int, int],
    eave_glow: tuple[int, int, int, int] | None = None,
) -> None:
    y = base_y
    for t in range(tiers):
        shrink = 1.0 - t * 0.14
        bw = 110 * scale * shrink
        th = 42 * scale * (0.94 ** t)
        # Body wall
        draw.rectangle((cx - bw * 0.55, y - th, cx + bw * 0.55, y), fill=fill)
        # Upturned Xianxia curved roof eaves
        roof = [
            (cx - bw * 0.92, y - th + 6 * scale),
            (cx - bw * 0.62, y - th - 12 * scale),
            (cx + bw * 0.62, y - th - 12 * scale),
            (cx + bw * 0.92, y - th + 6 * scale),
            (cx + bw * 0.65, y - th + 10 * scale),
            (cx - bw * 0.65, y - th + 10 * scale),
        ]
        draw.polygon(roof, fill=fill)
        if eave_glow is not None:
            draw.rectangle((cx - bw * 0.22, y - th * 0.72, cx + bw * 0.22, y - th * 0.25), fill=eave_glow)
        y -= th * 1.05
    # Spire finial
    draw.polygon([(cx, y - 48 * scale), (cx - 8 * scale, y), (cx + 8 * scale, y)], fill=fill)


def _draw_bamboo_framing(base: Image.Image, seed: int) -> None:
    rng = random.Random(seed)
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    # Left and right framing bamboo stalks (keeps center open for combat silhouettes)
    stalk_xs = [28, 66, 108, 142, W - 140, W - 102, W - 62, W - 26]
    for idx, bx in enumerate(stalk_xs):
        lean = rng.uniform(-22, 22)
        thickness = rng.randint(8, 15) if idx in (0, 1, 6, 7) else rng.randint(5, 9)
        alpha = 185 if idx in (0, 1, 6, 7) else 115
        col = (12, 34, 30, alpha)
        top_y = rng.randint(20, 160)
        bot_y = HORIZON_Y + rng.randint(120, 340)
        segs = 9
        for s in range(segs):
            t0 = s / segs
            t1 = (s + 1) / segs
            x0 = bx + lean * t0
            y0 = _lerp(bot_y, top_y, t0)
            x1 = bx + lean * t1
            y1 = _lerp(bot_y, top_y, t1)
            draw.line((x0, y0, x1, y1), fill=col, width=thickness)
            # Bamboo node ring
            draw.line((x1 - thickness * 0.7, y1, x1 + thickness * 0.7, y1), fill=(36, 76, 62, alpha), width=2)
            # Delicate tapered bamboo leaves near upper segments
            if s >= 3:
                dir_sign = 1 if bx < W * 0.5 else -1
                for _ in range(3):
                    lx = x1 + dir_sign * rng.uniform(12, 68)
                    ly = y1 + rng.uniform(-24, 34)
                    draw.polygon(
                        [(x1, y1), (x1 + (lx - x1) * 0.5, y1 - 5), (lx, ly), (x1 + (lx - x1) * 0.45, y1 + 5)],
                        fill=(20, 54, 44, int(alpha * 0.82)),
                    )
    layer = layer.filter(ImageFilter.GaussianBlur(radius=1.0))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _add_fireflies_or_embers(
    base: Image.Image,
    count: int,
    color: tuple[int, int, int],
    seed: int,
    y_min: int = 120,
    y_max: int = 1100,
) -> None:
    rng = random.Random(seed)
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    for _ in range(count):
        x = rng.uniform(24, W - 24)
        y = rng.uniform(y_min, y_max)
        r = rng.uniform(2.0, 5.5)
        a = rng.randint(70, 190)
        draw.ellipse((x - r * 2.4, y - r * 2.4, x + r * 2.4, y + r * 2.4), fill=(color[0], color[1], color[2], a // 3))
        draw.ellipse((x - r, y - r, x + r, y + r), fill=(min(255, color[0] + 40), min(255, color[1] + 40), min(255, color[2] + 30), a))
    layer = layer.filter(ImageFilter.GaussianBlur(radius=1.5))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _add_bottom_and_edge_vignette(base: Image.Image) -> None:
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    # Soft darkened bottom band so the player hand cards read cleanly
    y_start = int(H * 0.68)
    for y in range(y_start, H):
        t = max(0.0, (y - y_start) / max(1, H - y_start))
        a = int(round(145 * (t ** 1.45)))
        draw.line((0, y, W, y), fill=(4, 10, 14, a))
    # Subtle top atmospheric darken for battle HUD header contrast
    for y in range(0, 190):
        t = 1.0 - (y / 190.0)
        a = int(round(105 * (t ** 1.6)))
        draw.line((0, y, W, y), fill=(4, 10, 14, a))
    base.paste(Image.alpha_composite(base.convert("RGBA"), layer).convert("RGB"))


def _build_arena_0() -> Image.Image:
    """Misty Bamboo Clearing (翠竹幽径) — emerald mist, moonlight, bamboo grove."""
    img = _vertical_gradient(
        W,
        H,
        [
            (0.00, (9, 24, 28)),
            (0.24, (19, 52, 52)),
            (0.39, (46, 98, 86)),
            (0.41, (22, 48, 42)),
            (0.66, (12, 28, 26)),
            (1.00, (6, 14, 16)),
        ],
    )
    _add_radial_glow(img, W * 0.50, HORIZON_Y - 190, 260, 210, (168, 240, 212), 110)
    # Pale jade moon
    moon = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(moon).ellipse((W * 0.5 - 58, HORIZON_Y - 248, W * 0.5 + 58, HORIZON_Y - 132), fill=(224, 250, 236, 175))
    moon = moon.filter(ImageFilter.GaussianBlur(radius=3))
    img.paste(Image.alpha_composite(img.convert("RGBA"), moon).convert("RGB"))

    _draw_mountain_range(img, HORIZON_Y - 20, 130, (24, 58, 56), 175, seed=101, blur=5.0)
    _draw_mountain_range(img, HORIZON_Y + 4, 85, (14, 38, 36), 215, seed=102, blur=2.5)
    _draw_mist_band(img, HORIZON_Y, 150, (145, 224, 198), 100, seed=103)
    _draw_perspective_ground(img, HORIZON_Y, (98, 178, 148), 46, "clearing", ring_color=(126, 224, 186))
    _draw_bamboo_framing(img, seed=104)
    _add_fireflies_or_embers(img, 36, (162, 252, 206), seed=105, y_min=220, y_max=1120)
    _add_bottom_and_edge_vignette(img)
    return img


def _build_arena_1() -> Image.Image:
    """Jade Temple Courtyard (青玉古庭) — jade flagstones, curved temple eaves, warm gold lanterns."""
    img = _vertical_gradient(
        W,
        H,
        [
            (0.00, (12, 22, 34)),
            (0.24, (24, 48, 62)),
            (0.39, (68, 108, 106)),
            (0.41, (26, 46, 52)),
            (0.68, (14, 28, 34)),
            (1.00, (7, 15, 20)),
        ],
    )
    _add_radial_glow(img, W * 0.50, HORIZON_Y - 130, 310, 200, (230, 206, 142), 95)
    _draw_mountain_range(img, HORIZON_Y - 10, 140, (28, 52, 66), 170, seed=201, blur=5.0)
    # Distant Xianxia temple pavilion silhouettes flanking the courtyard
    arch = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ad = ImageDraw.Draw(arch)
    _draw_pagoda_silhouette(ad, W * 0.20, HORIZON_Y + 8, 0.95, 2, (16, 32, 42, 220), (242, 198, 110, 155))
    _draw_pagoda_silhouette(ad, W * 0.80, HORIZON_Y + 8, 0.95, 2, (16, 32, 42, 220), (242, 198, 110, 155))
    # Central sanctuary gate silhouette on the horizon
    _draw_pagoda_silhouette(ad, W * 0.50, HORIZON_Y + 4, 0.72, 2, (22, 42, 54, 175), (246, 212, 134, 145))
    arch = arch.filter(ImageFilter.GaussianBlur(radius=1.5))
    img.paste(Image.alpha_composite(img.convert("RGBA"), arch).convert("RGB"))

    _draw_mist_band(img, HORIZON_Y + 6, 130, (152, 216, 204), 92, seed=202)
    _draw_perspective_ground(img, HORIZON_Y, (130, 190, 178), 54, "courtyard", ring_color=(218, 181, 110))
    # Warm courtyard lanterns on edges
    _add_radial_glow(img, 92, HORIZON_Y + 48, 80, 80, (248, 198, 102), 105)
    _add_radial_glow(img, W - 92, HORIZON_Y + 48, 80, 80, (248, 198, 102), 105)
    _add_fireflies_or_embers(img, 24, (245, 210, 128), seed=203, y_min=260, y_max=1040)
    _add_bottom_and_edge_vignette(img)
    return img


def _build_arena_2() -> Image.Image:
    """Cloud-Sea Cliff Bridge (云海仙桥) — luminous sea of clouds, soaring spires, jade stone bridge."""
    img = _vertical_gradient(
        W,
        H,
        [
            (0.00, (14, 24, 46)),
            (0.22, (36, 58, 92)),
            (0.39, (112, 144, 172)),
            (0.41, (38, 56, 78)),
            (0.68, (18, 30, 46)),
            (1.00, (8, 14, 24)),
        ],
    )
    _add_radial_glow(img, W * 0.50, HORIZON_Y - 140, 340, 220, (198, 228, 252), 125)
    _draw_mountain_range(img, HORIZON_Y - 35, 195, (44, 68, 98), 165, seed=301, peaks=6, blur=4.0)
    _draw_mountain_range(img, HORIZON_Y - 5, 130, (28, 46, 72), 200, seed=302, peaks=5, blur=2.0)
    # Sea of clouds billowing across the horizon
    _draw_mist_band(img, HORIZON_Y - 12, 180, (206, 228, 246), 130, seed=303)
    _draw_mist_band(img, HORIZON_Y + 55, 130, (150, 188, 218), 95, seed=304)

    # Jade bridge perspective deck & side balustrades
    bridge = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bridge)
    bd.polygon([(W * 0.34, HORIZON_Y + 2), (W * 0.66, HORIZON_Y + 2), (W + 120, H), (-120, H)], fill=(22, 38, 54, 195))
    # Stone rail posts receding toward horizon
    for side in (-1, 1):
        p_top = (W * 0.5 + side * W * 0.17, HORIZON_Y + 2)
        p_bot = (W * 0.5 + side * (W * 0.58), H)
        bd.line((p_top, p_bot), fill=(158, 208, 216, 120), width=5)
        for i in range(1, 8):
            t = (i / 8.0) ** 1.9
            px = _lerp(p_top[0], p_bot[0], t)
            py = _lerp(p_top[1], p_bot[1], t)
            ph = _lerp(14, 72, t)
            pw = _lerp(4, 16, t)
            bd.rectangle((px - pw * 0.5, py - ph, px + pw * 0.5, py), fill=(42, 68, 86, 215))
            bd.ellipse((px - pw * 0.6, py - ph - pw * 0.6, px + pw * 0.6, py - ph + pw * 0.6), fill=(198, 232, 236, 165))
    bridge = bridge.filter(ImageFilter.GaussianBlur(radius=1.0))
    img.paste(Image.alpha_composite(img.convert("RGBA"), bridge).convert("RGB"))

    _draw_perspective_ground(img, HORIZON_Y, (156, 206, 224), 56, "bridge", ring_color=(138, 224, 212))
    _add_fireflies_or_embers(img, 28, (186, 236, 255), seed=305, y_min=160, y_max=1080)
    _add_bottom_and_edge_vignette(img)
    return img


def _build_arena_3() -> Image.Image:
    """Crimson Demon Pagoda (赤煞魔塔) — blood-moon sky, tiered crimson pagoda, obsidian terrace."""
    img = _vertical_gradient(
        W,
        H,
        [
            (0.00, (24, 8, 14)),
            (0.24, (64, 18, 24)),
            (0.39, (124, 42, 34)),
            (0.41, (44, 16, 20)),
            (0.68, (22, 11, 16)),
            (1.00, (10, 6, 10)),
        ],
    )
    _add_radial_glow(img, W * 0.50, HORIZON_Y - 175, 275, 220, (242, 92, 66), 125)
    # Crimson eclipse moon
    moon = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    md = ImageDraw.Draw(moon)
    md.ellipse((W * 0.5 - 74, HORIZON_Y - 245, W * 0.5 + 74, HORIZON_Y - 97), fill=(246, 116, 78, 185))
    md.ellipse((W * 0.5 - 58, HORIZON_Y - 229, W * 0.5 + 58, HORIZON_Y - 113), fill=(52, 12, 18, 165))
    moon = moon.filter(ImageFilter.GaussianBlur(radius=3))
    img.paste(Image.alpha_composite(img.convert("RGBA"), moon).convert("RGB"))

    _draw_mountain_range(img, HORIZON_Y - 12, 155, (48, 16, 22), 195, seed=401, peaks=6, blur=3.5)
    # Towering Xianxia demon pagoda rising behind the horizon
    pag = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pag)
    _draw_pagoda_silhouette(pd, W * 0.50, HORIZON_Y + 12, 1.35, 4, (26, 10, 14, 232), (252, 134, 62, 185))
    _draw_pagoda_silhouette(pd, W * 0.14, HORIZON_Y + 18, 0.72, 2, (22, 9, 13, 210), (240, 108, 52, 140))
    _draw_pagoda_silhouette(pd, W * 0.86, HORIZON_Y + 18, 0.72, 2, (22, 9, 13, 210), (240, 108, 52, 140))
    pag = pag.filter(ImageFilter.GaussianBlur(radius=1.2))
    img.paste(Image.alpha_composite(img.convert("RGBA"), pag).convert("RGB"))

    _draw_mist_band(img, HORIZON_Y + 6, 140, (198, 72, 54), 92, seed=402)
    _draw_perspective_ground(img, HORIZON_Y, (186, 86, 66), 54, "pagoda", ring_color=(244, 124, 72))
    _add_fireflies_or_embers(img, 44, (255, 138, 66), seed=403, y_min=180, y_max=1180)
    _add_bottom_and_edge_vignette(img)
    return img


def _build_arena_4() -> Image.Image:
    """Celestial Summit Altar (天道仙台) — golden Dao halo, floating peaks, jade-gold summit altar."""
    img = _vertical_gradient(
        W,
        H,
        [
            (0.00, (14, 16, 36)),
            (0.22, (34, 38, 72)),
            (0.39, (124, 106, 82)),
            (0.41, (38, 38, 54)),
            (0.68, (18, 22, 34)),
            (1.00, (8, 11, 18)),
        ],
    )
    _add_radial_glow(img, W * 0.50, HORIZON_Y - 170, 340, 260, (252, 214, 128), 135)

    # Golden Dao celestial rings behind the summit
    halo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(halo)
    cx, cy = W * 0.5, HORIZON_Y - 170
    for r, a, w in [(195, 86, 4), (150, 115, 3), (105, 92, 2)]:
        hd.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(248, 212, 124, a), width=w)
    # 8 subtle cardinal Bagua radial rays
    for k in range(8):
        ang = k * (math.pi / 4.0)
        hd.line(
            (cx + math.cos(ang) * 108, cy + math.sin(ang) * 108, cx + math.cos(ang) * 215, cy + math.sin(ang) * 215),
            fill=(248, 216, 136, 72),
            width=2,
        )
    halo = halo.filter(ImageFilter.GaussianBlur(radius=1.5))
    img.paste(Image.alpha_composite(img.convert("RGBA"), halo).convert("RGB"))

    _draw_mountain_range(img, HORIZON_Y - 22, 165, (38, 42, 68), 185, seed=501, peaks=6, blur=3.5)
    _draw_mist_band(img, HORIZON_Y, 155, (238, 214, 158), 108, seed=502)
    _draw_perspective_ground(img, HORIZON_Y, (218, 186, 118), 58, "altar", ring_color=(248, 214, 126))
    _add_fireflies_or_embers(img, 42, (255, 224, 138), seed=503, y_min=120, y_max=1140)
    _add_bottom_and_edge_vignette(img)
    return img


def main() -> None:
    godot_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    out_dir = os.path.join(godot_dir, "assets", "backgrounds")
    os.makedirs(out_dir, exist_ok=True)

    builders = [
        ("battle_arena_0.jpg", _build_arena_0),
        ("battle_arena_1.jpg", _build_arena_1),
        ("battle_arena_2.jpg", _build_arena_2),
        ("battle_arena_3.jpg", _build_arena_3),
        ("battle_arena_4.jpg", _build_arena_4),
    ]
    for fname, fn in builders:
        img = fn()
        out_path = os.path.join(out_dir, fname)
        img.save(out_path, format="JPEG", quality=90, optimize=True)
        sz_kb = os.path.getsize(out_path) / 1024.0
        print(f"GENERATED {fname:20s} {img.size[0]}x{img.size[1]} ({sz_kb:.1f} KiB)")


if __name__ == "__main__":
    main()
