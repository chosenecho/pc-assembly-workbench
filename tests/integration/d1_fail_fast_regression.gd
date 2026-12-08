extends SceneTree
## Cross-layer negative checks: real handlers, route obstruction, live Jolt,
## and F7 through viewport events rather than direct UI callbacks.

const Main := preload("res://workbench/main.tscn")
const PCMachine := preload("res://core/pc_machine.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const Connector := preload("res://assembly/cables/cable_connector.gd")
const BOARD := &"board"
const GPU := &"gpu"
const PSU := &"psu"

var _game: Node3D
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if await _open_bench():
		await _check_protection_latch()
	if await _open_bench():
		_check_rejected_psu_unplug()
	if await _open_bench():
		_check_preset_gpu_detach()
	if await _open_bench():
		await _check_live_gpu_detach()
	if await _open_bench():
		await _check_assessment_modal()
	if is_instance_valid(_game):
		_game.free()
	print("Fail-fast gameplay regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))


func _expect(condition: bool, detail: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + detail)
	return condition


func _open_bench() -> bool:
	if is_instance_valid(_game):
		_game.free()
		await process_frame
	_game = Main.instantiate()
	root.add_child(_game)
	await physics_frame
	return _expect(_game.training_ready and _game.precision_xr == null, "Fresh desktop workbench is ready")


func _seed_board_and_psu() -> bool:
	# Mount fixtures only; no direct writes to the cable/rocker/result states.
	for id: StringName in [&"standoff", BOARD, PSU]:
		_game.installed[id] = true
	for i in _game.screw_targets.size():
		var fastener: BoardScrew = _game.screw_instances[i]
		fastener.state = BoardScrew.State.FASTENED
		_game.occupied_screw_holes[i] = fastener
	for screw in _game.precision.tools.mount_fasteners[PSU]:
		screw.depth = screw.travel
	_game.refresh_parts()
	return _expect(_game.connect_cable(BOARD), "Fixture can seat a real ATX 24-pin route")


func _check_protection_latch() -> void:
	if not _seed_board_and_psu():
		return
	var physical: Node3D = _game.physical_cables
	var procedures: RefCounted = _game.manual_training.procedures
	if not _expect(physical.toggle_front_io_cable(&"power_sw") and physical.toggle_ac_cord() and physical.toggle_psu_rocker(),
			"Real bench handlers wire POWER SW, plug AC, and move the rocker to I"):
		return
	_game.power_on()
	# Seed a known live power chain in both models before exercising the fault.
	_game.refresh_parts()
	if not _expect(_game.powered and _game.machine.powered and _game.mains_on(),
			"The case button can start the working power chain before any fault"):
		return
	_expect(not physical.toggle_front_io_cable(&"hd_audio"),
		"An attempted live front-audio change trips instead of connecting")
	_expect(not _game.powered and not _game.machine.powered and _game.machine.tripped,
		"One fault cuts power in both scene and machine and latches protection")
	_expect(not _game.mains_on() and not _game.machine.ac_mains_on()
		and not procedures.has_placement(52, &"psu_switch", &"switch_i")
		and physical.psu_rocker_pivot.rotation.y < 0.0,
		"Trip puts both the rocker placement and physical rocker in O")
	_expect(procedures.has_placement(52, &"ac_cord", &"psu_ac") and _game.power_switch_connected()
		and _game.connected.has(BOARD) and procedures.placed_target(46, &"hd_audio") == &"",
		"Protection preserves valid wiring and never commits the rejected audio change")
	for _i in 2:
		_game.power_on()
		_expect(not _game.powered and not _game.machine.powered and _game.machine.tripped,
			"Pressing the case button again cannot clear the latch or start the machine")
	if _game.powered:
		_game.turn_power_off()
	_expect(physical.toggle_psu_rocker(), "Player can operate the actual PSU rocker after a trip")
	_expect(procedures.has_placement(52, &"psu_switch", &"switch_i")
		and _game.machine.is_mechanism_open(&"psu_switch") and not _game.machine.tripped,
		"Operating the actual rocker from O to I, not case power, clears protection")
	_expect(not _game.powered, "Restoring mains does not implicitly press the case button")
	_game.power_on()
	if _expect(_game.powered and _game.machine.powered, "A subsequent case button press can start normally"):
		await _check_manual_rocker_without_motion()


func _check_manual_rocker_without_motion() -> void:
	var physical: Node3D = _game.physical_cables
	var chassis: RigidBody3D = _game.physics_world.chassis_body
	if not _expect(not physical.toggle_front_io_cable(&"hd_audio") and _game.machine.tripped,
			"The working bench can trip again before testing the manual controls"):
		return
	for _frame in 120:
		if chassis.sleeping:
			break
		await physics_frame
	if not _expect(chassis.sleeping and physical.psu_rocker_pivot.rotation.y < 0.0
			and not physical.psu_rocker_led_mat.emission_enabled,
			"A naturally sleeping chassis displays the tripped rocker in O"):
		return

	# This is the same Step 52 handler used by the F7 supply/rocker action.
	# Check before any physics tick can accidentally refresh a stale visual.
	var parked := chassis.global_transform
	_game.manual_training.perform(52, &"psu_switch", &"switch_i")
	_expect(_game.mains_on() and not _game.machine.tripped and not _game.powered,
		"Manual step 52 clears the trip without pressing case power")
	_expect(physical.psu_rocker_pivot.rotation.y > 0.0 and physical.psu_rocker_led_mat.emission_enabled
		and chassis.sleeping and chassis.global_transform.is_equal_approx(parked),
		"Manual step 52 immediately moves the rocker to I and lights its LED without moving the chassis")
	_game.manual_training.perform(52, &"psu_switch", &"switch_o")
	_expect(not _game.mains_on() and physical.psu_rocker_pivot.rotation.y < 0.0
		and not physical.psu_rocker_led_mat.emission_enabled and chassis.global_transform.is_equal_approx(parked),
		"Manual step 52 immediately returns the stationary rocker and LED to O")
	_game.manual_training.perform(52, &"psu_switch", &"switch_i")
	_game.power_on()
	_expect(_game.powered and _game.machine.powered, "The case button starts normally after manual rocker recovery")


func _check_rejected_psu_unplug() -> void:
	if not _seed_board_and_psu():
		return
	var physical: Node3D = _game.physical_cables
	var cable: RefCounted = _game.machine.cables[BOARD]
	var before: PackedVector3Array = _game._cable_paths[BOARD].duplicate()
	var source: StringName = cable.source_connected_socket
	var device: StringName = cable.connected_socket
	var route: StringName = cable.routed_grommet
	if not _expect(not before.is_empty() and source != &"" and device == &"atx_24pin"
			and physical.is_psu_modular_plugged(BOARD), "Both ends and the real cable path start seated"):
		return

	# Block the loose plug's exit in the real routing collision layer. This is
	# an injected world obstacle, not a mocked return from CableRouter.
	var parked: Node3D = _game.cable_ports[BOARD].loose
	var blocker := Node3D.new()
	_game.add_child(blocker)
	blocker.global_position = Connector.lead_exit(BOARD, parked.global_transform)
	_game.precision.collision.register_box(blocker, AABB(-Vector3.ONE * 0.002, Vector3.ONE * 0.004))
	_game.precision.collision.sync()
	var planner_refused: bool = not _game.disconnect_cable(BOARD)
	_expect(planner_refused and "受阻" in _game.status.text,
		"Real route solver refuses to park the device end inside the obstruction")
	if planner_refused:
		var ok: bool = physical.set_psu_modular_end(BOARD, false)
		_expect(not ok and "受阻" in _game.status.text, "Outer PSU-unplug handler must relay rejection, not success")
		_expect(_game.connected.has(BOARD) and physical.is_psu_modular_plugged(BOARD)
			and cable.source_connected_socket == source and cable.connected_socket == device,
			"Both scene and machine retain both plugs after the failed transaction")
		_expect(_game._cable_paths[BOARD] == before and cable.routed_grommet == route,
			"The rejected transaction leaves installed path and grommet intact")
	blocker.free()
	_game.precision.collision.sync()
	if not physical.is_psu_modular_plugged(BOARD):
		physical.set_psu_modular_end(BOARD, true)
	_expect(physical.set_psu_modular_end(BOARD, false), "Removing the actual obstruction allows retry")
	_expect(not _game.connected.has(BOARD) and not physical.is_psu_modular_plugged(BOARD)
		and cable.source_connected_socket == &"" and cable.connected_socket == &"",
		"Successful retry clears both ends once the whole operation can commit")


func _seed_loose_gpu() -> bool:
	if not _seed_board_and_psu():
		return false
	_game.set_gpu_covers_removed(true)
	_game.installed[GPU] = true
	_game.precision.pcie_clip_open = true
	_game.refresh_parts()
	var physical: Node3D = _game.physical_cables
	return _expect(_game.connect_cable(GPU) and physical.toggle_dp_cable(&"gpu_dp")
		and physical.is_psu_modular_plugged(GPU) and _game.machine.cables[GPU].connected_socket == &"gpu_16pin"
		and _game.machine.cables[&"dp_cable"].connected_socket == &"gpu_dp",
		"Loose GPU starts with real 16-pin power and DisplayPort plugs")


func _check_preset_gpu_detach() -> void:
	if not _seed_loose_gpu():
		return
	# UPRIGHT exercises GPU-specific DP cleanup, not the generic external
	# cord disconnection performed by non-upright posture presets.
	var moved: Dictionary = _game.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	_expect(moved.ok and GPU in moved.slipped_parts, "Upright posture preset reports the unsecured GPU slipping")
	_expect(not _game.installed.has(GPU) and not _game.machine.is_part_mounted(GPU),
		"Posture preset actually removes the GPU from scene and machine")
	_check_gpu_detached("Preset")


func _check_live_gpu_detach() -> void:
	if not _seed_loose_gpu():
		return
	var world: Node3D = _game.physics_world
	world.begin_chassis_drag()
	if not _expect(world.chassis_grabbed, "Live test picked up the physical case"):
		return
	var center: Vector3 = world.chassis_body.global_position
	center.y = 1.24
	var slight := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(12.0)), center)
	world.set_chassis_drag_pose(slight, true)
	await _physics_frames(4)
	_expect(_game.installed.has(GPU) and _game.connected.has(GPU),
		"At gentle tilt the same GPU and its cable remain seated")
	var steep := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(58.0)), center)
	world.set_chassis_drag_pose(steep, true)
	await _physics_frames(6)
	_expect(not _game.installed.has(GPU) and not _game.machine.is_part_mounted(GPU)
		and not world.part_bodies[GPU].freeze, "Steep live tilt releases the GPU into Jolt")
	_check_gpu_detached("Live tilt")
	world.release_chassis_drag(Vector3.ZERO)


func _check_gpu_detached(label: String) -> void:
	var physical: Node3D = _game.physical_cables
	var procedures: RefCounted = _game.manual_training.procedures
	_expect(not _game.connected.has(GPU) and _game.machine.cables[GPU].connected_socket == &"",
		"%s clears the orphan GPU device power plug across scene and machine" % label)
	_expect(procedures.placed_target(52, &"video_cable") != &"gpu_dp"
		and _game.machine.cables[&"dp_cable"].connected_socket != &"gpu_dp",
		"%s removes the stale GPU DisplayPort target" % label)
	_expect(physical.is_psu_modular_plugged(GPU) and _game.machine.cables[GPU].source_connected_socket != &""
		and _game.installed.has(BOARD) and _game.installed.has(PSU) and _game.connected.has(BOARD)
		and _game.machine.cables[BOARD].connected_socket == &"atx_24pin",
		"%s preserves the anchored modular end and the unrelated motherboard lead" % label)


func _check_assessment_modal() -> void:
	if not _seed_board_and_psu():
		return
	var desktop: Node = _game.precision_desktop
	var orbit: RefCounted = desktop.orbit
	var installed: Dictionary = _game.installed.duplicate()
	var connected: Dictionary = _game.connected.duplicate()
	var guides: bool = _game.precision.guides_visible
	var view: int = orbit._preset_index
	var distance: float = orbit._goal_distance
	var tidy: Button = _game.tidy_button
	var tidy_presses := [0]
	tidy.pressed.connect(func() -> void: tidy_presses[0] += 1)
	await process_frame
	_left_click(tidy.get_global_rect().get_center())
	await process_frame
	if not _expect(root.gui_get_focus_owner() == tidy and tidy_presses[0] == 1,
			"A real click leaves keyboard focus on the workbench tidy button"):
		return
	_key(KEY_F7)
	await process_frame
	if not _expect(_game.assessment_panel.opened() and not _game.is_assessment_active(), "F7 opens the briefing without resetting the bench"):
		return

	# Inputs must not leak behind the overlay, but real GUI buttons must work.
	_key(KEY_T)
	_key(KEY_C)
	_key(KEY_4)
	var blank := Vector2(30.0, 75.0)
	_mouse_button(MOUSE_BUTTON_WHEEL_UP, blank, true)
	_mouse_button(MOUSE_BUTTON_WHEEL_UP, blank, false)
	_left_click(blank)
	await _physics_frames(3)
	_expect(not desktop.is_busy() and not _game.physics_world.chassis_grabbed
		and _game.precision.tools.driver_hand == -1, "F7 blocks ordinary bench tool/chassis inputs")
	_expect(orbit._preset_index == view and is_equal_approx(orbit._goal_distance, distance)
		and _game.precision.guides_visible == guides, "F7 blocks bench camera and guide controls")
	_expect(_game.installed == installed and _game.connected == connected, "Modal input does not change installed parts or wiring")

	_key(KEY_ENTER)
	await process_frame
	_expect(tidy_presses[0] == 1 and not _game.settings_panel.visible
		and not _game.assessment_panel.opened() and root.gui_get_focus_owner() == tidy
		and not _game.is_assessment_active() and _game.installed == installed,
		"F7 then Enter selects Return safely and restores the old focus without triggering Tidy")

	if _game.assessment_panel.opened():
		_key(KEY_ESCAPE)
	_key(KEY_F7)
	_key(KEY_TAB)
	_expect(root.gui_get_focus_owner() == _assessment_button("Assessment_start"),
		"Tab from the briefing's Return focuses Start, not a background HUD button")
	_key(KEY_ENTER)
	await process_frame
	if not _expect(_game.assessment_panel.opened() and _game.assessment.page == &"confirm"
			and not _game.settings_panel.visible and tidy_presses[0] == 1
			and not _game.is_assessment_active() and _game.installed == installed,
			"F7 then Tab and Enter opens only the assessment confirmation without resetting the bench"):
		return
	var cancel := _assessment_button("Assessment_cancel")
	var confirm_start := _assessment_button("Assessment_confirm_start")
	var close := _assessment_button("AssessmentClose")
	_expect(root.gui_get_focus_owner() == cancel and is_instance_valid(cancel),
		"After the buttons are rebuilt, focus defaults to the safe Cancel action")
	_key(KEY_TAB, true)
	_expect(root.gui_get_focus_owner() == close and is_instance_valid(close),
		"Shift+Tab from Cancel goes back to the panel's Return")
	_key(KEY_TAB, true)
	_expect(root.gui_get_focus_owner() == confirm_start and is_instance_valid(confirm_start),
		"Shift+Tab wraps from the panel's first button to its last")
	_key(KEY_TAB)
	_expect(root.gui_get_focus_owner() == close and is_instance_valid(close), "Tab wraps within the confirmation panel")
	_key(KEY_TAB)
	if not _expect(root.gui_get_focus_owner() == cancel and is_instance_valid(cancel),
			"Tab returns to Cancel, not the background"):
		return
	_key(KEY_ENTER)
	await process_frame
	_expect(_game.assessment.page == &"brief" and _game.installed == installed
		and root.gui_get_focus_owner() == _assessment_button("AssessmentClose"),
		"Enter on Cancel rebuilds the briefing with focus still in the panel")

	if await _click_assessment("Assessment_start"):
		_expect(_game.assessment.page == &"confirm" and not _game.is_assessment_active()
			and _game.installed == installed, "Real GUI start opens confirmation without clearing the bench")
	if await _click_assessment("Assessment_cancel"):
		_expect(_game.assessment.page == &"brief" and _game.installed == installed,
			"Real GUI cancel returns to briefing and preserves assembly")
	_key(KEY_ESCAPE)
	await process_frame
	_expect(not _game.assessment_panel.opened() and _game.installed == installed
		and _game.connected == connected and root.gui_get_focus_owner() == tidy,
		"Esc closes F7 and restores the workbench's original focus without mutating assembly")
	_key(KEY_4)
	_expect(orbit._preset_index == 3, "The previously blocked bench key is received again after Esc")
	_key(KEY_ENTER)
	_expect(tidy_presses[0] == 2, "Enter activates the restored workbench button only after the modal closes")


func _assessment_button(node_name: String) -> Button:
	return _game.assessment_panel.find_child(node_name, true, false) as Button


func _click_assessment(node_name: String) -> bool:
	await process_frame
	var button := _assessment_button(node_name)
	if not _expect(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled,
			"Assessment GUI shows " + node_name):
		return false
	_left_click(button.get_global_rect().get_center())
	await process_frame
	return true


func _key(code: Key, shift := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		event.shift_pressed = shift
		root.push_input(event, true)


func _left_click(point: Vector2) -> void:
	_mouse_button(MOUSE_BUTTON_LEFT, point, true)
	_mouse_button(MOUSE_BUTTON_LEFT, point, false)


func _mouse_button(index: MouseButton, position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.position = position
	event.global_position = position
	event.pressed = pressed
	root.push_input(event, true)


func _physics_frames(count: int) -> void:
	for _i in count:
		await physics_frame
