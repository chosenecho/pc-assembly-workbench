extends RefCounted

## Smooth 3D perspective orbit camera for desktop precision assembly.
## Controls workbench.fixed_camera directly so external camera checks stay valid.

const PRESET_NAMES: PackedStringArray = ["工作台全景", "机箱视角", "主板近景", "机箱后部"]

const MIN_PITCH := 0.10
const MAX_PITCH := 1.48
# At 44° FOV the closest view spans 53 mm vertically, enough to inspect an AM5 socket.
const MIN_DISTANCE := 0.065
const MAX_DISTANCE := 1.95
const DRAG_THRESHOLD := 5.0
const ORBIT_SENSITIVITY := 0.0065
const PAN_SPEED := 0.65
const KEY_YAW_SPEED := 1.75
const SMOOTH_RATE := 14.0
const BOUNDS_MIN := Vector3(-1.12, 0.85, -0.58)
const BOUNDS_MAX := Vector3(0.85, 1.25, 0.58)

var _workbench: Node3D
var _camera: Camera3D
var _viewport: Viewport
var _active := false

var _target := Vector3(-0.18, 0.90, 0.02)
var _goal_target := Vector3(-0.18, 0.90, 0.02)
var _yaw := 0.0
var _goal_yaw := 0.0
var _pitch := 0.94
var _goal_pitch := 0.94
var _distance := 1.42
var _goal_distance := 1.42
var _preset_index := 0

var _rmb_down := false
var _rmb_dragging := false
var _rmb_down_pos := Vector2.ZERO
var _mmb_down := false


func start(workbench: Node3D) -> void:
	_workbench = workbench
	_viewport = workbench.get_viewport()
	_camera = workbench.get_node_or_null("WorkbenchCamera") as Camera3D
	_active = _camera != null
	_rmb_down = false
	_rmb_dragging = false
	_mmb_down = false
	if not _active:
		return
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = 44.0
	_camera.near = 0.015
	_camera.far = 25.0
	_camera.v_offset = 0.0
	_camera.h_offset = 0.0
	_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_preset(0, true)


func release_pointer_buttons() -> void:
	_rmb_down = false
	_rmb_dragging = false
	_mmb_down = false


func stop() -> void:
	_active = false
	release_pointer_buttons()
	if is_instance_valid(_camera):
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.near = 0.035


func is_active() -> bool:
	return _active and is_instance_valid(_camera)


func is_close_view() -> bool:
	return _distance < 0.68


func is_dragging() -> bool:
	return _rmb_dragging or _mmb_down


func preset_index() -> int:
	return _preset_index


func set_preset(index: int, instant := false) -> void:
	_preset_index = clampi(index, 0, PRESET_NAMES.size() - 1)
	match _preset_index:
		0:
			# Frame both mats between the navigation bar and the work order.
			_goal_target = Vector3(-0.16, 0.90, 0.076)
			_goal_yaw = -0.065
			_goal_pitch = 0.94
			_goal_distance = 1.43
		1:
			# PC Case interior angle
			_goal_target = Vector3(0.29, 0.96, 0.01)
			_goal_yaw = -0.32
			_goal_pitch = 0.84
			_goal_distance = 0.78
		2:
			# Dynamic motherboard close-up (tracks bench tray vs installed in case)
			var board_pos := Vector3(0.275, 0.915, -0.038)
			if is_instance_valid(_workbench) and _workbench.source_nodes.has(&"board"):
				if _workbench.installed.has(&"board"):
					board_pos = (_workbench.slot_nodes[&"board"].model as Node3D).global_position + Vector3(0, 0.015, 0)
					_goal_yaw = -0.16
				else:
					board_pos = (_workbench.source_nodes[&"board"].model as Node3D).global_position + Vector3(0, 0.015, 0)
					_goal_yaw = 0.0
			_goal_target = board_pos
			_goal_pitch = 1.10
			_goal_distance = 0.44
		3:
			# Case rear panel (PSU & rear fan mounting screws)
			_goal_target = Vector3(0.14, 0.97, 0.02)
			_goal_yaw = -PI * 0.5
			_goal_pitch = 0.22
			_goal_distance = 0.46
	if instant:
		snap_to_goal()
	else:
		_sync_camera()


func focus_point(point: Vector3, desired_distance := -1.0) -> void:
	_goal_target = point.clamp(BOUNDS_MIN, BOUNDS_MAX)
	if desired_distance > 0.0:
		_goal_distance = clampf(desired_distance, MIN_DISTANCE, MAX_DISTANCE)
	else:
		_goal_distance = clampf(minf(_goal_distance, 0.42), 0.22, 0.55)
	_preset_index = -1


func snap_to_goal() -> void:
	_target = _goal_target
	_yaw = _goal_yaw
	_pitch = _goal_pitch
	_distance = _goal_distance
	_sync_camera()


## Returns:
##  "consumed" if camera handled the event
##  "right_click" if a short right-click (without drag) was released
##  "" if the event should be handled by desktop interaction
func handle_input(event: InputEvent) -> String:
	if not is_active():
		return ""
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					_rmb_down = true
					_rmb_dragging = false
					_rmb_down_pos = mb.position
					return "consumed"
				var was_drag := _rmb_dragging
				_rmb_down = false
				_rmb_dragging = false
				return "consumed" if was_drag else "right_click"
			MOUSE_BUTTON_MIDDLE:
				_mmb_down = mb.pressed
				return "consumed"
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					var factor := 0.93 if mb.shift_pressed else 0.86
					_goal_distance = clampf(_goal_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
					return "consumed"
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var factor := 1.075 if mb.shift_pressed else 1.16
					_goal_distance = clampf(_goal_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
					return "consumed"
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _rmb_down:
			if not _rmb_dragging and mm.position.distance_to(_rmb_down_pos) >= DRAG_THRESHOLD:
				_rmb_dragging = true
			if _rmb_dragging:
				var sens := ORBIT_SENSITIVITY * _look_scale()
				_goal_yaw -= mm.relative.x * sens
				_goal_pitch = clampf(_goal_pitch + mm.relative.y * sens, MIN_PITCH, MAX_PITCH)
				_preset_index = -1
				return "consumed"
		if _mmb_down:
			_pan_screen(mm.relative)
			_preset_index = -1
			return "consumed"
	return ""


func step(delta: float) -> void:
	if not is_active():
		return
	var move_x := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var move_z := float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if absf(move_x) > 0.0 or absf(move_z) > 0.0:
		var speed := PAN_SPEED * maxf(0.32, _distance)
		if Input.is_physical_key_pressed(KEY_SHIFT):
			speed *= 1.8
		elif Input.is_physical_key_pressed(KEY_ALT):
			speed *= 0.35
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
		var pan := (right * move_x + back * move_z).normalized() * speed * delta
		_goal_target = (_goal_target + pan).clamp(BOUNDS_MIN, BOUNDS_MAX)
		_preset_index = -1

	var yaw_dir := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if absf(yaw_dir) > 0.0:
		_goal_yaw += yaw_dir * KEY_YAW_SPEED * delta
		_preset_index = -1

	var alpha := clampf(1.0 - exp(-SMOOTH_RATE * delta), 0.0, 1.0)
	_target = _target.lerp(_goal_target, alpha)
	_yaw = lerpf(_yaw, _goal_yaw, alpha)
	_pitch = lerpf(_pitch, _goal_pitch, alpha)
	_distance = lerpf(_distance, _goal_distance, alpha)
	_sync_camera()


func _pan_screen(relative: Vector2) -> void:
	var scale := _distance * 0.0014
	var right := _camera.global_basis.x
	var forward_flat := (-_camera.global_basis.z).slide(Vector3.UP)
	if forward_flat.length_squared() < 0.001:
		forward_flat = Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	else:
		forward_flat = forward_flat.normalized()
	var delta_world := (-right * relative.x + forward_flat * relative.y) * scale
	_goal_target = (_goal_target + delta_world).clamp(BOUNDS_MIN, BOUNDS_MAX)


func _look_scale() -> float:
	if is_instance_valid(_workbench) and _workbench.get("look_multiplier") != null:
		return clampf(float(_workbench.look_multiplier) / 0.65, 0.4, 2.0)
	return 1.0


func _sync_camera() -> void:
	if not is_instance_valid(_camera):
		return
	_camera.near = minf(0.015, _distance * 0.07)
	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _distance
	_camera.global_position = _target + offset
	_camera.look_at(_target, Vector3.UP)
