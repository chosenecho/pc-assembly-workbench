extends "res://tests/integration/precision_full_desktop_regression.gd"


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	for id: StringName in [&"ssd", &"gpu", &"cpu"]:
		aim_and_click(game.source_nodes[id].model.global_position, &"pick_part", 0.45)
		verify(session.part_id == id, "Picked up %s" % id)
		game.refresh_work_order()
		verify("放回" in game.work_order.title, "Work order explains the blocked %s" % id)
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(1, 1)
		root.push_input(motion, true)
		game._physics_process(STEP)
		verify("左键安装" not in game.prompt.text and "[X]" in game.prompt.text, "Off-target HUD offers X key return for %s" % id)
		var target: Dictionary = desktop._hotspots[0]
		verify(not target.get("message", "").is_empty() and target.message in game.prompt.text and target.message in game.work_order.detail, "HUD and work order name the same blocker for %s" % id)
		aim_and_click(session.mount_pose().origin, &"blocked")
		verify(session.part_id == id and not game.installed.has(id), "Blocked click keeps %s held" % id)
		if id == &"ssd" and session.part_id == id:
			var cover: Node3D = session.controls.m2_cover
			cover._location = M2Cover.Location.TRAY
			tick(1)
			verify(desktop._hover.get("kind") == &"install_part", "Parked cover unlocks the held SSD immediately")
			click_in_current_view(session.mount_pose().origin)
			verify(desktop.is_busy(), "A ready socket starts insertion")
			cover._location = M2Cover.Location.FACTORY
			wait_idle()
			verify(session.part_id == id, "SSD remains held when its socket becomes blocked during insertion")
		right_click_release()
		verify(session.part_id == &"" and game.source_nodes[id].model.visible, "Explicit right-click returns %s" % id)
	pick_and_install_part(&"psu")
	var gpu_ports: Dictionary = game.cable_ports[&"gpu"]
	aim_and_click(gpu_ports.start.global_position, &"pick_cable", 0.36)
	verify(session.cable_id == &"gpu", "GPU power lead can be picked before the GPU is installed")
	game.refresh_work_order()
	verify("放回" in game.work_order.title, "Work order offers to return the GPU lead")
	aim_and_click(gpu_ports.end.global_position, &"blocked")
	verify(session.cable_id == &"gpu", "Absent graphics card keeps its power lead in hand")
	right_click_release()
	verify(session.cable_id == &"" and gpu_ports.start.visible, "Right-click returns the blocked GPU lead")
	finish()
