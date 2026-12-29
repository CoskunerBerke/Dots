"""Generate store-ready branding, iOS/Android/Web icons, and transparent studio logo.

Usage:
  python scripts/generate_branding.py [--icon-src PATH] [--logo-src PATH]

When source flags are omitted, falls back cleanly to repo-relative master assets
in `assets/branding/` so the script is 100% portable across machines and CI.
"""

from __future__ import annotations

import argparse
import json
import math
from collections import deque
from pathlib import Path
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
BRANDING_DIR = REPO_ROOT / "assets" / "branding"

DEFAULT_ICON_SRC = BRANDING_DIR / "dots_app_icon_1024.png"
DEFAULT_LOGO_SRC = BRANDING_DIR / "connect_games_logo.png"

CANVAS_CREAM = (252, 246, 230)  # #FCF6E6 (DotsColors.canvasWarm)


def _sample_corner_bg(img: Image.Image) -> tuple[int, int, int]:
    rgb = img.convert("RGB")
    w, h = rgb.size
    samples: list[tuple[int, int, int]] = []
    inset = max(4, min(w, h) // 40)
    for cx, cy in (
        (inset, inset),
        (w - 1 - inset, inset),
        (inset, h - 1 - inset),
        (w - 1 - inset, h - 1 - inset),
        (w // 2, inset),
        (w // 2, h - 1 - inset),
    ):
        samples.append(rgb.getpixel((cx, cy)))
    r = sorted(p[0] for p in samples)[len(samples) // 2]
    g = sorted(p[1] for p in samples)[len(samples) // 2]
    b = sorted(p[2] for p in samples)[len(samples) // 2]
    return (r, g, b)


def _center_square(img: Image.Image) -> Image.Image:
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def _make_padded_icon_rgba(
    square_rgb: Image.Image,
    target_size: int,
    content_ratio: float,
    feather_ratio: float = 0.08,
) -> Image.Image:
    """Place the icon artwork centered at `content_ratio` scale with soft edge
    feathering (without black premultiplication) so it blends invisibly onto
    the #FCF6E6 adaptive/maskable background."""
    content_px = max(1, round(target_size * content_ratio))
    resized = square_rgb.resize(
        (content_px, content_px), Image.Resampling.LANCZOS
    ).convert("RGBA")

    # Smooth square-edge alpha feather on the outer `feather_ratio` margin of `resized`
    # while keeping RGB warm cream (never premultiplying with black!).
    feather_px = max(2, int(round(content_px * feather_ratio)))
    px = resized.load()
    for y in range(content_px):
        dy = min(y, content_px - 1 - y)
        wy = min(1.0, dy / feather_px)
        for x in range(content_px):
            dx = min(x, content_px - 1 - x)
            wx = min(1.0, dx / feather_px)
            w_edge = wx * wy
            if w_edge < 1.0:
                smooth = w_edge * w_edge * (3.0 - 2.0 * w_edge)
                alpha = int(round(255 * smooth))
                r, g, b, _ = px[x, y]
                px[x, y] = (r, g, b, alpha)

    # Use transparent warm-cream (NOT transparent black) and copy RGBA directly
    # without mask compositing so semi-transparent border pixels keep pure cream RGB.
    canvas = Image.new("RGBA", (target_size, target_size), (*CANVAS_CREAM, 0))
    offset = (target_size - content_px) // 2
    canvas.paste(resized, (offset, offset))
    return canvas


def _make_maskable_rgb(square_rgb: Image.Image, target_size: int) -> Image.Image:
    """Opaque #FCF6E6 PWA maskable icon with safe padding on each side."""
    base = Image.new("RGBA", (target_size, target_size), (*CANVAS_CREAM, 255))
    fg = _make_padded_icon_rgba(
        square_rgb, target_size, content_ratio=0.78, feather_ratio=0.10
    )
    return Image.alpha_composite(base, fg).convert("RGB")


def _process_studio_logo(logo_src: Path, output_path: Path) -> tuple[int, int]:
    """Crop the Connect Games logo cleanly and remove its warm cream backdrop
    using border-connected color matting so it floats seamlessly on #FCF6E6."""
    opened = Image.open(logo_src)
    # If already a clean repo-stored RGBA logo and targeting itself, preserve intact.
    if opened.mode == "RGBA" and logo_src.resolve() == output_path.resolve():
        return opened.size

    raw = opened.convert("RGB")
    bg = _sample_corner_bg(raw)
    w, h = raw.size
    rgb_px = raw.load()

    def dist_to_bg(p: tuple[int, int, int]) -> float:
        return math.sqrt(
            (p[0] - bg[0]) ** 2 + (p[1] - bg[1]) ** 2 + (p[2] - bg[2]) ** 2
        )

    hard_thresh = 20.0
    soft_thresh = 48.0
    visited = bytearray(w * h)
    exterior = bytearray(w * h)
    queue: deque[tuple[int, int]] = deque()

    def try_seed(x: int, y: int) -> None:
        idx = y * w + x
        if not visited[idx] and dist_to_bg(rgb_px[x, y]) <= hard_thresh:
            visited[idx] = 1
            exterior[idx] = 1
            queue.append((x, y))

    for x in range(w):
        try_seed(x, 0)
        try_seed(x, h - 1)
    for y in range(h):
        try_seed(0, y)
        try_seed(w - 1, y)

    while queue:
        cx, cy = queue.popleft()
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not visited[idx]:
                    visited[idx] = 1
                    if dist_to_bg(rgb_px[nx, ny]) <= hard_thresh:
                        exterior[idx] = 1
                        queue.append((nx, ny))

    rgba = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out_px = rgba.load()

    for y in range(h):
        row_off = y * w
        for x in range(w):
            p = rgb_px[x, y]
            idx = row_off + x
            if exterior[idx]:
                out_px[x, y] = (*CANVAS_CREAM, 0)
                continue

            d = dist_to_bg(p)
            chroma = max(p) - min(p)
            if d <= 16.0 and chroma <= 26:
                out_px[x, y] = (*CANVAS_CREAM, 0)
                continue

            if d < soft_thresh and chroma <= 32:
                alpha_f = (d - 14.0) / (soft_thresh - 14.0)
                alpha_f = max(0.0, min(1.0, alpha_f))
                if alpha_f > 0.08:
                    r = int(
                        max(0, min(255, (p[0] - bg[0] * (1.0 - alpha_f)) / alpha_f))
                    )
                    g = int(
                        max(0, min(255, (p[1] - bg[1] * (1.0 - alpha_f)) / alpha_f))
                    )
                    b = int(
                        max(0, min(255, (p[2] - bg[2] * (1.0 - alpha_f)) / alpha_f))
                    )
                    out_px[x, y] = (r, g, b, int(round(alpha_f * 255)))
                else:
                    out_px[x, y] = (*CANVAS_CREAM, 0)
            else:
                out_px[x, y] = (p[0], p[1], p[2], 255)

    bbox = rgba.getbbox()
    if bbox is not None:
        left, top, right, bottom = bbox
        pad_x = max(24, int(round((right - left) * 0.08)))
        pad_y = max(24, int(round((bottom - top) * 0.10)))
        cropped = rgba.crop(
            (
                max(0, left - pad_x),
                max(0, top - pad_y),
                min(w, right + pad_x),
                min(h, bottom + pad_y),
            )
        )
    else:
        cropped = rgba

    max_width = 960
    if cropped.width > max_width:
        scale = max_width / cropped.width
        cropped = cropped.resize(
            (max_width, max(1, round(cropped.height * scale))),
            Image.Resampling.LANCZOS,
        )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    cropped.save(output_path, format="PNG", optimize=True)
    return cropped.size


def generate_all(
    icon_src: Path = DEFAULT_ICON_SRC,
    logo_src: Path = DEFAULT_LOGO_SRC,
) -> None:
    if not icon_src.exists():
        raise FileNotFoundError(f"App icon source missing: {icon_src}")
    if not logo_src.exists():
        raise FileNotFoundError(f"Studio logo source missing: {logo_src}")

    raw_icon = Image.open(icon_src).convert("RGB")
    square_icon = _center_square(raw_icon)
    icon_1024 = square_icon.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")

    # 1. Master 1024x1024 opaque RGB icon in assets/branding/
    BRANDING_DIR.mkdir(parents=True, exist_ok=True)
    master_icon_path = BRANDING_DIR / "dots_app_icon_1024.png"
    if icon_src.resolve() != master_icon_path.resolve() or raw_icon.size != (1024, 1024):
        icon_1024.save(master_icon_path, format="PNG", optimize=True)
    print(f"[OK] {master_icon_path.relative_to(REPO_ROOT)} -> 1024x1024 RGB")

    # 2. iOS AppIcon.appiconset — regenerate EVERY PNG referenced in Contents.json (opaque RGB!)
    ios_iconset = REPO_ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    contents_path = ios_iconset / "Contents.json"
    contents = json.loads(contents_path.read_text(encoding="utf-8"))
    ios_written: dict[str, tuple[int, int]] = {}
    for entry in contents.get("images", []):
        filename = entry.get("filename")
        size_str = entry.get("size")
        scale_str = entry.get("scale", "1x")
        if not filename or not size_str:
            continue
        w_pt, h_pt = (float(v) for v in size_str.split("x"))
        scale = float(scale_str.rstrip("x"))
        px_w = round(w_pt * scale)
        px_h = round(h_pt * scale)
        if filename in ios_written:
            assert ios_written[filename] == (px_w, px_h), f"Size mismatch for {filename}"
            continue
        out_img = icon_1024.resize((px_w, px_h), Image.Resampling.LANCZOS).convert("RGB")
        out_path = ios_iconset / filename
        out_img.save(out_path, format="PNG", optimize=True)
        ios_written[filename] = (px_w, px_h)
    print(f"[OK] iOS AppIcon.appiconset -> {len(ios_written)} opaque RGB PNGs verified")

    # 3. Android legacy mipmap icons + adaptive foreground layers
    android_res = REPO_ROOT / "android" / "app" / "src" / "main" / "res"
    android_legacy = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    android_adaptive_fg = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, size in android_legacy.items():
        target = android_res / folder / "ic_launcher.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        icon_1024.resize((size, size), Image.Resampling.LANCZOS).convert("RGB").save(
            target, format="PNG", optimize=True
        )
    for folder, size in android_adaptive_fg.items():
        target = android_res / folder / "ic_launcher_foreground.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        # 66% scale places all 4 colored tiles strictly inside Android's 66dp (33dp radius) safe circle.
        fg = _make_padded_icon_rgba(
            icon_1024, size, content_ratio=0.66, feather_ratio=0.08
        )
        fg.save(target, format="PNG", optimize=True)
    print("[OK] Android legacy (5) + adaptive foreground (5, 66dp safe-zone) mipmaps generated")

    # 4. Web & iPhone PWA icons
    web_dir = REPO_ROOT / "web"
    web_icons_dir = web_dir / "icons"
    web_icons_dir.mkdir(parents=True, exist_ok=True)

    icon_1024.resize((64, 64), Image.Resampling.LANCZOS).convert("RGB").save(
        web_dir / "favicon.png", format="PNG", optimize=True
    )
    icon_1024.resize((192, 192), Image.Resampling.LANCZOS).convert("RGB").save(
        web_icons_dir / "Icon-192.png", format="PNG", optimize=True
    )
    icon_1024.resize((512, 512), Image.Resampling.LANCZOS).convert("RGB").save(
        web_icons_dir / "Icon-512.png", format="PNG", optimize=True
    )
    icon_1024.resize((180, 180), Image.Resampling.LANCZOS).convert("RGB").save(
        web_icons_dir / "apple-touch-icon.png", format="PNG", optimize=True
    )
    _make_maskable_rgb(icon_1024, 192).save(
        web_icons_dir / "Icon-maskable-192.png", format="PNG", optimize=True
    )
    _make_maskable_rgb(icon_1024, 512).save(
        web_icons_dir / "Icon-maskable-512.png", format="PNG", optimize=True
    )
    print("[OK] Web favicon, PWA icons, maskable icons, and apple-touch-icon.png generated")

    # 5. Connect Games Studio Logo
    logo_out = BRANDING_DIR / "connect_games_logo.png"
    logo_size = _process_studio_logo(logo_src, logo_out)
    print(f"[OK] {logo_out.relative_to(REPO_ROOT)} -> {logo_size[0]}x{logo_size[1]} RGBA")


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate Dots iOS/Android/Web app icons and Connect Games branding assets."
    )
    parser.add_argument(
        "--icon-src",
        type=Path,
        default=DEFAULT_ICON_SRC,
        help="Path to source 1:1 app icon artwork (default: assets/branding/dots_app_icon_1024.png).",
    )
    parser.add_argument(
        "--logo-src",
        type=Path,
        default=DEFAULT_LOGO_SRC,
        help="Path to source Connect Games logo artwork (default: assets/branding/connect_games_logo.png).",
    )
    return parser.parse_args()


if __name__ == "__main__":
    args = _parse_args()
    generate_all(icon_src=args.icon_src, logo_src=args.logo_src)
