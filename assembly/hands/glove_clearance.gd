extends RefCounted

const Collision := preload("res://assembly/precision_collision.gd")
const PALM := 1 << 5
# Radii follow the skin around the imported hand controls, in metres.
const FINGER_RADIUS := [0.007, 0.0075, 0.007, 0.006, 0.008]
const PALM_RADIUS := 0.015
const TOLERANCE := 0.001
const PAD_LENGTH := 0.012

var _capsule := CapsuleShape3D.new()
var _envelope := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D
var _tips: Array[Node3D] = []
var _joints: Array[Node3D]
var _model: Node3D


func _init(model: Node3D, joints: Array[Node3D]) -> void:
	_model = model
	_joints = joints
	for digit in 5:
		_tips.append(joints[digit * 3 + 2].find_children("*tip", "Node3D", false, false)[0] as Node3D)
	_envelope.radius = 0.105
	_query.collision_mask = Collision.LAYER


func setup_query(collision: Collision, held_item: Node3D) -> void:
	_space = _model.get_world_3d().direct_space_state
	# The held part follows its own accepted pose. Its carrying proxy can be
	# coarser than the visible surface, so omit it from the hand query.
	_query.exclude = collision.bodies_for(held_item) if is_instance_valid(held_item) else []


func sample(contact_digits: int, segments := 63) -> int:
	if segments == 63:
		_query.shape = _envelope
		_query.transform = Transform3D(Basis.IDENTITY, _model.to_global(Vector3(0.0, 0.0, -0.070)))
		if _space.intersect_shape(_query, 1).is_empty():
			return 0
	_query.shape = _capsule
	var blocked := 0
	if segments & PALM:
		for across in [-0.018, 0.0, 0.018]:
			if _overlaps(_model.to_global(Vector3(across, -0.001, -0.011)), _model.to_global(Vector3(across, -0.002, -0.069)), PALM_RADIUS):
				blocked |= PALM
				break
	for digit in 5:
		if not (segments & (1 << digit)):
			continue
		var base := digit * 3
		var radius: float = FINGER_RADIUS[digit]
		var first := _joints[base].global_position
		var middle := _joints[base + 1].global_position
		var distal := _joints[base + 2].global_position
		var tip := _tips[digit].global_position
		if contact_digits & (1 << digit):
			# Leave only the active pad out of the obstacle test.
			tip = tip.move_toward(distal, PAD_LENGTH + radius)
		if _overlaps(first, middle, radius) or _overlaps(middle, distal, radius - 0.001) or _overlaps(distal, tip, radius - 0.002):
			blocked |= 1 << digit
	return blocked


func _overlaps(from: Vector3, to: Vector3, radius: float) -> bool:
	var span := to - from
	var direction := span.normalized() if span.length_squared() > 1e-8 else Vector3.UP
	_capsule.radius = radius - TOLERANCE
	_capsule.height = span.length() + 2.0 * _capsule.radius
	_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, direction)), from.lerp(to, 0.5))
	return not _space.intersect_shape(_query, 1).is_empty()
