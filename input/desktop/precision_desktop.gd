extends Node3D

## Smart keyboard-and-mouse adapter for Precision VR assembly mode.
## Drives the real PrecisionSession hands via set_hand() while providing:
##  - 3D orbit workbench camera (RMB drag orbit, WASD/MMB pan, wheel zoom, 1-4 presets, F focus)
##  - Context-aware hover targeting & 3D highlight markers
##  - Automatic single/dual-hand choreography for every physical assembly step
##  - Hold LMB to align and run the electric driver; Shift selects the opposite direction

const WorkOrder := preload("res://workbench/work_order.gd")
const OrbitCamera := preload("res://input/desktop/precision_orbit_camera.gd")
const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const DimmOperation := preload("res://assembly/mounts/dimm_operation.gd")

const CONTROLS: String = "左键 拿起/安装/放螺丝 · T 电动螺丝刀 · 按住左键 拧紧 · Shift+左键 反转拆松 · X / Esc 放下\n右键拖拽 锁指针环视(Shift+右键/中键平移) · 滚轮 始终缩放(Shift精调) · WASD 移动 · Q/E 升降 · F 聚焦 · 1-4 视角\n6DoF微操：Ctrl+滚轮 调高/下压(Alt 0.25x) · 按住R+鼠标 锁指针三轴旋转(Shift 15°/R+滚轮滚转) · Ctrl+左键/C 手搬机箱"

const REST_BASIS := Basis(Vector3.RIGHT, -PI * 0.5)
const CPU_PRACTICE_START_HEIGHT := 0.070 # Carry above the raised load plate before descent.
const CPU_PRACTICE_MAX_HEIGHT := 0.15
const PARK_LEFT := Transform3D(REST_BASIS, Vector3(-1.35, 1.18, 0.52))
const PARK_RIGHT := Transform3D(REST_BASIS, Vector3(0.95, 1.18, 0.52))
const MAX_TARGET_MARKERS := 12
const MOUNT_RING_RADIUS := 16.0
const Glove := preload("res://assembly/hands/glove_visual.gd")
const REACH_TIME := 0.19
const WITHDRAW_TIME := 0.20
const CPU_RELEASE_TIME := 0.11
# A two-handed lift starts and finishes with both arms reaching in from the sides.
const PSU_REACH_TIME := 0.39
const PSU_SUPPORT_DELAY := 0.050
const PSU_CARRY_HEIGHT := 0.084
const PSU_RAIL_OVERLAP := 0.035

const DRIVER_NEUTRAL_ROLL := PI * 0.76
const DRIVER_APPROACH_CLEARANCE := 0.014
const DRIVER_RETREAT_CLEARANCE := 0.008
const DRIVER_ALIGN_TIME := 0.16
const DRIVER_APPROACH_TIME := 0.09
const DRIVER_RETREAT_TIME := 0.085

enum Btn { NONE = 0, PINCH = 1, GRIP = 2, PRESS = 4 }
enum DrivePhase { IDLE, ALIGN, APPROACH, WORK, RETREAT }


## Draw in viewport pixels so the slot and its label remain legible at bench scale.
class DimmSlotGuide extends Node2D:
	const BADGE_SIZE := Vector2(74, 24)
	var target: Dictionary = {}
	var hovered := false

	func _draw() -> void:
		if target.is_empty():
			return
		var start: Vector2 = target.slot_start
		var end: Vector2 = target.slot_end
		var badge: Rect2 = target.badge
		var ink := Color("172027")
		var accent := Color("5fe7ff") if hovered else Color("f5c767")
		if target.kind == &"blocked":
			accent = Color("c5c9c9")
		var foot := (start + end) * 0.5
		var edge := Vector2(clampf(foot.x, badge.position.x, badge.end.x), badge.get_center().y)
		draw_line(foot, edge, ink, 3.0, true)
		draw_line(foot, edge, accent, 1.0, true)
		draw_line(start, end, ink, 5.0, true)
		draw_line(start, end, accent, 2.5, true)
		for point: Vector2 in [start, end]:
			draw_circle(point, 3.0, ink, true, -1.0, true)
			draw_circle(point, 2.0, accent, true, -1.0, true)
		draw_rect(badge, ink)
		draw_rect(badge, accent, false, 1.5)
		draw_string(ThemeDB.fallback_font, badge.position + Vector2(0, 17), target.socket,
			HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, 15, accent)


## Draw a clear clickable 2D badge over chassis/board part destinations so
## targets inside the case remain obvious and easy to click from any angle.
class PartDestGuide extends Node2D:
	var target: Dictionary = {}
	var hovered := false

	func _draw() -> void:
		if target.is_empty() or not target.has("badge") or not target.has("badge_anchor"):
			return
		var anchor: Vector2 = target.badge_anchor
		var badge: Rect2 = target.badge
		var ink := Color("172027")
		var accent := Color("5fe7ff") if hovered else Color("f5c767")
		if target.get("kind") == &"blocked":
			accent = Color("e88b68")
		var edge := Vector2(clampf(anchor.x, badge.position.x, badge.end.x), badge.get_center().y)
		draw_line(anchor, edge, ink, 3.0, true)
		draw_line(anchor, edge, accent, 1.5, true)
		draw_circle(anchor, 5.5, ink, true, -1.0, true)
		draw_circle(anchor, 3.5, accent, true, -1.0, true)
		draw_rect(badge, ink)
		draw_rect(badge, accent, false, 1.5)
		draw_string(ThemeDB.fallback_font, badge.position + Vector2(0, 17), str(target.get("badge_label", "")),
			HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, 14, accent)


class Hand:
	var palm := Transform3D(REST_BASIS, Vector3.ZERO)
	var pinch := false
	var grip := false
	var press := false
	var active := true
	var reach: Dictionary = {}
	var last_contact: Dictionary = {}
	var withdrawal := 0.0
	var cpu_release := 0.0
	var bench_pinch := false
	var bench_yaw := 0.0
	var bench_support := false

	func set_buttons(mask: int) -> void:
		pinch = bool(mask & Btn.PINCH)
		grip = bool(mask & Btn.GRIP)
		press = bool(mask & Btn.PRESS)

	func buttons_mask() -> int:
		return (Btn.PINCH if pinch else 0) | (Btn.GRIP if grip else 0) | (Btn.PRESS if press else 0)


var orbit := OrbitCamera.new()
## Desktop mode keeps 3D virtual hands enabled by default for strong physical immersion.
var show_virtual_gloves := true
var _session: Node3D
var _workbench: Node3D
var _viewport: Viewport
var _hands: Array[Hand] = []
var _pointer := Vector2.ZERO
var _lmb_down := false
var _cable_palm_basis := REST_BASIS
var _hover: Dictionary = {}
var _hotspots: Array[Dictionary] = []

# P1 6DoF Hybrid Intuitive Grab State (Ctrl+wheel height/press + R+mouse captured 3-axis rotate + Alt 0.25x micro)
var grab_height_offset := 0.0
var grab_press_force_n := 0.0
var grab_rot_basis := Basis.IDENTITY
var _grab_base_basis := Basis.IDENTITY
var _grab_base_part_id: StringName = &""
var rotate_mode_active := false
var _rot_snap_accum := Vector3.ZERO
var _rot_cursor_captured := false
var _rot_cursor_lock_pos := Vector2.ZERO
var _chassis_lift_y := 1.12

# Sequenced multi-frame hand choreography queue
var _queue: Array[Dictionary] = []
var _active_step: Dictionary = {}
var _pickup_id := &""
var _install_after_pickup := false
var _step_start_left := Transform3D.IDENTITY
var _step_start_right := Transform3D.IDENTITY
var _step_elapsed := 0.0
var _step_held := 0

# The current click owns the target and the direction until released or canceled.
var _drive_target: Dictionary = {}
var _drive_reverse := false
var _drive_phase := DrivePhase.IDLE
var _drive_elapsed := 0.0
var _drive_start_pose := Transform3D.IDENTITY
var _drive_route: Array[Transform3D] = []
var _drive_retreat_distance := 0.0
var _driver_wrap := -1.0

# Precision backpack (stores multiple screws & small fasteners on player)
var _bag_board_screws: Array[BoardScrew] = []
var _bag_cooler_pieces: Array = []

# Visual 3D markers
var _markers_root: Node3D
var _hover_marker: Node3D
var _hover_ring_mat: StandardMaterial3D
var _target_markers: Array[Node3D] = []
var _dimm_slot_guide: DimmSlotGuide
var _part_dest_guide: PartDestGuide
var _pulse_time := 0.0


func start(session: Node3D, workbench: Node3D) -> void:
	_session = session
	_workbench = workbench
	_viewport = workbench.get_viewport()
	_hands = [Hand.new(), Hand.new()]
	_hands[0].palm = PARK_LEFT
	_hands[1].palm = PARK_RIGHT
	_clear_actions()
	orbit.start(workbench)
	var screen := _viewport.get_visible_rect()
	_pointer = _viewport.get_mouse_position().clamp(screen.position, screen.end)
	_ensure_markers()
	_markers_root.visible = true
	_refresh_hover()


func _begin_rot_capture() -> void:
	if _rot_cursor_captured or orbit.is_dragging():
		return
	_rot_cursor_lock_pos = _pointer
	_rot_cursor_captured = true
	if DisplayServer.get_name() != "headless" and is_instance_valid(_viewport):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end_rot_capture() -> void:
	if not _rot_cursor_captured:
		return
	_rot_cursor_captured = false
	if not orbit.is_dragging() and DisplayServer.get_name() != "headless" and is_instance_valid(_viewport):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_viewport.warp_mouse(_rot_cursor_lock_pos)
		_pointer = _rot_cursor_lock_pos


func release_pointer_buttons() -> void:
	_install_after_pickup = false
	rotate_mode_active = false
	_rot_snap_accum = Vector3.ZERO
	_end_rot_capture()
	_stop_driving(true)
	if is_instance_valid(_dimm_slot_guide):
		_dimm_slot_guide.hide()
	if is_instance_valid(_part_dest_guide):
		_part_dest_guide.hide()
	if is_instance_valid(_session):
		_session.dimm.interrupt()
	orbit.release_pointer_buttons()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_pointer_buttons()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_lmb_down = false


func _input(event: InputEvent) -> void:
	# A GUI control can consume releases before the workbench's _unhandled_input.
	if event is InputEventMouseButton and not event.pressed:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				_lmb_down = false
				_stop_driving()
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if orbit.is_dragging():
					orbit.handle_input(event)
	elif event is InputEventKey and not event.pressed and rotate_mode_active:
		var ke := event as InputEventKey
		var key: Key = ke.physical_keycode if ke.physical_keycode != KEY_NONE else ke.keycode
		if key == KEY_R:
			rotate_mode_active = false
			_rot_snap_accum = Vector3.ZERO
			_end_rot_capture()


func on_reset() -> void:
	_stop_driving(true)
	_clear_actions()
	_bag_board_screws.clear()
	_bag_cooler_pieces.clear()
	if _hands.size() == 2:
		_hands[0].palm = PARK_LEFT
		_hands[0].set_buttons(Btn.NONE)
		_hands[1].palm = PARK_RIGHT
		_hands[1].set_buttons(Btn.NONE)


func set_view_preset(index: int, instant := false) -> void:
	orbit.set_preset(index, instant)


func is_close_view() -> bool:
	return orbit.is_close_view()


func is_busy() -> bool:
	return not _active_step.is_empty() or not _queue.is_empty() or _session.dimm.busy()


func is_guiding_psu_into_chassis() -> bool:
	if _session.part_id != &"psu" or _session.pending_removal or not is_instance_valid(_session.item):
		return false
	var step := _active_step
	if step.is_empty() and not _queue.is_empty():
		step = _queue.front()
	return step.get("psu_chassis_guide", false)


func sample(delta: float = 1.0 / 60.0) -> void:
	if not is_instance_valid(_session) or not is_instance_valid(_workbench):
		return
	_pulse_time += delta
	orbit.step(delta)
	if is_instance_valid(_workbench) and _workbench.has_method(&"update_contact_detail"):
		_workbench.call(&"update_contact_detail")

	for hand in _hands:
		hand.reach = {}
		hand.cpu_release = 0.0
		hand.bench_pinch = false
		hand.bench_yaw = 0.0
		hand.bench_support = false
	_driver_wrap = -1.0
	var driver_enabled: bool = _workbench.reset_hold_elapsed < 0.0 and not _workbench.powered
	if not driver_enabled and not _drive_target.is_empty():
		_stop_driving(true)
	if _drive_phase == DrivePhase.RETREAT:
		_step_driver_retreat(delta)
	elif is_busy():
		if _pickup_id != &"" or _session.dimm.accepts_slot_click():
			_refresh_hover()
		_step_queue(delta)
		if _pickup_id != &"" and not is_busy():
			var install: bool = _install_after_pickup and _session.part_id == _pickup_id and WorkOrder.held_part_issue(_workbench, _pickup_id).is_empty()
			_pickup_id = &""
			_install_after_pickup = false
			if install:
				_queue_install_part()
	elif not _drive_target.is_empty():
		_step_driving(delta)
	else:
		_refresh_hover()
		_update_idle_or_carry(delta)

	_update_markers()
	for index in _hands.size():
		var hand := _hands[index]
		_session.call(&"set_hand", index, hand.palm, hand.pinch, hand.grip, hand.press, hand.active)
	var driving := not _drive_target.is_empty() and _drive_phase != DrivePhase.RETREAT
	var direction := int(_drive_reverse) if driving else -1
	_session.set_driver_input(1, direction, false, driver_enabled)


func driver_wrap_override() -> float:
	return _driver_wrap


func show_idle_hand() -> bool:
	if not show_virtual_gloves or not is_instance_valid(_workbench) or not is_instance_valid(_session):
		return false
	if not _workbench.is_physics_processing() or orbit.is_dragging():
		return false
	return _session.part_id == &"" and _session.cable_id == &"" and _session.tools.driver_hand < 0 and not _session.controls.paste_in_hand()


## Only the displayed glove follows this arc. Sampled palms and button edges
## still reach the precision session through set_hand on the same tick.
func part_hand_visual(index: int, input: Dictionary, on_part: bool, delta: float) -> Dictionary:
	if index >= _hands.size():
		return input
	var hand := _hands[index]
	if hand.bench_pinch or (on_part and _session.part_id == &"standoff"):
		var pose: Transform3D = input.pose
		pose.basis = Basis(Vector3.UP, hand.bench_yaw) * pose.basis
		return input.merged({"pose": pose, "bench_pinch": true, "pregrasp": not input.pinch}, true)
	if hand.bench_support:
		return input.merged({"bench_support": true, "pregrasp": not input.press}, true)
	if on_part:
		if input.get("brace", false):
			input = input.merged({"psu_ear": true}, true)
		if input.get("grip_style") == &"cpu_pinch" and hand.cpu_release > 0.0:
			input = input.duplicate()
			input.cpu_release = hand.cpu_release
		hand.last_contact = input if input.has("grip_style") or input.get("brace", false) else {}
		hand.withdrawal = 0.0
		return input
	if not hand.reach.is_empty():
		hand.last_contact = {}
		return input.merged(hand.reach, true)
	if hand.last_contact.is_empty():
		return input
	var style: StringName = hand.last_contact.get("grip_style", &"")
	var returning_psu := style == &"psu_cradle" and not hand.last_contact.has("grip_departure")
	var duration := PSU_REACH_TIME if returning_psu else WITHDRAW_TIME
	# A staged CPU release has already opened the pads at the support point.
	var open_time := 0.0
	if style == &"driver_handle" or (style == &"cpu_pinch" and not hand.last_contact.has("cpu_release")):
		open_time = Glove.CONTACT_TIME
	if not input.active or input.grip or input.pinch or input.press or hand.withdrawal >= duration + open_time:
		hand.last_contact = {}
		return input
	hand.withdrawal += delta
	var frame: Transform3D = hand.last_contact.pose
	var path := smoothstep(0.0, WITHDRAW_TIME, hand.withdrawal - open_time)
	var outward: Vector3 = hand.last_contact.get("grip_outward", frame.basis.z.slide(Vector3.UP))
	var departure: Vector3 = hand.last_contact.get("grip_departure", Vector3.UP * 0.084 + outward * 0.045)
	if returning_psu:
		departure = outward * 0.055 + Vector3.UP * 0.012
	if hand.last_contact.get("brace", false):
		departure = frame.basis.y * 0.082 + frame.basis.z.slide(Vector3.UP) * 0.05
	var lifted := departure * path
	if returning_psu:
		lifted += _psu_rest_offset(index) * smoothstep(0.09, duration, hand.withdrawal)
	var visual := hand.last_contact.duplicate()
	visual.pose = frame.translated(lifted)
	visual.pregrasp = true
	return visual


func _is_holding_6dof_object() -> bool:
	if is_instance_valid(_workbench) and is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		return true
	if is_instance_valid(_session):
		if _session.part_id != &"" or _session.cable_id != &"":
			return true
	return false


func reset_6dof_offsets() -> void:
	grab_height_offset = 0.0
	grab_press_force_n = 0.0
	grab_rot_basis = Basis.IDENTITY
	_grab_base_basis = Basis.IDENTITY
	_grab_base_part_id = &""
	rotate_mode_active = false
	_rot_snap_accum = Vector3.ZERO
	_end_rot_capture()


func _apply_6dof_rotation(yaw_rad: float, pitch_rad: float, roll_rad: float, snap_15: bool) -> void:
	var cam := _viewport.get_camera_3d() if is_instance_valid(_viewport) else null
	var up_axis := cam.global_basis.y if cam != null else Vector3.UP
	var right_axis := cam.global_basis.x if cam != null else Vector3.RIGHT
	var fwd_axis := -cam.global_basis.z if cam != null else Vector3.FORWARD
	var dy := yaw_rad
	var dp := pitch_rad
	var dr := roll_rad
	if snap_15:
		var step_rad := deg_to_rad(15.0)
		_rot_snap_accum += Vector3(dy, dp, dr)
		dy = floor(_rot_snap_accum.x / step_rad) * step_rad if _rot_snap_accum.x >= 0.0 else ceil(_rot_snap_accum.x / step_rad) * step_rad
		dp = floor(_rot_snap_accum.y / step_rad) * step_rad if _rot_snap_accum.y >= 0.0 else ceil(_rot_snap_accum.y / step_rad) * step_rad
		dr = floor(_rot_snap_accum.z / step_rad) * step_rad if _rot_snap_accum.z >= 0.0 else ceil(_rot_snap_accum.z / step_rad) * step_rad
		_rot_snap_accum -= Vector3(dy, dp, dr)
	if is_zero_approx(dy) and is_zero_approx(dp) and is_zero_approx(dr):
		return
	var delta_b := Basis.IDENTITY
	if not is_zero_approx(dy):
		delta_b = Basis(up_axis.normalized(), dy) * delta_b
	if not is_zero_approx(dp):
		delta_b = Basis(right_axis.normalized(), dp) * delta_b
	if not is_zero_approx(dr):
		delta_b = Basis(fwd_axis.normalized(), dr) * delta_b
	delta_b = delta_b.orthonormalized()
	if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		_workbench.physics_world.rotate_chassis_drag(delta_b)
	elif _session.cable_id != &"":
		_cable_palm_basis = (delta_b * _cable_palm_basis).orthonormalized()
	else:
		_rotate_held_part(delta_b)


func _rotate_held_part(delta_b: Basis) -> void:
	if _session.part_id != &"" and is_instance_valid(_session.item) and _grab_base_part_id != _session.part_id:
		_grab_base_part_id = _session.part_id
		_grab_base_basis = _session.item.global_basis.orthonormalized()
	grab_rot_basis = (delta_b * grab_rot_basis).orthonormalized()


func _manual_cpu_practice() -> bool:
	return _session.part_id == &"cpu" and _workbench.cpu_alignment_practice.active


func _try_ctrl_grab_chassis(screen_pos: Vector2) -> bool:
	if not is_instance_valid(_workbench) or not is_instance_valid(_workbench.physics_world):
		return false
	if _workbench.powered or _workbench.physics_world.chassis_grabbed:
		return false
	if is_busy() or not _held_summary().is_empty() or _session.dimm.desktop_active():
		return false
	var cam := _viewport.get_camera_3d()
	if cam == null:
		return false
	var ray_o := cam.project_ray_origin(screen_pos)
	var ray_d := cam.project_ray_normal(screen_pos)
	var hit: Dictionary = _workbench.physics_world.raycast_chassis_hit(ray_o, ray_d)
	if hit.is_empty():
		return false
	if _workbench.physics_world.begin_chassis_drag():
		reset_6dof_offsets()
		var p: Vector3 = _workbench.physics_world.chassis_body.global_position
		_chassis_lift_y = maxf(p.y + 0.14, 1.12)
		_workbench.physics_world.move_chassis_drag(Vector3(p.x, _chassis_lift_y, p.z), 0.0, true)
		_session.call(&"say", "已抓住机箱边框（滚轮缩放镜头 · Ctrl+滚轮控高 · R+鼠标三轴翻转/Shift锁15° · 左键/X/C松手）。")
		return true
	return false


func handle_input(event: InputEvent) -> bool:
	if not is_instance_valid(_session) or not is_instance_valid(_viewport):
		return false

	# Track R key for captured-cursor 3-axis object rotation mode while holding a part/chassis
	if event is InputEventKey:
		var rke := event as InputEventKey
		var rkey: Key = rke.physical_keycode if rke.physical_keycode != KEY_NONE else rke.keycode
		if rkey == KEY_R:
			if rke.pressed and _is_holding_6dof_object():
				if not rotate_mode_active:
					rotate_mode_active = true
					_rot_snap_accum = Vector3.ZERO
					_begin_rot_capture()
				return true
			if not rke.pressed and rotate_mode_active:
				rotate_mode_active = false
				_rot_snap_accum = Vector3.ZERO
				_end_rot_capture()
				return true

	# Standard 3D viewport ergonomics:
	# - Bare mouse wheel ALWAYS zooms camera (never hijacked!)
	# - Ctrl+Wheel adjusts held object vertical height / downward press force (Alt = 0.25x micro)
	# - R+Wheel rolls held object around camera forward axis (Shift = 15 deg snap)
	if event is InputEventMouseButton:
		var wmb := event as InputEventMouseButton
		if wmb.pressed and wmb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and _is_holding_6dof_object():
			var wants_roll := rotate_mode_active or Input.is_physical_key_pressed(KEY_R)
			var wants_height := wmb.ctrl_pressed or Input.is_physical_key_pressed(KEY_CTRL)
			if wants_roll or wants_height:
				var dir := 1.0 if wmb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				var micro := 0.25 if (wmb.alt_pressed or Input.is_physical_key_pressed(KEY_ALT)) else 1.0
				if wants_roll:
					var roll_deg := (15.0 if wmb.shift_pressed else 6.0 * micro) * dir
					_apply_6dof_rotation(0.0, 0.0, deg_to_rad(roll_deg), wmb.shift_pressed)
				elif is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
					_chassis_lift_y = clampf(_chassis_lift_y + dir * 0.022 * micro, 0.94, 1.54)
					var cur_t: Transform3D = _workbench.physics_world.get_chassis_drag_target()
					cur_t.origin.y = _chassis_lift_y
					_workbench.physics_world.set_chassis_drag_pose(cur_t)
				elif _manual_cpu_practice():
					# Clamp the input accumulator, not only the rendered height:
					# one reverse notch must respond even after overrunning a limit.
					grab_height_offset = clampf(grab_height_offset + dir * 0.014 * micro, -CPU_PRACTICE_START_HEIGHT, CPU_PRACTICE_MAX_HEIGHT - CPU_PRACTICE_START_HEIGHT)
				else:
					grab_height_offset = clampf(grab_height_offset + dir * 0.014 * micro, -0.14, 0.28)
					if dir < 0.0:
						grab_press_force_n = clampf(grab_press_force_n + 4.5 * micro, 0.0, 32.0)
					else:
						grab_press_force_n = maxf(0.0, grab_press_force_n - 6.0)
				return true

	var cam_result := orbit.handle_input(event)
	if cam_result == "consumed":
		if orbit.is_dragging():
			if rotate_mode_active:
				rotate_mode_active = false
				_rot_snap_accum = Vector3.ZERO
				_rot_cursor_captured = false
			if not _drive_target.is_empty():
				_stop_driving(true)
		return true

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _is_holding_6dof_object() and (rotate_mode_active or Input.is_physical_key_pressed(KEY_R)) and not orbit.is_dragging():
			var micro := 0.25 if (mm.alt_pressed or Input.is_physical_key_pressed(KEY_ALT)) else 1.0
			var snap_15 := mm.shift_pressed or Input.is_physical_key_pressed(KEY_SHIFT)
			var sens := 0.011 * micro
			_apply_6dof_rotation(mm.relative.x * sens, mm.relative.y * sens, 0.0, snap_15)
			return true
		_pointer = mm.position
		return true

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_pointer = mb.position
			var new_press := mb.pressed and not _lmb_down
			_lmb_down = mb.pressed
			if new_press and not orbit.is_dragging():
				if mb.ctrl_pressed and _try_ctrl_grab_chassis(mb.position):
					return true
				_handle_left_click(mb.shift_pressed)
			elif not mb.pressed:
				_stop_driving()
			return true
		return false

	if event is InputEventKey:
		var ke := event as InputEventKey
		var key: Key = ke.physical_keycode if ke.physical_keycode != KEY_NONE else ke.keycode
		if _manual_cpu_practice() and not is_busy() and key in [KEY_LEFT, KEY_RIGHT]:
			if ke.pressed and not ke.echo:
				_rotate_held_part(Basis(Vector3.UP, deg_to_rad(15.0 if key == KEY_RIGHT else -15.0)))
			return true
		if _session.dimm.desktop_active() and key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			if ke.pressed and not ke.echo:
				var angle := PI * 0.5 if key in [KEY_RIGHT, KEY_DOWN] else -PI * 0.5
				_session.dimm.turn_held(key in [KEY_LEFT, KEY_RIGHT], angle)
			return true
		if _session.cable_id != &"" and not is_busy() and key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			if ke.pressed:
				var camera := _viewport.get_camera_3d()
				var axis := camera.global_basis.y if key in [KEY_LEFT, KEY_RIGHT] else camera.global_basis.x
				var turn := deg_to_rad(8.0) if key in [KEY_RIGHT, KEY_DOWN] else deg_to_rad(-8.0)
				_cable_palm_basis = _cable_palm_basis.rotated(axis, turn).orthonormalized()
			return true
		if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed and key in [KEY_LEFT, KEY_RIGHT]:
			if ke.pressed:
				var yaw := deg_to_rad(15.0) if key == KEY_RIGHT else deg_to_rad(-15.0)
				_workbench.physics_world.move_chassis_drag(_workbench.physics_world.chassis_body.global_position, yaw)
			return true
		if ke.pressed and not ke.echo:
			match key:
				KEY_T:
					toggle_driver_hotkey()
					return true
				KEY_C:
					toggle_chassis_grab_hotkey()
					return true
				KEY_F:
					_focus_current()
					return true
				KEY_G:
					if ke.shift_pressed:
						return_all_from_bag()
					else:
						return_one_from_bag()
					return true
				KEY_X, KEY_ESCAPE:
					if _drive_target.is_empty():
						_handle_right_click()
					else:
						_stop_driving(true)
					return true
				KEY_1, KEY_2, KEY_3, KEY_4:
					set_view_preset(key - KEY_1)
					return true
		if key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			return true
	return false


func readout() -> String:
	if _workbench.is_assessment_active():
		var held := _held_summary()
		return "手持：%s" % held if not held.is_empty() else ""
	if _session.dimm.phase == DimmOperation.Phase.INSPECTING:
		return _session.dimm.readout()
	if _session.dimm.accepts_slot_click() and not _hotspots.is_empty() and _hotspots[0].has("socket"):
		return _hotspots[0].prompt
	if _session.dimm.busy():
		return _session.dimm.readout()
	if is_busy():
		var action_name: String = _active_step.get("label", "正在执行...")
		if not action_name.is_empty():
			return action_name
	if not _drive_target.is_empty():
		return _driver_readout()
	if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		var mod_tag := " [R 锁指针旋转]" if rotate_mode_active else (" [Alt 0.25x微操]" if Input.is_physical_key_pressed(KEY_ALT) else "")
		return "搬运整台机箱中%s · 滚轮缩放 · Ctrl+滚轮升降 · R+鼠标翻转(Shift 15°) · [左键/X/C] 放下" % mod_tag
	if not _hover.is_empty():
		return _hover.get("prompt", "")
	if _session.part_id != &"" or _session.cable_id != &"":
		if not _hotspots.is_empty() and _hotspots[0].kind == &"blocked":
			return _hotspots[0].prompt
	var held_desc := _held_summary()
	if not held_desc.is_empty():
		return "手持：%s · 移动到高亮位置左键安装 · [X / Esc] 放下" % held_desc
	return "把鼠标移到标记处，左键操作。"


# =============================================================================
# User Actions (Click / Cancel / Focus)
# =============================================================================

func _handle_left_click(shift_pressed: bool) -> void:
	if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		_workbench.physics_world.release_chassis_drag(Vector3(0.0, -0.10, 0.0))
		reset_6dof_offsets()
		_session.call(&"say", "已松手机箱，重力落回工作台。")
		return
	if (is_busy() and _pickup_id == &"" and not _session.dimm.accepts_slot_click()) or not _drive_target.is_empty():
		return
	_refresh_hover()
	if _hover.is_empty():
		return
	var kind: StringName = _hover.get("kind", &"")
	match kind:
		&"blocked":
			var msg: String = _hover.get("message", "")
			if not msg.is_empty():
				_session.call(&"say", msg)
		&"power":
			_queue_power()
		&"pick_driver":
			_queue_pick_driver()
		&"park_driver":
			_queue_release_all()
		&"pick_paste":
			_queue_pick_paste()
		&"apply_paste":
			_queue_apply_paste(int(_hover.site_index))
		&"pick_board_screw":
			_bag_board_screws_action(not shift_pressed)
		&"seat_board_screw":
			_queue_seat_board_screw(int(_hover.hole_index))
		&"seat_board_screw_from_bag":
			_queue_seat_board_screw_from_bag(int(_hover.hole_index))
		&"seat_board_screw_with_driver":
			_seat_board_screw_while_holding_driver(int(_hover.hole_index))
		&"drive_screw":
			_begin_driving(_hover, shift_pressed)
		&"am5_latch":
			_queue_am5_latch()
		&"dimm_clip":
			_queue_dimm_clip(_hover.part_id, _hover.clip, float(_hover.side), bool(_hover.get("closing", false)))
		&"pcie_clip":
			_queue_pcie_clip(bool(_hover.get("closing", false)))
		&"m2_lock":
			_queue_m2_lock()
		&"peel_m2_film":
			_queue_peel_m2_film(_hover.pose)
		&"pick_m2_cover":
			_queue_pick_m2_cover(_hover.pose, _hover.from_tray)
		&"park_m2_cover":
			_queue_park_m2_cover(_hover.pose)
		&"refit_m2_cover":
			_queue_refit_m2_cover(_hover.pose)
		&"pick_cooler_piece":
			_queue_pick_cooler_piece(_hover.piece)
		&"bag_cooler_pieces":
			_bag_cooler_pieces_action(_hover.piece, not shift_pressed)
		&"park_cooler_piece":
			_queue_park_cooler_piece(_hover.piece, int(_hover.slot))
		&"park_cooler_from_bag":
			_queue_park_cooler_from_bag(int(_hover.slot))
		&"place_cooler_piece":
			_queue_place_cooler_piece(_hover.piece, int(_hover.hole))
		&"place_cooler_from_bag":
			_queue_place_cooler_from_bag(_hover.piece_kind, int(_hover.hole))
		&"pick_part":
			_queue_pick_part(_hover.part_id)
		&"install_part":
			if _pickup_id != &"":
				_install_after_pickup = true
			else:
				_queue_install_part()
		&"pick_cable":
			_queue_pick_cable(_hover.cable_id)
		&"connect_cable":
			_queue_connect_cable(_hover.cable_id)
		&"disconnect_cable":
			_queue_disconnect_cable(_hover.cable_id)
		&"remove_gpu":
			_queue_remove_gpu()
		&"remove_mount":
			_queue_remove_mount(_hover.part_id)
		&"remove_dimm":
			_session.dimm.begin_pick(_hover.part_id, true)
		&"toggle_cooler_fan":
			_workbench.set_cooler_fan_removed(not _workbench.cooler_fan_removed)
		&"peel_cooler_guard":
			_workbench.peel_cooler_base_guard()
		&"toggle_gpu_covers":
			_workbench.set_gpu_covers_removed(not _workbench.gpu_covers_removed)
		&"toggle_psu_rocker":
			_workbench.physical_cables.toggle_psu_rocker()
		&"toggle_ac_cord":
			_workbench.physical_cables.toggle_ac_cord()
		&"toggle_dp_cable":
			_workbench.physical_cables.toggle_dp_cable(_hover.get("target", &"gpu_dp"))
		&"toggle_keyboard_cable":
			_workbench.physical_cables.toggle_keyboard_cable()
		&"toggle_direct_front_io":
			_workbench.physical_cables.toggle_front_io_cable(_hover.cable_id)
		&"toggle_psu_modular_end":
			_workbench.physical_cables.toggle_psu_modular_end(_hover.cable_id)
		&"cycle_cable_grommet":
			_workbench.physical_cables.cycle_cable_grommet(_hover.cable_id)


func _handle_right_click() -> void:
	if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		_workbench.physics_world.release_chassis_drag(Vector3(0.0, -0.10, 0.0))
		reset_6dof_offsets()
		_session.call(&"say", "已松手机箱，重力落回工作台。")
		return
	if _pickup_id != &"":
		_pickup_id = &""
		_install_after_pickup = false
		_queue_release_all()
		return
	if _session.dimm.desktop_active():
		_session.dimm.cancel()
		return
	if is_busy():
		return
	if not _held_summary().is_empty():
		_queue_release_all()


func _focus_current() -> void:
	_refresh_hover()
	if not _hover.is_empty():
		var dist: float = _hover.get("focus_dist", 0.36)
		orbit.focus_point(_hover.pos, dist)
		return
	if _workbench.is_assessment_active():
		return
	# If holding something with destination hotspots, focus the first destination
	for h in _hotspots:
		if h.get("is_destination", false):
			orbit.focus_point(h.pos, h.get("focus_dist", 0.42))
			return
	# Otherwise focus the motherboard
	orbit.set_preset(2)


func _clear_actions() -> void:
	for hand in _hands:
		hand.reach = {}
		hand.last_contact = {}
	_queue.clear()
	_active_step = {}
	_pickup_id = &""
	_install_after_pickup = false
	_drive_target = {}
	_drive_phase = DrivePhase.IDLE
	_hover = {}
	_hotspots.clear()
	if is_instance_valid(_dimm_slot_guide):
		_dimm_slot_guide.hide()
	if is_instance_valid(_part_dest_guide):
		_part_dest_guide.hide()


func _held_summary() -> String:
	if not is_instance_valid(_session):
		return ""
	if _session.part_id != &"":
		return _workbench.parts[_session.part_id].label
	if _session.cable_id != &"":
		return "%s线头" % _workbench.CONNECTIONS[_session.cable_id][0]
	if _session.tools.driver_hand >= 0:
		return "电动螺丝刀"
	if not _session.tools.held_screws.is_empty():
		var screw: BoardScrew = _session.tools.held_screws.values()[0]
		return "主板螺丝 #%02d" % screw.serial
	if _session.controls.paste_in_hand():
		return "硅脂针管 (NT-H1)"
	if _session.controls.m2_cover.is_held():
		return "M.2 散热盖"
	var cm: Node3D = _session.controls.cooler_mount
	for idx in 2:
		if cm.occupied(idx):
			return cm._holds[idx].piece.label
	return ""


# =============================================================================
# Hotspot Collection & Smart Hover Picking
# =============================================================================

func _refresh_hover() -> void:
	if is_instance_valid(_viewport) and _viewport.gui_get_hovered_control() != null:
		_hotspots = _collect_hotspots()
		_hover = {}
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		return
	_hotspots = _collect_hotspots()
	_hover = _pick_hotspot(_hotspots)
	var cursor := Input.CURSOR_POINTING_HAND if (not _hover.is_empty() and _hover.get("kind") != &"blocked") else Input.CURSOR_ARROW
	if orbit.is_dragging():
		cursor = Input.CURSOR_MOVE
	Input.set_default_cursor_shape(cursor)


func _collect_hotspots() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if not is_instance_valid(_session) or not is_instance_valid(_workbench):
		return list

	# Show the destination as soon as the player selects a part, including the reach.
	if _session.part_id != &"" or _pickup_id != &"":
		var id: StringName = _pickup_id if _pickup_id != &"" else _session.part_id
		var mount: Transform3D = _workbench.slot_nodes[id].model.global_transform
		var part: Dictionary = _workbench.parts[id]
		if DimmOperation.supports(id):
			if _session.dimm.accepts_slot_click():
				list.append(_dimm_slot_hotspot(id))
			return list
		var size: Vector3 = part.size
		var hit_r := clampf(maxf(size.x, maxf(size.y, size.z)) * 0.55, 0.028, 0.16)
		var hint := "[左键] 放入 %s（%s） · [F] 聚焦目标 · [X] 放下" % [part.label, part.socket]
		if id == &"cpu" and _workbench.cpu_alignment_practice.active:
			hint = "AM5 · [鼠标] 对中心 · [←/→] 转正 · [Ctrl+滚轮] 降低 · [X] 松手"
		var issue := WorkOrder.held_part_issue(_workbench, id)
		if not issue.is_empty():
			hint = "%s · %s · [F] 聚焦目标 · [X] 放下" % [part.label, issue]
		var entry := {
			"kind": &"install_part" if issue.is_empty() else &"blocked",
			"message": issue,
			"part_id": id,
			"model": _workbench.slot_nodes[id].model,
			"box_size": size,
			"pos": mount.origin,
			"normal": (mount.basis * (Profiles.part(id, size).axis as Vector3)).normalized(),
			"hit_radius": hit_r,
			"min_px": 56.0,
			"max_px": 160.0,
			"priority": 3,
			"is_destination": true,
			"focus_dist": clampf(hit_r * 4.5, 0.30, 0.72),
			"prompt": hint,
		}
		_attach_dest_badge(entry, str(part.socket))
		list.append(entry)
		return list

	# 2) Holding a cable
	if _session.cable_id != &"":
		var id: StringName = _session.cable_id
		var end_node: Node3D = _workbench.cable_ports[id].end
		var issue := WorkOrder.held_cable_issue(_workbench, id)
		var hint := "%s · 移动鼠标平移 · 方向键转动插头 · 左键安装" % _workbench.CONNECTIONS[id][0]
		if not issue.is_empty():
			hint = "%s · [X] 放回线头" % issue
		list.append({
			"kind": &"connect_cable" if issue.is_empty() else &"blocked",
			"message": issue,
			"cable_id": id,
			"pos": end_node.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.022,
			"min_px": 40.0,
			"max_px": 96.0,
			"priority": 4,
			"is_destination": issue.is_empty(),
			"focus_dist": 0.34,
			"prompt": hint,
		})
		return list

	# 3) Holding a motherboard screw
	if not _session.tools.held_screws.is_empty():
		if _workbench.installed.has(&"board"):
			for hole_index in _workbench.screw_targets.size():
				if _workbench.occupied_screw_holes.has(hole_index):
					continue
				var hole: Node3D = _workbench.screw_targets[hole_index]
				list.append({
					"kind": &"seat_board_screw",
					"hole_index": hole_index,
					"pos": hole.global_position,
					"normal": hole.global_basis.y.normalized(),
					"hit_radius": 0.014,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"is_destination": true,
					"focus_dist": 0.28,
					"prompt": "[左键] 放入主板螺丝孔 #%d · [X] 放回托盘" % (hole_index + 1),
				})
		return list

	# 4) Holding M.2 cover
	var m2: M2Cover = _session.controls.m2_cover
	if m2.is_held():
		var park: Dictionary
		var refit: Dictionary
		for target in m2.cover_targets():
			match target.action:
				&"park_m2_cover": park = target
				&"refit_m2_cover": refit = target
		list.append({
			"kind": park.action,
			"pose": park.pose,
			"pos": park.pose.origin,
			"normal": Vector3.UP,
			"hit_radius": 0.048,
			"min_px": 44.0,
			"max_px": 110.0,
			"priority": 3,
			"is_destination": refit.is_empty() or refit.blocker == M2Cover.Blocker.PEEL_FILM,
			"focus_dist": 0.34,
			"prompt": "[左键] 翻面停放到 M.2_1 托位 · [X] 取消",
		})
		if not refit.is_empty():
			var ready: bool = refit.available
			var blocker := "需先揭除蓝膜" if refit.blocker == M2Cover.Blocker.PEEL_FILM else "需先装好并锁紧 M.2 固态硬盘"
			var msg := "[左键] 装回 M.2 散热盖 · [X] 放回托位" if ready else "M.2_1 盖位（%s · [X] 放回托位）" % blocker
			list.append({
				"kind": refit.action if ready else &"blocked",
				"message": msg,
				"pose": refit.pose,
				"pos": refit.pose.origin,
				"normal": (refit.pose as Transform3D).basis.y.normalized(),
				"hit_radius": 0.048,
				"min_px": 44.0,
				"max_px": 110.0,
				"priority": 4 if ready else 2,
				"is_destination": ready,
				"focus_dist": 0.32,
				"prompt": msg,
			})
		return list

	# 5) Holding a cooler mount piece
	var cm: Node3D = _session.controls.cooler_mount
	for idx in 2:
		if cm.occupied(idx):
			var hold = cm._holds[idx]
			var piece = hold.piece
			if hold.previous_state != CoolerMount.State.TRAY:
				var count := 2 if cm._uses_grip(piece) else 4
				for slot in count:
					if _cooler_slot_open(cm, piece, slot):
						var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
						list.append({
							"kind": &"park_cooler_piece",
							"piece": piece,
							"slot": slot,
							"pos": target_pos,
							"normal": Vector3.UP,
							"hit_radius": 0.020 if cm._uses_grip(piece) else 0.014,
							"min_px": 34.0,
							"max_px": 74.0,
							"priority": 4,
							"is_destination": true,
							"focus_dist": 0.34,
							"prompt": "[左键] 将 %s 放入原件收纳槽 %d · [X] 取消" % [piece.label, slot + 1],
						})
			else:
				if piece.kind == CoolerMount.Kind.BRIDGE:
					var bp: Transform3D = cm._board_pose(piece)
					list.append({
						"kind": &"place_cooler_piece",
						"piece": piece,
						"hole": piece.index,
						"pos": bp.origin,
						"normal": bp.basis.y.normalized(),
						"hit_radius": 0.030,
						"min_px": 38.0,
						"max_px": 84.0,
						"priority": 4,
						"is_destination": true,
						"focus_dist": 0.28,
						"prompt": "[左键] 安装 %s 到隔柱上 · [X] 放回托盘" % piece.label,
					})
				else:
					for h in 4:
						if not cm._hole_free(piece.kind, h):
							continue
						var y_h: float = CoolerMount.KIT_HEAD_Y if piece.kind == CoolerMount.Kind.KIT_SCREW else 0.0
						var hpos: Vector3 = cm._board.to_global(cm._hole_position(h, y_h))
						list.append({
							"kind": &"place_cooler_piece",
							"piece": piece,
							"hole": h,
							"pos": hpos,
							"normal": cm._board.global_basis.y.normalized(),
							"hit_radius": 0.012,
							"min_px": 28.0,
							"max_px": 60.0,
							"priority": 4,
							"is_destination": true,
							"focus_dist": 0.26,
							"prompt": "[左键] 将 %s 放入孔位 %d · [X] 放回托盘" % [piece.label, h + 1],
						})
			return list

	# 6) Holding thermal paste syringe
	if _session.controls.paste_in_hand():
		if _session.controls.board_ready_for_paste():
			var cpu: Node3D = _workbench.slot_nodes[&"cpu"].model
			for i in _session.controls.PASTE_SITES.size():
				if _session.controls.filled_sites.has(i):
					continue
				var site_pos: Vector3 = cpu.to_global(_session.controls.PASTE_SITES[i] + Vector3.UP * 0.0038)
				var spot_name := "中央主点" if i == 0 else "边角点 %d" % i
				list.append({
					"kind": &"apply_paste",
					"site_index": i,
					"pos": site_pos,
					"normal": cpu.global_basis.y.normalized(),
					"hit_radius": 0.006,
					"min_px": 24.0,
					"max_px": 50.0,
					"priority": 5,
					"is_destination": true,
					"focus_dist": 0.22,
					"prompt": "[左键] 点涂硅脂 · %s（%d/5） · [X] 放下针管" % [spot_name, _session.controls.filled_sites.size()],
				})
		return list

	# 7) Holding the electric driver
	if _session.tools.driver_hand >= 0:
		if not _workbench.powered:
			_collect_screw_hotspots(list, true)
			# Allow continuous click-to-place loose motherboard screws directly while holding the driver!
			if _workbench.installed.has(&"board") and _has_available_board_screw():
				for hole_index in _workbench.screw_targets.size():
					if _workbench.occupied_screw_holes.has(hole_index):
						continue
					var hole: Node3D = _workbench.screw_targets[hole_index]
					list.append({
						"kind": &"seat_board_screw_with_driver",
						"hole_index": hole_index,
						"pos": hole.global_position,
						"normal": hole.global_basis.y.normalized(),
						"hit_radius": 0.010,
						"min_px": 18.0,
						"max_px": 38.0,
						"priority": 2,
						"is_destination": true,
						"focus_dist": 0.28,
						"prompt": "[左键] 放入主板螺丝 #%d · 再按住左键拧紧 · [T] 收起电批" % (hole_index + 1),
					})
		list.append({
			"kind": &"park_driver",
			"pos": _session.tools.driver_rest.origin,
			"normal": Vector3.UP,
			"hit_radius": 0.036,
			"min_px": 28.0,
			"max_px": 64.0,
			"priority": 1,
			"is_destination": false,
			"focus_dist": 0.45,
			"prompt": "[左键/T/X] 放回电动螺丝刀",
		})
		return list

	# 8) Empty-handed (Idle) -> Power button ALWAYS available
	var power_pos: Vector3 = _workbench.power_light.global_position + Vector3.RIGHT * 0.001
	list.append({
		"kind": &"power",
		"pos": power_pos,
		"normal": Vector3.RIGHT,
		"hit_radius": 0.022,
		"min_px": 32.0,
		"max_px": 72.0,
		"priority": 4,
		"focus_dist": 0.36,
		"prompt": "[左键] 关闭模拟整机" if _workbench.powered else "[左键] 按下开机键（运行模拟自检）",
	})
	if is_instance_valid(_workbench.physical_cables):
		_workbench.physical_cables.collect_desktop_hotspots(list)
	if _workbench.powered:
		return list

	# Tools on desk
	list.append({
		"kind": &"pick_driver",
		"pos": _session.tools.driver.global_position,
		"normal": Vector3.UP,
		"hit_radius": 0.042,
		"min_px": 36.0,
		"max_px": 86.0,
		"priority": 3,
		"focus_dist": 0.40,
		"prompt": "[左键] 拿起 电动螺丝刀",
	})
	list.append({
		"kind": &"pick_paste",
		"pos": _session.controls.paste_tool.global_position,
		"normal": Vector3.UP,
		"hit_radius": 0.032,
		"min_px": 32.0,
		"max_px": 76.0,
		"priority": 3,
		"focus_dist": 0.36,
		"prompt": "[左键] 拿起 硅脂针管 (NT-H1)",
	})

	# Board screw tray (pick next loose #6-32 screw)
	var loose_screw: BoardScrew = null
	var loose_count := 0
	for s: BoardScrew in _workbench.screw_instances:
		if s.definition_id == BoardScrew.DEFINITION_ID and s.state == BoardScrew.State.TRAY:
			loose_count += 1
			if loose_screw == null:
				loose_screw = s
	if loose_screw != null:
		var pile_node: Node3D = _workbench.screw_piles.get(BoardScrew.DEFINITION_ID)
		var pile_pos := pile_node.global_position if pile_node else loose_screw.global_position
		var tray_prompt := "[左键] 全部装入背包（主板螺丝 ×%d） · [Shift+左键] 单拿 1 颗" % loose_count if loose_count > 1 else "[左键] 装入背包（主板螺丝 ×1）"
		list.append({
			"kind": &"pick_board_screw",
			"screw": loose_screw,
			"pos": pile_pos,
			"normal": Vector3.UP,
			"hit_radius": 0.038,
			"min_px": 34.0,
			"max_px": 78.0,
			"priority": 3,
			"focus_dist": 0.36,
			"prompt": tray_prompt,
		})

	# Place motherboard screws directly from backpack into empty holes
	if _workbench.installed.has(&"board") and not _bag_board_screws.is_empty():
		var bag_n := _bag_board_screws.size()
		for hole_index in _workbench.screw_targets.size():
			if _workbench.occupied_screw_holes.has(hole_index):
				continue
			var hole: Node3D = _workbench.screw_targets[hole_index]
			list.append({
				"kind": &"seat_board_screw_from_bag",
				"hole_index": hole_index,
				"pos": hole.global_position,
				"normal": hole.global_basis.y.normalized(),
				"hit_radius": 0.014,
				"min_px": 30.0,
				"max_px": 64.0,
				"priority": 4,
				"is_destination": true,
				"focus_dist": 0.26,
				"prompt": "[左键] 从背包放入主板螺丝到孔位 #%d（背包余 %d 颗）" % [hole_index + 1, bag_n],
			})

	# Board controls (AM5 latch, dual DIMM clips, PCIe clip, M.2 lock, M.2 cover & liner)
	var board_ready: bool = _workbench.board_accepts_components()
	var board_idx := 1 if _workbench.installed.has(&"board") else 0
	if _workbench.installed.has(&"board") and not _workbench.installed.has(&"gpu"):
		var closing_pcie: bool = _session.pcie_clip_open
		list.append({
			"kind": &"pcie_clip",
			"closing": closing_pcie,
			"pos": _session.controls.gpu_latch_position(),
			"normal": Vector3.UP,
			"hit_radius": 0.018,
			"min_px": 32.0,
			"max_px": 68.0,
			"priority": 3 if closing_pcie else 4,
			"is_destination": not closing_pcie,
			"focus_dist": 0.28,
			"prompt": "[左键] 扣回 PCI_E1 显卡插槽卡扣" if closing_pcie else "[左键] 按下打开 PCI_E1 显卡插槽卡扣",
		})
	if board_ready:
		if not _workbench.installed.has(&"cooler"):
			if not _workbench.cpu_latch_open:
				list.append({
					"kind": &"am5_latch",
					"pos": _session.controls.lever_tip(),
					"normal": Vector3.UP,
					"hit_radius": 0.016,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 拨开并抬起 AM5 压杆",
				})
			elif _workbench.installed.has(&"cpu"):
				list.append({
					"kind": &"am5_latch",
					"pos": _session.controls.lever_tip(),
					"normal": Vector3.UP,
					"hit_radius": 0.016,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 压下并扣紧 AM5 压杆",
				})
		for id: StringName in _session.controls.clips:
			if not _session.dimm.clip_issue(id).is_empty():
				continue
			var pair: Array = _session.controls.clips[id][board_idx]
			for end_index in pair.size():
				var is_open: bool = _session.ram_clip_open(id, end_index)
				var clip: Node3D = pair[end_index]
				var side: float = float(clip.get_meta(&"side"))
				var tip_pos: Vector3 = _session.controls.clip_tip_position(id, board_idx, end_index)
				var end_name := "上端" if end_index == 0 else "下端"
				list.append({
					"kind": &"dimm_clip",
					"part_id": id,
					"clip": clip,
					"end_index": end_index,
					"side": side,
					"closing": is_open,
					"pos": tip_pos,
					"normal": Vector3.UP,
					"hit_radius": 0.015,
					"min_px": 24.0 if is_open else 28.0,
					"max_px": 50.0 if is_open else 60.0,
					"priority": 3 if is_open else 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 扣回 %s %s卡扣" % [_workbench.parts[id].socket, end_name] if is_open else "[左键] 掰开 %s %s卡扣" % [_workbench.parts[id].socket, end_name],
				})
		if _workbench.installed.has(&"ssd") and not _workbench.ssd_fastened:
			list.append({
				"kind": &"m2_lock",
				"pos": _session.controls.ssd_lock_grip(),
				"normal": Vector3.UP,
				"hit_radius": 0.016,
				"min_px": 30.0,
				"max_px": 64.0,
				"priority": 4,
				"focus_dist": 0.26,
				"prompt": "[左键] 自动压住尾端并旋紧 M.2 锁扣",
			})

	# M.2 cover & blue film tab
	var film_on_tray := false
	for target in m2.cover_targets():
		var pose: Transform3D = target.pose
		match target.action:
			&"peel_m2_film":
				film_on_tray = target.available
				var hint := "[左键] 捏住金色膜舌，揭除 M.2 蓝色离型膜"
				if target.blocker == M2Cover.Blocker.LOOSEN_SCREWS:
					hint = "先用电动螺丝刀松开 M.2 散热盖的两颗螺钉。"
				elif target.blocker == M2Cover.Blocker.PARK_COVER:
					hint = "取下 M.2 散热盖，翻面放入托位后即可揭膜。"
				list.append({
					"kind": target.action if film_on_tray else &"blocked",
					"message": hint,
					"pose": pose,
					"pos": pose.origin,
					"normal": Vector3.UP,
					"hit_radius": 0.015,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 5 if film_on_tray else 2,
					"focus_dist": 0.26,
					"prompt": hint,
				})
			&"lift_m2_cover", &"pick_m2_cover_from_tray":
				var from_tray: bool = target.action == &"pick_m2_cover_from_tray"
				var hint := "[左键] 取下 M.2 散热盖"
				if from_tray:
					hint = "[左键] 拿起 M.2 散热盖（建议先揭除蓝色离型膜）" if film_on_tray else "[左键] 拿起 M.2 散热盖"
				elif not target.available:
					hint = "先将两颗 M.2 散热盖螺钉完全松开。"
				list.append({
					"kind": &"pick_m2_cover" if target.available else &"blocked",
					"message": hint,
					"from_tray": from_tray,
					"pose": pose,
					"pos": pose.origin,
					"normal": Vector3.UP if from_tray else pose.basis.y.normalized(),
					"hit_radius": 0.032 if from_tray else 0.036,
					"min_px": 30.0 if from_tray else 34.0,
					"max_px": 70.0 if from_tray else 76.0,
					"priority": 3 if from_tray else 4,
					"focus_dist": 0.30,
					"prompt": hint,
				})

	# Cooler mount kit pieces (when board secured in case and cooler not yet installed)
	if _workbench.installed.has(&"board") and not _workbench.installed.has(&"cooler"):
		for piece in cm._pieces:
			if not cm._can_pick(piece):
				continue
			var small_baggable: bool = piece.kind in [CoolerMount.Kind.STOCK_SCREW, CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]
			if small_baggable:
				var avail := _count_pickable_cooler_kind(cm, piece.kind)
				var kind_title := _cooler_kind_name(piece.kind)
				var prompt_txt := "[左键] 全部装入背包（%s ×%d） · [Shift+左键] 单拿 1 件" % [kind_title, avail] if avail > 1 else "[左键] 装入背包（%s）" % piece.label
				list.append({
					"kind": &"bag_cooler_pieces",
					"piece": piece,
					"pos": piece.model.global_position,
					"normal": Vector3.UP,
					"hit_radius": 0.013,
					"min_px": 26.0,
					"max_px": 62.0,
					"priority": 4,
					"focus_dist": 0.28,
					"prompt": prompt_txt,
				})
			else:
				var verb := "取下" if piece.state != CoolerMount.State.TRAY else "拿起"
				list.append({
					"kind": &"pick_cooler_piece",
					"piece": piece,
					"pos": piece.model.global_position,
					"normal": Vector3.UP,
					"hit_radius": 0.022,
					"min_px": 26.0,
					"max_px": 62.0,
					"priority": 4,
					"focus_dist": 0.28,
					"prompt": "[左键] %s %s" % [verb, piece.label],
				})
		# Destinations for bagged cooler mount pieces
		var bagged_stock := _count_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
		if bagged_stock > 0:
			var sample_stock = _peek_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
			for slot in 4:
				if _cooler_slot_open(cm, sample_stock, slot):
					var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(CoolerMount.Kind.STOCK_SCREW, slot))
					list.append({
						"kind": &"park_cooler_from_bag",
						"slot": slot,
						"pos": target_pos,
						"normal": Vector3.UP,
						"hit_radius": 0.015,
						"min_px": 32.0,
						"max_px": 68.0,
						"priority": 4,
						"is_destination": true,
						"focus_dist": 0.32,
						"prompt": "[左键] 从背包收纳原厂螺钉到槽 %d（背包余 %d 颗）" % [slot + 1, bagged_stock],
					})
		for place_kind in [CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]:
			var bagged_n := _count_bag_cooler_kind(place_kind)
			if bagged_n <= 0:
				continue
			var kind_label := _cooler_kind_name(place_kind)
			for h in 4:
				if not cm._hole_free(place_kind, h):
					continue
				var y_h: float = CoolerMount.KIT_HEAD_Y if place_kind == CoolerMount.Kind.KIT_SCREW else 0.0
				var hpos: Vector3 = cm._board.to_global(cm._hole_position(h, y_h))
				list.append({
					"kind": &"place_cooler_from_bag",
					"piece_kind": place_kind,
					"hole": h,
					"pos": hpos,
					"normal": cm._board.global_basis.y.normalized(),
					"hit_radius": 0.013,
					"min_px": 28.0,
					"max_px": 60.0,
					"priority": 4,
					"is_destination": true,
					"focus_dist": 0.24,
					"prompt": "[左键] 从背包放入 %s 到孔位 %d（背包余 %d）" % [kind_label, h + 1, bagged_n],
				})

	# Uninstalled PC parts on workbench mat
	for id: StringName in _workbench.parts:
		if _workbench.installed.has(id):
			continue
		var visual: Node3D = _workbench.source_nodes[id].model
		if not visual.visible:
			continue
		var part: Dictionary = _workbench.parts[id]
		var spec := Profiles.part(id, part.size)
		var size: Vector3 = part.size
		var hit_r := clampf(maxf(size.x, maxf(size.y, size.z)) * 0.45, 0.020, 0.14)
		# Lower priority for bench motherboard so clips/latch/M.2 cover on it take precedence!
		var prio := 1 if id == &"board" else 2
		var issue: String = _workbench.cpu_alignment_practice.board_pickup_issue() if id == &"board" else ""
		list.append({
			"kind": &"pick_part" if issue.is_empty() else &"blocked",
			"message": issue,
			"part_id": id,
			"model": visual,
			"box_size": size,
			"pos": visual.global_position,
			"normal": Vector3.UP,
			"hit_radius": hit_r,
			"min_px": 32.0,
			"max_px": 110.0,
			"priority": prio,
			"focus_dist": clampf(hit_r * 4.5, 0.32, 0.72),
			"prompt": "[左键] 拿起 %s（%s）" % [part.label, "双手自动协同" if spec.dual else "单手"] if issue.is_empty() else issue,
		})

	for id: StringName in DimmOperation.IDS:
		if not _workbench.installed.has(id):
			continue
		var model: Node3D = _workbench.slot_nodes[id].model
		var issue: String = _session.dimm.removal_issue(id)
		list.append({
			"kind": &"remove_dimm", "part_id": id, "model": model,
			"box_size": _workbench.parts[id].size, "pos": model.global_position,
			"normal": Vector3.UP, "hit_radius": 0.04, "min_px": 32.0, "max_px": 110.0,
			"priority": 2, "focus_dist": 0.36,
			"prompt": "[左键] 拔出 %s" % _workbench.parts[id].label if issue.is_empty() else issue,
		})

	# Cables (start ports to connect, end ports to disconnect)
	for id: StringName in _workbench.cable_ports:
		var attached: bool = _workbench.connected.has(id)
		var port: Node3D = _workbench.cable_ports[id].end if attached else _workbench.cable_ports[id].start
		if not port.visible:
			continue
		var wire_name: String = _workbench.CONNECTIONS[id][0]
		list.append({
			"kind": &"disconnect_cable" if attached else &"pick_cable",
			"cable_id": id,
			"pos": port.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.018,
			"min_px": 30.0,
			"max_px": 68.0,
			"priority": 4,
			"focus_dist": 0.34,
			"prompt": "[左键] 拔出 %s" % wire_name if attached else "[左键] 拿起 %s 线头" % wire_name,
		})

	# Cooler base protective guard (peel off before mounting NH-D15S tower)
	if not _workbench.installed.has(&"cooler") and not _workbench.cooler_base_guard_removed and is_instance_valid(_workbench.cooler_base_guard_model):
		list.append({
			"kind": &"peel_cooler_guard",
			"model": _workbench.cooler_base_guard_model,
			"box_size": Vector3(0.050, 0.012, 0.065),
			"pos": _workbench.cooler_base_guard_model.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.024,
			"min_px": 22.0,
			"max_px": 56.0,
			"priority": 4,
			"focus_dist": 0.30,
			"prompt": "[左键] 撕除 NH-D15S 铜底保护膜（不撕除会导致 CPU 高温）",
		})

	# Removable rear GPU PCIe expansion slot covers
	if not _workbench.installed.has(&"gpu") and not _workbench.gpu_covers_removed and is_instance_valid(_workbench.chassis_node):
		var blanks := _workbench.chassis_node.get_node_or_null(^"GPUExpansionCovers") as Node3D
		if blanks != null and blanks.visible:
			list.append({
				"kind": &"toggle_gpu_covers",
				"model": blanks,
				"box_size": Vector3(0.016, 0.120, 0.042),
				"pos": blanks.global_position,
				"normal": Vector3.LEFT,
				"hit_radius": 0.024,
				"min_px": 24.0,
				"max_px": 60.0,
				"priority": 3,
				"focus_dist": 0.36,
				"prompt": "[左键] 拆下双槽 PCIe 显卡位挡板",
			})

	if is_instance_valid(_workbench.cooler_center_fan):
		var fan_node: Node3D = _workbench.cooler_center_fan
		var fan_removed: bool = _workbench.cooler_fan_removed
		var fan_issue: String = _workbench.cooler_fan_change_issue(not fan_removed)
		var fan_blocked := not fan_issue.is_empty()
		var fan_prompt := "[左键] 将 NF-A15 中置风扇扣入 NH-D15S 双塔中央" if fan_removed else "[左键] 取下 NF-A15 中置风扇（露出双塔中央弹簧螺丝）"
		list.append({
			"kind": &"blocked" if fan_blocked else &"toggle_cooler_fan",
			"model": fan_node,
			"box_size": Vector3(0.145, 0.145, 0.028),
			"pos": fan_node.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.036,
			"min_px": 34.0,
			"max_px": 92.0,
			"priority": 4 if (_workbench.installed.has(&"cooler") and (fan_removed or not _session.tools.secured(&"cooler"))) else 2,
			"is_destination": _workbench.installed.has(&"cooler") and ((not fan_removed and not _session.tools.secured(&"cooler")) or (fan_removed and _session.tools.secured(&"cooler"))),
			"focus_dist": 0.36,
			"message": fan_issue,
			"prompt": fan_issue if fan_blocked else fan_prompt,
		})

	for id: StringName in [&"fan", &"cooler"]:
		if not _workbench.installed.has(id):
			continue
		var model: Node3D = _workbench.slot_nodes[id].model
		var issue: String = _session.mount_removal_issue(id)
		list.append({
			"kind": &"remove_mount" if issue.is_empty() else &"blocked", "part_id": id,
			"box_size": _workbench.parts[id].size, "model": model, "pos": model.global_position,
			"normal": Vector3.UP, "hit_radius": 0.035, "min_px": 22.0, "max_px": 86.0,
			"priority": 3 if issue.is_empty() else 2, "focus_dist": 0.35, "message": issue,
			"prompt": "[左键] 取下%s" % _workbench.parts[id].label if issue.is_empty() else issue,
		})

	# GPU removal (when installed, cable unplugged, bracket screw loosened)
	if _workbench.installed.has(&"gpu") and not _workbench.connected.has(&"gpu") and _session.tools.mount_clear(&"gpu"):
		list.append({
			"kind": &"remove_gpu",
			"pos": _session.controls.gpu_latch_position(),
			"normal": Vector3.UP,
			"hit_radius": 0.032,
			"min_px": 36.0,
			"max_px": 84.0,
			"priority": 4,
			"focus_dist": 0.40,
			"prompt": "[左键] 拔出 显卡（自动按住 PCIe 锁扣并双手托起）",
		})

	# Informational screw hints when empty-handed (so player immediately knows to pick screwdriver)
	_collect_screw_hotspots(list, false)
	return list


func _collect_screw_hotspots(list: Array[Dictionary], with_driver: bool) -> void:
	# 1) Seated motherboard screws
	if _workbench.installed.has(&"board"):
		for hole_idx: int in _workbench.occupied_screw_holes:
			var screw: BoardScrew = _workbench.occupied_screw_holes[hole_idx]
			var entry: Fasteners.Fastener = _session.tools._board_entry(hole_idx, screw)
			var done := entry.complete()
			var name := "主板螺丝 #%02d" % screw.serial
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"fastener",
					"fastener": entry,
					"default_reverse": done,
					"need_action": not done,
					"name": name,
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.011,
					"min_px": 26.0,
					"max_px": 56.0,
					"priority": 4 if not done else 2,
					"is_destination": not done,
					"focus_dist": 0.26,
					"prompt": _screw_prompt(name, entry.depth / maxf(0.0001, entry.travel), done),
				})
			elif not done:
				list.append({
					"kind": &"blocked",
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.28,
					"prompt": "%s（需先左键拿起电动螺丝刀）" % name,
					"message": "先左键拿起工作台上的电动螺丝刀，再按住左键拧紧螺丝。",
				})

	# 2) M.2 Cover captive screws
	var m2: M2Cover = _session.controls.m2_cover
	for screw in m2.screw_targets():
		var wants_loosen: bool = screw.loosen_by_default
		var need: bool = screw.needs_turn
		var name := "M.2 散热盖螺钉 %d" % (screw.index + 1)
		if with_driver:
			list.append({
				"kind": &"drive_screw",
				"screw_system": &"m2_cover",
				"screw_index": screw.index,
				"default_reverse": wants_loosen,
				"need_action": need,
				"name": name,
				"pos": screw.pos,
				"normal": screw.normal,
				"hit_radius": 0.011,
				"min_px": 26.0,
				"max_px": 54.0,
				"priority": 4 if need else 2,
				"is_destination": need,
				"focus_dist": 0.24,
				"prompt": _screw_prompt(name, screw.ratio, wants_loosen),
			})
		elif need:
			list.append({
				"kind": &"blocked",
				"pos": screw.pos,
				"normal": screw.normal,
				"hit_radius": 0.010,
				"min_px": 22.0,
				"max_px": 44.0,
				"priority": 3,
				"focus_dist": 0.26,
				"prompt": "%s（需先左键拿起电动螺丝刀）" % name,
				"message": "先左键拿起工作台上的电动螺丝刀，再按住左键旋动 M.2 盖螺钉。",
			})

	# 3) Cooler mount kit screws (stock loosen / kit tighten)
	var cm: Node3D = _session.controls.cooler_mount
	if _workbench.installed.has(&"board") and not _workbench.installed.has(&"cooler"):
		for screw: CoolerMount.Piece in cm._stock_screws + cm._kit_screws:
			var need := screw.state == CoolerMount.State.ON_BOARD
			if not need and not (with_driver and screw.state in [CoolerMount.State.LOOSE, CoolerMount.State.FIXED]):
				continue
			var loosening := (screw.kind == CoolerMount.Kind.STOCK_SCREW) == need
			var pos := screw.fastener.contact_point()
			var normal := screw.fastener.outward()
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"cooler_kit",
					"piece": screw,
					"default_reverse": loosening,
					"need_action": need,
					"name": screw.label,
					"pos": pos,
					"normal": normal,
					"hit_radius": 0.010,
					"min_px": 26.0,
					"max_px": 54.0,
					"priority": 5 if need else 2,
					"is_destination": need,
					"focus_dist": 0.24,
					"prompt": _screw_prompt(screw.label, screw.turn / CoolerMount.TURN_REQUIRED, loosening),
				})
			else:
				list.append({
					"kind": &"blocked",
					"pos": pos,
					"normal": normal,
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.26,
					"prompt": "%s（需先左键拿起电动螺丝刀）" % screw.label,
					"message": "先左键拿起电动螺丝刀，再按住左键%s%s。" % ["拧松" if loosening else "拧紧", screw.label],
				})

	# 4) Installed component mount fasteners (cooler, gpu, psu, fan)
	for id: StringName in _session.tools.mount_fasteners:
		if not _workbench.installed.has(id):
			continue
		var label: String = _workbench.parts[id].label
		for entry: Fasteners.Fastener in _session.tools.mount_fasteners[id]:
			if not is_instance_valid(entry.anchor):
				continue
			var done := entry.complete()
			var gpu_can_loosen: bool = (id == &"gpu" and done and not _workbench.connected.has(&"gpu"))
			var name := "%s螺丝 %d" % [label, entry.index + 1]
			var cooler_covered: bool = id == &"cooler" and not _workbench.cooler_fan_removed
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"fastener",
					"fastener": entry,
					"default_reverse": done,
					"need_action": not done,
					"name": name,
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.012,
					"min_px": 28.0,
					"max_px": 58.0,
					"priority": 4 if (not done or gpu_can_loosen) else 2,
					"is_destination": not done and not cooler_covered,
					"focus_dist": 0.28,
					"prompt": "%s（被中间风扇挡住 · 按 T/X 放回螺丝刀，先取下中间风扇）" % name if cooler_covered else _screw_prompt(name, entry.depth / maxf(0.0001, entry.travel), done),
				})
			elif not done and not cooler_covered:
				list.append({
					"kind": &"blocked",
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.28,
					"prompt": "%s（需先左键拿起电动螺丝刀）" % name,
					"message": "先左键拿起电动螺丝刀，再按住左键拧紧%s。" % name,
				})


func _driver_direction_text(reverse: bool) -> String:
	return "反转拧松" if reverse else "正转拧紧"


func _screw_prompt(screw_name: String, ratio: float, reverse: bool) -> String:
	var pct := roundi(clampf(ratio, 0.0, 1.0) * 100.0)
	return "%s（%d%%） · [按住左键] %s · [Shift+按住左键] %s" % [screw_name, pct, _driver_direction_text(reverse), _driver_direction_text(not reverse)]


func _driver_readout() -> String:
	var direction := _driver_direction_text(_drive_reverse)
	var target: String = _drive_target.name
	if _drive_phase != DrivePhase.WORK:
		return "正在对准 %s · %s" % [target, direction]
	var action := "启动中"
	match _session.tools.driver_stop_reason:
		&"tight": action = "已拧紧"
		&"loose": action = "已拧松"
		&"alternate": action = "到达交替紧固上限，请换另一侧"
		&"alignment": action = "批头已脱离螺槽"
		&"obstructed": action = "工具受阻，请移开挡住螺槽的部件"
		&"interrupted": action = "已停机"
		&"direction": action = "该方向已到位"
	var release := "松开左键后可再次启动"
	if _session.tools.driver_running:
		action = "运行中"
		release = "松开左键停机"
	return "%s%s · %s · %s · %s" % [target, _screw_progress_text(_drive_target), direction, action, release]


func _screw_progress_text(target: Dictionary) -> String:
	match target.get("screw_system"):
		&"fastener":
			var f: Fasteners.Fastener = target.fastener
			return "（%d%%）" % roundi(clampf(f.depth / maxf(0.0001, f.travel), 0.0, 1.0) * 100.0)
		&"m2_cover":
			var screw: Dictionary = _session.controls.m2_cover.screw_target(target.screw_index)
			return "（%d%%）" % roundi(clampf(screw.ratio, 0.0, 1.0) * 100.0)
		&"cooler_kit":
			var p = target.piece
			return "（%d%%）" % roundi(clampf(p.turn / CoolerMount.TURN_REQUIRED, 0.0, 1.0) * 100.0)
	return ""


func _dimm_slot_hotspot(id: StringName) -> Dictionary:
	var board_index := int(_workbench.installed.has(&"board"))
	var start: Vector3 = _session.controls.clip_tip_position(id, board_index, 0)
	var end: Vector3 = _session.controls.clip_tip_position(id, board_index, 1)
	var part: Dictionary = _workbench.parts[id]
	var issue: String = _session.dimm.desktop_installation_issue(id)
	var target := {
		"kind": &"install_part" if issue.is_empty() else &"blocked", "part_id": id,
		"pos": (start + end) * 0.5, "is_destination": true, "focus_dist": 0.36,
		"socket": part.socket, "message": issue,
		"prompt": "手持%s · 点击亮起的 %s 槽或槽名安装 · [X] 放下" % [part.label, part.socket] if issue.is_empty() else issue,
	}
	var camera := _viewport.get_camera_3d()
	if camera == null or camera.is_position_behind(start) or camera.is_position_behind(end):
		return target
	var a := camera.unproject_position(start)
	var b := camera.unproject_position(end)
	if not _viewport.get_visible_rect().intersects(Rect2(a, b - a).abs().grow(2.0)):
		return target
	var middle := (a + b) * 0.5
	var other_id: StringName = &"ram_b" if id == &"ram_a" else &"ram_a"
	var other_start := camera.unproject_position(_session.controls.clip_tip_position(other_id, board_index, 0))
	var other_end := camera.unproject_position(_session.controls.clip_tip_position(other_id, board_index, 1))
	var neighbor := Geometry2D.get_closest_point_to_segment(middle, other_start, other_end)
	# A1/B1 sit halfway between or next to the working slots. Leave their rails clear.
	target.slot_radius = maxf(2.0, middle.distance_to(neighbor) * 0.32)
	target.slot_start = a
	target.slot_end = b
	if _workbench.is_assessment_active():
		return target
	var size := DimmSlotGuide.BADGE_SIZE
	var badge_x := maxf(a.x, b.x) + 12.0 if middle.x >= neighbor.x else minf(a.x, b.x) - 12.0 - size.x
	target.badge = Rect2(Vector2(badge_x, middle.y - size.y * 0.5), size)
	return target


func _pick_hotspot(list: Array[Dictionary]) -> Dictionary:
	var cam := _viewport.get_camera_3d()
	if cam == null or list.is_empty():
		return {}
	var vp_rect := _viewport.get_visible_rect()
	if not vp_rect.has_point(_pointer) or _viewport.gui_get_hovered_control() != null:
		return {}

	var ray_o := cam.project_ray_origin(_pointer)
	var ray_d := cam.project_ray_normal(_pointer)
	var tan_half := tan(deg_to_rad(cam.fov * 0.5))
	var best: Dictionary = {}
	var best_prio := -999
	var best_score := INF

	for h in list:
		if h.has("socket"):
			if h.has("slot_start"):
				var closest := Geometry2D.get_closest_point_to_segment(_pointer, h.slot_start, h.slot_end)
				if _pointer.distance_to(closest) <= float(h.slot_radius) or (h.has("badge") and (h.badge as Rect2).has_point(_pointer)):
					return h
			continue
		var pos: Vector3 = h.pos
		if cam.is_position_behind(pos):
			continue
		var screen_pt := cam.unproject_position(pos)
		var screen_dist := screen_pt.distance_to(_pointer)
		var cam_dist := cam.global_position.distance_to(pos)
		var proj_px: float = (float(h.get("hit_radius", 0.02)) / maxf(0.05, cam_dist * tan_half)) * (vp_rect.size.y * 0.5)
		var radius_px := clampf(proj_px, float(h.get("min_px", 26.0)), float(h.get("max_px", 72.0)))

		var box_hit := false
		if h.has("model") and h.has("box_size"):
			box_hit = _ray_hits_node_box(ray_o, ray_d, h.model as Node3D, h.box_size as Vector3)
		var badge_hit: bool = h.has("badge") and (h.badge as Rect2).has_point(_pointer)

		if not box_hit and not badge_hit and screen_dist > radius_px:
			continue

		var prio: int = int(h.get("priority", 1))
		# The visible module under the pointer wins over a nearby clip's pick halo.
		if box_hit and h.kind == &"pick_part" and DimmOperation.supports(h.part_id):
			prio = 4
		var score := 0.0 if badge_hit else (screen_dist * 0.65 if box_hit else screen_dist)
		if prio > best_prio or (prio == best_prio and score < best_score):
			best_prio = prio
			best_score = score
			best = h
	return best


func _ray_hits_node_box(ray_o: Vector3, ray_d: Vector3, node: Node3D, size: Vector3) -> bool:
	if not is_instance_valid(node):
		return false
	var inv := node.global_transform.affine_inverse()
	var lo := inv * ray_o
	var ld := inv.basis * ray_d
	var half := size * 0.52
	var aabb := AABB(-half, half * 2.0)
	return aabb.intersects_ray(lo, ld) != null


func _cooler_slot_open(cm: Node3D, piece, slot: int) -> bool:
	for other in cm._pieces:
		if other != piece and other.kind == piece.kind and other.slot == slot:
			return false
	return true


# =============================================================================
# Idle / Carry Hand Tracking (Smooth visual hands following cursor)
# =============================================================================

func _update_idle_or_carry(delta: float) -> void:
	var alpha := clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0)
	var cam := _viewport.get_camera_3d()

	# Dragging the entire physical chassis assembly with both virtual hands (PD velocity-driven)
	if is_instance_valid(_workbench.physics_world) and _workbench.physics_world.chassis_grabbed:
		var target_pos := _project_cursor(cam, _chassis_lift_y)
		target_pos.x = clampf(target_pos.x, -0.55, 0.72)
		target_pos.z = clampf(target_pos.z, -0.35, 0.35)
		target_pos.y = _chassis_lift_y
		var cur_target: Transform3D = _workbench.physics_world.get_chassis_drag_target()
		cur_target.origin = cur_target.origin.lerp(target_pos, alpha)
		_workbench.physics_world.set_chassis_drag_pose(cur_target)
		var body_pos: Vector3 = _workbench.physics_world.chassis_body.global_position
		var left_hold := Transform3D(REST_BASIS, body_pos + Vector3(-0.22, 0.0, 0.0))
		var right_hold := Transform3D(REST_BASIS, body_pos + Vector3(0.22, 0.0, 0.0))
		_hands[0].palm = _hands[0].palm.interpolate_with(left_hold, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(right_hold, alpha)
		return

	# Carrying a PC part (single or dual hand)
	if _session.part_id != &"" and is_instance_valid(_session.item):
		if _session.dimm.desktop_active():
			for hand in _hands:
				hand.set_buttons(Btn.NONE)
			if not _session.dimm.busy() and _session.dimm.phase == DimmOperation.Phase.CARRYING:
				var half_y: float = (_workbench.parts[_session.part_id].size as Vector3).y * 0.5
				var carry_y := maxf(0.96 + half_y, _session.pickup_pose.origin.y + DimmOperation.LIFT)
				var pos := _project_cursor(cam, carry_y)
				var lifted_y := _chassis_clear_height(_session.part_id, pos, carry_y)
				if lifted_y > carry_y + 0.001:
					pos = _project_cursor(cam, lifted_y)
					pos.y = lifted_y
				var goal := Transform3D(_session.item.global_basis, pos)
				_session.dimm.move(_session.item.global_transform.interpolate_with(goal, alpha))
		else:
			_set_part_hand_poses(_desired_carry_part_pose(cam), alpha)
		return

	# Carrying a cable plug
	if _session.cable_id != &"" and is_instance_valid(_session.item):
		var target_pos := _project_cursor(cam, 0.96)
		if not _hover.is_empty() and _hover.get("kind") == &"connect_cable":
			var socket: Vector3 = _hover.pos
			# Let the plug follow the mouse across the socket face until the click
			# starts the existing alignment and press sequence. A player can pause
			# at any offset to inspect the local guide, even in the overview.
			var offset := _project_cursor(cam, socket.y) - socket
			target_pos = socket + offset.limit_length(0.033) + Vector3.UP * 0.022
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		if _session.item.global_position.distance_to(target_pos) > 0.08:
			target_pos.y = maxf(target_pos.y, 1.23)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(_cable_palm_basis, target_pos), alpha)
		return

	# Carrying a board screw
	if _session.tools.held_screws.has(1):
		var target_pos := _project_cursor(cam, 0.94)
		if not _hover.is_empty() and _hover.get("kind") == &"seat_board_screw":
			target_pos = _hover.pos + (_hover.normal as Vector3) * 0.018
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, target_pos), alpha)
		return

	# Carrying M.2 cover
	var m2: M2Cover = _session.controls.m2_cover
	if m2.is_held(1):
		var cover_pose := Transform3D(Basis.IDENTITY, _project_cursor(cam, 0.96))
		if _hover.get("kind") in [&"park_m2_cover", &"refit_m2_cover"]:
			cover_pose = (_hover.pose as Transform3D).translated(Vector3.UP * 0.016)
		var hand_goal := m2.hand_pose_for(cover_pose)
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(hand_goal, alpha)
		return

	# Carrying a cooler mount kit piece
	var cm: Node3D = _session.controls.cooler_mount
	if cm.occupied(1):
		var hold = cm._holds[1]
		var piece_pose := Transform3D(Basis.IDENTITY, _project_cursor(cam, 0.95))
		if not _hover.is_empty() and _hover.get("kind") == &"park_cooler_piece":
			piece_pose = Transform3D(Basis.IDENTITY, _hover.pos + Vector3.UP * 0.018)
		elif not _hover.is_empty() and _hover.get("kind") == &"place_cooler_piece":
			piece_pose = Transform3D(Basis.IDENTITY, _hover.pos + Vector3.UP * 0.018)
		piece_pose.origin.y = maxf(piece_pose.origin.y, 1.20)
		var hand_goal: Transform3D = piece_pose * hold.offset.affine_inverse()
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(hand_goal, alpha)
		return

	# Holding thermal paste syringe
	if _session.controls.paste_in_hand():
		var tip_goal := _project_cursor(cam, 0.96) + Vector3.UP * 0.044
		if not _hover.is_empty() and _hover.get("kind") == &"apply_paste":
			tip_goal = _hover.pos + Vector3.UP * 0.052
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, tip_goal), alpha)
		return

	# Holding screwdriver: lift cleanly over the chassis rim so the driver drags freely into and around the case
	if _session.tools.driver_hand == 1:
		var driver_goal := _desired_driver_step_pose(cam)
		var cur_pose: Transform3D = _session.tools.driver.global_transform
		var follow_alpha := 1.0 - exp(-22.0 * delta)
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = cur_pose.interpolate_with(driver_goal, follow_alpha)
		return

	# Empty-handed: keep left hand parked, gently hover right hand near hovered item
	_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
	if not _hover.is_empty():
		var hover_normal: Vector3 = _hover.get("normal", Vector3.UP)
		var hover_pose := Transform3D(_basis_with_z(hover_normal, 0.0), _hover.pos + hover_normal * 0.032)
		_hands[1].palm = _hands[1].palm.interpolate_with(hover_pose, alpha)
	else:
		var idle_pos := _project_cursor(cam, 0.94)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, idle_pos), alpha)


func _attach_dest_badge(entry: Dictionary, label: String) -> void:
	if _workbench.is_assessment_active():
		return
	var cam := _viewport.get_camera_3d()
	if cam == null or cam.is_position_behind(entry.pos as Vector3):
		return
	var anchor := cam.unproject_position(entry.pos as Vector3)
	var vp := _viewport.get_visible_rect().size
	var text := label if not label.is_empty() else "安装位"
	var width := clampf(ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 22.0, 82.0, 190.0)
	var badge_size := Vector2(width, 24.0)
	var bx := clampf(anchor.x - badge_size.x * 0.5, 16.0, maxf(16.0, vp.x - badge_size.x - 16.0))
	var by := clampf(anchor.y - 38.0, 16.0, maxf(16.0, vp.y - badge_size.y - 16.0))
	entry.badge_anchor = anchor
	entry.badge_label = text
	entry.badge = Rect2(Vector2(bx, by), badge_size)


func _desired_driver_step_pose(cam: Camera3D) -> Transform3D:
	var tip_len := -Fasteners.DRIVER_TIP_OFFSET.z
	var neutral_basis := _basis_with_z(Vector3.UP, DRIVER_NEUTRAL_ROLL)
	var cur_pose: Transform3D = _session.tools.driver.global_transform
	var cur_tip: Vector3 = cur_pose * Fasteners.DRIVER_TIP_OFFSET

	var want_pose: Transform3D
	if _hover.get("kind") == &"drive_screw":
		want_pose = _driver_pose(_hover.pos, _hover.normal, DRIVER_APPROACH_CLEARANCE)
	elif _hover.get("kind") == &"seat_board_screw_with_driver":
		want_pose = _driver_pose(_hover.pos, _hover.normal, 0.032)
	else:
		var projected := _project_cursor(cam, 0.955)
		want_pose = Transform3D(neutral_basis, projected + Vector3.UP * tip_len)

	var chassis := _workbench.get_node_or_null(^"FractalNorthChassis/Geometry") as MeshInstance3D
	if chassis == null:
		return want_pose
	var bounds: AABB = chassis.global_transform * chassis.get_aabb()
	var rim_clear_tip_y := bounds.end.y + 0.042
	var pad_out := 0.028
	var wall_in_x0 := bounds.position.x + 0.026
	var wall_in_x1 := bounds.end.x - 0.048
	var wall_in_z0 := bounds.position.z + 0.026
	var wall_in_z1 := bounds.end.z - 0.026

	var want_tip: Vector3 = want_pose * Fasteners.DRIVER_TIP_OFFSET
	var cur_in_outer := cur_tip.x >= bounds.position.x - pad_out and cur_tip.x <= bounds.end.x + pad_out and cur_tip.z >= bounds.position.z - pad_out and cur_tip.z <= bounds.end.z + pad_out
	var want_in_outer := want_tip.x >= bounds.position.x - pad_out and want_tip.x <= bounds.end.x + pad_out and want_tip.z >= bounds.position.z - pad_out and want_tip.z <= bounds.end.z + pad_out
	var cur_in_cavity := cur_tip.x >= wall_in_x0 and cur_tip.x <= wall_in_x1 and cur_tip.z >= wall_in_z0 and cur_tip.z <= wall_in_z1
	var want_in_cavity := want_tip.x >= wall_in_x0 and want_tip.x <= wall_in_x1 and want_tip.z >= wall_in_z0 and want_tip.z <= wall_in_z1

	# If hovering directly over the rim wall (outside the open cavity), hover cleanly above the rim.
	if want_in_outer and not want_in_cavity and _hover.get("kind") != &"drive_screw":
		want_pose = Transform3D(neutral_basis, Vector3(want_tip.x, rim_clear_tip_y + tip_len, want_tip.z))
		want_tip = want_pose * Fasteners.DRIVER_TIP_OFFSET

	# Crossing between outside and inside the chassis (or crossing over a chassis wall) while below the rim:
	var crossing_wall := (cur_in_cavity != want_in_cavity) or (cur_in_outer and not cur_in_cavity) or (want_in_outer and not want_in_cavity)
	var horizontal_dist := Vector2(want_tip.x - cur_tip.x, want_tip.z - cur_tip.z).length()
	if crossing_wall and horizontal_dist > 0.015:
		var clear_origin_y := maxf(rim_clear_tip_y + tip_len, want_pose.origin.y)
		if cur_tip.y < rim_clear_tip_y - 0.010:
			# Phase 1: Lift straight up above the chassis rim before traversing horizontally.
			return Transform3D(neutral_basis, Vector3(cur_pose.origin.x, clear_origin_y, cur_pose.origin.z))
		# Phase 2: Traverse horizontally safely above the chassis rim until aligned over cavity or outside.
		return Transform3D(want_pose.basis if absf(want_pose.basis.z.y) > 0.5 else neutral_basis, Vector3(want_pose.origin.x, clear_origin_y, want_pose.origin.z))

	return want_pose


func _chassis_clear_height(id: StringName, pos: Vector3, default_y: float) -> float:
	if not (id in [&"board", &"psu", &"gpu", &"cooler", &"fan", &"standoff"]) and not _workbench.installed.has(&"board"):
		return default_y
	var chassis := _workbench.get_node_or_null(^"FractalNorthChassis/Geometry") as MeshInstance3D
	if chassis == null:
		return default_y
	var bounds: AABB = chassis.global_transform * chassis.get_aabb()
	var part_size: Vector3 = _workbench.parts[id].size
	var margin := maxf(part_size.x, part_size.z) * 0.5 + 0.03
	if pos.x >= bounds.position.x - margin and pos.x <= bounds.end.x + margin \
			and pos.z >= bounds.position.z - margin and pos.z <= bounds.end.z + margin:
		return maxf(default_y, maxf(bounds.end.y + part_size.y * 0.5 + 0.02, 1.26))
	return default_y


func _desired_carry_part_pose(cam: Camera3D) -> Transform3D:
	var mount: Transform3D = _session.mount_pose()
	if _manual_cpu_practice():
		# Mouse works on the socket plane; height is a separate player input.
		# This is only a desired pose. The regular session still sweeps the
		# actual component, tests the guide and commits a validated release.
		var point := _project_cursor(cam, mount.origin.y)
		point.y += clampf(CPU_PRACTICE_START_HEIGHT + grab_height_offset, 0.0, CPU_PRACTICE_MAX_HEIGHT)
		var basis: Basis = _session.item.global_basis
		if _grab_base_part_id == &"cpu":
			basis = (grab_rot_basis * _grab_base_basis).orthonormalized()
		return Transform3D(basis, point)
	if not _hover.is_empty() and _hover.get("kind") == &"install_part":
		# Smoothly align chassis-scale parts right above their real mount so placement is WYSIWYG.
		if _session.part_id in [&"board", &"psu", &"gpu", &"cooler", &"fan"]:
			var clear_y := _chassis_clear_height(_session.part_id, mount.origin, mount.origin.y + 0.08)
			return Transform3D(mount.basis, Vector3(mount.origin.x, clear_y, mount.origin.z))
		var axis: Vector3 = (mount.basis * (_session.profile.axis as Vector3)).normalized()
		return Transform3D(_session.item.global_basis, mount.origin + axis * (float(_session.profile.travel) + 0.065))
	var half_y: float = (_workbench.parts[_session.part_id].size as Vector3).y * 0.5
	var base_clearance := 1.065 if _session.part_id in [&"board", &"psu", &"gpu", &"cooler", &"fan"] else 0.96
	var base_y := maxf(0.895 + half_y, base_clearance + half_y + grab_height_offset)
	var pos := _project_cursor(cam, base_y)
	var lifted_y := _chassis_clear_height(_session.part_id, pos, base_y)
	if lifted_y > base_y + 0.001 and grab_height_offset >= -0.005:
		pos = _project_cursor(cam, lifted_y)
		pos.y = lifted_y
	var desired_basis: Basis = _session.item.global_basis
	if not grab_rot_basis.is_equal_approx(Basis.IDENTITY) and _grab_base_part_id == _session.part_id:
		desired_basis = (grab_rot_basis * _grab_base_basis).orthonormalized()
	return Transform3D(desired_basis, pos)


func _set_part_hand_poses(item_pose: Transform3D, alpha: float) -> void:
	var p: int = _session.primary
	var s: int = _session.secondary
	if p < 0:
		return
	var p_goal: Transform3D = item_pose * _session.hold_offset.affine_inverse()
	if s >= 0:
		var s_goal: Transform3D = _session.grip_target(item_pose, _session.secondary_pad)
		if alpha >= 1.0:
			_hands[p].palm = p_goal
			_hands[s].palm = s_goal
		else:
			# Interpolate via item pose so dual-hand rigid distance NEVER drifts!
			var cur_item: Transform3D = _hands[p].palm * _session.hold_offset
			var next_item: Transform3D = cur_item.interpolate_with(item_pose, alpha)
			var next_p: Transform3D = next_item * _session.hold_offset.affine_inverse()
			_hands[p].palm = next_p
			_hands[s].palm = _session.grip_target(next_item, _session.secondary_pad)
	else:
		var other := 1 - p
		_hands[p].palm = p_goal if alpha >= 1.0 else _hands[p].palm.interpolate_with(p_goal, alpha)
		var park := PARK_LEFT if other == 0 else PARK_RIGHT
		_hands[other].palm = park if alpha >= 1.0 else _hands[other].palm.interpolate_with(park, alpha)


func _project_cursor(cam: Camera3D, height: float) -> Vector3:
	if cam == null:
		return Vector3(-0.18, height, 0.0)
	var plane := Plane(Vector3.UP, height)
	var hit = plane.intersects_ray(cam.project_ray_origin(_pointer), cam.project_ray_normal(_pointer))
	if hit is Vector3:
		return (hit as Vector3).clamp(Vector3(-1.10, height, -0.52), Vector3(0.82, height, 0.52))
	return Vector3(-0.18, height, 0.0)


# =============================================================================
# Electric Driver Alignment and Axial Follow
# =============================================================================

func _begin_driving(target: Dictionary, shift_pressed: bool) -> void:
	if _session.tools.driver_hand != 1 or _workbench.powered or _workbench.reset_hold_elapsed >= 0.0:
		return
	_drive_target = target.duplicate()
	_drive_reverse = bool(target.default_reverse) != shift_pressed
	if _drive_phase != DrivePhase.RETREAT:
		_start_drive_phase(DrivePhase.ALIGN)


func _start_drive_phase(phase: DrivePhase) -> void:
	_drive_phase = phase
	_drive_elapsed = 0.0
	_drive_start_pose = _session.tools.driver.global_transform
	if phase == DrivePhase.ALIGN:
		_drive_route.clear()


func _stop_driving(interrupted := false) -> void:
	if interrupted and is_instance_valid(_session):
		_session.tools.suspend_driver()
	if _drive_target.is_empty():
		return
	var head: Vector3 = _drive_target.pos
	_drive_target = {}
	_hands[1].press = false
	if _drive_phase == DrivePhase.RETREAT:
		return
	var was_pressed := _drive_phase == DrivePhase.WORK
	var was_approaching := _drive_phase == DrivePhase.APPROACH
	_drive_phase = DrivePhase.IDLE
	if _session.tools.driver_hand != 1 or not (was_pressed or was_approaching):
		return
	var palm := _hands[1].palm
	var gap := (palm * Fasteners.DRIVER_TIP_OFFSET - head).dot(palm.basis.z)
	_drive_retreat_distance = DRIVER_RETREAT_CLEARANCE if was_pressed else maxf(0.0, DRIVER_RETREAT_CLEARANCE - gap)
	if _drive_retreat_distance > 0.0:
		_start_drive_phase(DrivePhase.RETREAT)


func _step_driver_retreat(delta: float) -> void:
	if _session.tools.driver_hand != 1:
		_drive_target = {}
		_drive_phase = DrivePhase.IDLE
		return
	_drive_elapsed += delta
	var lift := _drive_retreat_distance * smoothstep(0.0, DRIVER_RETREAT_TIME, _drive_elapsed)
	_hands[1].palm = _drive_start_pose.translated(_drive_start_pose.basis.z * lift)
	_hands[1].set_buttons(Btn.GRIP)
	if _drive_elapsed >= DRIVER_RETREAT_TIME:
		_start_drive_phase(DrivePhase.IDLE if _drive_target.is_empty() else DrivePhase.ALIGN)


func _driver_pose(point: Vector3, outward: Vector3, gap: float) -> Transform3D:
	var basis := _basis_with_z(outward, DRIVER_NEUTRAL_ROLL)
	return Transform3D(basis, point + outward * gap - basis * Fasteners.DRIVER_TIP_OFFSET)


func _plan_driver_approach(approach: Transform3D) -> void:
	var tools = _session.tools
	var side_entry := absf(approach.basis.z.y) < 0.3
	var direct: Transform3D = _session.collision.move_volume(tools.driver, approach, tools.driver_volumes)
	if not side_entry and direct.is_equal_approx(approach):
		_drive_route.append(approach)
		return
	# First withdraw sideways if leaving a screw on the rear panel. Lift and
	# rotate above the hardware before lowering at the next screw's approach axis.
	var start := _drive_start_pose
	var top := maxf(maxf(start.origin.y, approach.origin.y), 1.26)
	if absf(start.basis.z.y) < 0.3:
		start = start.translated(start.basis.z * 0.065)
		_drive_route.append(start)
	start.origin.y = top
	_drive_route.append(start)
	var entry := approach
	if absf(approach.basis.z.y) < 0.3:
		entry = entry.translated(entry.basis.z * 0.065)
	var above := entry
	above.origin.y = top
	_drive_route.append(above)
	_drive_route.append(entry)
	if not entry.is_equal_approx(approach):
		_drive_route.append(approach)


func _driver_contact() -> Dictionary:
	match _drive_target.screw_system:
		&"fastener":
			var f: Fasteners.Fastener = _drive_target.fastener
			if not _workbench.installed.has(f.part) or not is_instance_valid(f.anchor) or not is_instance_valid(f.head):
				return {}
			if f.part == &"board":
				if _workbench.occupied_screw_holes.get(f.index) != f.screw:
					return {}
			elif not _session.tools.mount_fasteners.get(f.part, []).has(f):
				return {}
			return {"pos": f.contact_point(), "normal": f.outward()}
		&"m2_cover":
			for screw in _session.controls.m2_cover.screw_targets():
				if screw.index == _drive_target.screw_index:
					return screw
		&"cooler_kit":
			var piece: CoolerMount.Piece = _drive_target.piece
			if _workbench.installed.has(&"board") and not _workbench.installed.has(&"cooler") and is_instance_valid(piece.model) and piece.state in [CoolerMount.State.ON_BOARD, CoolerMount.State.LOOSE, CoolerMount.State.FIXED]:
				return {"pos": piece.fastener.contact_point(), "normal": piece.fastener.outward()}
	return {}


func _step_driving(delta: float) -> void:
	if not _lmb_down or _session.tools.driver_hand != 1:
		_stop_driving(true)
		return
	var contact := _driver_contact()
	if contact.is_empty():
		_stop_driving(true)
		return

	var head: Vector3 = contact.pos
	var outward: Vector3 = contact.normal
	_drive_target.pos = head
	_drive_elapsed += delta
	var hand := _hands[1]
	hand.set_buttons(Btn.GRIP)
	match _drive_phase:
		DrivePhase.ALIGN:
			if _drive_route.is_empty():
				_plan_driver_approach(_driver_pose(head, outward, DRIVER_APPROACH_CLEARANCE))
			var progress := smoothstep(0.0, DRIVER_ALIGN_TIME, _drive_elapsed)
			hand.palm = _drive_start_pose.interpolate_with(_drive_route.front(), progress)
			if _drive_elapsed >= DRIVER_ALIGN_TIME:
				_drive_start_pose = _drive_route.pop_front()
				_drive_elapsed = 0.0
				if _drive_route.is_empty():
					_start_drive_phase(DrivePhase.APPROACH)
		DrivePhase.APPROACH:
			var progress := smoothstep(0.0, DRIVER_APPROACH_TIME, _drive_elapsed)
			hand.palm = _driver_pose(head, outward, lerpf(DRIVER_APPROACH_CLEARANCE, 0.0, progress))
			if _drive_elapsed >= DRIVER_APPROACH_TIME:
				hand.press = true
				_start_drive_phase(DrivePhase.WORK)
		DrivePhase.WORK:
			hand.palm = _driver_pose(head, outward, 0.0)
			hand.press = true


# =============================================================================
# Sequenced Choreography Queue Engine
# =============================================================================

func _push_step(left: Transform3D, lb: int, right: Transform3D, rb: int, duration := 0.08, hold_frames := 1, label := "") -> void:
	_queue.append({
		"left": left,
		"lb": lb,
		"right": right,
		"rb": rb,
		"duration": duration,
		"hold_frames": hold_frames,
		"label": label,
	})


func _push_part_step(item_pose: Transform3D, primary_btn: int, secondary_btn: int, duration := 0.08, hold_frames := 1, label := "") -> void:
	_queue.append({
		"part_pose": item_pose,
		"pb": primary_btn,
		"sb": secondary_btn,
		"duration": duration,
		"hold_frames": hold_frames,
		"label": label,
	})


func _step_queue(delta: float) -> void:
	if _active_step.is_empty():
		if _queue.is_empty():
			return
		_active_step = _queue.pop_front()
		if (_active_step.get("cpu_socket_release", false) and not _session.cpu_resting) or (_active_step.get("after_install", false) and (_session.part_id != &"" or _session.cable_id != &"")):
			_active_step = {}
			_queue.clear()
			return
		if _active_step.has("part_pose"):
			if _session.part_id == &"" or _session.primary < 0:
				_active_step = {}
				_queue.clear()
				return
			var p: int = _session.primary
			var s: int = _session.secondary
			var target_item: Transform3D = _active_step.part_pose
			var p_pose: Transform3D = target_item * _session.hold_offset.affine_inverse()
			var s_pose: Transform3D = _session.grip_target(target_item, _session.secondary_pad) if s >= 0 else (PARK_LEFT if p == 1 else PARK_RIGHT)
			if p == 0:
				_active_step["left"] = p_pose
				_active_step["lb"] = _active_step.pb
				_active_step["right"] = s_pose
				_active_step["rb"] = _active_step.sb if s >= 0 else Btn.NONE
			else:
				_active_step["left"] = s_pose
				_active_step["lb"] = _active_step.sb if s >= 0 else Btn.NONE
				_active_step["right"] = p_pose
				_active_step["rb"] = _active_step.pb
			_active_step["is_dual_part"] = (s >= 0)
			_active_step["start_item"] = _hands[p].palm * _session.hold_offset
		_step_start_left = _accepted_palm(0)
		_step_start_right = _accepted_palm(1)
		_step_elapsed = 0.0
		_step_held = 0

	var duration: float = float(_active_step.get("duration", 0.0))
	_step_elapsed += delta
	var t := 1.0 if duration <= 0.0001 else clampf(_step_elapsed / duration, 0.0, 1.0)
	var ease_t := t * t * (3.0 - 2.0 * t)

	if _active_step.get("is_dual_part", false) and _session.primary >= 0 and _session.secondary >= 0:
		var start_item: Transform3D = _active_step.start_item
		var goal_item: Transform3D = _active_step.part_pose
		var cur_item: Transform3D = start_item.interpolate_with(goal_item, ease_t)
		if _active_step.has("part_pivot"):
			var pivot: Vector3 = _active_step.part_pivot
			cur_item.origin = (start_item * pivot).lerp(goal_item * pivot, ease_t) - cur_item.basis * pivot
		var p_pose: Transform3D = cur_item * _session.hold_offset.affine_inverse()
		var s_pose: Transform3D = _session.grip_target(cur_item, _session.secondary_pad)
		if _session.primary == 0:
			_hands[0].palm = p_pose
			_hands[1].palm = s_pose
		else:
			_hands[1].palm = p_pose
			_hands[0].palm = s_pose
	else:
		_hands[0].palm = _step_start_left.interpolate_with(_active_step.left, ease_t)
		_hands[1].palm = _step_start_right.interpolate_with(_active_step.right, ease_t)

	if _active_step.has("reach"):
		for side: int in _active_step.reach:
			var open_hand: Dictionary = _active_step.reach[side].duplicate()
			var contact: Transform3D = open_hand.pose
			var clearance: Vector3 = open_hand.get("grip_outward", Vector3.UP) * float(open_hand.grip_approach)
			var outward: Vector3 = open_hand.get("grip_outward", contact.basis.z.slide(Vector3.UP))
			var above := Vector3.UP * 0.075 + outward * 0.070
			var remaining := 0.0 if _active_step.get("reach_at_pad", false) else 1.0 - ease_t
			if side == 1 and _active_step.has("right_reach_remaining"):
				var range_remaining: Vector2 = _active_step.right_reach_remaining
				remaining = lerpf(range_remaining.x, range_remaining.y, ease_t)
			var offset := clearance + above * remaining
			if open_hand.grip_style == &"psu_cradle":
				offset += _psu_rest_offset(side) * smoothstep(0.15, 1.0, remaining)
			open_hand.pose = contact.translated(offset)
			open_hand.pregrasp = true
			_hands[side].reach = open_hand
	if _active_step.has("bench_pinch"):
		var pinch_hand := _hands[int(_active_step.bench_pinch)]
		pinch_hand.bench_pinch = true
		pinch_hand.bench_yaw = _active_step.get("bench_yaw", 0.0)
	_hands[0].bench_support = _active_step.get("bench_support", false)
	_hands[0].set_buttons(int(_active_step.lb))
	_hands[1].set_buttons(int(_active_step.rb))
	if _active_step.has("cpu_release_hand"):
		_hands[int(_active_step.cpu_release_hand)].cpu_release = ease_t
	if _active_step.has("driver_wrap"):
		_driver_wrap = t if _active_step.driver_wrap else 0.0

	if t >= 1.0:
		_step_held += 1
		if _step_held >= int(_active_step.get("hold_frames", 1)):
			_active_step = {}


# =============================================================================
# Concrete Action Choreographies (All 18 Precision Mechanics)
# =============================================================================

func _queue_release_all() -> void:
	if _session.dimm.desktop_active():
		_session.dimm.cancel()
		return
	_stop_driving(true)
	_queue.clear()
	_active_step = {}
	# Real-time gameplay gravity drop: releasing a held part lets it physically fall under gravity!
	if _workbench.is_physics_processing() and is_instance_valid(_workbench.physics_world) and _session.part_id != &"" and not _session.pending_removal and not _session.guide_entered and not _session.cpu_resting and not _session.standoff_engaged and not _session.ssd_socket_engaged:
		var drop_id: StringName = _session.part_id
		var drop_tf: Transform3D = _session.item.global_transform
		var label_txt: String = _workbench.parts[drop_id].label
		_session.clear_hold()
		_hands[0].set_buttons(Btn.NONE)
		_hands[1].set_buttons(Btn.NONE)
		_workbench.physics_world.drop_part(drop_id, drop_tf, Vector3(0.0, -0.08, 0.0))
		_session.call(&"say", "已松手放下 %s（受重力自然落台）。" % label_txt)
		_refresh_hover()
		return
	# Return a loose component to the spot that clear_hold() reveals when the
	# buttons open. Keep a guided insertion or removal at its current engagement.
	if _session.part_id != &"" and not _session.pending_removal and not _session.guide_entered and not _session.cpu_resting and not _session.standoff_engaged and not _session.ssd_socket_engaged and (not _session.profile.dual or _session.secondary >= 0):
		var source: Transform3D = _session.pickup_pose
		var held: Transform3D = _session.item.global_transform
		var above := source
		var return_height := PSU_CARRY_HEIGHT if _session.part_id == &"psu" else 0.080
		above.origin.y = maxf(source.origin.y + return_height, held.origin.y)
		var raised := held
		raised.origin.y = above.origin.y
		var primary_button := _hands[_session.primary].buttons_mask()
		var secondary_button := Btn.GRIP if _session.secondary >= 0 else Btn.NONE
		var label := "将%s放回桌垫..." % _workbench.parts[_session.part_id].label
		_push_part_step(raised, primary_button, secondary_button, 0.10, 1, label)
		_push_part_step(above, primary_button, secondary_button, 0.24, 1, label)
		if _session.part_id == &"psu":
			_queue_psu_tip(source, false, label)
			# The mat has the weight. Release the steadying hand, then the cradle.
			_push_part_step(source, primary_button, Btn.NONE, 0.09, 1, label)
		else:
			_push_part_step(source, primary_button, secondary_button, 0.18, 3, label)
			if _session.part_id == &"cpu":
				_push_part_step(source, Btn.PINCH, Btn.NONE, CPU_RELEASE_TIME, 1, label)
				_queue.back().cpu_release_hand = _session.primary
		_push_part_step(source, Btn.NONE, Btn.NONE, 0.0, 1, label)
		var retreat_time := PSU_REACH_TIME if _session.part_id == &"psu" else WITHDRAW_TIME
		_push_step(PARK_LEFT, Btn.NONE, PARK_RIGHT, Btn.NONE, retreat_time, 1, label)
		return
	# If holding screwdriver, drop with real gravity in live play (or return cleanly in deterministic tests)
	if _session.tools.driver_hand == 1:
		if _workbench.is_physics_processing() and is_instance_valid(_workbench.physics_world):
			var drv_tf: Transform3D = _session.tools.driver.global_transform
			_session.tools.cancel_hand(1)
			_hands[1].set_buttons(Btn.NONE)
			_workbench.physics_world.drop_driver(drv_tf, Vector3(0.0, -0.06, 0.0))
			_session.call(&"say", "电动螺丝刀已松手自然落下（按 T 可随时快捷收回/取出）。")
			_refresh_hover()
			return
		var rest := _driver_pickup_pose(_session.tools.driver_rest)
		_push_step(PARK_LEFT, Btn.NONE, rest.translated(Vector3.UP * 0.14), Btn.GRIP, 0.18, 1, "放回电动螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, rest, Btn.GRIP, 0.17, 4, "放回电动螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, rest, Btn.NONE, 0.0, 1, "放回电动螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, PARK_RIGHT, Btn.NONE, WITHDRAW_TIME + Glove.CONTACT_TIME, 1)
		return
	_push_step(_hands[0].palm, Btn.NONE, _hands[1].palm, Btn.NONE, 0.0, 2, "已松手")
	_push_step(PARK_LEFT, Btn.NONE, _hands[1].palm.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1)


func _queue_power() -> void:
	var p: Vector3 = _workbench.power_light.global_position + Vector3.RIGHT * 0.001
	var b := _basis_with_z(Vector3.RIGHT, 0.0)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.RIGHT * 0.025), Btn.NONE, 0.08, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p), Btn.NONE, 0.03, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p), Btn.PRESS, 0.0, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.LEFT * 0.004), Btn.PRESS, 0.04, 2, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.RIGHT * 0.025), Btn.NONE, 0.06, 1)


func _driver_pickup_pose(rest: Transform3D) -> Transform3D:
	# Approach the horizontal handle from above, with its bit still on the mat.
	return Transform3D(Basis.looking_at(-rest.basis.z, Vector3.UP), rest.origin)


func toggle_chassis_grab_hotkey() -> bool:
	if not is_instance_valid(_workbench) or not is_instance_valid(_workbench.physics_world):
		return false
	if _workbench.powered:
		_session.call(&"say", "请先关机断电，再搬动机箱。")
		return false
	if _workbench.physics_world.chassis_grabbed:
		_workbench.physics_world.release_chassis_drag(Vector3(0.0, -0.10, 0.0))
		reset_6dof_offsets()
		_session.call(&"say", "已放下机箱。")
		return true
	if is_busy() or not _held_summary().is_empty() or _session.dimm.desktop_active():
		_session.call(&"say", "请先放下手中物品，再按 C 搬起机箱。")
		return false
	if _workbench.physics_world.begin_chassis_drag():
		reset_6dof_offsets()
		var p: Vector3 = _workbench.physics_world.chassis_body.global_position
		_chassis_lift_y = maxf(p.y + 0.14, 1.12)
		_workbench.physics_world.move_chassis_drag(Vector3(p.x, _chassis_lift_y, p.z), 0.0, true)
		_session.call(&"say", "已双手搬起整台机箱（滚轮缩放 · Ctrl+滚轮升降 · R+鼠标翻转/Shift 15° · 左键/X/C 放下）。")
		return true
	return false


func toggle_driver_hotkey() -> bool:
	if not is_instance_valid(_session) or not is_instance_valid(_workbench):
		return false
	if _workbench.powered:
		_session.call(&"say", "请先断电再操作电动螺丝刀。")
		return false
	if _session.tools.driver_hand >= 0:
		_stop_driving(true)
		_queue.clear()
		_active_step = {}
		_session.tools.cancel_hand(_session.tools.driver_hand)
		if is_instance_valid(_workbench.physics_world):
			_workbench.physics_world._park_body_at_home(&"driver")
		_hands[1].palm = PARK_RIGHT
		_hands[1].set_buttons(Btn.NONE)
		_session.call(&"say", "电动螺丝刀已收起回托盘。")
		_refresh_hover()
		return true
	if is_busy() or not _held_summary().is_empty() or _session.dimm.desktop_active():
		_session.call(&"say", "请先放下手中部件，再按 T 切换电动螺丝刀。")
		return false
	# Instantly equip electric screwdriver into ready pose above bench (hotkey fast-draw).
	_queue.clear()
	_active_step = {}
	var grab := _driver_pickup_pose(_session.tools.driver.global_transform)
	var ready := Transform3D(_basis_with_z(Vector3.UP, DRIVER_NEUTRAL_ROLL), Vector3(grab.origin.x, maxf(grab.origin.y + 0.24, 1.24), grab.origin.z))
	_session.tools.driver_hand = 1
	_session.tools.driver_reverse = false
	_session.tools.driver.global_transform = ready
	_hands[1].palm = ready
	_hands[1].set_buttons(Btn.GRIP)
	_session.set_hand(1, ready, false, true, false, true)
	_session.call(&"say", "电动螺丝刀已就绪（T 收起 · 按住左键拧紧 · Shift+左键反转拆松）。")
	_refresh_hover()
	return true


func _has_available_board_screw() -> bool:
	if not _bag_board_screws.is_empty():
		return true
	for screw: BoardScrew in _workbench.screw_instances:
		if screw.definition_id == BoardScrew.DEFINITION_ID and screw.state == BoardScrew.State.TRAY:
			return true
	return false


func _seat_board_screw_while_holding_driver(hole_index: int) -> bool:
	if not _workbench.installed.has(&"board") or _workbench.occupied_screw_holes.has(hole_index):
		return false
	var screw: BoardScrew = null
	if not _bag_board_screws.is_empty():
		screw = _bag_board_screws.pop_back()
		_workbench.update_precision_bag_hud()
	else:
		for candidate: BoardScrew in _workbench.screw_instances:
			if candidate.definition_id == BoardScrew.DEFINITION_ID and candidate.state == BoardScrew.State.TRAY:
				screw = candidate
				break
	if screw == null:
		return false
	var hole: Node3D = _workbench.screw_targets[hole_index]
	screw.seat(screw.session_parent.to_local(hole.global_position))
	_workbench.occupied_screw_holes[hole_index] = screw
	var entry = _session.tools._board_entry(hole_index, screw)
	entry.depth = 0.0
	entry.update_head()
	_workbench.refresh_parts()
	_session.feedback.emit(1, 0.22)
	_session.call(&"say", "主板螺丝 #%02d 已放入孔位 #%d，按住左键直接拧紧。" % [screw.serial, hole_index + 1])
	_refresh_hover()
	return true


func _queue_pick_driver() -> void:
	var grab := _driver_pickup_pose(_session.tools.driver.global_transform)
	var lifted := grab.translated(Vector3.UP * 0.14)
	var reach: Dictionary = _session.tools.driver_visual_hand({}, 1)
	reach.grip_approach = 0.0
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.17, 1, "拿起电动螺丝刀...")
	_queue.back().reach = {1: reach}
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.GRIP, Glove.CONTACT_TIME, 1, "拿起电动螺丝刀...")
	_queue.back().driver_wrap = false
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.GRIP, 0.24, 1, "抬起电动螺丝刀...")
	_queue.back().driver_wrap = false
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(_basis_with_z(Vector3.UP, DRIVER_NEUTRAL_ROLL), lifted.origin), Btn.GRIP, 0.22, 1, "转握电动螺丝刀...")
	_queue.back().driver_wrap = true


func _queue_pick_paste() -> void:
	var grab: Transform3D = _session.controls.paste_tool.global_transform
	var lifted := grab.translated(Vector3.UP * 0.075)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, "拿起硅脂针管...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.04, 1)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.GRIP, 0.0, 6)
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.GRIP, 0.14, 1)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, lifted.origin), Btn.GRIP, 0.16, 1)


func _queue_apply_paste(site_index: int) -> void:
	var cpu: Node3D = _workbench.slot_nodes[&"cpu"].model
	var site: Vector3 = _session.controls.PASTE_SITES[site_index]
	var tip_target := cpu.to_global(site + Vector3.UP * 0.004)
	var hand_pos := tip_target + Vector3.UP * 0.044
	var above := Transform3D(REST_BASIS, hand_pos + Vector3.UP * 0.014)
	var contact := Transform3D(REST_BASIS, hand_pos)
	var current: Transform3D = _session.controls.paste_tool.global_transform
	if current.origin.distance_to(above.origin) > 0.09:
		_queue_accessory_transfer(current, above, Transform3D.IDENTITY, Btn.GRIP, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.06, 1, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, contact, Btn.GRIP, 0.04, 1, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, contact, Btn.GRIP | Btn.PRESS, 0.0, 2, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.05, 1)


func _queue_pick_board_screw(screw: BoardScrew) -> void:
	if not is_instance_valid(screw):
		return
	var head := screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
	var grab := Transform3D(REST_BASIS, head)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.05), Btn.PINCH, 0.06, 1)


func _queue_seat_board_screw(hole_index: int) -> void:
	var hole: Node3D = _workbench.screw_targets[hole_index]
	var outward := hole.global_basis.y.normalized()
	var basis := _basis_with_z(outward, 0.0)
	var above := Transform3D(basis, hole.global_position + outward * 0.020)
	var seat := Transform3D(basis, hole.global_position + outward * 0.006)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.07, 1, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.05, 1, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.05, 1)


func _mark_bench_pinch(first_step: int, side := 1) -> void:
	for i in range(first_step, _queue.size()):
		_queue[i].bench_pinch = side


func _queue_am5_latch() -> void:
	var first_step := _queue.size()
	var tip: Vector3 = _session.controls.lever_tip()
	var latch: Node3D = _workbench.latch_target
	var grab := Transform3D(REST_BASIS, tip)
	if not _workbench.cpu_latch_open:
		var unhook := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(0.006, 0.0, 0.0))
		var lifted := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(0.006, 0.018, 0.0))
		_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, unhook, Btn.PINCH, 0.06, 2, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.PINCH, 0.10, 2, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, lifted.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1)
	else:
		var pushed := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(-0.002, -0.016, 0.0))
		_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, pushed, Btn.PINCH, 0.10, 2, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, pushed.translated(Vector3.UP * 0.03), Btn.NONE, 0.05, 1)
	_mark_bench_pinch(first_step)


func _queue_dimm_clip(_id: StringName, clip: Node3D, side: float = 1.0, closing := false) -> void:
	if not is_instance_valid(clip):
		return
	var first_step := _queue.size()
	var tip_pos := clip.to_global(Vector3(0.0, 0.0055, 0.0))
	var start := Transform3D(REST_BASIS, tip_pos)
	var dir := -side if closing else side
	var pushed := Transform3D(REST_BASIS, tip_pos + clip.global_basis * Vector3(0.0, 0.0, dir * 0.009))
	var action_label := "扣回 DIMM 卡扣..." if closing else "掰开 DIMM 卡扣..."
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.NONE, 0.03, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.PINCH, 0.0, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, pushed, Btn.PINCH, 0.06, 2, action_label)
	_push_step(PARK_LEFT, Btn.NONE, pushed.translated(Vector3.UP * 0.02), Btn.NONE, 0.08, 1)
	_mark_bench_pinch(first_step)
	# Approach diagonally from the open end of the slot.
	var outward := (pushed.origin - start.origin).normalized() * (-1.0 if closing else 1.0)
	var yaw := atan2(outward.x - 0.65, outward.z)
	for i in range(first_step, _queue.size()):
		_queue[i].bench_yaw = yaw


func _queue_pcie_clip(closing := false) -> void:
	var latch: Vector3 = _session.controls.gpu_latch_position()
	var start := Transform3D(REST_BASIS, latch)
	var delta := Vector3(-0.003, 0.006, 0.0) if closing else Vector3(0.003, -0.006, 0.0)
	var pushed := Transform3D(REST_BASIS, latch + delta)
	var action_label := "扣回 PCI_E1 卡扣..." if closing else "打开 PCI_E1 卡扣..."
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.NONE, 0.03, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.PRESS, 0.0, 1, action_label)
	_push_step(PARK_LEFT, Btn.NONE, pushed, Btn.PRESS, 0.06, 2, action_label)
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.025), Btn.NONE, 0.05, 1)


# =============================================================================
# Precision Backpack (Batch Grab & Fast Placement of Screws / Small Fasteners)
# =============================================================================

func bag_is_empty() -> bool:
	return _bag_board_screws.is_empty() and _bag_cooler_pieces.is_empty()


func bag_total_count() -> int:
	return _bag_board_screws.size() + _bag_cooler_pieces.size()


func bag_summary_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if not _bag_board_screws.is_empty():
		lines.append("▸ 主板螺丝 #6-32  ×%d" % _bag_board_screws.size())
	for kind in [CoolerMount.Kind.STOCK_SCREW, CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]:
		var n := _count_bag_cooler_kind(kind)
		if n > 0:
			lines.append("▸ %s  ×%d" % [_cooler_kind_name(kind), n])
	return lines


func _cooler_kind_name(kind: int) -> String:
	match kind:
		CoolerMount.Kind.STOCK_SCREW: return "AM5 原厂螺钉"
		CoolerMount.Kind.SPACER: return "AM5 灰色隔柱"
		CoolerMount.Kind.KIT_SCREW: return "扣具长螺钉"
		CoolerMount.Kind.STOCK_RAIL: return "原厂塑料支架"
		CoolerMount.Kind.BRIDGE: return "安装桥"
	return "扣具零件"


func _count_pickable_cooler_kind(cm: Node3D, kind: int) -> int:
	var n := 0
	for p in cm._pieces:
		if p.kind == kind and cm._can_pick(p):
			n += 1
	return n


func _count_bag_cooler_kind(kind: int) -> int:
	var n := 0
	for p in _bag_cooler_pieces:
		if p.kind == kind:
			n += 1
	return n


func _peek_bag_cooler_kind(kind: int):
	for p in _bag_cooler_pieces:
		if p.kind == kind:
			return p
	return null


func _pop_bag_cooler_kind(kind: int):
	for i in range(_bag_cooler_pieces.size() - 1, -1, -1):
		if _bag_cooler_pieces[i].kind == kind:
			var p = _bag_cooler_pieces[i]
			_bag_cooler_pieces.remove_at(i)
			return p
	return null


func _bag_board_screws_action(grab_all: bool) -> void:
	var taken := 0
	for s: BoardScrew in _workbench.screw_instances:
		if s.definition_id != BoardScrew.DEFINITION_ID or s.state != BoardScrew.State.TRAY:
			continue
		if _session.tools.held_screws.values().has(s):
			continue
		s.store()
		_bag_board_screws.append(s)
		taken += 1
		if not grab_all:
			break
	if taken <= 0:
		return
	_workbench.refresh_parts()
	var total := _bag_board_screws.size()
	if _workbench.installed.has(&"board"):
		_session.call(&"say", "已将 %d 颗主板螺丝 #6-32 装入背包（共 %d 颗）。直接点击主板空孔放入。" % [taken, total])
	else:
		_session.call(&"say", "已将 %d 颗主板螺丝 #6-32 装入背包（共 %d 颗）。主板入箱后可直接点击空孔放入。" % [taken, total])


func _bag_cooler_pieces_action(clicked_piece, grab_all: bool) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var kind: int = clicked_piece.kind
	var taken := 0
	if not grab_all:
		if cm.store_to_bag(clicked_piece):
			_bag_cooler_pieces.append(clicked_piece)
			taken = 1
	else:
		for p in cm._pieces:
			if p.kind == kind and cm.store_to_bag(p):
				_bag_cooler_pieces.append(p)
				taken += 1
	if taken <= 0:
		return
	var kind_name := _cooler_kind_name(kind)
	var total := _count_bag_cooler_kind(kind)
	if kind == CoolerMount.Kind.STOCK_SCREW:
		_session.call(&"say", "已将 %d 颗%s装入背包（共 %d 颗）。点击收纳托盘空槽放入。" % [taken, kind_name, total])
	else:
		_session.call(&"say", "已将 %d 个%s装入背包（共 %d 个）。直接点击主板安装孔放入。" % [taken, kind_name, total])


func return_one_from_bag() -> void:
	if is_busy() or not _drive_target.is_empty():
		return
	if not _bag_cooler_pieces.is_empty():
		var piece = _bag_cooler_pieces.pop_back()
		_session.controls.cooler_mount.return_from_bag(piece)
		_session.call(&"say", "已从背包放回 1 件 %s。" % piece.label)
		return
	if not _bag_board_screws.is_empty():
		var screw: BoardScrew = _bag_board_screws.pop_back()
		screw.reset_to_tray()
		_workbench.refresh_parts()
		_session.call(&"say", "已从背包放回主板螺丝 #%02d（背包余 %d 颗）。" % [screw.serial, _bag_board_screws.size()])


func return_all_from_bag() -> void:
	if is_busy() or not _drive_target.is_empty() or bag_is_empty():
		return
	var count := bag_total_count()
	_restore_all_bag_items()
	_session.call(&"say", "已将背包中的全部 %d 件螺丝/小件放回原位。" % count)


func _restore_all_bag_items() -> void:
	if not _bag_board_screws.is_empty():
		for screw: BoardScrew in _bag_board_screws:
			if is_instance_valid(screw) and screw.state == BoardScrew.State.STORED:
				screw.reset_to_tray()
		_bag_board_screws.clear()
		if is_instance_valid(_workbench):
			_workbench.refresh_parts()
	if not _bag_cooler_pieces.is_empty():
		var cm: Node3D = _session.controls.cooler_mount if (is_instance_valid(_session) and is_instance_valid(_session.controls)) else null
		for piece in _bag_cooler_pieces:
			if cm != null:
				cm.return_from_bag(piece)
		_bag_cooler_pieces.clear()


func _queue_seat_board_screw_from_bag(hole_index: int) -> void:
	if _bag_board_screws.is_empty():
		return
	var screw: BoardScrew = _bag_board_screws.pop_back()
	var hole: Node3D = _workbench.screw_targets[hole_index]
	var outward := hole.global_basis.y.normalized()
	var basis := _basis_with_z(outward, 0.0)
	var spawn_pos := hole.global_position + outward * 0.016
	screw.state = BoardScrew.State.TRAY
	screw.global_transform = Transform3D(Basis.IDENTITY, spawn_pos)
	screw.show()
	var grab_pos := screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
	var grab := Transform3D(basis, grab_pos)
	var seat := Transform3D(basis, hole.global_position + outward * 0.006)
	var above := Transform3D(basis, hole.global_position + outward * 0.024)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 1, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.04, 1)


func _queue_park_cooler_from_bag(slot: int) -> void:
	var piece = _pop_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
	if piece == null:
		return
	var cm: Node3D = _session.controls.cooler_mount
	var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
	var above := Transform3D(Basis.IDENTITY, target_pos + Vector3.UP * 0.016)
	var seat := Transform3D(Basis.IDENTITY, target_pos)
	if not cm.begin_hand_from_bag(1, piece, above):
		_bag_cooler_pieces.append(piece)
		return
	_hands[1].palm = above
	_hands[1].set_buttons(Btn.PINCH)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.03, 1, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 2, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.04, 1)


func _queue_place_cooler_from_bag(kind: int, hole: int) -> void:
	var piece = _pop_bag_cooler_kind(kind)
	if piece == null:
		return
	var cm: Node3D = _session.controls.cooler_mount
	var y_h: float = CoolerMount.KIT_HEAD_Y if kind == CoolerMount.Kind.KIT_SCREW else 0.0
	var target_pose: Transform3D = cm._board.global_transform * Transform3D(Basis.IDENTITY, cm._hole_position(hole, y_h))
	var approach := target_pose.translated_local(Vector3.UP * 0.011)
	if not cm.begin_hand_from_bag(1, piece, approach):
		_bag_cooler_pieces.append(piece)
		return
	_hands[1].palm = approach
	_hands[1].set_buttons(Btn.PINCH)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.PINCH, 0.04, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, target_pose, Btn.PINCH, 0.06, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, target_pose, Btn.NONE, 0.0, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.04, 1)


func _queue_m2_lock() -> void:
	var first_step := _queue.size()
	var lock: Vector3 = _workbench.ssd_lock.global_position
	var ssd_model: Node3D = _workbench.slot_nodes[&"ssd"].model
	var tail: Vector3 = ssd_model.to_global(Vector3(0.035, 0.002, 0.0))
	var left_tail := Transform3D(REST_BASIS, tail)
	# Grip the raised thumb fin near its outer end, above the drive and its post.
	var fin: Vector3 = _session.controls.ssd_lock_grip()
	var r_start := Transform3D(REST_BASIS, fin)
	_push_step(left_tail.translated(Vector3.UP * 0.02), Btn.NONE, r_start.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "锁紧 M.2 尾端...")
	_push_step(left_tail, Btn.PRESS, r_start, Btn.NONE, 0.03, 1, "锁紧 M.2 尾端...")
	_push_step(left_tail, Btn.PRESS, r_start, Btn.PINCH, 0.0, 1, "锁紧 M.2 尾端...")
	# Follow the actual fin from the open quarter-turn to its flat, locked pose.
	for i in range(1, 7):
		var a := -PI * 0.5 * float(i) / 6.0
		var pt := lock + (fin - lock).rotated(ssd_model.global_basis.y.normalized(), a)
		_push_step(left_tail, Btn.PRESS, Transform3D(REST_BASIS, pt), Btn.PINCH, 0.025, 1, "锁紧 M.2 尾端...")
	_push_step(left_tail.translated(Vector3.UP * 0.055), Btn.NONE, Transform3D(REST_BASIS, lock + Vector3.UP * 0.04), Btn.NONE, 0.08, 1)
	_mark_bench_pinch(first_step)
	for i in range(first_step, _queue.size()):
		_queue[i].bench_support = true
		# Approach from the PCIe side, leaving the populated DIMMs behind the wrist.
		_queue[i].bench_yaw = PI


func _queue_peel_m2_film(tab: Transform3D) -> void:
	var grab := Transform3D(REST_BASIS, tab.origin)
	var lifted := Transform3D(REST_BASIS, tab.origin - tab.basis.y * 0.007)
	var pulled := Transform3D(REST_BASIS, tab.origin - tab.basis.y * 0.008 + tab.basis.x * 0.072)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.PINCH, 0.06, 2, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.PINCH, 0.22, 2, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, pulled.translated(Vector3.UP * 0.03), Btn.NONE, 0.05, 1)


func _queue_pick_m2_cover(cover_pose: Transform3D, from_tray: bool) -> void:
	var lift_pose := cover_pose.translated(Vector3.UP * 0.025 if from_tray else cover_pose.basis.y * 0.018)
	_push_step(PARK_LEFT, Btn.NONE, cover_pose.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, cover_pose, Btn.NONE, 0.03, 1, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, cover_pose, Btn.GRIP, 0.0, 2, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, lift_pose, Btn.GRIP, 0.08, 2, "拿起 M.2 散热盖...")


func _queue_park_m2_cover(tray: Transform3D) -> void:
	var m2: M2Cover = _session.controls.m2_cover
	var above := m2.hand_pose_for(tray.translated(Vector3.UP * 0.022))
	var seat := m2.hand_pose_for(tray)
	if m2.needs_lift():
		var lift := m2.hand_pose_for(m2.seat_pose().translated_local(Vector3.UP * 0.016))
		_push_step(PARK_LEFT, Btn.NONE, lift, Btn.GRIP, 0.08, 2, "竖直提起 M.2 散热盖...")
	_queue_accessory_transfer(m2.cover.global_transform, tray, m2.hand_pose_for(Transform3D.IDENTITY), Btn.GRIP, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.10, 1, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.GRIP, 0.08, 2, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.06, 1)


func _accepted_palm(index: int) -> Transform3D:
	var hand := _hands[index]
	if _session.cable_id != &"" and _session.primary == index:
		return Transform3D(hand.palm.basis, _session.item.global_position)
	var cooler_mount: Node3D = _session.controls.cooler_mount
	if cooler_mount.occupied(index):
		return cooler_mount.held_hand_pose(index)
	return hand.palm


func _queue_accessory_transfer(current: Transform3D, target: Transform3D, grip: Transform3D, buttons: int, label: String) -> void:
	var raised := current
	raised.origin.y = maxf(raised.origin.y, 1.20)
	var above := target
	above.origin.y = raised.origin.y
	_push_step(PARK_LEFT, Btn.NONE, raised * grip, buttons, 0.18, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, above * grip, buttons, 0.22, 1, label)


func _queue_refit_m2_cover(seat_pose: Transform3D) -> void:
	var m2: M2Cover = _session.controls.m2_cover
	var approach := m2.hand_pose_for(seat_pose.translated_local(Vector3.UP * 0.010))
	var seat := m2.hand_pose_for(seat_pose)
	_queue_accessory_transfer(m2.cover.global_transform, seat_pose, m2.hand_pose_for(Transform3D.IDENTITY), Btn.GRIP, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.GRIP, 0.10, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.GRIP, 0.08, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.06, 1)


func _queue_pick_cooler_piece(piece) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var pose: Transform3D = piece.model.global_transform
	var lift := pose.translated(Vector3.UP * 0.016)
	_push_step(PARK_LEFT, Btn.NONE, pose.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, pose, Btn.NONE, 0.03, 1, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, pose, btn, 0.0, 2, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, lift, btn, 0.08, 2, "拿起 %s..." % piece.label)
	if piece.state == CoolerMount.State.TRAY:
		lift.origin.y = 1.20
		_push_step(PARK_LEFT, Btn.NONE, lift, btn, 0.18, 2, "拿起 %s..." % piece.label)


func _queue_park_cooler_piece(piece, slot: int) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var hold = cm._holds[1]
	if hold == null:
		return
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var offset_inv: Transform3D = hold.offset.affine_inverse()
	if not hold.lifted:
		var home: Transform3D = cm._board_pose(piece)
		var lift := home.translated(home.basis.y * 0.015) * offset_inv
		_push_step(PARK_LEFT, Btn.NONE, lift, btn, 0.07, 2, "竖直取下 %s..." % piece.label)
	var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
	var target_pose := Transform3D(Basis.IDENTITY, target_pos)
	var above := target_pose.translated(Vector3.UP * 0.020) * offset_inv
	var seat := target_pose * offset_inv
	_queue_accessory_transfer(piece.model.global_transform, target_pose, offset_inv, btn, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, above, btn, 0.12, 1, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, btn, 0.06, 2, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.05, 1)


func _queue_place_cooler_piece(piece, hole: int) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var hold = cm._holds[1]
	if hold == null:
		return
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var offset_inv: Transform3D = hold.offset.affine_inverse()
	var target_pose: Transform3D
	if piece.kind == CoolerMount.Kind.BRIDGE:
		target_pose = cm._board_pose(piece)
	else:
		var y_h: float = CoolerMount.KIT_HEAD_Y if piece.kind == CoolerMount.Kind.KIT_SCREW else 0.0
		target_pose = cm._board.global_transform * Transform3D(Basis.IDENTITY, cm._hole_position(hole, y_h))
	var approach := target_pose.translated_local(Vector3.UP * 0.010) * offset_inv
	var seat := target_pose * offset_inv
	_queue_accessory_transfer(piece.model.global_transform, target_pose, offset_inv, btn, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, approach, btn, 0.12, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, btn, 0.07, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.05, 1)


func _psu_rest_offset(side: int) -> Vector3:
	var camera_axes := _viewport.get_camera_3d().global_basis
	var sideways := camera_axes.x * (-1.0 if side == 0 else 1.0)
	return sideways * 0.205 + camera_axes.z.slide(Vector3.UP).normalized() * 0.095


func _open_contact(side: int, id: StringName, pad: int) -> Dictionary:
	var fitted: Dictionary = _session.part_visual_hand(side, pad, false, id)
	var contact := {"pose": fitted.pose, "grip_style": fitted.grip_style,
		"grip_thickness": fitted.get("grip_thickness", 0.0016), "grip_approach": 0.0 if id == &"cpu" else fitted.grip_approach}
	if fitted.has("grip_outward"):
		contact.grip_outward = fitted.grip_outward
	return contact


func _queue_psu_tip(flat: Transform3D, raising: bool, label: String) -> void:
	var size: Vector3 = _workbench.parts[&"psu"].size
	var edge := Vector3(-size.x * 0.5, -size.y * 0.5, 0.0)
	var roll := Basis(Vector3.BACK, deg_to_rad(13.0))
	var tipped := flat * Transform3D(roll, edge - roll * edge)
	if not raising:
		_push_part_step(tipped, Btn.GRIP, Btn.GRIP, 0.34, 1, label)
	_push_part_step(tipped if raising else flat, Btn.GRIP, Btn.GRIP, 0.20, 1 if raising else 3, label)
	_queue.back().part_pivot = edge


func _queue_pick_part(id: StringName) -> void:
	if id == &"cpu" and _workbench.cpu_alignment_practice.active:
		reset_6dof_offsets()
	if DimmOperation.supports(id):
		_session.dimm.begin_pick(id)
		return
	_pickup_id = id
	_install_after_pickup = false
	var visual: Node3D = _workbench.source_nodes[id].model
	var pose: Transform3D = visual.global_transform
	var part: Dictionary = _workbench.parts[id]
	var spec := Profiles.part(id, part.size)
	var btn := Btn.PINCH if id in [&"cpu", &"ssd", &"standoff"] else Btn.GRIP
	var label := "拿起 %s..." % part.label

	if spec.dual:
		var first := 2 if id == &"psu" else 0
		var p0 := pose * Transform3D(Profiles.grip_frame(id, first), spec.pads[first])
		var p1 := pose * Transform3D(Profiles.grip_frame(id, first + 1), spec.pads[first + 1])
		# The operator stands in front of the mat. Break fore/aft ties with
		# the near end in the right hand, so the two forearms stay apart.
		if (p0.origin - p1.origin).dot(Vector3(1, 0, 0.45)) > 0:
			var swap := p0
			p0 = p1
			p1 = swap
		var left_pad := Profiles.closest_pad(pose, spec.pads, p0.origin, spec.radius)
		var right_pad := Profiles.closest_pad(pose, spec.pads, p1.origin, spec.radius)
		var right_reach := _open_contact(1, id, right_pad)
		var is_psu := id == &"psu"
		var reach_duration := PSU_REACH_TIME - PSU_SUPPORT_DELAY if is_psu else REACH_TIME
		var right_pregrasp := p1
		if is_psu:
			right_pregrasp.origin += Vector3.UP * 0.012
		_push_step(p0, Btn.NONE, right_pregrasp, Btn.NONE, reach_duration, 1, label)
		_queue.back().reach = {0: _open_contact(0, id, left_pad), 1: right_reach}
		if is_psu:
			_queue.back().right_reach_remaining = Vector2(1.0, 0.18)
		_push_step(p0, btn, p1, Btn.NONE, PSU_SUPPORT_DELAY if is_psu else 0.0, 1, label)
		_queue.back().reach = {1: right_reach}
		_queue.back().reach_at_pad = true
		if is_psu:
			_queue.back().right_reach_remaining = Vector2(0.18, 0.0)
		var close_time := Glove.CONTACT_TIME + 0.045
		_push_step(p0, btn, p1, btn, close_time, 1, label)
		if is_psu:
			# Leave the far lower edge on the mat while the near hand rolls in.
			_queue_psu_tip(pose, true, label)
			_push_part_step(pose.translated(Vector3.UP * PSU_CARRY_HEIGHT), btn, btn, 0.40, 1, label)
		else:
			var lift := Vector3.UP * 0.067
			_push_step(p0.translated(lift), btn, p1.translated(lift), btn, 0.15, 1, label)
	else:
		var p0 := pose * Transform3D(Profiles.grip_frame(id, 0), spec.pads[0])
		var first_step := _queue.size()
		if id == &"standoff":
			p0.basis = REST_BASIS
			_push_step(PARK_LEFT, Btn.NONE, p0.translated(Vector3.UP * 0.165), Btn.NONE, 0.22, 1, label)
			_push_step(PARK_LEFT, Btn.NONE, p0.translated(Vector3.UP * 0.045), Btn.NONE, 0.12, 1, label)
		_push_step(PARK_LEFT, Btn.NONE, p0, Btn.NONE, 0.07 if id == &"standoff" else REACH_TIME, 1, label)
		if id != &"standoff":
			_queue.back().reach = {1: _open_contact(1, id, 0)}
		var close_time := Glove.CONTACT_TIME + (0.0 if id == &"cpu" else 0.045)
		var contact_frames := 3 if id == &"cpu" else 1
		_push_step(PARK_LEFT, Btn.NONE, p0, btn, close_time, contact_frames, label)
		_push_step(PARK_LEFT, Btn.NONE, p0.translated(Vector3.UP * 0.045), btn, 0.15 if id == &"cpu" else 0.08, 1, label)
		if id == &"standoff":
			_mark_bench_pinch(first_step)


func _queue_part_clearance(approach: Transform3D, primary: int, secondary: int, height: float, label: String) -> void:
	var raised: Transform3D = _session.item.global_transform
	raised.origin.y = maxf(raised.origin.y, approach.origin.y + height)
	var above := approach
	above.origin.y = raised.origin.y
	_push_part_step(raised, primary, secondary, 0.15, 1, label)
	_push_part_step(above, primary, secondary, 0.22, 1, label)


func _queue_install_part() -> void:
	if _manual_cpu_practice():
		_session.say("姿态对正并降低到座面后，按 X 松手；练习里点击插槽不会自动安装。")
		return
	if DimmOperation.supports(_session.part_id):
		_session.dimm.begin_install()
		return
	var id: StringName = _session.part_id
	if id == &"" or _session.primary < 0:
		return
	var mount: Transform3D = _session.mount_pose()
	var spec: Dictionary = _session.profile
	var label := "安装 %s..." % _workbench.parts[id].label

	# Special case 1: M.2 SSD 25-degree tilted insertion + flatten + press
	if id == &"ssd":
		var length: float = _workbench.parts[id].size.x
		var pivot := Vector3(-length * 0.5, 0.0, 0.0)
		var tilt := Basis(Vector3.BACK, deg_to_rad(25.0))
		var approach_25 := mount * Transform3D(tilt, pivot - tilt * pivot + Vector3(0.006, 0.0, 0.0))
		var engaged_25 := mount * Transform3D(tilt, pivot - tilt * pivot)
		_queue_part_clearance(approach_25, Btn.PINCH, Btn.NONE, 0.075, label)
		_push_part_step(approach_25, Btn.PINCH, Btn.NONE, 0.12, 2, "以 25° 对准 M.2 接口...")
		_push_part_step(engaged_25, Btn.PINCH, Btn.NONE, 0.08, 2, "沿板面插入 M.2 金手指...")
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.12, 2, "压平 M.2 尾端...")
		_push_part_step(mount, Btn.PINCH | Btn.PRESS, Btn.NONE, 0.0, 2, "压平 M.2 尾端...")
		_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + Vector3.UP * 0.04), Btn.NONE, 0.06, 1)
		_queue.back().after_install = true
		return

	# Special case 2: Standoff (approach -> engage -> 2 full clockwise turns)
	if id == &"standoff":
		var first_step := _queue.size()
		var approach := mount.translated(Vector3.UP * (float(spec.travel) + 0.005))
		_queue_part_clearance(approach, Btn.PINCH, Btn.NONE, 0.23, label)
		_push_part_step(approach, Btn.PINCH, Btn.NONE, 0.10, 2, "对准铜柱孔...")
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.06, 2, "拧紧备用铜柱...")
		# Approach from the open motherboard bay so the wrist clears the solid PSU shroud.
		for i in range(first_step, _queue.size()):
			_queue[i].bench_yaw = PI * 0.5
		# After standoff_engaged triggers, turn_standoff() reads primary hand rotation around UP!
		var p_idx: int = _session.primary
		var total_steps := 32
		var visual_yaw := PI * 0.5
		for i in range(1, total_steps + 1):
			var angle := -deg_to_rad(24.0) * float(i)
			var rot_basis := Basis(Vector3.UP, angle) * REST_BASIS
			var hp := Transform3D(rot_basis, mount.origin)
			if p_idx == 0:
				_push_step(hp, Btn.PINCH, PARK_RIGHT, Btn.NONE, 0.0, 1, "拧紧备用铜柱...")
			else:
				_push_step(PARK_LEFT, Btn.NONE, hp, Btn.PINCH, 0.0, 1, "拧紧备用铜柱...")
			# The screw turns continuously while the wrist works through a short arc.
			visual_yaw = PI * 0.5 + sin(angle) * deg_to_rad(17.0) - angle
			_queue.back().bench_yaw = visual_yaw
		var upright: Basis = _queue.back().left.basis if p_idx == 0 else _queue.back().right.basis
		var withdrawal := Transform3D(upright, mount.origin + Vector3.UP * 0.05)
		if p_idx == 0:
			_push_step(withdrawal, Btn.NONE, PARK_RIGHT, Btn.NONE, 0.08, 1)
		else:
			_push_step(PARK_LEFT, Btn.NONE, withdrawal, Btn.NONE, 0.08, 1)
		_queue.back().bench_yaw = visual_yaw
		_queue.back().after_install = true
		_mark_bench_pinch(first_step, p_idx)
		return

	var axis: Vector3 = (mount.basis * (spec.axis as Vector3)).normalized()
	var travel: float = float(spec.travel)
	# The fan descends through the gap between the rail and the cooler brackets.
	var approach := mount.translated(axis * (travel if id == &"fan" else travel + 0.006))
	if id == &"cpu":
		var raised: Transform3D = _session.item.global_transform
		raised.origin.y = maxf(raised.origin.y, 1.12)
		var above := approach
		above.origin.y = raised.origin.y
		_push_part_step(raised, Btn.PINCH, Btn.NONE, 0.12, 1, label)
		_push_part_step(above, Btn.PINCH, Btn.NONE, 0.16, 1, label)
		_push_part_step(approach, Btn.PINCH, Btn.NONE, 0.12, 2, label)
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.10, 2, label)
		_push_part_step(mount, Btn.PINCH, Btn.NONE, CPU_RELEASE_TIME, 1, "张开指腹，露出 CPU 对位角...")
		_queue.back().cpu_release_hand = _session.primary
		_queue.back().cpu_socket_release = true
		_push_part_step(mount, Btn.NONE, Btn.NONE, 0.0, 1, "松开放入 CPU...")
		_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + axis * 0.04), Btn.NONE, WITHDRAW_TIME, 1)
		return

	# Standard single-hand or dual-hand axial insertion.

	var hold_btn := Btn.GRIP
	var seat_btn := Btn.GRIP | (Btn.PRESS if bool(spec.press) else Btn.NONE)
	var sec_hold := Btn.GRIP if bool(spec.dual) else Btn.NONE
	var sec_seat := seat_btn if bool(spec.dual) else Btn.NONE

	if id == &"psu":
		# Lift before rolling; carry above loose parts, then lower outside the rear panel.
		var entry := mount.translated(axis * (float(_workbench.parts[id].size.x) + 0.022))
		var raised_entry := entry
		raised_entry.origin.y = 1.26
		var lifted: Transform3D = _session.item.global_transform
		lifted.origin.y = maxf(lifted.origin.y, raised_entry.origin.y)
		_push_part_step(lifted, hold_btn, sec_hold, 0.16, 2, label)
		var staging := lifted.interpolate_with(raised_entry, 0.80)
		_push_part_step(staging, hold_btn, sec_hold, 0.23, 2, "转向机箱后方开口...")
		var pad_left: int = _session.primary_pad if _session.primary == 0 else _session.secondary_pad
		var pad_right: int = _session.secondary_pad if _session.primary == 0 else _session.primary_pad
		if pad_left >= 2 and pad_right >= 2:
			_queue_regrip(staging, pad_left, pad_right, 0, pad_left % 2)
			_queue_regrip(staging, pad_left % 2, pad_right, 1, pad_right % 2)
		_push_part_step(raised_entry, hold_btn, sec_hold, 0.23, 2, "将风扇朝向底部滤网...")
		var first_guide_step := _queue.size()
		_push_part_step(entry, hold_btn, sec_hold, 0.18, 2, "对准机箱后方开口...")
		# The leading end overlaps the runners before the ear grips push the rest in.
		var supported := entry.translated(-axis * (PSU_RAIL_OVERLAP + 0.008))
		_push_part_step(supported, hold_btn, sec_hold, 0.21, 5, "让导轨接住电源...")
		_push_part_step(approach, hold_btn, sec_hold, 0.23, 1, "沿导轨推入电源...")
		_push_part_step(mount, hold_btn, sec_hold, 0.15, 3, label)
		_push_step(PARK_LEFT, Btn.NONE, PARK_RIGHT, Btn.NONE, WITHDRAW_TIME, 1)
		_queue.back().after_install = true
		for index in range(first_guide_step, _queue.size()):
			_queue[index].psu_chassis_guide = true
		return
	elif id in [&"board", &"gpu", &"cooler", &"fan"]:
		var raised: Transform3D = _session.item.global_transform
		raised.origin.y = maxf(raised.origin.y, 1.26)
		_push_part_step(raised, hold_btn, sec_hold, 0.18, 1, label)
	if id in [&"board", &"gpu"]:
		var left: int = _session.primary_pad if _session.primary == 0 else _session.secondary_pad
		var right: int = _session.secondary_pad if _session.primary == 0 else _session.primary_pad
		if (_session.grip_target(mount, left).origin as Vector3).x > (_session.grip_target(mount, right).origin as Vector3).x:
			# A half-turn reverses the ends. Take the free rim before handing the
			# far end over, so both hands stay on their own side at the socket.
			var turning: Transform3D = _session.item.global_transform.interpolate_with(approach, 0.50)
			turning.origin.y = maxf(turning.origin.y, 1.26)
			# Complete the regrip at transport height before lowering into the opening.
			_push_part_step(turning, hold_btn, sec_hold, 0.25, 2, label)
			_queue_regrip(turning, left, right, 0, 2)
			_queue_regrip(turning, 2, right, 1, left)
			_queue_regrip(turning, 2, left, 0, right)
	if id in [&"board", &"gpu", &"cooler", &"fan"]:
		var above := approach
		above.origin.y = maxf(_session.item.global_position.y, 1.26)
		if id == &"board":
			# Clear the rear fan and chassis rim before sliding the I/O shield into its opening.
			var entry := mount.translated(Vector3.UP * travel)
			var inside := entry.translated(Vector3.RIGHT * 0.030)
			above.origin.x = inside.origin.x
			_push_part_step(above, hold_btn, sec_hold, 0.25, 1, label)
			_push_part_step(inside, hold_btn, sec_hold, 0.22, 2, "将主板降到铜柱上方…")
			approach = entry
		else:
			_push_part_step(above, hold_btn, sec_hold, 0.25, 1, label)
	_push_part_step(approach, hold_btn, sec_hold, 0.20, 2, label)
	_push_part_step(mount, seat_btn, sec_seat, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + axis * 0.05), Btn.NONE, 0.08, 1)
	_queue.back().after_install = true


## Keep one hand on the part while the other clears the lip and takes its next pad.
func _queue_regrip(pose: Transform3D, left_pad: int, right_pad: int, moving: int, next_pad: int) -> void:
	var left: Transform3D = _session.grip_target(pose, left_pad)
	var right: Transform3D = _session.grip_target(pose, right_pad)
	var next: Transform3D = _session.grip_target(pose, next_pad)
	var previous := left if moving == 0 else right
	var arc := previous.interpolate_with(next, 0.5)
	arc.origin.y = maxf(previous.origin.y, next.origin.y) + 0.075
	var lb := Btn.NONE if moving == 0 else Btn.GRIP
	var rb := Btn.GRIP if moving == 0 else Btn.NONE
	_push_step(left, lb, right, rb, 0.0, 1)
	_push_step(arc if moving == 0 else left, lb, right if moving == 0 else arc, rb, 0.10, 1)
	_push_step(next if moving == 0 else left, lb, right if moving == 0 else next, rb, 0.10, 1)
	_push_step(next if moving == 0 else left, Btn.GRIP, right if moving == 0 else next, Btn.GRIP, 0.0, 2)


func _queue_pick_cable(id: StringName) -> void:
	_cable_palm_basis = REST_BASIS
	var start_pos: Vector3 = _workbench.cable_ports[id].start.global_position
	var grab := Transform3D(REST_BASIS, start_pos)
	var label := "拿起 %s 线头..." % _workbench.CONNECTIONS[id][0]
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.04), Btn.PINCH, 0.06, 1, label)


func _queue_connect_cable(id: StringName) -> void:
	var end_pos: Vector3 = _workbench.cable_ports[id].end.global_position
	var above := Transform3D(REST_BASIS, end_pos + Vector3.UP * 0.012)
	var seat := Transform3D(REST_BASIS, end_pos)
	var label := "连接 %s..." % _workbench.CONNECTIONS[id][0]
	var raised := Transform3D(REST_BASIS, _session.item.global_position)
	raised.origin.y = maxf(raised.origin.y, 1.23)
	var over_port := above
	over_port.origin.y = raised.origin.y
	_push_step(PARK_LEFT, Btn.NONE, raised, Btn.PINCH, 0.12, 1, label)
	if id == &"cpu_fan":
		# The tower fins overhang CPU_FAN. Descend beyond their board-edge side,
		# then slide the plug beneath the fins before the normal axial insertion.
		var outside := Vector3.FORWARD * 0.032
		_push_step(PARK_LEFT, Btn.NONE, over_port.translated(outside), Btn.PINCH, 0.18, 1, label)
		_push_step(PARK_LEFT, Btn.NONE, above.translated(outside), Btn.PINCH, 0.18, 1, label)
	else:
		_push_step(PARK_LEFT, Btn.NONE, over_port, Btn.PINCH, 0.18, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH | Btn.PRESS, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, above.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1)
	_queue.back().after_install = true


func _queue_disconnect_cable(id: StringName) -> void:
	var end_pos: Vector3 = _workbench.cable_ports[id].end.global_position
	var seat := Transform3D(REST_BASIS, end_pos)
	var pulled := Transform3D(REST_BASIS, end_pos + Vector3.UP * 0.018)
	var label := "拔出 %s..." % _workbench.CONNECTIONS[id][0]
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.NONE, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.03, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH | Btn.PRESS, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.PINCH | Btn.PRESS, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, pulled.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1)


func _queue_remove_mount(id: StringName) -> void:
	var pose: Transform3D = _workbench.slot_nodes[id].model.global_transform
	var spec := Profiles.part(id, _workbench.parts[id].size)
	var right := pose * Transform3D(Profiles.grip_frame(id, 0), spec.pads[0])
	var left := pose * Transform3D(Profiles.grip_frame(id, 1), spec.pads[1]) if spec.dual else PARK_LEFT
	var left_button := Btn.GRIP if spec.dual else Btn.NONE
	var label := "取下%s…" % _workbench.parts[id].label
	_push_step(left, Btn.NONE, right, Btn.NONE, REACH_TIME, 1, label)
	_push_step(left, Btn.NONE, right, Btn.GRIP, 0.0, 1, label)
	_push_step(left, left_button, right, Btn.GRIP, Glove.CONTACT_TIME, 1, label)
	var offset: Vector3 = pose.basis * spec.axis * float(spec.travel)
	_push_step(left.translated(offset) if spec.dual else left, left_button, right.translated(offset), Btn.GRIP, 0.12, 2, label)
	offset += Vector3.UP * 0.16
	_push_step(left.translated(offset) if spec.dual else left, left_button, right.translated(offset), Btn.GRIP, 0.18, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, PARK_RIGHT, Btn.NONE, WITHDRAW_TIME, 1)


func _queue_remove_gpu() -> void:
	var latch: Vector3 = _session.controls.gpu_latch_position()
	var gpu_pose: Transform3D = (_workbench.slot_nodes[&"gpu"].model as Node3D).global_transform
	var spec := Profiles.part(&"gpu", _workbench.parts[&"gpu"].size)
	var pad0 := gpu_pose * Transform3D(Profiles.grip_frame(&"gpu", 0), spec.pads[0])
	var pad1 := gpu_pose * Transform3D(Profiles.grip_frame(&"gpu", 1), spec.pads[1])
	var latch_up := Transform3D(REST_BASIS, latch)
	var latch_down := Transform3D(REST_BASIS, latch + Vector3.DOWN * 0.004)
	var label := "按住 PCIe 锁扣并拔出显卡..."

	# 1) Right hand depresses PCIe release clip
	_push_step(pad0.translated(Vector3.UP * 0.03), Btn.NONE, latch_up.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, label)
	_push_step(pad0, Btn.NONE, latch_up, Btn.NONE, 0.03, 1, label)
	_push_step(pad0, Btn.NONE, latch_up, Btn.PRESS, 0.0, 1, label)
	_push_step(pad0, Btn.NONE, latch_down, Btn.PRESS, 0.05, 1, label)
	# 2) Left hand grips GPU pad 0 while right hand holds clip depressed
	_push_step(pad0, Btn.GRIP, latch_down, Btn.PRESS, 0.0, 2, label)
	# 3) Right hand moves off clip onto GPU pad 1 and grips
	_push_step(pad0, Btn.GRIP, pad1, Btn.NONE, 0.05, 1, label)
	_push_step(pad0, Btn.GRIP, pad1, Btn.GRIP, 0.0, 2, label)
	# 4) Both hands lift GPU straight up out of PCIe slot
	_push_step(pad0.translated(Vector3.UP * 0.020), Btn.GRIP, pad1.translated(Vector3.UP * 0.020), Btn.GRIP, 0.14, 2, label)
	# 5) Release cleanly so GPU returns to desk mat
	_push_step(PARK_LEFT, Btn.NONE, pad1.translated(Vector3.UP * 0.05), Btn.NONE, 0.08, 1)


# =============================================================================
# Visual Highlight Markers & Math Helpers
# =============================================================================

func _ensure_markers() -> void:
	if is_instance_valid(_markers_root):
		return
	_markers_root = Node3D.new()
	_markers_root.name = "DesktopPrecisionMarkers"
	add_child(_markers_root)
	_dimm_slot_guide = DimmSlotGuide.new()
	_dimm_slot_guide.name = "DimmSlotGuide"
	add_child(_dimm_slot_guide)
	_dimm_slot_guide.hide()
	_part_dest_guide = PartDestGuide.new()
	_part_dest_guide.name = "PartDestGuide"
	add_child(_part_dest_guide)
	_part_dest_guide.hide()

	_hover_ring_mat = StandardMaterial3D.new()
	_hover_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hover_ring_mat.albedo_color = Color("5fe7ff")
	_hover_ring_mat.no_depth_test = true
	_hover_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hover_marker = _build_ring_marker(_hover_ring_mat, 1.0)
	_markers_root.add_child(_hover_marker)
	_hover_marker.hide()

	var dest_mat := StandardMaterial3D.new()
	dest_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dest_mat.albedo_color = Color(0.98, 0.78, 0.34, 0.85)
	dest_mat.no_depth_test = true
	dest_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_target_markers.clear()
	for i in MAX_TARGET_MARKERS:
		var marker := _build_ring_marker(dest_mat, 0.85)
		_markers_root.add_child(marker)
		marker.hide()
		_target_markers.append(marker)


func _build_ring_marker(material: StandardMaterial3D, scale_factor: float) -> Node3D:
	var root := Node3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.0085 * scale_factor
	torus.outer_radius = 0.0115 * scale_factor
	torus.rings = 24
	torus.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = material
	root.add_child(ring)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0022 * scale_factor
	dot_mesh.height = 0.0044 * scale_factor
	var dot := MeshInstance3D.new()
	dot.mesh = dot_mesh
	dot.material_override = material
	root.add_child(dot)
	return root


func _update_markers() -> void:
	if not is_instance_valid(_markers_root):
		return
	for m in _target_markers:
		m.hide()
	_hover_marker.hide()
	if _workbench.is_assessment_active():
		_dimm_slot_guide.hide()
		_part_dest_guide.hide()
		return
	if _session.dimm.accepts_slot_click() and not _hotspots.is_empty() and _hotspots[0].has("slot_start"):
		_dimm_slot_guide.target = _hotspots[0]
		_dimm_slot_guide.hovered = not _hover.is_empty()
		_dimm_slot_guide.show()
		_dimm_slot_guide.queue_redraw()
		if is_instance_valid(_part_dest_guide):
			_part_dest_guide.hide()
		return
	_dimm_slot_guide.hide()
	if is_instance_valid(_part_dest_guide):
		_part_dest_guide.hide()
	if _session.dimm.desktop_active() or (is_busy() and _pickup_id == &"") or not _drive_target.is_empty():
		return
	if (_session.part_id != &"" or _pickup_id != &"") and not _hotspots.is_empty() and _hotspots[0].has("badge") and is_instance_valid(_part_dest_guide):
		_part_dest_guide.target = _hotspots[0]
		_part_dest_guide.hovered = not _hover.is_empty() and _hover.get("kind") == _hotspots[0].get("kind")
		_part_dest_guide.show()
		_part_dest_guide.queue_redraw()

	var pulse := 1.0 + 0.14 * sin(_pulse_time * 5.2)
	var dest_idx := 0
	for h in _hotspots:
		if not h.get("is_destination", false) or dest_idx >= _target_markers.size():
			continue
		if not _hover.is_empty() and h.pos.is_equal_approx(_hover.pos):
			continue
		var marker := _target_markers[dest_idx]
		var radius_scale := clampf(float(h.get("hit_radius", 0.015)) / 0.016, 0.65, 2.8) * pulse
		marker.global_transform = Transform3D(_basis_with_y(h.get("normal", Vector3.UP)), h.pos)
		marker.scale = Vector3.ONE * radius_scale
		marker.show()
		dest_idx += 1

	if not _hover.is_empty():
		var is_blocked: bool = _hover.get("kind") == &"blocked"
		_hover_ring_mat.albedo_color = Color(0.95, 0.52, 0.36, 0.90) if is_blocked else Color(0.37, 0.93, 1.0, 0.95)
		var hover_scale := clampf(float(_hover.get("hit_radius", 0.018)) / 0.015, 0.72, 3.0) * (1.0 + 0.08 * sin(_pulse_time * 8.0))
		_hover_marker.global_transform = Transform3D(_basis_with_y(_hover.get("normal", Vector3.UP)), _hover.pos)
		_hover_marker.scale = Vector3.ONE * hover_scale
		_hover_marker.show()


static func _basis_with_z(outward: Vector3, roll := 0.0) -> Basis:
	var z := outward.normalized()
	if z.is_zero_approx():
		z = Vector3.UP
	# Match REST_BASIS when outward == Vector3.UP and roll == 0.0:
	# REST_BASIS has x=(1,0,0), y=(0,0,-1), z=(0,1,0)
	var bx: Vector3
	if absf(z.dot(Vector3.UP)) > 0.99:
		bx = Vector3.RIGHT * signf(z.y)
	else:
		bx = Vector3.UP.cross(z).normalized()
	var by := z.cross(bx).normalized()
	var base := Basis(bx, by, z)
	if not is_zero_approx(roll):
		base = Basis(z, roll) * base
	return base.orthonormalized()


static func _basis_with_y(normal: Vector3) -> Basis:
	var y := normal.normalized()
	if y.is_zero_approx():
		y = Vector3.UP
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z).orthonormalized()
