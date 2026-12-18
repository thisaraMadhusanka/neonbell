#!/usr/bin/env python3
"""Regenerate every NEONBELL icon asset from the master icon.

The master (tools/icon/neonbell-icon.png) is also stored as base64
text (neonbell-icon.png.b64) so it can travel through text-only
pushes; CI decodes it and runs this script before building, which
recreates all binary icon files below. Run locally the same way:

    base64 --decode tools/icon/neonbell-icon.png.b64 \
        > tools/icon/neonbell-icon.png
    python tools/generate_icons.py

Requires Pillow (pip install pillow).
"""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
MASTER = ROOT / "tools" / "icon" / "neonbell-icon.png"

# Android density buckets: (folder suffix, legacy px, adaptive px,
# notification-foreground px)
DENSITIES = [
    ("mdpi", 48, 108, 24),
    ("hdpi", 72, 162, 36),
    ("xhdpi", 96, 216, 48),
    ("xxhdpi", 144, 324, 72),
    ("xxxhdpi", 192, 432, 96),
]


def save(img: Image.Image, rel: str) -> None:
    path = ROOT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, "PNG", optimize=True)
    print(f"{rel} {img.size[0]}x{img.size[1]}")


def rounded_mask(size: int) -> Image.Image:
    """Anti-aliased rounded-corner alpha mask (22.5% radius)."""
    scale = 4
    big = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle(
        (0, 0, size * scale - 1, size * scale - 1),
        radius=round(size * scale * 0.225),
        fill=255,
    )
    return big.resize((size, size), Image.LANCZOS)


def main() -> None:
    master = Image.open(MASTER).convert("RGBA")

    def square(size: int) -> Image.Image:
        # Rounded corners with transparent background — no white
        # square corners on desktop/taskbar/title bar.
        img = master.resize((size, size), Image.LANCZOS)
        img.putalpha(ImageChops.multiply(img.getchannel("A"),
                                         rounded_mask(size)))
        return img

    for suffix, legacy, adaptive, notif in DENSITIES:
        # Legacy launcher icon: full-bleed square.
        save(square(legacy),
             f"android/app/src/main/res/mipmap-{suffix}/ic_launcher.png")
        # Adaptive foreground: icon at 72% on transparency so the
        # head stays inside the adaptive safe zone; the white
        # background colour (values/colors.xml) blends seamlessly
        # with the icon's own white background.
        inner = round(adaptive * 0.72)
        fg = Image.new("RGBA", (adaptive, adaptive), (0, 0, 0, 0))
        fg.paste(square(inner),
                 ((adaptive - inner) // 2, (adaptive - inner) // 2),
                 square(inner))
        save(fg, f"android/app/src/main/res/mipmap-{suffix}/"
                 "ic_launcher_adaptive_fore.png")
        # Notification icon: alpha silhouette of the head (non-white
        # pixels become opaque white, as Android tints it anyway).
        small = master.resize((notif, notif), Image.LANCZOS)
        alpha = ImageChops.multiply(
            small.convert("L").point(lambda v: 255 - v),
            small.getchannel("A"),
        )
        sil = Image.new("RGBA", (notif, notif), (255, 255, 255, 0))
        sil.putalpha(alpha)
        save(sil, f"android/app/src/main/res/drawable-{suffix}/"
                  "ic_launcher_foreground.png")

    # In-app / Linux launcher asset + recap-card icon (legacy name).
    save(square(512), "assets/icons/ic_launcher.png")
    save(square(256), "assets/icons/musify_icon.png")
    # README header icon.
    save(square(256), "docs/icon.png")
    # Windows runner icon.
    save(square(256), "windows/runner/resources/app_icon.png")
    ico_path = ROOT / "windows/runner/resources/app_icon.ico"
    square(256).save(
        ico_path,
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48),
               (64, 64), (128, 128), (256, 256)],
    )
    print(f"windows/runner/resources/app_icon.ico multi-size")


if __name__ == "__main__":
    main()
