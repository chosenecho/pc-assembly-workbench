extends SceneTree

const XRAdapter := preload("res://input/xr/precision_xr.gd")
const DriverRegression := preload("res://assembly/mounts/electric_driver_regression.gd")
const Profiles := preload("res://assembly/precision_profiles.gd")
const STEP := 1.0 / 60.0
const HIGH := XRPose.XR_TRACKING_CONFIDENCE_HIGH
const LOW := XRPose.XR_TRACKING_CONFIDENCE_LOW
const PARK := Transform3D(Basis.IDENTITY, Vector3(-2.0, 1.4, 1.4))

class SimulatedXR extends XRAdapter:
	var focused := true
	var clock_ms := 1000

	func attach(session: Node3D) -> void:
		_session = session
		_create_rig(Vector3.ZERO)

	func _has_input_focus() -> bool:
		return focused

	func _now_msec() -> int:
		return clock_ms

var game: Node3D
var session: Node3D
var tools: Node3D
var adapter := SimulatedXR.new()
var trackers: Array[XRControllerTracker] = []
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func setup_trackers() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	tools = session.tools
	for name in XRAdapter.HAND_TRACKERS:
		var tracker := XRControllerTracker.new()
		tracker.name = name
		XRServer.add_tracker(tracker)
		trackers.append(tracker)
	game.add_child(adapter)
	game.precision_xr = adapter
	adapter.attach(session)
	for index in 2:
		stick(index, PARK)
	tick(4)


func run() -> void:
	adapter.contact_offset = Vector3.ZERO
	setup_trackers()
	game.installed[&"fan"] = true
	check_bindings()
	check_hand_clearance()
	for index in 2:
		stick(index, PARK)
	tick(8)
	check_analog()
	check_simple()
	finish("XR driver")


func finish(suite: String) -> void:
	adapter.stop()
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	print("%s regression: %d checks, %d failures" % [suite, checks, failures])
	quit(int(failures > 0))


func stick(index: int, pose: Transform3D, trigger := 0.0, squeeze := 0.0, direction := false, confidence := HIGH, menu := false) -> void:
	var tracker := trackers[index]
	tracker.set_pose(XRAdapter.GRIP_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_pose(XRAdapter.AIM_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_input(XRAdapter.TRIGGER, trigger)
	tracker.set_input(XRAdapter.SQUEEZE, squeeze)
	tracker.set_input(XRAdapter.DRIVER_DIRECTION, direction)
	tracker.set_input(XRAdapter.WORKBENCH_MENU, menu)


func select(index: int, pose: Transform3D, down := false, confidence := HIGH, menu := false) -> void:
	stick(index, pose, 0.0, 0.0, false, confidence, menu)
	trackers[index].set_input(XRAdapter.SIMPLE_SELECT, down)


func move_driver(index: int, destination: Transform3D, toward_screw: bool, select_profile: bool, trigger_held := false) -> void:
	for pose in DriverRegression.driver_waypoints(tools.driver.global_transform, destination, tools.driver_rest, toward_screw):
		if select_profile:
			select(index, pose, trigger_held)
		else:
			stick(index, pose, float(trigger_held), 1.0)
		tick()


func tick(frames := 1) -> void:
	for frame in frames:
		adapter.clock_ms += 17
		adapter.sample()
		session.update_hands(STEP)


func verify(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func check_hand_clearance() -> void:
	var left := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(-0.79, 0.92, 0.23))
	var poses := [left, left.translated(Vector3.RIGHT * 0.13)]
	for frame in 16:
		for side in 2:
			var pose: Transform3D = poses[side]
			stick(side, pose.translated(Vector3.UP * (15 - frame) * 0.01), 0.52 if frame >= 8 else 0.0)
		tick()
	tick(8)
	for side in 2:
		var hand: Dictionary = session.hands[side]
		verify(hand.active and hand.pinch and hand.pose.is_equal_approx(poses[side]), "XR clearance preserves both raw pinch inputs")
		verify(session.shown_hands[side]._model.visible, "Both pinching gloves are visible")

	for frame in 12:
		for side in 2:
			var pose: Transform3D = poses[side]
			stick(side, pose.translated(Vector3.DOWN * frame * 0.012), 0.52)
		tick()
	for side in 2:
		var hand: Dictionary = session.hands[side]
		var glove: Node3D = session.shown_hands[side]
		var pose: Transform3D = poses[side]
		verify(hand.pinch and hand.pose.is_equal_approx(pose.translated(Vector3.DOWN * 0.132)), "A blocked glove leaves the raw pinch and pose intact")
		verify(glove._model.visible and glove._limited, "The tabletop keeps the glove at a clear pose")

	var blocked_wrist: Array[Vector3] = []
	var last_wrist: Array[Vector3] = []
	for side in 2:
		var wrist: Vector3 = session.shown_hands[side]._model.global_position
		blocked_wrist.append(wrist)
		last_wrist.append(wrist)
	var largest_step := 0.0
	for frame in 30:
		for side in 2:
			var pose: Transform3D = poses[side]
			stick(side, pose.translated(Vector3.UP * 0.34))
		tick()
		for side in 2:
			var wrist: Vector3 = session.shown_hands[side]._model.global_position
			largest_step = maxf(largest_step, last_wrist[side].distance_to(wrist))
			last_wrist[side] = wrist
	verify(largest_step <= 0.022, "Withdrawal recovers smoothly at 60 Hz (largest step %.2f mm)" % (largest_step * 1000.0))
	for side in 2:
		var glove: Node3D = session.shown_hands[side]
		verify(glove._model.visible and not glove._limited and last_wrist[side].y - blocked_wrist[side].y > 0.08, "The glove reaches the distant clear pose after release")
		trackers[side].invalidate_pose(XRAdapter.GRIP_POSE)
		trackers[side].invalidate_pose(XRAdapter.AIM_POSE)
	tick(75)
	for side in 2:
		verify(not session.hands[side].active and not session.shown_hands[side]._model.visible, "Tracking loss clears the pose and rendered glove")


func check_bindings() -> void:
	var map := load(ProjectSettings.get_setting("xr/openxr/default_action_map")) as OpenXRActionMap
	var expected := {
		"/interaction_profiles/oculus/touch_controller": [["y", "b"], ["x", "a"]],
		"/interaction_profiles/valve/index_controller": [["b", "b"], ["a", "a"]],
		XRAdapter.SIMPLE_PROFILE: [["", ""], ["menu", "menu"]],
	}
	for profile: OpenXRInteractionProfile in map.interaction_profiles:
		var paths: Array = expected[profile.interaction_profile_path]
		for action_index in paths.size():
			var action := XRAdapter.DRIVER_DIRECTION if action_index == 0 else XRAdapter.WORKBENCH_MENU
			var found: Array[String] = []
			var wanted: Array[String] = []
			for binding: OpenXRIPBinding in profile.bindings:
				if binding.action.resource_name == action:
					found.append(binding.binding_path)
			for index in 2:
				var button: String = paths[action_index][index]
				if not button.is_empty():
					var side := "left" if index == 0 else "right"
					wanted.append("/user/hand/%s/input/%s/click" % [side, button])
			verify(found == wanted, "%s binds %s independently" % [profile.interaction_profile_path, action])


func target_pose(target: RefCounted) -> Transform3D:
	var basis := Basis.looking_at(-target.outward(), Vector3.UP)
	return Transform3D(basis, target.contact_point() - basis * tools.DRIVER_TIP_OFFSET)


func check_analog() -> void:
	var rest: Transform3D = tools.driver_rest
	var target: RefCounted = tools.mount_fasteners[&"fan"][0]
	stick(1, rest, 1.0, 1.0)
	tick()
	verify(tools.driver_hand == 1 and not tools.driver_reverse, "Squeeze picks up the driver in forward")
	move_driver(1, target_pose(target), true, false, true)
	stick(1, target_pose(target), 1.0, 1.0)
	tick(12)
	verify(is_zero_approx(target.depth), "Trigger held during pickup must be released before operation")
	stick(1, target_pose(target), 0.0, 1.0)
	tick()
	stick(1, target_pose(target), 0.0, 1.0, true)
	tick(4)
	verify(tools.driver_reverse, "Holding the direction button changes direction once")
	stick(1, target_pose(target), 0.0, 1.0)
	tick()
	stick(1, target_pose(target), 0.0, 1.0, true)
	tick()
	verify(not tools.driver_reverse, "A fresh direction edge switches back to forward")
	stick(1, target_pose(target), 1.0, 1.0)
	tick(12)
	verify(tools.driver_running and target.depth > 0.0, "Squeeze and a fresh trigger start the real motor")
	stick(1, target_pose(target), 0.6, 1.0, true)
	tick()
	verify(tools.driver_running and not tools.driver_reverse, "Trigger hysteresis sustains operation and ignores direction while running")
	var before: float = target.depth
	stick(1, target_pose(target), 1.0, 1.0, true, LOW)
	tick(3)
	verify(tools.driver_hand == 1 and not tools.driver_running and is_equal_approx(target.depth, before), "Brief loss stops the motor and keeps the grip")
	stick(1, target_pose(target), 1.0, 1.0, true)
	tick(12)
	verify(not tools.driver_reverse and is_equal_approx(target.depth, before), "Held trigger and direction stay blocked after tracking recovers")
	stick(1, target_pose(target), 0.0, 1.0)
	tick()
	stick(1, target_pose(target), 0.0, 1.0, true)
	tick()
	stick(1, target_pose(target), 1.0, 1.0)
	tick(12)
	verify(tools.driver_reverse and target.depth < before, "Release and fresh input permit reverse operation")
	adapter.focused = false
	tick()
	verify(tools.driver_hand == -1 and not tools.driver_running, "Losing OpenXR focus cuts the motor and returns the tool")
	adapter.focused = true
	stick(1, rest, 1.0, 1.0, true)
	tick(12)
	verify(tools.driver_hand == -1, "Holding all controls through focus regain never picks up the tool")
	stick(1, PARK)
	tick()


func check_simple() -> void:
	for tracker in trackers:
		tracker.profile = XRAdapter.SIMPLE_PROFILE
	var rest: Transform3D = tools.driver_rest
	var target: RefCounted = tools.mount_fasteners[&"fan"][1]
	for index in 2:
		select(index, PARK)
	tick()
	select(0, rest, true)
	tick(12)
	verify(tools.driver_hand == 0 and not session.hands[0].press, "Simple pickup consumes Select through release")
	select(0, rest)
	tick()
	verify(tools.driver_hand == 0 and session.hands[0].grip, "Releasing pickup Select latches the driver's grip")
	move_driver(0, target_pose(target), true, true)
	select(0, target_pose(target), true)
	tick(12)
	verify(tools.driver_running and target.depth > 0.0, "A fresh Select hold operates the driver")
	select(0, target_pose(target))
	tick()
	verify(tools.driver_hand == 0 and not tools.driver_running, "Releasing Select stops the motor and keeps the tool held")
	var rocker: Vector3 = tools.driver_rocker_position()
	var aim := Transform3D(Basis.IDENTITY, rocker + Vector3.UP * 0.10 + Vector3.BACK * 0.15)
	select(1, aim, true)
	tick()
	verify(not tools.driver_reverse and session.hands[1].press, "A free Select misses the rocker and retains ordinary interactions")
	select(1, aim)
	tick()
	aim.origin.y -= 0.10
	select(1, aim.translated(Vector3.RIGHT * 0.1), true)
	trackers[1].set_pose(XRAdapter.AIM_POSE, aim, Vector3.ZERO, Vector3.ZERO, HIGH)
	tick(4)
	verify(tools.driver_reverse and not session.hands[1].press and not session.hands[1].grip, "The aiming hand consumes Select and changes direction once")
	select(1, PARK)
	select(0, target_pose(target), true)
	tick(8)
	verify(tools.driver_running, "The motor is running before the menu captures input")
	select(1, PARK, false, HIGH, true)
	tick()
	verify(adapter.is_workbench_menu_open() and not tools.driver_running and tools.driver_hand == 0, "Simple menu interrupts the motor and preserves the latch")
	var interrupted: float = target.depth
	select(1, PARK)
	tick()
	select(1, PARK, false, HIGH, true)
	tick()
	select(1, PARK)
	tick(12)
	verify(not tools.driver_running and is_equal_approx(target.depth, interrupted), "Held Select cannot restart immediately after closing the menu")
	select(0, target_pose(target))
	tick()
	move_driver(0, rest, false, true)
	select(0, rest, true)
	tick()
	verify(tools.driver_hand == 0 and not tools.driver_running, "Pressing Select over the mat prepares to stow")
	move_driver(0, PARK, false, true, true)
	select(0, PARK)
	tick()
	verify(tools.driver_hand == 0, "Leaving the tool mat before release cancels the stow gesture")
	move_driver(0, rest, false, true)
	select(0, rest, true)
	tick()
	select(0, rest)
	tick()
	verify(tools.driver_hand == -1 and tools.driver.global_transform.is_equal_approx(rest), "Releasing Select over the mat stows the tool")

	select(1, rest, true)
	tick()
	move_driver(1, target_pose(target), true, true)
	select(1, target_pose(target), true)
	tick(12)
	verify(tools.driver_hand == 1 and tools.driver_running, "The opposite Simple hand can pick up and operate the driver")
	game.powered = true
	tick()
	verify(not tools.driver_running, "Powering the workbench cuts the motor")
	var stopped: float = target.depth
	game.powered = false
	tick(12)
	verify(tools.driver_hand == 1 and is_equal_approx(target.depth, stopped), "Select remains blocked until release after powered state")
	select(1, target_pose(target), false, LOW)
	tick(20)
	verify(tools.driver_hand == -1 and tools.driver.global_transform.is_equal_approx(rest), "Sustained Simple tracking loss clears the latch and stows the driver")
	select(1, rest, true)
	tick(12)
	verify(tools.driver_hand == -1, "Select held during tracking recovery cannot pick up again")

	var cpu: Node3D = game.source_nodes[&"cpu"].model
	var profile := Profiles.part(&"cpu", game.parts[&"cpu"].size)
	var cpu_pose := Transform3D(Basis.IDENTITY, cpu.global_transform * profile.pads[0])
	select(0, cpu_pose, true)
	tick()
	verify(session.part_id == &"cpu" and session.primary == 0, "Simple Select still picks up an unrelated workbench part")
	select(0, PARK)
	tick()
	verify(session.primary == -1, "Simple Select releases other parts without a screwdriver latch")
