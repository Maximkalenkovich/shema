"""Импорт квартиры в Godot со сжатием текстур под видеокарту (BC/DXT) и мип-уровнями.

Godot сам сжимает текстуры только в редакторе, а при импорте из консоли оставляет их
несжатыми: вход в дом занимал десятки секунд, видеопамять забивалась на 2 ГБ.

    python tools/import_home.py [путь к Godot]
"""

import re
import subprocess
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1] / "godot"
INTERIORS = PROJECT / "assets" / "interiors"
CACHE = PROJECT / ".godot" / "imported"
GODOT = r"C:\Godot\Godot_v4.7.2-stable_win64_console.exe"


def run_import(godot: str) -> None:
    subprocess.run([godot, "--headless", "--path", str(PROJECT), "--import"], check=True)


def clear_extracted() -> None:
    """Текстуры извлекаются из home.glb заново, поэтому файлы от старой мебели не копятся."""
    for path in [*INTERIORS.glob("home_*.webp"), *INTERIORS.glob("home_*.webp.import")]:
        path.unlink()
    for path in CACHE.glob("home*"):
        path.unlink()


def compress_textures() -> int:
    changed = 0
    for path in INTERIORS.glob("home_*.webp.import"):
        text = path.read_text(encoding="utf-8")
        is_normal = "_nor_" in path.name
        for key, value in (
            ("compress/mode", 2),
            ("mipmaps/generate", "true"),
            ("compress/normal_map", 1 if is_normal else 2),
            ("detect_3d/compress_to", 0),
        ):
            text = re.sub(rf"^{re.escape(key)}=.*$", f"{key}={value}", text, flags=re.M)
        path.write_text(text, encoding="utf-8", newline="\n")
        changed += 1
    return changed


def main() -> None:
    godot = sys.argv[1] if len(sys.argv) > 1 else GODOT
    clear_extracted()
    run_import(godot)
    print(f"[import_home] сжимаю текстур: {compress_textures()}")
    run_import(godot)


if __name__ == "__main__":
    main()
