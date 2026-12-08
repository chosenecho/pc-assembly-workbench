extends "res://tests/integration/d1_cpu_alignment_practice_regression.gd"
## Guided run uses the existing live exercises; it never sets a pass flag or a route index.

const PCMachine := preload("res://core/pc_machine.gd")
const ROUTE_OPEN := "PracticeRouteOpenButton"
const ROUTE_NEXT := "PracticeRouteContinueButton"
const ROUTE_EXIT := "PracticeRouteExitButton"
const ROUTE_PANEL := "PracticeRoutePanel"
const FIT_BUTTON := "BackCableTryPanelButton"

var _route: RefCounted


func run() -> void:
	open_workbench()
	if failures:
		finish()
		return
	_route = game.practice_route
	pick_and_install_part(&"ram_b")
	game.set_physics_process(true)
	await _physics_frames(10)
	var original: Dictionary = game.installed.duplicate()
	await _show_route()
	verify(not _route.active and _route.snapshot().completed_count == 0, "Opening the plan is inspection, not a new run")
	await _press_named(ROUTE_NEXT)
	_check_stage(0, &"cpu", true)
	await _show_route()
	send_key(KEY_ESCAPE)
	verify(not game.manual_panel.opened() and game.cpu_alignment_practice.active, "Returning to the bench from the F5 plan keeps the owned exercise")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	await _show_route()
	await _press_named(ROUTE_EXIT)
	verify(not _route.active and not game.cpu_alignment_practice.active and _route.snapshot().completed_count == 0, "Explicit exit stops the route and owned exercise")
	verify(game.installed == original and game.cpu_latch_open, "Exit preserves the real lever change and preassembled DIMM")

	await _continue_route()
	_check_stage(0, &"cpu", true)
	_seat_cpu()
	verify(game.installed.has(CPU) and game.cpu_latch_open and game.cpu_alignment_practice.saw_seat, "CPU is actually seated before the lever locks")
	_check_stage(0, &"cpu", true)
	await _check_manual_training_guard()
	for menu_key: Key in [KEY_F6, KEY_F7]:
		send_key(menu_key)
		var panel: CanvasLayer = game.service_panel if menu_key == KEY_F6 else game.assessment_panel
		verify(panel.opened() and _route.active and _route.snapshot().completed_count == 0 and game.cpu_alignment_practice.saw_seat, "Peeking at service or assessment preserves the partial CPU evidence without passing")
		send_key(KEY_ESCAPE)
		verify(not panel.opened() and game.cpu_alignment_practice.active and game.cpu_alignment_practice.saw_seat, "Closing the brief returns to the same physical CPU exercise")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	game.refresh_work_order()
	_check_stage(1, &"dimm", false)
	verify(not game.manual_training.active and not game.is_assessment_active(), "Practice does not enter the 54-step training or assessment")
	verify(not game.screwdriver_practice.start(), "A waiting route still excludes a different standalone exercise")

	await _continue_route()
	_check_stage(1, &"dimm", true)
	var ram: Node3D = game.source_nodes[&"ram_a"].model
	var a2: Node3D = game.slot_nodes[&"ram_a"].model
	aim_and_click(ram.global_position, &"pick_part", 0.45)
	for _turn in 2:
		send_key(KEY_RIGHT)
		wait_idle()
	aim_and_click(a2.global_position, &"install_part", 0.48)
	game.refresh_work_order()
	verify(game.dimm_practice.saw_key_rejection and not game.dimm_recognized(&"ram_a"), "The actual reversed-key rejection gives no route credit")
	_check_stage(1, &"dimm", true)
	for _turn in 2:
		send_key(KEY_RIGHT)
		wait_idle()
	aim_and_click(a2.global_position, &"install_part", 0.48)
	game.refresh_work_order()
	verify(game.dimm_recognized(&"ram_a"), "DIMM progress reflects both real locked latches")
	_check_stage(2, &"screwdriver", false)

	await _continue_route()
	_check_stage(2, &"screwdriver", true)
	var screw: Fasteners.Fastener = session.controls.m2_cover.screws[0]
	pick_driver()
	aim_and_drive(screw.contact_point())
	verify(is_zero_approx(screw.depth), "The actual driver reverses the captive screw")
	aim_and_drive(screw.contact_point(), true)
	verify(screw.complete(), "The actual driver retightens the same screw")
	game.refresh_work_order()
	_check_stage(2, &"screwdriver", true)
	send_key(KEY_T)
	wait_idle()
	game.refresh_work_order()
	_check_stage(3, &"chassis", false)

	await _continue_route()
	_check_stage(3, &"chassis", true)
	await _turn_case(true)
	game.refresh_work_order()
	_check_stage(4, &"back_cable", false)
	verify(not _route.current_issue().is_empty() and _route.snapshot().prep != "", "The route identifies the required PSU preparation")
	verify(not game.installed.has(&"psu") and _route.active, "Advancing to prep does not create a PSU or abandon the route")
	await _show_route()
	await _press_named(ROUTE_NEXT, false)
	_check_stage(4, &"back_cable", false)
	if game.manual_panel.opened():
		send_key(KEY_ESCAPE)

	# Preparation is ordinary assembly on the same bench, not a route shortcut.
	# For this step the engine, not test-controlled sampling, advances all input.
	await _turn_case(false)
	await _mount_psu_live()
	if failures:
		finish()
		return
	var psu_screws: Array = session.tools.mount_fasteners[&"psu"]
	await _equip_driver_live(true)
	desktop.set_view_preset(3, true)
	# The screw nearest the table may be obstructed board-side-up. Secure
	# the other three before turning; the last screw is accessible back-up.
	for index: int in [1, 3, 0]:
		await _drive_psu_fastener_live(psu_screws[index])
	await _equip_driver_live(false)
	verify(not session.tools.secured(&"psu") and not psu_screws[2].complete(), "Three real fasteners leave the final prep requirement outstanding")
	await _turn_case(true)
	verify(game.installed.has(&"psu") and not _route.current_issue().is_empty(), "The retained PSU still cannot qualify with the last screw loose")
	await _equip_driver_live(true)
	desktop.set_view_preset(3, true)
	await _drive_psu_fastener_live(psu_screws[2])
	await _equip_driver_live(false)
	verify(session.tools.secured(&"psu") and game.is_physics_processing(), "The real driver tightens the last PSU screw with live physics still enabled")
	game.refresh_work_order()
	verify(_route.current_issue().is_empty(), "Real completed prep makes the fifth exercise eligible")
	if failures:
		finish()
		return

	await _continue_route()
	_check_stage(4, &"back_cable", true)
	_cycle_cable(&"board", &"Grommet_Upper")
	_cycle_cable(&"gpu", &"Grommet_Lower")
	await _show_route()
	await _press_named(FIT_BUTTON)
	verify(game.back_cable_practice.saw_blocked, "The route retains the actual shared clearance rejection")
	_check_stage(4, &"back_cable", true)
	_cycle_cable(&"gpu", &"Grommet_PSU_GPU")
	_cycle_cable(&"board", &"Grommet_Lower")
	_cycle_cable(&"board", &"Grommet_ATX24")
	await _show_route()
	await _press_named(FIT_BUTTON)
	var result: Dictionary = _route.snapshot()
	verify(_route.completed and result.completed_count == 5 and not result.running, "Only five real passed exercises count as a finished route")
	verify(game.installed.has(CPU) and not game.cpu_latch_open and game.dimm_recognized(&"ram_a") and game.dimm_recognized(&"ram_b") and session.tools.secured(&"psu") and not game.delivery_panels.cable_panel.visible, "Finishing leaves the same prepared 3D bench, with no trial-fit panel installed")
	await _show_route()
	verify(_route.snapshot().completed_count == 5 and _route.completed, "F5 reopens the same completed route without resetting progress")

	if not failures:
		game.queue_free()
		await process_frame
		await _check_preexisting_cpu()
	if failures:
		finish()
		return
	# Require this route to finish rather than accepting an inherited suite’s marker.
	print("D1 five-practice route regression: %d checks, 0 failures" % checks)
	quit(0)


func _check_manual_training_guard() -> void:
	await _show_route()
	await _press_named(ROUTE_OPEN)
	var training_button: Button = game.manual_panel.find_child("StepAction", true, false)
	var scroll: ScrollContainer = game.manual_panel.find_child("StepContent", true, false)
	verify(training_button != null and training_button.is_visible_in_tree() and training_button.disabled, "The ordinary manual stays readable but cannot start 54-step training mid-route")
	if training_button != null and scroll != null:
		scroll.ensure_control_visible(training_button)
		await process_frame
		var cursor := training_button.get_global_rect().get_center()
		verify(scroll.get_global_rect().has_point(cursor), "The blocked training action is reachable in the manual view")
		var motion := InputEventMouseMotion.new()
		motion.position = cursor
		motion.global_position = cursor
		root.push_input(motion, true)
		send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
		send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)
		await process_frame
	verify(not game.manual_training.active and game.cpu_alignment_practice.active and game.cpu_alignment_practice.saw_seat, "Clicking Start Training cannot erase the real CPU seat or take over the bench")
	send_key(KEY_ESCAPE)
	verify(not game.manual_panel.opened() and game.installed.has(CPU) and game.cpu_latch_open, "Closing the reference returns to the still-seated CPU and open lever")


func _seat_cpu() -> void:
	var source: Node3D = game.source_nodes[CPU].model
	aim_and_click(source.global_position, &"pick_part", 0.45)
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	var mount: Node3D = game.slot_nodes[CPU].model
	_point_cpu(mount.global_position)
	for _turn in 6:
		send_key(KEY_RIGHT)
		tick(9)
	for _drop in 5:
		_ctrl_wheel_down(false)
		settle_cpu()
	verify(session.cpu_resting and not game.installed.has(CPU), "The actual lowered CPU rests while held, not by clicking socket")
	send_key(KEY_X)
	settle_cpu()


func _check_stage(index: int, id: StringName, running: bool) -> void:
	var state: Dictionary = _route.snapshot()
	verify(_route.active and not _route.completed and state.completed_count == index and state.current_id == id and state.running == running, "Route is at %s with %d actual passes, child running: %s (got %s)" % [id, index, running, state])


func _show_route() -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await process_frame
	var panel: Control = game.manual_panel.find_child(ROUTE_PANEL, true, false)
	verify(panel != null, "F5 contains the dedicated five-practice plan")
	if panel != null and not panel.is_visible_in_tree():
		await _press_named(ROUTE_OPEN)
	verify(panel != null and panel.is_visible_in_tree(), "The plan is shown within F5")


func _continue_route() -> void:
	await _show_route()
	await _press_named(ROUTE_NEXT)


func _press_named(node_name: String, must_be_enabled := true) -> void:
	var button: Button = game.manual_panel.find_child(node_name, true, false)
	verify(button != null and button.is_visible_in_tree() and (not button.disabled or not must_be_enabled), "%s is shown in F5" % node_name)
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _mount_psu_live() -> void:
	var src: Node3D = game.source_nodes[&"psu"].model
	var slot: Node3D = game.slot_nodes[&"psu"].model
	var case_body: RigidBody3D = game.physics_world.chassis_body
	var rigid_psu: RigidBody3D = game.physics_world.part_bodies[&"psu"]
	var center := case_body.global_position
	verify(game.is_physics_processing(), "PSU preparation keeps the actual scene physics enabled")
	var cursor := await _aim_live(src.global_position, 0.45)
	verify(desktop._hover.get("kind") == &"pick_part" and desktop._hover.get("part_id") == &"psu", "The real pointer selects the PSU on the mat")
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)
	await _physics_frames(120)
	verify(session.part_id == &"psu" and session.secondary >= 0 and not desktop.is_busy(), "Live simulation puts the PSU in both hands")
	verify(not rigid_psu.get_collision_exceptions().has(case_body), "Free carry retains regular chassis collisions")
	cursor = await _aim_live(slot.global_position, 0.48)
	verify(desktop._hover.get("kind") == &"install_part" and desktop._hover.get("part_id") == &"psu", "The real pointer selects the PSU bay")
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)
	var saw_guide_exception := false
	for _frame in 285:
		await physics_frame
		saw_guide_exception = saw_guide_exception or rigid_psu.get_collision_exceptions().has(case_body)
		if game.installed.has(&"psu") and not desktop.is_busy():
			break
	verify(saw_guide_exception, "The pair is excluded only during the real guided approach")
	verify(game.installed.has(&"psu") and game.machine.is_part_mounted(&"psu"), "Live Jolt permits the PSU to engage and seat in the real bay")
	verify(case_body.global_position.distance_to(center) < 0.02, "The mirrored PSU rigid body does not shove the receiver away during guided seating")
	verify(not rigid_psu.get_collision_exceptions().has(case_body), "The guided-seat exception does not leak after installation")


func _aim_live(at: Vector3, distance: float) -> Vector2:
	desktop.orbit.focus_point(at, distance)
	desktop.orbit.snap_to_goal()
	var cursor: Vector2 = game.fixed_camera.unproject_position(at)
	var motion := InputEventMouseMotion.new()
	motion.position = cursor
	motion.global_position = cursor
	root.push_input(motion, true)
	await _physics_frames(4)
	return cursor


func _equip_driver_live(equip: bool) -> void:
	send_key(KEY_T)
	await _physics_frames(8)
	verify((session.tools.driver_hand >= 0) == equip, "T changes real driver ownership in the live scene")


func _drive_psu_fastener_live(fastener: Fasteners.Fastener) -> void:
	var cursor := await _aim_live(fastener.contact_point(), 0.28)
	verify(desktop._hover.get("kind") == &"drive_screw" and desktop._hover.get("fastener") == fastener, "The live pointer targets PSU screw %d" % (fastener.index + 1))
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
	for _frame in 200:
		await physics_frame
		if session.tools.driver_stop_reason != &"":
			break
	verify(fastener.complete() and session.tools.driver_stop_reason == &"tight", "PSU screw %d really tightens (%s)" % [fastener.index + 1, session.tools.driver_stop_reason])
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)
	await _physics_frames(16)


func _turn_case(back: bool) -> void:
	var body: RigidBody3D = game.physics_world.chassis_body
	var center := body.global_position
	desktop.orbit.set_preset(0, true)
	send_key(KEY_C)
	verify(game.physics_world.chassis_grabbed, "C starts a real chassis grip")
	for _step in 4:
		_case_wheel(MOUSE_BUTTON_WHEEL_UP)
	_aim_case(center)
	await _physics_frames(25)
	send_key_edge(KEY_R, true)
	_aim_case(center, Vector2(0.0, 292.0))
	send_key_edge(KEY_R, false)
	var direction := -1.0 if back else 1.0
	for _frame in 175:
		await physics_frame
		if body.global_basis.y.y * direction > 0.995 and body.angular_velocity.length() < 0.05:
			break
	verify(body.global_basis.y.y * direction > 0.99, "The live case adopts the requested side before release")
	for _step in 6:
		_case_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_aim_case(center)
	await _physics_frames(45)
	send_key(KEY_X)
	await _physics_frames(65)
	var posture := PCMachine.ChassisPosture.FLAT_BACK if back else PCMachine.ChassisPosture.FLAT_BOARD
	verify(game.chassis_posture == posture and game.physics_world.chassis_touches_workbench(), "The turned case settles on the real workbench")


func _aim_case(center: Vector3, relative := Vector2.ZERO) -> void:
	var world_point := Vector3(center.x, desktop._chassis_lift_y, center.z)
	var motion := InputEventMouseMotion.new()
	motion.position = game.fixed_camera.unproject_position(world_point)
	motion.global_position = motion.position
	motion.relative = relative
	motion.shift_pressed = true
	root.push_input(motion, true)


func _case_wheel(direction: MouseButton) -> void:
	var wheel := InputEventMouseButton.new()
	wheel.button_index = direction
	wheel.pressed = true
	wheel.ctrl_pressed = true
	wheel.position = desktop._pointer
	wheel.global_position = wheel.position
	root.push_input(wheel, true)


func _physics_frames(count: int) -> void:
	for _frame in count:
		await physics_frame


func _cycle_cable(id: StringName, expected: StringName) -> void:
	var marker: Node3D = game.physical_cables.modular_grommet_marker(id)
	if marker == null:
		verify(false, "The real cable marker is available: " + str(id))
		return
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	click_in_current_view(marker.global_position)
	tick(3)
	game.refresh_work_order()
	verify(game.physical_cables.routed_grommets[id] == expected, "The actual desktop cable reaches " + str(expected))


func _check_preexisting_cpu() -> void:
	open_workbench()
	_route = game.practice_route
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	pick_and_install_part(CPU)
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	game.set_physics_process(true)
	await _physics_frames(6)
	await _show_route()
	await _press_named(ROUTE_NEXT, false)
	verify(not _route.active and _route.snapshot().completed_count == 0 and game.installed.has(CPU) and not game.cpu_latch_open, "A CPU assembled outside the route is not a pass, and entry never removes it")
