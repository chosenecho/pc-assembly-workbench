extends "res://tests/integration/precision_full_desktop_regression.gd"
## Complete assessment through desktop input, from the F7 entry to a scored cold start.

const FRONT_WIRING := {
	&"wire_45": {&"power_sw": &"jfp1_power"},
	&"wire_46": {&"hd_audio": &"jaud1"},
	&"wire_47": {&"usb_a_lead": &"front_usb_a_header", &"usb_c_lead": &"front_usb_c_header"},
	&"wire_48": {&"fan_front_top": &"sys_fan2", &"fan_front_bottom": &"sys_fan3"},
}


func run() -> void:
	open_workbench()
	if not failures:
		verify(await take_exam(), "Reached the visible full-score submission")
	print("Assessment desktop regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func press_buttons(actions: Array) -> bool:
	for action: StringName in actions:
		await process_frame
		var button := game.assessment_panel.find_child("Assessment_" + str(action), true, false) as Button
		var available := is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled
		verify(available, "Assessment offers %s" % action)
		if not available:
			return false
		button.grab_focus()
		send_key(KEY_SPACE)
	return true


func take_exam() -> bool:
	send_key(KEY_F7)
	if not await press_buttons([&"start", &"confirm_start"]):
		return false
	verify(game.is_assessment_active() and not game.assessment_panel.opened(), "Confirming F7 assessment returns to the 3D bench")
	verify(game.installed.is_empty() and game.connected.is_empty() and not game.powered, "Candidate starts with loose parts, unplugged cables and no power")
	send_key(KEY_TAB)
	tick(2)
	verify(not session.guides_visible, "Tab keeps contact guides hidden in assessment")
	verify(not game.guide_display.locate.is_visible_in_tree() and not game.guide_display._reticle.is_visible_in_tree(), "Assessment hides the locate button and world target")
	verify(not session.controls.cooler_mount._step_label.is_visible_in_tree() and not session.controls.m2_cover._label.is_visible_in_tree(), "Cooler and SSD trays hide procedural labels")
	if failures or not assemble_desktop_pc(false):
		return false
	for station: StringName in FRONT_WIRING:
		send_key(KEY_F7)
		if not await press_buttons([&"wiring", station]):
			return false
		verify(game.front_io.is_active() and not game.assessment_panel.opened(), "Opening %s exposes the wiring bench" % station)
		desktop.orbit.snap_to_goal()
		for plug: StringName in FRONT_WIRING[station]:
			click_front_panel_contact(plug)
			click_front_panel_contact(FRONT_WIRING[station][plug])
		verify(not game.front_io.is_active(), "Mouse seats every front-panel lead in %s" % station)
		if failures:
			return false
	send_key(KEY_F7)
	if not await press_buttons([&"supply", &"dp", &"input", &"keyboard", &"ac", &"rocker"]):
		return false
	send_key(KEY_F7)
	verify(game.mains_on() and not game.powered, "Applying AC waits for the case button")
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(game.post_passed() and game.display_has_signal(), "First case-button press passes POST and produces DP output")
	check_healthy_monitor()
	send_key(KEY_F7)
	if not await press_buttons([&"delivery", &"shutdown", &"home", &"supply", &"rocker", &"ac"]):
		return false
	verify(not game.powered and not game.mains_on(), "Cabinet is shut down and isolated before closing")
	if not await press_buttons([&"home", &"delivery", &"cover"]):
		return false
	verify(game.assessment.glass and game.assessment.back, "Both side panels are fastened")
	if not await press_buttons([&"home", &"supply", &"ac", &"rocker"]):
		return false
	send_key(KEY_F7)
	verify(game.mains_on() and not game.powered, "Restoring power on the closed case waits for a fresh press")
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(game.post_passed() and game.display_has_signal(), "Closed case starts cold and again produces DP output")
	check_healthy_monitor()
	send_key(KEY_F7)
	if not await press_buttons([&"submit"]):
		return false
	await process_frame
	var title := game.assessment_panel.find_child("AssessmentTitle", true, false) as Label
	verify(is_instance_valid(title) and title.is_visible_in_tree() and "100 / 100" in title.text, "Submitted report displays 100 / 100")
	var report: Dictionary = game.assessment.report
	verify(report.total == 100 and report.maximum == 100 and report.rows.size() == 7, "Full build earns 100 across seven categories")
	for row: Dictionary in report.rows:
		verify(row.earned == row.max and row.reasons.is_empty(), "%s: %s / %s %s" % [row.label, row.earned, row.max, row.reasons])
	return failures == 0


func check_healthy_monitor() -> void:
	verify_firmware_screen()
	var screen: Label3D = game.guide_display._screen_readout
	for expected in ["40 °C", "37 °C", "820 RPM", "760 RPM", "前上 SYS_FAN2", "前下 SYS_FAN3"]:
		verify(expected in screen.text, "UEFI monitor displays %s" % expected)
	verify(screen.text.count("680 RPM") == 2, "Both front intake fans report 680 RPM")
