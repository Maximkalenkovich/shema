class_name GuestMotion
extends SkeletonModifier3D
## Живость гостьи поверх готовой анимации: плавно качает бёдрами и держит взгляд на герое.
## Персонаж смотрит вдоль +Z своего узла Actor.

const PELVIS := "pelvis"
const SPINE := "spine_01"
const CHEST := "spine_03"
const THIGHS: Array[String] = ["thigh_l", "thigh_r"]
## Кость → доля поворота к цели взгляда.
const GAZE_BONES := {"neck_01": 0.4, "head": 0.6}

const SWAY_SPEED := 2.6
const SWAY_ROLL := 0.13
const SWAY_SHIFT := 0.045
const SWAY_TWIST := 0.12
## Длина ноги: на сколько наклонить бёдра, чтобы ступни не ездили вслед за тазом.
const LEG_LENGTH := 0.85
const MAX_GAZE := 1.0
## Цель за спиной: шея так не повернётся, взгляд отпускает.
const LOST_GAZE := 1.9
const GAZE_SPEED := 2.0
const HEAD_TILT := 0.12

## Сила покачивания от 0 до 1.
var sway := 0.0
## Наклон корпуса к цели взгляда, в радианах.
var lean := 0.0
## На что смотрит, в мировых координатах; Vector3.INF — никуда.
var gaze := Vector3.INF
var _actor: Actor
var _phase := 0.0
var _gaze_weight := 0.0


func _init(actor: Actor) -> void:
	_actor = actor


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	_phase += delta * SWAY_SPEED
	var to_skeleton := skeleton.global_basis.inverse() * _actor.global_basis
	if sway > 0.0:
		_sway(skeleton, to_skeleton)
	if lean > 0.0 and gaze != Vector3.INF:
		_lean(skeleton)
	_look(skeleton, to_skeleton, delta)


func _sway(skeleton: Skeleton3D, to_skeleton: Basis) -> void:
	var pelvis := _actor.find_bone(PELVIS)
	if pelvis == -1:
		return
	var forward := (to_skeleton * Vector3.BACK).normalized()
	var up := (to_skeleton * Vector3.UP).normalized()
	var side := sin(_phase) * sway
	var twist := cos(_phase) * sway * SWAY_TWIST
	var legs: Dictionary[int, Basis] = {}
	for bone_name in THIGHS:
		var thigh := _actor.find_bone(bone_name)
		if thigh != -1:
			legs[thigh] = skeleton.get_bone_global_pose(thigh).basis
	var pose := skeleton.get_bone_global_pose(pelvis)
	var shift := _actor.global_basis.x.normalized() * side * SWAY_SHIFT
	pose.origin += skeleton.global_basis.inverse() * shift
	pose.basis = Basis(up, twist) * Basis(forward, side * SWAY_ROLL) * pose.basis
	skeleton.set_bone_global_pose(pelvis, pose)
	for thigh in legs:
		var leg := skeleton.get_bone_global_pose(thigh)
		leg.basis = Basis(forward, -side * SWAY_SHIFT / LEG_LENGTH) * legs[thigh]
		skeleton.set_bone_global_pose(thigh, leg)
	_turn(skeleton, SPINE, Basis(forward, -side * SWAY_ROLL * 1.4))
	_turn(skeleton, CHEST, Basis(up, -twist * 1.5) * Basis(forward, side * SWAY_ROLL * 0.5))


func _lean(skeleton: Skeleton3D) -> void:
	var toward := gaze - _actor.global_position
	var axis := skeleton.global_basis.inverse() * Vector3.UP.cross(toward)
	if axis.length() > 0.001:
		_turn(skeleton, SPINE, Basis(axis.normalized(), lean))


func _look(skeleton: Skeleton3D, to_skeleton: Basis, delta: float) -> void:
	var head := _actor.find_bone("head")
	if head == -1 or gaze == Vector3.INF:
		return
	var pose := skeleton.get_bone_global_pose(head)
	var rest := skeleton.get_bone_global_rest(head).basis
	var facing := pose.basis.orthonormalized() * rest.orthonormalized().inverse()
	var current := (facing * (to_skeleton * Vector3.BACK)).normalized()
	var wanted := (skeleton.global_transform.affine_inverse() * gaze - pose.origin).normalized()
	var angle := current.angle_to(wanted)
	_gaze_weight = move_toward(_gaze_weight, float(angle < LOST_GAZE), delta * GAZE_SPEED)
	# Голова встаёт ровно, с лёгким наклоном: кратчайший поворот завалил бы её набок.
	var up := (to_skeleton * Vector3.UP).normalized()
	var upright := Basis.looking_at(wanted, up, true) * Basis(Vector3.BACK, HEAD_TILT)
	var aligned := upright * to_skeleton.orthonormalized().inverse()
	var change := (aligned * facing.inverse()).get_rotation_quaternion()
	var turn := minf(change.get_angle(), MAX_GAZE) * smoothstep(0.0, 1.0, _gaze_weight)
	if turn < 0.001:
		return
	var axis := change.get_axis().normalized()
	for bone_name: String in GAZE_BONES:
		_turn(skeleton, bone_name, Basis(axis, turn * GAZE_BONES[bone_name]))


func _turn(skeleton: Skeleton3D, bone_name: String, rotation_change: Basis) -> void:
	var bone := _actor.find_bone(bone_name)
	if bone == -1:
		return
	var pose := skeleton.get_bone_global_pose(bone)
	pose.basis = rotation_change * pose.basis
	skeleton.set_bone_global_pose(bone, pose)
