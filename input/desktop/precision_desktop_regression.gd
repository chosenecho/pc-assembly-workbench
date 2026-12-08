extends SceneTree

## Run with Godot --headless --path . --script res://input/desktop/precision_desktop_regression.gd.
const Main := preload("res://workbench/main.tscn")
const Desktop := preload("res://input/desktop/precision_desktop.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const STEP := 1.0 / 60.0

var bench: Node3D
var desktop: Desktop
var tools: Fasteners
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	bench = Main.instantiate()
	root.add_child(bench)
	bench.set_physics_process(false)
	if not bench.training_ready:
		printerr("Desktop workbench failed to initialize")
		quit(1)
		return
	desktop = bench.precision_desktop
	tools = bench.precision.tools
	bench.installed[&"board"] = true
	for index in 2:
		var screw: BoardScrew = bench.screw_instances[index]
		screw.seat(bench.screw_targets[index].global_position)
		bench.occupied_screw_holes[index] = screw
	bench.refresh_parts()
	var target := tools._board_entry(0, bench.screw_instances[0])
	var other := tools._board_entry(1, bench.screw_instances[1])
	var home := _aim_at(tools.driver_rest.origin)
	_left(true, home)
	_left(false, home)
	_ticks(55)
	_expect(tools.driver_hand == 1, "Left-click picks up the driver")

	var cursor := _aim_at(target.contact_point())
	_left(true, cursor)
	_left(false, cursor)
	_ticks(20)
	_expect(target.depth == 0.0, "A tap on the screw does not start the motor")
	_left(true, cursor)
	_ticks(10)
	_expect(not bench.precision.hands[1].press and target.depth == 0.0, "Alignment precedes switch press")
	# A blocked direct approach may add lift, transfer and descent segments.
	for frame in 90:
		_ticks(1)
		if tools.driver_running and target.depth > 0.0:
			break
	_expect(target.depth > 0.0 and tools.driver_running and desktop.readout().contains("正转"), "Held click starts forward motor")
	var aligned_pose: Transform3D = bench.precision.hands[1].pose
	var bit := tools.driver.global_transform * Fasteners.DRIVER_TIP_OFFSET
	_expect(bit.distance_to(target.contact_point()) < 0.0001, "Bit follows the moving screw head")
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_camera_3d().unproject_position(other.contact_point())
	desktop.handle_input(motion)
	_ticks(8)
	_expect(other.depth == 0.0 and tools.contact == target, "Moving the cursor keeps the pressed target locked")
	var partial := target.depth
	var pressed_pose: Transform3D = bench.precision.hands[1].pose
	_expect(pressed_pose.basis.is_equal_approx(aligned_pose.basis), "The motor turns while the virtual wrist stays aligned")
	desktop._input(_mouse(MOUSE_BUTTON_LEFT, false, cursor))
	_ticks(6)
	var withdrawn: Transform3D = bench.precision.hands[1].pose
	_expect(target.depth == partial and not tools.driver_running, "Release consumed by GUI still stops the motor")
	_expect(withdrawn.is_equal_approx(pressed_pose.translated(pressed_pose.basis.z * 0.008)), "Release withdraws 8 mm on the screw axis")

	_left(true, cursor)
	_ticks(27)
	_expect(target.depth > partial and tools.driver_running, "Fresh press resumes tightening")
	bench.toggle_comfort_settings()
	_expect(not tools.driver_running, "Opening settings cuts off the motor before the next tick")
	bench.toggle_comfort_settings()
	partial = target.depth
	_left(true, cursor)
	_ticks(40)
	_expect(target.depth == partial, "Held click stays canceled after settings close")
	_left(false, cursor)
	_left(true, cursor, true)
	var shift_release := InputEventKey.new()
	shift_release.physical_keycode = KEY_SHIFT
	desktop.handle_input(shift_release)
	_ticks(26)
	_expect(target.depth < partial and tools.driver_reverse and desktop.readout().contains("反转"), "Shift direction stays locked after modifier release")
	_ticks(140)
	_expect(target.depth == 0.0 and tools.driver_stop_reason == &"loose", "Reverse stops at the loose endpoint")

	_left(false, cursor)
	_left(true, cursor)
	_ticks(28)
	partial = target.depth
	desktop.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_expect(not tools.driver_running, "Focus loss cuts off the motor before the next tick")
	_left(true, cursor)
	_ticks(40)
	_expect(target.depth == partial, "Held click stays canceled after focus loss")
	_left(false, cursor)
	_left(true, cursor)
	_ticks(27)
	partial = target.depth
	desktop.handle_input(_mouse(MOUSE_BUTTON_RIGHT, true, cursor))
	motion.position = cursor + Vector2(12, 4)
	motion.relative = motion.position - cursor
	desktop.handle_input(motion)
	desktop.handle_input(_mouse(MOUSE_BUTTON_RIGHT, false, motion.position))
	_ticks(20)
	_expect(target.depth == partial and tools.driver_hand == 1, "Right drag stops the motor and keeps the driver held")

	_left(false, cursor)
	cursor = _aim_at(target.contact_point())
	_left(true, cursor)
	_ticks(27)
	partial = target.depth
	bench.reset_hold_elapsed = 0.0
	_ticks(8)
	bench.reset_hold_elapsed = -1.0
	_ticks(30)
	_expect(target.depth == partial and not tools.driver_running, "R hold cancels the pressed trigger until release")
	_left(false, cursor)
	_left(true, cursor)
	_ticks(27)
	partial = target.depth
	bench.occupied_screw_holes.erase(0)
	_ticks(1)
	bench.occupied_screw_holes[0] = target.screw
	_ticks(30)
	_expect(target.depth == partial and not tools.driver_running, "Removing and restoring the target requires a fresh press")
	_left(false, cursor)
	var release_key := InputEventKey.new()
	release_key.keycode = KEY_X
	release_key.physical_keycode = KEY_X
	release_key.pressed = true
	desktop.handle_input(release_key)
	_ticks(55)
	_expect(tools.driver_hand == -1 and tools.driver.global_transform.is_equal_approx(tools.driver_rest), "Pressing X stows the driver cleanly")
	print("Desktop electric driver regression failures: ", failures)
	quit(1 if failures else 0)


func _ticks(count: int) -> void:
	for i in count:
		desktop.sample(STEP)
		bench.precision.update_hands(STEP)


func _aim_at(world_point: Vector3) -> Vector2:
	desktop.orbit.focus_point(world_point, 0.27)
	desktop.orbit.snap_to_goal()
	return root.get_camera_3d().unproject_position(world_point)


func _left(down: bool, cursor: Vector2, shift := false) -> void:
	desktop.handle_input(_mouse(MOUSE_BUTTON_LEFT, down, cursor, shift))


func _mouse(button: MouseButton, down: bool, cursor: Vector2, shift := false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	event.position = cursor
	event.shift_pressed = shift
	return event


func _expect(success: bool, label: String) -> void:
	if success:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		failures += 1
