# Архитектура

Как устроен код и где что лежит. Геймдизайн и правила игры — в `GAME_PROMPT.md`.

## Слои

```
UI (scripts/ui)  ──Game.act(action)──▶  Game (автозагрузка)  ──▶  Actions → core/*
       ▲                                     │
       └──── сигналы state_changed и др. ────┘
3D (scripts/interior) — квартира и кат-сцены, данные берёт из core (Appearance, Escort)
3D (scripts/city) — живой город под картой, про игру не знает: время и метки ставит CityMap
```

- **core** — вся логика игры. Только `RefCounted` и статические функции: ни узлов, ни сцен, ни
  ввода. Поэтому её можно тестировать без окна. Меняет состояние только через `Actions` (ход
  игрока) и `World` (ход времени).
- **app** — точка входа (`main.gd`) и автозагрузка `Game`: текущая партия, часы, сохранение,
  сигналы для интерфейса.
- **ui** — экраны и виджеты, собранные в коде (сцена одна — `scenes/main.tscn`). Ничего не меняет
  в `GameState` напрямую: только `Game.act(...)`, а данные читает из `Game.state`.
- **interior** — 3D: квартира от первого лица (своё тело видно, если опустить взгляд),
  персонажи из glb, кат-сцена свидания.

Зависимости идут сверху вниз: `ui` и `interior` знают про `core`, `core` не знает про них.

## Карта папок

```
godot/
  project.godot             автозагрузка Game, главная сцена
  scenes/main.tscn          единственная сцена: корень с main.gd
  content/                  весь игровой контент в JSON (см. ниже)
  assets/                   готовые ассеты: город, интерьеры, персонажи (собираются в tools/)
  scripts/
    app/
      main.gd               переключает экраны: старт → редактор героя → игра
      game.gd               автозагрузка Game: партия, ход времени, act(), сохранение, сигналы
    core/
      game_state.gd         GameState: все поля партии, сохранение в JSON, rng, chance/pick
      content.gd            Content: загрузка content/*.json, поиск по id
      actions.gd            Actions: все действия игрока {type, ...}, проверки и длительность
      world.gd              World: ход времени, голод и усталость, почасовые и суточные события
      money/
        economy.gd          Economy: pay/charge, аренда, формат рублей, полуночные расчёты
        heat.gd             Heat: жар, подозрительные поступления, блокировка карты
      golub/                мессенджер «Голубь»
        channel.gd          свой канал: подписчики, реклама, боты, взаимопиар, VIP
        posts.gd            посты своего канала: черновики, просмотры, реакции, комментарии
        feeds.gd            чужие каналы: генерация, подписки, реклама у них, офферы админов
        messenger.gd        личные чаты и диалоги из content/dialogs.json
      hero/
        appearance.gd       Appearance: внешность и предыстория героя, сборка для Actor
      escort/
        escort.gd           Escort: вызов домой и визит в агентство, риски
    interior/
      interior_view.gd      квартира: загрузка glb, коллизии, камера, герой, предметы
      actor.gd              персонаж из glb: рост, части, текстуры, перенос анимаций
      date_scene.gd         кат-сцена свидания от первого лица: стадии, камера, субтитры
      guest_motion.gd       движения гостьи поверх анимации: бёдра, наклон, взгляд на героя
    city/                   город целиком строится кодом при запуске
      city_layout.gd        CityLayout: план из city_layout.json, районы, участки, выбор лучом
      city_builder.gd       CityBuilder: застройка по стилям районов, вывески, фонари
      city_scenery.gd       CityScenery: океан, холмы, пляж, пирс, эстакады, порт
      city_traffic.gd       CityTraffic: маршруты людей и машин, расписание толпы
      city_sky.gd           CitySky: солнце, луна, дымка, сила ночных огней
      city_view.gd          CityView: сборка, камера, ход суток, рамки зданий
      city_cars.gd          CityCars: кузова, подробные вблизи и простые издалека
      city_plants.gd        CityPlants: деревья и пальмы с фото листьев
      city_batches.gd, city_meshes.gd, mesh_maker.gd   модели и их пакетная отрисовка
    ui/
      ui.gd                 UI: общие цвета, тема и конструкторы элементов
      screens/              полноэкранные: старт, редактор героя
      game/                 игровой экран и то, что видно всегда: Hud, лента событий
      city/                 карта города и карточка здания
      phone/                телефон и его приложения: «Голубь», «Шёлк», продвижение канала
      home/                 интерфейс поверх квартиры: прицел, подсказки, пауза, ноутбук
  tests/                    автотесты логики (run_tests.gd + test_*.gd)
tools/blender/              генераторы ассетов (Blender, Python)
art/                        исходники: .blend, описания персонажей, сторонние наборы
docs/                       геймдизайн и эта документация
```

Скрипты связаны через `class_name`, а не через пути. Файл можно переносить, только вместе с его
`.gd.uid`. Пути к скриптам прописаны всего в двух местах: `project.godot` (автозагрузка) и
`scenes/main.tscn`.

## Поток данных

1. Игрок нажимает кнопку → UI вызывает `Game.act({type = "...", ...})`.
2. `Actions.apply` находит обработчик по `type`, тот проверяет условия и возвращает текст ошибки
   или `""`. При ошибке состояние не меняется, а `Game` шлёт `action_failed(message)`.
3. При успехе время сдвигается на `Actions.DURATIONS[type]` через `World.advance`, игра
   сохраняется и уходит сигнал `state_changed`. Интерфейс перестраивается целиком.
4. Пока игрок ничего не делает, `Game._process` двигает время: внутри часа — `clock_ticked`,
   на смене часа — сохранение и `state_changed`.

Сигналы `Game`:

| Сигнал | Когда |
|---|---|
| `state_changed(state)` | действие или новый игровой час |
| `clock_ticked(state)` | время сдвинулось внутри часа |
| `action_failed(message)` | действие не прошло, текст для тоста |
| `paused_changed(paused)` | пауза включилась или выключилась |
| `faded(caption)` | действие прошло за кадром: затемнение с подписью |
| `guest_arrived(companion_id)` | гостья из «Шёлка» пришла домой: кат-сцена |

Время: `GameState.minutes` — минуты с полуночи первого дня. `World.advance` идёт по часам:
каждый час — `Channel/Posts/Feeds.hourly`, в полночь — `Economy.end_of_day`.

Случайность только через `state.rng` (`state.chance`, `state.pick`, `state.round_random`).
Генератор сохраняется вместе с партией, поэтому баги можно воспроизвести по сохранению. UI не
трогает `state.rng`: например, черновики постов берут свой генератор (`Posts.draft`).

Деньги списываются только через `Economy.pay` (покупка, может не пройти) и `Economy.charge`
(обязательный платёж, уводит в минус). Иначе статистика «Потрачено» не сойдётся.

## Контент (godot/content)

| Файл | Что внутри | Кто читает |
|---|---|---|
| `places.json` | места для трат: цена и эффекты | `Content.place` |
| `city.json` | здания на карте и места в них | `Content.building` |
| `city_layout.json` | план города: районы, парки, участки и вид зданий, вывески, реклама | `CityLayout` |
| `messages.json` | имена жертв, жалобы, сообщения фанатов | `Channel` |
| `dialogs.json` | контакты и диалоги: реплики, ответы, `effects` | `Messenger` |
| `posts.json` | шаблоны постов, реакции, комментарии, темы чужих каналов | `Posts`, `Feeds` |
| `escort.json` | агентство, анкеты (возраст ≥ 21 проверяется при загрузке), тексты вечеров | `Escort` |
| `character.json` | редактор героя: ползунки, выборы, предыстории, модели | `Appearance` |
| `date_cast.json` | внешность гостий для кат-сцены, их реплики по стадиям и анимации | `DateScene.cast_for` |

`effects` в ответах диалога — это поля `GameState` или `stats`. Тест
`test_dialog_effects_are_fields` ловит опечатки в ключах. Сделки с правилами (`offer` —
оффер админа, `sell_vip` — VIP фанату) идут через логику `core`, а не через `effects`.
Поэтому ответ может не пройти, и тогда вопрос остаётся открытым.

## Как добавить

- **Действие игрока.** Обработчик `static func _x(state, ...) -> String` в нужном модуле `core`.
  Затем строка в `Actions._run` (handlers), время в `Actions.DURATIONS` и тест в `tests/`. UI
  вызывает `Game.act({type = "x", ...})`.
- **Место для трат.** Запись в `places.json` и её id в `places` здания в `city.json`.
- **Здание на карте.** Запись в `city.json`, затем участок в `buildings` и вывеска в `signs`
  в `city_layout.json`. Ошибки поймает `tests/test_city.gd`.
- **Диалог.** Запись в `dialogs.json`. Запускает его `Messenger.start_dialog(state, chat, id)`.
- **Приложение телефона.** Строка в `Phone.APPS` и ветка `_add_<id>` в `phone.gd`. Экраны
  складываются в отдельный `*_views.gd` рядом.
- **Параметр внешности героя.** Запись в `sliders` или `choices` в `character.json`, код не
  нужен (виды ползунков описаны в `Appearance`).
- **Новая гостья.**
  1. Анкета в `escort.json`.
  2. Описание `art/characters/<id>.json`, сборка
     `blender -b --python tools/blender/human.py -- art/characters/<id>.json`.
  3. Запись в `date_cast.json` с `body`, `undressed.body` и `lines` для каждой стадии
     из `DateScene.STAGES`.
  4. Проверит `test_date_cast_is_complete`.

## Город

Людей и машины двигают шейдеры `shaders/city/people` и `traffic.gdshaderinc`: маршрут лежит в
данных экземпляра MultiMesh, процессор на них не тратится. Общие для всех шейдеров часы, сила
ночи и густота толпы — глобальные параметры `city_*` из `project.godot`, их ставит `CityView`.
Повторы, которые надо менять вместе: цикл светофора (`CityTraffic.CYCLE`,
`traffic.gdshaderinc`, `solid.gdshader`), размеры улиц (`CityLayout`, `ground.gdshader`) и
высота этажа (`CityBuilder.FLOOR_HEIGHT`, `facade.gdshader`).

Фото-фасады лежат слоями в `facade_*.jpg`. Их собирает `python tools/city_textures.py` из
материалов ambientCG и печатает сетку окон для `GRID` в `facade.gdshader`.

## Ассеты и инструменты (tools/blender)

| Скрипт | Что делает | Результат |
|---|---|---|
| `city.py` | старая плоская карта, игрой больше не используется | `assets/city/city.jpg`, `hotspots.json` |
| `interior_home.py` | квартира, запекание света, экспорт | `assets/interiors/home.glb`, `home_lightmap.png` |
| `human.py` | персонаж MakeHuman через MPFB2 по `art/characters/*.json` | `assets/characters/human/*.glb`, скины |

Как запускать и какой формат JSON — в docstring каждого скрипта. Анимации персонажей — библиотека
Quaternius (`assets/characters/quaternius/UAL1_Standard.glb`). `Actor` переносит их на скелет
MakeHuman по именам костей. Лицензии сторонних наборов — в `CREDITS.md`.

Участники свиданий — от 21 года. Бельё на 3D-моделях запечено в текстуру.
Для рисованного финала по E на диване у гостьи в `date_cast.json` задаётся `illustration`:
`portrait` и `top` — пути к двум совмещённым изображениям одинакового размера, `reply` —
реплика согласия. Без полного набора остаётся обычная сцена с затемнением.
`undress_3d: true` в записи гостьи переключает клавишу E с иллюстрации на 3D-жест с
уходом в темноту; по умолчанию выключено. Реплика задаётся полем `undress_reply`.

## Тесты и проверки

```
godot --headless --path godot --script res://tests/run_tests.gd   # тесты логики
godot --headless --path godot --import                             # импорт ассетов и кэш классов
godot --headless --path godot --quit-after 120                     # игра запускается без ошибок
```

Тест — метод `test_*` в `tests/test_*.gd`, наследник `TestSuite`. Проверки — `check(cond, msg)`
и `check_eq(a, b, msg)`. Код без узлов тестируется напрямую: `GameState.create(seed)` →
`Actions.apply(state, action)`.

Чит для ручных тестов: **F9** на игровом экране даёт +100 000 ₽ (`Game.cheat_money`). Работает
только в отладочной сборке (из редактора или `godot --path godot`), в экспорте выключен.

Стиль: GDScript со статической типизацией, строка до 100 символов, комментарии `##` на русском
описывают назначение и формат данных.

Концовок пока нет, игра бесконечная (`GAME_PROMPT.md`, раздел 14). Первая концовка добавит поле в
`GameState`, экран в `ui/screens/` и переключение в `main.gd`.
