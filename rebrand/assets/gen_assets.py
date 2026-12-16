#!/usr/bin/env python3
"""Generate every MacPool Remote icon and logo from the MacPool mark.

Needs `rsvg-convert` and Pillow; the outputs are committed, so the
rebrand itself needs neither. Re-run after changing the mark:  python3 gen_assets.py

Geometry comes from the MacPool brand kit:
  - the 48-unit mark (portal Logo.tsx MARK_PATH): soft square 3..45, dot centre (33, 33) r 4.5
  - the 16-unit mark (portal favicon.svg): soft square 0.5..15.5, dot centre (10.9, 10.9) r 2.1,
    drawn with a relatively larger dot for small sizes; used for renders of 32 px and below.
The dot sits near the lower end (right, the mark is LTR) corner and is never mirrored. App icons
fill the dot with white; monochrome/template images (macOS menu bar, Android status bar and
themed icon) keep it as a transparent hole, the only way a one-colour silhouette can show it.
"""
import io
import shutil
import struct
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

BLUE = "#3D4FD6"
WHITE = "#FFFFFF"
NAME = "MacPool Remote"

# Outer contour of the 48-unit mark (MARK_PATH without its dot sub-path)
SQUARE_48 = (
    "M45 24C45 25.83 45 27.66 44.99 29.63C44.98 31.59 44.99 33.71 44.74 35.97C44.49 38.24 43.88 "
    "40.69 42.28 42.28C40.69 43.88 38.24 44.49 35.97 44.74C33.71 44.99 31.59 44.98 29.63 44.99C27.66 "
    "45 25.83 45 24 45C22.17 45 20.34 45 18.37 44.99C16.41 44.98 14.29 44.99 12.03 44.74C9.76 44.49 "
    "7.31 43.88 5.72 42.28C4.12 40.69 3.51 38.24 3.26 35.97C3.01 33.71 3.02 31.59 3.01 29.63C3 27.66 "
    "3 25.83 3 24C3 22.17 3 20.34 3.01 18.37C3.02 16.41 3.01 14.29 3.26 12.03C3.51 9.76 4.12 7.31 "
    "5.72 5.72C7.31 4.12 9.76 3.51 12.03 3.26C14.29 3.01 16.41 3.02 18.37 3.01C20.34 3 22.17 3 24 "
    "3C25.83 3 27.66 3 29.63 3.01C31.59 3.02 33.71 3.01 35.97 3.26C38.24 3.51 40.69 4.12 42.28 "
    "5.72C43.88 7.31 44.49 9.76 44.74 12.03C44.99 14.29 44.98 16.41 44.99 18.37C45 20.34 45 22.17 45 24Z"
)
DOT_48 = (33.0, 33.0, 4.5)
# Outer contour of the 16-unit mark (favicon.svg without its dot sub-path)
SQUARE_16 = (
    "M15.5 8C15.5 8.65 15.5 9.31 15.5 10.01C15.49 10.71 15.5 11.47 15.41 12.28C15.32 13.09 15.1 "
    "13.96 14.53 14.53C13.96 15.1 13.09 15.32 12.28 15.41C11.47 15.5 10.71 15.49 10.01 15.5C9.31 "
    "15.5 8.65 15.5 8 15.5C7.35 15.5 6.69 15.5 5.99 15.5C5.29 15.49 4.53 15.5 3.72 15.41C2.91 15.32 "
    "2.04 15.1 1.47 14.53C0.9 13.96 0.68 13.09 0.59 12.28C0.5 11.47 0.51 10.71 0.5 10.01C0.5 9.31 "
    "0.5 8.65 0.5 8C0.5 7.35 0.5 6.69 0.5 5.99C0.51 5.29 0.5 4.53 0.59 3.72C0.68 2.91 0.9 2.04 1.47 "
    "1.47C2.04 0.9 2.91 0.68 3.72 0.59C4.53 0.5 5.29 0.51 5.99 0.5C6.69 0.5 7.35 0.5 8 0.5C8.65 0.5 "
    "9.31 0.5 10.01 0.5C10.71 0.51 11.47 0.5 12.28 0.59C13.09 0.68 13.96 0.9 14.53 1.47C15.1 2.04 "
    "15.32 2.91 15.41 3.72C15.5 4.53 15.49 5.29 15.5 5.99C15.5 6.69 15.5 7.35 15.5 8Z"
)
DOT_16 = (10.9, 10.9, 2.1)
GEOMETRY = {48: (SQUARE_48, DOT_48, 3.0, 42.0), 16: (SQUARE_16, DOT_16, 0.5, 15.0)}

OUT = Path(__file__).resolve().parent


def circle(cx, cy, r):
    return f"M{cx + r} {cy}a{r} {r} 0 1 0 {-2 * r} 0a{r} {r} 0 1 0 {2 * r} 0Z"


def mark_svg(units=48, style="app", scale=1.0, color=BLUE):
    """SVG of the mark. style: app (blue + white dot), hole (silhouette, transparent dot) or
    dot (white dot only, for the Android adaptive foreground). The visible square takes `scale`
    of the canvas width, centred."""
    square, (cx, cy, r), origin, size = GEOMETRY[units]
    canvas = size / scale
    vb = origin + size / 2 - canvas / 2
    if style == "app":
        body = (f'<path fill="{color}" d="{square}"/>'
                f'<path fill="{WHITE}" d="{circle(cx, cy, r)}"/>')
    elif style == "hole":
        body = f'<path fill="{color}" fill-rule="evenodd" d="{square}{circle(cx, cy, r)}"/>'
    elif style == "dot":
        body = f'<path fill="{WHITE}" d="{circle(cx, cy, r)}"/>'
    else:
        raise ValueError(style)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb:g} {vb:g} {canvas:g} {canvas:g}">'
            f"<title>{NAME}</title>{body}</svg>\n")


def logo_svg(text_color):
    # Mark plus the product name in a system sans (the portal does the same until the designers'
    # wordmark exists). Canvas 600 x 120, shown by the app at up to 300 x 60.
    square, (cx, cy, r), _, _ = GEOMETRY[48]
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 120" width="600" height="120">'
        f"<title>{NAME}</title>"
        '<g transform="translate(4 6) scale(2.25)">'
        f'<path fill="{BLUE}" d="{square}"/><path fill="{WHITE}" d="{circle(cx, cy, r)}"/></g>'
        f'<text x="122" y="78" font-family="Liberation Sans, Arial, Helvetica, sans-serif" '
        f'font-weight="700" font-size="50" letter-spacing="-1.1" fill="{text_color}">{NAME}</text>'
        "</svg>\n"
    )


def render(svg, size, height=None):
    cmd = ["rsvg-convert", "-w", str(size), "-h", str(height or size), "-f", "png"]
    png = subprocess.run(cmd, input=svg.encode(), capture_output=True, check=True).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def units_for(px):
    return 16 if px <= 32 else 48


def icon(px, style="app", scale=1.0, color=BLUE):
    return render(mark_svg(units_for(px), style, scale, color), px)


def save_png(img, rel):
    path = OUT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)


def save_ico(rel, sizes, style="app"):
    # Each size rendered on its own (small sizes from the 16-unit mark), stored as PNG frames
    frames = [icon(s, style) for s in sizes]
    blobs = []
    for f in frames:
        b = io.BytesIO()
        f.save(b, format="PNG", optimize=True)
        blobs.append(b.getvalue())
    head = struct.pack("<HHH", 0, 1, len(frames))
    offset = 6 + 16 * len(frames)
    entries = b""
    for f, blob in zip(frames, blobs):
        w, h = f.size
        entries += struct.pack("<BBBBHHII", w % 256, h % 256, 0, 0, 1, 32, len(blob), offset)
        offset += len(blob)
    path = OUT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(head + entries + b"".join(blobs))


def save_icns(rel):
    # macOS icon: the shape at 824/1024 of the canvas (Apple's icon grid), transparent margin
    scale = 824 / 1024
    types = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
             ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)]
    chunks = b""
    for typ, px in types:
        b = io.BytesIO()
        icon(px, "app", scale).save(b, format="PNG", optimize=True)
        data = b.getvalue()
        chunks += typ.encode() + struct.pack(">I", len(data) + 8) + data
    path = OUT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)


def main():
    if not shutil.which("rsvg-convert"):
        sys.exit("rsvg-convert is required")
    mac_scale = 824 / 1024

    # Master and helper SVGs
    (OUT / "svg").mkdir(exist_ok=True)
    (OUT / "svg/macpool-remote-mark.svg").write_text(mark_svg(48, "app"))
    (OUT / "svg/macpool-remote-mark-small.svg").write_text(mark_svg(16, "app"))
    (OUT / "svg/macpool-remote-macos.svg").write_text(mark_svg(48, "app", mac_scale))
    (OUT / "svg/macpool-remote-silhouette.svg").write_text(mark_svg(48, "hole", color="#000000"))
    (OUT / "svg/logo-light.svg").write_text(logo_svg("#1D1D1F"))
    (OUT / "svg/logo-dark.svg").write_text(logo_svg("#FFFFFF"))

    # Plain renders for reuse (installers, web pages, stores)
    for px in (16, 32, 48, 64, 128, 256, 512, 1024):
        save_png(icon(px), f"png/macpool-remote-{px}.png")
        save_png(icon(px, "app", mac_scale), f"png/macpool-remote-macos-{px}.png")

    # Shared resources (res/ and flutter/assets/ of the RustDesk tree)
    save_png(icon(1024), "res/icon.png")
    save_png(icon(1024, "app", mac_scale), "res/mac-icon.png")
    save_png(icon(32), "res/32x32.png")
    save_png(icon(64), "res/64x64.png")
    save_png(icon(128), "res/128x128.png")
    save_png(icon(256), "res/128x128@2x.png")
    (OUT / "res/logo.svg").write_text(mark_svg(48, "app"))
    (OUT / "res/scalable.svg").write_text(mark_svg(48, "app"))
    save_ico("res/icon.ico", [16, 20, 24, 32, 40, 48, 64, 96, 128, 256])
    save_ico("res/tray-icon.ico", [16, 20, 24, 32])
    # macOS menu bar: template images (only alpha counts), shape inset like upstream's
    save_png(icon(60, "hole", 0.8, "#000000"), "res/mac-tray-dark-x2.png")
    save_png(icon(48, "hole", 0.8, "#000000"), "res/mac-tray-light-x2.png")
    (OUT / "flutter/assets").mkdir(parents=True, exist_ok=True)
    (OUT / "flutter/assets/icon.svg").write_text(mark_svg(48, "app"))
    save_png(icon(256), "flutter/assets/icon.png")
    save_png(render(logo_svg("#1D1D1F"), 600, 120), "flutter/assets/logo.png")
    save_png(render(logo_svg("#1D1D1F"), 600, 120), "flutter/assets/logo_light.png")
    save_png(render(logo_svg("#FFFFFF"), 600, 120), "flutter/assets/logo_dark.png")

    # macOS app icon
    save_icns("macos/AppIcon.icns")

    # Windows runner icon
    save_ico("windows/app_icon.ico", [16, 20, 24, 32, 40, 48, 64, 96, 128, 256])

    # Android: legacy launcher icons (full-bleed square / circle-clipped), adaptive foreground
    # (white dot placed as in the mark, inside the 66 dp safe zone of the 108 dp layer; the
    # background is the brand blue colour), monochrome themed icon and status-bar icon
    dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for d, k in dens.items():
        base = f"android/mipmap-{d}"
        save_png(icon(round(48 * k)), f"{base}/ic_launcher.png")
        round_icon = icon(round(48 * k))
        mask = Image.new("L", round_icon.size, 0)
        ImageDraw.Draw(mask).ellipse((0, 0, round_icon.size[0] - 1, round_icon.size[1] - 1), fill=255)
        bg = Image.new("RGBA", round_icon.size, BLUE)
        bg.alpha_composite(round_icon)
        bg.putalpha(mask)
        save_png(bg, f"{base}/ic_launcher_round.png")
        # 108 dp layer, visible square = 72 dp (scale 72/108)
        save_png(icon(round(108 * k), "dot", 72 / 108), f"{base}/ic_launcher_foreground.png")
        save_png(icon(round(108 * k), "hole", 66 / 108, "#FFFFFF"), f"{base}/ic_launcher_monochrome.png")
        save_png(icon(round(24 * k), "hole", 20 / 24, "#FFFFFF"), f"{base}/ic_stat_logo.png")
    (OUT / "android/ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">{BLUE}</color>\n</resources>\n'
    )
    print("assets written to", OUT)


if __name__ == "__main__":
    main()
