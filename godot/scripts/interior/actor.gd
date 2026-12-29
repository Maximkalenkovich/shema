class_name Actor
extends Node3D
## Персонаж из glb или gltf: подгоняется по росту, анимации берутся из отдельных файлов
## и переносятся на свой скелет по именам костей.
## К скелету модели можно прицепить части с той же риговкой (причёску).
## Свои материалы освещает тёплый свет рядом с персонажем.

const LIGHT_COLOR := Color("ffc49a")
const LIGHT_ENERGY := 0.7
const LIGHT_RANGE := 2.5
const LIGHT_FORWARD := 0.9
## Кожа мягче пластика: ниже шероховатость и блик, рельеф даёт карта нормалей рядом с диффузом.
const SKIN_ROUGHNESS := 0.62
const SKIN_SPECULAR := 0.35
const SKIN_NORMAL_SCALE := 0.5
const SKIN_NORMAL_SUFFIX := "_normal.png"
const RESET_ANIMATION := "RESET"
## Перемещения переносятся только для корня и таза, иначе пропорции чужой модели ломают тело.
const MOVING_BONES: Array[String] = ["root", "pelvis"]

## Исходные анимации по пути файла: большой файл библиотеки загружается один раз.
static var _sources: Dictionary[String, Dictionary] = {}

var parts: Array[String] = []
## Имя материала → путь к текстуре, которая заменяет его основной цвет.
var textures: Dictionary[String, String] = {}
## Имя материала → цвет, на который умножается его текстура (волосы в наборе серые).
var tints: Dictionary[String, Color] = {}
## Кость → множитель её смещения от родителя: длиннее ноги, шире плечи.
var bone_offsets: Dictionary[String, float] = {}
## Кость → равномерный масштаб вместе с дочерними костями.
var bone_scales: Dictionary[String, float] = {}
## Множитель перемещений корня и таза в анимациях: с длинными ногами таз выше.
var motion_scale := 1.0
## Яркость света рядом с персонажем.
var light_energy := LIGHT_ENERGY

var _model_path: String
var _height: float
var _body: Node3D
var _skeleton: Skeleton3D
var _player := AnimationPlayer.new()
var _library := AnimationLibrary.new()
var _pending: Array[String] = []


func _init(model_path: String, height: float) -> void:
	_model_path = model_path
	_height = height


func _ready() -> void:
	_body = load(_model_path).instantiate()
	add_child(_body)
	var skeletons := _body.find_children("*", "Skeleton3D", true, false)
	_skeleton = skeletons[0] if not skeletons.is_empty() else null
	for part in parts:
		_attach(part)
	_retexture()
	_reshape()
	_fit_height()
	_add_light()
	_body.add_child(_player)
	_player.add_animation_library("", _library)
	if not _pending.is_empty():
		play(_pending[0], _pending[1])


## Поправка позы поверх анимации; персонаж уже должен быть в дереве.
func add_modifier(modifier: SkeletonModifier3D) -> void:
	if _skeleton != null:
		_skeleton.add_child(modifier)


## Темп анимаций: 1 — как в исходнике.
func set_tempo(tempo: float) -> void:
	_player.speed_scale = tempo


## Зацикленная анимация из файла. Без имени берётся самая длинная, кроме служебной RESET.
func play(source_path: String, animation_name := "") -> void:
	if not is_node_ready():
		_pending = [source_path, animation_name]
		return
	var key := animation_name if animation_name != "" else source_path.get_file().get_basename()
	if not _library.has_animation(key):
		var source := _source(source_path)
		var clip := _pick(source.animations, animation_name)
		if clip == null or _skeleton == null:
			return
		var animation := clip.duplicate() as Animation
		animation.loop_mode = Animation.LOOP_LINEAR
		_retarget(animation, source.rest)
		_library.add_animation(key, animation)
	_player.play(key)


## {animations: имя → Animation, rest: поза покоя скелета исходника (см. _rest_pose)}.
static func _source(source_path: String) -> Dictionary:
	if not _sources.has(source_path):
		var found: Dictionary[String, Animation] = {}
		var scene: Node = load(source_path).instantiate()
		for player: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
			for clip in player.get_animation_list():
				if clip != RESET_ANIMATION:
					found[clip] = player.get_animation(clip)
		var skeletons := scene.find_children("*", "Skeleton3D", true, false)
		var rest := _rest_pose(skeletons[0], scene) if not skeletons.is_empty() else {}
		scene.free()
		_sources[source_path] = {animations = found, rest = rest}
	return _sources[source_path]


static func _pick(animations: Dictionary, animation_name: String) -> Animation:
	if animation_name != "":
		return animations.get(animation_name)
	var best: Animation = null
	for animation: Animation in animations.values():
		if best == null or animation.length > best.length:
			best = animation
	return best


## Поза покоя по именам костей в нижнем регистре: rotations — повороты в пространстве модели,
## origins — смещения от родителя, parents — имя родителя, directions — куда кость
## смотрит в пространстве модели (на единственную дочернюю, иначе нулевой вектор).
static func _rest_pose(skeleton: Skeleton3D, root: Node) -> Dictionary:
	var base := Basis()
	var node: Node = skeleton
	while node != root and node is Node3D:
		base = (node as Node3D).transform.basis * base
		node = node.get_parent()
	var rotations: Dictionary[String, Quaternion] = {}
	var origins: Dictionary[String, Vector3] = {}
	var parents: Dictionary[String, String] = {}
	var directions: Dictionary[String, Vector3] = {}
	for bone in skeleton.get_bone_count():
		var key := skeleton.get_bone_name(bone).to_lower()
		var rest := base * skeleton.get_bone_global_rest(bone).basis
		rotations[key] = rest.get_rotation_quaternion()
		origins[key] = skeleton.get_bone_rest(bone).origin
		var parent := skeleton.get_bone_parent(bone)
		parents[key] = skeleton.get_bone_name(parent).to_lower() if parent != -1 else ""
		var children := skeleton.get_bone_children(bone)
		directions[key] = (
			rest * skeleton.get_bone_rest(children[0]).origin
			if children.size() == 1
			else Vector3.ZERO
		)
	return {rotations = rotations, origins = origins, parents = parents, directions = directions}


## Повороты покоя своего скелета, довёрнутые так, чтобы кости смотрели туда же,
## куда у исходника (руки «буквой А» поднимаются в стороны, как у исходника).
static func _aligned(source_rest: Dictionary, target_rest: Dictionary) -> Dictionary:
	var corrections: Dictionary[String, Quaternion] = {}
	var result: Dictionary[String, Quaternion] = {}
	for key: String in target_rest.rotations:
		var correction := _correction(source_rest, target_rest, key, corrections)
		result[key] = correction * target_rest.rotations[key]
	return result


static func _correction(
	source_rest: Dictionary, target_rest: Dictionary, key: String, cache: Dictionary
) -> Quaternion:
	if key == "":
		return Quaternion.IDENTITY
	if not cache.has(key):
		var target: Vector3 = target_rest.directions.get(key, Vector3.ZERO)
		var source: Vector3 = source_rest.directions.get(key, Vector3.ZERO)
		if target.is_zero_approx() or source.is_zero_approx():
			var parent: String = target_rest.parents.get(key, "")
			cache[key] = _correction(source_rest, target_rest, parent, cache)
		else:
			cache[key] = Quaternion(target.normalized(), source.normalized())
	return cache[key]


## Дорожки исходника указывают на его иерархию: переводим их на свой скелет.
## Позы покоя скелетов могут различаться (руки вниз или в стороны), поэтому поворот
## переносится как отклонение от выровненного покоя в пространстве модели,
## а перемещения таза — в масштабе своего роста.
func _retarget(animation: Animation, source_rest: Dictionary) -> void:
	var skeleton_path := _body.get_path_to(_skeleton)
	var target_rest := _rest_pose(_skeleton, _body)
	if not source_rest.is_empty():
		target_rest.rotations = _aligned(source_rest, target_rest)
	var stride := motion_scale * _stride(source_rest, target_rest)
	for track in range(animation.get_track_count() - 1, -1, -1):
		var path := animation.track_get_path(track)
		var source_name := path.get_concatenated_subnames().to_lower()
		var bone := find_bone(source_name)
		var type := animation.track_get_type(track)
		var moving := type == Animation.TYPE_POSITION_3D
		if (
			path.get_subname_count() == 0
			or bone == -1
			or type == Animation.TYPE_SCALE_3D
			or (moving and source_name not in MOVING_BONES)
		):
			animation.remove_track(track)
			continue
		var target_name := _skeleton.get_bone_name(bone)
		animation.track_set_path(track, NodePath("%s:%s" % [skeleton_path, target_name]))
		var left := Quaternion.IDENTITY
		var right := Quaternion.IDENTITY
		if not source_rest.is_empty():
			var source_parent: String = source_rest.parents.get(source_name, "")
			var target_parent: String = target_rest.parents[target_name.to_lower()]
			left = (
				_rest_rotation(target_rest, target_parent).inverse()
				* _rest_rotation(source_rest, source_parent)
			)
			right = (
				_rest_rotation(source_rest, source_name).inverse()
				* _rest_rotation(target_rest, target_name.to_lower())
			)
		for key in animation.track_get_key_count(track):
			var value: Variant = animation.track_get_key_value(track, key)
			if moving:
				animation.track_set_key_value(track, key, left * (value as Vector3) * stride)
			else:
				animation.track_set_key_value(track, key, left * (value as Quaternion) * right)


static func _rest_rotation(rest: Dictionary, bone: String) -> Quaternion:
	return rest.rotations.get(bone, Quaternion.IDENTITY)


## Во сколько раз таз этой модели выше, чем у исходника анимации.
static func _stride(source_rest: Dictionary, target_rest: Dictionary) -> float:
	if source_rest.is_empty():
		return 1.0
	var source: Vector3 = source_rest.origins.get("pelvis", Vector3.ZERO)
	var target: Vector3 = target_rest.origins.get("pelvis", Vector3.ZERO)
	if source.is_zero_approx() or target.is_zero_approx():
		return 1.0
	return target.length() / source.length()


## Мировая позиция кости в текущей позе анимации; Vector3.INF, если кости нет.
func bone_global_position(bone_name: String) -> Vector3:
	if _skeleton == null:
		return Vector3.INF
	var bone := find_bone(bone_name)
	if bone == -1:
		return Vector3.INF
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(bone).origin


## Кость по имени без учёта регистра: у наборов моделей бывает «Head» и «head».
func find_bone(bone_name: String) -> int:
	var bone := _skeleton.find_bone(bone_name)
	if bone != -1:
		return bone
	for index in _skeleton.get_bone_count():
		if _skeleton.get_bone_name(index).to_lower() == bone_name.to_lower():
			return index
	return -1


## Анимации не трогают смещения и масштаб этих костей, поэтому поза задаётся один раз.
func _reshape() -> void:
	if _skeleton == null:
		return
	for bone_name in bone_offsets:
		var bone := find_bone(bone_name)
		if bone != -1:
			var rest := _skeleton.get_bone_rest(bone).origin
			_skeleton.set_bone_pose_position(bone, rest * bone_offsets[bone_name])
	for bone_name in bone_scales:
		var bone := find_bone(bone_name)
		if bone != -1:
			_skeleton.set_bone_pose_scale(bone, Vector3.ONE * bone_scales[bone_name])


## Сетки части переезжают на скелет базовой модели; кости связываются по именам.
func _attach(part_path: String) -> void:
	if _skeleton == null:
		push_warning("Actor: у модели нет скелета, часть %s не прицеплена" % part_path)
		return
	var part: Node = load(part_path).instantiate()
	for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D", true, false):
		mesh.owner = null
		mesh.get_parent().remove_child(mesh)
		_skeleton.add_child(mesh)
		mesh.transform = Transform3D.IDENTITY
		mesh.skeleton = NodePath("..")
	part.free()


func _meshes() -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = []
	meshes.assign(_body.find_children("*", "MeshInstance3D", true, false))
	return meshes


func _retexture() -> void:
	for mesh in _meshes():
		for surface in mesh.get_surface_override_material_count():
			var material := mesh.get_active_material(surface) as BaseMaterial3D
			if material == null:
				continue
			var key := material.resource_name
			if not textures.has(key) and not tints.has(key):
				continue
			var copy := material.duplicate() as BaseMaterial3D
			if textures.has(key):
				copy.albedo_texture = load(textures[key])
				_skin_finish(copy, textures[key], key)
			if tints.has(key):
				copy.albedo_color = tints[key]
			mesh.set_surface_override_material(surface, copy)


## Материалы кожи: матовая поверхность и поры из соседней карты нормалей, если она есть.
func _skin_finish(material: BaseMaterial3D, texture_path: String, key: String) -> void:
	if not key.contains("Skin"):
		return
	material.roughness = SKIN_ROUGHNESS
	material.metallic_specular = SKIN_SPECULAR
	var normal_path := texture_path.trim_suffix(".png") + SKIN_NORMAL_SUFFIX
	if ResourceLoader.exists(normal_path):
		material.normal_enabled = true
		material.normal_texture = load(normal_path)
		material.normal_scale = SKIN_NORMAL_SCALE


func _add_light() -> void:
	var light := OmniLight3D.new()
	light.light_color = LIGHT_COLOR
	light.light_energy = light_energy
	light.omni_range = LIGHT_RANGE
	# Только персонажи и подвижная мебель: на стенах был бы виден ползущий ореол.
	light.light_cull_mask = RoomLighting.LAYER_DYNAMIC
	light.position = Vector3(0, _height * 0.85, LIGHT_FORWARD)
	add_child(light)


func _fit_height() -> void:
	var to_local := global_transform.affine_inverse()
	var bounds := AABB()
	var first := true
	for mesh in _meshes():
		var box := to_local * mesh.global_transform * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	if first or bounds.size.y <= 0.0:
		return
	var factor := _height / bounds.size.y
	_body.scale *= factor
	_body.position.y -= bounds.position.y * factor
