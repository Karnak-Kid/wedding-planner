"""Regenerate Everafter's launcher assets from its eight-petal flower.

Run with Python 3 and Pillow from any working directory.
"""

from functools import lru_cache
from math import cos, pi, sin
from pathlib import Path
import json

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
PLUM = "#543349"
IVORY = "#fff6e9"


def bezier(p0, p1, p2, p3):
    for i in range(33):
        t = i / 32
        u = 1 - t
        yield tuple(u**3 * a + 3 * u**2 * t * b + 3 * u * t**2 * c + t**3 * d
                    for a, b, c, d in zip(p0, p1, p2, p3))


@lru_cache(maxsize=None)
def flower(size, shape):
    # Render the strokes at a higher resolution to keep small launcher icons crisp.
    work = max(384, min(1536, size * 6))
    rounded = shape == "rounded"
    im = Image.new("RGBA" if rounded else "RGB", (work, work), (0, 0, 0, 0) if rounded else PLUM)
    pen = ImageDraw.Draw(im)
    if rounded:
        pad = work * 0.035
        pen.rounded_rectangle((pad, pad, work - pad, work - pad), radius=work * .207, fill=PLUM)
    petals = [
        *bezier((0, .051), (.028, .075), (.086, .226), (.061, .282)),
        *bezier((.061, .282), (.034, .348), (-.034, .348), (-.061, .282)),
        *bezier((-.061, .282), (-.086, .226), (-.028, .075), (0, .051)),
    ]
    scale = work * (.90 if rounded else 1)
    center = work / 2
    thickness = max(1, round(max(.014, .55 / size) * scale))
    for k in range(8):
        angle = k * pi / 4
        points = [(center + (x * cos(angle) - y * sin(angle)) * scale,
                   center - (y * cos(angle) + x * sin(angle)) * scale) for x, y in petals]
        pen.line(points, fill=IVORY, width=thickness, joint="curve")
    radius = .036 * scale
    pen.ellipse((center - radius, center - radius, center + radius, center + radius),
                fill=IVORY)
    return im.resize((size, size), Image.Resampling.LANCZOS)


def save(filename, size, shape="full"):
    path = ROOT / filename
    path.parent.mkdir(parents=True, exist_ok=True)
    flower(size, shape).save(path, optimize=True)


def asset_catalog(directory, shape):
    entries = json.loads((ROOT / directory / "Contents.json").read_text())["images"]
    for item in entries:
        size = round(float(item["size"].split("x")[0]) * float(item["scale"][:-1]))
        save(directory / item["filename"], size, shape)


def android_adaptive_icons():
    # A 108-unit adaptive icon with all detail inside the 66-unit safe circle.
    res = ROOT / "android/app/src/main/res"
    attrs = 'xmlns:android="http://schemas.android.com/apk/res/android"'
    groups = []
    for k in range(8):
        groups.append(f'''  <group android:pivotX="54" android:pivotY="54" android:rotation="{k * 45}">
    <path android:pathData="M54,49.4 C56.5,47.2 61.7,33.7 59.5,28.6 C57,22.7 51,22.7 48.5,28.6 C46.3,33.7 51.5,47.2 54,49.4 Z" android:strokeWidth="1.28" android:strokeColor="{IVORY}" android:strokeLineJoin="round"/>
  </group>''')
    vector = f'<vector {attrs} android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n'
    vector += '\n'.join(groups)
    vector += f'\n  <path android:fillColor="{IVORY}" android:pathData="M50.8,54 a3.2,3.2 0,1 0,6.4 0 a3.2,3.2 0,1 0,-6.4 0"/>\n</vector>\n'
    (res / "drawable/everafter_flower.xml").write_text(vector, encoding="utf-8")
    (res / "values/everafter_colors.xml").write_text(
        f'<resources><color name="everafter_plum">{PLUM}</color></resources>\n', encoding="utf-8")
    for version in (26, 33):
        directory = res / f"mipmap-anydpi-v{version}"
        directory.mkdir(parents=True, exist_ok=True)
        layers = ['  <background android:drawable="@color/everafter_plum"/>',
                  '  <foreground android:drawable="@drawable/everafter_flower"/>']
        if version == 33:
            layers.append('  <monochrome android:drawable="@drawable/everafter_flower"/>')
        adaptive = f'<adaptive-icon {attrs}>\n' + '\n'.join(layers) + '\n</adaptive-icon>\n'
        (directory / "ic_launcher.xml").write_text(adaptive, encoding="utf-8")


def main():
    asset_catalog(Path("ios/Runner/Assets.xcassets/AppIcon.appiconset"), "full")
    asset_catalog(Path("macos/Runner/Assets.xcassets/AppIcon.appiconset"), "rounded")
    for scale in (1, 2, 3):
        suffix = "" if scale == 1 else f"@{scale}x"
        save(f"ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{suffix}.png", 80 * scale, "rounded")
    for density, size in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (48, 72, 96, 144, 192)):
        save(f"android/app/src/main/res/mipmap-{density}/ic_launcher.png", size, "rounded")
    android_adaptive_icons()
    for size in (192, 512):
        save(f"web/icons/Icon-{size}.png", size)
        save(f"web/icons/Icon-maskable-{size}.png", size)
    save("web/favicon.png", 48, "rounded")
    save("linux/runner/resources/everafter.png", 256, "rounded")
    sizes = [16, 24, 32, 48, 64, 128, 256]
    flower(256, "rounded").save(ROOT / "windows/runner/resources/app_icon.ico",
        sizes=[(s, s) for s in sizes], append_images=[flower(s, "rounded") for s in sizes[:-1]])


if __name__ == "__main__":
    main()
