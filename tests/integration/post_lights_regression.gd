extends "res://input/xr/precision_xr_assembly_regression.gd"


func press_case() -> void:
	flick_latch(game.power_light.global_position + Vector3.RIGHT * 0.001, Vector3.LEFT * 0.004)


func lit_debug_leds() -> Array[StringName]:
	var bank: Node3D = game.slot_nodes[&"board"].model.get_node("EZDebugLED")
	var lit: Array[StringName] = []
	for stage: StringName in [&"CPU", &"DRAM", &"VGA", &"BOOT"]:
		var lens := bank.get_node(NodePath(stage)) as MeshInstance3D
		if (lens.material_override as StandardMaterial3D).emission_enabled:
			lit.append(stage)
	return lit


func run() -> void:
	setup_trackers()
	for id in [&"psu", &"board", &"cpu", &"gpu", &"ram_a", &"ram_b", &"ssd"]:
		game.installed[id] = true
	for cable in [&"board", &"cpu_1", &"gpu"]:
		game.connected[cable] = true
	game.ssd_fastened = true
	game.refresh_parts()
	var ports = game.manual_training.procedures
	ports.perform(52, &"ac_cord", &"psu_ac")
	ports.perform(52, &"video_cable", &"gpu_dp")
	ports.perform(52, &"monitor", &"monitor_dp_input")

	# 1) PSU switch off -> case power button does nothing.
	ports.perform(45, &"power_sw", &"jfp1_power")
	press_case()
	verify(not game.powered and lit_debug_leds().is_empty(), "Case button with PSU rocker off leaves the machine off")

	# 2) PSU switch on, POWER SW unplugged -> case power button does nothing.
	ports.remove_placement(45, &"power_sw", &"jfp1_power")
	ports.perform(52, &"psu_switch", &"switch_i", true)
	press_case()
	verify(not game.powered and lit_debug_leds().is_empty(), "Missing POWER SW prevents the case button from powering the board")

	# 3) Connect POWER SW, then walk CPU / DRAM / VGA / BOOT debug LEDs and recover in-place.
	ports.perform(52, &"psu_switch", &"switch_o", true)
	ports.perform(45, &"power_sw", &"jfp1_power")
	ports.perform(52, &"psu_switch", &"switch_i", true)
	verify(game.mains_on() and game.power_switch_connected(), "Wired machine receives mains")

	# CPU fault (unplugged EPS)
	game.connected.erase(&"cpu_1")
	game.refresh_parts()
	press_case()
	verify(game.powered and game.post_fault() == &"CPU" and lit_debug_leds() == [&"CPU"] and not game.display_has_signal(), "Unplugged CPU EPS lights the CPU EZ Debug LED")
	press_case()
	verify(not game.powered and lit_debug_leds().is_empty(), "Powering off extinguishes all EZ Debug LEDs")

	# DRAM fault (one DIMM clip unlocked)
	game.connected[&"cpu_1"] = true
	session.set_ram_clip_open(&"ram_b", 1, true)
	game.refresh_parts()
	press_case()
	verify(game.powered and game.post_fault() == &"DRAM" and lit_debug_leds() == [&"DRAM"] and not game.post_passed() and not game.display_has_signal(), "One unlocked latch on either populated DIMM stops memory training and lights DRAM LED")
	press_case()

	# VGA fault (GPU power unplugged)
	session.set_ram_clip_open(&"ram_b", 1, false)
	game.connected.erase(&"gpu")
	game.refresh_parts()
	press_case()
	verify(game.powered and game.post_fault() == &"VGA" and lit_debug_leds() == [&"VGA"] and not game.display_has_signal(), "Unplugged GPU power lights the VGA EZ Debug LED")
	press_case()

	# BOOT fault (SSD unfastened): BOOT LED lit, firmware display still gets video signal.
	game.connected[&"gpu"] = true
	game.ssd_fastened = false
	game.refresh_parts()
	press_case()
	verify(game.powered and game.post_fault() == &"BOOT" and lit_debug_leds() == [&"BOOT"] and game.display_has_signal(), "Unfastened M.2 SSD lights BOOT LED while still allowing UEFI video output")
	press_case()

	# Fix SSD without resetting -> clean POST and all EZ Debug LEDs off.
	game.ssd_fastened = true
	game.refresh_parts()
	press_case()
	verify(game.powered and game.post_passed() and lit_debug_leds().is_empty() and game.display_has_signal(), "Repairing the fault in place passes POST with all EZ Debug LEDs off")

	# Switching PSU rocker to O while running immediately powers off the machine.
	game.manual_training.perform(52, &"psu_switch", &"switch_o")
	verify(not game.powered and lit_debug_leds().is_empty(), "Flipping PSU rocker to O cuts power immediately")
	finish("Board POST lights")
