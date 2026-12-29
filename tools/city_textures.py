"""Готовит текстуры города из фото-материалов ambientCG (CC0).

    python tools/city_textures.py

Исходники (1K-JPG) скачиваются в art/vendor/ambientcg, если их там нет.
Результат в godot/assets/city/textures:
  facade_color / normal / surface / light.jpg: листы 3x3 по 1024, слой = место в FACADES.
    color: на стене отклонение от среднего цвета (0.5 = 1.0), на стекле само фото;
    surface: R шероховатость, G металл, B маска стекла; light: горящие окна.
  leaves.png, frond.png: ветка и пальмовый лист, собранные из фото листьев.
Печатает сетку окон каждого фасада: её повторяет GRID в facade.gdshader.
"""

import io
import math
import random
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
VENDOR = ROOT / "art/vendor/ambientcg"
OUT = ROOT / "godot/assets/city/textures"
SIZE = 1024
# (дневной вариант, вариант с горящими окнами)
FACADES = [
    ("Facade018A", "Facade018C"),
    ("Facade019A", "Facade019C"),
    ("Facade020A", "Facade020C"),
    ("Facade021A", "Facade021B"),
    ("Facade022A", "Facade022B"),
    ("Facade023A", "Facade023B"),
    ("Facade024A", "Facade024B"),
    ("Facade025A", "Facade025B"),
    ("Facade006", None),
]
SURFACES = {"sidewalk": "PavingStones136", "gravel": "Gravel043", "tiles": "RoofingTiles012A"}


def source(name, kind):
    folder = VENDOR / name
    if not folder.exists():
        request = urllib.request.Request(
            f"https://ambientcg.com/get?file={name}_1K-JPG.zip", headers={"User-Agent": "Mozilla/5.0"}
        )
        data = zipfile.ZipFile(io.BytesIO(urllib.request.urlopen(request, timeout=120).read()))
        folder.mkdir(parents=True)
        for item in data.namelist():
            if item.endswith(".jpg") and "NormalDX" not in item:
                (folder / item).write_bytes(data.read(item))
    return next(folder.glob(f"*_{kind}.jpg"), None)


def load(name, kind, mode="RGB"):
    return np.asarray(Image.open(source(name, kind)).convert(mode).resize((SIZE, SIZE)), np.float32) / 255


def linear(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)


def save(array, name):
    Image.fromarray((np.clip(array, 0, 1) * 255 + 0.5).astype(np.uint8)).save(OUT / name, quality=93)


def grid(mask, axis):
    """Число окон вдоль оси и сдвиг середины простенка в долях плитки."""
    line = mask.mean(axis=axis)
    line = line - line.mean()
    power = np.abs(np.fft.rfft(line))
    # Основная частота, а не гармоника: первая, что не слабее половины самой сильной.
    count = next(i for i in range(3, 40) if power[i] > 0.5 * power[3:40].max())
    folded = np.zeros(200)
    for i, value in enumerate(line):
        folded[int(i / SIZE * count % 1 * 200)] += value
    smooth = np.convolve(np.tile(folded, 3), np.ones(21), "same")[200:400]
    return count, float(np.argmin(smooth)) / 200 / count


def facades():
    sheets = {k: np.zeros((SIZE * 3, SIZE * 3, 3), np.float32) for k in ("color", "normal", "surface", "light")}
    for i, (day, lit) in enumerate(FACADES):
        spot = (slice(i // 3 * SIZE, (i // 3 + 1) * SIZE), slice(i % 3 * SIZE, (i % 3 + 1) * SIZE))
        color = linear(load(day, "Color"))
        rough = load(day, "Roughness", "L")
        metal = load(day, "Metalness", "L")
        low, high = np.percentile(rough, [4, 92])
        glass = np.clip(((low + high) / 2 - rough) / max(high - low, 0.02) * 4 + 0.5, 0, 1)
        wall = color * (1 - glass[..., None])
        mean = float((wall.mean(axis=2)).sum() / (1 - glass).sum())
        detail = np.clip(color / max(mean, 0.004) * 0.5, 0, 1)
        sheets["color"][spot] = srgb(detail * (1 - glass[..., None]) + color * glass[..., None])
        sheets["normal"][spot] = load(day, "NormalGL")
        sheets["surface"][spot] = np.dstack([rough, metal, glass])
        if lit:
            light = load(lit, "Emission")
        else:
            light = glass[..., None] * np.array([1.0, 0.86, 0.62], np.float32) * 0.8
        sheets["light"][spot] = light
        mask = light.max(axis=2) if lit else glass
        (cols, x), (rows, y) = grid(mask, 0), grid(mask, 1)
        print(f"{i} {day}: vec4({cols}.0, {rows}.0, {x:.4f}, {y:.4f}) стекло {glass.mean():.2f}, "
              f"стена {mean:.3f}, шерох. {low:.2f}..{high:.2f}, свет {light.mean():.3f}")
    for kind, sheet in sheets.items():
        save(sheet, f"facade_{kind}.jpg")


def surfaces():
    for alias, name in SURFACES.items():
        for suffix, kind in (("diff", "Color"), ("nor", "NormalGL"), ("rough", "Roughness")):
            save(load(name, kind), f"{alias}_{suffix}.jpg")


def cut_leaves(name):
    """Отдельные листья набора, черенком вниз."""
    rgb = Image.open(source(name, "Color")).convert("RGB")
    alpha = Image.open(source(name, "Opacity")).convert("L")
    solid = np.asarray(alpha.resize((128, 128))) > 100
    seen, found = np.zeros_like(solid), []
    for start in zip(*np.nonzero(solid)):
        if seen[start]:
            continue
        stack, cells = [start], []
        seen[start] = True
        while stack:
            y, x = stack.pop()
            cells.append((y, x))
            for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= ny < 128 and 0 <= nx < 128 and solid[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        if len(cells) > 60:
            ys, xs = zip(*cells)
            k = rgb.width / 128
            box = [int(v * k) for v in (min(xs) - 1, min(ys) - 1, max(xs) + 2, max(ys) + 2)]
            leaf = rgb.crop(box)
            leaf.putalpha(alpha.crop(box))
            found.append(leaf)
    print(name, "листьев", len(found))
    return found


def put(canvas, leaf, x, y, length, angle, width=None):
    """Лист основанием в точке (x, y), растёт под углом angle (0 = вверх)."""
    w = width or length * leaf.width / leaf.height
    pad = Image.new("RGBA", (int(length * 2), int(length * 2)))
    pad.paste(leaf.resize((max(1, int(w)), int(length))), (int(length - w / 2), 0))
    pad = pad.rotate(-angle, Image.BICUBIC)
    canvas.alpha_composite(pad, (int(x - length), int(y - length))) if (
        x >= length and y >= length
    ) else canvas.paste(pad, (int(x - length), int(y - length)), pad)


def bleed(image):
    """Цвет под прозрачностью: средний цвет листвы, чтобы мипы не давали светлой каймы."""
    data = np.asarray(image).astype(np.float32)
    a = data[..., 3:] / 255
    mean = (data[..., :3] * a).sum((0, 1)) / a.sum()
    data[..., :3] = data[..., :3] * a + mean * (1 - a)
    return Image.fromarray(data.astype(np.uint8))


def foliage():
    rng = random.Random(7)
    leaves = cut_leaves("LeafSet024") + cut_leaves("LeafSet022")
    canvas = Image.new("RGBA", (512, 512))
    for i in range(150):
        far = math.sqrt(rng.random()) * 175
        turn = rng.random() * math.tau
        x, y = 256 + math.cos(turn) * far, 256 + math.sin(turn) * far
        angle = math.degrees(math.atan2(math.cos(turn), -math.sin(turn))) + rng.uniform(-60, 60)
        leaf = rng.choice(leaves)
        shade = rng.uniform(0.55, 1.0) * (0.6 + 0.4 * i / 150)
        dark = Image.merge("RGBA", [c.point(lambda v, s=shade: int(v * s)) for c in leaf.split()[:3]] + [leaf.split()[3]])
        put(canvas, dark, x, y, rng.uniform(52, 80), angle)
    bleed(canvas).save(OUT / "leaves.png")

    # Перистый лист: узкие листочки вдоль жилки, жилка снизу вверх.
    narrow = cut_leaves("LeafSet022")
    canvas = Image.new("RGBA", (256, 1024))
    for i in range(62):
        t = i / 61
        y = 990 - t * 930
        length = 128 * math.sin(math.pi * min(0.12 + t * 0.86, 1.0)) ** 0.55 + 8
        for side in (-1, 1):
            leaf = rng.choice(narrow)
            shade = rng.uniform(0.7, 1.0)
            leaf = Image.merge("RGBA", [c.point(lambda v, s=shade: int(v * s)) for c in leaf.split()[:3]] + [leaf.split()[3]])
            put(canvas, leaf, 128, y, length, side * (62 - 38 * t + rng.uniform(-5, 5)), 15)
    stem = Image.new("RGBA", (6, 960), (150, 150, 84, 255))
    canvas.paste(stem, (125, 60), stem)
    bleed(canvas).save(OUT / "frond.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    facades()
    surfaces()
    foliage()
