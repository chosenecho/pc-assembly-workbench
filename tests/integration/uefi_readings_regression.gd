extends "res://tests/integration/precision_full_desktop_regression.gd"
## Stage the electrical platform, then introduce and repair thermal omissions on
## the same machine using the normal controls. No resets between measurements.

func run() -> void:
	open_workbench()
	var training: RefCounted = game.manual_training
	var cover: Node3D = session.controls.m2_cover
	for id: StringName in [&"standoff", &"board", &"cpu", &"ram_a", &"ssd", &"psu"]:
		game.installed[id] = true
	game.ssd_fastened = true
	var kit: Node3D = session.controls.cooler_mount
	for piece in kit._stock_screws + kit._stock_rails:
		piece.state = CoolerMount.State.TRAY
		piece.slot = piece.index
	for piece in kit._spacers + kit._bridges + kit._kit_screws:
		piece.state = CoolerMount.State.FIXED if piece.kind == CoolerMount.Kind.KIT_SCREW else CoolerMount.State.ON_BOARD
		kit._seat_piece(piece, piece.index)
	kit._sync_visuals()
	game.refresh_parts()
	# Drive, lift and park the cover. Deliberately leave its liner attached.
	park_cover()
	refit_cover()
	verify(cover.replaced() and not cover.liner_peeled, "M.2 cover physically refits over its protective film")
	game.peel_cooler_base_guard()
	pick_and_install_part(&"cooler")
	verify(game.set_cooler_fan_removed(false), "Clip NF-A15 fan onto mounted NH-D15S tower")
	verify(not session.controls.paste_applied, "A dry cooler can seat on the fastened mounting kit")
	game.installed[&"gpu"] = true
	game.installed[&"fan"] = true
	for lead: StringName in [&"board", &"cpu_1", &"gpu", &"rear_fan"]:
		game.connected[lead] = true
	game.refresh_parts()
	verify(game.connect_cable(&"cpu_fan"), "Connect cooler lead through CPU_FAN")
	training.perform(45, &"power_sw", &"jfp1_power")
	training.perform(48, &"fan_front_top", &"sys_fan3")
	training.perform(48, &"fan_front_bottom", &"sys_fan2")
	for pair in [[&"ac_cord", &"psu_ac"], [&"video_cable", &"gpu_dp"], [&"monitor", &"monitor_dp_input"]]:
		training.perform(52, pair[0], pair[1])
	power_up()
	var first: Dictionary = game.hardware_readings()
	verify(first.memory_gb == 16 and first.memory_slots == PackedStringArray(["DIMMA2"]), "Only the installed module contributes capacity")
	verify(first.cpu_hot and first.ssd_hot and first.fan_rpm[&"cpu_fan"] == 1500, "Unpeeled SSD and dry CPU have high temperatures despite fan speed")
	verify(first.front_headers[&"fan_front_top"] == &"sys_fan3" and first.front_headers[&"fan_front_bottom"] == &"sys_fan2", "Tachometer follows the actual lead after swapping the front headers")
	verify(first.fan_rpm.values().min() > 0, "All four connected physical fans publish a tach signal")
	game.manual_panel.open_page(53)
	var readout: String = game.guide_display._screen_readout.text
	verify(readout == game.manual_panel._firmware_values.text and "88 °C 高温" in readout and "81 °C 高温" in readout, "Monitor and manual show the same thermal readings")
	game.manual_panel.close()
	var xr_menu: Node3D = load("res://input/xr/precision_xr_menu.tscn").instantiate()
	root.add_child(xr_menu)
	xr_menu.open_manual(game)
	for _choice in 4:
		xr_menu.next_choice()
	xr_menu.confirm()
	verify(xr_menu._detail.text == readout, "Free assembly XR reader opens live UEFI from the menu")
	xr_menu.queue_free()
	power_down()
	# Remove the dry tower. Move it back to the mat before applying paste.
	verify(game.disconnect_cable(&"cpu_fan"), "Unplug CPU fan before rework")
	aim_and_click(game.cooler_center_fan.global_position, &"toggle_cooler_fan")
	var cooler: Node3D = game.slot_nodes[&"cooler"].model
	aim_and_click(cooler.global_position, &"remove_mount")
	verify(not game.installed.has(&"cooler"), "Tower lifts off for paste rework")
	if failures:
		finish()
		return
	# With GPU and tower out of the way, the film can be peeled and cover retorqued.
	verify(game.disconnect_cable(&"gpu"), "Unplug GPU for clearance")
	aim_and_click(session.controls.gpu_latch_position(), &"remove_gpu")
	park_cover()
	aim_and_click(cover.liner_tab.global_position, &"peel_m2_film", 0.24)
	refit_cover()
	verify(cover.liner_peeled and cover.replaced(), "Refitted M.2 cover is removable for film repair")
	aim_and_click(session.controls.paste_tool.global_position, &"pick_paste")
	var cpu: Node3D = game.slot_nodes[&"cpu"].model
	for site: Vector3 in session.controls.PASTE_SITES:
		aim_and_click(cpu.to_global(site + Vector3.UP * 0.0038), &"apply_paste", 0.20)
	right_click_release()
	pick_and_install_part(&"cooler")
	pick_and_install_part(&"gpu")
	verify(game.connect_cable(&"gpu"), "Reconnect GPU after M.2 repair")
	training.perform(52, &"video_cable", &"gpu_dp")
	if not game.cooler_fan_removed:
		aim_and_click(game.cooler_center_fan.global_position, &"toggle_cooler_fan")
	power_up()
	var parked: Dictionary = game.hardware_readings()
	verify(parked.cpu_hot and parked.fan_rpm[&"cpu_fan"] == 0 and not parked.ssd_hot, "Parked NF-A15 has zero RPM with good paste and repaired SSD")
	power_down()
	aim_and_click(game.cooler_center_fan.global_position, &"toggle_cooler_fan")
	power_up()
	var unplugged: Dictionary = game.hardware_readings()
	verify(unplugged.cpu_hot and unplugged.cpu_c < parked.cpu_c and unplugged.fan_rpm[&"cpu_fan"] == 0, "Refitting the fan without power still leaves the CPU hot")
	power_down()
	verify(game.connect_cable(&"cpu_fan"), "Reseat CPU_FAN to complete the repair")
	training.perform(48, &"fan_front_top", &"unplug_front_fan")
	power_up()
	var repaired: Dictionary = game.hardware_readings()
	verify(repaired.cpu_c == 40 and repaired.ssd_c == 37 and not repaired.cpu_hot and not repaired.ssd_hot, "Both thermal readings return to baseline after rework")
	verify(repaired.fan_rpm[&"cpu_fan"] == 820 and repaired.fan_rpm[&"fan_front_top"] == 0 and repaired.fan_rpm[&"fan_front_bottom"] > 0, "Unplugging one front fan affects only its own reading")
	power_down()
	verify(game.manual_training.firmware_readout() == "无信号" and game.hardware_readings().fan_rpm.values().max() == 0, "Shutdown clears the monitor and all tachometers")
	print("UEFI thermal rework: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func power_up() -> void:
	game.manual_training.perform(52, &"psu_switch", &"switch_i")
	game.power_on()
	verify(game.post_passed() and game.display_has_signal(), "Thermal omissions permit POST and diagnosis")


func power_down() -> void:
	game.power_on()
	game.manual_training.perform(52, &"psu_switch", &"switch_o")


func park_cover() -> void:
	var cover: Node3D = session.controls.m2_cover
	pick_driver()
	for screw: Fasteners.Fastener in cover.screws:
		aim_and_drive(screw.contact_point())
	park_driver()
	aim_and_click(cover.cover.global_position, &"pick_m2_cover", 0.28)
	aim_and_click(cover.tray_pose().origin, &"park_m2_cover", 0.30)


func refit_cover() -> void:
	var cover: Node3D = session.controls.m2_cover
	aim_and_click(cover.cover.global_position, &"pick_m2_cover", 0.28)
	aim_and_click(cover.seat_pose().origin, &"refit_m2_cover", 0.28)
	pick_driver()
	for screw: Fasteners.Fastener in cover.screws:
		aim_and_drive(screw.contact_point())
	park_driver()
