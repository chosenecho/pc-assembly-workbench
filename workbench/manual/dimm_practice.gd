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


func start_issue() -> String:
	var issue: String = _game.desktop_practice_start_issue()
	if not issue.is_empty():
		return issue
	if _game.screwdriver_practice.active or _game.chassis_practice.active:
		return "请先退出正在进行的微练习。"
	if _game.installed.has(SLOT):
		return "DIMMA2 已装有内存。练习不会拔出已装零件；可在自由装配中先手动取下内存 A。"
	if not _game.precision.tray.is_on_bench():
		return "本练习使用垫上的主板；不会移动已装的主板。"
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
	if active and id == SLOT and _game.in_desktop_practice_context():
		saw_key_rejection = true


func refresh() -> void:
	if not active and not completed:
		return
	if not _game.in_desktop_practice_context() or _game.powered or not _game.precision.tray.is_on_bench():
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
