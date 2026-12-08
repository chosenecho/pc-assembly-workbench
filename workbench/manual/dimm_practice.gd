extends RefCounted
## D1 desktop micro-practice. Observe the running bench; never move a part,
## change a latch, roll back the assembly, or manufacture input for the player.

const SLOT := &"ram_a"

var active := false
var completed := false
var saw_key_rejection := false
var _game: Node3D


func _init(game: Node3D) -> void:
	_game = game


func _free_desktop() -> bool:
	return (
		_game.training_ready and _game.precision_xr == null
		and not _game.is_assessment_active() and not _game.assessment_panel.opened()
		and not _game.manual_training.active and not _game.manual_training.free_wiring_open
		and not _game.service_panel.opened() and not _game.service_desk.wiring
	)


func start_issue() -> String:
	if not _free_desktop() or _game.settings_panel.visible or _game.catalog_browser.visible:
		return "请先返回桌面自由装配，再开始微练习。"
	if _game.powered:
		return "请先关机；练习不会改动当前装配。"
	if _game.installed.has(SLOT):
		return "DIMMA2 已装有内存。练习不会拔出已装零件；可在自由装配中先手动取下内存 A。"
	if not _game.precision.tray.is_on_bench():
		return "本练习使用垫上的主板；不会移动已装的主板。"
	var session: Node3D = _game.precision
	for index in 2:
		if session.hand_busy(index) or session.tools.occupied(index):
			return "请先放下手上的零件或工具，等当前动作结束。"
	if session.item != null or _game.precision_desktop.is_busy() or _game.physics_world.chassis_grabbed:
		return "请先放下手上的零件或工具，等当前动作结束。"
	return ""


func start() -> bool:
	if active or not start_issue().is_empty():
		return false
	active = true
	completed = false
	saw_key_rejection = false
	_game.refresh_work_order()
	return true


func cancel() -> void:
	active = false
	completed = false
	saw_key_rejection = false


func note_key_rejection(id: StringName) -> void:
	if active and id == SLOT and _free_desktop():
		saw_key_rejection = true


func refresh() -> void:
	if not active and not completed:
		return
	if not _free_desktop() or _game.powered or not _game.precision.tray.is_on_bench():
		cancel()
	elif active and _game.dimm_recognized(SLOT):
		active = false
		completed = true
		var result := "已观察反向受阻并正确装入。" if saw_key_rejection else "已直接正确装入，未尝试反向试插。"
		_game.precision.say("内存微练习完成：%s DIMMA2 两端已锁定。" % result)
	elif completed and not _game.dimm_recognized(SLOT):
		cancel()


func update_order(order: Dictionary) -> void:
	if not active:
		return
	var held: bool = _game.precision.item != null and _game.precision.part_id == SLOT
	order.steps = ["拿起内存 A", "对位并锁定"]
	order.done = [held, false]
	order.current = 1 if held else 0
	order.panel_action = false
	order.erase("manual_page")
	order.target = _game.slot_nodes[SLOT].model.global_position if held else _game.source_nodes[SLOT].model.global_position
	if not held:
		order.title = "微练习 · 拿起内存 A"
		order.detail = "左键点垫上的内存 A。H 定位；退出：F5 → 退出内存微练习。"
	elif saw_key_rejection:
		order.title = "微练习 · 对正缺口"
		order.detail = "观察缺口与槽键，← / → 每次转 90°。对正后再点 A2，检查两端锁扣。"
	else:
		order.title = "微练习 · 内存防呆"
		order.detail = "试试反向：等动作停稳，分两次按 →，再点 DIMMA2。也可直接对正装入。"
