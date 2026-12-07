extends Node3D

const HAND_TRACKERS: Array[StringName] = [&"left_hand", &"right_hand"]
const ACTION_SET := "precision_input"
const GRIP_POSE := &"grip_pose"
const AIM_POSE := &"aim_pose"
const TRIGGER := &"trigger"
const SQUEEZE := &"squeeze"
const SIMPLE_SELECT := &"simple_select"
const SIMPLE_PROFILE := "/interaction_profiles/khr/simple_controller"
const DRIVER_DIRECTION := &"driver_direction"
const HAPTIC := "haptic"
const WORKBENCH_MENU := &"workbench_menu"
const WorkOrder := preload("res://workbench/work_order.gd")
const MenuScene := preload("res://input/xr/precision_xr_menu.tscn")
const ChestHolster := preload("res://input/xr/xr_chest_holster.gd")
const PINCH_THRESHOLDS := Vector2(0.48, 0.32)
const GRIP_THRESHOLDS := Vector2(0.56, 0.38)
const PRESS_THRESHOLDS := Vector2(0.72, 0.52)

const LOSS_GRACE_MS := 250
const RECOVERY_MS := 34
const MENU_HOLD_MS := 650
const ROCKER_AIM_RADIUS := 0.015
const ROCKER_AIM_RANGE := 0.45

enum Tracking { ABSENT, FROZEN, LIVE }
enum SelectUse { DEFAULT, PICKUP, STOW, CONSUMED }

class HandInput:
	var tracking := Tracking.ABSENT
	var lost_since := -1
	var reliable_since := -1
	var palm := Transform3D.IDENTITY
	var trigger := 0.0
	var squeeze := 0.0
	var pinch := false
	var grip := false
	var press := false
	var wait_for_release := true
	var menu_down := false
	var menu_armed := false
	var confirm_armed := false
	var aim_origin := Vector3.ZERO
	var simple_profile := false
	var simple_select := false
	var select_armed := false
	var select_use := SelectUse.DEFAULT
	var direction_down := false
	var direction_armed := false
	var driver_wait_for_release := true

	func interrupt_driver() -> void:
		driver_wait_for_release = true
		direction_armed = false
		select_armed = false
		if select_use != SelectUse.DEFAULT:
			select_use = SelectUse.CONSUMED

	func clear_buttons() -> void:
		pinch = false
		grip = false
		press = false
		wait_for_release = true
		interrupt_driver()
		select_use = SelectUse.DEFAULT

# From the center of the controller grip, expressed in the index-finger aim frame.
@export var contact_offset := Vector3(0.0, -0.012, -0.075)

var _session: Node3D
var _interface: OpenXRInterface
var _viewport: Viewport
var _origin: XROrigin3D
var _camera: XRCamera3D
var _chest_holster: Node3D
var _menu: Node3D
var _menu_hand := -1
var _menu_since := 0
var _pressed_in_manual := false
var _long_press_used := false
var _scene_release_mask := 0
var _inspection := 0
var _inspection_mark: Label3D
var _mount_target: Label3D
var _controllers: Array[XRController3D] = []
var _hands: Array[HandInput] = [HandInput.new(), HandInput.new()]
var _floor_point := Vector3.ZERO
var _recenter_requested := false
var _previous_camera: Camera3D
var _previous_use_xr := false
var _previous_world_scale := 1.0
var _previous_world_origin := Transform3D.IDENTITY


func start(session: Node3D, at: Vector3) -> bool:
	if _origin != null:
		return _session == session and _interface.is_initialized()
	if not is_inside_tree() or not is_instance_valid(session) or not session.is_inside_tree():
		return false
	if session.get_viewport() != get_viewport() or not session.has_method(&"set_hand") or not session.has_method(&"freeze_hand"):
		return false
	if not session.has_method(&"set_driver_input"):
		return false

	var openxr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if openxr == null or not openxr.is_initialized() or XRServer.primary_interface != openxr:
		return false
	if not ProjectSettings.get_setting("xr/shaders/enabled") or not openxr.is_action_set_active(ACTION_SET):
		return false

	_session = session
	_interface = openxr
	_viewport = get_viewport()
	_previous_camera = _viewport.get_camera_3d()
	_previous_use_xr = _viewport.use_xr
	_previous_world_scale = XRServer.world_scale
	_previous_world_origin = XRServer.get_world_origin()
	_floor_point = at
	_recenter_requested = true

	_create_rig(at)
	_viewport.use_xr = true
	if is_instance_valid(_session) and is_instance_valid(_session.tools):
		_session.tools.chest_holster = _chest_holster
	if session.has_signal(&"feedback"):
		session.connect(&"feedback", _on_feedback)
	return true


func _create_rig(at: Vector3) -> void:
	_origin = XROrigin3D.new()
	_origin.name = "PrecisionXROrigin"
	_origin.top_level = true
	_origin.transform = Transform3D(Basis.IDENTITY, at)
	var camera := XRCamera3D.new()
	camera.name = "HeadsetCamera"
	_camera = camera
	_origin.add_child(camera)
	_chest_holster = ChestHolster.new()
	_chest_holster.setup()
	_origin.add_child(_chest_holster)
	_menu = MenuScene.instantiate() as Node3D
	camera.add_child(_menu)
	_inspection_mark = _menu.get_node("InspectionMark") as Label3D
	_inspection_mark.owner = null
	_inspection_mark.reparent(_origin, false)
	_mount_target = _menu.get_node("MountTarget") as Label3D
	_mount_target.owner = null
	_mount_target.reparent(_origin, false)
	for tracker: StringName in HAND_TRACKERS:
		var controller := XRController3D.new()
		controller.name = "LeftController" if tracker == HAND_TRACKERS[0] else "RightController"
		controller.tracker = tracker
		controller.pose = GRIP_POSE
		_origin.add_child(controller)
		_controllers.append(controller)

	add_child(_origin)
	_origin.current = true
	_origin.world_scale = 1.0
	camera.make_current()


func sample() -> void:
	if _origin == null or not is_instance_valid(_session):
		return
	if not _has_input_focus():
		_clear_hands()
		return
	if _recenter_requested:
		_recenter_requested = not _align_to_head()
		_clear_hands()
		return
	_update_chest_holster()
	var now := _now_msec()
	for index in _controllers.size():
		_read_hand(_hands[index], _controllers[index], now)
	var menu_input := _update_menu(now)
	var tools: Node3D = _session.tools
	var driver_hand: int = tools.driver_hand
	var allows_driver: bool = not (_session.game.powered or _session.game.service_wiring_xr or _session.game.front_io.is_active())
	_update_mount_target(allows_driver and not menu_input and _scene_release_mask == 0)
	var toggle_driver := false
	for index in _controllers.size():
		var hand := _hands[index]
		if hand.tracking == Tracking.ABSENT or (hand.tracking == Tracking.LIVE and hand.trigger < PINCH_THRESHOLDS.y):
			_scene_release_mask &= ~(1 << index)
		var menu_captures := menu_input or (_scene_release_mask & (1 << index)) != 0
		if not allows_driver or menu_captures or hand.tracking != Tracking.LIVE:
			hand.interrupt_driver()
		else:
			if hand.trigger < PRESS_THRESHOLDS.y:
				hand.driver_wait_for_release = false
			elif index != driver_hand and _button_state(hand.trigger, hand.press, PRESS_THRESHOLDS):
				hand.driver_wait_for_release = true
			if _sample_driver_controls(index, driver_hand):
				toggle_driver = true
		if menu_captures and hand.tracking != Tracking.ABSENT:
			_session.freeze_hand(index)
		else:
			_publish_hand(index, driver_hand, allows_driver)
	for index in _controllers.size():
		var hand := _hands[index]
		var enabled := not hand.driver_wait_for_release
		_session.set_driver_input(index, -1, enabled and toggle_driver and index == driver_hand, enabled)
	if driver_hand >= 0 and _hands[driver_hand].driver_wait_for_release:
		tools.suspend_driver()


func _update_mount_target(visible_on_bench: bool) -> void:
	if not visible_on_bench or not _session.guides_visible or _session.pending_removal:
		_mount_target.hide()
		return
	var game: Node3D = _session.game
	if _session.controls.cooler_fan_held():
		var removing := not bool(game.cooler_fan_removed)
		_mount_target.global_position = _session.controls.cooler_fan_grip_position(removing) + Vector3.UP * 0.035
		_mount_target.text = "NF-A15 暂存位\n将扇框平放后松手。" if removing else "NH-D15S 双塔中央\n翻正扇框，竖直放到底再松手。"
		_mount_target.modulate = Color("a3e4c6")
		_mount_target.show()
		return
	var id: StringName = _session.part_id
	if id == &"":
		_mount_target.hide()
		return
	var issue := WorkOrder.held_part_issue(game, id)
	var instruction := issue
	if instruction.is_empty():
		if id in [&"ram_a", &"ram_b"]:
			instruction = "双手握住两端，转动内存对准缺口，再同时扣扳机压入。"
		elif id == &"psu":
			instruction = WorkOrder.PRECISE_INSTALL[id]
		elif WorkOrder.CASE_MOUNT_LABELS.has(id):
			instruction = "抬高越过机箱边框，从敞开侧放入后沿安装轴对位。"
	_mount_target.text = str(game.parts[id].socket)
	if not instruction.is_empty():
		_mount_target.text += "\n" + instruction
	_mount_target.modulate = Color("a3e4c6") if issue.is_empty() else Color("ffcd86")
	_mount_target.global_position = _session.mount_pose().origin + Vector3.UP * 0.035
	_mount_target.show()


func _now_msec() -> int:
	return Time.get_ticks_msec()


func _update_chest_holster() -> void:
	if not is_instance_valid(_chest_holster) or _origin == null:
		return
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var head_pose := _tracked_pose(head, &"default")
	if head_pose != null:
		var world_head := _origin.global_transform * head_pose.get_adjusted_transform()
		_chest_holster.update_from_head(world_head)
	elif is_instance_valid(_camera):
		_chest_holster.update_from_head(_camera.global_transform)


func recenter() -> void:
	if _origin != null:
		_recenter_requested = true


func stop() -> void:
	if _origin == null:
		return
	if is_instance_valid(_session):
		if is_instance_valid(_session.tools):
			_session.tools.chest_holster = null
			_session.tools.driver_holstered = false
		if _session.has_signal(&"feedback") and _session.is_connected(&"feedback", _on_feedback):
			_session.disconnect(&"feedback", _on_feedback)
		_clear_hands()
	if is_instance_valid(_viewport):
		_viewport.use_xr = _previous_use_xr
	if is_instance_valid(_previous_camera) and _previous_camera.is_inside_tree():
		_previous_camera.make_current()
	if _origin.is_inside_tree():
		remove_child(_origin)
	_origin.queue_free()
	XRServer.world_scale = _previous_world_scale
	XRServer.set_world_origin(_previous_world_origin)

	_origin = null
	_camera = null
	_chest_holster = null
	_menu = null
	_controllers.clear()
	_session = null
	_interface = null
	_viewport = null
	_previous_camera = null
	_recenter_requested = false


func _exit_tree() -> void:
	stop()


func _has_input_focus() -> bool:
	return (
		_interface.is_initialized()
		and _interface.get_session_state() == OpenXRInterface.SESSION_STATE_FOCUSED
	)


func _tracked_pose(tracker: XRPositionalTracker, pose_name: StringName) -> XRPose:
	if tracker == null:
		return null
	var pose := tracker.get_pose(pose_name)
	if pose == null or not pose.has_tracking_data or pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_HIGH:
		return null
	return pose


func _align_to_head() -> bool:
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var head_pose := _tracked_pose(head, &"default")
	if head_pose == null:
		return false
	var local_head := head_pose.get_adjusted_transform()
	if not local_head.is_finite():
		return false
	var forward := -local_head.basis.z
	forward.y = 0.0
	if not forward.is_finite() or forward.length_squared() < 0.001:
		return false
	var yaw_correction := Basis.looking_at(forward.normalized(), Vector3.UP).inverse()
	var horizontal_head := Vector3(local_head.origin.x, 0.0, local_head.origin.z)
	_origin.global_transform = Transform3D(yaw_correction, _floor_point - yaw_correction * horizontal_head)
	_origin.force_update_transform()
	return true


func _read_hand(hand: HandInput, controller: XRController3D, now: int) -> void:
	# The grace deadline also applies when the first returning sample arrives late.
	if hand.tracking == Tracking.FROZEN and now - hand.lost_since >= LOSS_GRACE_MS:
		hand.tracking = Tracking.ABSENT
		hand.reliable_since = -1
		hand.clear_buttons()
	var tracker := XRServer.get_tracker(controller.tracker) as XRPositionalTracker
	var grip_pose := _tracked_pose(tracker, GRIP_POSE)
	var aim_pose := _tracked_pose(tracker, AIM_POSE)
	if grip_pose == null or aim_pose == null:
		_mark_lost(hand, now)
		return
	var aim := aim_pose.get_adjusted_transform()
	var center := grip_pose.get_adjusted_transform().origin
	if not aim.is_finite() or aim.basis.determinant() < 0.001 or not center.is_finite():
		_mark_lost(hand, now)
		return
	if hand.tracking != Tracking.LIVE:
		if hand.reliable_since < 0:
			hand.reliable_since = now
		if now - hand.reliable_since < RECOVERY_MS:
			return
	hand.tracking = Tracking.LIVE
	var pointer_basis := aim.basis.orthonormalized()
	hand.palm = _origin.global_transform * Transform3D(pointer_basis, center + pointer_basis * contact_offset)
	hand.aim_origin = _origin.to_global(aim.origin)
	var simple_profile := tracker.profile == SIMPLE_PROFILE
	if simple_profile != hand.simple_profile:
		hand.interrupt_driver()
	hand.simple_profile = simple_profile
	hand.simple_select = controller.is_button_pressed(SIMPLE_SELECT)
	var select := 1.0 if hand.simple_select else 0.0
	hand.trigger = maxf(controller.get_float(TRIGGER), select)
	hand.squeeze = maxf(controller.get_float(SQUEEZE), select)
	hand.direction_down = controller.is_button_pressed(DRIVER_DIRECTION)
	hand.menu_down = controller.is_button_pressed(WORKBENCH_MENU)


func is_manual_menu_open() -> bool:
	return is_instance_valid(_menu) and _menu.visible and _menu.manual_open()


func is_workbench_menu_open() -> bool:
	return is_instance_valid(_menu) and (_menu.visible or _inspection != 0 or _scene_release_mask != 0)


## Called after the last physical wiring action, while its trigger may still be held.
func open_service_desk() -> void:
	if not is_instance_valid(_menu) or not is_instance_valid(_session):
		return
	_end_inspection()
	_disarm_confirm()
	_menu.open_service_desk(_session.game)


func _consume_held_triggers() -> void:
	for index in _hands.size():
		var hand := _hands[index]
		if hand.tracking != Tracking.ABSENT and hand.trigger >= PINCH_THRESHOLDS.y:
			_scene_release_mask |= 1 << index


## The first down edge opens the original alignment prompt immediately. Only a
## continuous, tracked hold takes the other path. Both profiles with analog
## triggers and KHR Simple controllers navigate with the same two buttons.
func _update_menu(now: int) -> bool:
	var pressed := -1
	var confirm := -1
	for index in _hands.size():
		var hand := _hands[index]
		if hand.tracking != Tracking.LIVE:
			hand.menu_armed = false
			hand.confirm_armed = false
			if _menu_hand == index:
				_menu_hand = -1
			continue
		if hand.menu_down and hand.menu_armed:
			pressed = index
		hand.menu_armed = not hand.menu_down
		if not hand.menu_down and hand.trigger < PINCH_THRESHOLDS.y:
			hand.confirm_armed = true
		elif hand.confirm_armed and hand.trigger >= PRESS_THRESHOLDS.x:
			hand.confirm_armed = false
			confirm = index

	if _menu_hand < 0 and pressed >= 0:
		_menu_hand = pressed
		_menu_since = now
		_long_press_used = false
		_pressed_in_manual = is_manual_menu_open()
		if not _pressed_in_manual:
			_end_inspection()
			if _menu.visible:
				_menu.hide()
				_consume_held_triggers()
			else:
				_menu.open_alignment(_session.game)
		_disarm_confirm()
		return true
	if _menu_hand >= 0:
		var confirming_alignment := confirm >= 0 and confirm != _menu_hand and _menu.visible and not is_manual_menu_open()
		if _hands[_menu_hand].menu_down and not confirming_alignment:
			if not _long_press_used and now - _menu_since >= MENU_HOLD_MS:
				_long_press_used = true
				if _pressed_in_manual:
					_menu.hide()
					_consume_held_triggers()
				elif _session.game.service_wiring_xr:
					_session.game.leave_service_wiring_xr()
					open_service_desk()
				else:
					_menu.open_reader(_session.game)
				_disarm_confirm()
			return true
		if not _long_press_used and _pressed_in_manual and is_manual_menu_open():
			_menu.next_choice()
		elif not _menu.visible:
			_consume_held_triggers()
		_menu_hand = -1
	if _inspection != 0:
		_update_inspection(confirm)
		return true
	if confirm >= 0 and _menu.visible:
		if is_manual_menu_open():
			var visit: int = _menu.confirm()
			if visit != 0:
				_consume_held_triggers()
				if visit > 0:
					_begin_inspection(visit)
		else:
			_menu.hide()
			recenter()
		_disarm_confirm()
		return true
	return _menu.visible


func _disarm_confirm() -> void:
	for hand in _hands:
		hand.confirm_armed = false


func _begin_inspection(number: int) -> void:
	_inspection = number
	var target: Vector3 = _session.game.manual_training.inspection_target(number)
	_inspection_mark.global_position = target + Vector3.UP * 0.065
	_inspection_mark.show()


func _update_inspection(confirm: int) -> void:
	var target: Vector3 = _session.game.manual_training.inspection_target(_inspection)
	var aimed := false
	for index in _hands.size():
		var hand := _hands[index]
		if hand.tracking != Tracking.LIVE:
			continue
		var offset := target - hand.palm.origin
		var ray := -hand.palm.basis.z
		var along := ray.dot(offset)
		if offset.length() > 0.075 and (along < 0.0 or (offset - ray * along).length() > 0.075):
			continue
		aimed = true
		if index == confirm:
			var number := _inspection
			_end_inspection()
			_consume_held_triggers()
			_session.game.observe_manual_step(number)
			return
	_inspection_mark.text = "已指向标记 · 扣扳机 / 选择键" if aimed else "指向此处 · 观察实物"


func _end_inspection() -> void:
	_inspection = 0
	_inspection_mark.hide()


func _mark_lost(hand: HandInput, now: int) -> void:
	hand.reliable_since = -1
	if hand.tracking == Tracking.LIVE:
		hand.tracking = Tracking.FROZEN
		hand.lost_since = now


## Route one Select gesture and report any direction edge for the current owner.
func _sample_driver_controls(index: int, driver_hand: int) -> bool:
	var hand := _hands[index]
	var direction_edge := hand.direction_down and hand.direction_armed
	hand.direction_armed = not hand.direction_down
	if not hand.simple_profile:
		return index == driver_hand and direction_edge

	var select_edge := hand.simple_select and hand.select_armed
	hand.select_armed = not hand.simple_select
	if not select_edge:
		return false
	var tools: Node3D = _session.tools
	if driver_hand == index:
		if tools.can_dock_driver(hand.palm):
			hand.select_use = SelectUse.STOW
		return false
	if _session.hand_busy(index) or tools.occupied(index):
		return false
	if driver_hand < 0:
		if hand.palm.origin.distance_to(tools.driver.global_position) < tools.driver_pick_radius():
			hand.select_use = SelectUse.PICKUP
		return false
	if _aims_at_driver_rocker(hand, driver_hand):
		hand.select_use = SelectUse.CONSUMED
		return true
	return false


func _aims_at_driver_rocker(hand: HandInput, driver_hand: int) -> bool:
	var owner := _hands[driver_hand]
	if owner.tracking != Tracking.LIVE or not owner.simple_profile:
		return false
	var tools: Node3D = _session.tools
	# The fasteners tick follows this sample. Aim at the current grip pose.
	var rocker_local: Vector3 = tools.driver.to_local(tools.driver_rocker_position())
	var offset := owner.palm * rocker_local - hand.aim_origin
	var ray := -hand.palm.basis.z
	var along := ray.dot(offset)
	return along >= 0.0 and along <= ROCKER_AIM_RANGE and (offset - ray * along).length() <= ROCKER_AIM_RADIUS


func _publish_hand(index: int, driver_hand: int, allows_driver: bool) -> void:
	var hand := _hands[index]
	if hand.tracking == Tracking.FROZEN:
		_session.freeze_hand(index)
		return
	if hand.tracking == Tracking.ABSENT:
		_session.set_hand(index, Transform3D.IDENTITY, false, false, false, false)
		return
	if hand.wait_for_release:
		hand.wait_for_release = hand.trigger >= PINCH_THRESHOLDS.y or hand.squeeze >= GRIP_THRESHOLDS.y
	else:
		hand.pinch = _button_state(hand.trigger, hand.pinch, PINCH_THRESHOLDS)
		hand.grip = _button_state(hand.squeeze, hand.grip, GRIP_THRESHOLDS)
		hand.press = _button_state(hand.trigger, hand.press, PRESS_THRESHOLDS)
	var pinch := hand.pinch
	var grip := hand.grip
	var press := hand.press
	if allows_driver and hand.simple_profile:
		if index == driver_hand:
			pinch = false
			var stowing: bool = hand.select_use == SelectUse.STOW and not hand.simple_select and _session.tools.can_dock_driver(hand.palm)
			grip = not stowing
			press = hand.press and hand.select_use == SelectUse.DEFAULT
		elif hand.select_use != SelectUse.DEFAULT:
			pinch = false
			grip = hand.grip and hand.select_use == SelectUse.PICKUP
			press = false
	if not hand.simple_select:
		hand.select_use = SelectUse.DEFAULT
	if index == driver_hand and hand.driver_wait_for_release:
		press = false
	_session.set_hand(index, hand.palm, pinch, grip, press, true)


func _button_state(value: float, held: bool, thresholds: Vector2) -> bool:
	return value >= (thresholds.y if held else thresholds.x)


func _clear_hands() -> void:
	_mount_target.hide()
	_menu.hide()
	_end_inspection()
	_menu_hand = -1
	_scene_release_mask = 0
	for index in HAND_TRACKERS.size():
		var hand := _hands[index]
		hand.tracking = Tracking.ABSENT
		hand.reliable_since = -1
		hand.menu_armed = false
		hand.confirm_armed = false
		hand.clear_buttons()
		_session.set_hand(index, Transform3D.IDENTITY, false, false, false, false)
		_session.set_driver_input(index, -1, false, false)
	if is_instance_valid(_session.tools):
		_session.tools.suspend_driver()


func _on_feedback(hand_index: int, strength: float) -> void:
	if hand_index < 0 or hand_index >= _controllers.size() or _recenter_requested or not _has_input_focus():
		return
	if _hands[hand_index].tracking != Tracking.LIVE:
		return
	if not is_finite(strength) or strength <= 0.0:
		return
	var controller := _controllers[hand_index]
	var tracker := XRServer.get_tracker(controller.tracker) as XRPositionalTracker
	if _tracked_pose(tracker, GRIP_POSE) == null or _tracked_pose(tracker, AIM_POSE) == null:
		return
	var amount := clampf(strength, 0.0, 1.0)
	controller.trigger_haptic_pulse(HAPTIC, 0.0, lerpf(0.12, 0.70, amount), lerpf(0.025, 0.075, amount), 0.0)


## P1: Two-handed VR physical chassis carry via shared PhysicsGrabber PD controller.
func sync_vr_chassis_grab(physics_world: Node) -> bool:
	if not is_instance_valid(physics_world) or not is_instance_valid(_session):
		return false
	if _session.part_id != &"" or _session.cable_id != &"" or _session.tools.driver_hand >= 0:
		return false
	var h0 := _hands[0]
	var h1 := _hands[1]
	var both_live := h0.tracking == Tracking.LIVE and h1.tracking == Tracking.LIVE
	var both_grip := both_live and h0.grip and h1.grip
	if both_grip:
		var mid := h0.palm.origin.lerp(h1.palm.origin, 0.5)
		var span := h1.palm.origin - h0.palm.origin
		if not physics_world.chassis_grabbed:
			var d := mid.distance_to(physics_world.chassis_body.global_position)
			if d <= 0.38 and span.length() >= 0.16:
				physics_world.begin_chassis_drag()
		if physics_world.chassis_grabbed:
			var right_dir := span.normalized() if span.length() > 0.05 else Vector3.RIGHT
			var avg_up := (h0.palm.basis.y + h1.palm.basis.y).normalized()
			if avg_up.length_squared() < 0.01:
				avg_up = Vector3.UP
			var fwd := right_dir.cross(avg_up).normalized()
			var up := fwd.cross(right_dir).normalized()
			var target_tf := Transform3D(Basis(right_dir, up, fwd).orthonormalized(), mid)
			physics_world.set_chassis_drag_pose(target_tf)
			return true
	elif physics_world.chassis_grabbed:
		physics_world.release_chassis_drag(Vector3.ZERO)
	return false
