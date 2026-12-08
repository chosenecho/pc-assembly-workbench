extends RefCounted
## Free-moving anti-clipping 3D workbench camera for Desktop precision assembly.
## Controls workbench.fixed_camera directly so all external camera checks stay valid.
## Supports WASD horizontal flight, Q/E vertical height, RMB orbit/look, MMB pan,
## wheel macro zoom (down to 4.5 cm for JFP1/AM5 pins), 1-4 posture-aware presets,
## and 3D sphere-sweep anti-clipping against bench, chassis, and hardware geometry.

const Collision := preload("res://assembly/precision_collision.gd")
const PCMachine := preload("res://core/pc_machine.gd")

const PRESET_NAMES: PackedStringArray = ["工作台全景", "机箱视角", "主板近景", "机箱后部"]

const MIN_PITCH := -0.25
const MAX_PITCH := 1.48
# At 44 deg FOV, 4.5 cm macro zoom clearly resolves 2.54 mm JFP1 front-panel pins.
const MIN_DISTANCE := 0.045
const MAX_DISTANCE := 2.05
const DRAG_THRESHOLD := 4.0
const ORBIT_SENSITIVITY := 0.0055
const PAN_SPEED := 0.65
const VERTICAL_SPEED := 0.48
const SMOOTH_RATE := 18.0
const BOUNDS_MIN := Vector3(-1.45, 0.06, -0.95)
const BOUNDS_MAX := Vector3(1.15, 1.72, 0.95)
const ROOM_MIN := Vector3(-2.30, 0.12, -2.30)
const ROOM_MAX := Vector3(2.30, 2.35, 2.30)
const TABLE_RECT := Rect2(Vector2(-1.08, -0.405), Vector2(1.90, 0.81))
const TABLE_MIN_Y := 0.896
const CAMERA_RADIUS := 0.032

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
var _rmb_pan := false
var _rmb_down_pos := Vector2.ZERO
var _mmb_down := false
var _cursor_captured := false
var _cursor_lock_pos := Vector2.ZERO

var collision_enabled := true
var last_clipped := false
var _sphere := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _last_safe_pos := Vector3(-0.16, 1.95, 0.92)
var _shake_trauma: float = 0.0
var _shake_time: float = 0.0


func add_shake(intensity: float) -> void:
	_shake_trauma = clampf(_shake_trauma + clampf(intensity, 0.0, 1.0), 0.0, 1.0)


func _init() -> void:
	_sphere.radius = CAMERA_RADIUS
	_query.shape = _sphere
	_query.collision_mask = Collision.LAYER


func start(workbench: Node3D) -> void:
	_workbench = workbench
	_viewport = workbench.get_viewport()
	_camera = workbench.get_node_or_null("WorkbenchCamera") as Camera3D
	_active = _camera != null
	_rmb_down = false
	_rmb_dragging = false
	_rmb_pan = false
	_mmb_down = false
	_cursor_captured = false
	if not _active:
		return
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = 44.0
	_camera.near = 0.012
	_camera.far = 25.0
	_camera.v_offset = 0.0
	_camera.h_offset = 0.0
	# Camera is driven per-input/frame; disable physics interpolation so mouse unproject & look have zero lag.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_preset(0, true)


func _can_capture_mouse() -> bool:
	return DisplayServer.get_name() != "headless" and is_instance_valid(_viewport)


func _begin_cursor_capture(at_pos: Vector2) -> void:
	if _cursor_captured:
		return
	_cursor_lock_pos = at_pos
	_cursor_captured = true
	if _can_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end_cursor_capture() -> void:
	if not _cursor_captured:
		return
	_cursor_captured = false
	if _can_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_viewport.warp_mouse(_cursor_lock_pos)


func release_pointer_buttons() -> void:
	_rmb_down = false
	_rmb_dragging = false
	_rmb_pan = false
	_mmb_down = false
	_end_cursor_capture()


func is_active() -> bool:
	return _active and is_instance_valid(_camera)


func is_close_view() -> bool:
	return _distance < 0.68


func is_dragging() -> bool:
	return _rmb_down or _rmb_dragging or _mmb_down


func preset_index() -> int:
	return _preset_index


func target_position() -> Vector3:
	return _target


func set_preset(index: int, instant := false) -> void:
	_preset_index = clampi(index, 0, PRESET_NAMES.size() - 1)
	var posture: int = int(_workbench.get("chassis_posture")) if is_instance_valid(_workbench) and _workbench.get("chassis_posture") != null else PCMachine.ChassisPosture.FLAT_BOARD
	match _preset_index:
		0:
			# Frame both mats between the navigation bar and the work order.
			_goal_target = Vector3(-0.16, 0.90, 0.076)
			_goal_yaw = -0.065
			_goal_pitch = 0.94
			_goal_distance = 1.43
		1:
			# PC Case angle (adapts cleanly to FLAT_BOARD / FLAT_BACK / UPRIGHT)
			if posture == PCMachine.ChassisPosture.UPRIGHT:
				_goal_target = Vector3(0.34, 1.10, 0.0)
				_goal_yaw = -0.18
				_goal_pitch = 0.24
				_goal_distance = 0.86
			elif posture == PCMachine.ChassisPosture.FLAT_BACK:
				_goal_target = Vector3(0.32, 1.02, 0.0)
				_goal_yaw = -0.22
				_goal_pitch = 1.02
				_goal_distance = 0.78
			else:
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
			# Case rear panel (PSU, rear fan screws, and upright rear I/O)
			if posture == PCMachine.ChassisPosture.UPRIGHT:
				_goal_target = Vector3(0.11, 1.08, 0.0)
				_goal_yaw = -PI * 0.5
				_goal_pitch = 0.14
				_goal_distance = 0.56
			else:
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


func focus_monitor(center: Vector3) -> void:
	focus_point(center, 0.70)
	_goal_yaw = 0.0
	_goal_pitch = deg_to_rad(12.0)


func snap_to_goal() -> void:
	_target = _goal_target
	_yaw = _goal_yaw
	_pitch = _goal_pitch
	_distance = _goal_distance
	_sync_camera()
	if is_instance_valid(_camera):
		_camera.reset_physics_interpolation()


## Directly test or move the free camera toward a desired look-at pose (used by scripts & tests).
func set_free_pose(target: Vector3, yaw: float, pitch: float, distance: float, instant := true) -> void:
	_goal_target = target.clamp(BOUNDS_MIN, BOUNDS_MAX)
	_goal_yaw = yaw
	_goal_pitch = clampf(pitch, MIN_PITCH, MAX_PITCH)
	_goal_distance = clampf(distance, MIN_DISTANCE, MAX_DISTANCE)
	_preset_index = -1
	if instant:
		snap_to_goal()


## Returns:
##  "consumed" if camera handled the event
##  "" if the event should be handled by desktop interaction
## Standard 3D viewport controls:
##  - Hold RMB: capture & hide cursor for smooth infinite 360° orbit (Shift+RMB pans)
##  - Hold MMB: capture & hide cursor for smooth screen-plane pan
##  - Wheel: always zooms camera smoothly (Shift+Wheel for fine macro zoom)
func handle_input(event: InputEvent) -> String:
	if not is_active():
		return ""
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					_rmb_down = true
					_rmb_dragging = true
					_rmb_pan = mb.shift_pressed or Input.is_physical_key_pressed(KEY_SHIFT)
					_rmb_down_pos = mb.position
					_begin_cursor_capture(mb.position)
					return "consumed"
				_rmb_down = false
				_rmb_dragging = false
				_rmb_pan = false
				if not _mmb_down:
					_end_cursor_capture()
				return "consumed"
			MOUSE_BUTTON_MIDDLE:
				if mb.pressed:
					_mmb_down = true
					_begin_cursor_capture(mb.position)
				else:
					_mmb_down = false
					if not _rmb_down:
						_end_cursor_capture()
				return "consumed"
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					var factor := 0.93 if mb.shift_pressed else 0.85
					_goal_distance = clampf(_goal_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
					return "consumed"
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var factor := 1.075 if mb.shift_pressed else 1.17
					_goal_distance = clampf(_goal_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
					return "consumed"
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _rmb_down:
			if _rmb_pan or mm.shift_pressed:
				_pan_screen(mm.relative)
			else:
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
	var speed_mult := 1.0
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed_mult = 1.85
	elif Input.is_physical_key_pressed(KEY_ALT):
		speed_mult = 0.30

	var move_x := float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var move_z := float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if absf(move_x) > 0.0 or absf(move_z) > 0.0:
		var speed := PAN_SPEED * maxf(0.28, _distance) * speed_mult
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var back := Vector3(sin(_yaw), 0.0, cos(_yaw))
		var pan := (right * move_x + back * move_z).normalized() * speed * delta
		_goal_target = (_goal_target + pan).clamp(BOUNDS_MIN, BOUNDS_MAX)
		_preset_index = -1

	# Q/E freely lower/raise the camera focus vertically (for inspecting JFP1, PSU shroud, rear I/O)
	var move_y := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if absf(move_y) > 0.0:
		var v_speed := VERTICAL_SPEED * maxf(0.35, minf(_distance, 1.1)) * speed_mult
		_goal_target.y = clampf(_goal_target.y + move_y * v_speed * delta, BOUNDS_MIN.y, BOUNDS_MAX.y)
		_preset_index = -1

	var alpha := clampf(1.0 - exp(-SMOOTH_RATE * delta), 0.0, 1.0)
	_target = _target.lerp(_goal_target, alpha)
	_yaw = lerpf(_yaw, _goal_yaw, alpha)
	_pitch = lerpf(_pitch, _goal_pitch, alpha)
	_distance = lerpf(_distance, _goal_distance, alpha)
	if _shake_trauma > 0.001:
		_shake_time += delta * 46.0
		_shake_trauma = maxf(0.0, _shake_trauma - delta * 2.8)
	else:
		_shake_trauma = 0.0
	_sync_camera()


func _pan_screen(relative: Vector2) -> void:
	var scale := maxf(_distance, 0.14) * 0.0014
	var right := _camera.global_basis.x
	var up := _camera.global_basis.y
	var delta_world := (-right * relative.x + up * relative.y) * scale
	_goal_target = (_goal_target + delta_world).clamp(BOUNDS_MIN, BOUNDS_MAX)


func _look_scale() -> float:
	if is_instance_valid(_workbench) and _workbench.get("look_multiplier") != null:
		return clampf(float(_workbench.look_multiplier) / 0.65, 0.4, 2.0)
	return 1.0


func _clamp_to_bench(pos: Vector3) -> Vector3:
	var out := pos.clamp(ROOM_MIN, ROOM_MAX)
	if TABLE_RECT.has_point(Vector2(out.x, out.z)) and out.y < TABLE_MIN_Y:
		out.y = TABLE_MIN_Y
		last_clipped = true
	return out


func _resolve_anti_clip(desired: Vector3, focus: Vector3) -> Vector3:
	last_clipped = false
	var safe := _clamp_to_bench(desired)
	if not collision_enabled or not is_instance_valid(_workbench):
		return safe
	var world := _workbench.get_world_3d()
	if world == null:
		return safe
	var session = _workbench.get("precision")
	if is_instance_valid(session) and session.get("collision") != null:
		session.collision.sync()
	var space := world.direct_space_state
	if space == null:
		return safe

	# 1. Check if desired camera sphere directly overlaps solid geometry (chassis, cooler, table, walls).
	_query.transform = Transform3D(Basis.IDENTITY, safe)
	_query.motion = Vector3.ZERO
	var rest := space.get_rest_info(_query)
	if not rest.is_empty():
		last_clipped = true
		# Sweep from focus (or a safe lifted point above focus) toward desired so camera stops cleanly outside solid obstacles.
		var ray_start := _clamp_to_bench(focus)
		_query.transform = Transform3D(Basis.IDENTITY, ray_start)
		_query.motion = safe - ray_start
		if _query.motion.length_squared() > 0.00001:
			var cast := space.cast_motion(_query)
			if cast[0] < 1.0 and cast[0] > 0.02:
				safe = ray_start + _query.motion * maxf(0.0, cast[0] - 0.01)
			else:
				# Push out along the contact normal if focus itself was tight against hardware.
				var n: Vector3 = rest.get("normal", Vector3.UP)
				if n.length_squared() > 0.001:
					safe += n.normalized() * (CAMERA_RADIUS * 0.85)
		safe = _clamp_to_bench(safe)
		# Verify once more; if still penetrating, lift smoothly above the obstacle.
		_query.transform = Transform3D(Basis.IDENTITY, safe)
		_query.motion = Vector3.ZERO
		for _iter in 4:
			var r2 := space.get_rest_info(_query)
			if r2.is_empty():
				break
			var n2: Vector3 = r2.get("normal", Vector3.UP)
			var push := n2.normalized() if n2.length_squared() > 0.001 else Vector3.UP
			safe = _clamp_to_bench(safe + push * 0.012)
			_query.transform = Transform3D(Basis.IDENTITY, safe)
	return safe


func _sync_camera() -> void:
	if not is_instance_valid(_camera):
		return
	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _distance
	var desired := _target + offset
	var safe_pos := _resolve_anti_clip(desired, _target)
	_last_safe_pos = safe_pos
	var actual_dist := safe_pos.distance_to(_target)
	_camera.near = clampf(actual_dist * 0.06, 0.010, 0.015)
	if _shake_trauma > 0.001:
		var amp := _shake_trauma * _shake_trauma * 0.014
		var shake_vec := Vector3(sin(_shake_time * 1.3), cos(_shake_time * 1.9), sin(_shake_time * 2.3)) * amp
		_camera.global_position = safe_pos + shake_vec
	else:
		_camera.global_position = safe_pos
	if safe_pos.distance_squared_to(_target) > 0.000025:
		var up := Vector3.UP
		if absf((_target - safe_pos).normalized().dot(up)) > 0.995:
			up = Vector3.FORWARD
		_camera.look_at(_target, up)
