class_name DateScene
extends Node3D
## Свидание в квартире глазами героя. Стадии (STAGES): танец в одежде, приватный танец перед
## диваном и близость на диване. На диване можно выбрать рисованный финал.
## Стадии переключает GameScreen по stage_finished.
## Гостьи, их реплики и анимации — в content/date_cast.json, герой — из редактора (Appearance).
## Гостья без undressed остаётся одетой.
## Пока гостьи нет в date_cast.json, сцены нет: вечер обрывается затемнением.

## Время стадии вышло или игрок нажал пробел.
signal stage_finished

const CAST_PATH := "res://content/date_cast.json"
const ROLES: Array[String] = ["idle", "dance", "sit"]
## Стадия → длительность в секундах, по порядку.
const STAGES: Dictionary[String, float] = {dance = 13.0, show = 14.0, close = 13.0}
const HERO_HEIGHT := 1.8
const GUEST_HEIGHT := 1.68
## Пока экран выходит из затемнения, пробел не действует.
const SKIP_AFTER := 1.0

## Свободное место восточнее телевизора (координаты из tools/blender/interior_home.py).
const DANCE_SPOT := Vector3(4.4, 0, -2.3)
const DANCE_FAR := 1.5
const DANCE_NEAR := 0.6
const DANCE_TEMPO := 0.6

## Диван стоит у западной стены и смотрит на восток, перед ним журнальный столик.
const SOFA_YAW := PI / 2
## В позе Sitting_Idle колени над точкой персонажа, таз на 0,3 м позади: точка — у края сиденья.
const SEAT_DEPTH := 0.02
## Приватный танец — между столиком и телевизором.
const SHOW_FAR := 1.75
const SHOW_NEAR := 1.35
const SHOW_TEMPO := 0.45
## На диване гостья сидит вполоборота к герою и придвигается.
const CLOSE_FAR := 0.62
const CLOSE_NEAR := 0.4
const CLOSE_TURN := 0.5
const CLOSE_LEAN := 0.35
## Финал на диване: гостья совсем рядом, наклон глубже, покачивание затихает до дыхания.
const FINALE_NEAR := 0.22
const FINALE_LEAN := 0.85
const FINALE_SWAY := 0.25
const FINALE_SECONDS := 3.4
const CAMERA_BREATH := 0.008
const BREATH_SPEED := 1.4

## Свет героя слабее обычного: вблизи он засвечивает лицо гостьи.
const HERO_LIGHT := 0.15
const CAMERA_FOV := 65.0
const CAMERA_NEAR := 0.05
## Взгляд героя держится чуть ниже лица гостьи и догоняет её с этой скоростью.
const FOCUS_BELOW_HEAD := 0.12
const FOCUS_SPEED := 4.0
const MAX_LOOK_YAW := 1.1

const MOOD := Color(0.35, 0.12, 0.05, 0.3)
const MOOD_CLOSE := Color(0.22, 0.04, 0.06, 0.45)
const MOOD_LAYER := 5
const LINE_FADE := 0.5
const LINE_SIZE := 28
const LINE_BOTTOM := 90
const HINT_SIZE := 14
const HINT_BOTTOM := 24
const HINT_ALPHA := 0.6
const HINT := "Мышь — осмотреться  ·  Пробел — дальше"
const CLOSE_HINT := "E — снять топ  ·  Мышь — осмотреться  ·  Пробел — дальше"
const ART_SECONDS := 13.0
const REPLY_SECONDS := 2.4

var _cast: Dictionary
var _sofa: AABB
var _hero: Actor
var _guest: Actor
var _motion: GuestMotion
var _camera := Camera3D.new()
var _mood := CanvasLayer.new()
var _tint := ColorRect.new()
var _line := Label.new()
var _hint := Label.new()
var _illustration: ColorRect
var _duration := 0.0
var _tween: Tween
var _talk: Tween
var _stage := ""
var _elapsed := 0.0
var _focus := Vector3.INF
## Куда игрок отвёл взгляд от гостьи: x — вбок, y — вверх.
var _look := Vector2.ZERO
## Идёт финальное сближение: камера слегка покачивается, как дыхание.
var _finale := false


func _init(cast: Dictionary, sofa: AABB) -> void:
	_cast = cast
	_sofa = sofa


## Внешность героя и гостьи с полными путями или пустой словарь, если чего-то не хватает:
## {hero, guest, hero_undressed, guest_undressed, lines, illustration, undress_3d,
## undress_reply, animations, idle, dance, sit}.
## Герой собирается из hero (см. Appearance), lines — реплики гостьи по стадиям.
static func cast_for(companion_id: String, hero := {}) -> Dictionary:
	if not FileAccess.file_exists(CAST_PATH):
		return {}
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CAST_PATH))
	var people: Dictionary = data.people
	if not people.has(companion_id):
		return {}
	var person: Dictionary = people[companion_id]
	var cast := {
		hero = Appearance.look(hero),
		guest = Appearance.resolve(data.dir, person),
		hero_undressed = Appearance.look(hero, false),
		guest_undressed = Appearance.resolve(data.dir, person.get("undressed", person)),
		lines = person.get("lines", {}),
		undress_3d = bool(person.get("undress_3d", false)),
		undress_reply = str(person.get("undress_reply", "")),
		illustration = {},
		animations = data.animations.file,
	}
	var art: Dictionary = person.get("illustration", {})
	if (
		not str(art.get("reply", "")).is_empty()
		and ResourceLoader.exists(art.get("portrait", ""), "Texture2D")
		and ResourceLoader.exists(art.get("top", ""), "Texture2D")
	):
		cast.illustration = art
	for role in ROLES:
		cast[role] = data.animations[role]
	var files: Array[String] = [cast.animations]
	for look: String in ["hero", "guest", "hero_undressed", "guest_undressed"]:
		files.append_array(Appearance.files(cast[look]))
	for path in files:
		if not ResourceLoader.exists(path):
			return {}
	return cast


## look — результат Appearance.resolve или Appearance.look; рост из look важнее height.
static func make_actor(look: Dictionary, height: float) -> Actor:
	var actor := Actor.new(look.model, look.get("height", height))
	actor.parts = look.parts
	actor.textures = look.textures
	actor.tints = look.tints
	actor.bone_offsets.assign(look.get("bone_offsets", {}))
	actor.bone_scales.assign(look.get("bone_scales", {}))
	actor.motion_scale = look.get("motion_scale", 1.0)
	return actor


func _ready() -> void:
	visible = false
	_camera.fov = CAMERA_FOV
	_camera.near = CAMERA_NEAR
	add_child(_camera)
	_mood.layer = MOOD_LAYER
	_mood.visible = false
	add_child(_mood)
	var root := Control.new()
	root.theme = get_window().theme
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mood.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tint.color = MOOD
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_tint)
	_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_add_caption(root, _line, LINE_SIZE, LINE_BOTTOM)
	_line.modulate.a = 0.0
	_hint.modulate.a = HINT_ALPHA
	_add_caption(root, _hint, HINT_SIZE, HINT_BOTTOM)


func _process(delta: float) -> void:
	if _stage == "":
		return
	if _illustration == null:
		_place_camera(delta)
		_motion.gaze = _camera.global_position
	_elapsed += delta
	if _elapsed >= _duration:
		_finish()


func _unhandled_input(event: InputEvent) -> void:
	if _stage == "" or _elapsed == -INF:
		return
	var mouse := event as InputEventMouseMotion
	if mouse != null and _illustration == null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look -= mouse.relative * InteriorView.MOUSE_SENSITIVITY
		_look.x = clampf(_look.x, -MAX_LOOK_YAW, MAX_LOOK_YAW)
		_look.y = clampf(_look.y, InteriorView.MIN_PITCH, InteriorView.MAX_PITCH)
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or _elapsed <= SKIP_AFTER:
		return
	if key.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		_finish()
	elif key.physical_keycode == KEY_E and _can_remove_top():
		get_viewport().set_input_as_handled()
		_remove_top()


## Начинает стадию из STAGES. Вызывается под затемнением: актёры и камера встают на места.
func play(stage: String) -> void:
	visible = true
	_mood.visible = true
	_camera.make_current()
	_restart_tween()
	match stage:
		"dance":
			_dance()
		"show":
			_show()
		"close":
			_close()
	_look = Vector2.ZERO
	_finale = false
	_focus = Vector3.INF
	_elapsed = 0.0
	_stage = stage
	_duration = STAGES[stage]
	_hint.text = CLOSE_HINT if _can_remove_top() else HINT
	_say(_cast.lines.get(stage, []), _duration)


func _can_remove_top() -> bool:
	if _stage != "close" or _illustration != null:
		return false
	return _cast.undress_3d or not _cast.illustration.is_empty()


## Жест в 3D: реплика согласия, гостья придвигается вплотную, наклоняется, сцена уходит в темноту.
func _undress_3d() -> void:
	_finale = true
	_duration = REPLY_SECONDS + FINALE_SECONDS
	_hint.text = "Пробел — завершить вечер"
	_say([_cast.undress_reply], REPLY_SECONDS)
	_restart_tween()
	_tween.set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var near := _hero.position + Vector3(0, 0, -FINALE_NEAR)
	_tween.tween_property(_guest, "position", near, _duration)
	_tween.tween_property(_motion, "lean", FINALE_LEAN, _duration)
	_tween.tween_property(_motion, "sway", FINALE_SWAY, _duration)


## Включённый тумблер undress_3d имеет приоритет над рисованным финалом.
func _remove_top() -> void:
	_elapsed = 0.0
	if _cast.undress_3d:
		_undress_3d()
		return
	var art: Dictionary = _cast.illustration
	_duration = ART_SECONDS
	_hint.text = "Пробел — завершить вечер"
	_say([art.reply], REPLY_SECONDS)
	_illustration = ColorRect.new()
	_illustration.color = Color("120f23")
	_illustration.modulate.a = 0.0
	_illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.add_child(_illustration)
	_illustration.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var portrait := _art_layer(_illustration, art.portrait)
	var top := _art_layer(portrait, art.top)
	_restart_tween()
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_interval(REPLY_SECONDS * 0.5)
	_tween.tween_property(_illustration, "modulate:a", 1.0, 0.8)
	_tween.tween_interval(0.6)
	_tween.tween_property(top, "modulate:a", 0.0, 1.1)
	_tween.parallel().tween_property(top, "position:y", -48.0, 1.1)


static func _art_layer(parent: Control, path: String) -> TextureRect:
	var layer := TextureRect.new()
	layer.texture = load(path)
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return layer


## Герой стоит, гостья танцует, подходит вплотную и поворачивается вокруг себя.
func _dance() -> void:
	_set_actors(_cast.hero, _cast.guest)
	_hero.position = DANCE_SPOT + Vector3(0, 0, DANCE_FAR / 2)
	_hero.rotation.y = PI
	_hero.play(_cast.animations, _cast.idle)
	_guest.play(_cast.animations, _cast.dance)
	_guest.set_tempo(DANCE_TEMPO)
	_motion.sway = 0.7
	_perform(DANCE_FAR, DANCE_NEAR, STAGES.dance)


## Герой сидит на диване, гостья танцует перед ним.
func _show() -> void:
	_set_actors(_cast.hero_undressed, _cast.guest_undressed)
	_seat_hero()
	_guest.play(_cast.animations, _cast.dance)
	_guest.set_tempo(SHOW_TEMPO)
	_motion.sway = 1.0
	_perform(SHOW_FAR, SHOW_NEAR, STAGES.show)


## Гостья садится рядом, придвигается и наклоняется к герою, свет приглушается.
func _close() -> void:
	_set_actors(_cast.hero_undressed, _cast.guest_undressed)
	_seat_hero()
	_guest.play(_cast.animations, _cast.sit)
	var seconds := STAGES.close
	var near := _hero.position + Vector3(0, 0, -CLOSE_NEAR)
	_guest.position = _hero.position + Vector3(0, 0, -CLOSE_FAR)
	_guest.rotation.y = SOFA_YAW - CLOSE_TURN
	_tween.set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(_guest, "position", near, seconds * 0.6)
	_tween.tween_property(_motion, "lean", CLOSE_LEAN, seconds * 0.8)
	_tween.tween_property(_tint, "color", MOOD_CLOSE, seconds)


func _seat_hero() -> void:
	_hero.position = Vector3(_sofa.end.x - SEAT_DEPTH, 0, _sofa.get_center().z)
	_hero.rotation.y = SOFA_YAW
	_hero.play(_cast.animations, _cast.sit)


## Танец перед героем: гостья приближается, медленно оборачивается и снова смотрит на него.
func _perform(from: float, to: float, seconds: float) -> void:
	var forward := _hero.global_basis.z
	_guest.position = _hero.position + forward * from
	_guest.rotation.y = _hero.rotation.y + PI
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(_guest, "position", _hero.position + forward * to, seconds * 0.45)
	_tween.tween_property(_guest, "rotation:y", _guest.rotation.y + TAU, seconds * 0.45)


func _set_actors(hero: Dictionary, guest: Dictionary) -> void:
	for old: Actor in [_hero, _guest]:
		if old != null:
			old.queue_free()
	_hero = InteriorView.make_avatar(hero)
	_hero.light_energy = HERO_LIGHT
	_guest = make_actor(guest, GUEST_HEIGHT)
	add_child(_hero)
	add_child(_guest)
	_motion = GuestMotion.new(_guest)
	_guest.add_modifier(_motion)


## Камера в глазах героя: следит за гостьей, мышью взгляд можно отвести.
func _place_camera(delta: float) -> void:
	var eyes := InteriorView.eyes_of(_hero, _hero.global_basis.z)
	var head := _guest.bone_global_position("head")
	if eyes == Vector3.INF or head == Vector3.INF:
		return
	if _finale and is_finite(_elapsed):
		eyes.y += sin(_elapsed * BREATH_SPEED) * CAMERA_BREATH
	var wanted := head + Vector3.DOWN * FOCUS_BELOW_HEAD
	var step := 1.0 - exp(-FOCUS_SPEED * delta)
	_focus = wanted if _focus == Vector3.INF else _focus.lerp(wanted, step)
	var direction := (_focus - eyes).normalized()
	var pitch := asin(direction.y) + _look.y
	_camera.global_position = eyes
	_camera.global_rotation = Vector3(
		clampf(pitch, InteriorView.MIN_PITCH, InteriorView.MAX_PITCH),
		atan2(-direction.x, -direction.z) + _look.x,
		0.0
	)


## Реплики гостьи субтитрами, равномерно по стадии.
func _say(lines: Array, seconds: float) -> void:
	if _talk != null:
		_talk.kill()
	_line.modulate.a = 0.0
	if lines.is_empty():
		return
	var hold := seconds / lines.size() - LINE_FADE * 2
	_talk = create_tween()
	for text: String in lines:
		_talk.tween_callback(_line.set_text.bind("— " + text))
		_talk.tween_property(_line, "modulate:a", 1.0, LINE_FADE)
		_talk.tween_interval(maxf(hold, 0.0))
		_talk.tween_property(_line, "modulate:a", 0.0, LINE_FADE)


func _finish() -> void:
	if _elapsed == -INF:
		return
	_elapsed = -INF
	_finale = false
	stage_finished.emit()


func _restart_tween() -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()


static func _add_caption(root: Control, label: Label, size: int, bottom: int) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	root.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	label.offset_bottom = -bottom
	label.offset_top = -bottom
