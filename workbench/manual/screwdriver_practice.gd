extends RefCounted
## Observe one factory captive screw using the normal ED-02 hardware path.
## Never stage an assembly, turn a screw, or restore a player's changes.

const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const SCREW_INDEX := 0

var active := false
var completed := false
var saw_loosen := false
var saw_tighten := false
var _game: Node3D


func _init(game: Node3D) -> void:
	_game = game


func _cover() -> M2Cover:
	return _game.precision.controls.m2_cover


func _factory_cover_available() -> bool:
	return _game.precision.tray.is_on_bench() and _cover().has_factory_screws_on_board()


func _both_screws_tight() -> bool:
	return _cover().screws.all(func(screw: Fasteners.Fastener) -> bool: return screw.complete())


func start_issue() -> String:
	var issue: String = _game.desktop_practice_start_issue()
	if not issue.is_empty():
		return issue
	if _game.dimm_practice.active or _game.chassis_practice.active:
		return "请先退出正在进行的微练习。"
	if not _factory_cover_available():
		return "需要垫上的主板和仍在原位的出厂 M.2_1 散热盖；练习不会重置装配。"
	if not _both_screws_tight():
		return "请先在自由装配中拧紧散热盖的两颗螺钉。在出厂盖上，Shift + 按住左键是拧紧。"
	return ""


func start() -> bool:
	if active or not start_issue().is_empty():
		return false
	active = true
	completed = false
	saw_loosen = false
	saw_tighten = false
	_game.refresh_work_order()
	return true


func cancel() -> void:
	active = false
	completed = false
	saw_loosen = false
	saw_tighten = false


func note_drive_limit(part: StringName, index: int, loosened: bool) -> void:
	if not active or part != &"m2_cover" or index != SCREW_INDEX:
		return
	if not _game.in_desktop_practice_context() or not _factory_cover_available():
		return
	if loosened:
		saw_loosen = true
		saw_tighten = false
	elif saw_loosen:
		saw_tighten = true


func refresh() -> void:
	if not active and not completed:
		return
	if not _game.in_desktop_practice_context() or _game.powered or not _factory_cover_available():
		cancel()
		return
	if completed:
		if not _both_screws_tight():
			cancel()
		return
	if saw_tighten and not _cover().screws[SCREW_INDEX].complete():
		saw_tighten = false
	if saw_tighten and _both_screws_tight() and _game.precision.tools.driver_hand < 0 and not _game.precision_desktop.is_busy():
		active = false
		completed = true
		_game.precision.say("电批微练习完成：1 号螺钉已旋松并拧紧，电批已放下。")


func update_order(order: Dictionary) -> void:
	if not active:
		return
	var tools: Node3D = _game.precision.tools
	var held: bool = tools.driver_hand >= 0
	var both_tight := _both_screws_tight()
	order.steps = ["拿起电批", "旋松 1 号", "拧紧 1 号", "放下电批"]
	order.done = [held, saw_loosen, saw_tighten and both_tight, false]
	order.panel_action = false
	order.erase("manual_page")
	order.target = _cover().screws[SCREW_INDEX].contact_point()
	if not held:
		order.current = 0
		order.target = tools.driver.global_position
		order.title = "微练习 · 拿起电批"
		order.detail = "左键点电批。按 H 定位；退出：F5 → 退出电批微练习。"
	elif not saw_loosen:
		order.current = 1
		order.title = "微练习 · 旋松 1 号"
		order.detail = "指向 M.2 盖螺钉 1，按住左键等它对准、反转到位，再松开。H 定位。"
	elif not saw_tighten:
		order.current = 2
		order.title = "微练习 · 拧紧 1 号"
		order.detail = "同一位置，先按住 Shift，再按住左键。正转到位后松开。"
	elif not both_tight:
		order.current = 2
		order.target = _cover().screws[1].contact_point()
		order.title = "微练习 · 检查 2 号"
		order.detail = "另一颗螺钉已被旋松。先用 Shift + 按住左键拧紧 2 号。"
	else:
		order.current = 3
		order.target = tools.driver.global_position
		order.title = "微练习 · 放下电批"
		order.detail = "螺钉已拧紧。松开左键，按 X 放下电批。"
