extends "res://input/desktop/precision_desktop_regression.gd"
## Run with --headless --path . --script res://tests/integration/manual_training_regression.gd.

const Manual := preload("res://workbench/manual/assembly_manual.gd")
const GUIDE_STEPS := [7, 19, 24]

var training: RefCounted
var completed_steps: Array[int] = []
var delivery_power: Array[bool] = []


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.training_ready and game.installed.is_empty() and game.connected.is_empty() and not game.powered, "Workbench starts empty and powered off")
	training = game.manual_training
	verify(is_instance_valid(training) and not training.active, "Training is opt-in")
	verify(Manual.STEPS.size() == 54, "Handbook has all 54 numbered steps")
	if failures == 0:
		start_from_handbook()
	if failures == 0:
		check_early_gates()
	if failures == 0:
		assemble_and_deliver()
	if failures == 0:
		check_reset()
	print("Manual training regression: %d/54 steps, delivery power %s, %d checks, %d failures" % [completed_steps.size(), delivery_power, checks, failures])
	quit(int(failures != 0))


func start_from_handbook() -> void:
	game.set_physics_process(false)
	send_key(KEY_F5)
	verify(game.manual_panel.opened(), "F5 opens the in-game handbook")
	var start := game.manual_panel.find_child("StepAction", true, false) as Button
	verify(is_instance_valid(start) and start.is_visible_in_tree() and not start.disabled, "Start training button is available")
	if failures != 0:
		return
	start.pressed.emit()
	verify(training.active and training.current_step() == 1 and game.precision_enabled, "Starting the handbook enters precision at step 1")
	if game.manual_panel.opened():
		send_key(KEY_F5)
	verify(not game.manual_panel.opened(), "Closing the handbook returns input to the workbench")
	session = game.precision
	desktop = game.precision_desktop
	for number in range(1, 55):
		verify(not training.step_done(number), "Empty bench starts with step %d outstanding" % number)


func check_early_gates() -> void:
	# The standoff has no electrical or mechanical prerequisite in free assembly.
	# Attempt the same pickup and full two-turn insertion used later in step 20.
	verify(not game.installation_issue(&"standoff").is_empty(), "Case preparation gates the standoff")
	aim_and_click(game.source_nodes[&"standoff"].model.global_position, &"pick_part")
	verify(session.part_id == &"standoff", "Picked up the loose standoff")
	aim_and_click(game.slot_nodes[&"standoff"].model.global_position, &"install_part")
	verify(not game.installed.has(&"standoff") and not training.step_done(20), "Early insertion leaves the mounting hole empty")
	right_click_release()
	var before: Dictionary = training.options(48)
	training.perform(48, &"fan_front_top", &"sys_fan2")
	game.observe_manual_step(19)
	verify(training.current_step() == 1 and not training.step_done(19) and training.options(48) == before, "Future inspections and valid cable pairs cannot advance the order")


func assemble_and_deliver() -> void:
	# External mains and peripherals (52) precede the first case-button press (51).
	var route := range(1, 51) + [52, 51, 53, 54]
	for number: int in route:
		verify(training.current_step() == number and not training.step_done(number), "Step %d is pending before the player acts (current %d)" % [number, training.current_step()])
		if failures != 0:
			return
		match number:
			12: check_mode_switch()
			45: check_missing_post(number)
			48: check_wrong_fan_header()
			52: check_missing_post(number)
			53: verify(game.powered and game.missing_for_post().is_empty(), "UEFI inspection follows a successful physical POST")
		if failures != 0:
			return
		if number in GUIDE_STEPS:
			game.observe_manual_step(number)
		elif number == 45:
			connect_front_switch()
		elif number == 53:
			inspect_uefi()
		elif number == 54:
			deliver_machine()
		elif Manual.STEPS[number - 1].kind == "action":
			complete_station(number)
		else:
			follow_live_step(number)
		if number == 22:
			verify(game.occupied_screw_holes.size() == 8 and game.fastened_screw_count() == 0, "All eight board screws are seated before tightening begins")
		if number == 23:
			verify(game.fastened_screw_count() == 8, "All eight seated screws are tightened in step 23")
		if number == 36:
			verify(session.pcie_clip_open and not game.installed.has(&"gpu"), "Step 36 finishes with the PCI_E1 latch physically open and the GPU still on the bench")
		verify(training.step_done(number), "Player completed step %d: %s" % [number, Manual.STEPS[number - 1].title])
		if failures != 0:
			return
		completed_steps.append(number)
	verify(game.installed.size() == game.parts.size() and game.fastened_screw_count() == 8, "All parts installed and all eight board screws tightened")
	verify(game.connected.size() == 6 and session.controls.shield_replaced and session.controls.paste_applied, "Six device cables, refitted M.2 shield and thermal paste survive delivery")
	verify(delivery_power == [true, false, true], "Delivery starts powered, shuts down for panels, and reboots")
	verify(game.powered and game.missing_for_post().is_empty() and training.current_step() == 55, "Delivered machine passes POST")
	game.refresh_work_order()
	verify(game.work_order.get("training_complete", false), "Workbench reports the completed delivery")
	for number in range(1, 55):
		verify(training.step_done(number), "Step %d stays complete on delivery" % number)


func check_mode_switch() -> void:
	send_key(KEY_F3)
	verify(not game.precision_enabled and not training.active and game.installed.has(&"cpu"), "Classic view keeps the seated CPU and suspends the handbook")
	send_key(KEY_F3)
	verify(game.precision_enabled and training.active and training.current_step() == 12 and training.step_done(7) and not game.cpu_latch_open, "Returning to precision preserves preparation, inspection and CPU lock")


func check_missing_post(number: int) -> void:
	verify(game.connected.size() == 6, "All six device cables connected before testing supplemental POST gate")
	var missing: PackedStringArray = game.missing_for_post()
	var title: String = Manual.STEPS[number - 1].title
	verify(title in "、".join(missing), "POST identifies missing step %d (%s), got %s" % [number, title, missing])
	aim_and_click(game.power_light.global_position, &"power")
	verify(not game.powered and title in game.status.text and training.current_step() == number, "Case button rejects POST and displays the outstanding task")


func connect_front_switch() -> void:
	send_key(KEY_H)
	verify(game.front_io.is_active(), "H focuses the JFP1 wiring bench in the scene")
	desktop.orbit.snap_to_goal()
	# Hit the loose POWER SW plug and the magnified JFP1 pins 6 and 8.
	click_wiring_bench(Vector3(0.0, 0.023, 0.064))
	verify(training.current_step() == 45, "Picking the front switch alone leaves JFP1 open")
	click_wiring_bench(Vector3(0.01016, 0.020, -0.03484))


func click_wiring_bench(local_point: Vector3) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = game.fixed_camera.unproject_position(game.front_io.to_global(local_point))
	for pressed in [true, false]:
		click.pressed = pressed
		game.precision_input(click)


func inspect_uefi() -> void:
	training.perform(53, &"keyboard", &"uefi_delete")
	var overview: String = training.perform(53, &"monitor", &"uefi_overview")
	var storage: String = training.perform(53, &"monitor", &"uefi_storage")
	verify("7700X" in overview and "32 GB" in overview and "990 PRO" in storage and "2 TB" in storage, "UEFI displays the assembled CPU, dual-DIMM capacity and NVMe drive")
	verify(not training.step_done(53), "UEFI still requires cooling inspection after identifying hardware")
	training.perform(53, &"monitor", &"uefi_fans")


func deliver_machine() -> void:
	# Complete OS installation, drivers and peripheral tests using the offered devices.
	for placement in 32:
		var choices: Dictionary = training.options(54)
		if offers(choices.targets, &"os_shutdown"):
			break
		if not place_from_offered_choices(54, choices):
			verify(false, "Delivery cannot reach system shutdown: %s" % choices)
			return
	delivery_power.append(game.powered)
	training.perform(54, &"keyboard", &"os_shutdown")
	delivery_power.append(game.powered)
	verify(not game.powered, "System shutdown turns off the assembled machine")
	if failures != 0:
		return
	training.perform(54, &"psu_switch", &"switch_o")
	training.perform(54, &"ac_cord", &"unplugged_cord")
	var panels: Dictionary = training.options(54)
	verify(offers(panels.sources, &"glass_panel") and offers(panels.sources, &"cable_panel"), "Both panels await fastening with the supply disconnected")
	aim_and_click(game.power_light.global_position, &"power")
	verify(not game.powered and training.options(54) == panels, "Pressing the case switch with panels open and AC disconnected keeps delivery powered off")
	if failures != 0:
		return
	training.perform(54, &"glass_panel", &"glass_fasteners")
	training.perform(54, &"cable_panel", &"back_fasteners")
	training.perform(54, &"ac_cord", &"psu_ac")
	var supply: Dictionary = training.options(54)
	verify(offers(supply.targets, &"switch_i"), "Reconnecting AC leaves the supply switch at O")
	aim_and_click(game.power_light.global_position, &"power")
	verify(not game.powered and training.options(54) == supply, "Closed panels and AC alone cannot power a supply left at O")
	if failures != 0:
		return
	training.perform(54, &"psu_switch", &"switch_i")
	var restart: Dictionary = training.options(54)
	verify(offers(restart.targets, &"restart_case"), "The restored supply enables the delivery restart")
	aim_and_click(game.power_light.global_position, &"power")
	delivery_power.append(game.powered)
	verify(game.powered and offers(training.options(54).targets, &"delivery_kit"), "Pressing the case switch boots the machine and records its delivery restart")
	training.perform(54, &"build_sheet", &"delivery_kit")


func offers(entries: Array, id: StringName) -> bool:
	return entries.any(func(entry: Dictionary) -> bool: return entry.id == id)


func check_wrong_fan_header() -> void:
	var before: Dictionary = training.options(48)
	var error: String = training.perform(48, &"fan_front_top", &"cpu_fan1")
	verify("CPU_FAN1" in error and not training.step_done(48) and training.options(48) == before, "An intake fan plugged into CPU_FAN1 leaves both leads available")


func complete_station(number: int) -> void:
	for placement in 32:
		if training.step_done(number):
			return
		if not training.can_act(number):
			game.refresh_work_order()
			if number == 36:
				verify(not session.pcie_clip_open and not game.work_order.get("panel_action", false), "Clearing the bracket and packaging leaves step 36 waiting for the physical PCI_E1 latch")
			follow_live_step(number)
			return
		var choices: Dictionary = training.options(number)
		if not place_from_offered_choices(number, choices):
			verify(false, "Step %d offers no usable pair at placement %d: %s" % [number, placement + 1, choices])
			return
	verify(training.step_done(number), "Step %d exceeded the workstation placement budget" % number)


func place_from_offered_choices(number: int, choices: Dictionary) -> bool:
	for source: Dictionary in choices.sources:
		for target: Dictionary in choices.targets:
			training.perform(number, source.id, target.id)
			if training.step_done(number) or training.options(number) != choices:
				return true
	return false


func follow_live_step(number: int) -> void:
	var previous := {}
	var repeats := 0
	for action in 64:
		if training.step_done(number):
			return
		game.refresh_work_order()
		var order: Dictionary = game.work_order
		verify(order.get("step_number", 0) == number and order.target is Vector3 and order.target.is_finite(), "Step %d has a live workbench marker" % number)
		if failures != 0:
			return
		repeats = repeats + 1 if order == previous else 0
		if repeats > 2:
			verify(false, "Step %d stalled at action %d, %s / %s, hotspot %s" % [number, action, order.title, order.detail, desktop._hover.get("prompt", "")])
			return
		previous = order
		var title: String = order.title
		if title.ends_with("放回十字螺丝刀") or title.ends_with("放回硅脂针管"):
			right_click_release()
			continue
		var at: Vector3 = order.target
		desktop.orbit.focus_point(at, 0.30)
		desktop.orbit.snap_to_goal()
		var motion := InputEventMouseMotion.new()
		motion.position = game.fixed_camera.unproject_position(at)
		desktop.handle_input(motion)
		tick(2)
		if desktop._hover.get("kind") == &"drive_screw":
			aim_and_drive(at)
		else:
			aim_and_click(at, &"", 0.30)
	verify(training.step_done(number), "Step %d exceeded its live input budget" % number)


func check_reset() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_R
	key.pressed = true
	root.push_input(key)
	game._physics_process(game.RESET_HOLD_SECONDS)
	key.pressed = false
	root.push_input(key)
	verify(game.installed.is_empty() and game.connected.is_empty() and not game.powered, "Holding R clears parts, cables and power")
	verify(training.active and training.current_step() == 1, "Reset returns the enrolled player to step 1")
	for number in range(1, 55):
		verify(not training.step_done(number), "Reset clears step %d" % number)
