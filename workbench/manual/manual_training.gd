extends RefCounted
## The handbook observes the live machine; only operations performed at the
## supplementary workstations and the three inspection visits have local state.
const Manual := preload("res://workbench/manual/assembly_manual.gd")
const Progress := preload("res://workbench/manual/assembly_progress.gd")
const Procedures := preload("res://workbench/manual/bench_procedures.gd")
const FrontIOWiring := preload("res://workbench/front_io_wiring.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const CHAPTERS := ["准备机箱", "桌面预装", "主板入箱", "安装风冷", "机箱部件", "接线理线", "首次启动"]
const LAST_STEP := [6, 18, 23, 31, 38, 49, 54]
const FRONT_IO_LOCATIONS := {
	45: FrontIOWiring.POWER_LOCATION,
	46: "主板左下角 · 音频插头堵孔对缺针",
	47: "主板 USB 接口 · 观察宽度与外壳缺口",
	48: "机箱前框 · 分别追踪上、下风扇引线",
}

var game: Node3D
var procedures := Procedures.new()
var active := false
var free_wiring_open := false
var _observed: Dictionary[int, bool] = {}

func _init(workbench: Node3D) -> void:
	game = workbench

func can_start() -> bool:
	return not game.powered or procedures.complete(52)

func start_training() -> void:
	if active:
		return
	if not can_start():
		game.status.text = "请先按机箱电源键关机，再开始手册训练。"
		return
	free_wiring_open = false
	active = true
	game.refresh_work_order()

func pause_training() -> void:
	active = false
	game.refresh_work_order()

func reset() -> void:
	free_wiring_open = false
	procedures.reset()
	_observed.clear()

func step_done(number: int) -> bool:
	if not active:
		return false
	if number == 36:
		return procedures.complete(36) and (game.precision.pcie_clip_open or game.installed.has(&"gpu"))
	if number == 52 and procedures.delivery_shutdown() and not procedures.has_placement(54, &"psu_switch", &"switch_i"):
		# Step 54 deliberately disconnects the live cables after the first POST.
		return true
	if Manual.STEPS[number - 1].kind == "action":
		return procedures.complete(number)
	if number == 51 and procedures.delivery_shutdown():
		# Shutting down to fasten the panels is part of the delivery rehearsal.
		return true
	return _observed.has(number) or Progress.done(game, number)

func current_step() -> int:
	if not active:
		return 1
	for number in range(1, 51):
		if not step_done(number):
			return number
	# Supply mains and peripherals before pressing the case button.
	for number in [52, 51, 53, 54]:
		if not step_done(number):
			return number
	return 55

func can_act(number: int) -> bool:
	if not active:
		return number in [45, 52]
	return number == current_step() and number <= 54 and Manual.STEPS[number - 1].kind == "action" and not procedures.complete(number)

func options(number: int) -> Dictionary:
	return procedures.options(number, not active)

func supply_readout() -> String:
	var connected := PackedStringArray()
	for source: StringName in [&"video_cable", &"monitor", &"keyboard", &"ac_cord"]:
		var target := procedures.placed_target(52, source)
		if target != &"":
			connected.append(Procedures.POSITIONS[target] if source == &"monitor" else str(Manual.OBJECTS[source].label))
	var position := "I" if procedures.has_placement(52, &"psu_switch", &"switch_i") else "O"
	return "电源开关 %s 档　·　已就位：%s" % [position, "无" if connected.is_empty() else "、".join(connected)]

func free_wiring_issue() -> String:
	if not game.installed.has(&"board"):
		return "先把主板放入机箱，再连接前面板开关线。"
	if game.powered or procedures.has_placement(52, &"psu_switch", &"switch_i"):
		return "先到手册第 52 步，把电源拨至 O，再操作 POWER SW。"
	return ""

func open_free_wiring() -> String:
	var issue := free_wiring_issue()
	if not issue.is_empty():
		return issue
	if active or procedures.complete(45):
		return "POWER SW 已接好，可在第 45 步拔开。"
	free_wiring_open = true
	game.refresh_work_order()
	game.precision_desktop.set_view_preset(0, true)
	game.precision_desktop.orbit.focus_point(game.front_io.focus_point(), 0.45)
	game.status.text = "在接线台点选 POWER SW 和对应针位。按 F5 可收起接线台。"
	return ""

func close_free_wiring() -> void:
	if free_wiring_open:
		free_wiring_open = false
		game.refresh_work_order()

func front_io_task() -> Dictionary:
	if not active and not free_wiring_open:
		return {}
	var number := current_step() if active else 45
	if not FRONT_IO_LOCATIONS.has(number):
		return {}
	var sources := procedures.placement_sources(number)
	var targets: Array[StringName] = []
	for entry: Dictionary in options(number).targets:
		targets.append(entry.id)
	return {
		"location": FRONT_IO_LOCATIONS[number],
		"sources": sources,
		"targets": targets,
		"placements": _front_io_placements(number, sources),
		"submit": _submit_front_io.bind(number),
	}

func installed_front_io_harnesses() -> Dictionary:
	var placements := {}
	if game.installed.has(&"board"):
		for number: int in FRONT_IO_LOCATIONS:
			placements.merge(_front_io_placements(number, procedures.placement_sources(number)))
	return placements

func _front_io_placements(number: int, sources: Array[StringName]) -> Dictionary:
	var placements := {}
	for source: StringName in sources:
		var target := procedures.placed_target(number, source)
		if target != &"":
			placements[source] = target
	return placements

func _submit_front_io(source: StringName, target: StringName, number: int) -> String:
	return perform(number, source, target)

func perform(number: int, source: StringName, target: StringName) -> String:
	if not can_act(number):
		return "请先完成工单的当前操作。"
	if not active:
		if number == 45:
			var issue := free_wiring_issue()
			if not issue.is_empty():
				return issue
		elif target == &"gpu_dp" and not game.installed.has(&"gpu"):
			return "请先装好显卡，再连接显卡的 DP 输出。"
		elif target == &"rear_usb" and not game.installed.has(&"board"):
			return "请先把主板放入机箱，再接后置 USB。"
		elif target == &"psu_ac" and not game.installed.has(&"psu"):
			return "请先把电源放入机箱，再接交流电源线。"
	if number in [50, 53, 54]:
		var missing: PackedStringArray = game.missing_for_post(false)
		if not missing.is_empty():
			return "请先回到工作台检查：%s。" % "、".join(missing)
	if number == 53 and not game.display_has_signal():
		return "请先按机箱电源键，通过自检后再进入 UEFI。"
	var was_shutdown := procedures.delivery_shutdown()
	if number == 54 and game.powered == was_shutdown:
		return "请按机箱电源键%s后继续交付。" % ("关机" if was_shutdown else "启动")
	var was_on := procedures.has_placement(52, &"psu_switch", &"switch_i")
	var feedback := procedures.perform(number, source, target, not active)
	if not active and number == 45 and procedures.complete(45):
		free_wiring_open = false
	if was_on and not procedures.has_placement(52, &"psu_switch", &"switch_i"):
		game.turn_power_off()
	if number == 54 and was_shutdown != procedures.delivery_shutdown():
		game.power_on()
		assert(game.powered != procedures.delivery_shutdown(), "Delivery power must match the workbench")
	game.status.text = feedback
	game.refresh_work_order()
	return feedback

func firmware_readout() -> String:
	if not game.display_has_signal():
		return "无信号"
	var modules := PackedStringArray()
	var capacity := 0
	for id: StringName in [&"ram_a", &"ram_b"]:
		if game.dimm_recognized(id):
			var memory: Dictionary = game.catalog.definition(game.parts[id].definition)
			capacity += int(memory.kit.module_capacity_gb)
			modules.append("DIMMA2" if id == &"ram_a" else "DIMMB2")
	var processor: String = game.catalog.definition(game.parts[&"cpu"].definition).model if game.installed.has(&"cpu") else "未识别"
	var disk: String = game.catalog.definition(game.parts[&"ssd"].definition).model if game.installed.has(&"ssd") else "未识别"
	var headers := PackedStringArray()
	for fan: StringName in [&"cpu_fan", &"rear_fan"]:
		if game.connected.has(fan):
			headers.append("CPU_FAN1" if fan == &"cpu_fan" else "SYS_FAN1")
	for fan: StringName in [&"fan_front_top", &"fan_front_bottom"]:
		var header := procedures.placed_target(48, fan)
		if header != &"":
			headers.append(String(header).to_upper())
	return "%s\n内存 %d GB · %s\nM.2_1 · %s\n风扇接座 · %s" % [processor, capacity, " + ".join(modules), disk, "未识别" if headers.is_empty() else " / ".join(headers)]

func first_missing_before_post() -> String:
	if active:
		for number in [1, 2, 3, 4, 5, 6, 28, 32, 36, 45, 46, 47, 48, 49, 50, 52]:
			if number == 52 and step_done(52):
				continue
			if not procedures.complete(number):
				return "手册第 %d 步 · %s" % [number, Manual.STEPS[number - 1].title]
	return ""

func installation_issue(id: StringName) -> String:
	if active:
		var required := 6
		match id:
			&"cooler": required = 28
			&"psu": required = 32
			&"gpu": required = 36
		if not procedures.complete(required):
			return "先完成手册第 %d 步 · %s。" % [required, Manual.STEPS[required - 1].title]
	return ""

func inspection_target(number: int) -> Vector3:
	match number:
		7:
			var boards: Dictionary = game.slot_nodes if game.installed.has(&"board") else game.source_nodes
			return boards[&"board"].model.global_position
		19: return game.slot_nodes[&"standoff"].model.global_position
		24: return game.to_global(CoolerMount.TRAY_CENTER)
	assert(false, "Expected an inspection step")
	return Vector3.ZERO

func observe(number: int) -> void:
	if active and number == current_step() and Manual.STEPS[number - 1].kind == "guide":
		_observed[number] = true

func update_order(order: Dictionary) -> void:
	var number := current_step()
	var current := 0
	var finished: Array[bool] = []
	for last: int in LAST_STEP:
		finished.append(number > last)
		if number > last:
			current += 1
	order.steps = CHAPTERS
	order.done = finished
	order.current = current
	order.training_complete = number == 55
	if number == 55:
		order.title = "整机已交付"
		order.detail = "已完成装配、开机自检和交付复验。"
		return
	var step: Dictionary = Manual.STEPS[number - 1]
	order.step_number = number
	if number == 36 and procedures.complete(36):
		order.title = "36  %s" % order.title
		return
	match step.kind:
		"action":
			order.title = "%02d  %s" % [number, step.title]
			order.detail = "在工作台连接线头与端口，或在手册选配。" if FRONT_IO_LOCATIONS.has(number) else "打开装机手册，选择本步的物件和操作位置。"
			order.panel_action = true
		"guide":
			order.title = "%02d  %s" % [number, step.title]
			order.detail = "定位并观察标记处的实物，再按下一项工单操作。"
			order.target = inspection_target(number)
		"live":
			order.title = "%02d  %s" % [number, order.title]
