"""Генерирует переиспользуемую библиотеку 3D-моделей в art/library/models/*.glb.

Запуск:
    blender -b --factory-startup --python tools/blender/build_library.py
"""

import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LIB_DIR = ROOT / "art" / "library"
MODELS_DIR = LIB_DIR / "models"
CATALOG_PATH = LIB_DIR / "catalog.json"

sys.path.insert(0, str(HERE))
import furniture_gen
import interior_home


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def main():
    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    catalog = {}
    for name, builder in furniture_gen.BUILDERS.items():
        clear_scene()
        mats = interior_home.materials()
        mesh = builder(mats)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        points = [v.co for v in mesh.vertices]
        low = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
        high = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
        size = high - low

        out_path = MODELS_DIR / f"{name}.glb"
        bpy.ops.export_scene.gltf(
            filepath=str(out_path),
            export_format="GLB",
            export_yup=True,
            export_cameras=False,
            export_lights=False,
            export_image_format="WEBP",
            export_image_quality=85,
        )
        catalog[name] = {
            "file": f"models/{name}.glb",
            "size_m": [round(size.x, 3), round(size.y, 3), round(size.z, 3)],
            "polygons": len(mesh.polygons),
            "kb": out_path.stat().st_size // 1024,
        }
        print(f"[library] {name}: {len(mesh.polygons)} полигонов, {catalog[name]['kb']} КБ")

    CATALOG_PATH.write_text(json.dumps(catalog, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[library] готово: {len(catalog)} моделей в {MODELS_DIR}")


if __name__ == "__main__":
    main()
