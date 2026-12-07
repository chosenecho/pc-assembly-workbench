extends SceneTree
## Exercise the shared service desk through desktop and XR menu controls.

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func press_choice(panel: CanvasLayer, id: StringName) -> void:
	var button: Button = panel.find_child("Choice_" + str(id), true, false)
	if button == null or not button.is_visible_in_tree():
		check(false, "Missing service choice: %s" % id)
		return
	button.pressed.emit()

func run() -> void:
	var game: Node3D = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	var desk = game.service_desk
	var panel = game.service_panel
	game.service_launcher.pressed.emit()
	check(panel.opened(), "Desktop launcher opens the service desk")
	var hub_ids: Array = desk.choices().map(func(entry: Dictionary): return entry.id)
	check(hub_ids == [&"repair", &"leave"], "The repair ticket is the only playable service order")
	press_choice(panel, &"repair")
	press_choice(panel, &"hint")
	press_choice(panel, &"press")
	var saved_feedback: String = desk.feedback
	press_choice(panel, &"list")
	press_choice(panel, &"leave")
	check(not panel.opened() and game.manual_panel.visible, "Leaving the desk restores the workbench")

	var xr_menu: Node3D = load("res://input/xr/precision_xr_menu.tscn").instantiate()
	root.add_child(xr_menu)
	xr_menu.open_manual(game)
	xr_menu.next_choice()
	xr_menu.confirm()
	check(xr_menu._desk_choices == desk.choices(), "XR handbook opens the same service choices")
	xr_menu.confirm()
	check(desk.feedback == saved_feedback, "XR resumes the desktop repair at the same inspection")
	xr_menu.confirm() # Inspect external power.
	xr_menu.open_manual(game)
	game.service_launcher.pressed.emit()
	for id in [&"inspect_harness", &"switch_off", &"unplug", &"wire"]:
		press_choice(panel, id)
	check(desk.wiring, "Repair wiring station opens after disconnection")
	for id in [&"power_sw", &"jfp1_led", &"jfp1_power"]:
		panel._select_contact(id)
	for id in [&"plug_in", &"switch_on", &"press", &"deliver"]:
		press_choice(panel, id)
	check(desk.current != null and desk.current.finished, "Repair powers up and can be delivered")
	check("1 条线索" in desk.description() and "错接 1 次" in desk.description(), "Delivery includes clue use and wrong pin count")
	check(not game.powered and game.installed.is_empty(), "Repair does not alter the free assembly machine")
	press_choice(panel, &"replay")
	check(desk.current != null and not desk.current.finished and not desk.current.powered, "Replay starts a fresh repair")
	panel.close()
	xr_menu.open_manual(game)
	xr_menu.confirm()
	check(game.manual_training.active, "Handbook training remains available after repair")
	print("Repair service regression: %d failures" % failures)
	quit(int(failures != 0))
