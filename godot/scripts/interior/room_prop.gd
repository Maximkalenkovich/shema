class_name RoomProp
extends RigidBody3D
## Предмет с физикой: лежит на мебели, падает без опоры, его можно взять и толкнуть.
## Начало координат — середина дна, поэтому предмет ставится точкой на поверхность.

const LAYER_PROP := 4
const LAYER_SUPPORT := 8
const LAYER_PLAYER := 16
const MIN_SIDE := 0.012

var id := ""
## Что делает [E]: сейчас это бывает только laptop.
var use := ""
var size := Vector3.ZERO
var home := Transform3D.IDENTITY


## Забирает видимые части у узла из glb; сам узел остаётся пустым.
func setup(source: Node3D, extras: Dictionary) -> void:
	id = String(source.name)
	use = extras.get("use", "")
	mass = extras.physics
	home = source.global_transform
	global_transform = home
	var bounds := AABB()
	var first := true
	for mesh: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		var local := home.affine_inverse() * mesh.global_transform
		var box := local * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
		mesh.reparent(self)
	size = bounds.size.max(Vector3.ONE * MIN_SIDE)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = bounds.get_center()
	add_child(collision)
	continuous_cd = true
	angular_damp = 1.5
	linear_damp = 0.2
	var surface := PhysicsMaterial.new()
	surface.friction = 0.8
	physics_material_override = surface
	set_active(true)


## Неактивный предмет держат в руках или везут на мебели: он ни с чем не сталкивается.
func set_active(active: bool) -> void:
	freeze = not active
	collision_layer = LAYER_PROP if active else 0
	collision_mask = LAYER_PROP | LAYER_SUPPORT | LAYER_PLAYER if active else 0
	if active:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		sleeping = false


func world_box() -> AABB:
	return global_transform * AABB(Vector3(-size.x / 2, 0, -size.z / 2), size)
