"""Собирает реалистичного персонажа дополнением MPFB2 (MakeHuman, ассеты CC0) и выгружает в игру.

    blender -b --python tools/blender/human.py -- art/characters/hero.json

Нужны дополнение MPFB2 (Blender → Extensions) и системный набор ассетов MakeHuman,
установленный в MPFB. Без --factory-startup: дополнение подгружается из настроек Blender.

Описание (JSON), примеры — art/characters/*.json:
    out          — папка результата от корня репозитория;
    texture_size — сторона текстур в пикселях;
    base       — human_info MPFB: телосложение, кожа, глаза, брови; name — префикс файлов.
                 Причёска в base (hair) попадает в каждый наряд и в модель в белье;
    outfits    — наряды: имя → список mhclo одежды и обуви;
    hair       — необязательно: сменные причёски, имя → mhclo;
    skins      — вместе с underwear: тона кожи, имя → mhmat (первый — в модели в белье);
    underwear  — бельё, которое рисуется на коже: цвет и части pieces. У части — кости bones,
                 вершины которых закрашиваются, и полоса высоты от below до above метров
                 вокруг начала кости around; smooth — радиус сглаживания тела под ней, м.
                 top — фигурный верх: отступ бретелей от центра, ширина, глубина выреза
                 и проймы в метрах (см. alisa.json).

Результат в папке out (у всех файлов один и тот же скелет game_engine):
    <name>_<наряд>.glb   — тело в наряде, скрытое одеждой тело удалено; материал кожи «Skin»;
    <name>_underwear.glb — тело без одежды с бельём на коже; материал кожи «SkinUnderwear»;
    hair_<имя>.glb       — причёска с серой текстурой под окраску, материал «Hair»;
    <name>_skin_<тон>.png и <name>_skin_<тон>_underwear.png — текстуры кожи для замены в игре;
    рядом <name>_skin_<тон>_normal.png — карта нормалей пор, построенная из диффуза.
"""

import json
import sys
from pathlib import Path

import bpy
import numpy as np
from bl_ext.blender_org.mpfb.services import (
    AssetService,
    ExportService,
    HumanService,
    ObjectService,
    TargetService,
)

ROOT = Path(__file__).resolve().parents[2]
DEFAULTS = {
    "rig": "game_engine",
    "skin_material_type": "GAMEENGINE",
    "eyes_material_type": "GAMEENGINE",
    "clothes_material_type": "GAMEENGINE",
    "targets": [],
    "proxy": "",
    "hair": "",
    "clothes": [],
}
SKIN = "Skin"
SKIN_UNDERWEAR = "SkinUnderwear"
HAIR = "Hair"
## Средняя яркость серой причёски: окраска в игре умножает текстуру на цвет.
HAIR_BRIGHTNESS = 0.75
LUMA = np.array([0.299, 0.587, 0.114])
SMOOTH_PASSES = 3
## Насколько радиусов сглаживания за краем полосы ещё берутся соседи.
SMOOTH_REACH = 3.0
## Процедурное усиление кожи: стандартный диффуз гладкий, поры и тон добавляются шумом.
SKIN_SEED = 1234
SKIN_SATURATION = 1.12
SKIN_CONTRAST = 1.05
PORE_COARSE = 0.045
PORE_FINE = 0.018
NORMAL_STRENGTH = 8.0


def build(base: dict, **extra) -> bpy.types.Object:
    bpy.ops.wm.read_homefile(use_empty=True)
    human = dict(DEFAULTS)
    human.update(base)
    human.update(extra)
    settings = HumanService.get_default_deserialization_settings()
    settings["subdiv_levels"] = 0
    basemesh = HumanService.deserialize_from_dict(human, settings)
    TargetService.bake_targets(basemesh)
    ExportService.bake_modifiers_remove_helpers(basemesh, bake_masks=True)
    enhance_embedded_skin(basemesh)
    return basemesh


def rig_of(basemesh: bpy.types.Object) -> bpy.types.Object:
    return basemesh.parent or basemesh


def shrink_images(objects: list, size: int) -> None:
    for image in _images(objects):
        if max(image.size) > size:
            image.scale(size, size)
            image.pack()


def _images(objects: list) -> set:
    found = set()
    for obj in objects:
        for slot in obj.material_slots:
            if slot.material and slot.material.node_tree:
                for node in slot.material.node_tree.nodes:
                    if node.type == "TEX_IMAGE" and node.image:
                        found.add(node.image)
    return found


def _box_blur(values: np.ndarray, radius: int) -> np.ndarray:
    """Скользящее среднее по обеим осям: размытие шума без scipy."""
    if radius <= 0:
        return values
    result = values.astype(np.float64)
    window = 2 * radius + 1
    for axis in (0, 1):
        padding = [(0, 0), (0, 0)]
        padding[axis] = (radius, radius)
        padded = np.pad(result, padding, mode="edge")
        cumulative = np.cumsum(padded, axis=axis)
        zero_shape = list(cumulative.shape)
        zero_shape[axis] = 1
        cumulative = np.concatenate(
            [np.zeros(zero_shape), cumulative], axis=axis
        )
        slices_low = [slice(None), slice(None)]
        slices_low[axis] = slice(0, -window)
        slices_high = [slice(None), slice(None)]
        slices_high[axis] = slice(window, None)
        result = (cumulative[tuple(slices_high)] - cumulative[tuple(slices_low)]) / window
    return result.astype(np.float32)


def enhance_skin(pixels: np.ndarray) -> np.ndarray:
    """Живая кожа поверх гладкого диффуза: насыщенность, контраст и мелкий рельеф пор."""
    result = pixels.copy()
    rgb = result[..., :3].astype(np.float32)
    luma = rgb @ LUMA
    rgb = luma[..., None] + (rgb - luma[..., None]) * SKIN_SATURATION
    mean = float(luma.mean())
    rgb = mean + (rgb - mean) * SKIN_CONTRAST
    height, width = luma.shape
    rng = np.random.default_rng(SKIN_SEED)
    coarse = _box_blur(
        rng.standard_normal((height, width)).astype(np.float32),
        max(1, width // 512),
    )
    fine = _box_blur(rng.standard_normal((height, width)).astype(np.float32), 1)
    factor = (
        1.0
        + PORE_COARSE * coarse / max(float(coarse.std()), 1e-6)
        + PORE_FINE * fine / max(float(fine.std()), 1e-6)
    )
    result[..., :3] = np.clip(rgb * factor[..., None], 0.0, 1.0)
    return result


def detail_normal(pixels: np.ndarray) -> np.ndarray:
    """Карта нормалей из мелкого рельефа диффуза: поры без отдельной текстуры."""
    luma = pixels[..., :3] @ LUMA
    height, width = luma.shape
    detail = luma - _box_blur(luma, max(2, width // 256))
    grad_y, grad_x = np.gradient(detail)
    normal = np.dstack(
        (
            -grad_x * NORMAL_STRENGTH,
            -grad_y * NORMAL_STRENGTH,
            np.ones_like(luma),
        )
    )
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    result = np.ones((*luma.shape, 4), dtype=np.float32)
    result[..., :3] = normal * 0.5 + 0.5
    return result


def enhance_embedded_skin(basemesh: bpy.types.Object) -> None:
    """Тот же диффуз кожи, что встраивается в GLB нарядов, не остаётся гладким."""
    if not basemesh.material_slots or basemesh.material_slots[0].material is None:
        return
    material = basemesh.material_slots[0].material
    if material.node_tree is None:
        return
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and "diffuse" in node.image.name.lower():
            image = node.image
            width, height = image.size
            pixels = np.array(image.pixels[:], dtype=np.float32).reshape(height, width, 4)
            image.pixels.foreach_set(enhance_skin(pixels).ravel())
            image.pack()


def export(objects: list, target: Path) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    target.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(target),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_animations=False,
        export_morph=False,
        export_yup=True,
    )
    print("Готово:", target.relative_to(ROOT))


def body_material(basemesh: bpy.types.Object, name: str) -> bpy.types.Material:
    material = basemesh.material_slots[0].material
    material.name = name
    return material


def skin_pixels(mhmat: str, size: int) -> np.ndarray:
    path = Path(AssetService.find_asset_absolute_path(mhmat, asset_subdir="skins"))
    texture = next(
        line.split(maxsplit=1)[1].strip()
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.startswith("diffuseTexture")
    )
    image = bpy.data.images.load(str(path.parent / texture))
    image.scale(size, size)
    pixels = np.array(image.pixels[:], dtype=np.float32).reshape(size, size, 4)
    bpy.data.images.remove(image)
    return enhance_skin(pixels)


def save_png(pixels: np.ndarray, target: Path) -> None:
    height, width = pixels.shape[:2]
    image = bpy.data.images.new(target.stem, width, height, alpha=True)
    image.pixels.foreach_set(pixels.ravel())
    image.filepath_raw = str(target)
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)
    print("Готово:", target.relative_to(ROOT))


def _vertex_bones(basemesh: bpy.types.Object) -> tuple:
    """Для каждой вершины: кость с наибольшим весом и высота в мире."""
    rig = rig_of(basemesh)
    bones = {
        group.index: group.name
        for group in basemesh.vertex_groups
        if group.name in rig.data.bones
    }
    dominant = []
    heights = []
    for vertex in basemesh.data.vertices:
        weights = [item for item in vertex.groups if item.group in bones]
        strongest = max(weights, key=lambda item: item.weight, default=None)
        dominant.append(bones[strongest.group] if strongest else None)
        heights.append((basemesh.matrix_world @ vertex.co).z)
    return dominant, heights


def _band(basemesh: bpy.types.Object, piece: dict) -> tuple:
    rig = rig_of(basemesh)
    center = (rig.matrix_world @ rig.data.bones[piece["around"]].head_local).z
    return center - piece["below"], center + piece["above"]


def smooth_under(basemesh: bpy.types.Object, pieces: list, vertex_bones: tuple) -> None:
    """Сглаживает рельеф тела под частями белья с полем smooth — радиусом в метрах.

    Вершина усредняется с соседями по расстоянию, а не по рёбрам: густая сетка мелких
    деталей сглаживается так же, как редкая. Соседи берутся и чуть за краем полосы,
    чтобы край белья не проседал. vertex_bones — результат _vertex_bones до сглаживания.
    """
    dominant, heights = vertex_bones
    heights = np.array(heights)
    mesh = basemesh.data
    local = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", local)
    matrix = np.array(basemesh.matrix_world)
    rotation, offset = matrix[:3, :3], matrix[:3, 3]
    world = local.reshape(-1, 3) @ rotation.T + offset
    for piece in pieces:
        radius = piece.get("smooth", 0.0)
        if radius <= 0.0:
            continue
        low, high = _band(basemesh, piece)
        allowed = set(piece["bones"])
        torso = np.array([bone in allowed for bone in dominant])
        targets = np.flatnonzero(torso & (heights >= low) & (heights <= high))
        reach = SMOOTH_REACH * radius
        sources = np.flatnonzero(torso & (heights >= low - reach) & (heights <= high + reach))
        for _ in range(SMOOTH_PASSES):
            distance = ((world[targets, None, :] - world[None, sources, :]) ** 2).sum(-1)
            weights = np.exp(-distance / (2.0 * radius**2))
            world[targets] = weights @ world[sources] / weights.sum(1, keepdims=True)
    local = (world - offset) @ np.linalg.inv(rotation).T
    mesh.vertices.foreach_set("co", local.ravel())
    mesh.update()


def underwear_mask(
    basemesh: bpy.types.Object, pieces: list, size: int, vertex_bones: tuple
) -> np.ndarray:
    """Маска ткани: 0 — вне одежды, 1 — основная ткань, отделка меняет яркость."""
    dominant, heights = vertex_bones
    uvs = basemesh.data.uv_layers.active.data
    xs = [(basemesh.matrix_world @ vertex.co).x for vertex in basemesh.data.vertices]
    mask = np.zeros((size, size), dtype=np.float32)
    for piece in pieces:
        band = _band(basemesh, piece)
        allowed = set(piece["bones"])
        for polygon in basemesh.data.polygons:
            if not all(dominant[index] in allowed for index in polygon.vertices):
                continue
            corners = [
                (uvs[loop].uv * size, heights[index], xs[index])
                for loop, index in zip(polygon.loop_indices, polygon.vertices)
            ]
            for index in range(1, len(corners) - 1):
                triangle = (corners[0], corners[index], corners[index + 1])
                _fill_triangle(mask, triangle, band, piece.get("top"))
    return mask


def _top_fabric(x: np.ndarray, z: np.ndarray, band: tuple, top: dict) -> np.ndarray:
    """Крой в координатах тела: изгиб выреза, бретели через плечи и двойной кант."""
    low, high = band
    offset = top["strap_offset"]
    side = np.abs(x) - offset
    neck = top["neck_drop"] * (np.minimum(side, 0.0) / offset) ** 2
    armhole = top["side_drop"] * np.clip(side / 0.046, 0.0, 1.0) ** 2
    edge = high - neck - armhole - z
    strap = top["strap_width"] / 2 - np.abs(side)
    depth = np.minimum(z - low, np.maximum(edge, strap))
    # Отделка остаётся непрозрачной, как и основная ткань.
    piping = np.where(depth < 0.004, 0.56, 1.0)
    piping += 0.55 * np.exp(-((depth - 0.007) / 0.0018) ** 2)
    return np.where(depth >= 0, piping, 0.0)


def _fill_triangle(mask: np.ndarray, corners: tuple, band: tuple, top: dict | None) -> None:
    """Интерполирует координаты тела на UV-треугольнике для выкройки."""
    (a, za, xa), (b, zb, xb), (c, zc, xc) = corners
    if max(za, zb, zc) < band[0] or (not top and min(za, zb, zc) > band[1]):
        return
    size = mask.shape[0]
    xs = [a.x, b.x, c.x]
    ys = [a.y, b.y, c.y]
    x0, x1 = max(int(min(xs)) - 1, 0), min(int(max(xs)) + 2, size)
    y0, y1 = max(int(min(ys)) - 1, 0), min(int(max(ys)) + 2, size)
    if x0 >= x1 or y0 >= y1:
        return
    grid_y, grid_x = np.mgrid[y0:y1, x0:x1] + 0.5
    area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
    if abs(area) < 1e-9:
        return
    w1 = ((b.x - grid_x) * (c.y - grid_y) - (c.x - grid_x) * (b.y - grid_y)) / area
    w2 = ((c.x - grid_x) * (a.y - grid_y) - (a.x - grid_x) * (c.y - grid_y)) / area
    w3 = 1.0 - w1 - w2
    z = w1 * za + w2 * zb + w3 * zc
    margin = -0.02
    inside = (w1 >= margin) & (w2 >= margin) & (w3 >= margin)
    if top:
        fabric = _top_fabric(w1 * xa + w2 * xb + w3 * xc, z, band, top)
    else:
        fabric = (z >= band[0]) & (z <= band[1])
    region = mask[y0:y1, x0:x1]
    np.maximum(region, fabric, out=region, where=inside)


def dress_in_underwear(pixels: np.ndarray, mask: np.ndarray, color: list) -> np.ndarray:
    result = pixels.copy()
    luma = pixels[..., :3] @ LUMA
    shade = 0.55 + 0.45 * luma / max(float(luma.mean()), 1e-3)
    covered = mask > 0
    tinted = np.array(color) * (shade[covered] * mask[covered])[:, None]
    result[covered, :3] = np.clip(tinted, 0.0, 1.0)
    return result


def grey_hair(hair: bpy.types.Object) -> None:
    for slot in hair.material_slots:
        slot.material.name = HAIR
    for image in _images([hair]):
        pixels = np.array(image.pixels[:], dtype=np.float32).reshape(-1, 4)
        luma = pixels[:, :3] @ LUMA
        opaque = pixels[:, 3] > 0.5
        mean = float(luma[opaque].mean()) if opaque.any() else float(luma.mean())
        grey = np.clip(luma * (HAIR_BRIGHTNESS / max(mean, 1e-3)), 0.0, 1.0)
        pixels[:, :3] = grey[:, None]
        image.pixels.foreach_set(pixels.ravel())
        image.pack()


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1 :]
    if len(args) != 1:
        sys.exit(__doc__)
    spec = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    out = ROOT / spec["out"]
    size = spec["texture_size"]
    base = spec["base"]
    prefix = base["name"]

    for name, clothes in spec["outfits"].items():
        basemesh = build(base, clothes=clothes)
        body_material(basemesh, SKIN)
        objects = [rig_of(basemesh), *rig_of(basemesh).children_recursive]
        shrink_images(objects, size)
        export(objects, out / f"{prefix}_{name}.glb")

    if "underwear" in spec:
        export_underwear(spec, out, size, prefix)

    for name, mhclo in spec.get("hair", {}).items():
        basemesh = build(base, hair=mhclo)
        rig = rig_of(basemesh)
        hair = ObjectService.find_object_of_type_amongst_nearest_relatives(basemesh, "Hair")
        grey_hair(hair)
        shrink_images([hair], size)
        export([rig, hair], out / f"hair_{name}.glb")


def export_underwear(spec: dict, out: Path, size: int, prefix: str) -> None:
    basemesh = build(spec["base"])
    pieces = spec["underwear"]["pieces"]
    vertex_bones = _vertex_bones(basemesh)
    mask = underwear_mask(basemesh, pieces, size, vertex_bones)
    smooth_under(basemesh, pieces, vertex_bones)
    for tone, mhmat in spec["skins"].items():
        pixels = skin_pixels(mhmat, size)
        save_png(pixels, out / f"{prefix}_skin_{tone}.png")
        save_png(detail_normal(pixels), out / f"{prefix}_skin_{tone}_normal.png")
        underwear = dress_in_underwear(pixels, mask, spec["underwear"]["color"])
        save_png(underwear, out / f"{prefix}_skin_{tone}_underwear.png")
    material = body_material(basemesh, SKIN_UNDERWEAR)
    first_tone = next(iter(spec["skins"]))
    dressed = bpy.data.images.load(str(out / f"{prefix}_skin_{first_tone}_underwear.png"))
    dressed.pack()
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and "diffuse" in node.image.name.lower():
            node.image = dressed
    objects = [rig_of(basemesh), *rig_of(basemesh).children_recursive]
    shrink_images(objects, size)
    export(objects, out / f"{prefix}_underwear.glb")


main()
