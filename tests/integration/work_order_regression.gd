extends "res://input/desktop/precision_desktop_regression.gd"
## Reuse the desktop input fixture to follow the same markers a player receives.

const WorkOrder := preload("res://workbench/work_order.gd")


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	var order := WorkOrder.snapshot(game)
	verify(order.has_all(["steps", "done", "current", "title", "detail", "target", "ready", "powered"]), "Work order exposes a complete snapshot")
	if failures == 0:
		check_classic()
		check_precision()
	print("Work order regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func state() -> Dictionary:
	var order := WorkOrder.snapshot(game)
	verify(order.steps.size() in range(1, 9) and order.steps.size() == order.done.size(), "Each visible stage has a completion flag")
	var first: int = order.done.find(false)
	verify(order.current == (order.steps.size() if first < 0 else first), "Current is the first incomplete stage")
	verify(order.ready == game.missing_for_post().is_empty() and order.powered == game.powered, "Ready and powered match the workbench")
	verify(order.target is Vector3 and order.target.is_finite() and not order.title.is_empty() and order.detail.length() in range(1, 76), "Concise action and finite world target")
	return order


func points_at(position: Vector3, explanation: String) -> void:
	var order := state()
	verify(order.target.distance_to(position) < 0.002, "%s [%s / %s]" % [explanation, order.title, order.detail])


func fit(id: StringName) -> void:
	game.pick_part(id)
	game.rotate_part(-game.held_turn)
	game.install_part(id)


func check_classic() -> void:
	points_at(game.source_nodes[&"standoff"].target.global_position, "Start at the spare standoff")
	game.pick_part(&"standoff")
	points_at(game.slot_nodes[&"standoff"].target.global_position, "Carried standoff points to its case hole")
	game.install_part(&"standoff")
	fit(&"psu")
	fit(&"fan")
	game.select_cable(&"rear_fan")
	points_at(game.cable_ports[&"rear_fan"].end.global_position, "An early cable can be routed out of order")
	game.connect_cable(&"rear_fan")
	fit(&"board")
	points_at(game.screw_piles[BoardScrew.DEFINITION_ID].global_position, "Unfastened board needs a screw from the pile")
	for index in game.screw_targets.size():
		game.pick_screw_from_pile(BoardScrew.DEFINITION_ID)
		if index == 0:
			points_at(game.screw_targets[0].global_position, "Stored screw points to an empty hole")
		game.seat_board_screw(index)
		var seated: BoardScrew = game.occupied_screw_holes[index]
		if index == 0:
			points_at(seated.global_position, "Seated screw still needs tightening")
		game.interact_with_screw(seated)
	points_at(game.latch_target.global_position, "Open AM5 latch before picking CPU")
	game.toggle_latch()
	fit(&"cpu")
	points_at(game.latch_target.global_position, "Close AM5 latch after seating CPU")
	game.toggle_latch()
	fit(&"ram_a")
	fit(&"ram_b")
	fit(&"ssd")
	points_at(game.ssd_lock.global_position, "M.2 needs the tail lock")
	game.fasten_ssd()
	fit(&"cooler")
	game.toggle_radiator()
	points_at(game.to_global(game.RADIATOR_POSITION), "GPU clearance requires removing the front radiator")
	game.toggle_radiator()
	fit(&"gpu")
	for id: StringName in game.CONNECTIONS:
		if game.connected.has(id):
			continue
		points_at(game.cable_ports[id].start.global_position, "Missing cable points to its source: %s" % id)
		game.select_cable(id)
		points_at(game.cable_ports[id].end.global_position, "Picked cable points to its matching socket: %s" % id)
		game.connect_cable(id)
	points_at(game.to_global(game.POWER_POSITION), "Ready system points to power button")
	verify(state().ready and not state().powered, "Ready before POST")
	game.power_on()
	var finished := state()
	verify(finished.current == finished.steps.size() and finished.ready and finished.powered, "POST completes all stages")
	game.power_on()
	verify(state().current == finished.steps.size() - 1, "Powering off reopens POST")
	game.connect_cable(&"gpu")
	points_at(game.cable_ports[&"gpu"].start.global_position, "Unplugged GPU immediately needs its cable again")
	game.reset_build()
	verify(state().done.count(true) == 0, "Reset clears completed stages")


func check_precision() -> void:
	game.set_precision_mode(true)
	session = game.precision
	desktop = game.precision_desktop
	game.set_physics_process(false)
	points_at(session.controls.lever_tip(), "Precision begins on the bench motherboard")
	game.set_precision_latch(true)
	points_at(game.source_nodes[&"cpu"].model.global_position, "Open latch enables CPU pickup")
	verify(game.finish_precision_install(&"cpu"), "Place CPU on the bench")
	game.set_precision_latch(false)
	points_at(session.controls.clip_tip_position(&"ram_a", 0, 0), "Bench DIMM requires first clip")
	session.set_ram_clip_open(&"ram_a", 0, true)
	points_at(session.controls.clip_tip_position(&"ram_a", 0, 1), "Other end of DIMMA2 needs opening")
	game.set_precision_mode(false)
	points_at(game.source_nodes[&"standoff"].target.global_position, "Classic resumes at the required standoff")
	verify(state().done.count(true) == 1, "Bench CPU remains complete with motherboard outside the case")
	game.set_precision_mode(true)
	points_at(session.controls.clip_tip_position(&"ram_a", 0, 1), "Re-entering precision uses the surviving clip state")
	check_precision_reset_hold()
	game.set_precision_mode(false)
	fit(&"standoff")
	fit(&"board")
	game.pick_screw_from_pile(BoardScrew.DEFINITION_ID)
	game.set_precision_mode(true)
	var early := state()
	verify(early.steps[early.current] == "主板入箱", "Seating the board early prioritizes its fastening stage")
	points_at(game.screw_piles[BoardScrew.DEFINITION_ID].global_position, "Early case assembly guides the player to screws")
	game.set_precision_mode(false)
	game.pick_screw_from_pile(BoardScrew.DEFINITION_ID)
	game.seat_board_screw(0)
	game.set_precision_mode(true)
	var entries_before: Dictionary = session.tools.board_fasteners.duplicate()
	var before := state()
	verify(not before.done[before.current] and before == WorkOrder.snapshot(game), "Repeated polling leaves the same outstanding action")
	verify(session.tools.board_fasteners == entries_before and game.fastened_screw_count() == 0, "Reading a seated classic screw leaves its fastener state untouched")
	game.reset_build()
	check_xr_contacts()
	game.reset_build()
	follow_precision_markers()


func check_precision_reset_hold() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_R
	event.pressed = true
	root.push_input(event)
	game._physics_process(0.7)
	verify(game.guide_display._reset_panel.visible and game.installed.has(&"cpu"), "Precision mode previews reset with the CPU still installed")
	event.pressed = false
	root.push_input(event)
	game._physics_process(0.8)
	verify(not game.guide_display._reset_panel.visible and game.installed.has(&"cpu"), "Short R preserves the CPU and closes the progress indicator")
	event.pressed = true
	root.push_input(event)
	game.toggle_comfort_settings()
	game._physics_process(1.3)
	game.toggle_comfort_settings()
	verify(game.installed.has(&"cpu"), "Opening settings cancels a pending precision reset")
	event.pressed = false
	root.push_input(event)
	event.pressed = true
	root.push_input(event)
	game._physics_process(game.RESET_HOLD_SECONDS)
	verify(game.installed.is_empty() and not game.guide_display._reset_panel.visible, "Full precision reset clears the board")
	event.pressed = false
	root.push_input(event)


func check_xr_contacts() -> void:
	# Supply tracked controller poses at the displayed points without a physical headset.
	var adapter: Node3D = game.PrecisionXR.new()
	game.add_child(adapter)
	game.precision_xr = adapter
	game.set_precision_latch(true)
	var point: Vector3 = state().target
	session.set_hand(0, Transform3D(Basis.IDENTITY, point), true, false, false, true)
	session.update_hands(STEP)
	verify(session.part_id == &"cpu", "Pointing at the CPU marker pinches a real edge contact")
	session.set_hand(0, Transform3D.IDENTITY, false, false, false, true)
	session.update_hands(STEP)
	game.finish_precision_install(&"cpu")
	game.set_precision_latch(false)
	for end in 2:
		session.set_ram_clip_open(&"ram_a", end, true)
	point = state().target
	session.set_hand(0, Transform3D(Basis.IDENTITY, point), false, true, false, true)
	session.update_hands(STEP)
	verify(session.part_id == &"ram_a", "The first DIMM marker is grippable")
	point = state().target
	session.set_hand(1, Transform3D(Basis.IDENTITY, point), false, true, false, true)
	session.update_hands(STEP)
	verify(session.secondary == 1, "The next DIMM marker brings the other hand to its own grip")
	points_at(game.slot_nodes[&"ram_a"].model.global_position, "With both ends held the marker moves to DIMMA2")
	game.precision_xr = null
	adapter.queue_free()


func follow_precision_markers() -> void:
	# Only use the suggested world point and the mouse actions offered by the game.
	# A stalled point detects a stale or inaccessible hotspot even if its text looks plausible.
	var previous := {}
	var repeats := 0
	for action in 180:
		var order := state()
		if order.powered:
			verify(order.ready and order.current == order.steps.size(), "Following precision markers reaches POST")
			return
		repeats = repeats + 1 if previous == order else 0
		if repeats > 2:
			verify(false, "Marker stalls at action %d, %s, last hotspot %s" % [action, order.title, desktop._hover.get("prompt", "")])
			return
		previous = order
		var target: Vector3 = order.target
		if order.title in ["放回十字螺丝刀", "放回硅脂针管"]:
			right_click_release()
			continue
		desktop.orbit.focus_point(target, 0.30)
		desktop.orbit.snap_to_goal()
		var motion := InputEventMouseMotion.new()
		motion.position = game.fixed_camera.unproject_position(target)
		desktop.handle_input(motion)
		tick(2)
		if desktop._hover.get("kind") == &"drive_screw":
			aim_and_drive(target)
		else:
			aim_and_click(target, &"", 0.30)
	verify(false, "Precision work order exceeded the interaction budget before POST")
