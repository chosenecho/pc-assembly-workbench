extends Node3D

## Wrist-pivoted art attached to a precision input contact. The visual never moves
## the contact origin used by either the OpenXR or the keyboard/mouse adapter.
const LEFT_HAND := preload("res://assets/assembly_library/hands/operator-hand-l.scn")
const RIGHT_HAND := preload("res://assets/assembly_library/hands/operator-hand-r.scn")
const ContactPoses := preload("res://assembly/hands/glove_contact_poses.gd")
const Collision := preload("res://assembly/precision_collision.gd")
const Clearance := preload("res://assembly/hands/glove_clearance.gd")
const PINCH_PADS := (1 << 0) | (1 << 4)
const MAX_WRIST_RECOVERY_SPEED := 1.2
const FINGERS := ["Index", "Middle", "Ring", "Little", "Thumb"]
const FINGER_JOINTS := ["MCP", "PIP", "DIP"]
const THUMB_JOINTS := ["CMC", "MCP", "IP"]
# Local up for the low tabletop pinch. It places the opposed pads below the
# palm so the wrist can turn the work around the contact while clearing the mat.
const BENCH_PINCH_UP := Vector3(0.097, 0.905, 0.413)
const BENCH_PINCH_HANDOFF := Basis(Vector3.RIGHT, PI * 0.5)
const BENCH_PINCH_TUCK := Vector3(15.0, 40.0, 20.0)
const CONTACT_TIME := 0.095
const FREE_POSE_TIME := 0.135
const WHOLE_BLEND := Vector2(0.0, 1.0)
# The thumb and index meet together. The free fingers finish in sequence.
const CPU_CLOSURE := [Vector2(0.0, 0.82), Vector2(0.18, 0.90), Vector2(0.30, 0.95), Vector2(0.42, 1.0), Vector2(0.0, 0.82)]

enum Gesture { OPEN, PRESS, PINCH, GRIP, DRIVE, PINCH_PRESS, BRACE, DIMM_PRESS }
# Additional local flexion in degrees from the imported rest pose, proximal to distal.
const CURL := [
	[Vector3(11, 15, 6), Vector3(17, 22, 10), Vector3(23, 29, 13), Vector3(27, 34, 16), Vector3(7, 10, 6)],
	[Vector3(2, 4, 1), Vector3(31, 46, 21), Vector3(40, 55, 27), Vector3(47, 60, 30), Vector3(10, 15, 8)],
	[Vector3(28, 70, 40), Vector3(23, 42, 20), Vector3(35, 56, 28), Vector3(43, 63, 34), Vector3(20.39, 17.29, -1.14)],
	[Vector3(81, 101, 56), Vector3(83, 104, 60), Vector3(84, 102, 58), Vector3(82, 96, 57), Vector3(23, 28.8, 56)],
	[Vector3(22, 40, 18), Vector3(70, 94, 54), Vector3(72, 96, 55), Vector3(74, 92, 55), Vector3(28.84, 26.14, 25.91)],
	[Vector3(20, 73, 42), Vector3(32, 50, 25), Vector3(42, 61, 31), Vector3(50, 66, 34), Vector3(23, 6, 6)],
	[Vector3(3, 3, -3), Vector3(3, 2, -3), Vector3(3, 2, -2), Vector3(3.8, 2, -1), Vector3(-4, -1, -3)],
	[Vector3(4, 8, 4), Vector3(8, 14, 8), Vector3(35, 52, 27), Vector3(43, 56, 32), Vector3(14, 16, 8)],
]
const BRACE_ADDUCTION := [2.7, 0.6, -0.7, -3.4]
const REST_SPREAD := [-2.0, -0.6, 0.8, 2.6]
const THUMB_OPPOSITION := [13.0, 22.0, 33.21, -7.15, 46.23, 36.0, 13.0, 22.0]
# The free fist gathers the fingers and lays the thumb across the folded index.
const THUMB_ROLL := [0.0, 0.0, -4.44, -14.82, -6.92, 0.0, 0.0, 0.0]
const FIST_THUMB_PRONATION := 26.66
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
var _clearance: Clearance
var _limited := false
var _safe_wrist := Transform3D.IDENTITY
var _safe_anchor := Vector3.ZERO
var _safe_pads := 0
var _safe_pose := false
var _shown_angles: Array[Quaternion] = []
var _bone_ids: Array[int] = []
var _control_to_bind: Array[Transform3D] = []
var _side := 1.0
var _gesture := -1
var _grip_style: StringName
var _pregrasp := false
var _bench_pinch := false
var _psu_ear := false
var _thickness := 0.0
var _blend := 1.0
var _thumb_window := WHOLE_BLEND
var _cpu_closing := false
var _driver_wrap := 1.0
var _cpu_release := -1.0
var _dimm_regrip := -1.0
var _wrist_from := Transform3D.IDENTITY
var _wrist_to := Transform3D.IDENTITY
var _dot_material := StandardMaterial3D.new()
var _dot_color: Color
var _dot_pressed := false


func setup(index: int) -> void:
	_model = (LEFT_HAND if index == 0 else RIGHT_HAND).instantiate() as Node3D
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
	_clearance = Clearance.new(_model, _joints)
	_shown_angles.resize(_joints.size())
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


func display(hand: Dictionary, show_glove: bool, delta: float, collision: Collision = null, tracked := false, held_item: Node3D = null) -> void:
	visible = hand.active
	if not visible:
		_limited = false
		_safe_pose = false
		_model.hide()
		return
	var previous_wrist := _model.global_transform
	global_transform = hand.pose
	if hand.press != _dot_pressed:
		_dot_pressed = hand.press
		_dot_material.albedo_color = _dot_color.lightened(0.55) if _dot_pressed else _dot_color
	if not show_glove:
		_limited = false
		_safe_pose = false
		_model.hide()
		return

	var bench_pinch: bool = hand.get("bench_pinch", false)
	var bench_pinch_changed := bench_pinch != _bench_pinch
	_bench_pinch = bench_pinch
	var psu_ear: bool = hand.get("psu_ear", false)
	var ear_changed := psu_ear != _psu_ear
	_psu_ear = psu_ear
	var next := Gesture.OPEN
	if bench_pinch:
		next = Gesture.PINCH
	elif hand.get("brace", false):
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
	var pregrasp: bool = hand.get("pregrasp", false)
	var driver_wrap: float = hand.get("driver_wrap", 1.0)
	var cpu_release: float = hand.get("cpu_release", -1.0)
	var dimm_regrip: float = hand.get("dimm_regrip", -1.0)
	if style == &"dimm_press":
		next = Gesture.DIMM_PRESS
	var first_frame := not _model.visible
	_model.show()
	var opening := pregrasp != _pregrasp and cpu_release < 1.0
	var new_gesture := first_frame or next != _gesture or style != _grip_style or opening or bench_pinch_changed or ear_changed or not is_equal_approx(width, _thickness)
	_pregrasp = pregrasp
	var electric_fit: Dictionary = hand.get("electric_driver_fit", {})
	var moving_fit := not electric_fit.is_empty() or (style == &"driver_handle" and driver_wrap != _driver_wrap) or cpu_release != _cpu_release or dimm_regrip != _dimm_regrip
	_driver_wrap = driver_wrap
	_cpu_release = cpu_release
	_dimm_regrip = dimm_regrip
	var fit := {}
	if new_gesture or (moving_fit and electric_fit.get("weight", 0.0) < 1.0):
		fit = ContactPoses.dimm_regrip(width, hand.dimm_edge_width, dimm_regrip) if dimm_regrip >= 0.0 else ContactPoses.sample(style, width, driver_wrap)
		if style == &"cpu_pinch" and cpu_release >= 0.0:
			fit = ContactPoses.release_cpu(fit, cpu_release)
		elif pregrasp and style in [&"cpu_pinch", &"driver_handle"]:
			fit = ContactPoses.open_pinch(fit)
		elif pregrasp and not fit.is_empty():
			fit = fit.duplicate(true)
			var reaching_for_psu := style == &"psu_cradle"
			if reaching_for_psu:
				# Leave room in front of the palm while the relaxed fingers unfold.
				fit.wrist += Vector3(0, 32, 3)
			for digit in FINGERS.size():
				if reaching_for_psu:
					if digit != 4:
						# The index leads the reach. The shorter ulnar fingers remain cupped.
						fit.curl[digit] = Vector3(-5, 3, 2).lerp(CURL[Gesture.OPEN][digit], 0.35 + 0.10 * digit)
				elif style not in [&"precision_pinch", &"board_pinch"] or digit in [0, 4]:
					fit.curl[digit] = (fit.curl[digit] as Vector3).lerp(CURL[Gesture.OPEN][digit], 0.70)
	if new_gesture:
		if first_frame and not fit.is_empty() and not pregrasp:
			_set_gesture(Gesture.OPEN, {}, true)
		elif not first_frame:
			# A contact frame can change orientation on pickup or release. Keep
			# the outgoing wrist in world space before blending in the new frame.
			_model.global_transform = previous_wrist
		_set_gesture(next, fit, first_frame and (fit.is_empty() or pregrasp), electric_fit)
		_cpu_closing = style == &"cpu_pinch" and not pregrasp
		if first_frame and not fit.is_empty() and not pregrasp:
			_wrist_from = _wrist_to
			if hand.has("grip_approach"):
				# A grip frame can lie on its side above the bench. Approach along
				# world up while the open fingers close around the part.
				_wrist_from.origin += global_basis.inverse() * Vector3.UP * float(hand.grip_approach)
			else:
				_wrist_from.origin += Vector3(0, 0.010, 0.012)
		_grip_style = style
		_thickness = width
	elif moving_fit:
		# Continuous contact phases update the target without restarting closure.
		_set_pose_target(next, fit, electric_fit)
	var interpolate := _blend < 1.0 or moving_fit
	if interpolate or _limited:
		var duration := FREE_POSE_TIME if style == &"" and next in [Gesture.OPEN, Gesture.GRIP] else CONTACT_TIME
		_blend = minf(_blend + delta / duration, 1.0)
		for digit in FINGERS.size():
			var window: Vector2 = CPU_CLOSURE[digit] if _cpu_closing else (_thumb_window if digit == 4 else WHOLE_BLEND)
			var weight := smoothstep(window.x, window.y, _blend)
			for knuckle in 3:
				var i := digit * 3 + knuckle
				_joints[i].quaternion = _from[i].slerp(_to[i], weight)
		_model.transform = _wrist_from.interpolate_with(_wrist_to, smoothstep(0.0, 1.0, _blend))
	var was_limited := _limited
	_limited = false
	if collision != null:
		_limit_display(collision, held_item, hand, delta, tracked, was_limited)
	else:
		_safe_pose = false
	if interpolate or moving_fit or _limited or was_limited:
		_apply_skin()


func _limit_display(collision: Collision, held_item: Node3D, hand: Dictionary, delta: float, tracked: bool, was_limited: bool) -> void:
	var pads := PINCH_PADS if hand.pinch else (1 if hand.press else 0)
	var touching: bool = pads != 0 or hand.get("brace", false) or hand.grip
	_clearance.setup_query(collision, held_item)
	var blocked := _clearance.sample(pads)
	if blocked != 0:
		_tuck_free_digits(blocked, pads)
		blocked = _clearance.sample(pads)
		if blocked != 0 and touching:
			blocked = _turn_around_contact(pads)
		_limited = true
	var desired := _model.global_transform
	if blocked == 0 and tracked and was_limited and _safe_pose and not touching:
		var distance := _safe_wrist.origin.distance_to(desired.origin)
		var rotation := _safe_wrist.basis.get_rotation_quaternion().angle_to(desired.basis.get_rotation_quaternion())
		var duration := maxf(distance / MAX_WRIST_RECOVERY_SPEED, rotation / 15.0)
		# Keep tracking the recovery until finger and wrist blending also finish.
		_limited = _limited or _blend < 1.0
		if duration > delta:
			_model.global_transform = _safe_wrist.interpolate_with(desired, delta / duration)
			blocked = _clearance.sample(pads)
			if blocked != 0 and desired.origin.y > _safe_wrist.origin.y:
				var rise := minf(MAX_WRIST_RECOVERY_SPEED * delta, desired.origin.y - _safe_wrist.origin.y)
				_model.global_transform = _safe_wrist.translated(Vector3.UP * rise)
				# Preserve the outgoing finger pose until the wrist clears the obstacle.
				for i in _joints.size():
					_joints[i].quaternion = _shown_angles[i]
				pads = _safe_pads
				blocked = _clearance.sample(pads)
			_limited = true
	if blocked != 0:
		if _safe_pose:
			# Carry the previous clear orientation along with the contact while it fits.
			# When it stops fitting, wait for the tracked hand or scripted withdrawal.
			var anchor := _contact_anchor(pads)
			_model.global_transform = _safe_wrist
			for i in _joints.size():
				_joints[i].quaternion = _shown_angles[i]
			if touching and pads == _safe_pads:
				_model.global_position += anchor - _safe_anchor
				if _clearance.sample(pads) == 0:
					_safe_wrist = _model.global_transform
					_safe_anchor = anchor
					return
			_model.global_transform = _safe_wrist
			if _clearance.sample(_safe_pads) == 0:
				return
		# A newly tracked hand or a moving obstacle may leave no clear fallback.
		_safe_pose = false
		_model.hide()
		return
	_safe_pose = true
	_safe_wrist = _model.global_transform
	_safe_anchor = _contact_anchor(pads)
	_safe_pads = pads
	for i in _joints.size():
		_shown_angles[i] = _joints[i].quaternion


func _tuck_free_digits(blocked: int, pads: int) -> void:
	for digit in 5:
		var bit := 1 << digit
		if not (blocked & bit) or (pads & bit):
			continue
		var base := _joints[digit * 3]
		var original := base.quaternion
		for degrees in [12.0, 25.0, -12.0, -25.0]:
			base.quaternion = original * Quaternion(Vector3.RIGHT, deg_to_rad(-degrees))
			if _clearance.sample(pads, bit) == 0:
				break
		if _clearance.sample(pads, bit) != 0:
			base.quaternion = original


func _contact_anchor(pads: int) -> Vector3:
	if pads == PINCH_PADS:
		return _index_tip.global_position.lerp(_thumb_tip.global_position, 0.5)
	if pads == 1:
		return _index_tip.global_position
	if _gesture == Gesture.BRACE:
		return _brace_reference.global_position
	return _grip_reference.global_position


func _turn_around_contact(pads: int) -> int:
	var original := _model.global_transform
	var pivot := _contact_anchor(pads)
	var axis := original.basis.x
	if pads == PINCH_PADS:
		axis = _index_tip.global_position.direction_to(_thumb_tip.global_position)
	if axis.is_zero_approx():
		return _clearance.sample(pads)
	for degrees in [8.0, -8.0, 18.0, -18.0, 30.0, -30.0, 45.0, -45.0]:
		var rotation := Basis(axis, deg_to_rad(degrees))
		_model.global_transform = Transform3D(rotation * original.basis, pivot + rotation * (original.origin - pivot))
		if _clearance.sample(pads) == 0:
			return 0
	_model.global_transform = original
	return _clearance.sample(pads)


func _apply_skin() -> void:
	# Apply proximal-to-distal so every bone follows its animated contact control.
	var inverse := _skeleton.global_transform.affine_inverse()
	for i in _joints.size():
		_skeleton.set_bone_global_pose(_bone_ids[i], inverse * _joints[i].global_transform * _control_to_bind[i])


func _set_gesture(next: Gesture, fit: Dictionary, instant: bool, electric_fit := {}) -> void:
	# The four fingers curl under the thumb, then the thumb rolls over them.
	# Lead with the thumb on release so those surfaces clear in the reverse order.
	if next == Gesture.GRIP and fit.is_empty():
		_thumb_window = Vector2(0.32, 1.0)
	elif _gesture == Gesture.GRIP and _grip_style == &"":
		_thumb_window = Vector2(0.0, 0.68)
	else:
		_thumb_window = WHOLE_BLEND
	_gesture = next
	_wrist_from = _model.transform
	for i in _joints.size():
		_from[i] = _joints[i].quaternion
	_set_pose_target(next, fit, electric_fit)
	for i in _joints.size():
		_joints[i].quaternion = _to[i] if instant else _from[i]
	_blend = 1.0 if instant else 0.0
	if instant:
		_model.transform = _wrist_to
		_apply_skin()


func _set_pose_target(next: Gesture, fit: Dictionary, electric_fit: Dictionary) -> void:
	var electric_weight: float = electric_fit.get("weight", 0.0)
	if electric_weight >= 1.0:
		_set_electric_target(electric_fit, 1.0)
		return
	for digit in FINGERS.size():
		var curl: Vector3 = CURL[next][digit] if fit.is_empty() else fit.curl[digit]
		if _bench_pinch:
			if digit > 0 and digit < 4:
				curl += BENCH_PINCH_TUCK
			elif _pregrasp:
				curl.x -= 7.0
		var spread := 0.0
		var roll := 0.0
		if not fit.is_empty():
			spread = fit.spread[digit]
			roll = fit.roll[digit]
		elif digit == 4:
			# The carrier ear takes pressure from the palm. Move the unloaded
			# thumb across the palm so it clears the rail and table edge.
			spread = THUMB_OPPOSITION[next] + (35.0 if _psu_ear else 0.0)
			roll = THUMB_ROLL[next]
		elif next == Gesture.OPEN or next == Gesture.PRESS:
			spread = REST_SPREAD[digit]
		elif next == Gesture.GRIP or next == Gesture.DRIVE:
			spread = FIST_ADDUCTION[digit]
		elif next == Gesture.BRACE:
			spread = BRACE_ADDUCTION[digit]
		for knuckle in 3:
			var i := digit * 3 + knuckle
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
		elif next == Gesture.DIMM_PRESS:
			# Place the index pulp on the top lip. The folded fingers remain above it.
			anchor = _index_tip.to_global(Vector3(0, -0.0055, 0.006))
		elif next == Gesture.GRIP or next == Gesture.DRIVE:
			anchor = _grip_reference.global_position
		var turn := Basis.IDENTITY
		if _bench_pinch:
			var up := BENCH_PINCH_UP * Vector3(-_side, 1, 1)
			turn = BENCH_PINCH_HANDOFF * Basis(Quaternion(up.normalized(), Vector3.UP))
		_wrist_to = Transform3D(turn, -(turn * _model.to_local(anchor)))
	else:
		var angles: Vector3 = (fit.rotation as Vector3) * (PI / 180.0)
		var turn := Basis(Vector3.UP, angles.y * _side) * Basis(Vector3.RIGHT, angles.x) * Basis(Vector3.BACK, angles.z * _side)
		var offset: Vector3 = (fit.wrist as Vector3) * Vector3(_side, 1, 1) * 0.001
		_wrist_to = Transform3D(turn, offset)
	if electric_weight > 0.0:
		_set_electric_target(electric_fit, electric_weight)


func _set_electric_target(fit: Dictionary, weight: float) -> void:
	for i in _joints.size():
		var target := ContactPoses.electric_driver_joint(i, _side > 0.0, fit.press, fit.thumb_reach)
		_to[i] = target if weight >= 1.0 else _to[i].slerp(target, weight)
	_wrist_to = fit.wrist if weight >= 1.0 else _wrist_to.interpolate_with(fit.wrist, weight)
