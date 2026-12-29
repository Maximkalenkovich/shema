"""Процедурная генерация библиотеки мебели в Blender (bmesh + сабдив + фаски + PBR)."""

import math
import bmesh
import bpy
from mathutils import Matrix, Vector


def _add_box(bm, x0, y0, z0, x1, y1, z1, mat_idx, bevel=0.0, segments=4):
    cx, cy, cz = (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    mat = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.transform(bm, matrix=mat, verts=verts)
    edges = list({e for v in verts for e in v.link_edges})
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=min(bevel * 2.0, 0.4 * min(sx, sy, sz)),
            segments=segments,
            affect="EDGES",
            clamp_overlap=True,
        )


def _add_cushion(bm, x0, y0, z0, x1, y1, z1, mat_idx):
    """Мягкая подушка: куб + сабдив + сглаживание (органичная форма вместо кирпича)."""
    cx, cy, cz = (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    verts = bmesh.ops.create_cube(bm, size=1.0)["verts"]
    bmesh.ops.transform(
        bm,
        matrix=Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0)),
        verts=verts,
    )
    edges = list({e for v in verts for e in v.link_edges})
    res = bmesh.ops.subdivide_edges(bm, edges=edges, cuts=2, use_grid_fill=True)
    all_verts = [v for v in (set(verts) | {g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)}) if v.is_valid]
    bmesh.ops.smooth_vert(bm, verts=all_verts, factor=0.45, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    for f in {f for v in all_verts for f in v.link_faces}:
        f.material_index = mat_idx
        f.smooth = True


def _add_cyl(bm, cx, cy, z0, z1, radius, mat_idx, segs=32, r2=None, rot_x=0.0, rot_y=0.0):
    res = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=radius,
        radius2=radius if r2 is None else r2,
        depth=abs(z1 - z0),
    )
    verts = res["verts"]
    rot = Matrix.Rotation(rot_x, 4, "X") @ Matrix.Rotation(rot_y, 4, "Y")
    bmesh.ops.transform(bm, matrix=Matrix.Translation((cx, cy, (z0 + z1) / 2)) @ rot, verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
        f.smooth = True


def smooth_normals(mesh: bpy.types.Mesh, limit=math.radians(50)) -> None:
    """Плавные скругления при ровных плоскостях: нормаль угла усредняет соседние грани
    с весом по площади, грани круче limit остаются острым ребром."""
    around: dict = {}
    for poly in mesh.polygons:
        poly.use_smooth = True
        for vert in poly.vertices:
            around.setdefault(vert, []).append((poly.normal.copy(), poly.area))
    normals = [None] * len(mesh.loops)
    for poly in mesh.polygons:
        for loop in poly.loop_indices:
            total = Vector((0.0, 0.0, 0.0))
            for normal, area in around[mesh.loops[loop].vertex_index]:
                if poly.normal.angle(normal, 0.0) < limit:
                    total += normal * area
            normals[loop] = (total if total.length > 0 else poly.normal).normalized()
    mesh.normals_split_custom_set(normals)


def _make_mesh(name: str, mat_list: list, builder) -> bpy.types.Mesh:
    mesh = bpy.data.meshes.new(name)
    for m in mat_list:
        mesh.materials.append(m)
    bm = bmesh.new()
    builder(bm)
    bm.normal_update()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        n = face.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        for loop in face.loops:
            co = loop.vert.co
            loop[uv_layer].uv = (co.y, co.z) if axis == 0 else (co.x, co.z) if axis == 1 else (co.x, co.y)
    bm.to_mesh(mesh)
    bm.free()
    smooth_normals(mesh)
    return mesh


def build_sofa(mats):
    def build(bm):
        # Деревянные ножки и царга (wood = 0, upholstery = 1)
        for sx in (-0.82, 0.82):
            for sy in (-0.34, 0.34):
                _add_cyl(bm, sx, sy, 0.0, 0.13, 0.028, 0, r2=0.02)
        _add_box(bm, -0.88, -0.38, 0.12, 0.88, 0.38, 0.27, 1, 0.018)
        # Мягкие подушки сиденья и спинки
        _add_cushion(bm, -0.74, -0.26, 0.26, -0.01, 0.40, 0.45, 1)
        _add_cushion(bm, 0.01, -0.26, 0.26, 0.74, 0.40, 0.45, 1)
        _add_cushion(bm, -0.74, -0.38, 0.42, -0.01, -0.18, 0.86, 1)
        _add_cushion(bm, 0.01, -0.38, 0.42, 0.74, -0.18, 0.86, 1)
        # Каркас спинки и подлокотники
        _add_box(bm, -0.88, -0.42, 0.26, 0.88, -0.34, 0.84, 1, 0.02)
        _add_box(bm, -0.92, -0.40, 0.24, -0.74, 0.38, 0.62, 1, 0.03, segments=3)
        _add_box(bm, 0.74, -0.40, 0.24, 0.92, 0.38, 0.62, 1, 0.03, segments=3)

    return _make_mesh("gen_sofa", [mats["wood"], mats["upholstery"]], build)


def build_nightstand(mats):
    def build(bm):
        _add_box(bm, -0.26, -0.22, 0.06, 0.26, 0.22, 0.56, 0, 0.008)
        _add_box(bm, -0.28, -0.24, 0.56, 0.28, 0.24, 0.60, 0, 0.01)
        for sx in (-0.22, 0.22):
            for sy in (-0.18, 0.18):
                _add_cyl(bm, sx, sy, 0.0, 0.06, 0.02, 0)
        for z0, z1 in ((0.10, 0.30), (0.33, 0.53)):
            _add_box(bm, -0.22, 0.22, z0, 0.22, 0.245, z1, 0, 0.005)
            _add_box(bm, -0.055, 0.245, (z0 + z1) / 2 - 0.01, 0.055, 0.27, (z0 + z1) / 2 + 0.01, 1, 0.004)

    return _make_mesh("gen_nightstand", [mats["wood"], mats["steel"]], build)


def build_desk(mats):
    def build(bm):
        # Столешница + боковины + тумба с 3 ящиками (wood = 0, steel = 1, poster_a = 2, enamel = 3)
        _add_box(bm, -0.70, -0.35, 0.72, 0.70, 0.35, 0.76, 0, 0.01)
        _add_box(bm, -0.66, -0.32, 0.0, -0.62, 0.32, 0.72, 0, 0.005)
        _add_box(bm, -0.62, -0.32, 0.22, 0.26, -0.29, 0.72, 0)
        _add_box(bm, 0.26, -0.32, 0.0, 0.66, 0.32, 0.72, 0, 0.006)
        for idx in range(3):
            z0 = 0.06 + idx * 0.21
            z1 = z0 + 0.18
            _add_box(bm, 0.29, 0.32, z0, 0.63, 0.345, z1, 0, 0.005)
            _add_box(bm, 0.41, 0.345, (z0 + z1) / 2 - 0.01, 0.51, 0.37, (z0 + z1) / 2 + 0.01, 1, 0.004)
        # Мелкий декор на столе: стопка книг и кружка
        _add_box(bm, 0.36, -0.24, 0.76, 0.56, -0.06, 0.795, 2, 0.003)
        _add_box(bm, 0.38, -0.22, 0.795, 0.55, -0.07, 0.825, 3, 0.003)
        _add_cyl(bm, 0.48, 0.16, 0.76, 0.85, 0.04, 3, segs=16)

    return _make_mesh("gen_desk", [mats["wood"], mats["steel"], mats["poster_a"], mats["enamel"]], build)


def build_chair(mats):
    def build(bm):
        for sx in (-0.20, 0.20):
            for sy in (-0.20, 0.20):
                top = 0.88 if sy < 0 else 0.44
                _add_cyl(bm, sx, sy, 0.0, top, 0.018, 0)
        _add_cushion(bm, -0.22, -0.22, 0.42, 0.22, 0.22, 0.49, 1)
        _add_cushion(bm, -0.20, -0.22, 0.66, 0.20, -0.17, 0.87, 1)

    return _make_mesh("gen_chair", [mats["wood"], mats["upholstery"]], build)


def build_tv_console(mats):
    def build(bm):
        _add_box(bm, -0.60, -0.22, 0.08, 0.60, 0.22, 0.54, 0, 0.008)
        _add_box(bm, -0.62, -0.24, 0.54, 0.62, 0.24, 0.58, 0, 0.01)
        for sx in (-0.54, 0.54):
            for sy in (-0.18, 0.18):
                _add_cyl(bm, sx, sy, 0.0, 0.08, 0.022, 0)
        for x0, x1, hx in ((-0.56, -0.18, -0.22), (0.18, 0.56, 0.22)):
            _add_box(bm, x0, 0.22, 0.12, x1, 0.245, 0.50, 0, 0.005)
            _add_box(bm, hx - 0.01, 0.245, 0.28, hx + 0.01, 0.27, 0.36, 1, 0.004)

    return _make_mesh("gen_tv_console", [mats["wood"], mats["steel"]], build)


def build_tv(mats):
    def build(bm):
        # Корпус ретро-ТВ (dark = 0, screen = 1, steel = 2)
        _add_box(bm, -0.28, -0.22, 0.0, 0.28, 0.18, 0.46, 0, 0.018, segments=3)
        _add_box(bm, -0.23, 0.17, 0.09, 0.16, 0.195, 0.41, 1, 0.008)
        # Панель регуляторов и решётка динамика
        for z in (0.36, 0.29):
            _add_cyl(bm, 0.22, 0.19, z - 0.018, z + 0.018, 0.02, 2, rot_x=math.pi / 2)
        for idx in range(5):
            z = 0.11 + idx * 0.024
            _add_box(bm, 0.18, 0.18, z, 0.26, 0.192, z + 0.01, 2)
        # V-образная антенна сверху
        _add_cyl(bm, -0.04, -0.05, 0.46, 0.72, 0.005, 2, rot_y=-0.38)
        _add_cyl(bm, 0.04, -0.05, 0.46, 0.72, 0.005, 2, rot_y=0.38)

    return _make_mesh("gen_tv", [mats["dark"], mats["screen"], mats["steel"]], build)


def build_laptop(mats):
    def build(bm):
        _add_box(bm, -0.18, -0.13, 0.0, 0.18, 0.13, 0.02, 0, 0.004)
        _add_box(bm, -0.18, -0.13, 0.02, 0.18, -0.11, 0.25, 0, 0.004)
        _add_box(bm, -0.16, -0.115, 0.04, 0.16, -0.105, 0.23, 1)

    return _make_mesh("gen_laptop", [mats["dark"], mats["screen"]], build)


def build_table_lamp(mats):
    def build(bm):
        _add_cyl(bm, 0.0, 0.0, 0.0, 0.03, 0.08, 0)
        _add_cyl(bm, 0.0, 0.0, 0.03, 0.24, 0.014, 0)
        _add_cyl(bm, 0.0, 0.0, 0.22, 0.38, 0.11, 1, r2=0.075)

    return _make_mesh("gen_table_lamp", [mats["dark"], mats["lamp"]], build)


def build_desk_lamp(mats):
    def build(bm):
        _add_cyl(bm, 0.0, 0.0, 0.0, 0.025, 0.075, 0)
        _add_cyl(bm, 0.0, 0.0, 0.025, 0.36, 0.012, 0)
        _add_box(bm, -0.02, -0.02, 0.34, 0.14, 0.02, 0.37, 0, 0.003)
        _add_cyl(bm, 0.14, 0.0, 0.27, 0.36, 0.068, 1, r2=0.035)

    return _make_mesh("gen_desk_lamp", [mats["dark"], mats["lamp"]], build)


def build_ceiling_lamp(mats):
    def build(bm):
        _add_cyl(bm, 0.0, 0.0, 0.28, 0.32, 0.06, 0)
        _add_cyl(bm, 0.0, 0.0, 0.12, 0.28, 0.008, 0)
        _add_cyl(bm, 0.0, 0.0, 0.0, 0.14, 0.16, 1, r2=0.12)

    return _make_mesh("gen_ceiling_lamp", [mats["dark"], mats["lamp"]], build)


def build_fridge(mats):
    def build(bm):
        # Корпус (enamel = 0, steel = 1, dark = 2)
        _add_box(bm, -0.34, -0.34, 0.0, 0.34, 0.29, 1.85, 0, 0.025, segments=3)
        # Уплотнительная полоса между корпусом и дверцами
        _add_box(bm, -0.33, 0.29, 0.03, 0.33, 0.305, 1.83, 2)
        # Верхняя и нижняя дверцы
        _add_box(bm, -0.33, 0.305, 0.04, 0.33, 0.355, 1.24, 0, 0.015, segments=3)
        _add_box(bm, -0.33, 0.305, 1.26, 0.33, 0.355, 1.83, 0, 0.015, segments=3)
        # Ручки и петли
        _add_box(bm, -0.28, 0.355, 0.92, -0.25, 0.395, 1.18, 1, 0.005)
        _add_box(bm, -0.28, 0.355, 1.32, -0.25, 0.395, 1.54, 1, 0.005)
        for z in (0.08, 1.25, 1.80):
            _add_box(bm, 0.31, 0.28, z - 0.015, 0.35, 0.34, z + 0.015, 1, 0.003)

    return _make_mesh("gen_fridge", [mats["enamel"], mats["steel"], mats["dark"]], build)


def build_kitchen_sink(mats):
    def build(bm):
        _add_box(bm, -0.40, -0.30, 0.0, 0.40, 0.28, 0.82, 0, 0.006)
        _add_box(bm, -0.40, -0.30, 0.82, 0.40, 0.30, 0.86, 1, 0.006)
        _add_box(bm, -0.26, -0.20, 0.855, 0.26, 0.20, 0.875, 2, 0.005)
        _add_cyl(bm, 0.0, -0.22, 0.86, 1.06, 0.015, 2)
        _add_box(bm, -0.015, -0.22, 1.03, 0.015, -0.08, 1.06, 2, 0.004)
        for x0, x1, hx in ((-0.37, -0.01, -0.06), (0.01, 0.37, 0.06)):
            _add_box(bm, x0, 0.28, 0.08, x1, 0.305, 0.79, 0, 0.005)
            _add_box(bm, hx - 0.01, 0.305, 0.64, hx + 0.01, 0.33, 0.74, 2, 0.004)

    return _make_mesh("gen_kitchen_sink", [mats["wood"], mats["enamel"], mats["steel"]], build)


def build_kitchen_cabinet(mats):
    def build(bm):
        _add_box(bm, -0.40, -0.30, 0.0, 0.40, 0.28, 0.82, 0, 0.006)
        _add_box(bm, -0.40, -0.30, 0.82, 0.40, 0.30, 0.86, 1, 0.006)
        for x0, x1, hx in ((-0.37, -0.01, -0.06), (0.01, 0.37, 0.06)):
            _add_box(bm, x0, 0.28, 0.08, x1, 0.305, 0.79, 0, 0.005)
            _add_box(bm, hx - 0.01, 0.305, 0.64, hx + 0.01, 0.33, 0.74, 2, 0.004)

    return _make_mesh("gen_kitchen_cabinet", [mats["wood"], mats["enamel"], mats["steel"]], build)


def build_kitchen_stove(mats):
    def build(bm):
        _add_box(bm, -0.32, -0.30, 0.0, 0.32, 0.29, 0.85, 0, 0.012)
        _add_box(bm, -0.26, 0.29, 0.16, 0.26, 0.315, 0.66, 1, 0.008)
        _add_box(bm, -0.20, 0.315, 0.60, 0.20, 0.345, 0.63, 2, 0.005)
        for cx in (-0.15, 0.15):
            for cy in (-0.12, 0.12):
                _add_cyl(bm, cx, cy, 0.85, 0.875, 0.085, 1)
        # Решётка над конфорками
        for x in (-0.26, 0.0, 0.26):
            _add_box(bm, x - 0.008, -0.24, 0.87, x + 0.008, 0.24, 0.885, 1)
        for y in (-0.24, 0.0, 0.24):
            _add_box(bm, -0.26, y - 0.008, 0.87, 0.26, y + 0.008, 0.885, 1)
        for idx in range(4):
            rx = -0.21 + idx * 0.14
            _add_cyl(bm, rx, 0.305, 0.74, 0.77, 0.018, 1, rot_x=math.pi / 2)

    return _make_mesh("gen_kitchen_stove", [mats["enamel"], mats["dark"], mats["steel"]], build)


def build_kitchen_upper(mats):
    def build(bm):
        _add_box(bm, -0.40, -0.18, 0.0, 0.40, 0.16, 0.68, 0, 0.006)
        for x0, x1, hx in ((-0.37, -0.01, -0.06), (0.01, 0.37, 0.06)):
            _add_box(bm, x0, 0.16, 0.03, x1, 0.185, 0.65, 0, 0.005)
            _add_box(bm, hx - 0.01, 0.185, 0.08, hx + 0.01, 0.21, 0.18, 1, 0.004)

    return _make_mesh("gen_kitchen_upper", [mats["wood"], mats["steel"]], build)


def build_trashcan(mats):
    def build(bm):
        _add_cyl(bm, 0.0, 0.0, 0.0, 0.42, 0.14, 0, r2=0.16)
        _add_cyl(bm, 0.0, 0.0, 0.42, 0.45, 0.165, 1)

    return _make_mesh("gen_trashcan", [mats["steel"], mats["dark"]], build)


def build_rack(mats):
    def build(bm):
        for sx in (-0.36, 0.36):
            for sy in (-0.18, 0.18):
                _add_box(bm, sx - 0.018, sy - 0.018, 0.0, sx + 0.018, sy + 0.018, 1.65, 0)
        for z in (0.12, 0.58, 1.04, 1.50):
            _add_box(bm, -0.36, -0.18, z, 0.36, 0.18, z + 0.025, 1, 0.005)

    return _make_mesh("gen_rack", [mats["dark"], mats["wood"]], build)


def build_potted_plant(mats):
    def build(bm):
        _add_cyl(bm, 0.0, 0.0, 0.0, 0.18, 0.075, 0, segs=16, r2=0.10)
        for idx in range(6):
            angle = idx * (2 * math.pi / 6)
            dx, dy = math.cos(angle) * 0.055, math.sin(angle) * 0.055
            _add_cushion(bm, dx - 0.03, dy - 0.03, 0.16, dx + 0.03, dy + 0.03, 0.40 + (idx % 2) * 0.07, 1)

    return _make_mesh("gen_potted_plant", [mats["frame"], mats["plant"]], build)


def build_cardboard_box(mats):
    def build(bm):
        _add_box(bm, -0.20, -0.18, 0.0, 0.20, 0.18, 0.32, 0, 0.006)

    return _make_mesh("gen_cardboard_box", [mats["cardboard"]], build)


def build_door(mats):
    def build(bm):
        # Коробка + полотно + филёнки + ручка (door = 0, steel = 1)
        _add_box(bm, -0.46, -0.05, 0.0, 0.46, 0.05, 1.92, 0, 0.006)
        _add_box(bm, -0.36, 0.05, 0.14, 0.36, 0.07, 0.90, 0, 0.005)
        _add_box(bm, -0.36, 0.05, 1.00, 0.36, 0.07, 1.78, 0, 0.005)
        _add_box(bm, 0.30, 0.05, 0.93, 0.42, 0.10, 0.97, 1, 0.005)

    return _make_mesh("gen_door", [mats["door"], mats["steel"]], build)


def build_rug(mats):
    def build(bm):
        _add_box(bm, -0.95, -1.35, 0.0, 0.95, 1.35, 0.014, 0, 0.004)

    return _make_mesh("gen_rug", [mats["upholstery"]], build)


def build_doormat(mats):
    def build(bm):
        _add_box(bm, -0.42, -0.26, 0.0, 0.42, 0.26, 0.014, 0, 0.004)

    return _make_mesh("gen_doormat", [mats["doormat"]], build)


BUILDERS = {
    "sofa": build_sofa,
    "nightstand": build_nightstand,
    "desk": build_desk,
    "chair": build_chair,
    "tv_console": build_tv_console,
    "tv": build_tv,
    "laptop": build_laptop,
    "table_lamp": build_table_lamp,
    "desk_lamp": build_desk_lamp,
    "ceiling_lamp": build_ceiling_lamp,
    "fridge": build_fridge,
    "kitchen_sink": build_kitchen_sink,
    "kitchen_cabinet": build_kitchen_cabinet,
    "kitchen_stove": build_kitchen_stove,
    "kitchen_upper": build_kitchen_upper,
    "trashcan": build_trashcan,
    "rack": build_rack,
    "potted_plant": build_potted_plant,
    "cardboard_box": build_cardboard_box,
    "door": build_door,
    "rug": build_rug,
    "doormat": build_doormat,
}
