"""Генератор устаревшей, пожившей своё кровати (old_bed) на базе pbr_factory."""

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

sys.path.insert(0, str(HERE))
import pbr_factory as pf


def _new_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, bevel=0.006, subsurf=2) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    pf.smart_uv(obj)
    obj.data.materials.append(mat)
    pf.apply_highpoly(obj, bevel_width=bevel, subsurf_levels=subsurf)
    return obj


def _build_frame(mat: bpy.types.Material) -> bpy.types.Object:
    """Советская щитовая кровать 70–80-х: глухие спинки из шпона/ДСП, потёртая обвязка, короткие ножки."""
    bm = bmesh.new()
    # 4 короткие советские ножки (чуть сужающиеся к полу — прямоугольные бруски)
    for sx in (-0.50, 0.50):
        for sy in (-0.96, 0.96):
            pf.add_box(bm, (sx, sy, 0.09), (0.055, 0.055, 0.18))

    # Боковые царги и основание
    pf.add_box(bm, (-0.53, 0.0, 0.25), (0.032, 1.92, 0.16))
    pf.add_box(bm, (0.53, 0.0, 0.25), (0.032, 1.92, 0.16))
    pf.add_box(bm, (0.0, 0.0, 0.20), (1.02, 1.90, 0.03))

    # Глухое щитовое изголовье + верхняя накладка-карниз
    pf.add_box(bm, (0.0, -0.97, 0.56), (1.10, 0.036, 0.78))
    pf.add_box(bm, (0.0, -0.97, 0.96), (1.13, 0.05, 0.045))
    # Декоративная утопленная рамка на изголовье (классика советской мебели)
    pf.add_box(bm, (0.0, -0.948, 0.62), (0.94, 0.014, 0.50))

    # Глухое низкое изножье + верхняя накладка
    pf.add_box(bm, (0.0, 0.97, 0.37), (1.10, 0.036, 0.40))
    pf.add_box(bm, (0.0, 0.97, 0.58), (1.13, 0.05, 0.04))

    return _new_obj("old_bed_frame", bm, mat, bevel=0.012, subsurf=0)


def _build_mattress(mat: bpy.types.Material) -> bpy.types.Object:
    """Продавленный по центру старый матрас."""
    bm = bmesh.new()
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation((0.0, 0.0, 0.31)) @ Matrix.Diagonal((1.02, 1.90, 0.19, 1.0)), verts=verts)
    edges = list({e for v in verts for e in v.link_edges})
    bmesh.ops.subdivide_edges(bm, edges=edges, cuts=6, use_grid_fill=True)
    # Прогиб в центральной зоне, где обычно спят
    for v in bm.verts:
        if v.co.z > 0.30:
            dx = v.co.x / 0.51
            dy = (v.co.y + 0.05) / 0.95
            sag = max(0.0, 1.0 - (dx * dx * 1.1 + dy * dy * 0.9))
            v.co.z -= sag * 0.045
            v.co.z += math.sin(v.co.x * 11.0) * math.cos(v.co.y * 7.0) * 0.004
    return _new_obj("old_bed_mattress", bm, mat, bevel=0.03, subsurf=1)


def _build_blanket(mat: bpy.types.Material) -> bpy.types.Object:
    """Смятое одеяло, небрежно сползшее к ногам и чуть набок."""
    bm = bmesh.new()
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((0.04, 0.28, 0.435)) @ Matrix.Rotation(0.05, 4, "Z") @ Matrix.Diagonal((1.06, 1.28, 0.055, 1.0)),
        verts=verts,
    )
    edges = list({e for v in verts for e in v.link_edges})
    bmesh.ops.subdivide_edges(bm, edges=edges, cuts=7, use_grid_fill=True)
    for v in bm.verts:
        # Складки и лёгкое свисание по краям
        fold = math.sin(v.co.x * 9.0 + v.co.y * 5.0) * 0.016 + math.cos(v.co.y * 12.0) * 0.008
        v.co.z += fold
        if abs(v.co.x) > 0.48:
            v.co.z -= (abs(v.co.x) - 0.48) * 0.55
    return _new_obj("old_bed_blanket", bm, mat, bevel=0.012, subsurf=1)


def _build_pillow(name: str, cx: float, cy: float, rot_z: float, mat: bpy.types.Material) -> bpy.types.Object:
    """Помятая подушка с вмятиной по центру."""
    bm = bmesh.new()
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((0.0, 0.0, 0.0)) @ Matrix.Diagonal((0.44, 0.32, 0.12, 1.0)),
        verts=verts,
    )
    edges = list({e for v in verts for e in v.link_edges})
    bmesh.ops.subdivide_edges(bm, edges=edges, cuts=4, use_grid_fill=True)
    for v in bm.verts:
        r2 = (v.co.x / 0.22) ** 2 + (v.co.y / 0.16) ** 2
        if v.co.z > 0:
            v.co.z -= max(0.0, 1.0 - r2 * 1.4) * 0.025
        v.co.z *= max(0.25, 1.0 - r2 * 0.45)
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((cx, cy, 0.44)) @ Matrix.Rotation(rot_z, 4, "Z") @ Matrix.Rotation(0.12, 4, "X"),
        verts=bm.verts,
    )
    return _new_obj(name, bm, mat, bevel=0.012, subsurf=1)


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
    cam.location = (1.75, 1.85, 1.35)
    cam.rotation_euler = (Vector((0.0, -0.05, 0.45)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    light_data = bpy.data.lights.new("key", "AREA")
    light_data.energy = 180
    light_data.size = 2.0
    light = bpy.data.objects.new("key", light_data)
    scene.collection.objects.link(light)
    light.location = (2.0, 1.5, 2.5)
    light.rotation_euler = (Vector((0, 0, 0.4)) - light.location).to_track_quat("-Z", "Y").to_euler()

    out_path.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    bpy.data.objects.remove(light, do_unlink=True)


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)

    tex_root = ROOT / "art" / "vendor" / "polyhaven"
    mat_wood = pf.create_ph_material(
        "OldBed_Wood_PBR",
        tex_root / "wood_table_worn",
        "wood_table_worn",
        res="2k",
        uv_scale=2.2,
        wear=0.75,
        disp_scale=0.004,
        tint=(0.48, 0.30, 0.18, 1.0),
    )
    mat_mattress = pf.create_ph_material(
        "OldBed_Mattress_PBR",
        tex_root / "rough_linen",
        "rough_linen",
        res="2k",
        uv_scale=3.2,
        wear=0.70,
        disp_scale=0.005,
        tint=(0.76, 0.72, 0.62, 1.0),
    )
    mat_blanket = pf.create_ph_material(
        "OldBed_Blanket_PBR",
        tex_root / "waffle_pique_cotton",
        "waffle_pique_cotton",
        res="2k",
        uv_scale=3.8,
        wear=0.65,
        disp_scale=0.008,
        tint=(0.42, 0.18, 0.16, 1.0),
    )
    mat_pillow = pf.create_ph_material(
        "OldBed_Pillow_PBR",
        tex_root / "rough_linen",
        "rough_linen",
        res="2k",
        uv_scale=2.8,
        wear=0.65,
        disp_scale=0.005,
        tint=(0.82, 0.78, 0.68, 1.0),
    )

    _build_frame(mat_wood)
    _build_mattress(mat_mattress)
    _build_blanket(mat_blanket)
    _build_pillow("old_bed_pillow_l", -0.22, -0.72, 0.12, mat_pillow)
    _build_pillow("old_bed_pillow_r", 0.23, -0.68, -0.18, mat_pillow)

    BLEND_DIR.mkdir(parents=True, exist_ok=True)
    blend_path = BLEND_DIR / "old_bed.blend"
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    glb_path = pf.export_glb("old_bed")
    render_preview(PREVIEW_DIR / "old_bed.jpg")
    print(f"[old_bed] сохранено: {glb_path.name} ({glb_path.stat().st_size // 1024} КБ), {blend_path.name}")


if __name__ == "__main__":
    main()
