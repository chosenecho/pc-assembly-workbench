extends RefCounted
## R5: Thin mode coordinator converging Free Assembly, Guided Manual, Independent Assessment,
## and Customer Service over the single shared PCMachine + 3D Workbench truth.

const MachineSync := preload("res://workbench/machine_sync.gd")

enum Mode { FREE, GUIDED, ASSESSMENT, SERVICE }

const MODE_LABELS := {
	Mode.FREE: "自由装配",
	Mode.GUIDED: "手册引导",
	Mode.ASSESSMENT: "独立考核",
	Mode.SERVICE: "客户委托",
}

const MODE_BADGE_COLORS := {
	Mode.FREE: Color("7bc7a3"),
	Mode.GUIDED: Color("79b8e6"),
	Mode.ASSESSMENT: Color("f0b866"),
	Mode.SERVICE: Color("d59ce6"),
}

var _game: Node3D


func _init(game: Node3D) -> void:
	_game = game


func active_mode() -> Mode:
	if not is_instance_valid(_game):
		return Mode.FREE
	if _game.is_assessment_active():
		return Mode.ASSESSMENT
	if is_instance_valid(_game.service_panel) and _game.service_panel.opened():
		return Mode.SERVICE
	if _game.service_desk != null and _game.service_desk.wiring:
		return Mode.SERVICE
	if _game.manual_training != null and _game.manual_training.active:
		return Mode.GUIDED
	return Mode.FREE


func mode_label(mode: int = -1) -> String:
	var m: Mode = active_mode() if mode < 0 else (mode as Mode)
	return str(MODE_LABELS.get(m, "自由装配"))


func mode_color(mode: int = -1) -> Color:
	var m: Mode = active_mode() if mode < 0 else (mode as Mode)
	return MODE_BADGE_COLORS.get(m, Color("7bc7a3"))


func switch_to_free() -> void:
	if not is_instance_valid(_game):
		return
	if _game.manual_training != null and _game.manual_training.active:
		_game.manual_training.pause_training()
	if _game.assessment != null and _game.assessment.active:
		_game.assessment.active = false
		_game.assessment.station = 0
		_game.assessment.page = &"brief"
		if is_instance_valid(_game.delivery_panels):
			_game.delivery_panels.set_panels(false, false)
	if is_instance_valid(_game.assessment_panel) and _game.assessment_panel.opened():
		_game.assessment_panel.close()
	if is_instance_valid(_game.service_panel) and _game.service_panel.opened():
		_game.service_panel.close()
	if _game.service_desk != null and _game.service_desk.current != null:
		_game.service_desk.open_hub()
	if is_instance_valid(_game.precision) and not _game.precision.guides_visible:
		_game.precision.toggle_guides()
	if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.controls):
		_game.precision.controls.cooler_mount._sync_visuals()
		_game.precision.controls.m2_cover._sync()
	_game.refresh_parts()
	_game.refresh_work_order()


func diagnostics_snapshot() -> Dictionary:
	if not is_instance_valid(_game):
		return {}
	MachineSync.sync_to_machine(_game)
	var m = _game.machine
	var readings: Dictionary = _game.hardware_readings()
	var routed_count := 0
	var modular_plugged := 0
	if is_instance_valid(_game.physical_cables):
		routed_count = _game.physical_cables.routed_grommets.size()
		for plugged in _game.physical_cables.psu_modular_plugged.values():
			if plugged:
				modular_plugged += 1
	return {
		"mode": active_mode(),
		"mode_label": mode_label(),
		"posture": _game.chassis_posture,
		"powered": bool(_game.powered),
		"tripped": bool(m.tripped),
		"post_fault": _game.post_fault(),
		"post_passed": _game.post_passed(),
		"machine_post_passed": m.post_passed(),
		"display_signal": _game.display_has_signal(),
		"machine_display_signal": m.display_has_signal(),
		"cpu_c": int(readings.cpu_c),
		"ssd_c": int(readings.ssd_c),
		"cooler_base_guard_removed": bool(_game.cooler_base_guard_removed),
		"cooler_fan_removed": bool(_game.cooler_fan_removed),
		"am5_cap_installed": bool(_game.am5_cap_installed),
		"routed_grommets_count": routed_count,
		"psu_modular_plugged_count": modular_plugged,
	}
