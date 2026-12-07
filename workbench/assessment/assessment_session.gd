extends RefCounted

const Score := preload("res://workbench/assessment/assembly_score.gd")
const STATIONS := {
	45: ["JFP1", [&"jfp1_led", &"jfp1_reset", &"jfp1_power"]],
	46: ["前置音频", [&"front_usb_a_header", &"jaud1"]],
	47: ["前置 USB", [&"front_usb_c_header", &"jaud1", &"front_usb_a_header"]],
	48: ["前置风扇", [&"sys_fan2", &"cpu_fan1", &"sys_fan3"]],
}
const PERIPHERALS := {
	&"ac": [&"ac_cord", &"psu_ac", &"unplugged_cord", "交流电源线"],
	&"rocker": [&"psu_switch", &"switch_i", &"switch_o", "电源总开关"],
	&"dp": [&"video_cable", &"gpu_dp", &"unplug_gpu_dp", "独显 DP 显示线"],
	&"input": [&"monitor", &"monitor_dp_input", &"monitor_hdmi_input", "显示器输入"],
	&"keyboard": [&"keyboard", &"rear_usb", &"", "USB 键盘"],
}

var active := false
var page: StringName = &"brief"
var report := {}
var station := 0
var glass := false
var back := false
var feedback := ""
var row_index := 0
var reason_offset := 0
var _game: Node3D

func _init(game: Node3D) -> void:
	_game = game

func open() -> void:
	station = 0
	page = &"bench" if active else &"brief"
	feedback = ""
	_game.front_io.refresh()

func title() -> String:
	match page:
		&"brief", &"bench": return "独立装机考核"
		&"confirm": return "清空工作台并开始考核？"
		&"exit": return "结束这次考核？"
		&"wiring": return "前面板接线台"
		&"supply": return "外设与供电"
		&"delivery": return "机箱交付"
		&"monitor": return "工作台显示器"
		&"report": return "交卷成绩　%d / 100" % report.total
		&"row":
			var item: Dictionary = report.rows[row_index]
			return "%s　%d / %d" % [item.label, item.earned, item.max]
	return "独立考核"

func description() -> String:
	match page:
		&"brief": return "从散件装好这台 North 工作站，合盖后交卷。按提交时的实机状态评分，可返工重交。"
		&"confirm": return "当前装配与手册进度将被清空。返回可保留当前工作台。"
		&"exit": return "当前整机将留在工作台，结束后可返回自由装配。"
		&"bench", &"delivery": return "%s　·　玻璃侧板%s　·　理线侧板%s" % ["通电" if _game.powered else "关机", "已装" if glass else "已卸", "已装" if back else "已卸"]
		&"wiring": return "选择接线台，用线头与针位进行操作。"
		&"supply": return _game.manual_training.supply_readout()
		&"monitor": return _game.manual_training.firmware_readout()
		&"report": return "选择分项查看本次交卷的得分和扣分原因。"
		&"row":
			var reasons: PackedStringArray = report.rows[row_index].reasons
			return "本项满分。" if reasons.is_empty() else "\n".join(reasons.slice(reason_offset, reason_offset + 2))
	return ""

func choices() -> Array:
	var result: Array = []
	match page:
		&"brief": result = [[&"start", "开始独立考核"]]
		&"confirm": result = [[&"cancel", "返回，保留进度"], [&"confirm_start", "清空并开始"]]
		&"bench":
			result = [[&"wiring", "前面板接线"], [&"supply", "外设与供电"], [&"monitor", "查看显示器"], [&"delivery", "机箱交付"], [&"submit", "提交成绩单" if report.is_empty() else "重新交卷"]]
			if not report.is_empty(): result.append([&"review", "复查上次成绩"])
			result.append([&"exit", "退出考核"])
		&"wiring":
			for step: int in STATIONS:
				result.append([StringName("wire_%d" % step), STATIONS[step][0]])
			for source: StringName in _game.manual_training.installed_front_io_harnesses():
				result.append([StringName("unplug_" + str(source)), "拔下 " + str(_game.front_io.PLUGS[source][3])])
		&"supply":
			for action: StringName in PERIPHERALS:
				var port: Array = PERIPHERALS[action]
				var connected: bool = _game.manual_training.procedures.has_placement(52, port[0], port[1])
				var label := "%s%s" % ["拔下" if connected else "插入", port[3]]
				if action == &"rocker": label = "电源总开关 → %s" % ("O" if connected else "I")
				if action == &"input": label = "显示器输入 → %s" % ("HDMI" if connected else "DP")
				result.append([action, label])
		&"delivery":
			result = [[&"shutdown", "关机"], [&"glass", "卸下玻璃侧板" if glass else "装回玻璃侧板"], [&"back_panel", "卸下理线侧板" if back else "装回理线侧板"], [&"cover", "卸下两块侧板" if glass and back else "装回两块侧板"], [&"boot", "按机箱电源键启动"]]
		&"report":
			for i in report.rows.size():
				var row: Dictionary = report.rows[i]
				result.append([StringName("row_%d" % i), "%s　%d / %d" % [row.label, row.earned, row.max]])
			result.append([&"resume", "返回工作台返工"])
		&"row":
			if report.rows[row_index].reasons.size() > 2: result.append([&"more", "翻阅扣分原因"])
			result.append([&"review", "返回成绩单"])
		&"exit": result = [[&"home", "继续考核"], [&"confirm_exit", "结束考核"]]
	if page in [&"supply", &"wiring", &"delivery", &"report", &"monitor"]: result.append([&"home", "考核操作台"])
	return result

## Returns true when a physical operation needs the workbench rather than the menu.
func choose(action: StringName) -> bool:
	feedback = ""
	if not active:
		match action:
			&"start": page = &"confirm"
			&"cancel": page = &"brief"
			&"confirm_start":
				if page != &"confirm": return false
				active = true
				_game.manual_training.active = false
				report = {}
				page = &"bench"
				_game.reset_build()
				return true
		return false
	match action:
		&"home", &"resume":
			page = &"bench"
			station = 0
			return action == &"resume"
		&"wiring", &"supply", &"delivery", &"monitor", &"exit": page = action
		&"confirm_exit":
			if page == &"exit":
				active = false
				station = 0
				page = &"brief"
				return true
		&"submit":
			report = Score.evaluate(_game, glass, back)
			page = &"report"
		&"review":
			if not report.is_empty(): page = &"report"
		&"more":
			if page == &"row":
				reason_offset += 2
				if reason_offset >= report.rows[row_index].reasons.size(): reason_offset = 0
		&"shutdown":
			if _game.powered:
				_game.feedback.press_power(_game.power_light)
				_game.power_on()
			feedback = "整机已关机。"
		&"boot":
			if not _game.powered:
				_game.feedback.press_power(_game.power_light)
				_game.power_on()
			feedback = "电源灯亮。" if _game.powered else "电源灯灭。"
		&"cover", &"glass", &"back_panel": _panels(action)
		_:
			if PERIPHERALS.has(action): _switch_port(action)
			elif str(action).begins_with("wire_"):
				var step := int(str(action).trim_prefix("wire_"))
				if STATIONS.has(step) and _can_wire():
					station = step
					return true
			elif str(action).begins_with("unplug_") and _can_wire():
				var source := StringName(str(action).trim_prefix("unplug_"))
				var p = _game.manual_training.procedures
				for step: int in STATIONS:
					p.remove_placement(step, source, p.placed_target(step, source))
				feedback = "线头已拔下。"
			elif str(action).begins_with("row_") and not report.is_empty():
				row_index = clampi(int(str(action).trim_prefix("row_")), 0, report.rows.size() - 1)
				reason_offset = 0
				page = &"row"
	return false

func _panels(action: StringName) -> void:
	if _game.powered:
		feedback = "整机运行中，侧板保持原位。"
		return
	var session: Node3D = _game.precision
	for hand in 2:
		if session.hand_busy(hand) or session.tools.occupied(hand):
			feedback = "请先放下手中的零件和工具。"
			return
	var wants_back := (action == &"back_panel" and not back) or (action == &"cover" and not (glass and back))
	if wants_back and is_instance_valid(_game.physical_cables) and _game.physical_cables.has_method(&"check_back_panel_clearance"):
		var clear: Dictionary = _game.physical_cables.check_back_panel_clearance()
		if not bool(clear.get("can_close", true)):
			if action == &"cover":
				glass = true
				back = false
				if is_instance_valid(_game.delivery_panels):
					_game.delivery_panels.set_panels(glass, back)
			feedback = str(clear.get("message", "背线鼓包顶住理线侧板，请先理顺背线。"))
			return
	match action:
		&"glass": glass = not glass
		&"back_panel": back = not back
		&"cover":
			glass = not (glass and back)
			back = glass
	station = 0
	_game.delivery_panels.set_panels(glass, back)

func _switch_port(action: StringName) -> void:
	var port: Array = PERIPHERALS[action]
	var p = _game.manual_training.procedures
	var target: StringName = port[1]
	if p.has_placement(52, port[0], target):
		target = port[2]
	if target == &"":
		p.remove_placement(52, port[0], port[1])
		feedback = "%s已拔下。" % port[3]
	else:
		feedback = _game.manual_training.perform(52, port[0], target)

func _can_wire() -> bool:
	if glass or _game.powered or _game.mains_on() or not _game.installed.has(&"board"):
		feedback = "机箱未开放接线。" if glass or not _game.installed.has(&"board") else "接线台带电。"
		return false
	return true

func front_io_task() -> Dictionary:
	if not active or station == 0: return {}
	var p = _game.manual_training.procedures
	var sources: Array = p.placement_sources(station)
	var placements := {}
	for id: StringName in sources:
		var target: StringName = p.placed_target(station, id)
		if target != &"": placements[id] = target
	return {"location": STATIONS[station][0], "sources": sources, "targets": STATIONS[station][1], "placements": placements, "submit": _wire.bind(station)}

func _wire(source: StringName, target: StringName, step: int) -> String:
	if not active or station != step or not _can_wire(): return "线头保持原位。"
	var p = _game.manual_training.procedures
	p.perform(step, source, target, false)
	var seated: bool = p.has_placement(step, source, target)
	if p.complete(step): station = 0
	_game.refresh_work_order()
	return "插头已就位。" if seated else "插头未接入。"
