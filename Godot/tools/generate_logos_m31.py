#!/usr/bin/env python3
"""Milestone #031 Localized Calligraphic Wordmark Logo Generator.

Renders crisp, transparent high-DPI wordmarks matching Spiritbound's Xianxia ink-and-gold
visual language (zero 'DARK LEGACY' subtext, crisp legibility at both 300x78 and 148x44):
  - Godot/assets/ui/spiritbound_logo_zh.png : Calligraphic '灵契' + vermilion seal stamp '契'
  - Godot/assets/ui/spiritbound_logo_en.png : Refined Cinzel 'SPIRITBOUND' + jade-gold cloud ornament
  - Godot/assets/ui/spiritbound_logo.png    : Mirror of spiritbound_logo_en.png for legacy references
"""

from __future__ import annotations
import os
import shutil
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W = 900
H = 240


def _gold_gradient_image(size: tuple[int, int]) -> Image.Image:
    w, h = size
    grad = Image.new("RGBA", (w, h), (0, 0, 0, 255))
    px = grad.load()
    stops = [
        (0.00, (255, 248, 214)),
        (0.32, (242, 208, 126)),
        (0.62, (206, 158, 72)),
        (1.00, (148, 102, 38)),
    ]
    for y in range(h):
        pos = y / max(1, h - 1)
        col = stops[-1][1]
        for i in range(len(stops) - 1):
            p0, c0 = stops[i]
            p1, c1 = stops[i + 1]
            if p0 <= pos <= p1:
                t = (pos - p0) / max(1e-6, p1 - p0)
                col = (
                    int(round(c0[0] + (c1[0] - c0[0]) * t)),
                    int(round(c0[1] + (c1[1] - c0[1]) * t)),
                    int(round(c0[2] + (c1[2] - c0[2]) * t)),
                )
                break
        for x in range(w):
            px[x, y] = (col[0], col[1], col[2], 255)
    return grad


def _draw_flourish(canvas: Image.Image, y: int, half_span: int) -> None:
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = canvas.size[0] // 2
    # Ink shadow under flourish
    d.line((cx - half_span, y + 2, cx - 22, y + 2), fill=(6, 14, 18, 210), width=5)
    d.line((cx + 22, y + 2, cx + half_span, y + 2), fill=(6, 14, 18, 210), width=5)
    # Brushed antique-gold tapered rules
    d.line((cx - half_span, y, cx - 20, y), fill=(218, 181, 110, 235), width=3)
    d.line((cx + 20, y, cx + half_span, y), fill=(218, 181, 110, 235), width=3)
    # Subtle cloud-scroll curls at tips
    for sign in (-1, 1):
        tx = cx + sign * half_span
        d.arc((tx - 16, y - 10, tx + 16, y + 10), start=0 if sign > 0 else 180, end=180 if sign > 0 else 360, fill=(131, 228, 193, 210), width=3)
    # Central jade-gold diamond emblem
    diamond = [(cx, y - 11), (cx + 14, y), (cx, y + 11), (cx - 14, y)]
    d.polygon(diamond, fill=(131, 228, 193, 240), outline=(245, 216, 142, 255))
    inner = [(cx, y - 5), (cx + 6, y), (cx, y + 5), (cx - 6, y)]
    d.polygon(inner, fill=(255, 246, 212, 255))
    canvas.alpha_composite(layer)


def _render_gold_text(
    canvas: Image.Image,
    text: str,
    font: ImageFont.FreeTypeFont,
    center_x: int,
    center_y: int,
    letter_spacing: int = 0,
    stroke_width: int = 8,
) -> tuple[int, int, int, int]:
    # Measure per-glyph layout when custom letter spacing is used
    if letter_spacing == 0:
        bbox = font.getbbox(text)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        x0 = center_x - tw // 2 - bbox[0]
        y0 = center_y - th // 2 - bbox[1]
        placements = [(text, x0, y0)]
        bounds = (center_x - tw // 2, center_y - th // 2, center_x + tw // 2, center_y + th // 2)
    else:
        glyphs = list(text)
        widths = [int(round(font.getlength(ch))) for ch in glyphs]
        total_w = sum(widths) + letter_spacing * max(0, len(glyphs) - 1)
        ref_bbox = font.getbbox(text)
        th = ref_bbox[3] - ref_bbox[1]
        cur_x = center_x - total_w // 2
        y0 = center_y - th // 2 - ref_bbox[1]
        placements = []
        for ch, gw in zip(glyphs, widths):
            placements.append((ch, cur_x, y0))
            cur_x += gw + letter_spacing
        bounds = (center_x - total_w // 2, center_y - th // 2, center_x + total_w // 2, center_y + th // 2)

    # 1. Soft dark ink drop shadow for strong figure-ground separation over painted maps
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    for txt, px, py in placements:
        sd.text((px, py + 7), txt, font=font, fill=(4, 10, 14, 220), stroke_width=stroke_width + 3, stroke_fill=(4, 10, 14, 220))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=6))
    canvas.alpha_composite(shadow)

    # 2. Crisp dark ink outline
    outline = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    od = ImageDraw.Draw(outline)
    for txt, px, py in placements:
        od.text((px, py), txt, font=font, fill=(10, 20, 26, 255), stroke_width=stroke_width, stroke_fill=(10, 20, 26, 255))
    canvas.alpha_composite(outline)

    # 3. Brushed antique-gold gradient fill masked by the crisp glyph alpha
    mask = Image.new("L", canvas.size, 0)
    md = ImageDraw.Draw(mask)
    for txt, px, py in placements:
        md.text((px, py), txt, font=font, fill=255)

    # Build gradient matched to the vertical text span so the metallic gleam sits across the letters
    full_grad = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    text_h = max(16, bounds[3] - bounds[1])
    band_grad = _gold_gradient_image((canvas.size[0], text_h))
    full_grad.paste(band_grad, (0, bounds[1]))
    gold_text = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    gold_text.paste(full_grad, (0, 0), mask)
    canvas.alpha_composite(gold_text)

    # 4. Subtle top specular rim highlight
    rim = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    rd = ImageDraw.Draw(rim)
    for txt, px, py in placements:
        rd.text((px, py - 2), txt, font=font, fill=(255, 250, 228, 72))
    rim_clipped = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    rim_clipped.paste(rim, (0, 0), mask)
    canvas.alpha_composite(rim_clipped)

    return bounds


def generate_zh_logo(font_zh_path: str, out_path: str) -> None:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # Subtle warm jade halo behind the calligraphy
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((W * 0.5 - 240, 28, W * 0.5 + 240, H - 36), fill=(110, 206, 178, 36))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=28))
    canvas.alpha_composite(glow)

    font_main = ImageFont.truetype(font_zh_path, 152)
    bounds = _render_gold_text(canvas, "灵契", font_main, center_x=W // 2 - 22, center_y=102, letter_spacing=32, stroke_width=10)

    # Traditional vermilion seal stamp (印章) '契' on the right
    seal_size = 64
    sx = bounds[2] + 24
    sy = bounds[3] - seal_size + 4
    seal = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(seal)
    # Dark backing shadow
    sd.rounded_rectangle((sx - 3, sy - 3, sx + seal_size + 3, sy + seal_size + 3), radius=10, fill=(10, 14, 18, 220))
    # Vermilion lacquer body
    sd.rounded_rectangle((sx, sy, sx + seal_size, sy + seal_size), radius=8, fill=(178, 42, 34, 245), outline=(244, 212, 142, 235), width=3)
    # Inner fine carved frame
    sd.rounded_rectangle((sx + 5, sy + 5, sx + seal_size - 5, sy + seal_size - 5), radius=4, outline=(255, 228, 204, 175), width=2)
    seal_font = ImageFont.truetype(font_zh_path, 42)
    sb = seal_font.getbbox("契")
    sw = sb[2] - sb[0]
    sh = sb[3] - sb[1]
    sd.text((sx + (seal_size - sw) // 2 - sb[0], sy + (seal_size - sh) // 2 - sb[1]), "契", font=seal_font, fill=(255, 244, 228, 250))
    canvas.alpha_composite(seal)

    _draw_flourish(canvas, y=206, half_span=255)
    canvas.save(out_path, format="PNG", optimize=True)
    print(f"GENERATED {os.path.basename(out_path):26s} {canvas.size[0]}x{canvas.size[1]}")


def generate_en_logo(font_en_path: str, out_path: str) -> None:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # Subtle warm gold-jade halo behind lettering
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((W * 0.5 - 360, 42, W * 0.5 + 360, H - 52), fill=(131, 214, 186, 30))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=28))
    canvas.alpha_composite(glow)

    font_main = ImageFont.truetype(font_en_path, 96)
    _render_gold_text(canvas, "SPIRITBOUND", font_main, center_x=W // 2, center_y=102, letter_spacing=6, stroke_width=8)
    _draw_flourish(canvas, y=188, half_span=335)
    canvas.save(out_path, format="PNG", optimize=True)
    print(f"GENERATED {os.path.basename(out_path):26s} {canvas.size[0]}x{canvas.size[1]}")


def main() -> None:
    godot_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    fonts_dir = os.path.join(godot_dir, "assets", "fonts")
    ui_dir = os.path.join(godot_dir, "assets", "ui")
    os.makedirs(ui_dir, exist_ok=True)

    zh_font = os.path.join(fonts_dir, "LXGWWenKai-Medium.ttf")
    en_font = os.path.join(fonts_dir, "Cinzel-SemiBold.ttf")

    zh_out = os.path.join(ui_dir, "spiritbound_logo_zh.png")
    en_out = os.path.join(ui_dir, "spiritbound_logo_en.png")
    legacy_out = os.path.join(ui_dir, "spiritbound_logo.png")

    generate_zh_logo(zh_font, zh_out)
    generate_en_logo(en_font, en_out)
    shutil.copyfile(en_out, legacy_out)
    print(f"SYNCED    {os.path.basename(legacy_out):26s} <- spiritbound_logo_en.png")


if __name__ == "__main__":
    main()
