extends SceneTree

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)

func _select_xr_choice(menu: Node3D, label_fragment: String) -> bool:
	for _step in 24:
		if label_fragment in menu._choice.text or label_fragment in menu._title.text:
			return true
		menu.next_choice()
	return false

func run() -> void:
	var game: Node3D = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	if not game.has_method("assessment_action"):
		push_error("Missing assessment workbench entry")
		quit(1)
		return

	# 1) Start confirmation preserves ongoing free assembly until confirmed.
	game.installed[&"psu"] = true
	game.assessment_action(&"start")
	check(not game.is_assessment_active() and game.installed.has(&"psu"), "Opening start confirmation preserves training")
	game.assessment_action(&"confirm_start")
	check(game.is_assessment_active() and game.installed.is_empty(), "Confirmed assessment starts with an empty machine")
	check(not game.precision.guides_visible, "Assessment disables 3D precision guides")
	check(not game.delivery_panels.glass_panel.visible and not game.delivery_panels.cable_panel.visible, "Side panels start open at assessment start")

	# 2) Empty bench scores 0 / 100 across 7 categories.
	game.assessment_action(&"submit")
	check(game.assessment.report.total == 0 and game.assessment.report.rows.size() == 7, "Empty bench earns zero in seven categories")

	# 3) Partial build verifies exact deductions (missing paste -3, unpeeled film -2, missing glass panel -3, open DIMM clip -> DRAM fault).
	for id: StringName in game.parts:
		game.installed[id] = true
	for cable: StringName in game.CONNECTIONS:
		game.connected[cable] = true
	game.ssd_fastened = true
	game.precision.controls.m2_cover._location = game.precision.controls.m2_cover.Location.REFITTED
	game.precision.controls.m2_cover.liner_peeled = false
	for s in game.precision.controls.m2_cover.screws:
		s.depth = s.travel
	var ports = game.manual_training.procedures
	ports.perform(45, &"power_sw", &"jfp1_power")
	ports.perform(46, &"hd_audio", &"jaud1")
	ports.perform(47, &"usb_a_lead", &"front_usb_a_header")
	ports.perform(47, &"usb_c_lead", &"front_usb_c_header")
	ports.perform(48, &"fan_front_top", &"sys_fan2")
	ports.perform(48, &"fan_front_bottom", &"sys_fan3")
	ports.perform(52, &"video_cable", &"gpu_dp")
	ports.perform(52, &"monitor", &"monitor_dp_input")
	ports.perform(52, &"keyboard", &"rear_usb")
	ports.perform(52, &"ac_cord", &"psu_ac")
	ports.perform(52, &"psu_switch", &"switch_i", true)
	game.refresh_parts()

	# Fasten back panel only while powered off, then boot with open DIMM clip -> DRAM LED & Glow lit.
	game.assessment_action(&"back_panel")
	check(not game.delivery_panels.glass_panel.visible and game.delivery_panels.cable_panel.visible, "Back panel can be closed independently")
	game.precision.set_ram_clip_open(&"ram_b", 1, true)
	game.assessment_action(&"boot")
	var bank: Node3D = game.slot_nodes[&"board"].model.get_node("EZDebugLED")
	var glow := bank.get_node("Glow") as OmniLight3D
	check(game.powered and game.post_fault() == &"DRAM" and glow.visible, "Open DIMM clip lights DRAM EZ Debug LED and its local Glow")

	# M1.5 mechanical & audio feedback: fan spin-up, wind audio, latch click, power switch sound.
	for _f in 12:
		game.feedback.spin(&"cpu_fan", 1500.0, 0.05)
		game.feedback.spin(&"rear_fan", 760.0, 0.05)
	check(game.feedback.fans[&"cpu_fan"].rpm > 500.0 and game.feedback.fans[&"cpu_fan"].wind.playing, "Powered CPU fan ramps RPM and starts spatial wind audio")
	game.assessment_action(&"submit")
	var partial: Dictionary = game.assessment.report
	check(partial.total > 0 and partial.total < 100, "Partial build earns intermediate score (%d)" % partial.total)
	var by_id := {}
	for row: Dictionary in partial.rows:
		by_id[row.id] = row
	check(by_id[&"post"].earned == 0 and "DRAM" in " ".join(by_id[&"post"].reasons), "POST row deducts points and cites DRAM LED")
	check(by_id[&"thermal"].earned < by_id[&"thermal"].max and "硅脂" in " ".join(by_id[&"thermal"].reasons) and "保护膜" in " ".join(by_id[&"thermal"].reasons), "Thermal row cites missing paste and unpeeled M.2 film")
	check(by_id[&"panels"].earned == 2 and "玻璃侧板" in " ".join(by_id[&"panels"].reasons), "Panels row awards back panel (2/5) and cites missing glass panel")

	# Shutdown coasts fans smoothly back to 0 RPM and stops wind audio.
	game.assessment_action(&"shutdown")
	check(not game.powered and not glow.visible, "Shutdown turns off EZ Debug LED glow")
	for _f in 40:
		game.feedback.spin(&"cpu_fan", 0.0, 0.05)
	check(game.feedback.fans[&"cpu_fan"].rpm == 0.0 and not game.feedback.fans[&"cpu_fan"].wind.playing, "Shutdown coasts fan to 0 RPM and stops wind audio")

	# 4) PCVR XR menu parity for independent assessment.
	var xr_menu: Node3D = load("res://input/xr/precision_xr_menu.tscn").instantiate()
	root.add_child(xr_menu)
	xr_menu.open_reader(game)
	check(xr_menu._exam != null and xr_menu._title.text == "独立装机考核", "XR open_reader routes directly to assessment while active")
	check(_select_xr_choice(xr_menu, "复查上次成绩"), "XR assessment menu offers review of last report")
	xr_menu.confirm()
	check(xr_menu._title.text.begins_with("交卷成绩"), "XR review opens scored report card")
	check(_select_xr_choice(xr_menu, "散热"), "XR report lists thermal category")
	xr_menu.confirm()
	check(xr_menu._title.text.begins_with("散热"), "XR category view shows thermal breakdown")
	xr_menu.open_reader(game)
	check(_select_xr_choice(xr_menu, "前面板接线"), "XR assessment offers front-panel wiring")
	xr_menu.confirm()
	check(_select_xr_choice(xr_menu, "JFP1"), "XR wiring lists JFP1 station")
	game.manual_training.perform(52, &"psu_switch", &"switch_o")
	var leave_for_wire: int = xr_menu.confirm()
	check(leave_for_wire == -1 and game.front_io.is_active(), "Confirming JFP1 in XR assessment opens 3D FrontIOStation")
	xr_menu.open_reader(game)
	check(not game.front_io.is_active() and xr_menu._exam != null, "Reopening XR reader closes wiring tray and returns to assessment")
	check(_select_xr_choice(xr_menu, "退出考核"), "XR assessment offers exit")
	xr_menu.confirm()
	check(_select_xr_choice(xr_menu, "结束考核"), "XR exit prompts confirmation")
	var leave_exit: int = xr_menu.confirm()
	check(leave_exit == -1 and not game.is_assessment_active(), "Confirming XR exit leaves assessment cleanly")
	check(not game.delivery_panels.glass_panel.visible and not game.delivery_panels.cable_panel.visible, "Exiting assessment reopens both side panels for free assembly")
	check(game.precision.guides_visible, "Exiting assessment restores precision guides")

	# 5) Re-entering assessment from XR manual root page 0.
	xr_menu.open_manual(game)
	check(_select_xr_choice(xr_menu, "进入独立考核"), "XR manual page 0 offers independent assessment entry")
	xr_menu.confirm()
	check(xr_menu._exam != null and xr_menu._title.text == "独立装机考核", "Confirming XR entry opens assessment briefing")
	check(_select_xr_choice(xr_menu, "返回手册目录"), "XR briefing allows backing out to manual")
	xr_menu.confirm()
	check(xr_menu._exam == null, "Backing out returns to XR manual")

	xr_menu.queue_free()
	game.free()
	print("Assessment & feedback regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
