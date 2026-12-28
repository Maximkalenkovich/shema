"""Собирает квартиру героя, запекает свет и экспортирует её в игру (godot/assets/interiors).

Собрать с нуля, запечь свет, сохранить art/interiors/home.blend и выгрузить игру:
    blender -b --factory-startup --python tools/blender/interior_home.py

Перезапечь и выгрузить вручную доработанный art/interiors/home.blend:
    blender -b art/interiors/home.blend --python tools/blender/interior_home.py

Предпросмотр Cycles-рендером в папку:
    ... --python tools/blender/interior_home.py -- --preview <папка>

Результат: godot/assets/interiors/home.glb и home_lightmap.png.
Видимая статика объединена в объект room со второй UV (Lightmap) под запечённый свет.
Игровая логика живёт в невидимых коробках (proxy) с пользовательскими свойствами:
    collider — препятствие; interact — id предмета (bed, laptop, fridge, door);
    spawn — где герой появляется и куда смотрит.
Объекты вне room (двор и дома за окном) не запекаются, игра рисует их без освещения.

Модели: Kenney Furniture Kit и City Kit, текстуры: Poly Haven (всё CC0, см. CREDITS.md).
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
FURNITURE = ROOT / "art" / "vendor" / "kenney" / "furniture-kit"
CITY_KIT = ROOT / "art" / "vendor" / "kenney" / "city-kit-commercial"
POLYHAVEN = ROOT / "art" / "vendor" / "polyhaven"
BLEND_PATH = ROOT / "art" / "interiors" / "home.blend"
OUT_DIR = ROOT / "godot" / "assets" / "interiors"
GLB_PATH = OUT_DIR / "home.glb"
LIGHTMAP_PATH = OUT_DIR / "home_lightmap.png"

ROOM = "room"
STATIC = "Static"
PROXIES = "Proxies"
EXTRA = "Extra"

SCALE = 1.9
WIDTH = 4 * SCALE
DEPTH = 3 * SCALE
HEIGHT = 2.5
WALL = 0.15
GAP = 0.1
KITCHEN_X = WIDTH - SCALE
WINDOWS = ((2.2, 3.5), (4.1, 5.4))
WINDOW_Z = (0.85, 2.25)
DOOR = (0.5, 1.423, 1.92)

LIGHTMAP_SIZE = 2048
BAKE_SAMPLES = 512
SKY = "#c4d8ec"

MANIFEST = json.loads((POLYHAVEN / "manifest.json").read_text(encoding="utf-8"))


def hex_to_linear(value: str) -> tuple:
    value = value.lstrip("#")
    channels = [int(value[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return (*linear, 1.0)


# ---------- материалы ----------


def new_material(name: str):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    return mat, mat.node_tree.nodes.get("Principled BSDF")


def flat(name: str, color: str, roughness=0.8, metallic=0.0, emission=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat, bsdf = new_material(name)
    bsdf.inputs["Base Color"].default_value = hex_to_linear(color)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission:
        bsdf.inputs["Emission Color"].default_value = hex_to_linear(color)
        bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def pbr(name: str, texture: str, roughness=0.7):
    """Фото-материал Poly Haven; UV в метрах, масштаб берётся из реального размера текстуры."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    info = MANIFEST[texture]
    mat, bsdf = new_material(name)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    uv = nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1000 / info["size_mm"][0], 1000 / info["size_mm"][1], 1)
    links.new(uv.outputs["UV"], mapping.inputs["Vector"])

    def image(file: str, color_space: str):
        node = nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(POLYHAVEN / texture / file), check_existing=True)
        node.image.colorspace_settings.name = color_space
        links.new(mapping.outputs["Vector"], node.inputs["Vector"])
        return node

    links.new(image(info["color"], "sRGB").outputs["Color"], bsdf.inputs["Base Color"])
    if "roughness" in info:
        links.new(image(info["roughness"], "Non-Color").outputs["Color"], bsdf.inputs["Roughness"])
    else:
        bsdf.inputs["Roughness"].default_value = roughness
    if "normal" in info:
        normal_map = nodes.new("ShaderNodeNormalMap")
        links.new(image(info["normal"], "Non-Color").outputs["Color"], normal_map.inputs["Color"])
        links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def materials() -> dict:
    return {
        "wallpaper": pbr("wallpaper", "decrepit_wallpaper"),
        "parquet": pbr("parquet", "herringbone_parquet"),
        "linoleum": pbr("linoleum", "old_linoleum_flooring_01"),
        "tiles": pbr("tiles", "square_tiled_wall"),
        "ceiling": pbr("ceiling", "white_plaster_rough_01", roughness=0.95),
        "wood": pbr("wood", "wood_cabinet_worn_long"),
        "upholstery": pbr("upholstery", "quatrefoil_jacquard_fabric", roughness=0.95),
        "blanket": pbr("blanket", "fabric_pattern_07", roughness=0.95),
        "linen": flat("linen", "#e9e4da", 0.95),
        "paint": flat("paint", "#ece8df", 0.45),
        "baseboard": flat("baseboard", "#5c3d2a", 0.5),
        "enamel": flat("enamel", "#eeeeea", 0.25),
        "steel": flat("steel", "#b9bfc2", 0.35, metallic=0.8),
        "dark": flat("dark", "#2f3336", 0.4, metallic=0.3),
        "screen": flat("screen", "#1b2024", 0.08),
        "plastic": flat("plastic", "#e8e6e0", 0.5),
        "plant": flat("plant", "#4f7a45", 0.7),
        "cardboard": flat("cardboard", "#a8825a", 0.9),
        "doormat": flat("doormat", "#5e4f40", 1.0),
        "door": flat("door", "#5a3a28", 0.55),
        "lamp": flat("lamp", "#fff1d6", 0.5, emission=2.5),
        "glass": glass(),
        "grass": flat("grass", "#6f8c58", 1.0),
    }


def glass():
    mat, bsdf = new_material("glass")
    bsdf.inputs["Base Color"].default_value = hex_to_linear("#dfe9ee")
    bsdf.inputs["Roughness"].default_value = 0.03
    bsdf.inputs["Alpha"].default_value = 0.12
    mat.surface_render_method = "BLENDED"
    return mat


KENNEY_MATERIALS = {
    "wood": "wood",
    "woodDark": "wood",
    "carpet": "upholstery",
    "carpetDarker": "upholstery",
    "carpetWhite": "linen",
    "metal": "steel",
    "metalLight": "enamel",
    "metalMedium": "steel",
    "metalDark": "dark",
    "glass": "screen",
    "lamp": "lamp",
    "plant": "plant",
    "_defaultMat": "plastic",
}
MODEL_MATERIALS = {
    "bedSingle": {"carpet": "blanket"},
    "cardboardBoxClosed": {"wood": "cardboard", "woodDark": "cardboard"},
    "cardboardBoxOpen": {"wood": "cardboard", "woodDark": "cardboard"},
    "rugDoormat": {"wood": "doormat"},
    "doorwayFront": {"metal": "door", "carpetWhite": "door"},
    "kitchenFridge": {"metal": "enamel"},
    "kitchenStove": {"metal": "enamel"},
    "trashcan": {"metal": "plastic"},
}


# ---------- геометрия ----------


class Furniture:
    """Импортирует модель один раз, переназначает материалы и раздаёт копии с общими мешами."""

    def __init__(self, mats: dict):
        self.mats = mats
        self.cache: dict = {}

    def get(self, name: str, folder: Path = FURNITURE, remap=True):
        if name not in self.cache:
            before = set(bpy.data.objects)
            bpy.ops.import_scene.gltf(filepath=str(folder / f"{name}.glb"))
            imported = [obj for obj in bpy.data.objects if obj not in before]
            bpy.context.view_layer.update()
            parts = [(obj.data, obj.matrix_world.copy()) for obj in imported if obj.type == "MESH"]
            points = [matrix @ v.co for data, matrix in parts for v in data.vertices]
            low = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
            high = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
            for obj in imported:
                bpy.data.objects.remove(obj, do_unlink=True)
            if remap:
                overrides = MODEL_MATERIALS.get(name, {})
                for data, _ in parts:
                    for index, mat in enumerate(data.materials):
                        base = mat.name.split(".")[0] if mat else "_defaultMat"
                        key = overrides.get(base) or KENNEY_MATERIALS.get(base, "plastic")
                        data.materials[index] = self.mats[key]
            self.cache[name] = (parts, low, high)
        return self.cache[name]

    def height(self, name: str) -> float:
        _, low, high = self.get(name)
        return (high.z - low.z) * SCALE


def link(obj, collection_name: str):
    collection = bpy.data.collections.get(collection_name)
    if collection is None:
        collection = bpy.data.collections.new(collection_name)
        bpy.context.scene.collection.children.link(collection)
    collection.objects.link(obj)
    return obj


def place(furniture, name, x, y, rotation=0, z=0.0, scale=SCALE, folder=FURNITURE, collection=STATIC, **props):
    """Ставит модель центром пятна в (x, y); collider/interact уходят в невидимую коробку."""
    parts, low, high = furniture.get(name, folder, remap=folder == FURNITURE)
    root = link(bpy.data.objects.new(name, None), collection)
    root.location = (x, y, z)
    root.rotation_euler.z = math.radians(rotation)
    root.scale = (scale, scale, scale)
    shift = Vector(((low.x + high.x) / 2, (low.y + high.y) / 2, low.z))
    for data, matrix in parts:
        part = link(bpy.data.objects.new(f"{name}_mesh", data), collection)
        part.parent = root
        part.matrix_parent_inverse = Matrix.Identity(4)
        part.matrix_basis = Matrix.Translation(-shift) @ matrix
    if props:
        bpy.context.view_layer.update()
        corners = [part.matrix_world @ Vector(c) for part in root.children for c in part.bound_box]
        proxy(name, corners, **props)
    return root


def box(name, x0, y0, z0, x1, y1, z1, material, collection=STATIC):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for vert in bm.verts:
        vert.co = Vector((x0 if vert.co.x < 0 else x1, y0 if vert.co.y < 0 else y1, z0 if vert.co.z < 0 else z1))
    bm.to_mesh(mesh)
    bm.free()
    if material:
        mesh.materials.append(material)
    return link(bpy.data.objects.new(name, mesh), collection)


def proxy(name, corners, **props):
    low = Vector((min(p.x for p in corners), min(p.y for p in corners), min(p.z for p in corners)))
    high = Vector((max(p.x for p in corners), max(p.y for p in corners), max(p.z for p in corners)))
    obj = box(f"proxy_{name}", *low, *high, None, collection=PROXIES)
    obj.hide_render = True
    obj.display_type = "WIRE"
    obj["proxy"] = True
    for key, value in props.items():
        obj[key] = value
    return obj


def wall(axis, fixed, outward, start, end, openings, mats):
    """Стена вдоль оси X или Y с проёмами (начало, конец, низ, верх) по длине."""
    cuts = sorted(openings)
    pieces = []
    cursor = start
    for a, b, bottom, top in cuts:
        pieces.append((cursor, a, 0, HEIGHT))
        pieces.append((a, b, 0, bottom))
        pieces.append((a, b, top, HEIGHT))
        cursor = b
    pieces.append((cursor, end, 0, HEIGHT))
    inner, outer = fixed, fixed + outward * WALL
    lo, hi = min(inner, outer), max(inner, outer)
    for index, (a, b, z0, z1) in enumerate(pieces):
        if b - a < 1e-3 or z1 - z0 < 1e-3:
            continue
        if axis == "x":
            box(f"wall_{fixed:.1f}_{index}", a, lo, z0, b, hi, z1, mats["wallpaper"])
        else:
            box(f"wall_{fixed:.1f}_{index}", lo, a, z0, hi, b, z1, mats["wallpaper"])


def build_shell(mats):
    box("floor_parquet", 0, 0, -0.1, KITCHEN_X, DEPTH, 0, mats["parquet"])
    box("floor_linoleum", KITCHEN_X, 0, -0.1, WIDTH, DEPTH, 0, mats["linoleum"])
    box("ceiling", -WALL, -WALL, HEIGHT, WIDTH + WALL, DEPTH + WALL, HEIGHT + 0.1, mats["ceiling"])

    windows = [(a, b, *WINDOW_Z) for a, b in WINDOWS]
    door = [(DOOR[0], DOOR[1], 0, DOOR[2])]
    wall("x", DEPTH, 1, -WALL, WIDTH + WALL, windows, mats)
    wall("x", 0, -1, -WALL, WIDTH + WALL, door, mats)
    wall("y", 0, -1, 0, DEPTH, [], mats)
    wall("y", WIDTH, 1, 0, DEPTH, [], mats)
    for name, corners in (
        ("north", [(-WALL, DEPTH, 0), (WIDTH + WALL, DEPTH + WALL, HEIGHT)]),
        ("south", [(-WALL, -WALL, 0), (WIDTH + WALL, 0, HEIGHT)]),
        ("west", [(-WALL, 0, 0), (0, DEPTH, HEIGHT)]),
        ("east", [(WIDTH, 0, 0), (WIDTH + WALL, DEPTH, HEIGHT)]),
    ):
        proxy(f"wall_{name}", [Vector(c) for c in corners], collider=True)

    height, thick = 0.07, 0.02
    box("baseboard_n", 0, DEPTH - thick, 0, WIDTH, DEPTH, height, mats["baseboard"])
    box("baseboard_s", DOOR[1], 0, 0, WIDTH, thick, height, mats["baseboard"])
    box("baseboard_s0", 0, 0, 0, DOOR[0], thick, height, mats["baseboard"])
    box("baseboard_w", 0, 0, 0, thick, DEPTH, height, mats["baseboard"])
    box("baseboard_e", WIDTH - thick, 0, 0, WIDTH, DEPTH, height, mats["baseboard"])

    for index, (a, b) in enumerate(WINDOWS):
        build_window(index, a, b, mats)


def build_window(index, a, b, mats):
    z0, z1 = WINDOW_Z
    y0, y1 = DEPTH + 0.04, DEPTH + 0.1
    frame, paint = 0.06, mats["paint"]
    box(f"window{index}_left", a, y0, z0, a + frame, y1, z1, paint)
    box(f"window{index}_right", b - frame, y0, z0, b, y1, z1, paint)
    box(f"window{index}_top", a, y0, z1 - frame, b, y1, z1, paint)
    box(f"window{index}_bottom", a, y0, z0, b, y1, z0 + frame, paint)
    middle = (a + b) / 2
    box(f"window{index}_mullion", middle - frame / 2, y0, z0, middle + frame / 2, y1, z1, paint)
    box(f"window{index}_transom", a, y0, z1 - 0.42, b, y1, z1 - 0.42 + frame, paint)
    box(f"window{index}_sill", a - 0.06, DEPTH - 0.2, z0 - 0.04, b + 0.06, DEPTH + 0.04, z0, paint)
    box(f"window{index}_glass", a, DEPTH + 0.07, z0, b, DEPTH + 0.072, z1, mats["glass"], collection=EXTRA)

    ribs = int((b - a - 0.2) / 0.08)
    left = middle - ribs * 0.08 / 2
    for rib in range(ribs):
        x = left + rib * 0.08
        box(f"radiator{index}_{rib}", x, DEPTH - 0.14, 0.14, x + 0.06, DEPTH - 0.04, 0.72, mats["enamel"])


def build_furniture(furniture, mats):
    place(furniture, "bedSingle", GAP + 0.55, DEPTH - GAP - 1.07, 0, collider=True, interact="bed")
    place(furniture, "cabinetBedDrawerTable", 1.55, DEPTH - GAP - 0.3, 0, collider=True)
    place(furniture, "lampRoundTable", 1.55, DEPTH - GAP - 0.3, 0, z=furniture.height("cabinetBedDrawerTable"))

    desk_x, desk_y = 4.75, DEPTH - 0.55
    place(furniture, "desk", desk_x, desk_y, 0, collider=True)
    place(furniture, "laptop", desk_x, desk_y - 0.05, 0, z=furniture.height("desk"), interact="laptop")
    place(furniture, "chairDesk", desk_x, desk_y - 0.75, 180, collider=True)
    place(furniture, "pottedPlant", 2.85, DEPTH - 0.12, 0, z=WINDOW_Z[0])

    y = DEPTH - GAP
    for name in ("kitchenFridge", "kitchenSink", "kitchenCabinet", "kitchenStove"):
        _, low, high = furniture.get(name)
        width, depth = (high.x - low.x) * SCALE, (high.y - low.y) * SCALE
        props = {"collider": True}
        if name == "kitchenFridge":
            props["interact"] = "fridge"
        place(furniture, name, WIDTH - GAP - depth / 2, y - width / 2, -90, **props)
        if name != "kitchenFridge":
            place(furniture, "kitchenCabinetUpper", WIDTH - GAP - 0.21, y - width / 2, -90, z=1.5)
        y -= width
    box("backsplash", WIDTH - 0.012, y, 0.8, WIDTH, DEPTH - GAP - 0.82, 1.5, mats["tiles"])
    place(furniture, "trashcan", WIDTH - 0.35, y - 0.35, 0, collider=True)

    place(furniture, "rugRectangle", 1.9, 2.3, 90)
    place(furniture, "loungeSofa", GAP + 0.4, 2.3, 90, collider=True)
    place(furniture, "tableCoffee", 1.55, 2.3, 90, collider=True)
    place(furniture, "cabinetTelevision", 3.3, 2.3, -90, collider=True)
    place(furniture, "televisionVintage", 3.3, 2.3, -90, z=furniture.height("cabinetTelevision"))

    place(furniture, "coatRackStanding", 2.25, 0.4, 0, collider=True)
    place(furniture, "rugDoormat", (DOOR[0] + DOOR[1]) / 2, 0.55, 0)
    place(furniture, "doorwayFront", (DOOR[0] + DOOR[1]) / 2, 0.0, 0, interact="door")
    box_height = furniture.height("cardboardBoxClosed")
    for x, y_, z in ((WIDTH - 0.4, 0.4, 0), (WIDTH - 0.85, 0.4, 0), (WIDTH - 0.4, 0.4, box_height)):
        place(furniture, "cardboardBoxClosed", x, y_, 20 * (z > 0), z=z, collider=True)
    place(furniture, "cardboardBoxOpen", WIDTH - 0.45, 0.9, 20, collider=True)

    lamp_z = HEIGHT - furniture.height("lampSquareCeiling")
    for x, y_ in ((2.0, 2.3), (5.2, 3.6)):
        place(furniture, "lampSquareCeiling", x, y_, 0, z=lamp_z)
        light = bpy.data.lights.new(f"lamp_{x}", "POINT")
        light.energy = 60
        light.color = hex_to_linear("#ffd9a8")[:3]
        light.shadow_soft_size = 0.15
        link(bpy.data.objects.new(f"lamp_{x}", light), EXTRA).location = (x, y_, lamp_z - 0.1)


def build_outside(furniture, mats):
    """Двор и соседний дом за окном: только для вида, без запечённого света."""
    box("yard", -60, DEPTH + 1, -13, WIDTH + 60, DEPTH + 70, -12, mats["grass"], collection=EXTRA)
    for x, model in ((-6, "building-k"), (18, "building-e")):
        place(furniture, model, x, DEPTH + 34, 180, z=-12, scale=16, folder=CITY_KIT, collection=EXTRA)


# ---------- свет и запекание ----------


def setup_world(scene):
    world = scene.world or bpy.data.worlds.new("World")
    scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = hex_to_linear(SKY)
    background.inputs["Strength"].default_value = 1.6

    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 3.5
    sun.angle = math.radians(3)
    sun.color = hex_to_linear("#fff0dc")[:3]
    sun_obj = link(bpy.data.objects.new("sun", sun), EXTRA)
    sun_obj.rotation_euler = (math.radians(58), 0, math.radians(200))

    for index, (a, b) in enumerate(WINDOWS):
        portal = bpy.data.lights.new(f"portal{index}", "AREA")
        portal.shape = "RECTANGLE"
        portal.size, portal.size_y = b - a, WINDOW_Z[1] - WINDOW_Z[0]
        if hasattr(portal, "cycles") and hasattr(portal.cycles, "is_portal"):
            portal.cycles.is_portal = True
        else:
            portal.is_portal = True
        obj = link(bpy.data.objects.new(f"portal{index}", portal), EXTRA)
        obj.location = ((a + b) / 2, DEPTH + 0.12, sum(WINDOW_Z) / 2)
        obj.rotation_euler = (math.radians(-90), 0, 0)


def setup_cycles(scene):
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for backend in ("OPTIX", "CUDA", "HIP", "ONEAPI", "METAL"):
        try:
            prefs.compute_device_type = backend
        except TypeError:
            continue
        prefs.get_devices()
        devices = [device for device in prefs.devices if device.type == backend]
        if devices:
            for device in devices:
                device.use = True
            scene.cycles.device = "GPU"
            break
    print(f"[home] Cycles: {scene.cycles.device} {prefs.compute_device_type}")
    scene.cycles.samples = BAKE_SAMPLES
    scene.view_settings.view_transform = "AgX"


def join_static():
    static = bpy.data.collections[STATIC]
    meshes = [obj for obj in static.all_objects if obj.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    room = link(bpy.data.objects.new(ROOM, bpy.data.meshes.new(ROOM)), STATIC)
    for obj in meshes:
        obj.select_set(True)
    room.select_set(True)
    bpy.context.view_layer.objects.active = room
    bpy.ops.object.join()
    for obj in list(static.all_objects):
        if obj is not room:
            bpy.data.objects.remove(obj, do_unlink=True)
    return room


def strip_hidden_faces(room):
    """Наружные стороны коробки квартиры и днища мебели не видны, но съели бы место в карте света."""
    eps = 1e-3
    outer = ((0, -WALL), (0, WIDTH + WALL), (1, -WALL), (1, DEPTH + WALL), (2, -0.1), (2, HEIGHT + 0.1))
    bm = bmesh.new()
    bm.from_mesh(room.data)
    bm.normal_update()
    hidden = []
    for face in bm.faces:
        center = face.calc_center_median()
        on_outer = any(abs(center[axis] - value) < eps for axis, value in outer)
        bottom = face.normal.z < -0.9 and center.z < 0.02
        if on_outer or bottom:
            hidden.append(face)
    bmesh.ops.delete(bm, geom=hidden, context="FACES")
    bm.to_mesh(room.data)
    bm.free()


def box_project_uv(room):
    """UV в метрах проекцией по главной оси нормали: текстуры ложатся в реальном масштабе."""
    bm = bmesh.new()
    bm.from_mesh(room.data)
    bm.normal_update()
    layer = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        n = face.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        for loop in face.loops:
            co = loop.vert.co
            loop[layer].uv = (co.y, co.z) if axis == 0 else (co.x, co.z) if axis == 1 else (co.x, co.y)
    bm.to_mesh(room.data)
    bm.free()
    for uv in list(room.data.uv_layers):
        if uv.name not in ("UVMap",):
            room.data.uv_layers.remove(uv)


def lightmap_uv(room):
    uv = room.data.uv_layers.new(name="Lightmap")
    room.data.uv_layers.active = uv
    bpy.ops.object.select_all(action="DESELECT")
    room.select_set(True)
    bpy.context.view_layer.objects.active = room
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0)
    bpy.ops.object.mode_set(mode="OBJECT")
    room.data.uv_layers.active = room.data.uv_layers["UVMap"]
    room.data.uv_layers["UVMap"].active_render = True


def bake_lightmap(room) -> float:
    image = bpy.data.images.new("lightmap_bake", LIGHTMAP_SIZE, LIGHTMAP_SIZE, float_buffer=True, alpha=False)
    nodes_added = []
    for index, mat in enumerate(room.data.materials):
        if mat is None:
            mat = room.data.materials[index] = bpy.data.materials["plastic"]
        if any(existing is mat for existing, _ in nodes_added):
            continue
        node = mat.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = image
        mat.node_tree.nodes.active = node
        nodes_added.append((mat, node))

    scene = bpy.context.scene
    bake = scene.render.bake
    bake.use_pass_direct, bake.use_pass_indirect, bake.use_pass_color = True, True, False
    bake.margin = 6
    bpy.ops.object.select_all(action="DESELECT")
    room.select_set(True)
    bpy.context.view_layer.objects.active = room
    print("[home] запекаю свет…")
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"}, uv_layer="Lightmap", margin=6)

    for mat, node in nodes_added:
        mat.node_tree.nodes.remove(node)

    pixels = np.array(image.pixels[:], dtype=np.float32).reshape(-1, 4)[:, :3]
    scale = float(np.percentile(pixels, 99.5)) or 1.0
    encoded = np.clip(pixels / scale, 0, 1) ** (1 / 2.2)
    out = bpy.data.images.new("home_lightmap", LIGHTMAP_SIZE, LIGHTMAP_SIZE, alpha=False)
    out.colorspace_settings.name = "Non-Color"
    rgba = np.ones((encoded.shape[0], 4), dtype=np.float32)
    rgba[:, :3] = encoded
    out.pixels.foreach_set(rgba.ravel())
    out.filepath_raw = str(LIGHTMAP_PATH)
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(image)
    return scale


# ---------- сборка, экспорт, предпросмотр ----------


def build():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for collection in list(bpy.data.collections):
        bpy.data.collections.remove(collection)
    scene = bpy.context.scene

    mats = materials()
    furniture = Furniture(mats)
    build_shell(mats)
    build_furniture(furniture, mats)
    build_outside(furniture, mats)
    spawn = link(bpy.data.objects.new("spawn", None), PROXIES)
    spawn.location = (DOOR[1] - 0.25, 1.0, 0)
    spawn.rotation_euler.z = math.radians(-25)
    spawn["spawn"] = True
    setup_world(scene)

    room = join_static()
    strip_hidden_faces(room)
    box_project_uv(room)
    lightmap_uv(room)
    print(f"[home] моделей: {len(furniture.cache)}, полигонов в комнате: {len(room.data.polygons)}")

    BLEND_PATH.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), relative_remap=True)


def export(scale: float):
    room = bpy.data.objects[ROOM]
    room["lightmapScale"] = round(scale, 4)
    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH),
        export_format="GLB",
        export_extras=True,
        export_yup=True,
        export_cameras=False,
        export_lights=False,
        export_image_format="WEBP",
        export_image_quality=85,
    )
    sizes = {path.name: path.stat().st_size // 1024 for path in (GLB_PATH, LIGHTMAP_PATH)}
    print(f"[home] экспорт: {sizes} КБ, масштаб света {scale:.3f}")


def render_preview(folder: Path):
    scene = bpy.context.scene
    scene.cycles.samples = 128
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.render.image_settings.file_format = "JPEG"
    cam = link(bpy.data.objects.new("preview_cam", bpy.data.cameras.new("preview_cam")), EXTRA)
    cam.data.lens = 18
    cam.location = ((DOOR[0] + DOOR[1]) / 2, 1.0, 1.62)
    cam.rotation_euler = (math.radians(86), 0, math.radians(-38))
    scene.camera = cam
    scene.render.filepath = str(folder / "home_cycles.jpg")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if bpy.data.objects.get(ROOM) is None:
        build()
    scene = bpy.context.scene
    setup_cycles(scene)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    scale = bake_lightmap(bpy.data.objects[ROOM])
    export(scale)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), relative_remap=True)
    if "--preview" in args:
        render_preview(Path(args[args.index("--preview") + 1]))


main()
