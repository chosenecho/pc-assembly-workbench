extends RefCounted
## D1 manual chassis turnover; observes the real chassis rigid body and tabletop.
## A target pose, scripted preset or airborne angle is never a completed landing.

const FACE_LEVEL_Y := 0.9659258 # cos(15 degrees)
const START_REST_TOLERANCE := 0.012
const SETTLE_SECONDS := 0.28
const LINEAR_REST_SPEED := 0.045
const ANGULAR_REST_SPEED := 0.16

var active := false
var completed := false
var saw_pickup := false
var saw_flip := false
var _released_inverted := false
var _settled_seconds := 0.0
var _wrong_landing_seconds := 0.0
var _game: Node3D


func _init(game: Node3D) -> void:
	_game = game


func _body() -> RigidBody3D:
	return _game.physics_world.chassis_body


func _board_face_y() -> float:
	# +Y is the opening over the motherboard; -Y is the cable-side opening.
	return _body().global_basis.y.normalized().y


func _bench_supported() -> bool:
	var world: Node3D = _game.physics_world
	# Do not treat contact with the side of the bench slab as a tabletop landing.
	return _body().global_position.y >= world.chassis_home_tf.origin.y - 0.04 and world.chassis_touches_workbench()


func _speed_is_low() -> bool:
	var body := _body()
	return body.linear_velocity.length() <= LINEAR_REST_SPEED and body.angular_velocity.length() <= ANGULAR_REST_SPEED


func _at_board_side_start() -> bool:
	if _board_face_y() < FACE_LEVEL_Y or not _speed_is_low():
		return false
	# The parked starting chassis may be asleep a few millimeters above the slab.
	# Allow that initial pose on entry; a completed landing always requires contact.
	return _bench_supported() or _body().global_position.distance_to(_game.physics_world.chassis_home_tf.origin) <= START_REST_TOLERANCE


func _case_is_clear() -> bool:
	for id: StringName in [&"board", &"cooler", &"gpu", &"psu", &"fan"]:
		if _game.installed.has(id):
			return false
	return not _game.delivery_panels.glass_panel.visible and not _game.delivery_panels.cable_panel.visible and _game.connected.is_empty()


func start_issue() -> String:
	var issue: String = _game.desktop_practice_start_issue()
	if not issue.is_empty():
		return issue
	if _game.dimm_practice.active or _game.screwdriver_practice.active:
		return "请先退出正在进行的微练习。"
	if not _case_is_clear():
		return "请用未装硬件、未接线、未装侧板的空机箱。垫上的主板和预装件不必拆除。"
	if not _game.is_physics_processing() or _game.physics_world.chassis_quick_flip_active() or not _at_board_side_start():
		return "请将机箱主板面朝上，在工作台上放稳后再开始。"
	return ""


func start() -> bool:
	if active or not start_issue().is_empty():
		return false
	active = true
	completed = false
	_clear_attempt()
	_game.refresh_work_order()
	return true


func _clear_attempt() -> void:
	saw_pickup = false
	saw_flip = false
	_released_inverted = false
	_settled_seconds = 0.0
	_wrong_landing_seconds = 0.0


func cancel() -> void:
	active = false
	completed = false
	_clear_attempt()


func note_manual_pickup() -> void:
	if active:
		_clear_attempt()
		saw_pickup = _at_board_side_start()
	elif completed:
		cancel()


func note_manual_release() -> void:
	if not active or not saw_pickup:
		return
	if _board_face_y() <= -FACE_LEVEL_Y:
		saw_flip = true
		_released_inverted = true
		_settled_seconds = 0.0
	else:
		_clear_attempt()


func refresh() -> void:
	if not active and not completed:
		return
	if not _game.in_desktop_practice_context() or _game.powered or not _case_is_clear():
		cancel()
	elif completed and (_board_face_y() > -FACE_LEVEL_Y or not _bench_supported()):
		cancel()


func sample(delta: float) -> void:
	if not active:
		return
	refresh()
	if not active:
		return
	if _game.physics_world.chassis_grabbed:
		if saw_pickup and _board_face_y() <= -FACE_LEVEL_Y:
			saw_flip = true
		return
	if not _released_inverted:
		return
	if not _speed_is_low():
		_settled_seconds = 0.0
		_wrong_landing_seconds = 0.0
		return
	if _board_face_y() > -FACE_LEVEL_Y or not _bench_supported():
		_settled_seconds = 0.0
		_wrong_landing_seconds += delta
		if _wrong_landing_seconds >= SETTLE_SECONDS:
			_clear_attempt()
			_game.precision.say("没有在台面上背线面朝上放稳。先恢复主板面朝上，再搬起来重试。")
		return
	_wrong_landing_seconds = 0.0
	_settled_seconds += delta
	if _settled_seconds < SETTLE_SECONDS:
		return
	active = false
	completed = true
	_game.precision.say("机箱微练习完成：已手动翻至背线面朝上，并在工作台上放稳。")


func update_order(order: Dictionary) -> void:
	if not active:
		return
	var grabbed: bool = _game.physics_world.chassis_grabbed
	var inverted := _board_face_y() <= -FACE_LEVEL_Y
	order.steps = ["搬起空机箱", "背线面朝上", "放稳在工作台"]
	order.done = [saw_pickup, saw_flip and inverted, false]
	order.target = _body().global_position
	order.focus_dist = 0.88
	order.panel_action = false
	order.erase("manual_page")
	if _released_inverted:
		order.current = 2
		order.title = "微练习 · 等机箱放稳"
		order.detail = "松手后等机箱落在工作台上，背线面仍朝上。"
	elif grabbed and saw_pickup and inverted:
		order.current = 2
		order.title = "微练习 · 低位放下"
		order.detail = "背线面已朝上。松开 R，用 Ctrl + 滚轮降低，再按 X 放下。"
	elif grabbed and saw_pickup:
		order.current = 1
		order.title = "微练习 · 翻至背线面"
		order.detail = "Ctrl + 滚轮向上抬高，按住 R 上下移动鼠标，直到背线面朝上。"
	elif grabbed or not _at_board_side_start():
		order.current = 0
		order.title = "微练习 · 恢复起始姿态"
		order.detail = "先将主板面朝上在台上放稳，再搬起重试。"
	else:
		order.current = 0
		order.title = "微练习 · 搬起空机箱"
		order.detail = "按 C 或 Ctrl + 左键搬起。H 定位；F5 可打开练习退出按钮。"
