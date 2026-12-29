"""Генератор комплекта HD-мебели и сантехники в советском стиле (art/library/models/*.glb)."""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
TEX_ROOT = ROOT / "art" / "vendor" / "polyhaven"

sys.path.insert(0, str(HERE))
import pbr_factory as pf


def simple_mat(name: str, color: tuple, roughness: float = 0.4, metallic: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_box(bm, center, size, mat_idx, bevel=0.0):
    """Бокс со скруглёнными рёбрами: 4 сегмента дают плавную дугу без сабдива."""
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        radius = min(bevel * 2.2, 0.4 * min(size))
        bmesh.ops.bevel(bm, geom=edges, offset=radius, segments=4, profile=0.5, affect="EDGES", clamp_overlap=True)


def add_cyl(bm, center, r1, depth, mat_idx, axis="Z", segs=28, r2=None):
    res = bmesh.ops.create_cone(
        bm, cap_ends=True, segments=segs, radius1=r1, radius2=r1 if r2 is None else r2, depth=depth
    )
    verts = res["verts"]
    rot = {"Z": Matrix.Identity(4), "Y": Matrix.Rotation(math.pi / 2, 4, "X"), "X": Matrix.Rotation(math.pi / 2, 4, "Y")}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ rot, verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx


def add_cushion(bm, center, size, mat_idx):
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)), verts=verts)
    edges = list({e for v in verts for e in v.link_edges})
    res = bmesh.ops.subdivide_edges(bm, edges=edges, cuts=7, use_grid_fill=True)
    all_verts = [v for v in (set(verts) | {g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)}) if v.is_valid]
    # Суперэллипсоид: мягкая набитая подушка без усадки, как у многократного сглаживания.
    mid = Vector(center)
    half = Vector(size) / 2
    for v in all_verts:
        p = Vector([(v.co[i] - mid[i]) / half[i] for i in range(3)])
        length = sum(abs(c) ** 5 for c in p) ** 0.2
        v.co = mid + Vector([p[i] / max(length, 1e-6) * half[i] for i in range(3)])
    for f in {f for v in all_verts for f in v.link_faces}:
        f.material_index = mat_idx
        f.smooth = True


def make_mats():
    return {
        "wood": pf.create_ph_material(
            "Soviet_Wood", TEX_ROOT / "wood_table_worn", "wood_table_worn",
            res="2k", uv_scale=2.2, wear=0.65, disp_scale=0.0, tint=(0.48, 0.30, 0.18, 1.0),
        ),
        "fabric": pf.create_ph_material(
            "Soviet_Fabric", TEX_ROOT / "waffle_pique_cotton", "waffle_pique_cotton",
            res="2k", uv_scale=3.5, wear=0.55, disp_scale=0.0, tint=(0.45, 0.20, 0.18, 1.0),
        ),
        "linen": pf.create_ph_material(
            "Soviet_Linen", TEX_ROOT / "rough_linen", "rough_linen",
            res="2k", uv_scale=2.8, wear=0.5, disp_scale=0.0, tint=(0.75, 0.70, 0.60, 1.0),
        ),
        "metal": simple_mat("Soviet_Metal", (0.42, 0.40, 0.36), roughness=0.38, metallic=0.85),
        "cast_iron": simple_mat("Soviet_CastIron", (0.72, 0.69, 0.60), roughness=0.4),
        "enamel": simple_mat("Soviet_Enamel", (0.86, 0.85, 0.80), roughness=0.22),
        "chrome": simple_mat("Soviet_Chrome", (0.78, 0.78, 0.80), roughness=0.18, metallic=0.92),
        "mirror": simple_mat("Soviet_Mirror", (0.85, 0.88, 0.90), roughness=0.04, metallic=0.95),
        "pot": simple_mat("Soviet_Pot", (0.48, 0.22, 0.12), roughness=0.72),
        "soil": simple_mat("Soviet_Soil", (0.12, 0.08, 0.05), roughness=0.95),
        "leaf": simple_mat("Soviet_Leaf", (0.14, 0.34, 0.12), roughness=0.55),
        "book_r": simple_mat("Soviet_BookR", (0.42, 0.14, 0.12), roughness=0.7),
        "book_b": simple_mat("Soviet_BookB", (0.14, 0.22, 0.36), roughness=0.7),
        "book_g": simple_mat("Soviet_BookG", (0.18, 0.32, 0.20), roughness=0.7),
    }


def export_model(name: str, mat_keys: list, builder, bevel=0.004, subsurf=1):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = make_mats()
    bm = bmesh.new()
    builder(bm)
    mesh = bpy.data.meshes.new(name)
    for k in mat_keys:
        mesh.materials.append(mats[k])
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    pf.smart_uv(obj)
    pf.apply_highpoly(obj, bevel_width=bevel, subsurf_levels=subsurf)
    out = pf.export_glb(name)
    print(f"[room_hd] {name}: {out.stat().st_size // 1024} КБ")


def b_sofa(bm):
    # 0: wood, 1: fabric
    for sx in (-0.82, 0.82):
        for sy in (-0.34, 0.34):
            add_cyl(bm, (sx, sy, 0.065), 0.028, 0.13, 0, r2=0.02)
    add_box(bm, (0.0, 0.0, 0.19), (1.76, 0.76, 0.14), 1, bevel=0.015)
    add_cushion(bm, (-0.38, 0.06, 0.35), (0.74, 0.68, 0.18), 1)
    add_cushion(bm, (0.38, 0.06, 0.35), (0.74, 0.68, 0.18), 1)
    add_cushion(bm, (-0.38, -0.28, 0.63), (0.74, 0.22, 0.44), 1)
    add_cushion(bm, (0.38, -0.28, 0.63), (0.74, 0.22, 0.44), 1)
    add_box(bm, (0.0, -0.38, 0.55), (1.78, 0.08, 0.58), 1, bevel=0.015)
    # Деревянные советские подлокотники
    for sx in (-0.86, 0.86):
        add_box(bm, (sx, 0.0, 0.42), (0.12, 0.78, 0.38), 1, bevel=0.018)
        add_box(bm, (sx, 0.0, 0.62), (0.14, 0.80, 0.035), 0, bevel=0.008)


def b_desk(bm):
    # 0: wood, 1: metal
    add_box(bm, (0.0, 0.0, 0.74), (1.42, 0.72, 0.04), 0, bevel=0.008)
    add_box(bm, (-0.64, 0.0, 0.36), (0.04, 0.64, 0.72), 0, bevel=0.004)
    add_box(bm, (-0.18, -0.305, 0.47), (0.88, 0.03, 0.50), 0)
    add_box(bm, (0.46, 0.0, 0.36), (0.40, 0.64, 0.72), 0, bevel=0.005)
    for idx in range(3):
        cz = 0.15 + idx * 0.21
        add_box(bm, (0.46, 0.33, cz), (0.34, 0.025, 0.18), 0, bevel=0.004)
        add_box(bm, (0.46, 0.355, cz), (0.11, 0.02, 0.018), 1, bevel=0.003)


def b_chair(bm):
    # 0: wood, 1: fabric
    for sx in (-0.20, 0.20):
        for sy in (-0.20, 0.20):
            top = 0.88 if sy < 0 else 0.44
            add_cyl(bm, (sx, sy, top / 2), 0.019, top, 0)
    add_box(bm, (0.0, 0.20, 0.39), (0.36, 0.025, 0.04), 0)
    add_box(bm, (0.0, -0.20, 0.39), (0.36, 0.025, 0.04), 0)
    add_cushion(bm, (0.0, 0.0, 0.455), (0.44, 0.44, 0.07), 1)
    add_cushion(bm, (0.0, -0.195, 0.76), (0.40, 0.055, 0.22), 1)


def b_nightstand(bm):
    # 0: wood, 1: metal
    for sx in (-0.22, 0.22):
        for sy in (-0.18, 0.18):
            add_cyl(bm, (sx, sy, 0.04), 0.02, 0.08, 0)
    add_box(bm, (0.0, 0.0, 0.32), (0.52, 0.44, 0.48), 0, bevel=0.006)
    add_box(bm, (0.0, 0.0, 0.58), (0.56, 0.48, 0.04), 0, bevel=0.008)
    for cz in (0.21, 0.43):
        add_box(bm, (0.0, 0.23, cz), (0.44, 0.025, 0.19), 0, bevel=0.004)
        add_box(bm, (0.0, 0.255, cz), (0.11, 0.02, 0.018), 1, bevel=0.003)


def b_tv_console(bm):
    # 0: wood, 1: metal
    for sx in (-0.54, 0.54):
        for sy in (-0.18, 0.18):
            add_cyl(bm, (sx, sy, 0.045), 0.022, 0.09, 0)
    add_box(bm, (0.0, 0.0, 0.32), (1.20, 0.44, 0.46), 0, bevel=0.006)
    add_box(bm, (0.0, 0.0, 0.57), (1.24, 0.48, 0.04), 0, bevel=0.008)
    for cx, hx in ((-0.37, -0.22), (0.37, 0.22)):
        add_box(bm, (cx, 0.23, 0.32), (0.38, 0.025, 0.38), 0, bevel=0.004)
        add_box(bm, (hx, 0.255, 0.32), (0.018, 0.02, 0.09), 1, bevel=0.003)


def b_radiator(bm):
    # Чугунная советская батарея: 10 секций + 2 коллектора + подводка (0: cast_iron, 1: metal)
    for idx in range(10):
        x = -0.45 + idx * 0.10
        add_box(bm, (x, 0.0, 0.30), (0.055, 0.12, 0.56), 0, bevel=0.014)
    add_cyl(bm, (0.0, 0.0, 0.52), 0.022, 1.02, 0, axis="X")
    add_cyl(bm, (0.0, 0.0, 0.08), 0.022, 1.02, 0, axis="X")
    # Вентиль справа
    add_cyl(bm, (0.54, 0.0, 0.52), 0.018, 0.07, 1, axis="X")
    add_cyl(bm, (0.56, 0.0, 0.57), 0.028, 0.015, 1)


def add_leaf(bm, angle, length, width, lift, mat_idx, steps=7):
    """Изогнутый лист: полоса с прожилкой поднимается из земли и свисает к кончику."""
    rows = []
    for i in range(steps + 1):
        t = i / steps
        half = width * math.sin(math.pi * min(0.06 + t * 0.94, 0.985)) / 2
        out = length * t
        z = 0.20 + lift * math.sin(t * math.pi * 0.72)
        row = []
        for side, dip in ((-1, 0.0), (0, -0.12), (1, 0.0)):
            x = math.cos(angle) * out - math.sin(angle) * half * side
            y = math.sin(angle) * out + math.cos(angle) * half * side
            row.append(bm.verts.new((x, y, z + dip * half)))
        rows.append(row)
    for a, b in zip(rows, rows[1:]):
        for k in range(2):
            top = bm.faces.new((a[k], b[k], b[k + 1], a[k + 1]))
            top.material_index = mat_idx
            # Изнанка на своих вершинах: лист виден с обеих сторон.
            back = [bm.verts.new(v.co - Vector((0, 0, 0.0015))) for v in (a[k + 1], b[k + 1], b[k], a[k])]
            bm.faces.new(back).material_index = mat_idx


def b_plant(bm):
    # Горшок с землёй и свисающими листьями (0: pot, 1: soil, 2: leaf)
    add_cyl(bm, (0.0, 0.0, 0.10), 0.075, 0.20, 0, segs=32, r2=0.11)
    add_cyl(bm, (0.0, 0.0, 0.205), 0.118, 0.025, 0, segs=32)
    add_cyl(bm, (0.0, 0.0, 0.212), 0.10, 0.02, 1, segs=32)
    for idx in range(16):
        ring = idx % 3
        add_leaf(bm, idx * 2.39996, 0.17 - ring * 0.03, 0.055, 0.16 + ring * 0.09, 2)


def b_shelf_wall(bm):
    # Советская настенная полка с книгами (0: wood, 1: book_r, 2: book_b, 3: book_g)
    add_box(bm, (0.0, 0.0, 0.015), (1.05, 0.24, 0.03), 0, bevel=0.004)
    for sx in (-0.42, 0.42):
        add_box(bm, (sx, -0.02, -0.08), (0.03, 0.18, 0.16), 0, bevel=0.003)
    books = [
        (-0.36, 0.035, 0.22, 1), (-0.31, 0.03, 0.24, 2), (-0.27, 0.04, 0.20, 3),
        (-0.22, 0.032, 0.23, 1), (-0.17, 0.038, 0.21, 2),
        (0.18, 0.035, 0.22, 3), (0.23, 0.03, 0.24, 1), (0.28, 0.04, 0.19, 2),
    ]
    for bx, w, h, m_idx in books:
        add_box(bm, (bx, 0.0, 0.03 + h / 2), (w, 0.17, h), m_idx, bevel=0.003)


def b_bathtub(bm):
    # Чугунная ванна 1.55 × 0.72 м со смесителем (0: enamel, 1: chrome)
    for sx in (-0.60, 0.60):
        for sy in (-0.26, 0.26):
            add_cyl(bm, (sx, sy, 0.06), 0.03, 0.12, 0)
    # Дно и 4 стенки ванны (внутри пустая!)
    add_box(bm, (0.0, 0.0, 0.14), (1.50, 0.68, 0.06), 0, bevel=0.01)
    add_box(bm, (0.0, -0.33, 0.36), (1.54, 0.06, 0.44), 0, bevel=0.015)
    add_box(bm, (0.0, 0.33, 0.36), (1.54, 0.06, 0.44), 0, bevel=0.015)
    add_box(bm, (-0.74, 0.0, 0.36), (0.07, 0.72, 0.44), 0, bevel=0.015)
    add_box(bm, (0.74, 0.0, 0.36), (0.07, 0.72, 0.44), 0, bevel=0.015)
    # Смеситель в торце
    add_cyl(bm, (-0.72, 0.0, 0.64), 0.016, 0.14, 1, axis="Y")
    add_box(bm, (-0.64, 0.0, 0.64), (0.16, 0.02, 0.02), 1, bevel=0.004)
    add_cyl(bm, (-0.72, -0.07, 0.68), 0.02, 0.02, 1)
    add_cyl(bm, (-0.72, 0.07, 0.68), 0.02, 0.02, 1)


def b_toilet(bm):
    # Советский унитаз с бачком и крышкой (0: enamel, 1: chrome)
    add_cyl(bm, (0.0, 0.04, 0.13), 0.13, 0.26, 0, r2=0.16)
    add_cyl(bm, (0.0, 0.06, 0.32), 0.18, 0.14, 0, r2=0.20)
    # Крышка
    add_cyl(bm, (0.0, 0.06, 0.40), 0.20, 0.03, 0)
    # Бачок сзади + кнопка слива
    add_box(bm, (0.0, -0.18, 0.56), (0.38, 0.18, 0.38), 0, bevel=0.015)
    add_box(bm, (0.0, -0.18, 0.76), (0.40, 0.20, 0.03), 0, bevel=0.008)
    add_cyl(bm, (0.0, -0.18, 0.785), 0.02, 0.025, 1)


def b_sink_bath(bm):
    # Умывальник с пьедесталом, краном и настенным зеркалом (0: enamel, 1: chrome, 2: wood, 3: mirror)
    add_cyl(bm, (0.0, -0.06, 0.38), 0.08, 0.76, 0, r2=0.095)
    add_box(bm, (0.0, 0.0, 0.80), (0.56, 0.44, 0.12), 0, bevel=0.025)
    add_cyl(bm, (0.0, -0.15, 0.90), 0.014, 0.10, 1)
    add_box(bm, (0.0, -0.09, 0.94), (0.02, 0.12, 0.02), 1, bevel=0.003)
    # Зеркало над раковиной
    add_box(bm, (0.0, -0.20, 1.45), (0.54, 0.025, 0.68), 2, bevel=0.005)
    add_box(bm, (0.0, -0.186, 1.45), (0.46, 0.01, 0.60), 3)


def b_mug(bm):
    # Эмалированная кружка с ручкой (0: enamel, 1: soil — чай)
    add_cyl(bm, (0.0, 0.0, 0.045), 0.038, 0.09, 0, segs=32, r2=0.042)
    add_cyl(bm, (0.0, 0.0, 0.0905), 0.036, 0.002, 1, segs=32)
    for idx in range(9):
        a = -math.pi / 2 + idx * math.pi / 8
        add_cyl(bm, (0.040 + math.cos(a) * 0.024, 0.0, 0.047 + math.sin(a) * 0.026), 0.0055, 0.012, 0, axis="Y", segs=10)


def b_book_red(bm):
    # Книга: обложка и блок страниц (0: book_r, 1: enamel)
    add_box(bm, (0.0, 0.0, 0.018), (0.21, 0.15, 0.036), 0, bevel=0.002)
    add_box(bm, (0.004, 0.0, 0.018), (0.206, 0.153, 0.026), 1)


def b_book_blue(bm):
    add_box(bm, (0.0, 0.0, 0.014), (0.19, 0.135, 0.028), 0, bevel=0.002)
    add_box(bm, (0.004, 0.0, 0.014), (0.186, 0.138, 0.018), 1)


def main():
    jobs = [
        ("sofa_hd", ["wood", "fabric"], b_sofa, 0.006, 0),
        ("mug_hd", ["enamel", "soil"], b_mug, 0.0015, 0),
        ("book_red_hd", ["book_r", "enamel"], b_book_red, 0.001, 0),
        ("book_blue_hd", ["book_b", "enamel"], b_book_blue, 0.001, 0),
        ("desk_hd", ["wood", "metal"], b_desk, 0.003, 0),
        ("chair_hd", ["wood", "fabric"], b_chair, 0.004, 0),
        ("nightstand_hd", ["wood", "metal"], b_nightstand, 0.003, 0),
        ("tv_console_hd", ["wood", "metal"], b_tv_console, 0.003, 0),
        ("radiator_hd", ["cast_iron", "metal"], b_radiator, 0.003, 0),
        ("plant_hd", ["pot", "soil", "leaf"], b_plant, 0.003, 0),
        ("shelf_wall_hd", ["wood", "book_r", "book_b", "book_g"], b_shelf_wall, 0.002, 0),
        ("bathtub_hd", ["enamel", "chrome"], b_bathtub, 0.006, 0),
        ("toilet_hd", ["enamel", "chrome"], b_toilet, 0.012, 0),
        ("sink_bath_hd", ["enamel", "chrome", "wood", "mirror"], b_sink_bath, 0.004, 0),
    ]
    for name, keys, fn, bev, sub in jobs:
        export_model(name, keys, fn, bevel=bev, subsurf=sub)
    print(f"[room_hd] готово: {len(jobs)} HD-моделей")


if __name__ == "__main__":
    main()
