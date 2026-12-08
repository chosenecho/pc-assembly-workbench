extends RefCounted

signal passed
## D1 manual physical targeting on the mat: never set a part pose, push a
## socket lever or commit installation from the guide controller.

const Profiles := preload("res://assembly/precision_profiles.gd")
const CPU := &"cpu"
const MOVE_DISTANCE := 0.015
const ROTATION_RADIANS := PI / 24.0

var active := false
var completed := false
var saw_rotation := false
var saw_translation := false
var saw_seat := false
var _game: Node3D
var _held: Node3D


func _init(game: Node3D) -> void:
	_game = game


func _bench_issue() -> String:
	if _game.powered or _game.manual_training.procedures.placed_target(52, &"ac_cord") != &"":
		return "请先关机、拔下交流电源线，再操作处理器。"
	if not _game.precision.tray.is_on_bench():
		return "本练习使用垫上放稳的主板，不会挪动已装的主板。"
	return ""


func start_issue() -> String:
	var issue: String = _game.desktop_practice_start_issue(self)
	if not issue.is_empty():
		return issue
	issue = _bench_issue()
	if not issue.is_empty():
		return issue
	if _game.installed.has(CPU):
		return "AM5 插座里已有处理器。练习不会拆除已装零件。"
	return ""


func start() -> bool:
	if active or not start_issue().is_empty():
		return false
	cancel()
	active = true
	_game.refresh_work_order()
	return true


func cancel() -> void:
	active = false
	completed = false
	saw_rotation = false
	saw_translation = false
	saw_seat = false
	_held = null


func _observe_movement(pickup: Transform3D, current: Transform3D) -> void:
	saw_translation = saw_translation or (current.origin - pickup.origin).slide(Vector3.UP).length() >= MOVE_DISTANCE
	saw_rotation = saw_rotation or Profiles.rotation_error(pickup.basis, current.basis) >= ROTATION_RADIANS


func note_seated_on_release(pickup: Transform3D, released: Transform3D) -> void:
	if active and _game.in_desktop_practice_context() and _bench_issue().is_empty():
		_observe_movement(pickup, released)
		saw_seat = true
		_held = null


func board_pickup_issue() -> String:
	# Moving the board would cancel the practice, even though the seated CPU
	# cannot be removed to retry. Lock the real lever before offering pickup.
	if active and saw_seat and _game.installed.has(CPU) and _game.cpu_latch_open:
		return "处理器已落座。请先扣紧 AM5 压杆，再搬动主板。"
	return ""


func refresh() -> void:
	if not active and not completed:
		return
	if not _game.in_desktop_practice_context() or not _bench_issue().is_empty():
		cancel()
		return
	var installed: bool = _game.installed.has(CPU)
	if completed:
		if not installed or _game.cpu_latch_open:
			cancel()
		return
	if installed and not saw_seat:
		cancel()
		return
	if saw_seat and installed and not _game.cpu_latch_open:
		if saw_translation and saw_rotation:
			completed = true
			active = false
			_game.precision.say("CPU 对位微练习完成：已自行转正、落座并锁上 AM5 压杆。")
			passed.emit()
		else:
			cancel()
			_game.precision.say("处理器已锁好。本次没有观察到完整的平移与旋转练习。")
		return
	var session: Node3D = _game.precision
	if session.part_id == CPU and is_instance_valid(session.item):
		if _held != session.item:
			_held = session.item
			saw_rotation = false
			saw_translation = false
		_observe_movement(session.pickup_pose, session.item.global_transform)
	elif not saw_seat:
		_held = null
		saw_rotation = false
		saw_translation = false


func update_order(order: Dictionary) -> void:
	if not active:
		return
	var session: Node3D = _game.precision
	var held: bool = session.part_id == CPU and is_instance_valid(session.item)
	var open: bool = _game.cpu_latch_open
	var socket: Node3D = _game.slot_nodes[CPU].model
	order.steps = ["打开压杆", "拿起处理器", "平移并转正", "落座", "锁压杆"]
	order.done = [open or saw_seat, held or saw_seat, saw_translation and saw_rotation, saw_seat, false]
	order.panel_action = false
	order.erase("manual_page")
	order.focus_dist = 0.30
	order.target = socket.global_position
	if saw_seat:
		order.current = 4
		order.title = "微练习 · 锁上 AM5 压杆"
		order.detail = "处理器已放入。左键点压杆，将它扣回。"
		order.target = session.controls.lever_tip()
	elif not open:
		order.current = 0
		order.title = "微练习 · 打开 AM5 压杆"
		order.detail = "左键点银色压杆。H 定位；F5 可退出练习。"
		order.target = session.controls.lever_tip()
	elif not held:
		order.current = 1
		order.title = "微练习 · 拿起处理器"
		order.detail = "左键点垫上的处理器。H 定位；先抬高越过压杆，再移向插座。"
		order.target = _game.source_nodes[CPU].model.global_position
	elif session.cpu_resting:
		order.current = 3
		order.title = "微练习 · 松手落座"
		order.detail = "已放正，按 X 松手。随后用压杆锁上。"
	else:
		var rotated := Profiles.rotation_error(session.item.global_basis, socket.global_basis) <= deg_to_rad(session.profile.degrees)
		var centered: bool = (session.item.global_position - socket.global_position).slide(Vector3.UP).length() <= float(session.profile.clearance)
		if rotated and centered:
			order.current = 3
			order.title = "微练习 · 缓慢降低"
			order.detail = "保持指针位置。松开 R，用 Ctrl + 滚轮向下降低，直到处理器落座。"
		else:
			order.current = 2
			order.title = "微练习 · 平移、转正"
			order.detail = "鼠标移至插座中心，← / → 转动对齐三角。受阻时 Ctrl + 滚轮向上抬高。"
