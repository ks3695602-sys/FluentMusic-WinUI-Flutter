"""Build FluentMusic Windows icon assets from the raw source artwork.

The source is a 2000x2000 JPEG: a rounded-square red/pink glass icon on a dark
background with a small watermark in the bottom-right corner. This script:
  1. isolates the icon silhouette (drops background, shadow and watermark),
  2. builds an antialiased alpha mask and trims a couple of mixed edge pixels
     so no dark fringe survives on light backgrounds,
  3. exports a 1024px transparent master plus every Windows icon/tile asset.
"""

from __future__ import annotations

import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "app_icon_raw_0.jpg")
OUT_MASTER = os.path.join(HERE, "app_icon_transparent.png")
OUT_PREVIEW = os.path.join(HERE, "preview.png")
ASSETS = os.path.normpath(os.path.join(HERE, "..", "..", "src", "FluentMusic", "Assets"))

# Share of the square canvas occupied by the icon body.
ICON_FILL = 0.92


def build_master() -> Image.Image:
    src = Image.open(RAW).convert("RGB")
    arr = np.asarray(src).astype(np.float32)
    h, w = arr.shape[:2]

    # The backdrop is near-black (max channel <= ~40) and the soft drop shadow
    # peaks around 58; the glass icon itself is much brighter. Thresholding at
    # 85 cleanly drops the shadow (including the wisp at the bottom-right corner).
    bright = arr.max(axis=2)
    raw_mask = bright > 85

    # Keep only the component containing the icon centre (this drops the
    # sparkle watermark in the bottom-right corner and any stray dust).
    labels, count = ndimage.label(raw_mask)
    comp_label = labels[h // 2, w // 2]
    assert comp_label != 0, "centre pixel is not inside the icon"
    comp = labels == comp_label
    print(f"connected components: {count}, kept label {comp_label}")

    ys, xs = np.where(comp)
    x0, x1 = int(xs.min()), int(xs.max())
    y0, y1 = int(ys.min()), int(ys.max())
    print(f"icon bbox: x={x0}..{x1} y={y0}..{y1} ({x1 - x0 + 1}x{y1 - y0 + 1})")

    # Check for holes (pixels inside the silhouette that failed the threshold).
    holes = ndimage.binary_fill_holes(comp) & ~comp
    print(f"hole pixels: {int(holes.sum())}")
    if holes.any():
        comp = comp | holes

    # Trim ~3px of JPEG/background mixed edge, then soften for antialiasing.
    core = ndimage.binary_erosion(comp, structure=np.ones((7, 7), dtype=bool))
    soft = Image.fromarray((core.astype(np.uint8)) * 255, "L").filter(ImageFilter.GaussianBlur(1.1))
    alpha = np.asarray(soft).astype(np.float32) / 255.0
    # Tighten the ramp so the interior is fully opaque and the outside is zero.
    alpha = np.clip((alpha - 0.08) / (0.86 - 0.08), 0.0, 1.0)
    print(f"alpha coverage: opaque={int((alpha >= 0.999).sum())}, partial={int(((alpha > 0) & (alpha < 0.999)).sum())}")

    rgba = np.dstack([arr.astype(np.uint8), (alpha * 255.0 + 0.5).astype(np.uint8)])

    # Crop tightly to the visible silhouette.
    ay, ax = np.where(alpha > 0)
    cx0, cx1 = int(ax.min()), int(ax.max())
    cy0, cy1 = int(ay.min()), int(ay.max())
    icon = Image.fromarray(rgba[cy0:cy1 + 1, cx0:cx1 + 1], "RGBA")
    print(f"cropped icon: {icon.size}")

    # Compose onto a square transparent canvas with a small uniform margin.
    side = max(icon.size)
    canvas_side = int(round(side / ICON_FILL))
    master = Image.new("RGBA", (canvas_side, canvas_side), (0, 0, 0, 0))
    master.alpha_composite(icon, ((canvas_side - side) // 2, (canvas_side - side) // 2))
    return master


def clean_alpha(img: Image.Image) -> Image.Image:
    """Zero out LANCZOS ringing specks and clear RGB under fully transparent pixels."""
    arr = np.asarray(img.convert("RGBA")).copy()
    alpha = arr[:, :, 3]
    alpha[alpha < 4] = 0
    alpha[alpha > 251] = 255
    arr[alpha == 0, :3] = 0
    return Image.fromarray(arr, "RGBA")


def resize(master: Image.Image, size: int) -> Image.Image:
    """Resize with premultiplied alpha so edges never pick up a dark halo."""
    if master.size == (size, size):
        return master
    small = master.convert("RGBa").resize((size, size), Image.Resampling.LANCZOS).convert("RGBA")
    return clean_alpha(small)


def save_png(master: Image.Image, path: str, size: int) -> None:
    resize(master, size).save(path, "PNG", optimize=True)
    print(f"wrote {os.path.relpath(path, ASSETS)} ({size}x{size})")


def placeholder_tile(master: Image.Image, w: int, h: int, icon_px: int) -> Image.Image:
    tile = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    icon = resize(master, icon_px)
    tile.alpha_composite(icon, ((w - icon_px) // 2, (h - icon_px) // 2))
    return tile


def make_preview(master: Image.Image) -> None:
    """Preview sheet: icon over light, dark, checker and accent-tinted tiles."""
    cell = 320
    sheet = Image.new("RGB", (cell * 4, cell * 2 + 80), (128, 128, 128))
    icon = resize(master, 240)
    tiles = [
        ("white", (255, 255, 255), 0, 0),
        ("dark", (30, 30, 34), 0, 1),
        ("mid", (120, 130, 150), 0, 2),
    ]
    for name, color, _, col in tiles:
        bg = Image.new("RGB", (cell, cell), color)
        bg.paste(icon, ((cell - 240) // 2, (cell - 240) // 2), icon)
        sheet.paste(bg, (col * cell, 0))
    # Checkerboard
    chk = Image.new("RGB", (cell, cell), (230, 230, 230))
    d = ImageDraw.Draw(chk)
    for yy in range(0, cell, 20):
        for xx in range(0, cell, 20):
            if (xx // 20 + yy // 20) % 2 == 0:
                d.rectangle([xx, yy, xx + 19, yy + 19], fill=(190, 190, 190))
    chk.paste(icon, ((cell - 240) // 2, (cell - 240) // 2), icon)
    sheet.paste(chk, (3 * cell, 0))
    # Small sizes row on white and dark
    strip_y = cell
    sizes = [48, 32, 24, 16]
    for row, bgc in enumerate([(250, 250, 250), (28, 28, 30)]):
        bg = Image.new("RGB", (cell * 4, 80), bgc)
        x = 20
        for s in sizes:
            ic = resize(master, s)
            bg.paste(ic, (x, (80 - s) // 2), ic)
            x += s + 24
        sheet.paste(bg, (0, strip_y + row * 80))
    sheet.save(OUT_PREVIEW, "PNG")
    print(f"wrote preview: {OUT_PREVIEW}")


def main() -> None:
    os.makedirs(ASSETS, exist_ok=True)
    master = build_master()

    # 1024px master (transparent corners, 92% fill).
    master_1024 = resize(master, 1024)
    master_1024.save(OUT_MASTER, "PNG", optimize=True)
    print(f"wrote transparent master: {OUT_MASTER} ({master_1024.size})")

    # App/titlebar icon + multi-resolution Windows .ico. Pillow's ICO writer
    # resamples each embedded size itself; feed it a clean transparent canvas.
    save_png(master, os.path.join(ASSETS, "icon.png"), 1024)
    ico_sizes = [(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)]
    ico_frames = [resize(master, s) for s in sorted({s for s, _ in ico_sizes}, reverse=True)]
    ico_frames[0].save(
        os.path.join(ASSETS, "icon.ico"),
        format="ICO",
        sizes=ico_sizes,
        append_images=[
            resize(master, s) for s in sorted({s for s, _ in ico_sizes}, reverse=True)
        ][1:],
    )
    print(f"wrote icon.ico {ico_sizes}")

    # MSIX / Start menu tile assets.
    save_png(master, os.path.join(ASSETS, "StoreLogo.png"), 50)
    save_png(master, os.path.join(ASSETS, "Square44x44Logo.png"), 44)
    save_png(master, os.path.join(ASSETS, "Square150x150Logo.png"), 150)
    save_png(master, os.path.join(ASSETS, "LockScreenLogo.png"), 24)

    wide = placeholder_tile(master, 310, 150, 132)
    wide.save(os.path.join(ASSETS, "Wide310x150Logo.png"), "PNG", optimize=True)
    print("wrote Wide310x150Logo.png (310x150, 132px icon)")

    splash = placeholder_tile(master, 620, 300, 200)
    splash.save(os.path.join(ASSETS, "SplashScreen.png"), "PNG", optimize=True)
    print("wrote SplashScreen.png (620x300, 200px icon)")

    make_preview(master_1024)


if __name__ == "__main__":
    main()
