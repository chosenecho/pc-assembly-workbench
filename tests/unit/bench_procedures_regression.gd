extends SceneTree

const PROCEDURE_SCRIPT := "res://workbench/manual/bench_procedures.gd"
var checks := 0
var failures := 0


func _initialize() -> void:
	var script := load(PROCEDURE_SCRIPT) as GDScript
	check(script != null and script.can_instantiate(), "Training procedure module loads")
	if failures == 0:
		check_front_fans(script.new())
		check_cable_ends(script.new())
		check_stations(script.new())
		check_power_and_delivery(script.new())
	print("Bench procedures: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func check_front_fans(bench: RefCounted) -> void:
	var initial: Dictionary = bench.options(48)
	check(has_id(initial.sources, &"fan_front_top") and has_id(initial.sources, &"fan_front_bottom"), "Two independently selectable front fans")
	var bad_source: String = bench.perform(48, &"missing_source", &"sys_fan2")
	var bad_target: String = bench.perform(48, &"fan_front_top", &"missing_target")
	check("未找到" in bad_source and "未找到" in bad_target and bench.options(48) == initial, "Unknown public inputs return a selection error and preserve both slots")
	var wrong: String = bench.perform(48, &"fan_front_top", &"cpu_fan1")
	check("CPU_FAN1" in wrong and not bench.complete(48), "Tower fan header is reserved")
	check(bench.options(48) == initial, "Wrong header leaves both fan leads free")
	bench.perform(48, &"fan_front_bottom", &"sys_fan2")
	check(not bench.complete(48), "Wiring one intake fan leaves the other pending")
	var collision: String = bench.perform(48, &"fan_front_top", &"sys_fan2")
	check("占用" in collision and not bench.complete(48), "Second fan cannot share an occupied header")
	bench.perform(48, &"fan_front_top", &"sys_fan3")
	check(bench.complete(48) and bench.options(48).sources.is_empty(), "Using both free SYS_FAN headers completes step 48")
	bench.reset()
	check(not bench.complete(48) and bench.options(48) == initial, "Reset frees both headers and restores independent fan choices")


func check_cable_ends(bench: RefCounted) -> void:
	var initial: Dictionary = bench.options(32)
	var foreign: String = bench.perform(32, &"foreign_modular", &"psu_eps_a")
	check("针脚" in foreign and bench.options(32) == initial, "A mechanically similar cable from another PSU is rejected without a state change")
	bench.perform(32, &"cable_eps2", &"psu_eps_a")
	bench.perform(32, &"cable_eps1", &"psu_eps_b")
	bench.perform(32, &"cable_gpu", &"psu_gpu16")
	bench.perform(32, &"cable_atx", &"psu_atx10")
	check(not bench.complete(32), "First half of the split modular ATX cable cannot satisfy both sockets")
	check(not has_id(bench.options(32).targets, &"psu_atx10") and has_id(bench.options(32).targets, &"psu_atx18"), "Completing a single branch changes the visible options even while the same source stays selected")
	bench.perform(32, &"cable_atx", &"psu_atx10")
	check(has_id(bench.options(32).sources, &"cable_atx"), "Repeated placement cannot substitute for the second ATX end")
	bench.perform(32, &"cable_atx", &"psu_atx18")
	check(bench.complete(32), "Split ATX ends, both interchangeable EPS leads and dedicated GPU lead are attached")
	bench.perform(47, &"usb_c_lead", &"front_usb_c_header")
	var wrong: String = bench.perform(47, &"usb_a_lead", &"front_usb_c_header")
	check("USB" in wrong and not bench.complete(47), "Distinct front USB plugs cannot claim the same header")
	bench.perform(47, &"usb_a_lead", &"front_usb_a_header")
	check(bench.complete(47), "Both front USB sockets work in reversed wiring order")


func check_stations(bench: RefCounted) -> void:
	var stations := {
		1: ["build_sheet receiving_bench", "ram_b memory_inventory", "ram_a memory_inventory"],
		2: ["gpu open_front_bay"],
		3: ["tool_roll tool_rest", "screw_tray accessory_station", "esd_mat clear_table"],
		4: ["psu_switch switch_o", "ac_cord unplugged_cord", "esd_mat esd_ground", "peripherals peripheral_rest"],
		5: ["cable_panel panel_rack", "glass_panel padded_rack", "case_accessories accessory_station", "case tray_face_up"],
		6: ["cable_eps2 upper_grommet", "front_io_bundle back_channel", "cable_eps1 upper_grommet"],
		28: ["cooler_guard accessory_station", "cleaning_cloth cooler_base", "cleaning_cloth cpu_lid"],
		36: ["gpu_protection packing_bin", "slot_covers screw_tray"],
		45: ["power_sw jfp1_power"],
		46: ["hd_audio jaud1"],
		49: ["cable_gpu gpu_relief", "ties back_channel", "cable_panel back_track", "glass_panel glass_track"],
		50: ["inspection_light cable_sweep", "inspection_light retention_sweep", "case ventilated_stand"],
	}
	for step: int in stations:
		check(not bench.complete(step), "Step %d starts open" % step)
		for pair: String in stations[step]:
			place(bench, step, pair)
		check(bench.complete(step), "Work at station %d is complete" % step)
	for live_step in [0, 7, 31, 51, 55]:
		check(bench.options(live_step).sources.is_empty() and not bench.complete(live_step), "Panel does not complete live/unknown step %d" % live_step)
	var first_plate := bench.placed_target(5, &"glass_panel") as StringName
	check(first_plate == &"padded_rack" and bench.has_placement(49, &"glass_panel", &"glass_track"), "Visual layer can distinguish the glass resting on its pad from a later trial fit")
	bench.reset()
	for step: int in stations:
		check(not bench.complete(step) and not bench.options(step).sources.is_empty(), "Reset reopens station %d" % step)
	check(bench.placed_target(5, &"glass_panel") == &"", "Reset also clears stored placement targets")


func check_power_and_delivery(bench: RefCounted) -> void:
	var no_external_path: String = bench.perform(53, &"keyboard", &"uefi_delete")
	check("键盘" in no_external_path and not bench.has_placement(53, &"keyboard", &"uefi_delete"), "A missing external keyboard or display path prevents entering UEFI")
	var initial: Dictionary = bench.options(52)
	var wrong_video: String = bench.perform(52, &"video_cable", &"board_dp")
	check("4070" in wrong_video and bench.options(52) == initial, "Motherboard video port does not validate the discrete GPU")
	bench.perform(52, &"psu_switch", &"switch_i")
	check(not bench.has_placement(52, &"psu_switch", &"switch_i"), "Power stays off until external preparation is complete")
	for pair: String in ["keyboard rear_usb", "ac_cord psu_ac", "video_cable gpu_dp", "monitor monitor_dp_input", "psu_switch switch_i"]:
		place(bench, 52, pair)
	check(bench.complete(52), "Power and video/keyboard path are ready for the physical case button")
	for pair: String in ["keyboard uefi_delete", "monitor uefi_storage", "monitor uefi_overview"]:
		place(bench, 53, pair)
	var missing_fans: String = bench.perform(53, &"monitor", &"uefi_fans")
	check("风扇" in missing_fans and not bench.complete(53), "Fan channel inspection exposes a disconnected intake lead")
	place(bench, 48, "fan_front_top sys_fan3")
	place(bench, 48, "fan_front_bottom sys_fan2")
	var fan_report: String = bench.perform(53, &"monitor", &"uefi_fans")
	check(fan_report.find("SYS_FAN3") >= 0 and fan_report.find("SYS_FAN3") < fan_report.find("SYS_FAN2"), "UEFI reports the chosen upper and lower tachometer headers in order")
	check(bench.complete(53), "UEFI checks cover memory, processor, NVMe and cooling")
	place(bench, 54, "install_usb usb_boot")
	var wrong_disk: String = bench.perform(54, &"install_usb", &"install_usb")
	check("启动介质" in wrong_disk and not bench.has_placement(54, &"install_usb", &"install_usb"), "Installer will not erase its own USB media")
	place(bench, 54, "install_usb ssd")
	place(bench, 54, "driver_media system_volume")
	var failed_usb: String = bench.perform(54, &"driver_media", &"front_usb_c")
	check("USB-C" in failed_usb and not bench.has_placement(54, &"driver_media", &"front_usb_c"), "An unconnected USB-C front header fails its functional test")
	var failed_audio: String = bench.perform(54, &"test_headset", &"front_audio")
	check("JAUD1" in failed_audio and not bench.has_placement(54, &"test_headset", &"front_audio"), "An unconnected JAUD1 fails the front audio test")
	place(bench, 46, "hd_audio jaud1")
	place(bench, 47, "usb_a_lead front_usb_a_header")
	place(bench, 47, "usb_c_lead front_usb_c_header")
	for pair: String in ["network_cable lan_port", "driver_media front_usb_c", "keyboard rear_usb", "keyboard front_usb_a", "test_headset front_audio", "test_headset rear_audio", "driver_media load_monitor"]:
		place(bench, 54, pair)
	check(not bench.delivery_shutdown(), "Running diagnostics leave the machine powered")
	place(bench, 54, "keyboard os_shutdown")
	check(bench.delivery_shutdown(), "Shutdown request signals the live power controller")
	bench.perform(54, &"power_button", &"restart_case")
	check(bench.delivery_shutdown(), "Premature restart leaves delivery power state untouched")
	for pair: String in ["psu_switch switch_o", "ac_cord unplugged_cord", "glass_panel glass_fasteners", "cable_panel back_fasteners", "ac_cord psu_ac", "psu_switch switch_i"]:
		place(bench, 54, pair)
	check(bench.delivery_shutdown(), "Reapplying standby power still requires a case-button restart")
	place(bench, 54, "power_button restart_case")
	check(not bench.delivery_shutdown() and not bench.complete(54), "Simulated cold restart precedes handover")
	place(bench, 54, "build_sheet delivery_kit")
	check(bench.complete(54), "Verified system and accessory bag complete the delivery")
	bench.reset()
	check(not bench.complete(52) and not bench.complete(53) and not bench.complete(54) and not bench.delivery_shutdown(), "Reset clears startup, UEFI and delivery states")


func place(bench: RefCounted, step: int, pair: String) -> void:
	var ids := pair.split(" ")
	var source := StringName(ids[0])
	var target := StringName(ids[1])
	var visible: Dictionary = bench.options(step)
	var context := "step %d: %s" % [step, pair]
	check(has_id(visible.sources, source) and has_id(visible.targets, target), "Publicly playable " + context)
	for item: Dictionary in visible.sources + visible.targets:
		if typeof(item.id) != TYPE_STRING_NAME or not item.label is String or item.label.is_empty() or item.label == "未知位置":
			check(false, "Missing object/position label for %s in %s" % [item.id, context])
	var feedback: String = bench.perform(step, source, target)
	check(not feedback.is_empty() and bench.has_placement(step, source, target), "Action records its selected target: " + context)


func has_id(entries: Array, id: StringName) -> bool:
	for item: Dictionary in entries:
		if item.id == id:
			return true
	return false


func check(passed: bool, description: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		push_error(description)
