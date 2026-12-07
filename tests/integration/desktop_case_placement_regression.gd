extends "res://tests/integration/precision_full_desktop_regression.gd"
## Pick and place large parts without changing the default overview camera.

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	for cursor in [Vector2(0.18, 0.42), Vector2(0.78, 0.42)]:
		for id: StringName in [&"board", &"populated_board", &"gpu", &"psu", &"fan", &"cooler"]:
			_check_transfer(id, cursor)
	finish()


func _check_transfer(scenario: StringName, cursor: Vector2) -> void:
	game.reset_build()
	desktop.set_view_preset(0, true)
	var id := &"board" if scenario == &"populated_board" else scenario
	game.installed[&"standoff"] = true
	if scenario == &"populated_board" or id in [&"gpu", &"cooler"]:
		for child in [&"cpu", &"ram_a", &"ram_b", &"ssd"]:
			game.installed[child] = true
		game.ssd_fastened = true
	if id in [&"gpu", &"cooler"]:
		game.installed[&"board"] = true
		session.pcie_clip_open = true
	if id == &"cooler":
		var kit: CoolerMount = session.controls.cooler_mount
		for piece in kit._pieces:
			if piece.kind in [CoolerMount.Kind.STOCK_SCREW, CoolerMount.Kind.STOCK_RAIL]:
				piece.state = CoolerMount.State.TRAY
				piece.slot = piece.index
			else:
				kit._seat_piece(piece, piece.index)
				piece.state = CoolerMount.State.FIXED if piece.kind == CoolerMount.Kind.KIT_SCREW else CoolerMount.State.ON_BOARD
		kit._sync_visuals()
		for site in session.controls.PASTE_SITES.size():
			session.controls.filled_sites[site] = true
	game.refresh_parts()
	var source: Node3D = game.source_nodes[id].model
	var slot: Node3D = game.slot_nodes[id].model
	click_in_current_view(source.to_global(Vector3(-game.parts[id].size.x * 0.48, 0, 0)) if id == &"board" else source.global_position)
	wait_idle()
	verify(session.part_id == id, "%s overview pickup" % scenario)
	if session.part_id != id:
		return
	var motion := InputEventMouseMotion.new()
	motion.position = cursor * root.get_visible_rect().size
	motion.global_position = motion.position
	root.push_input(motion, true)
	tick(24)
	click_in_current_view(slot.global_position)
	var previous := -1
	for frame in 300:
		if not desktop.is_busy():
			break
		tick()
		if id == &"psu" and cursor.x > 0.7 and desktop._queue.size() != previous:
			previous = desktop._queue.size()
			print("[DEBUG-psu] ", frame, " actual=", session.item.global_position if session.item else Vector3.ZERO, " step=", desktop._active_step.get("part_pose", Transform3D.IDENTITY).origin, " hands=", session.primary, " ",session.secondary)
	tick(2)
	verify(game.installed.has(id), "%s seats after moving pointer to %s" % [scenario, cursor])
