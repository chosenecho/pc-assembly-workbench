extends RefCounted
## The work order reads the same parts, controls and contacts the player can use.

const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerKit := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")

enum Stage { CPU, MEMORY, STORAGE, BOARD, COOLER, CASE_PARTS, CABLES, POST }
const NAMES := ["处理器", "双通道内存", "M.2 固态盘", "主板入箱", "CPU 散热器", "电源、风扇与显卡", "线缆连接", "开机自检"]
const CASE_PARTS := [&"psu", &"fan", &"gpu"]
const CASE_MOUNT_LABELS := {
	&"board": "主板安装位", &"gpu": "PCI_E1 显卡槽", &"psu": "电源仓",
	&"fan": "后风扇安装位", &"cooler": "CPU 散热器底座",
}
const PRECISE_INSTALL := {
	&"standoff": "将铜柱竖直放进空孔，起牙后顺时针拧两圈。",
	&"board": "双手托住主板两侧，让背部接口朝向机箱后方，再将螺丝孔对准铜柱放平。",
	&"cpu": "让处理器和 AM5 插座的三角标记对齐，捏住边缘放平后松手。",
	&"ram_a": "让金手指缺口对准 DIMMA2 的凸键，双手同时压下两端。",
	&"ram_b": "让金手指缺口对准 DIMMB2 的凸键，双手同时压下两端。",
	&"ssd": "金手指朝向 M.2_1 接口，尾端抬高约 25° 斜插到底，再压平尾端。",
	&"cooler": "双手握住散热塔两侧，将底座对准两条安装桥，水平落到处理器上。",
	&"gpu": "双手托住显卡，对齐后挡片与 PCI_E1，均匀压下两端。",
	&"psu": "双手握住后托架两边，让大风扇朝向底部滤网，模组接口先进入电源仓；沿导轨推到后托架贴合机箱。",
	&"fan": "握住风扇边框，对齐机箱后部的四个螺丝孔，把风扇贴平。",
}
const CABLE_SOCKETS := {
	&"board": "主板右侧的 24 针插座", &"cpu_1": "主板上缘的第一组 EPS 八针插座",
	&"cpu_2": "主板上缘的第二组 EPS 八针插座", &"gpu": "显卡顶边的 16 针插座",
	&"cpu_fan": "主板上的 CPU_FAN 插座", &"rear_fan": "主板上的 SYS_FAN 插座",
}


static func snapshot(game: Node3D) -> Dictionary:
	var done: Array[bool] = []
	for stage in NAMES.size():
		done.append(game.training_ready and _complete(game, stage))
	var current := done.find(false)
	if current < 0:
		current = NAMES.size()
	var ready: bool = game.training_ready and game.missing_for_post().is_empty() and game.power_switch_connected() and game.manual_training.procedures.complete(52)
	var action: Dictionary
	if not game.training_ready:
		action = _hint("准备工作台", "请稍候，零件与装配位置正在就绪。", game.global_position)
	elif ready or game.powered:
		action = _power(game, ready)
	else:
		action = _next_action(game, current)
	action.merge({"steps": NAMES, "done": done, "current": current, "ready": ready, "powered": game.powered, "review_monitor": game.display_has_signal()})
	return action


static func _complete(game: Node3D, stage: int) -> bool:
	match stage:
		Stage.BOARD: return game.installed.has(&"standoff") and game.precision_board_available()
		Stage.CPU: return game.installed.has(&"cpu") and not game.cpu_latch_open
		Stage.MEMORY: return game.dimm_recognized(&"ram_a") and game.dimm_recognized(&"ram_b")
		Stage.STORAGE: return game.installed.has(&"ssd") and game.ssd_fastened and game.precision.controls.shield_replaced
		Stage.COOLER: return _mounted(game, &"cooler")
		Stage.CASE_PARTS:
			for id: StringName in CASE_PARTS:
				if not _mounted(game, id):
					return false
			return true
		Stage.CABLES: return game.connected.has_all(game.CONNECTIONS.keys()) and game.power_switch_connected()
		Stage.POST: return game.post_passed()
	return false


static func _mounted(game: Node3D, id: StringName) -> bool:
	return game.installed.has(id) and game.precision.tools.secured(id)


static func _hint(title: String, detail: String, target: Vector3) -> Dictionary:
	return {"title": title, "detail": detail, "target": target}


static func _power(game: Node3D, ready: bool) -> Dictionary:
	var at: Vector3 = game.to_global(game.POWER_POSITION)
	if game.powered:
		var fault: StringName = game.post_fault()
		if fault != &"":
			var bank: Node3D = game.slot_nodes[&"board"].model.get_node("EZDebugLED")
			var checks := {&"CPU": "处理器、AM5 压杆和第一组 EPS 供电", &"DRAM": "每根已装内存的两侧卡扣", &"VGA": "显卡、PCI_E1 卡扣和显卡供电", &"BOOT": "M.2_1 硬盘和尾端锁扣"}
			return _hint("主板 %s 灯常亮" % fault, "关机后检查%s，再按机箱键复验。" % checks[fault], bank.global_position)
		if not game.display_has_signal():
			return _hint("显示器无信号", "检查显卡、电源线、DP 线和显示器输入。外设接线在手册第 52 页。", at)
		if not ready:
			return _hint("自检通过 · 工单待复核", "显示器已识别本机硬件。关机后可继续完成装配工单。", at)
		return _hint("开机自检通过", "按 H 查看工作台显示器，核对 CPU、内存和 SSD。手册第 53 页也可查看。", at)
	return _hint("按下电源键", "装配和接线已齐备。放下工具，按下机箱前面板电源键，运行开机自检。", at)


static func _next_action(game: Node3D, stage: int) -> Dictionary:
	var session: Node3D = game.precision
	var part: StringName = session.part_id
	var cable: StringName = session.cable_id
	if session.pending_removal:
		if part == &"gpu":
			return _hint("取出显卡", "按住 PCIe 卡扣，双手托稳显卡并竖直抬起。", game.slot_nodes[part].model.global_position)
		if part != &"":
			return _hint("取下%s" % game.parts[part].label, "握住部件的接触区，沿安装方向退出固定位置。", game.slot_nodes[part].model.global_position)
		return _hint("拔出线头", "握住插头外壳并按住卡扣，沿接口方向拔出。", game.cable_ports[cable].end.global_position)
	if session.controls.m2_cover._grip_hand >= 0:
		return _storage(game)
	var kit: CoolerKit = session.controls.cooler_mount
	for hold in kit._holds:
		if hold != null:
			return _kit_piece(game, kit, hold.piece)
	if not session.tools.held_screws.is_empty():
		if game.installed.has(&"board"):
			return _board_screws(game)
		return _hint("先放回主板螺丝", "将手中的螺丝放回零件盘，主板入箱后再对准空孔放入。", game.screw_piles[BoardScrew.DEFINITION_ID].global_position)
	if session.controls.paste_in_hand() and session.controls.board_ready_for_paste() and not session.controls.paste_applied:
		return _paste(game)
	if part != &"":
		return _part(game, part, true)
	if cable != &"":
		return _cable(game, cable, true)
	if stage in [Stage.CPU, Stage.MEMORY, Stage.STORAGE] and not game.board_accepts_components():
		return _board(game)
	match stage:
		Stage.BOARD: return _board(game)
		Stage.CPU: return _cpu(game)
		Stage.MEMORY: return _memory(game)
		Stage.STORAGE: return _storage(game)
		Stage.COOLER: return _cooler(game)
		Stage.CASE_PARTS:
			for id: StringName in CASE_PARTS:
				if not _mounted(game, id):
					return _case_part(game, id)
		Stage.CABLES:
			for id: StringName in game.CONNECTIONS:
				if not game.connected.has(id):
					return _cable(game, id, false)
			if not game.power_switch_connected():
				return _wiring_page(game, 45, "检查前面板开关线", "H 打开接线工位。沿 POWER SW 线找到主板底边的 JFP1。")
		Stage.POST:
			if not game.manual_training.procedures.complete(52):
				return _wiring_page(game, 52, "连接显示器与外部供电", "H 打开外设接线。接好显示器、键盘和交流电源，拨到 I 后回工作台按机箱键。")
	return _hint("检查装配项目", "按 F5 对照手册复核安装与紧固状态。", game.to_global(game.POWER_POSITION))


static func _wiring_page(game: Node3D, page: int, title: String, detail: String) -> Dictionary:
	var action := _hint(title, detail, game.to_global(game.POWER_POSITION))
	action.panel_action = true
	action.manual_page = page
	return action


# Desktop precision exposes a separate cursor mode while holding a tool. In VR,
# returning the tool also frees a hand for two-handed components.
static func _free_hands(game: Node3D, title: String, detail: String, at: Vector3) -> Dictionary:
	var session: Node3D = game.precision
	if session.tools.driver_hand >= 0:
		var release := "将工具放回垫上，松开侧握键或短按 Select" if game.precision_xr else "按 X 或 T 放回工具"
		return _hint("放回电动螺丝刀", "%s，再%s。" % [release, title], session.tools.driver_rest.origin)
	if session.controls.paste_in_hand():
		var release := "松开硅脂针管" if game.precision_xr else "按 X 或 Esc 放下针管"
		return _hint("放回硅脂针管", "%s，再%s。" % [release, title], session.controls.PASTE_HOME)
	return _hint(title, detail, at)


static func _drive(game: Node3D, title: String, detail: String, contact: Vector3) -> Dictionary:
	var tools: Node3D = game.precision.tools
	if tools.driver_hand < 0:
		var pickup := "在工具位按住侧握键，或短按 Select 拿起工具" if game.precision_xr else "在工具位左键拿起工具"
		return _free_hands(game, "拿起电动螺丝刀", "%s，准备%s。" % [pickup, title], tools.driver.global_position)
	var controls := "按住左键对位并运行，松开停机。Shift + 左键反转推荐方向。"
	if game.precision_xr:
		controls = "按住扳机或 Select 运行，松开停机。停机时按 Y/B 换向，或用空手指向拨键按 Select。"
	return _hint(title, detail + controls, contact)


static func held_part_issue(game: Node3D, id: StringName) -> String:
	var session: Node3D = game.precision
	if id in [&"ram_a", &"ram_b"]:
		if game.precision_xr:
			return session.dimm.installation_issue(id)
		return session.dimm.desktop_installation_issue(id)
	var issue: String = game.installation_issue(id)
	if not issue.is_empty():
		return issue
	if id == &"gpu" and not session.pcie_clip_open:
		return "先按开 PCI_E1 的卡扣。"
	if id == &"ssd" and not session.controls.shield_parked:
		return "先松开 M.2 散热盖的两颗螺钉，把盖翻面放入托位。"
	if id == &"cooler" and not session.controls.cooler_mount.ready_for_cooler():
		return "先换上并拧紧 AM5 散热器扣具。"
	return ""


static func _part(game: Node3D, id: StringName, held := false) -> Dictionary:
	var part: Dictionary = game.parts[id]
	var label: String = part.label
	var src: Node3D = game.source_nodes[id].model
	var dst: Node3D = game.slot_nodes[id].model
	if not held:
		if game.precision_xr:
			var grasp := "捏住" if id in [&"cpu", &"ssd", &"standoff"] else "握住"
			var contact: Vector3 = src.to_global(Profiles.part(id, part.size).pads[0])
			return _free_hands(game, "拿起%s" % label, "在标记处%s%s，准备装到 %s。" % [grasp, label, part.socket], contact)
		return _free_hands(game, "拿起%s" % label, "从防静电垫拿起%s，找到 %s。" % [label, part.socket], src.global_position)
	var issue := held_part_issue(game, id)
	var session: Node3D = game.precision
	if not issue.is_empty():
		return _hint("先放回%s" % label, "将%s放回防静电垫。%s" % [label, issue], game.source_nodes[id].target.global_position)
	if game.precision_xr and session.profile.dual and session.secondary < 0:
		var support: Vector3 = session.item.to_global(session.profile.pads[1 - session.primary_pad])
		return _hint("双手托住%s" % label, "保持握持，用另一只手握住标记处，再把零件移向 %s。" % part.socket, support)
	if not game.precision_xr and id in [&"ram_a", &"ram_b"]:
		return _hint("点击 %s 插槽" % part.socket, "左键点亮起的长槽即可压入，按 X / Esc 可放下。", dst.global_position)
	if not game.precision_xr and CASE_MOUNT_LABELS.has(id):
		return _hint("点击%s" % CASE_MOUNT_LABELS[id], "左键点机箱安装位或它的标签。按 H 可把安装位移到画面中央。", dst.global_position)
	return _hint("安装%s" % label, PRECISE_INSTALL[id], dst.global_position)


static func _board(game: Node3D) -> Dictionary:
	if not game.installed.has(&"standoff"):
		return _part(game, &"standoff")
	if not game.installed.has(&"board"):
		return _part(game, &"board")
	return _board_screws(game)


static func _board_screws(game: Node3D) -> Dictionary:
	var empty := -1
	var seated: BoardScrew
	# In the handbook start opposite corners loosely to align the board before tightening.
	var handbook: bool = game.manual_training.active
	var holes: Array = [0, 7, 2, 5, 1, 6, 3, 4] if handbook else range(game.screw_targets.size())
	for index: int in holes:
		var screw: BoardScrew = game.occupied_screw_holes.get(index)
		if empty < 0 and screw == null:
			empty = index
		elif seated == null and screw != null and screw.state == BoardScrew.State.SEATED:
			seated = screw
	if handbook and empty >= 0:
		seated = null
	var type := BoardScrew.DEFINITION_ID
	var pile: Node3D = game.screw_piles[type]
	var tools: Node3D = game.precision.tools
	var in_hand: bool = not tools.held_screws.is_empty()
	var in_bag: bool = not game.precision_xr and not game.precision_desktop._bag_board_screws.is_empty()
	if empty >= 0 and (in_hand or in_bag) and (seated == null or tools.driver_hand < 0):
		var hole: Vector3 = game.screw_targets[empty].global_position
		return _free_hands(game, "放入主板螺丝", "将一颗 #6-32 主板螺丝从正上方放进第 %d 个空孔。" % (empty + 1), hole)
	if seated != null:
		var detail := "主板螺丝已紧固 %d/%d。" % [game.fastened_screw_count(), game.screw_targets.size()]
		return _drive(game, "拧紧主板螺丝", detail + "批头对准十字槽，正转拧紧。", seated.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT))
	var pickup := pile.global_position
	if game.precision_xr:
		for screw: BoardScrew in game.screw_instances:
			if screw.definition_id == type and screw.state == BoardScrew.State.TRAY:
				pickup = screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
				break
	return _free_hands(game, "拿取主板螺丝", "从零件盘拿取 #6-32 主板螺丝，准备放入主板空孔。", pickup)


static func _cpu(game: Node3D) -> Dictionary:
	var at: Vector3 = game.precision.controls.lever_tip()
	var where := "机箱内" if game.installed.has(&"board") else "防静电垫上"
	if not game.cpu_latch_open:
		return _free_hands(game, "抬起 AM5 压杆", "找到%s主板插座边缘的银色压杆，向外拨离挂钩后抬起。" % where, at)
	if game.installed.has(&"cpu"):
		return _free_hands(game, "扣紧 AM5 压杆", "处理器已就位。将压杆压下，扣回插座旁的挂钩。", at)
	return _part(game, &"cpu")


static func _memory(game: Node3D) -> Dictionary:
	var board_index := int(game.installed.has(&"board"))
	for slot: StringName in [&"ram_a", &"ram_b"]:
		if game.installed.has(slot):
			for end in 2:
				if game.precision.ram_clip_open(slot, end):
					return _hint("锁紧 %s 卡扣" % game.parts[slot].socket, "向内合上已装内存的卡扣。", game.precision.controls.clip_tip_position(slot, board_index, end))
	var id := &"ram_b" if game.installed.has(&"ram_a") else &"ram_a"
	if not game.precision_xr:
		return _part(game, id)
	var board := int(game.installed.has(&"board"))
	for end in 2:
		if not game.precision.ram_clip_open(id, end):
			var slot: String = game.parts[id].socket
			var end_name := "上端" if end == 0 else "下端"
			return _free_hands(game, "打开 %s 卡扣" % slot, "向外拨开 %s 的%s卡扣，两端都打开后再拿内存。" % [slot, end_name], game.precision.controls.clip_tip_position(id, board, end))
	return _part(game, id)


static func _storage(game: Node3D) -> Dictionary:
	var cover: M2Cover = game.precision.controls.m2_cover
	if cover._grip_hand >= 0:
		if cover._location == M2Cover.Location.TRAY and cover.liner_peeled and game.ssd_fastened:
			return _hint("装回 M.2 散热盖", "将导热垫朝下，盖板两端对孔放平后松手。", cover.seat_pose().origin)
		return _hint("翻面停放散热盖", "竖直提起盖板，翻面放到 M.2_1 托位，让导热垫朝上。", cover.tray_pose().origin)
	if cover._location == M2Cover.Location.FACTORY:
		for screw in cover.screws:
			if not is_zero_approx(screw.depth):
				return _drive(game, "松开 M.2 盖螺钉", "对准第 %d 颗盖板螺钉，反转拧松。两颗都松开后再取盖。" % (screw.index + 1), screw.contact_point())
		return _free_hands(game, "取下 M.2 散热盖", "握住长边，竖直提起盖板，再翻面放入托位。", cover.cover.global_position)
	if cover._location == M2Cover.Location.TRAY and not cover.liner_peeled:
		return _free_hands(game, "揭下导热垫保护膜", "捏起金色膜舌，沿导热垫长边揭到另一端。", cover.liner_tab.global_position)
	if cover._location == M2Cover.Location.REFITTED:
		for screw in cover.screws:
			if not screw.complete():
				return _drive(game, "拧紧 M.2 盖螺钉", "对准第 %d 颗盖板螺钉，正转拧紧。" % (screw.index + 1), screw.contact_point())
	if game.ssd_fastened:
		return _free_hands(game, "拿起 M.2 散热盖", "硬盘尾端已锁定。握住托位上的盖板，准备翻面装回。", cover.cover.global_position)
	if not game.installed.has(&"ssd"):
		return _part(game, &"ssd")
	return _free_hands(game, "锁住 M.2 尾端", "一手压住固态盘尾端，另一手转动锁扣固定硬盘。", game.ssd_lock.global_position)


static func _cooler(game: Node3D) -> Dictionary:
	if game.installed.has(&"cooler"):
		return _mount_screws(game, &"cooler")
	var kit: CoolerKit = game.precision.controls.cooler_mount
	if not kit.ready_for_cooler():
		return _kit(game, kit)
	if not game.precision.controls.paste_applied:
		return _paste(game)
	return _part(game, &"cooler")


static func _paste(game: Node3D) -> Dictionary:
	var controls: Node3D = game.precision.controls
	if not controls.paste_in_hand():
		return _free_hands(game, "拿起硅脂针管", "从工具区拿起 NT-H1，准备在处理器中央和四角点涂。", controls.paste_tool.global_position)
	var cpu: Node3D = game.slot_nodes[&"cpu"].model
	for index in controls.PASTE_SITES.size():
		if not controls.filled_sites.has(index):
			var site := "中央" if index == 0 else "第 %d 个角" % index
			var at := cpu.to_global(controls.PASTE_SITES[index] + Vector3.UP * 0.0038)
			return _hint("点涂 CPU 硅脂", "已涂 %d/5 点。针尖对准%s，按压一次活塞。" % [controls.filled_sites.size(), site], at)
	return _free_hands(game, "拿起风冷散热器", "双手握住散热塔两侧。", game.source_nodes[&"cooler"].model.global_position)


static func _kit(game: Node3D, kit: CoolerKit) -> Dictionary:
	# Finish each kind of attachment before picking the next. Prefer a part already
	# in the bag and a screw already seated, so a quantity picked up together is usable.
	for pieces: Array in [kit._stock_screws, kit._stock_rails, kit._spacers, kit._bridges, kit._kit_screws]:
		var candidate: CoolerKit.Piece
		for piece: CoolerKit.Piece in pieces:
			var original := piece.kind in [CoolerKit.Kind.STOCK_SCREW, CoolerKit.Kind.STOCK_RAIL]
			var goal := CoolerKit.State.TRAY if original else (CoolerKit.State.FIXED if piece.kind == CoolerKit.Kind.KIT_SCREW else CoolerKit.State.ON_BOARD)
			if piece.state == goal:
				continue
			if candidate == null:
				candidate = piece
			if piece.state == CoolerKit.State.BAG or (piece.state == CoolerKit.State.ON_BOARD and game.precision.tools.driver_hand >= 0):
				candidate = piece
				break
		if candidate != null:
			return _kit_piece(game, kit, candidate)
	return _part(game, &"cooler")


static func _kit_piece(game: Node3D, kit: CoolerKit, piece: CoolerKit.Piece) -> Dictionary:
	var original := piece.kind in [CoolerKit.Kind.STOCK_SCREW, CoolerKit.Kind.STOCK_RAIL]
	if piece.state in [CoolerKit.State.HELD, CoolerKit.State.BAG]:
		if original:
			var count := 2 if piece.kind == CoolerKit.Kind.STOCK_RAIL else 4
			for slot in count:
				var target := kit._tray.to_global(kit._slot_point(piece.kind, slot))
				if kit._open_tray_slot(piece, target) == slot:
					return _free_hands(game, "收好原厂扣具", "将%s放入托盘原件区的空槽。" % piece.label, target)
		elif piece.kind == CoolerKit.Kind.BRIDGE:
			return _hint("放平安装桥", "将 CPU 标记朝向处理器，把两端放在同一排隔柱上。", kit._board_pose(piece).origin)
		else:
			for hole in 4:
				if kit._hole_free(piece.kind, hole):
					var height := CoolerKit.KIT_HEAD_Y if piece.kind == CoolerKit.Kind.KIT_SCREW else 0.0
					var at := kit._board.to_global(kit._hole_position(hole, height))
					return _free_hands(game, "装入%s" % piece.label, "从空孔正上方竖直放入，落到孔位后松手。", at)
	if piece.kind == CoolerKit.Kind.STOCK_SCREW and piece.state == CoolerKit.State.ON_BOARD:
		return _drive(game, "松开原厂扣具螺钉", "对准%s，反转拧松。" % piece.label, kit._board_pose(piece).origin)
	if piece.kind == CoolerKit.Kind.KIT_SCREW and piece.state == CoolerKit.State.ON_BOARD:
		return _drive(game, "拧紧安装桥螺钉", "对准%s，正转拧紧。" % piece.label, kit._board_pose(piece).origin)
	var detail := "握住%s竖直提起，放入原件区。" % piece.label if original else "从扣具托盘拿起%s，对准处理器旁的安装孔。" % piece.label
	return _free_hands(game, "拿取%s" % piece.label, detail, piece.model.global_position)


static func _case_part(game: Node3D, id: StringName) -> Dictionary:
	if game.installed.has(id):
		return _mount_screws(game, id)
	if id == &"gpu" and not game.precision.pcie_clip_open:
		return _free_hands(game, "打开显卡插槽卡扣", "按下 PCI_E1 插槽末端的卡扣，再拿起显卡。", game.precision.controls.gpu_latch_position())
	return _part(game, id)


static func _mount_screws(game: Node3D, id: StringName) -> Dictionary:
	var next: Fasteners.Fastener
	for screw: Fasteners.Fastener in game.precision.tools.mount_fasteners[id]:
		if not screw.complete() and (next == null or screw.depth < next.depth):
			next = screw
	var label: String = game.parts[id].label
	var detail := "对准%s的第 %d 颗固定螺丝，正转拧紧。" % [label, next.index + 1]
	if id == &"cooler":
		detail = "左右交替拧紧。先对准标记的一侧，正转。"
	return _drive(game, "固定%s" % label, detail, next.contact_point())


static func held_cable_issue(game: Node3D, id: StringName) -> String:
	var wire: Array = game.CONNECTIONS[id]
	if id != &"gpu" and not game.installed.has(&"board"):
		return "先将主板安装到机箱。"
	if not game.installed.has(wire[3]):
		return "先安装%s。" % game.parts[wire[3]].label
	return ""


static func _cable(game: Node3D, id: StringName, held: bool) -> Dictionary:
	var wire: Array = game.CONNECTIONS[id]
	var ports: Dictionary = game.cable_ports[id]
	if held:
		var issue := held_cable_issue(game, id)
		if not issue.is_empty():
			return _hint("先放回线头", "放回%s线头。%s" % [wire[0], issue], ports.start.global_position)
		return _hint("连接%s" % wire[0], "将插头键位对准%s，沿接口方向推到底。" % CABLE_SOCKETS[id], ports.end.global_position)
	var source := "电源" if not wire[1].is_empty() else ("散热器" if id == &"cpu_fan" else "后风扇")
	return _free_hands(game, "拿起%s线头" % wire[0], "从%s一侧拿起线头，找到%s。" % [source, CABLE_SOCKETS[id]], ports.start.global_position)
