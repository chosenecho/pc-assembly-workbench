extends Node3D

## Wrist-pivoted art attached to a precision input contact. The visual never moves
## the contact origin used by either the OpenXR or the keyboard/mouse adapter.
const LEFT_GLOVE := preload("res://assets/assembly_library/hands/service-glove-l.scn")
const RIGHT_GLOVE := preload("res://assets/assembly_library/hands/service-glove-r.scn")
const ContactPoses := preload("res://assembly/hands/glove_contact_poses.gd")
const FINGERS := ["Index", "Middle", "Ring", "Little", "Thumb"]
const FINGER_JOINTS := ["MCP", "PIP", "DIP"]
const THUMB_JOINTS := ["CMC", "MCP", "IP"]
const CONTACT_TIME := 0.095
const FREE_POSE_TIME := 0.135

enum Gesture { OPEN, PRESS, PINCH, GRIP, DRIVE, PINCH_PRESS, BRACE }
# Additional local flexion in degrees from the imported rest pose, proximal to distal.
const CURL := [
	[Vector3(11, 15, 6), Vector3(17, 22, 10), Vector3(23, 29, 13), Vector3(27, 34, 16), Vector3(7, 10, 6)],
	[Vector3(2, 4, 1), Vector3(31, 46, 21), Vector3(40, 55, 27), Vector3(47, 60, 30), Vector3(10, 15, 8)],
	[Vector3(28, 70, 40), Vector3(23, 42, 20), Vector3(35, 56, 28), Vector3(43, 63, 34), Vector3(20.39, 17.29, -1.14)],
	[Vector3(81, 101, 56), Vector3(83, 104, 60), Vector3(84, 102, 58), Vector3(82, 96, 57), Vector3(23, 28.8, 58)],
	[Vector3(22, 40, 18), Vector3(70, 94, 54), Vector3(72, 96, 55), Vector3(74, 92, 55), Vector3(28.84, 26.14, 25.91)],
	[Vector3(20, 73, 42), Vector3(32, 50, 25), Vector3(42, 61, 31), Vector3(50, 66, 34), Vector3(23, 6, 6)],
	[Vector3(3, 3, -3), Vector3(3, 2, -3), Vector3(3, 2, -2), Vector3(3, 2, -1), Vector3(-4, -1, -3)],
]
const BRACE_ADDUCTION := [2.7, 0.6, -0.7, -3.4]
const REST_SPREAD := [-2.0, -0.6, 0.8, 2.6]
const THUMB_OPPOSITION := [13.0, 22.0, 33.21, -4.15, 46.23, 36.0, 13.0]
# The free fist gathers the fingers and lays the thumb across the folded index.
const THUMB_ROLL := [0.0, 0.0, -4.44, -13.0, -6.92, 0.0, 0.0]
const FIST_THUMB_PRONATION := 30.0
const FIST_ADDUCTION := [0.0, 0.0, -2.0, -5.0]

var _model: Node3D
var _joints: Array[Node3D] = []
var _rest: Array[Quaternion] = []
var _from: Array[Quaternion] = []
var _to: Array[Quaternion] = []
var _index_tip: Node3D
var _thumb_tip: Node3D
var _grip_reference: Node3D
var _brace_reference: Node3D
var _skeleton: Skeleton3D
var _bone_ids: Array[int] = []
var _control_to_bind: Array[Transform3D] = []
var _side := 1.0
var _gesture := -1
var _grip_style: StringName
var _thickness := 0.0
var _blend := 1.0
var _thumb_window := Vector2(0.0, 1.0)
var _wrist_from := Transform3D.IDENTITY
var _wrist_to := Transform3D.IDENTITY
var _dot_material := StandardMaterial3D.new()
var _dot_color: Color
var _dot_pressed := false


func setup(index: int) -> void:
	_model = (LEFT_GLOVE if index == 0 else RIGHT_GLOVE).instantiate() as Node3D
	_model.name = "ServiceGlove"
	add_child(_model)
	_side = 1.0 if index == 0 else -1.0
	var prefix := "service_glove_l__" if index == 0 else "service_glove_r__"
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for finger: String in FINGERS:
		var names := THUMB_JOINTS if finger == "Thumb" else FINGER_JOINTS
		for joint_name: String in names:
			var joint := _model.find_child(prefix + finger + "_" + joint_name, true, false) as Node3D
			_joints.append(joint)
			_rest.append(joint.quaternion)
			var bone := _skeleton.find_bone(finger + "_" + joint_name)
			_bone_ids.append(bone)
			_control_to_bind.append(joint.global_transform.affine_inverse() * _skeleton.global_transform * _skeleton.get_bone_global_rest(bone))
	_from.resize(_joints.size())
	_to.resize(_joints.size())
	_index_tip = _model.find_child(prefix + "Index_tip", true, false) as Node3D
	_thumb_tip = _model.find_child(prefix + "Thumb_tip", true, false) as Node3D
	_grip_reference = _model.find_child(prefix + "Grip_reference", true, false) as Node3D
	_brace_reference = _model.find_child(prefix + "Brace_reference", true, false) as Node3D
	_model.hide()

	var dot := MeshInstance3D.new()
	dot.name = "ContactPoint"
	var sphere := SphereMesh.new()
	sphere.radius = 0.0017
	sphere.height = 0.0034
	sphere.radial_segments = 10
	sphere.rings = 5
	dot.mesh = sphere
	_dot_color = Color("92d6c2") if index == 0 else Color("edbc78")
	_dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dot_material.albedo_color = _dot_color
	dot.material_override = _dot_material
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dot)
	hide()


func display(hand: Dictionary, show_glove: bool, delta: float) -> void:
	visible = hand.active
	if not visible:
		_model.hide()
		return
	var previous_wrist := _model.global_transform
	global_transform = hand.pose
	if hand.press != _dot_pressed:
		_dot_pressed = hand.press
		_dot_material.albedo_color = _dot_color.lightened(0.55) if _dot_pressed else _dot_color
	if not show_glove:
		_model.hide()
		return

	var next := Gesture.OPEN
	if hand.get("brace", false):
		next = Gesture.BRACE
	elif hand.grip:
		next = Gesture.DRIVE if hand.press else Gesture.GRIP
	elif hand.pinch:
		# A deep XR trigger squeeze reports pinch and press together.
		next = Gesture.PINCH_PRESS if hand.press else Gesture.PINCH
	elif hand.press:
		next = Gesture.PRESS
	var style: StringName = hand.get("grip_style", &"")
	var width := float(hand.get("grip_thickness", 0.022 if style == &"precision_pinch" else 0.0016))
	# Pressing a driver trigger does not release the handle or unfold the index.
	if style != &"":
		next = Gesture.GRIP
	var first_frame := not _model.visible
	_model.show()
	if first_frame or next != _gesture or style != _grip_style or not is_equal_approx(width, _thickness):
		var fit := ContactPoses.sample(style, width)
		if first_frame and not fit.is_empty():
			_set_gesture(Gesture.OPEN, {}, true)
		elif not first_frame:
			# A contact frame can change orientation on pickup or release. Keep
			# the outgoing wrist in world space before blending in the new frame.
			_model.global_transform = previous_wrist
		_set_gesture(next, fit, first_frame and fit.is_empty())
		if first_frame and not fit.is_empty():
			_wrist_from = _wrist_to
			if hand.has("grip_approach"):
				# A grip frame can lie on its side above the bench. Approach along
				# world up while the open fingers close around the part.
				_wrist_from.origin += global_basis.inverse() * Vector3.UP * float(hand.grip_approach)
			else:
				_wrist_from.origin += Vector3(0, 0.010, 0.012)
		_grip_style = style
		_thickness = width
	if _blend < 1.0:
		var duration := FREE_POSE_TIME if style == &"" and next in [Gesture.OPEN, Gesture.GRIP] else CONTACT_TIME
		_blend = minf(_blend + delta / duration, 1.0)
		var weight := smoothstep(0.0, 1.0, _blend)
		var thumb_weight := smoothstep(_thumb_window.x, _thumb_window.y, _blend)
		for i in _joints.size():
			_joints[i].quaternion = _from[i].slerp(_to[i], thumb_weight if i >= 12 else weight)
		_model.transform = _wrist_from.interpolate_with(_wrist_to, weight)
		_apply_skin()


func _apply_skin() -> void:
	# Apply proximal-to-distal so every bone follows its animated contact control.
	var inverse := _skeleton.global_transform.affine_inverse()
	for i in _joints.size():
		_skeleton.set_bone_global_pose(_bone_ids[i], inverse * _joints[i].global_transform * _control_to_bind[i])


func _set_gesture(next: Gesture, fit: Dictionary, instant: bool) -> void:
	# The four fingers curl under the thumb, then the thumb rolls over them.
	# Lead with the thumb on release so those surfaces clear in the reverse order.
	if next == Gesture.GRIP and fit.is_empty():
		_thumb_window = Vector2(0.32, 1.0)
	elif _gesture == Gesture.GRIP and _grip_style == &"":
		_thumb_window = Vector2(0.0, 0.68)
	else:
		_thumb_window = Vector2(0.0, 1.0)
	_gesture = next
	_wrist_from = _model.transform
	for digit in FINGERS.size():
		var curl: Vector3 = CURL[next][digit] if fit.is_empty() else fit.curl[digit]
		var spread := 0.0
		var roll := 0.0
		if not fit.is_empty():
			spread = fit.spread[digit]
			roll = fit.roll[digit]
		elif digit == 4:
			spread = THUMB_OPPOSITION[next]
			roll = THUMB_ROLL[next]
		elif next == Gesture.OPEN or next == Gesture.PRESS:
			spread = REST_SPREAD[digit]
		elif next == Gesture.GRIP or next == Gesture.DRIVE:
			spread = FIST_ADDUCTION[digit]
		elif next == Gesture.BRACE:
			spread = BRACE_ADDUCTION[digit]
		for knuckle in 3:
			var i := digit * 3 + knuckle
			_from[i] = _joints[i].quaternion
			var rotation := _rest[i] * Quaternion(Vector3.RIGHT, -deg_to_rad(curl[knuckle]))
			if knuckle == 0:
				rotation = Quaternion(Vector3.UP, _side * deg_to_rad(spread)) * Quaternion(Vector3.BACK, _side * deg_to_rad(roll)) * rotation
				if digit == 4 and next == Gesture.GRIP and fit.is_empty():
					# Oppose the thumb at its base so the pulp faces the folded index.
					rotation = rotation * Quaternion(Vector3.FORWARD, _side * deg_to_rad(FIST_THUMB_PRONATION))
			_to[i] = rotation
	if fit.is_empty():
		# Evaluate the target fingertip anchor, then restore the outgoing finger
		# pose. A transition can be interrupted at any point in its trajectory.
		for i in _joints.size():
			_joints[i].quaternion = _to[i]
		var anchor := _index_tip.global_position
		if next == Gesture.PINCH or next == Gesture.PINCH_PRESS:
			anchor = anchor.lerp(_thumb_tip.global_position, 0.5)
		elif next == Gesture.BRACE:
			anchor = _brace_reference.global_position
		elif next == Gesture.GRIP or next == Gesture.DRIVE:
			anchor = _grip_reference.global_position
		_wrist_to = Transform3D(Basis.IDENTITY, -_model.to_local(anchor))
	else:
		var angles: Vector3 = (fit.rotation as Vector3) * (PI / 180.0)
		var turn := Basis(Vector3.UP, angles.y * _side) * Basis(Vector3.RIGHT, angles.x) * Basis(Vector3.BACK, angles.z * _side)
		var offset: Vector3 = (fit.wrist as Vector3) * Vector3(_side, 1, 1) * 0.001
		_wrist_to = Transform3D(turn, offset)
	for i in _joints.size():
		_joints[i].quaternion = _to[i] if instant else _from[i]
	_blend = 1.0 if instant else 0.0
	if instant:
		_model.transform = _wrist_to
		_apply_skin()
