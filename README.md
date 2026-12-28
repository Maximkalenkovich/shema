# Схема

Сатирический симулятор карьеры 18+ для Steam.

- `docs/GAME_PROMPT.md` — геймдизайн и правила игры.
- `docs/ARCHITECTURE.md` — устройство кода: слои, папки, поток данных, как добавить фичу.
- `CREDITS.md` — сторонние ассеты и лицензии.

## Папки

- `godot/` — игра на Godot 4.7 (GDScript): `scripts/` код, `content/` JSON с контентом,
  `assets/` готовые модели и текстуры, `tests/` автотесты.
- `tools/blender/` — генераторы ассетов: карта города, квартира, персонажи (MakeHuman).
- `art/` — исходники: `.blend`, описания персонажей, сторонние наборы.

## Запуск

```
godot --path godot                                                 # игра
godot --headless --path godot --script res://tests/run_tests.gd   # тесты логики
```
