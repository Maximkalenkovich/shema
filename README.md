# Схема

Сатирический симулятор карьеры 18+ для Steam. Описание и правила — в `docs/GAME_PROMPT.md`.

- `godot/` — игра на Godot 4.7 (GDScript).
- `tools/blender/` — скрипты, которые собирают карту города и интерьеры.
- `art/` — исходники Blender и сторонние ассеты (лицензии — в `CREDITS.md`).

Тесты логики:

```
godot --headless --path godot --script res://tests/run_tests.gd
```
