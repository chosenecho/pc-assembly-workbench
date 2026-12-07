extends "res://tests/integration/precision_full_desktop_regression.gd"


func click_pixel(point: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	root.push_input(move, true)
	send_mouse_button(point, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(point, MOUSE_BUTTON_LEFT, false)


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	click_in_current_view(game.source_nodes[&"psu"].model.global_position)
	tick(1)
	var target: Dictionary = desktop._hotspots[0]
	verify(target.has("badge"), "Power supply mount label appears during the pickup reach")
	if failures:
		finish()
		return
	click_pixel((target.badge as Rect2).get_center())
	wait_idle(450)
	verify(game.installed.has(&"psu"), "Clicking the label during pickup installs the power supply")
	# Zoom into the source so the blocked mount is outside the viewport.
	aim_and_click(game.source_nodes[&"gpu"].model.global_position, &"pick_part", 0.22)
	var issue: String = desktop._hotspots[0].message
	verify(not issue.is_empty() and issue in desktop.readout() and "F" in desktop.readout(), "Offscreen blocked mount explains the prerequisite and focus key")
	send_key(KEY_F)
	tick(45)
	target = desktop._hotspots[0]
	verify(target.has("badge"), "F brings the blocked GPU mount back into view")
	if target.has("badge"):
		click_pixel((target.badge as Rect2).get_center())
		verify(issue in game.status.text and session.part_id == &"gpu", "Blocked label names the actual prerequisite and keeps the GPU held")
	right_click_release()
	send_key(KEY_1)
	tick(45)
	click_in_current_view(game.source_nodes[&"fan"].model.global_position)
	tick(1)
	click_pixel(Vector2(20, root.get_visible_rect().size.y * 0.5))
	wait_idle()
	verify(session.part_id == &"fan" and not game.installed.has(&"fan"), "Blank click during pickup leaves fan held")
	right_click_release()
	click_in_current_view(game.source_nodes[&"fan"].model.global_position)
	tick(1)
	click_pixel((desktop._hotspots[0].badge as Rect2).get_center())
	right_click_release()
	verify(session.part_id == &"" and not game.installed.has(&"fan"), "Canceling during the reach discards the queued installation")
	finish()
