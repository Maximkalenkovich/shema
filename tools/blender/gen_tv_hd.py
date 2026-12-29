"""Генератор реалистичного CRT-телевизора (tv_hd) на базе pbr_factory."""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BLEND_DIR = ROOT / "art" / "library" / "blend"
PREVIEW_DIR = ROOT / "art" / "library" / "preview"
TEX_ROOT = ROOT / "art" / "vendor" / "polyhaven"

sys.path.insert(0, str(HERE))
import pbr_factory as pf


def simple_mat(name: str, color: tuple, roughness: float = 0.5, metallic: float = 0.0) -> bpy.types.Material:
    """Простой Principled-материал без карт (пластик, стекло экрана)."""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def box(bm: bmesh.types.BMesh, center: tuple, size: tuple, mat_idx: int, bevel: float = 0.0, segments: int = 2):
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=segments, affect="EDGES", clamp_overlap=True)


def cyl(bm: bmesh.types.BMesh, center: tuple, radius: float, depth: float, mat_idx: int, axis: str = "Z", segs: int = 18):
    res = bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=depth)
    verts = res["verts"]
    rot = {"Z": Matrix.Identity(4), "Y": Matrix.Rotation(math.pi / 2, 4, "X"), "X": Matrix.Rotation(math.pi / 2, 4, "Y")}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ rot, verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


def rod(bm: bmesh.types.BMesh, base: tuple, direction: Vector, length: float, radius: float, mat_idx: int) -> Vector:
    """Цилиндр-телескоп от точки base в направлении direction; возвращает конец."""
    end = Vector(base) + direction.normalized() * length
    center = (Vector(base) + end) / 2
    res = bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=radius, radius2=radius * 0.7, depth=length)
    verts = res["verts"]
    quat = Vector((0, 0, 1)).rotation_difference(direction.normalized())
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ quat.to_matrix().to_4x4(), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return end


def ball(bm: bmesh.types.BMesh, center: tuple, radius: float, mat_idx: int):
    res = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=radius)
    verts = res["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx


def tube(bm: bmesh.types.BMesh, center: tuple, width: float, height: float, bulge: float, mat_idx: int, steps: int = 16):
    """Выпуклое стекло кинескопа со скруглёнными углами, смотрит в +Y."""
    grid = []
    for row in range(steps + 1):
        v = row / steps * 2 - 1
        line = []
        for col in range(steps + 1):
            u = col / steps * 2 - 1
            # Квадрат мягко стягивается к скруглённому прямоугольнику.
            x = u * math.sqrt(1 - 0.12 * v * v)
            z = v * math.sqrt(1 - 0.12 * u * u)
            y = bulge * (1 - u * u) * (1 - v * v) ** 0.5 if abs(v) < 1 else 0.0
            line.append(bm.verts.new((center[0] + x * width / 2, center[1] + y, center[2] + z * height / 2)))
        grid.append(line)
    for low, high in zip(grid, grid[1:]):
        for k in range(steps):
            bm.faces.new((low[k + 1], low[k], high[k], high[k + 1])).material_index = mat_idx


def build_tv(mats: list) -> bpy.types.Mesh:
    """Пузатый CRT-телевизор 56×42×46 см: выпуклый экран, ручки, динамик, ручка для переноски, V-антенна.

    Индексы материалов: 0 — корпус, 1 — экран, 2 — чёрный пластик, 3 — металл, 4 — тёмная решётка.
    """
    bm = bmesh.new()
    # Ножки
    for sx in (-0.22, 0.22):
        for sy in (-0.15, 0.15):
            cyl(bm, (sx, sy, 0.02), 0.02, 0.04, 2)

    # Корпус и задняя панель с вентиляцией
    box(bm, (0.0, 0.0, 0.25), (0.56, 0.42, 0.42), 0, bevel=0.04, segments=6)
    box(bm, (0.0, -0.212, 0.25), (0.46, 0.012, 0.32), 2)
    for idx in range(5):
        box(bm, (-0.16 + idx * 0.08, -0.219, 0.36), (0.045, 0.004, 0.12), 4)

    # Рамка экрана и выпуклый кинескоп
    box(bm, (-0.045, 0.202, 0.27), (0.46, 0.03, 0.36), 2, bevel=0.014, segments=4)
    tube(bm, (-0.045, 0.216, 0.27), 0.42, 0.32, 0.028, 1)

    # Полоса управления справа: крутилки и кнопки
    box(bm, (0.235, 0.202, 0.27), (0.075, 0.028, 0.36), 0, bevel=0.006)
    cyl(bm, (0.235, 0.222, 0.365), 0.022, 0.02, 2, axis="Y")
    cyl(bm, (0.235, 0.22, 0.305), 0.016, 0.018, 2, axis="Y")
    for z in (0.24, 0.205, 0.17):
        box(bm, (0.235, 0.218, z), (0.032, 0.012, 0.014), 2, bevel=0.002)

    # Решётка динамика (сетка тёмных точек) под полосой управления
    for col in range(4):
        for row in range(3):
            box(bm, (0.215 + col * 0.014, 0.218, 0.095 + row * 0.014), (0.007, 0.005, 0.007), 4)

    # Фирменная планка спереди снизу
    box(bm, (-0.045, 0.219, 0.075), (0.13, 0.006, 0.022), 3)

    # Верхняя ручка для переноски
    for sx in (-0.18, 0.18):
        box(bm, (sx, -0.02, 0.472), (0.02, 0.03, 0.03), 2)
    cyl(bm, (0.0, -0.02, 0.49), 0.011, 0.38, 2, axis="X")

    # V-образная телескопическая антенна
    cyl(bm, (0.0, -0.12, 0.468), 0.026, 0.02, 2)
    for side in (-1, 1):
        direction = Vector((side * 0.55, -0.30, 1.0))
        mid = rod(bm, (0.0, -0.12, 0.475), direction, 0.38, 0.005, 3)
        end = rod(bm, tuple(mid), direction, 0.30, 0.0035, 3)
        ball(bm, tuple(end), 0.008, 3)

    mesh = bpy.data.meshes.new("tv_hd")
    for m in mats:
        mesh.materials.append(m)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def finish_obj(name: str, mesh: bpy.types.Mesh) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    pf.smart_uv(obj)
    pf.apply_highpoly(obj, bevel_width=0.0015, subsurf_levels=0)
    return obj


def render_preview(out_path: Path) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.render.image_settings.file_format = "JPEG"

    world = bpy.data.worlds.new("PreviewWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.22, 0.22, 0.25, 1.0)
    bg.inputs["Strength"].default_value = 1.2
    scene.world = world

    cam_data = bpy.data.cameras.new("preview_cam")
    cam = bpy.data.objects.new("preview_cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (0.75, 0.95, 0.8)
    cam.rotation_euler = (Vector((0.0, 0.0, 0.28)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    light_data = bpy.data.lights.new("key", "AREA")
    light_data.energy = 220
    light_data.size = 1.6
    light = bpy.data.objects.new("key", light_data)
    scene.collection.objects.link(light)
    light.location = (1.4, 1.6, 2.2)
    light.rotation_euler = (Vector((0, 0, 0.25)) - light.location).to_track_quat("-Z", "Y").to_euler()

    out_path.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    body = pf.create_ph_material(
        "Soviet_Wood", TEX_ROOT / "wood_table_worn", "wood_table_worn",
        uv_scale=2.2, wear=0.65, disp_scale=0.0, tint=(0.48, 0.30, 0.18, 1.0),
    )
    screen = simple_mat("TvHD_Screen", (0.006, 0.009, 0.014), roughness=0.16, metallic=0.1)
    black = simple_mat("TvHD_BlackPlastic", (0.014, 0.014, 0.015), roughness=0.5)
    steel = simple_mat("TvHD_Steel", (0.62, 0.62, 0.64), roughness=0.25, metallic=0.9)
    grille = simple_mat("TvHD_Grille", (0.008, 0.008, 0.008), roughness=0.8)

    finish_obj("tv_hd", build_tv([body, screen, black, steel, grille]))

    BLEND_DIR.mkdir(parents=True, exist_ok=True)
    blend_path = BLEND_DIR / "tv_hd.blend"
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    glb_path = pf.export_glb("tv_hd")
    render_preview(PREVIEW_DIR / "tv_hd.jpg")
    print(f"[tv_hd] сохранено: {glb_path.name} ({glb_path.stat().st_size // 1024} КБ), {blend_path.name}")


if __name__ == "__main__":
    main()
