extends RefCounted
## Supplemental workstations. The workbench supplies build order, real part state and POST.
## A phase contains independent placements. Rows list a source, compatible targets, and its result.
const Manual := preload("res://workbench/manual/assembly_manual.gd")
const FrontIOWiring := preload("res://workbench/front_io_wiring.gd")

const STATIONS := {
	1: [
		[[&"build_sheet", [&"receiving_bench"], "已按箱签清点 North、B650、7700X、990 PRO、NH-D15S、4070、A850G 和后置 P12。机箱内已有两只前扇，请核实内存数量。"]],
		[
			[&"ram_a", [&"memory_inventory"], "已登记第一条 Kingston FURY DDR5，容量 16 GB。"],
			[&"ram_b", [&"memory_inventory"], "已登记第二条 Kingston FURY DDR5，容量 16 GB。"],
		],
	],
	2: [[[&"gpu", [&"open_front_bay"], "338 mm 长卡对准无冷排风道，355 mm 限长留出 17 mm。侧向供电余量留到试合玻璃时实测。"]]],
	3: [[
		[&"esd_mat", [&"clear_table"], "工作垫已铺平，灯光照到主板区，右侧留给平放的机箱。"],
		[&"tool_roll", [&"tool_rest"], "电动螺丝刀已放在工具位，M.2 小批头、扎带和说明书也已备好。"],
		[&"screw_tray", [&"accessory_station"], "分格盘已就位，机箱螺丝、M.2 紧固件和散热扣具各占一格。"],
	]],
	4: [
		[[&"psu_switch", [&"switch_o"], "电源拨至 O。现在可握住插头外壳断开交流线和外设。"]],
		[
			[&"ac_cord", [&"unplugged_cord"], "交流电源线已从电源入口拔下并挂在桌边。"],
			[&"peripherals", [&"peripheral_rest"], "外设线已拔下，线头放在工位外侧。"],
			[&"esd_mat", [&"esd_ground"], "防静电垫已接到工位接地点，可以拿板边移动主板。"],
		],
	],
	5: [
		[
			[&"glass_panel", [&"padded_rack"], "已扶住玻璃、松开固定件并滑出，软垫托住了玻璃边缘。"],
			[&"cable_panel", [&"panel_rack"], "理线侧板已滑出并放入侧板架，背面线槽露出。"],
		],
		[[&"case_accessories", [&"accessory_station"], "运输填料已移出。附件分放在桌边，主板螺丝、备用铜柱和电源托架已找齐。"]],
		[[&"case", [&"tray_face_up"], "机箱已平放，ATX 托盘朝上。"]],
	],
	6: [[
		[&"front_io_bundle", [&"back_channel"], "前面板线从电源仓出口暂放托盘背面；主板右侧线孔留给 24 针和前置 USB。"],
		[&"cable_eps1", [&"upper_grommet"], "第一条 EPS 的设备端已从背面穿出左上孔，线端留在 CPU_PWR1 附近。"],
		[&"cable_eps2", [&"upper_grommet"], "第二条 EPS 的设备端已从背面穿出左上孔，线端留在 CPU_PWR2 附近。"],
	]],
	28: [
		[[&"cooler_guard", [&"accessory_station"], "塔底运输护盖已卸下并收入附件区，金属接触面露出。"]],
		[
			[&"cleaning_cloth", [&"cpu_lid"], "CPU 顶盖已擦净，表面干燥。"],
			[&"cleaning_cloth", [&"cooler_base"], "塔底已擦净，接触面上没有残余硅脂或包装。"],
		],
	],
	32: [[
		[&"cable_atx", [&"psu_atx18"], "原配主板线的 18 针分头已扣入演示电源对应的主板线座。"],
		[&"cable_atx", [&"psu_atx10"], "原配主板线的 10 针分头已扣入同组主板线座。"],
		[&"cable_eps1", [&"psu_eps_a", &"psu_eps_b"], "第一条原配 CPU/EPS 线已接到 %s。"],
		[&"cable_eps2", [&"psu_eps_a", &"psu_eps_b"], "第二条原配 CPU/EPS 线已接到 %s。"],
		[&"cable_gpu", [&"psu_gpu16"], "显卡原配 16 针线已扣入电源端，设备端留在电源仓出口。"],
	]],
	36: [[
		[&"slot_covers", [&"screw_tray"], "已拆下与显卡挡片对应的后槽挡片，挡片和螺丝收入同一格。"],
		[&"gpu_protection", [&"packing_bin"], "妨碍安装的运输保护已取下，金手指和显示输出口露出。"],
	]],
	45: [[
		[FrontIOWiring.POWER_SOURCE, [FrontIOWiring.POWER_TARGET], FrontIOWiring.POWER_CONNECTED],
	]],
	46: [[
		[&"hd_audio", [&"jaud1"], "HD AUDIO 的堵孔已对准 JAUD1 缺针，线束从托盘下方经过。"],
	]],
	47: [[
		[&"usb_a_lead", [&"front_usb_a_header"], "USB-A 宽插头已沿定位凸键直入前置 USB 3.x 排针座。"],
		[&"usb_c_lead", [&"front_usb_c_header"], "USB-C 内接头已沿缺口插入独立 Type-C 座。"],
	]],
	48: [[
		[&"fan_front_top", [&"sys_fan2", &"sys_fan3"], "上方原装进风扇的引线沿前框接入 %s。"],
		[&"fan_front_bottom", [&"sys_fan2", &"sys_fan3"], "下方原装进风扇的引线沿前框接入 %s。"],
	]],
	49: [
		[
			[&"ties", [&"back_channel"], "背部线束已沿扎带点收拢，余头和 PST 分支避开叶轮，插头附近留有余量。"],
			[&"cable_gpu", [&"gpu_relief"], "16 针线已沿显卡侧边自然伸展，插壳贴平，侧板处留出弯线余量。"],
		],
		[
			[&"glass_panel", [&"glass_track"], "玻璃沿导轨轻合后可自然落位，显卡电源接头没有受压。"],
			[&"cable_panel", [&"back_track"], "理线侧板试合到位，线束在背面线槽内留有活动余量。"],
		],
	],
	50: [
		[
			[&"inspection_light", [&"retention_sweep"], "已照查 CPU 压杆、A2/B2 卡扣、盘尾和盖板、两颗塔体螺钉及各部件固定点。"],
			[&"inspection_light", [&"cable_sweep"], "已沿六根设备线查到插壳和电源端，并照过箱底，收走工具及散落包装。"],
		],
		[[&"case", [&"ventilated_stand"], "机箱已立在稳固台面，前、后与底部风口畅通。"]],
	],
	52: [
		[
			[&"video_cable", [&"gpu_dp"], "显示器 DP 线已接到 RTX 4070 输出。"],
			[&"monitor", [&"monitor_dp_input"], "显示器已切到接线所用的 DisplayPort 输入。"],
			[&"keyboard", [&"rear_usb"], "键盘已接到主板后置 USB 口，可用于启动时进入 UEFI。"],
			[&"ac_cord", [&"psu_ac"], "交流电源线已插入电源后部入口。"],
		],
		[[&"psu_switch", [&"switch_i"], "电源已拨至 I。放下工具，回到机箱前面按一次电源键。"]],
	],
	53: [
		[[&"keyboard", [&"uefi_delete"], "MSI 启动画面收到 Delete，已进入 UEFI。"]],
		[
			[&"monitor", [&"uefi_overview"], "已核对本机处理器与各内存槽的识别结果。"],
			[&"monitor", [&"uefi_storage"], "已核对 M.2_1 的设备与温度。"],
			[&"monitor", [&"uefi_fans"], "已读取当前温度与风扇转速。"],
		],
	],
	54: [
		[[&"install_usb", [&"usb_boot"], "已从安装 U 盘启动，安装器列出 U 盘和工单上的空白 SSD。"]],
		[[&"install_usb", [&"ssd"], "目标为本次演示的空白 Samsung 990 PRO 2 TB。系统部署完成，已移除启动介质。"]],
		[[&"driver_media", [&"system_volume"], "芯片组、网络、显卡驱动已装入系统。请用测试设备检查接口及带载散热。"]],
		[
			[&"keyboard", [&"front_usb_a"], "前置 USB-A 键盘枚举成功，测试输入已收到。"],
			[&"driver_media", [&"front_usb_c"], "诊断盘经 Type-C 测试头成功读回前置端口样本。"],
			[&"keyboard", [&"rear_usb"], "后置 USB 键盘枚举并输入成功。"],
			[&"test_headset", [&"front_audio"], "前置音频左右声道已通过耳机试听。"],
			[&"test_headset", [&"rear_audio"], "后置音频左右声道已通过耳机试听。"],
			[&"network_cable", [&"lan_port"], "后置网口已建立链路，局域网测试包已返回。"],
			[&"driver_media", [&"load_monitor"], "模拟负载下塔扇和机箱扇转速响应，温度趋稳，听检未发现线束刮扇。"],
		],
		[[&"keyboard", [&"os_shutdown"], "已发出系统关机命令，待整机停转后处理供电。"]],
		[[&"psu_switch", [&"switch_o"], "电源已拨至 O，准备拔线。"]],
		[[&"ac_cord", [&"unplugged_cord"], "交流线已拔下，可复查线束并固定侧板。"]],
		[
			[&"glass_panel", [&"glass_fasteners"], "显卡顶边插头有余量，玻璃自然贴合，侧板固定件已锁好。"],
			[&"cable_panel", [&"back_fasteners"], "背面线束和余头已收好，理线侧板固定件已锁好。"],
		],
		[[&"ac_cord", [&"psu_ac"], "交流线已插回电源入口。"]],
		[[&"psu_switch", [&"switch_i"], "电源已恢复 I 档，可从机箱按钮执行冷启动复验。"]],
		[[&"power_button", [&"restart_case"], "已按下机箱电源键，等待整机复启自检。"]],
		[[&"build_sheet", [&"delivery_kit"], "32 GB 内存、990 PRO 2 TB 和接口、散热复验结果已记录。原配模组线及剩余紧固件已随整机装袋。"]],
	],
}
const OTHER_TARGETS := {
	1: [&"packing_bin"],
	2: [&"radiator_bay"],
	4: [&"switch_i"],
	5: [&"hard_ledge"],
	6: [&"fan_path"],
	28: [&"am5_socket"],
	36: [&"pcie_slot"],
	45: FrontIOWiring.POWER_OTHER_TARGETS,
	46: [&"front_usb_a_header", &"jfp1_power"],
	47: [&"jaud1"],
	48: [&"cpu_fan1"],
	49: [&"fan_path"],
	52: [&"board_dp", &"monitor_hdmi_input", &"switch_o"],
	53: [&"uefi_expo"],
	54: [&"install_usb"],
}
const EXCLUSIVE := [&"sys_fan2", &"sys_fan3", &"psu_eps_a", &"psu_eps_b"]
const POSITIONS := {
	&"receiving_bench": "到货区 · 按包装铭牌清点整机套件", &"memory_inventory": "内存套装清点位",
	&"open_front_bay": "前方仅保留原装风扇的显卡通道", &"radiator_bay": "带前置冷排的通道样板",
	&"clear_table": "工作灯下的平稳桌面", &"tool_rest": "批头与工具展开位",
	&"accessory_station": "附件与包装收纳区", &"switch_o": "O 档 · 断开", &"switch_i": "I 档 · 接通",
	&"unplugged_cord": "桌边挂钩 · 拔下交流线", &"peripheral_rest": "桌边外设线托",
	&"unplug_power_sw": "从 JFP1 拔开 POWER SW", &"unplug_front_fan": "拔下所选风扇接头",
	&"unplug_gpu_dp": "从显卡 DP 输出拔下显示线", &"unplug_monitor_dp": "断开显示器输入",
	&"esd_ground": "防静电工位接地点", &"padded_rack": "玻璃专用软垫托架",
	&"panel_rack": "金属侧板架", &"tray_face_up": "机箱平放位 · 托盘朝上", &"hard_ledge": "裸露硬台沿",
	&"back_channel": "托盘背面理线槽", &"upper_grommet": "托盘左上 EPS 穿线孔", &"fan_path": "风扇叶轮通道",
	&"cpu_lid": "CPU 金属顶盖", &"cooler_base": "散热塔金属底面", &"packing_bin": "包装材料格",
	&"gpu_relief": "显卡侧边线道 · 预留插头弯线空间", &"glass_track": "展示侧导轨 · 轻合玻璃",
	&"back_track": "托盘背侧导轨 · 轻合理线板", &"retention_sweep": "主板、塔体和机箱固定点",
	&"cable_sweep": "设备端、电源模组面与箱底", &"ventilated_stand": "开阔台面 · 机箱立放",
	&"monitor_dp_input": "显示器输入 · DisplayPort", &"monitor_hdmi_input": "显示器输入 · HDMI",
	&"uefi_delete": "MSI 启动画面 · 按 Delete", &"uefi_overview": "UEFI 系统总览 · CPU 与内存",
	&"uefi_storage": "UEFI 存储信息 · NVMe", &"uefi_fans": "UEFI 硬件监视器 · 转速与温度",
	&"uefi_expo": "UEFI 超频菜单 · 启用 EXPO", &"usb_boot": "启动菜单 · UEFI USB 安装介质",
	&"system_volume": "已安装系统的 990 PRO", &"load_monitor": "系统诊断 · 带载温度与风扇",
	&"os_shutdown": "操作系统 · 正常关机", &"glass_fasteners": "玻璃侧板后沿固定件",
	&"back_fasteners": "理线侧板后沿固定件", &"restart_case": "机箱 · 按键复启并复验",
}

# Keep the actual chosen target for each source, including interchangeable fan headers.
var _placements: Dictionary = {}


func _available_rows(step: int, free_assembly: bool) -> Array:
	if free_assembly and step == 45 and complete(45):
		return [[FrontIOWiring.POWER_SOURCE, [&"unplug_power_sw"], "已从 JFP1 拔开 POWER SW。"]]
	if free_assembly and step == 48:
		var rows: Array = []
		for lead: Array in STATIONS[48][0]:
			if placed_target(48, lead[0]) == &"":
				rows.append(lead)
			else:
				rows.append([lead[0], [&"unplug_front_fan"], "前风扇已与主板断开。"])
		return rows
	if free_assembly and step == 52:
		var rows: Array = STATIONS[52][0].duplicate()
		if has_placement(52, &"video_cable", &"gpu_dp"):
			rows.append([&"video_cable", [&"unplug_gpu_dp"], "显示线已从显卡 DP 输出拔下。"])
		if placed_target(52, &"monitor") != &"":
			rows.append([&"monitor", [&"unplug_monitor_dp"], "显示器输入已断开。"])
		rows.append([&"monitor", [&"monitor_hdmi_input"], "显示器已切到 HDMI，当前 DP 线没有向该输入送出信号。"])
		if has_placement(52, &"psu_switch", &"switch_i"):
			rows.append([&"psu_switch", [&"switch_o"], "电源已拨至 O，交流供电已切断。"])
		elif has_placement(52, &"ac_cord", &"psu_ac"):
			rows.append_array(STATIONS[52][1])
			rows.append([&"ac_cord", [&"unplugged_cord"], "交流电源线已从电源入口拔下。"])
		return rows
	return _active_phase(step)


func options(step: int, free_assembly := false) -> Dictionary:
	var sources: Array = []
	var targets: Array = []
	var phase := _available_rows(step, free_assembly)
	if not phase.is_empty():
		for row: Array in phase:
			if _placed(step, row):
				continue
			_add_option(sources, row[0])
			for id: StringName in row[1]:
				_add_option(targets, id)
		if step == 32:
			_add_option(sources, &"foreign_modular")
		for id: StringName in OTHER_TARGETS.get(step, []):
			if free_assembly and ((step == 52 and id in [&"switch_o", &"monitor_hdmi_input"]) or (step == 45 and complete(45))):
				continue
			_add_option(targets, id)
	return {"sources": sources, "targets": targets}


func perform(step: int, source: StringName, target: StringName, free_assembly := false) -> String:
	if not Manual.OBJECTS.has(source) or (not Manual.OBJECTS.has(target) and not POSITIONS.has(target)):
		return "未找到选中的物件或位置。请从本工位重新选择。"
	var phase := _available_rows(step, free_assembly)
	if phase.is_empty():
		return "这项实训已经完成。" if complete(step) else "这一步需要操作工作台上的实物。"
	for row: Array in phase:
		if row[0] != source or target not in row[1]:
			continue
		if _placed(step, row):
			return "%s 的这项操作已经完成，请继续处理其余物件或端口。" % _label(source)
		var issue := _connection_issue(step, target)
		if not issue.is_empty():
			return issue
		if target in EXCLUSIVE:
			for used: Array in _placements.get(step, {}).values():
				if target in used:
					return "%s 已被另一根线占用。请找同规格的空座。" % _label(target)
		if free_assembly and target in [&"unplug_power_sw", &"unplug_front_fan", &"switch_o", &"unplugged_cord", &"unplug_gpu_dp", &"unplug_monitor_dp"]:
			remove_placement(step, source, placed_target(step, source))
			return row[2]
		if step == 52 and source == &"monitor":
			remove_placement(step, source, placed_target(step, source))
		_record_placement(step, source, target)
		if step in [4, 54]:
			match target:
				&"switch_o": remove_placement(52, &"psu_switch", &"switch_i")
				&"unplugged_cord":
					remove_placement(52, &"ac_cord", &"psu_ac")
					remove_placement(52, &"psu_switch", &"switch_i")
				&"peripheral_rest":
					remove_placement(52, &"video_cable", &"gpu_dp")
					remove_placement(52, &"keyboard", &"rear_usb")
				&"psu_ac", &"switch_i": _record_placement(52, source, target)
		if step == 53 and target == &"uefi_fans":
			return "%s 前上、前下风扇的测速信号分别来自 %s 和 %s。" % [row[2], _label(placed_target(48, &"fan_front_top")), _label(placed_target(48, &"fan_front_bottom"))]
		return row[2] % _label(target) if "%s" in row[2] else row[2]
	return _mismatch(step, source, target, phase)


func complete(step: int) -> bool:
	return STATIONS.has(step) and _active_phase(step).is_empty()


func reset() -> void:
	_placements.clear()


func has_placement(step: int, source: StringName, target: StringName) -> bool:
	return target in _placements.get(step, {}).get(source, [])


func _record_placement(step: int, source: StringName, target: StringName) -> void:
	if not _placements.has(step):
		_placements[step] = {}
	if not _placements[step].has(source):
		_placements[step][source] = []
	if not has_placement(step, source, target):
		_placements[step][source].append(target)


func remove_placement(step: int, source: StringName, target: StringName) -> void:
	if has_placement(step, source, target):
		var targets: Array = _placements[step][source]
		targets.erase(target)
		if targets.is_empty():
			_placements[step].erase(source)


func placed_target(step: int, source: StringName) -> StringName:
	var targets: Array = _placements.get(step, {}).get(source, [])
	return &"" if targets.is_empty() else targets.back()


func placement_sources(step: int) -> Array[StringName]:
	var sources: Array[StringName] = []
	for phase: Array in STATIONS.get(step, []):
		for row: Array in phase:
			if row[0] not in sources:
				sources.append(row[0])
	return sources


func delivery_shutdown() -> bool:
	return has_placement(54, &"keyboard", &"os_shutdown") and not has_placement(54, &"power_button", &"restart_case")


func _active_phase(step: int) -> Array:
	for phase: Array in STATIONS.get(step, []):
		for row: Array in phase:
			if not _placed(step, row):
				return phase
	return []


func _placed(step: int, row: Array) -> bool:
	var used: Array = _placements.get(step, {}).get(row[0], [])
	for target: StringName in row[1]:
		if target in used:
			return true
	return false


func _add_option(entries: Array, id: StringName) -> void:
	for entry: Dictionary in entries:
		if entry.id == id:
			return
	entries.append({"id": id, "label": _label(id)})


func _label(id: StringName) -> String:
	if POSITIONS.has(id):
		return POSITIONS[id]
	return Manual.OBJECTS[id].label


# The workbench verifies the live machine and POST. The diagnostic stations read
# the supplemental connections made here, including the actual fan-header assignment.
func _connection_issue(step: int, target: StringName) -> String:
	if step == 53:
		if target == &"uefi_delete" and not complete(52):
			return "请检查键盘、独显 DP 输出、显示器输入及外部供电，完成首次开机准备后再按 Delete。"
		if target == &"uefi_fans" and not complete(48):
			return "系统风扇测速通道缺项。断电后检查两只前进风扇的引线和各自占用的 SYS_FAN 座。"
	if step == 54:
		match target:
			&"ssd":
				if not has_placement(53, &"monitor", &"uefi_storage"):
					return "请先在 UEFI 的 NVMe 信息中核准目标盘的型号和容量。"
			&"front_usb_a":
				if not has_placement(47, &"usb_a_lead", &"front_usb_a_header"):
					return "前置 USB-A 未枚举设备。请检查宽排针座上的内部线头。"
			&"front_usb_c":
				if not has_placement(47, &"usb_c_lead", &"front_usb_c_header"):
					return "前置 USB-C 未枚举设备。请检查前置 Type-C 内接座。"
			&"front_audio":
				if not has_placement(46, &"hd_audio", &"jaud1"):
					return "前置耳机没有声音。请检查 HD AUDIO 到 JAUD1 的连接。"
			&"load_monitor":
				if not has_placement(53, &"monitor", &"uefi_fans"):
					return "先在 UEFI 读取风扇和温度趋势，再运行负载测试。"
	return ""


func _mismatch(step: int, source: StringName, target: StringName, phase: Array) -> String:
	if step == 32 and source == &"foreign_modular":
		return "这根线来自另一型号电源，模组端的针脚定义可能不同。请取 A850G 随附的原配线。"
	match target:
		&"radiator_bay": return "前置冷排样板只余 300 mm，338 mm 的显卡长出 38 mm。请用无前置冷排的通道。"
		&"hard_ledge": return "玻璃边缘接触硬台沿可能崩裂。双手托稳，平放到软垫上。"
		&"fan_path": return "这里在叶轮扫掠范围内。引线需绕过扇框，沿托盘背面或侧边线道收拢。"
		&"jfp1_reset", &"jfp1_led": return FrontIOWiring.wrong_power_pin(target)
		&"cpu_fan1": return "CPU_FAN1 留给 NH-D15S 中央风扇。前进风扇应接空闲的 SYS_FAN。"
		&"board_dp": return "这个 DP 口在主板 I/O 区。测试 RTX 4070 输出时，请接机箱后部显卡挡片上的 DP。"
		&"monitor_hdmi_input": return "显示线使用 DisplayPort，选 HDMI 会等待另一组输入信号。"
		&"uefi_expo": return "本轮先读取默认内存设置并完成硬件识别。启用 EXPO 会改变内存参数。"
		&"install_usb": return "这是启动介质本身。安装目标请按工单核准空白 Samsung 990 PRO 2 TB。"
	var pending: Array = []
	for row: Array in phase:
		if _placed(step, row):
			continue
		if source == row[0]:
			return "%s 与%s不匹配。请找到%s。" % [_label(source), _label(target), _label(row[1][0])]
		pending.append(_label(row[0]))
	return "当前需要操作%s。请先完成这组操作。" % "、".join(pending)
