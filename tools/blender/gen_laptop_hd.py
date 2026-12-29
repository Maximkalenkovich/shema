"""Генератор реалистичного ноутбука (laptop_hd) на базе pbr_factory."""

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
    """Простой Principled-материал без карт (клавиши, экран, пластик)."""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def box_verts(bm: bmesh.types.BMesh, center: tuple, size: tuple, mat_idx: int, bevel: float = 0.0):
    """Прямоугольный бокс; возвращает список вершин (нужно для поворота крышки)."""
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=4 if bevel > 0.002 else 1, affect="EDGES", clamp_overlap=True)
    return verts


def cyl(bm: bmesh.types.BMesh, center: tuple, radius: float, depth: float, mat_idx: int, axis: str = "Z", segs: int = 16):
    """Цилиндр вдоль оси X/Y/Z с центром в точке center."""
    res = bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=depth)
    verts = res["verts"]
    rot = {"Z": Matrix.Identity(4), "Y": Matrix.Rotation(math.pi / 2, 4, "X"), "X": Matrix.Rotation(math.pi / 2, 4, "Y")}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ rot, verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


def build_laptop_keys(mats: list) -> bpy.types.Mesh:
    """Клавиатура отдельным мешком без сабдива: 70 клавиш + пробел (чтобы не раздувать GLB)."""
    bm = bmesh.new()
    box_verts(bm, (0.0, -0.035, 0.0175), (0.315, 0.115, 0.002), 1)
    for row in range(5):
        ky = -0.082 + row * 0.0245
        for col in range(14):
            kx = -0.15 + col * 0.0231
            box_verts(bm, (kx, ky, 0.0195), (0.019, 0.019, 0.0035), 1, bevel=0.001)
    box_verts(bm, (0.0, 0.045, 0.0195), (0.11, 0.019, 0.0035), 1, bevel=0.001)
    mesh = bpy.data.meshes.new("laptop_hd_keys")
    for m in mats:
        mesh.materials.append(m)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def build_laptop(mats: list) -> bpy.types.Mesh:
    """Ноутбук 36×25 см: алюминиевый корпус, клавиатура по клавишам, тачпад, открытая крышка с экраном.

    Индексы материалов: 0 — алюминий, 1 — чёрный пластик, 2 — экран, 3 — тёмная дека, 4 — тачпад.
    """
    bm = bmesh.new()
    # Корпус и верхняя дека
    box_verts(bm, (0.0, 0.0, 0.008), (0.36, 0.25, 0.016), 0, bevel=0.007)
    box_verts(bm, (0.0, 0.0, 0.0165), (0.345, 0.235, 0.002), 3)

    # Тачпад и кнопки под ним
    box_verts(bm, (0.0, 0.095, 0.0175), (0.105, 0.068, 0.002), 4, bevel=0.002)
    box_verts(bm, (0.0, 0.095, 0.0165), (0.105, 0.068, 0.0015), 1)

    # Порты по бокам и петли крышки
    for py in (-0.06, 0.01):
        box_verts(bm, (-0.18, py, 0.008), (0.003, 0.028, 0.007), 1)
    box_verts(bm, (0.18, -0.03, 0.008), (0.003, 0.026, 0.007), 1)
    for hx in (-0.12, 0.12):
        cyl(bm, (hx, -0.118, 0.018), 0.008, 0.07, 1, axis="X")

    # Крышка: собираем вертикально, затем отклоняем назад на ~12° вокруг петель
    lid_verts = []
    lid_verts += box_verts(bm, (0.0, -0.118, 0.136), (0.36, 0.014, 0.24), 0, bevel=0.006)
    lid_verts += box_verts(bm, (0.0, -0.1105, 0.136), (0.34, 0.003, 0.22), 1)
    lid_verts += box_verts(bm, (0.0, -0.108, 0.134), (0.325, 0.003, 0.205), 2, bevel=0.001)
    lid_verts += cyl(bm, (0.0, -0.107, 0.242), 0.0035, 0.003, 1, axis="Y", segs=10)
    hinge = Vector((0.0, -0.118, 0.016))
    tilt = Matrix.Translation(hinge) @ Matrix.Rotation(0.21, 4, "X") @ Matrix.Translation(-hinge)
    live = {v for v in lid_verts if v.is_valid}
    bmesh.ops.transform(bm, matrix=tilt, verts=list(live))

    mesh = bpy.data.meshes.new("laptop_hd")
    for m in mats:
        mesh.materials.append(m)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def finish_obj(name: str, mesh: bpy.types.Mesh, subsurf: int = 0) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    pf.smart_uv(obj)
    if name.endswith("_keys"):
        for poly in obj.data.polygons:
            poly.use_smooth = False
    else:
        pf.apply_highpoly(obj, bevel_width=0.0012, subsurf_levels=subsurf)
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
    cam.location = (0.42, 0.48, 0.34)
    cam.rotation_euler = (Vector((0.0, -0.02, 0.08)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    light_data = bpy.data.lights.new("key", "AREA")
    light_data.energy = 60
    light_data.size = 1.2
    light = bpy.data.objects.new("key", light_data)
    scene.collection.objects.link(light)
    light.location = (0.8, 0.8, 1.2)
    light.rotation_euler = (Vector((0, 0, 0.1)) - light.location).to_track_quat("-Z", "Y").to_euler()

    out_path.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    alu = simple_mat("LaptopHD_Alu", (0.46, 0.47, 0.49), roughness=0.34, metallic=0.85)
    black = simple_mat("LaptopHD_BlackPlastic", (0.012, 0.012, 0.014), roughness=0.55)
    screen = simple_mat("LaptopHD_Screen", (0.004, 0.006, 0.010), roughness=0.14, metallic=0.15)
    deck = simple_mat("LaptopHD_Deck", (0.03, 0.03, 0.032), roughness=0.45)
    trackpad = simple_mat("LaptopHD_Trackpad", (0.05, 0.05, 0.055), roughness=0.3)

    finish_obj("laptop_hd", build_laptop([alu, black, screen, deck, trackpad]))
    finish_obj("laptop_hd_keys", build_laptop_keys([alu, black, screen, deck, trackpad]))

    BLEND_DIR.mkdir(parents=True, exist_ok=True)
    blend_path = BLEND_DIR / "laptop_hd.blend"
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    glb_path = pf.export_glb("laptop_hd")
    render_preview(PREVIEW_DIR / "laptop_hd.jpg")
    print(f"[laptop_hd] сохранено: {glb_path.name} ({glb_path.stat().st_size // 1024} КБ), {blend_path.name}")


if __name__ == "__main__":
    main()
