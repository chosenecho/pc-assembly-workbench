extends SceneTree
## Exercise the free assembly page against a running machine with POST video.

var game: Node3D
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func choose(menu: OptionButton, id: StringName) -> bool:
	for index in range(1, menu.item_count):
		if menu.get_item_metadata(index) == id:
			menu.select(index)
			menu.item_selected.emit(index)
			return true
	return false

func use_page(source: StringName, target: StringName) -> void:
	var panel = game.manual_panel
	var available := choose(panel._source, source) and choose(panel._target, target)
	check(available, "Page 52 must offer %s -> %s" % [source, target])
	if available:
		panel._primary.pressed.emit()

func choose_xr(menu: Node3D, entries: Array, id: StringName) -> void:
	for entry: Dictionary in entries:
		if entry.id == id:
			menu.confirm()
			return
		menu.next_choice()
	check(false, "XR menu must offer %s" % id)

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	for part in [&"board", &"psu", &"gpu", &"cpu", &"ram_a"]:
		game.installed[part] = true
	for lead in [&"cpu_1", &"gpu"]:
		game.connected[lead] = true
	game.manual_panel.open_page(52)
	use_page(&"video_cable", &"gpu_dp")
	use_page(&"monitor", &"monitor_dp_input")
	use_page(&"keyboard", &"rear_usb")
	use_page(&"ac_cord", &"psu_ac")
	use_page(&"psu_switch", &"switch_i")
	game.powered = true
	check(game.display_has_signal(), "Initial POST video")
	var ports = game.manual_training.procedures
	use_page(&"video_cable", &"unplug_gpu_dp")
	check(not game.display_has_signal() and ports.has_placement(52, &"monitor", &"monitor_dp_input"), "Unplugging GPU DP loses video and preserves monitor input")
	use_page(&"video_cable", &"gpu_dp")
	check(game.display_has_signal(), "Reconnecting GPU DP restores video immediately")
	use_page(&"monitor", &"unplug_monitor_dp")
	check(not game.display_has_signal() and ports.has_placement(52, &"video_cable", &"gpu_dp"), "Disconnecting monitor input loses video and preserves GPU DP")
	use_page(&"monitor", &"monitor_hdmi_input")
	check(not game.display_has_signal() and ports.has_placement(52, &"monitor", &"monitor_hdmi_input"), "HDMI selection has no DP video")
	use_page(&"monitor", &"monitor_dp_input")
	check(game.display_has_signal() and not ports.has_placement(52, &"monitor", &"monitor_hdmi_input"), "Reselecting DP replaces HDMI and restores video immediately")
	game.manual_panel.close()
	var xr_menu: Node3D = load("res://input/xr/precision_xr_menu.tscn").instantiate()
	root.add_child(xr_menu)
	xr_menu.open_manual(game)
	for index in range(3):
		xr_menu.next_choice()
	xr_menu.confirm()
	choose_xr(xr_menu, xr_menu._options.sources, &"monitor")
	choose_xr(xr_menu, xr_menu._options.targets, &"unplug_monitor_dp")
	check(not game.display_has_signal() and game.guide_display._screen_readout.text == "无信号", "XR disconnect immediately updates the workbench screen")
	game.manual_panel.open_page(52)
	use_page(&"monitor", &"monitor_dp_input")
	check(game.display_has_signal() and game.guide_display._screen_readout.text != "无信号", "Desktop reconnection after XR restores the workbench screen")
	check(game.powered and game.mains_on() and ports.has_placement(52, &"keyboard", &"rear_usb"), "Hotplug preserves mains, power and keyboard")
	print("Display hotplug regression: %d failures" % failures)
	quit(int(failures != 0))
