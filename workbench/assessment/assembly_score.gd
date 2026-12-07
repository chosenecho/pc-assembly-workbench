extends RefCounted

const FAN_NAMES := {&"cpu_fan": "CPU 风扇", &"rear_fan": "后风扇", &"fan_front_top": "前上风扇", &"fan_front_bottom": "前下风扇"}

static func evaluate(game: Node3D, glass: bool, back: bool) -> Dictionary:
	var report := {"total": 0, "maximum": 100, "rows": []}
	var ports = game.manual_training.procedures
	var values: Dictionary = game.hardware_readings()
	var row := _row(report, &"post", "点亮")
	var fault: StringName = game.post_fault()
	_award(row, 10, game.post_passed(), "主板自检灯 %s 常亮" % fault if fault != &"" else "主板未完成通电自检")
	_award(row, 5, game.display_has_signal(), "显示器无信号")
	row = _row(report, &"inventory", "识别")
	_award(row, 4, not str(values.cpu).is_empty(), "未识别处理器")
	for id: StringName in [&"ram_a", &"ram_b"]:
		_award(row, 4, game.dimm_recognized(id), "%s 未识别 16 GB 内存" % game.parts[id].socket)
	_award(row, 3, not str(values.ssd).is_empty(), "M.2_1 未识别 SSD")
	row = _row(report, &"fasteners", "紧固")
	_award(row, 1, game.installed.has(&"standoff"), "备用铜柱未装")
	var screws: int = game.fastened_screw_count() if game.installed.has(&"board") else 0
	row.max += 9
	row.earned += screws
	if screws < 9:
		row.reasons.append("主板螺丝已紧固 %d/9（−%d）" % [screws, 9 - screws])
	_award(row, 2, game.precision.controls.cooler_mount.ready_for_cooler(), "散热器安装桥扣具未固定")
	for part: StringName in [&"cooler", &"psu", &"gpu", &"fan"]:
		_award(row, 2, game.precision.tools.secured(part), "%s固定螺丝未紧固" % game.parts[part].label)
	row = _row(report, &"latches", "卡扣")
	_award(row, 2, game.installed.has(&"cpu") and not game.cpu_latch_open, "AM5 压杆未锁住处理器")
	for id: StringName in [&"ram_a", &"ram_b"]:
		_award(row, 2, game.dimm_recognized(id), "%s 插槽未夹紧内存" % game.parts[id].socket)
	_award(row, 2, game.installed.has(&"gpu") and not game.precision.pcie_clip_open, "PCIe 卡扣未锁住显卡")
	_award(row, 1, game.installed.has(&"ssd") and game.ssd_fastened, "M.2 尾端锁点未固定硬盘")
	_award(row, 1, game.installed.has(&"ssd") and game.precision.controls.shield_replaced, "M.2 散热盖未固定")
	row = _row(report, &"wiring", "接线")
	for id: StringName in game.CONNECTIONS:
		_award(row, 2, game.connected.has(id), "%s 未连接" % game.CONNECTIONS[id][0])
	_award(row, 1, game.power_switch_connected(), "JFP1 开机线未接通")
	_award(row, 1, ports.has_placement(46, &"hd_audio", &"jaud1"), "HD AUDIO 未连接")
	_award(row, 1, ports.has_placement(47, &"usb_a_lead", &"front_usb_a_header"), "前置 USB-A 未连接")
	_award(row, 1, ports.has_placement(47, &"usb_c_lead", &"front_usb_c_header"), "前置 USB-C 未连接")
	for fan: StringName in [&"fan_front_top", &"fan_front_bottom"]:
		_award(row, 1, ports.placed_target(48, fan) in [&"sys_fan2", &"sys_fan3"], "%s未接机箱风扇座" % FAN_NAMES[fan])
	_award(row, 1, ports.has_placement(52, &"keyboard", &"rear_usb"), "键盘未接后置 USB")
	_award(row, 1, ports.has_placement(52, &"video_cable", &"gpu_dp"), "显示线未接独显 DP")
	row = _row(report, &"thermal", "散热")
	_award(row, 3, game.precision.controls.paste_applied, "CPU 顶盖硅脂未涂妥")
	_award(row, 2, game.precision.controls.m2_cover.liner_peeled, "M.2 导热垫保护膜未撕")
	_award(row, 2, game.installed.has(&"cooler") and not game.cooler_fan_removed, "双塔中央风扇未就位")
	var cpu_temp_note := "CPU 温度 %d °C，偏高%s" % [values.cpu_c, "（散热器铜底保护膜未撕）" if not game.cooler_base_guard_removed else ""]
	_award(row, 2, values.cpu_c > 0 and not values.cpu_hot, cpu_temp_note if values.cpu_c > 0 else "CPU 尚无温度读数")
	_award(row, 2, values.ssd_c > 0 and not values.ssd_hot, "SSD 温度 %d °C，偏高" % values.ssd_c if values.ssd_c > 0 else "SSD 尚无温度读数")
	for fan: StringName in FAN_NAMES:
		_award(row, 1, int(values.fan_rpm.get(fan, 0)) > 0, "%s测速为 0 RPM" % FAN_NAMES[fan])
	row = _row(report, &"panels", "合盖")
	_award(row, 3, glass, "玻璃侧板未装回")
	_award(row, 2, back, "理线侧板未装回")
	for item: Dictionary in report.rows:
		report.total += item.earned
	var handling_penalty := 0
	var handling_notes := PackedStringArray()
	if game.machine != null:
		report["posture"] = game.chassis_posture
		report["tripped"] = bool(game.machine.tripped)
		report["cooler_base_guard_removed"] = bool(game.cooler_base_guard_removed)
		report["handling_incidents"] = game.machine.handling_incidents.duplicate(true)
		handling_penalty = game.machine.handling_deduction()
		if handling_penalty > 0:
			report.total = maxi(0, report.total - handling_penalty)
			for inc: Dictionary in game.machine.handling_incidents:
				if int(inc.get("penalty", 0)) > 0:
					handling_notes.append("%s（−%d）" % [str(inc.get("note", "粗暴搬运")), int(inc.get("penalty", 0))])
			var panels_row: Dictionary = report.rows[report.rows.size() - 1]
			panels_row.reasons.append("规范搬运扣分（−%d）：%s" % [handling_penalty, "；".join(handling_notes)])
	report["handling_deduction"] = handling_penalty
	report["handling_notes"] = handling_notes
	return report

static func _row(report: Dictionary, id: StringName, label: String) -> Dictionary:
	var row := {"id": id, "label": label, "max": 0, "earned": 0, "reasons": PackedStringArray()}
	report.rows.append(row)
	return row

static func _award(row: Dictionary, points: int, passed: bool, issue: String) -> void:
	row.max += points
	if passed:
		row.earned += points
	else:
		row.reasons.append("%s（−%d）" % [issue, points])
