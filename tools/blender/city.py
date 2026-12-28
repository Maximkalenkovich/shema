"""Строит изометрический город из моделей Kenney по godot/content/city.json и рендерит карту.

Собрать город с нуля, сохранить art/city.blend и отрендерить:
    blender -b --factory-startup --python tools/blender/city.py

Перерендерить вручную доработанный art/city.blend. Клики работают по объектам
с пользовательским свойством building_id, его нужно сохранить у ключевых зданий:
    blender -b art/city.blend --python tools/blender/city.py

Модели: art/vendor/kenney (CC0, см. CREDITS.md).
Результат: godot/assets/city/city.jpg и godot/assets/city/hotspots.json.
"""

import json
import math
import os
import random
from pathlib import Path

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
CITY_JSON = ROOT / "godot" / "content" / "city.json"
KENNEY = ROOT / "art" / "vendor" / "kenney"
OUT_DIR = ROOT / "godot" / "assets" / "city"
BLEND_PATH = ROOT / "art" / "city.blend"
RESOLUTION = (2560, 1440)
COLLECTION = "City"
LIBRARY = "KenneyAssets"
SEED = 7

PITCH = 30.0
ROAD = 6.0
BLOCK = PITCH - ROAD
SIDEWALK = 1.5
LOT = (BLOCK - SIDEWALK * 2) / 2
LOT_FIT = LOT - 0.9
RIVER_GAP = 8.0
RIVER_WIDTH = 26.0
GROUND_Z = 0.25
ROAD_Z = 0.01
CAR_SCALE = 1.45
TREE_SCALE = 9.0
LAMP_SCALE = 8.0
MAX_FILLER_SCALE = 11.0

COMMERCIAL = "city-kit-commercial/"
INDUSTRIAL = "city-kit-industrial/"
SUBURBAN = "city-kit-suburban/"
ROADS = "city-kit-roads/"
CARS = "car-kit/"

SINGLE_MODELS = {
    "panel": [COMMERCIAL + f"building-{s}" for s in "abcdfh"],
    "center": [COMMERCIAL + f"building-{s}" for s in "abcdfghilm"],
    "towers": [COMMERCIAL + f"building-skyscraper-{s}" for s in "abce"] + [COMMERCIAL + "building-m"],
    "industrial": [INDUSTRIAL + f"building-{s}" for s in "dgkmpt"],
}
WIDE_MODELS = {
    "panel": [COMMERCIAL + f"building-{s}" for s in "ek"],
    "center": [COMMERCIAL + f"building-{s}" for s in "ejkn"],
    "towers": [COMMERCIAL + f"building-{s}" for s in "jn"],
    "industrial": [INDUSTRIAL + f"building-{s}" for s in "abeqrs"],
}
BIG_MODELS = {
    "towers": [COMMERCIAL + f"building-skyscraper-{s}" for s in "bce"],
    "industrial": [INDUSTRIAL + f"building-{s}" for s in "cflnr"],
}
HOUSES = [SUBURBAN + f"building-type-{s}" for s in "abcdefghijklmnopqrstu"]
TREES = [SUBURBAN + "tree-large", SUBURBAN + "tree-small"]
VEHICLES = [CARS + name for name in ("sedan", "sedan-sports", "suv", "suv-luxury", "taxi", "van", "hatchback-sports", "police", "delivery", "truck")]
CHIMNEYS = [INDUSTRIAL + name for name in ("chimney-large", "chimney-medium")]
TANKS = [INDUSTRIAL + name for name in ("detail-tank-large", "detail-tank", "water-tower")]
CONTAINERS = [INDUSTRIAL + f"shipping-container-{s}" for s in "abc"]

DIRECTIONS = {"+x": (1, 0), "-x": (-1, 0), "+y": (0, 1), "-y": (0, -1)}
ANGLES = {"+x": 0, "+y": 90, "-x": 180, "-y": 270}

TINTABLE = (COMMERCIAL, INDUSTRIAL, SUBURBAN + "building")
FACADE_TINTS = {
    "panel": ("#f4e3c8", "#e9cdb5", "#dfe6ea", "#f1d9c4", "#e6e0d0", "#ffffff"),
    "center": ("#f2c9a8", "#e9b99a", "#f4e2b8", "#d9e4d2", "#f0d2c2", "#ffffff", "#e8d6f0"),
    "towers": ("#ffffff", "#dde8f2", "#e6eef0"),
    "industrial": ("#ffffff", "#e8e2d6", "#dfe4e8", "#f2dccb"),
}

GROUND_COLORS = {
    "panel": "#8fa36a",
    "center": "#a7a9a3",
    "towers": "#b9bcbf",
    "industrial": "#9b978d",
}

rng = random.Random(SEED)
_materials: dict = {}


# ---------- материалы и простая геометрия ----------


def hex_to_linear(value: str) -> tuple:
    value = value.lstrip("#")
    channels = [int(value[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return (*linear, 1.0)


def flat_material(color: str, roughness: float = 0.85):
    key = (color, roughness)
    if key not in _materials:
        mat = bpy.data.materials.new(f"flat_{color}")
        if mat.node_tree is None:
            mat.use_nodes = True
        bsdf = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = hex_to_linear(color)
        bsdf.inputs["Roughness"].default_value = roughness
        mat.diffuse_color = hex_to_linear(color)
        _materials[key] = mat
    return _materials[key]


def box(collection, name, x, y, w, d, h, mat, z=0.0):
    mesh = bpy.data.meshes.new(name)
    hw, hd = w / 2, d / 2
    verts = [(-hw, -hd, 0), (hw, -hd, 0), (hw, hd, 0), (-hw, hd, 0), (-hw, -hd, h), (hw, -hd, h), (hw, hd, h), (-hw, hd, h)]
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = (x, y, z)
    collection.objects.link(obj)
    return obj


def disc(collection, name, x, y, radius, height, mat, z=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=32, radius1=radius, radius2=radius, depth=height)
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, height / 2))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = (x, y, z)
    collection.objects.link(obj)
    return obj


# ---------- модели Kenney ----------


class Asset:
    def __init__(self, name: str, collection, low: Vector, high: Vector):
        self.name = name
        self.collection = collection
        self.low = low
        self.high = high

    @property
    def size(self) -> Vector:
        return self.high - self.low

    def fit(self, width: float, depth: float, rotation: int = 0) -> float:
        sx, sy = (self.size.y, self.size.x) if rotation % 180 else (self.size.x, self.size.y)
        return min(width / sx, depth / sy)


def make_tintable(mat):
    """Умножает текстуру на цвет объекта-копии: так одна модель даёт фасады разных цветов."""
    if mat.get("tintable") or mat.node_tree is None:
        return
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next((node for node in nodes if node.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None or not bsdf.inputs["Base Color"].is_linked:
        return
    source = bsdf.inputs["Base Color"].links[0].from_socket
    tint = nodes.new("ShaderNodeAttribute")
    tint.attribute_type = "INSTANCER"
    tint.attribute_name = "color"
    mix = nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    next(s for s in mix.inputs if s.name == "Factor" and s.type == "VALUE").default_value = 1.0
    links.new(source, next(s for s in mix.inputs if s.name == "A" and s.type == "RGBA"))
    links.new(tint.outputs["Color"], next(s for s in mix.inputs if s.name == "B" and s.type == "RGBA"))
    links.new(next(s for s in mix.outputs if s.name == "Result" and s.type == "RGBA"), bsdf.inputs["Base Color"])
    mat["tintable"] = True


class Assets:
    """Импортирует каждую модель один раз в исключённую из рендера коллекцию."""

    def __init__(self, scene):
        self.cache: dict = {}
        self.library = bpy.data.collections.new(LIBRARY)
        scene.collection.children.link(self.library)
        bpy.context.view_layer.layer_collection.children[LIBRARY].exclude = True

    def get(self, name: str) -> Asset:
        if name in self.cache:
            return self.cache[name]
        path = KENNEY / f"{name}.glb"
        if not path.exists():
            raise FileNotFoundError(f"Нет модели {path}. Скачай наборы Kenney, см. CREDITS.md")
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(path))
        imported = [obj for obj in bpy.data.objects if obj not in before]
        bpy.context.view_layer.update()
        points = [obj.matrix_world @ Vector(c) for obj in imported if obj.type == "MESH" for c in obj.bound_box]
        low = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
        high = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
        offset = Vector(((low.x + high.x) / 2, (low.y + high.y) / 2, low.z))

        collection = bpy.data.collections.new(f"asset:{name}")
        self.library.children.link(collection)
        for obj in imported:
            for owner in list(obj.users_collection):
                owner.objects.unlink(obj)
            collection.objects.link(obj)
        collection.instance_offset = offset
        if name.startswith(TINTABLE):
            for obj in imported:
                for slot in obj.material_slots:
                    if slot.material:
                        make_tintable(slot.material)
        asset = Asset(name, collection, low - offset, high - offset)
        self.cache[name] = asset
        return asset


def place(collection, asset: Asset, x, y, scale, rotation=0, z=GROUND_Z, tint="#ffffff"):
    empty = bpy.data.objects.new(asset.name.split("/")[-1], None)
    empty.instance_type = "COLLECTION"
    empty.instance_collection = asset.collection
    empty.location = (x, y, z)
    empty.rotation_euler.z = math.radians(rotation)
    empty.scale = (scale, scale, scale)
    empty.color = hex_to_linear(tint)
    empty["bbox_min"] = list(asset.low)
    empty["bbox_max"] = list(asset.high)
    collection.objects.link(empty)
    return empty


def world_corners(obj) -> list:
    if obj.instance_type == "COLLECTION" and "bbox_min" in obj:
        low, high = Vector(obj["bbox_min"]), Vector(obj["bbox_max"])
        return [
            obj.matrix_world @ Vector((x, y, z))
            for x in (low.x, high.x)
            for y in (low.y, high.y)
            for z in (low.z, high.z)
        ]
    if obj.type == "MESH":
        return [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    return []


# ---------- сетка города ----------


def block_origin(bx: int, by: int) -> tuple:
    return bx * PITCH + ROAD / 2, by * PITCH + ROAD / 2


def lot_center(bx, by, lx, ly, lw=1, lh=1) -> tuple:
    ox, oy = block_origin(bx, by)
    return ox + SIDEWALK + LOT * (lx + lw / 2), oy + SIDEWALK + LOT * (ly + lh / 2)


def district_style(city: dict, bx: int, by: int) -> str:
    for district in city["districts"]:
        cols, rows = district["cols"], district["rows"]
        if cols[0] <= bx <= cols[1] and rows[0] <= by <= rows[1]:
            return district["style"]
    return "center"


def river_band(city) -> tuple:
    south = city["grid"]["rows"] * PITCH + ROAD / 2 + RIVER_GAP
    return south, south + RIVER_WIDTH


def exits(city) -> list:
    """Дороги из города: (узел k, узел j, направление, длина в тайлах)."""
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    return [(3, rows, "+y", 26), (0, 3, "-x", 22), (cols, 1, "+x", 22), (4, 0, "-y", 22)]


# ---------- дороги ----------


def tile_rotation(connections: set) -> tuple:
    if len(connections) == 4:
        return "road-crossroad", 0
    if len(connections) == 3:
        closed = next(d for d in DIRECTIONS if d not in connections)
        return "road-intersection", ANGLES[closed] - 90
    if connections in ({"+x", "-x"}, {"+y", "-y"}):
        return "road-straight", 0 if "+x" in connections else 90
    for rotation in (0, 90, 180, 270):
        turned = {(ANGLES[d] - rotation) % 360 for d in connections}
        if turned == {180, 270}:
            return "road-bend", rotation
    return "road-end", 0


def build_roads(collection, city, assets, frame_objects):
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    connections = {(k, j): set() for k in range(cols + 1) for j in range(rows + 1)}
    for (k, j), dirs in connections.items():
        for name, (dx, dy) in DIRECTIONS.items():
            if (k + dx, j + dy) in connections:
                dirs.add(name)
    for k, j, direction, _ in exits(city):
        connections[(k, j)].add(direction)

    for (k, j), dirs in connections.items():
        model, rotation = tile_rotation(dirs)
        frame_objects.append(place(collection, assets.get(ROADS + model), k * PITCH, j * PITCH, ROAD, rotation, ROAD_Z))

    straight = assets.get(ROADS + "road-straight")
    tiles_between = int(BLOCK / ROAD)
    for k in range(cols + 1):
        for j in range(rows + 1):
            if k < cols:
                for t in range(tiles_between):
                    frame_objects.append(place(collection, straight, k * PITCH + ROAD * (t + 1), j * PITCH, ROAD, 0, ROAD_Z))
            if j < rows:
                for t in range(tiles_between):
                    frame_objects.append(place(collection, straight, k * PITCH, j * PITCH + ROAD * (t + 1), ROAD, 90, ROAD_Z))

    south, north = river_band(city)
    for k, j, direction, length in exits(city):
        dx, dy = DIRECTIONS[direction]
        for t in range(1, length + 1):
            x, y = k * PITCH + dx * ROAD * t, j * PITCH + dy * ROAD * t
            if direction == "+y" and south - 3 <= y <= north + 3:
                continue
            place(collection, straight, x, y, ROAD, 0 if dx else 90, ROAD_Z)


def build_vehicles(collection, city, assets):
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    segments = []
    for k in range(cols + 1):
        for j in range(rows + 1):
            if k < cols:
                segments.append((k * PITCH + ROAD / 2, j * PITCH, True))
            if j < rows:
                segments.append((k * PITCH, j * PITCH + ROAD / 2, False))
    for x0, y0, along_x in segments:
        for _ in range(rng.choice((0, 1, 1, 2))):
            lane = rng.choice((-1, 1))
            offset = rng.uniform(3, BLOCK - 3)
            car = assets.get(rng.choice(VEHICLES))
            if along_x:
                x, y, rotation = x0 + offset, y0 + lane * 1.5, 90 if lane > 0 else 270
            else:
                x, y, rotation = x0 + lane * 1.5, y0 + offset, 180 if lane > 0 else 0
            place(collection, car, x, y, CAR_SCALE, rotation, ROAD_Z + 0.1)


# ---------- кварталы ----------


def build_park(collection, bx, by, assets, with_pond: bool):
    ox, oy = block_origin(bx, by)
    cx, cy = ox + BLOCK / 2, oy + BLOCK / 2
    box(collection, "park", cx, cy, BLOCK, BLOCK, GROUND_Z, flat_material("#6c9a47"))
    path = flat_material("#d8cdb4")
    box(collection, "park_path", cx, cy, BLOCK, 1.6, 0.04, path, z=GROUND_Z)
    box(collection, "park_path", cx, cy, 1.6, BLOCK, 0.04, path, z=GROUND_Z)
    if with_pond:
        disc(collection, "pond", cx + 5.5, cy + 5.5, 4.0, 0.06, flat_material("#4a8fbf", 0.08), z=GROUND_Z)
    for _ in range(16):
        x = ox + rng.uniform(1.5, BLOCK - 1.5)
        y = oy + rng.uniform(1.5, BLOCK - 1.5)
        if abs(x - cx) < 1.8 or abs(y - cy) < 1.8:
            continue
        if with_pond and math.hypot(x - cx - 5.5, y - cy - 5.5) < 5:
            continue
        place(collection, assets.get(rng.choice(TREES)), x, y, TREE_SCALE * rng.uniform(0.8, 1.2), rng.randrange(360))


def pick(pool: list, reserved: set) -> str:
    """Модели ключевых зданий в застройке не повторяются, пока есть замена."""
    free = [name for name in pool if name not in reserved]
    return rng.choice(free or pool)


def industrial_extras(collection, assets, x, y):
    roll = rng.random()
    if roll < 0.4:
        for dx, dy in ((-2.5, -2.5), (2.5, 2.5)):
            tank = assets.get(rng.choice(TANKS))
            place(collection, tank, x + dx, y + dy, tank.fit(4.5, 4.5))
    elif roll < 0.7:
        for i in range(4):
            container = assets.get(rng.choice(CONTAINERS))
            place(collection, container, x - 3 + i * 2, y + rng.uniform(-2, 2), 6.0, 0)
    else:
        chimney = assets.get(rng.choice(CHIMNEYS))
        place(collection, chimney, x, y, 9.0)


def fill_block(collection, assets, style, bx, by, taken, reserved):
    def tint():
        return rng.choice(FACADE_TINTS[style])

    free = {(lx, ly) for lx in range(2) for ly in range(2) if (bx, by, lx, ly) not in taken}
    if len(free) == 4 and style in BIG_MODELS and rng.random() < (0.35 if style == "towers" else 0.5):
        asset = assets.get(pick(BIG_MODELS[style], reserved))
        rotation = rng.choice((0, 90, 180, 270))
        x, y = lot_center(bx, by, 0, 0, 2, 2)
        scale = min(asset.fit(LOT * 2 - 1.2, LOT * 2 - 1.2, rotation), MAX_FILLER_SCALE)
        place(collection, asset, x, y, scale, rotation, tint=tint())
        if style == "industrial":
            chimney = assets.get(rng.choice(CHIMNEYS))
            place(collection, chimney, x + rng.choice((-8, 8)), y + rng.choice((-8, 8)), 9.0)
        return

    for ly in range(2):
        if {(0, ly), (1, ly)} <= free and rng.random() < 0.35:
            asset = assets.get(pick(WIDE_MODELS[style], reserved))
            rotation = rng.choice((0, 180))
            x, y = lot_center(bx, by, 0, ly, 2, 1)
            place(collection, asset, x, y, asset.fit(LOT * 2 - 1.2, LOT_FIT, rotation), rotation, tint=tint())
            free -= {(0, ly), (1, ly)}

    for lx, ly in sorted(free):
        x, y = lot_center(bx, by, lx, ly)
        if style == "industrial" and rng.random() < 0.3:
            industrial_extras(collection, assets, x, y)
            continue
        if style == "panel" and rng.random() < 0.12:
            for _ in range(3):
                tree = assets.get(rng.choice(TREES))
                place(collection, tree, x + rng.uniform(-3, 3), y + rng.uniform(-3, 3), TREE_SCALE, rng.randrange(360))
            continue
        asset = assets.get(pick(SINGLE_MODELS[style], reserved))
        rotation = rng.choice((0, 90, 180, 270))
        place(collection, asset, x, y, asset.fit(LOT_FIT, LOT_FIT, rotation), rotation, tint=tint())


def street_lamps(collection, assets, bx, by):
    lamp = assets.get(ROADS + "light-square")
    ox, oy = block_origin(bx, by)
    inset = 0.6
    for x, y, rotation in (
        (ox + BLOCK / 2, oy + inset, 180),
        (ox + BLOCK / 2, oy + BLOCK - inset, 0),
        (ox + inset, oy + BLOCK / 2, 90),
        (ox + BLOCK - inset, oy + BLOCK / 2, -90),
    ):
        place(collection, lamp, x, y, LAMP_SCALE, rotation, 0.2)


def build_blocks(collection, city, assets, reserved):
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    parks = {tuple(park) for park in city["parks"]}
    taken = set()
    for building in city["buildings"]:
        bx, by = building["block"]
        lx, ly, lw, lh = building["lot"]
        taken |= {(bx, by, i, j) for i in range(lx, lx + lw) for j in range(ly, ly + lh)}

    for bx in range(cols):
        for by in range(rows):
            if (bx, by) in parks:
                build_park(collection, bx, by, assets, with_pond=(bx + by) % 2 == 0)
                street_lamps(collection, assets, bx, by)
                continue
            style = district_style(city, bx, by)
            ox, oy = block_origin(bx, by)
            box(collection, "sidewalk", ox + BLOCK / 2, oy + BLOCK / 2, BLOCK, BLOCK, 0.2, flat_material("#b6b9c2"))
            inner = BLOCK - SIDEWALK * 2
            box(collection, "yard", ox + BLOCK / 2, oy + BLOCK / 2, inner, inner, 0.05, flat_material(GROUND_COLORS[style]), z=0.2)
            fill_block(collection, assets, style, bx, by, taken, reserved)
            street_lamps(collection, assets, bx, by)


def build_key_buildings(collection, city, assets):
    for building in city["buildings"]:
        bx, by = building["block"]
        lx, ly, lw, lh = building["lot"]
        x, y = lot_center(bx, by, lx, ly, lw, lh)
        rotation = building.get("rotation", 0)
        asset = assets.get(building["model"])
        scale = asset.fit(LOT * lw - 1.0, LOT * lh - 1.0, rotation)
        obj = place(collection, asset, x, y, scale, rotation, tint=building.get("tint", "#ffffff"))
        obj.name = f"key_{building['id']}"
        obj["building_id"] = building["id"]


# ---------- земля, река, окрестности ----------


def build_ground(collection, city):
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    width, height = cols * PITCH, rows * PITCH
    grass = box(collection, "ground", width / 2, height / 2, 2000, 2000, 0.2, flat_material("#7d9b55"), z=-0.25)
    grass["no_frame"] = True
    box(collection, "asphalt", width / 2, height / 2, width + ROAD, height + ROAD, 0.02, flat_material("#5f6676", 0.9), z=-0.03)

    south, north = river_band(city)
    river_y = (south + north) / 2
    river = box(collection, "river", width / 2, river_y, 2000, RIVER_WIDTH, 0.03, flat_material("#3d7fae", 0.08), z=-0.02)
    river["no_frame"] = True
    for side in (-1, 1):
        bank = box(collection, "embankment", width / 2, river_y + side * (RIVER_WIDTH / 2 + 1), 2000, 2, 0.35, flat_material("#a39d90"))
        bank["no_frame"] = True
    bridge_x = 3 * PITCH
    box(collection, "bridge", bridge_x, river_y, ROAD + 1, RIVER_WIDTH + 6, 0.4, flat_material("#5f6676", 0.9), z=-0.25)
    for side in (-1, 1):
        box(collection, "bridge_rail", bridge_x + side * (ROAD / 2 + 0.3), river_y, 0.3, RIVER_WIDTH + 6, 0.9, flat_material("#c9c4b8"), z=0.15)


def near_exit(city, x, y) -> bool:
    for k, j, direction, length in exits(city):
        dx, dy = DIRECTIONS[direction]
        sx, sy = k * PITCH, j * PITCH
        along = (x - sx) * dx + (y - sy) * dy
        across = abs((x - sx) * dy - (y - sy) * dx)
        if 0 <= along <= ROAD * (length + 1) and across < ROAD / 2 + 4:
            return True
    return False


def build_surroundings(collection, city, assets):
    """Лес и частный сектор вокруг города и за рекой."""
    cols, rows = city["grid"]["cols"], city["grid"]["rows"]
    width, height = cols * PITCH, rows * PITCH
    edge = ROAD / 2 + 7
    south, north = river_band(city)
    margin = 110
    forests = [
        (rng.uniform(-margin, width + margin), rng.uniform(-margin, height + margin + 60), rng.uniform(18, 40))
        for _ in range(26)
    ]
    step = 7.0
    for iy in range(int((height + margin * 2 + 60) / step)):
        for ix in range(int((width + margin * 2) / step)):
            x, y = ix * step - margin, iy * step - margin
            inside_city = -edge < x < width + edge and -edge < y < height + edge
            near_river = south - 4 < y < north + 4
            if inside_city or near_river or near_exit(city, x, y):
                continue
            in_forest = any(math.hypot(x - fx, y - fy) < radius for fx, fy, radius in forests)
            distance = max(-x, x - width, -y, 0)
            on_plot = ix % 2 == 0 and iy % 2 == 0
            if in_forest and rng.random() < 0.75:
                tree = assets.get(rng.choice(TREES))
                place(collection, tree, x + rng.uniform(-2.5, 2.5), y + rng.uniform(-2.5, 2.5), TREE_SCALE * rng.uniform(0.9, 1.3), rng.randrange(360), 0.0)
            elif on_plot and not in_forest and y < height and distance < 50 and rng.random() < 0.5:
                house = assets.get(rng.choice(HOUSES))
                rotation = rng.choice((0, 90, 180, 270))
                place(collection, house, x, y, house.fit(8.5, 8.5, rotation), rotation, 0.0)
            elif rng.random() < 0.04:
                place(collection, assets.get(rng.choice(TREES)), x, y, TREE_SCALE, rng.randrange(360), 0.0)


# ---------- сцена, камера, рендер ----------


def setup_world(scene):
    world = scene.world or bpy.data.worlds.new("World")
    scene.world = world
    if world.node_tree is None:
        world.use_nodes = True
    background = next(node for node in world.node_tree.nodes if node.type == "BACKGROUND")
    background.inputs["Color"].default_value = hex_to_linear("#cfdbe6")
    background.inputs["Strength"].default_value = 0.9

    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.2
    sun.data.angle = math.radians(4)
    sun.data.color = (1.0, 0.95, 0.88)
    sun.rotation_euler = (math.radians(48), math.radians(8), math.radians(160))
    scene.collection.objects.link(sun)


def setup_camera(scene, frame_objects):
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    cam.data.type = "ORTHO"
    cam.data.clip_start = 1
    cam.data.clip_end = 3000
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.rotation_euler = (math.radians(60), 0, math.radians(-45))
    bpy.context.view_layer.update()

    points = [point for obj in frame_objects for point in world_corners(obj)]
    center = sum(points, Vector()) / len(points)
    direction = cam.rotation_euler.to_matrix() @ Vector((0, 0, -1))
    cam.location = center - direction * 800
    bpy.context.view_layer.update()

    inverse = cam.matrix_world.inverted()
    local = [inverse @ point for point in points]
    min_x, max_x = min(p.x for p in local), max(p.x for p in local)
    min_y, max_y = min(p.y for p in local), max(p.y for p in local)
    cam.location += cam.matrix_world.to_3x3() @ Vector(((min_x + max_x) / 2, (min_y + max_y) / 2, 0))
    aspect = RESOLUTION[0] / RESOLUTION[1]
    cam.data.ortho_scale = max(max_x - min_x, (max_y - min_y) * aspect) * 1.03


def setup_render(scene):
    engines = [item.identifier for item in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    for engine in (os.environ.get("CITY_ENGINE"), "BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES"):
        if engine and engine in engines:
            scene.render.engine = engine
            break
    print(f"[city] движок рендера: {scene.render.engine}")
    if scene.render.engine == "CYCLES":
        scene.cycles.samples = 64
        scene.cycles.use_denoising = True
    elif hasattr(scene, "eevee"):
        scene.eevee.taa_render_samples = 64
        for flag in ("use_shadows", "use_gtao", "use_raytracing"):
            if hasattr(scene.eevee, flag):
                setattr(scene.eevee, flag, True)
    scene.render.resolution_x, scene.render.resolution_y = RESOLUTION
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 90
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = 0.7


def build(city):
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for collection in list(bpy.data.collections):
        bpy.data.collections.remove(collection)
    scene = bpy.context.scene
    assets = Assets(scene)
    collection = bpy.data.collections.new(COLLECTION)
    scene.collection.children.link(collection)

    reserved = {building["model"] for building in city["buildings"]}
    build_ground(collection, city)
    build_key_buildings(collection, city, assets)
    build_blocks(collection, city, assets, reserved)
    frame_objects = [obj for obj in collection.objects if not obj.get("no_frame")]
    build_roads(collection, city, assets, frame_objects)
    build_vehicles(collection, city, assets)
    build_surroundings(collection, city, assets)
    setup_world(scene)
    setup_camera(scene, frame_objects)
    setup_render(scene)
    print(f"[city] моделей: {len(assets.cache)}, объектов: {len(collection.objects)}")

    BLEND_PATH.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), relative_remap=True)


# ---------- экспорт карты ----------


def convex_hull(points: list) -> list:
    points = sorted(set(points))
    if len(points) < 3:
        return points

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for point in points:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], point) <= 0:
            lower.pop()
        lower.append(point)
    for point in reversed(points):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], point) <= 0:
            upper.pop()
        upper.append(point)
    return lower[:-1] + upper[:-1]


def to_pixels(scene, cam, point) -> tuple:
    projected = world_to_camera_view(scene, cam, Vector(point))
    width, height = scene.render.resolution_x, scene.render.resolution_y
    return round(projected.x * width, 1), round((1 - projected.y) * height, 1)


def export_hotspots(city):
    scene = bpy.context.scene
    cam = scene.camera
    corners: dict = {}
    for obj in scene.objects:
        building_id = obj.get("building_id")
        if building_id:
            corners.setdefault(building_id, []).extend(world_corners(obj))

    buildings = {}
    for building_id, points in corners.items():
        top = max(p.z for p in points)
        center_x = sum(p.x for p in points) / len(points)
        center_y = sum(p.y for p in points) / len(points)
        polygon = convex_hull([to_pixels(scene, cam, p) for p in points])
        buildings[building_id] = {
            "polygon": [list(point) for point in polygon],
            "anchor": list(to_pixels(scene, cam, (center_x, center_y, top))),
        }

    districts = {}
    for district in city["districts"]:
        cols, rows = district["cols"], district["rows"]
        x = (cols[0] + cols[1] + 1) / 2 * PITCH
        y = (rows[0] + rows[1] + 1) / 2 * PITCH
        districts[district["id"]] = {"name": district["name"], "anchor": list(to_pixels(scene, cam, (x, y, 0)))}

    layout = {
        "width": scene.render.resolution_x,
        "height": scene.render.resolution_y,
        "buildings": buildings,
        "districts": districts,
    }
    (OUT_DIR / "hotspots.json").write_text(json.dumps(layout, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main():
    city = json.loads(CITY_JSON.read_text(encoding="utf-8"))
    if bpy.data.collections.get(COLLECTION) is None:
        build(city)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.filepath = str(OUT_DIR / "city.jpg")
    bpy.ops.render.render(write_still=True)
    export_hotspots(city)
    print(f"[city] готово: {OUT_DIR}")


main()
