"""Базовая фабрика высокополигональных PBR-объектов для Blender (art/library)."""

import math
from pathlib import Path
import bmesh
import bpy
import numpy as np
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[2]
MODELS_DIR = ROOT / "art" / "library" / "models"
TEXTURES_DIR = ROOT / "art" / "library" / "textures"
# 1K хватает для мебели с повтором текстуры и бережёт 4 ГБ видеопамяти.
TEXTURE_SIZE = 1024


def create_pbr_material(name: str, prefix: str | None = None) -> bpy.types.Material:
    """Создаёт материал Principled BSDF с 4 PBR-нодами (Base Color, Roughness, Metallic, Normal)."""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    output = nodes.new("ShaderNodeOutputMaterial")
    output.location = (400, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (100, 0)
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])

    tex_coord = nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-800, 0)
    base = prefix or name.lower()

    def add_tex(label: str, filename: str, y: int, colorspace: str = "Non-Color", fill: tuple = (0.0, 0.0, 0.0, 1.0)):
        tex = nodes.new("ShaderNodeTexImage")
        tex.label = label
        tex.location = (-500, y)
        img = bpy.data.images.new(name=filename, width=64, height=64)
        img.filepath = filename
        img.colorspace_settings.name = colorspace
        img.pixels.foreach_set(list(fill) * (64 * 64))
        tex.image = img
        links.new(tex_coord.outputs["UV"], tex.inputs["Vector"])
        return tex

    links.new(
        add_tex("Base Color", f"{base}_color_4k.png", 300, "sRGB", (0.5, 0.5, 0.5, 1.0)).outputs["Color"],
        bsdf.inputs["Base Color"],
    )
    links.new(
        add_tex("Roughness", f"{base}_roughness_4k.png", 50, "Non-Color", (0.75, 0.75, 0.75, 1.0)).outputs["Color"],
        bsdf.inputs["Roughness"],
    )
    links.new(
        add_tex("Metallic", f"{base}_metallic_4k.png", -200, "Non-Color", (0.0, 0.0, 0.0, 1.0)).outputs["Color"],
        bsdf.inputs["Metallic"],
    )

    tex_normal = add_tex("Normal", f"{base}_normal_4k.png", -450, "Non-Color", (0.5, 0.5, 1.0, 1.0))
    normal_map = nodes.new("ShaderNodeNormalMap")
    normal_map.location = (-200, -450)
    links.new(tex_normal.outputs["Color"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def _read_pixels(path: Path) -> np.ndarray:
    """RGB-пиксели картинки, уменьшенной до TEXTURE_SIZE, в значениях файла (0..1)."""
    img = bpy.data.images.load(str(path), check_existing=False)
    img.scale(TEXTURE_SIZE, TEXTURE_SIZE)
    pixels = np.empty(TEXTURE_SIZE * TEXTURE_SIZE * 4, dtype=np.float32)
    img.pixels.foreach_get(pixels)
    bpy.data.images.remove(img)
    return pixels.reshape(TEXTURE_SIZE, TEXTURE_SIZE, 4)[:, :, :3]


def _stains() -> np.ndarray:
    """Бесшовные пятна 0..1: сумма волн с целым числом периодов, фаза от постоянного seed."""
    rng = np.random.default_rng(7)
    axis = np.linspace(0.0, 2.0 * np.pi, TEXTURE_SIZE, endpoint=False, dtype=np.float32)
    x, y = np.meshgrid(axis, axis)
    total = np.zeros_like(x)
    for _ in range(40):
        fx, fy = rng.integers(-9, 10, size=2)
        total += np.sin(fx * x + fy * y + rng.uniform(0, 2 * np.pi)) / (1.0 + np.hypot(fx, fy))
    return (total - total.min()) / (total.max() - total.min())


def bake_albedo(name: str, diff: Path, ao: Path | None, tint: tuple | None, wear: float) -> bpy.types.Image:
    """Готовый цвет материала в art/library/textures: ткань перекрашена в tint, AO и пятна внутри.

    tint задаёт средний цвет в sRGB: рисунок берётся из яркости, поэтому жёлтая
    исходная ткань может стать бордовой. Без tint родной цвет сохраняется.
    """
    color = _read_pixels(diff)
    if tint is not None:
        luma = color @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
        pattern = luma / max(float(luma.mean()), 1e-3)
        color = pattern[:, :, None] * np.array(tint[:3], dtype=np.float32)
    if ao is not None:
        color = color * (0.4 + 0.6 * _read_pixels(ao))
    dirt = np.clip((_stains() - 0.35) / 0.4, 0.0, 1.0)[:, :, None]
    color = color * (1.0 - wear * 0.2 * (1.0 - dirt))

    rgba = np.ones((TEXTURE_SIZE, TEXTURE_SIZE, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(color, 0.0, 1.0)
    TEXTURES_DIR.mkdir(parents=True, exist_ok=True)
    img = bpy.data.images.new(f"{name}_albedo", TEXTURE_SIZE, TEXTURE_SIZE)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = str(TEXTURES_DIR / f"{name}_albedo.png")
    img.file_format = "PNG"
    img.save()
    return img


def create_ph_material(
    name: str,
    folder: Path,
    asset_id: str,
    res: str = "2k",
    metallic_fallback: float = 0.0,
    roughness_fallback: float = 0.85,
    uv_scale: float = 1.0,
    wear: float = 0.45,
    disp_scale: float = 0.006,
    tint: tuple | None = None,
) -> bpy.types.Material:
    """PBR-материал Poly Haven: Base Color + AO + процедурный износ + Roughness + Normal + Displacement."""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    output = nodes.new("ShaderNodeOutputMaterial")
    output.location = (700, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (380, 0)
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])

    tex_coord = nodes.new("ShaderNodeTexCoord")
    tex_coord.location = (-1150, 0)
    mapping = nodes.new("ShaderNodeMapping")
    mapping.location = (-950, 0)
    mapping.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    links.new(tex_coord.outputs["UV"], mapping.inputs["Vector"])

    def find(suffix: str) -> Path | None:
        path = folder / f"{asset_id}_{suffix}_{res}.jpg"
        return path if path.exists() else None

    def load_map(label: str, suffix: str, y: int, colorspace: str):
        path = find(suffix)
        if path is None:
            return None
        tex = nodes.new("ShaderNodeTexImage")
        tex.label = label
        tex.location = (-680, y)
        img = bpy.data.images.load(str(path), check_existing=True)
        img.colorspace_settings.name = colorspace
        if img.size[0] > TEXTURE_SIZE:
            img.scale(TEXTURE_SIZE, TEXTURE_SIZE)
            img.pack()
        tex.image = img
        links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
        return tex

    # glTF переносит только прямую связь «текстура → Base Color», цепочки нод теряются,
    # поэтому оттенок, AO и износ запекаются в отдельную картинку.
    diff_path = find("diff")
    if diff_path is not None:
        diff = nodes.new("ShaderNodeTexImage")
        diff.label = "Base Color"
        diff.location = (-680, 420)
        diff.image = bake_albedo(name, diff_path, find("ao"), tint, wear)
        links.new(mapping.outputs["Vector"], diff.inputs["Vector"])
        links.new(diff.outputs["Color"], bsdf.inputs["Base Color"])

    rough = load_map("Roughness", "rough", -80, "Non-Color")
    if rough is not None:
        links.new(rough.outputs["Color"], bsdf.inputs["Roughness"])
    else:
        bsdf.inputs["Roughness"].default_value = roughness_fallback

    metal = load_map("Metallic", "metal", -320, "Non-Color")
    if metal is not None:
        links.new(metal.outputs["Color"], bsdf.inputs["Metallic"])
    else:
        bsdf.inputs["Metallic"].default_value = metallic_fallback

    normal = load_map("Normal", "nor_gl", -560, "Non-Color")
    if normal is not None:
        normal_map = nodes.new("ShaderNodeNormalMap")
        normal_map.inputs["Strength"].default_value = 1.15
        normal_map.location = (-300, -560)
        links.new(normal.outputs["Color"], normal_map.inputs["Color"])
        links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])

    disp = load_map("Displacement", "disp", -800, "Non-Color")
    if disp is not None and disp_scale > 0.0:
        disp_node = nodes.new("ShaderNodeDisplacement")
        disp_node.inputs["Scale"].default_value = disp_scale
        disp_node.location = (380, -320)
        links.new(disp.outputs["Color"], disp_node.inputs["Height"])
        links.new(disp_node.outputs["Displacement"], output.inputs["Displacement"])

    return mat


def smart_uv(obj: bpy.types.Object, angle_deg: float = 60.0) -> None:
    """Ровная UV-развёртка через Smart UV Project без растяжений на гранях."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle_deg), island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")


def add_box(bm: bmesh.types.BMesh, center: tuple, size: tuple) -> None:
    """Добавляет параллелепипед по центру и габаритам в метрах."""
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)), verts=verts)


def box_uv(bm: bmesh.types.BMesh) -> None:
    """Базовая UV-проекция в метрах по главной оси нормали."""
    bm.normal_update()
    uv_layer = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        n = face.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        for loop in face.loops:
            co = loop.vert.co
            loop[uv_layer].uv = (co.y, co.z) if axis == 0 else (co.x, co.z) if axis == 1 else (co.x, co.y)


def apply_highpoly(obj: bpy.types.Object, bevel_width: float = 0.006, subsurf_levels: int = 2) -> None:
    """Навешивает Bevel + Subdivision Surface (уровень 2) и включает Shade Smooth."""
    bevel = obj.modifiers.new(name="Bevel", type="BEVEL")
    bevel.width = bevel_width
    bevel.segments = 3
    bevel.limit_method = "ANGLE"

    if subsurf_levels > 0:
        subsurf = obj.modifiers.new(name="Subdivision", type="SUBSURF")
        subsurf.levels = subsurf_levels
        subsurf.render_levels = subsurf_levels

    for poly in obj.data.polygons:
        poly.use_smooth = True

    # Большие плоскости остаются ровными, блик ложится только на скругления.
    weighted = obj.modifiers.new(name="WeightedNormal", type="WEIGHTED_NORMAL")
    weighted.keep_sharp = True


def export_glb(name: str) -> Path:
    """Экспортирует текущую сцену в art/library/models/<name>.glb."""
    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    out = MODELS_DIR / f"{name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(out),
        export_format="GLB",
        export_apply=True,
        export_yup=True,
        export_cameras=False,
        export_lights=False,
        export_image_format="WEBP",
        export_image_quality=85,
    )
    return out
