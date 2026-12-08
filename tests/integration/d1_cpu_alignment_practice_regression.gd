extends "res://tests/integration/precision_full_desktop_regression.gd"
## D1: actual desktop pointer, rotation, height, ZIF seating and lever inputs.

const Profiles := preload("res://assembly/precision_profiles.gd")
const CPU := &"cpu"
const PRACTICE_BUTTON := "CpuAlignmentPracticeButton"
const CARRY_HEIGHT := 0.070
const GUIDE_HEIGHT := 0.014

var _practice: RefCounted


func run() -> void:
	open_workbench()
	if failures:
		finish()
		return
	_practice = game.cpu_alignment_practice
	pick_and_install_part(&"ram_b")
	var before: Dictionary = game.installed.duplicate()
	var case_pose: Transform3D = game.physics_world.chassis_body.global_transform
	_check_mode_gates()

	await _press_practice_button()
	verify(_practice.active and not game.manual_panel.opened(), "F5 starts CPU alignment and returns to the 3D bench")
	verify(not _practice.saw_rotation and not _practice.saw_translation and not _practice.saw_seat and not _practice.completed, "Starting an exercise produces no placement evidence")
	verify(game.installed == before and not game.cpu_latch_open, "Starting does not reset preassembly or open the real lever")
	await _press_practice_button()
	verify(not _practice.active and not _practice.completed and game.installed == before, "Exiting from F5 leaves preassembly unchanged")
	await _press_practice_button()
	verify(_practice.active, "F5 can start another attempt")

	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	verify(game.cpu_latch_open and not game.installed.has(CPU), "The real AM5 lever opens, but does not install anything")
	var source: Node3D = game.source_nodes[CPU].model
	aim_and_click(source.global_position, &"pick_part", 0.45)
	verify(session.part_id == CPU and session.item != null and not _practice.completed, "Mouse picks up the real CPU and still has not completed the exercise")
	if failures or session.item == null:
		finish()
		return

	var mount: Transform3D = game.slot_nodes[CPU].model.global_transform
	verify(_angle_to(mount) > 80.0, "The stock CPU in hand is visibly rotated relative to the socket")
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	var focus: Vector3 = desktop.orbit.target_position()
	verify(not game.manual_panel.opened() and focus.is_equal_approx(mount.origin), "H actually focuses the real AM5 socket")
	_point_cpu(mount.origin)
	var socket_cursor: Vector2 = game.fixed_camera.unproject_position(mount.origin)
	send_mouse_button(socket_cursor, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(socket_cursor, MOUSE_BUTTON_LEFT, false)
	wait_idle()
	verify(not game.installed.has(CPU) and not _practice.saw_seat and not _practice.completed and session.item != null, "A real socket click with a misaligned CPU cannot use automatic installation")
	if session.item == null:
		finish()
		return

	_point_cpu(mount.origin)
	for _turn in 6:
		send_key(KEY_RIGHT)
		tick(8)
	settle_cpu()
	verify(_angle_to(mount) <= float(session.profile.degrees) and _practice.saw_rotation, "Six actual 15-degree rotations align the held CPU")
	verify(absf(_height_to(mount) - CARRY_HEIGHT) < 0.002 and not session.cpu_resting and not game.installed.has(CPU) and not _practice.completed, "A correct angle at the safe carry height is not a seat")

	for _step in 3:
		_ctrl_wheel_down(false)
		settle_cpu()
	_point_cpu(mount.origin + Vector3.RIGHT * 0.028)
	_ctrl_wheel_down(false)
	settle_cpu()
	verify(_lateral_to(mount) > 0.010 and not session.guide_entered and not _practice.saw_seat, "An angled-correct CPU still cannot enter the guide when laterally offset")
	_point_cpu(mount.origin)
	verify(_lateral_to(mount) < 0.002 and _practice.saw_translation and session.guide_entered, "Manual pointer translation and controlled lowering enter the real guide")
	verify(not session.cpu_resting and not game.installed.has(CPU), "Entering the guide is not the same as seating the CPU")

	# Hold the exact same screen point; Alt adjusts only the final height.
	var aligned_cursor: Vector2 = desktop._pointer
	for step in 4:
		_ctrl_wheel_down(true)
		var gap := GUIDE_HEIGHT - float(step + 1) * 0.0035
		settle_cpu()
		if step == 0:
			verify(absf(_height_to(mount) - gap) < 0.002, "Alt+Ctrl+wheel moves the actual CPU the fine height increment")
	verify(desktop._pointer.is_equal_approx(aligned_cursor), "Wheel input lowers the CPU without shifting the pointer")
	verify(session.cpu_resting and session.item != null and session.part_id == CPU and not game.installed.has(CPU) and not _practice.completed, "A real ZIF seat is reached while the CPU remains pinched")

	send_key(KEY_X)
	settle_cpu()
	verify(game.installed.has(CPU) and game.machine.is_part_mounted(CPU) and session.item == null, "X releases the resting chip through the original installation path")
	verify(game.cpu_latch_open and _practice.saw_seat and _practice.active and not _practice.completed, "A seated CPU is not a pass until the real lever locks it")

	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	game.refresh_work_order()
	verify(not game.cpu_latch_open and game.installed.has(CPU) and _practice.completed and not _practice.active, "Closing the real lever completes the aligned CPU exercise")
	var after: Dictionary = game.installed.duplicate()
	after.erase(CPU)
	verify(after == before and game.dimm_recognized(&"ram_b") and game.physics_world.chassis_body.global_transform.is_equal_approx(case_pose), "The unrelated DIMM and chassis are unchanged")

	await _press_practice_button()
	verify(not _practice.active and not _practice.start() and game.installed.has(CPU) and not game.cpu_latch_open, "Reopening F5 with a pre-existing CPU cannot start, remove it, or reset the build")
	if not failures:
		game.queue_free()
		await process_frame
		await _check_route_board_pickup()
	if failures:
		finish()
		return
	print("D1 CPU alignment regression: %d checks, 0 failures" % checks)
	quit(0)


func _check_route_board_pickup() -> void:
	open_workbench()
	if failures:
		return
	_practice = game.cpu_alignment_practice
	var route: RefCounted = game.practice_route
	game.set_physics_process(true)
	for _frame in 10:
		await physics_frame
	send_key(KEY_F5)
	await _press_cpu_ui_button("PracticeRouteOpenButton")
	await _press_cpu_ui_button("PracticeRouteContinueButton")
	verify(route.running() and route.current_id() == CPU, "The F5 route starts CPU practice on the live bench")
	if failures:
		return
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	aim_and_click(game.source_nodes[CPU].model.global_position, &"pick_part", 0.45)
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	_point_cpu(game.slot_nodes[CPU].model.global_position)
	for _turn in 6:
		send_key(KEY_RIGHT)
		tick(9)
	for _drop in 5:
		_ctrl_wheel_down(false)
		settle_cpu()
	verify(session.cpu_resting and not game.installed.has(CPU), "The manually aligned CPU rests before release")
	send_key(KEY_X)
	settle_cpu()
	verify(game.installed.has(CPU) and game.cpu_latch_open and _practice.saw_seat and route.current_index == 0, "Real seating keeps the first lesson pending the lever lock")
	if failures:
		return

	var board: Node3D = game.source_nodes[&"board"].model
	aim_and_click(board.global_position, &"blocked", 0.45)
	verify("扣紧 AM5 压杆" in game.status.text, "An attempted board pickup explains how to continue")
	# Wait past the guide's periodic refresh, which previously erased the real seat.
	for _frame in 20:
		await physics_frame
	verify(session.part_id == &"" and session.tray.is_on_bench() and route.running() and _practice.saw_seat and route.current_index == 0, "Board pickup cannot discard seat evidence or award route credit")
	send_key(KEY_F5)
	await _press_cpu_ui_button("PracticeRouteContinueButton")
	verify(not game.manual_panel.opened() and route.running() and route.current_index == 0, "F5 still returns to the incomplete CPU lesson")
	if failures:
		return
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	game.refresh_work_order()
	verify(game.installed.has(CPU) and not game.cpu_latch_open and route.current_index == 1 and route.current_id() == &"dimm", "The real lever lock alone advances the route to memory")
	aim_and_click(board.global_position, &"pick_part", 0.45)
	verify(session.part_id == &"board", "Motherboard pickup is available again after the lever is locked")


func _check_mode_gates() -> void:
	for key: Key in [KEY_F6, KEY_F7]:
		verify(_practice.start(), "A free bench can begin CPU alignment before switching modes")
		send_key(key)
		var panel: CanvasLayer = game.service_panel if key == KEY_F6 else game.assessment_panel
		verify(panel.opened() and not _practice.active, "Service and assessment each exit active CPU practice")
		send_key(KEY_F5)
		verify(not game.manual_panel.opened() and not _practice.start(), "The other mode's overlay excludes CPU practice")
		send_key(KEY_ESCAPE)

	game.manual_training.start_training()
	verify(game.manual_training.active and not _practice.start(), "Guided assembly excludes CPU practice")
	game.manual_training.pause_training()

	verify(game.dimm_practice.start() and not _practice.start(), "DIMM practice cannot overlap CPU alignment")
	game.dimm_practice.cancel()
	verify(game.screwdriver_practice.start() and not _practice.start(), "ED-02 practice cannot overlap CPU alignment")
	game.screwdriver_practice.cancel()
	game.refresh_work_order()


func _press_practice_button() -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await _press_cpu_ui_button(PRACTICE_BUTTON)


func _press_cpu_ui_button(node_name: String) -> void:
	await process_frame
	var button: Button = game.manual_panel.find_child(node_name, true, false)
	verify(game.manual_panel.opened() and button != null and button.is_visible_in_tree() and not button.disabled, "F5 has an enabled " + node_name)
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _point_cpu(world_point: Vector3) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = game.fixed_camera.unproject_position(world_point)
	motion.global_position = motion.position
	root.push_input(motion, true)
	settle_cpu()


func _ctrl_wheel_down(alt: bool) -> void:
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.ctrl_pressed = true
	wheel.alt_pressed = alt
	wheel.position = desktop._pointer
	wheel.global_position = wheel.position
	root.push_input(wheel, true)


func settle_cpu() -> void:
	tick(55)
	game.refresh_work_order()


func _angle_to(mount: Transform3D) -> float:
	if session.item == null:
		return INF
	return rad_to_deg(Profiles.rotation_error(session.item.global_basis, mount.basis))


func _lateral_to(mount: Transform3D) -> float:
	if session.item == null:
		return INF
	var delta: Vector3 = session.item.global_position - mount.origin
	return delta.slide(mount.basis.y.normalized()).length()


func _height_to(mount: Transform3D) -> float:
	if session.item == null:
		return INF
	var delta: Vector3 = session.item.global_position - mount.origin
	return delta.dot(mount.basis.y.normalized())
