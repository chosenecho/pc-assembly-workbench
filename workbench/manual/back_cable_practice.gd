extends RefCounted

signal passed
## Observe changes to live cable routes. Trial fit reads the same model used
## in delivery, but neither closes a panel nor enters assessment.

const Cables := preload("res://workbench/physical_cables_3d.gd")
const PCMachine := preload("res://core/pc_machine.gd")
const IDS: Array[StringName] = [&"board", &"gpu"]
const BULGE_ROUTES := {&"board": &"Grommet_Upper", &"gpu": &"Grommet_Lower"}
const BACK_LEVEL_Y := -0.9659258 # Within 15 degrees of the back-facing flat pose.
const BENCH_CENTER_TOLERANCE := 0.05
const PARKED_CENTER_TOLERANCE := 0.012
const MAX_REST_LINEAR_SPEED := 0.05
const MAX_REST_ANGULAR_SPEED := 0.18

var active := false
var completed := false
var saw_blocked := false
var _misrouted := {}
var _restored := {}
var _game: Node3D


func _init(game: Node3D) -> void:
	_game = game


func _cables() -> Cables:
	return _game.physical_cables


func _default_route(id: StringName) -> StringName:
	return Cables.MODULAR_CABLES[id].grommet


func _route(id: StringName) -> StringName:
	return _cables().routed_grommets.get(id, _default_route(id))


func _both_at_default() -> bool:
	return _route(&"board") == _default_route(&"board") and _route(&"gpu") == _default_route(&"gpu")


func _demo_routes_ready() -> bool:
	for id: StringName in IDS:
		if _route(id) != BULGE_ROUTES[id] or not _misrouted.has(id):
			return false
	return true


func _workbench_issue() -> String:
	if _game.powered or _game.manual_training.procedures.placed_target(52, &"ac_cord") != &"":
		return "请关闭整机并拔下交流电源线，再整理背线。"
	if not _game.precision.tools.secured(&"psu"):
		return "请先安装电源并拧紧它的固定螺丝。"
	var world: Node3D = _game.physics_world
	var body: RigidBody3D = world.chassis_body
	var back_side_up := body.global_basis.y.normalized().y <= BACK_LEVEL_Y
	if world.chassis_grabbed or world.chassis_quick_flip_active() or not back_side_up or _game.chassis_posture != PCMachine.ChassisPosture.FLAT_BACK:
		return "请把机箱背线面朝上平放，松手机箱后再来整理。"
	# The nominal parked body can be asleep just above the slab. Away from
	# that point, demand real workbench contact as well as the right height.
	var bench_center: Vector3 = world.chassis_home_tf.origin
	var parked := body.global_position.distance_to(bench_center) <= PARKED_CENTER_TOLERANCE
	if (not parked and not world.chassis_touches_workbench()
		or absf(body.global_position.y - bench_center.y) > BENCH_CENTER_TOLERANCE
		or body.linear_velocity.length() > MAX_REST_LINEAR_SPEED
		or body.angular_velocity.length() > MAX_REST_ANGULAR_SPEED):
		return "请先把机箱放回工作台并等它放稳。"
	if _game.delivery_panels.cable_panel.visible:
		return "请先打开背线侧板。"
	for id: StringName in IDS:
		if not _cables().is_psu_modular_plugged(id):
			return "请先扣紧主板 24 针线、显卡 12VHPWR 线的电源端。"
		if not is_instance_valid(_cables().modular_grommet_marker(id)):
			return "走线孔尚未就绪。"
	return ""


func start_issue() -> String:
	var issue: String = _game.desktop_practice_start_issue(self)
	if not issue.is_empty():
		return issue
	issue = _workbench_issue()
	if not issue.is_empty():
		return issue
	if not _both_at_default() or not _cables().check_back_panel_clearance().can_close:
		return "请先把 24 针线和 12VHPWR 线理回各自原孔，让背线能够合盖。"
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
	saw_blocked = false
	_misrouted.clear()
	_restored.clear()


func note_route_changed(id: StringName, grommet: StringName) -> void:
	if not active or id not in IDS:
		return
	if not saw_blocked and grommet == BULGE_ROUTES[id]:
		_misrouted[id] = true
	elif saw_blocked and grommet == _default_route(id):
		_restored[id] = true


func refresh() -> void:
	if not active and not completed:
		return
	if not _game.in_desktop_practice_context():
		cancel()
		return
	var issue := _workbench_issue()
	if not issue.is_empty():
		if active:
			_game.precision.say("背线微练习已退出。%s" % issue)
		cancel()
	elif completed and (not _both_at_default() or not _cables().check_back_panel_clearance().can_close):
		cancel()


func try_panel() -> bool:
	if not active:
		return false
	refresh()
	if not active:
		return false
	var issue: String = _game.desktop_practice_start_issue(self)
	if not issue.is_empty():
		_game.precision.say(issue)
		return false
	var clearance := _cables().check_back_panel_clearance()
	if not bool(clearance.can_close):
		if _demo_routes_ready():
			saw_blocked = true
		_game.precision.say(clearance.message)
		return false
	if not saw_blocked:
		_game.precision.say("当前间隙足够。先按提示改道两条线，试一次被鼓包挡住的情形。")
		return false
	if not _both_at_default() or not _restored.has_all(IDS):
		_game.precision.say("当前间隙已足够，但练习还要求两条线都回到各自原孔。")
		return false
	active = false
	completed = true
	_game.precision.say("背线微练习完成：估算厚度 %.1f mm，未超过 %.0f mm。侧板未实际安装。" % [clearance.bulge_mm, clearance.clearance_mm])
	passed.emit()
	return true


func focus_target(point: Vector3, distance: float) -> void:
	# From the rear-camera preset, the power-button hit halo can overlap a
	# grommet. Use an overhead angle relative to the chassis, even after yaw.
	var toward_view: Vector3 = -_game.physics_world.chassis_body.global_basis.z
	var yaw := atan2(toward_view.x, toward_view.z)
	_game.precision_desktop.orbit.set_free_pose(point, yaw, 1.0, distance, false)


func _point_cable(order: Dictionary, id: StringName) -> void:
	var marker := _cables().modular_grommet_marker(id)
	if is_instance_valid(marker):
		order.target = marker.global_position


func update_order(order: Dictionary) -> void:
	if not active:
		return
	order.steps = ["改道两条线", "观察侧板受阻", "理回并复查"]
	order.done = [_demo_routes_ready() or saw_blocked, saw_blocked, false]
	order.focus_dist = 0.37
	order.panel_action = false
	order.erase("manual_page")
	order.target = _game.chassis_node.global_position
	if not saw_blocked and _route(&"board") != BULGE_ROUTES[&"board"]:
		order.current = 0
		order.title = "微练习 · 改道 24 针线"
		order.detail = "H 定位，左键点 24 针线当前走线孔，循环到右上穿线孔。F5 可退出。"
		_point_cable(order, &"board")
	elif not saw_blocked and _route(&"gpu") != BULGE_ROUTES[&"gpu"]:
		order.current = 0
		order.title = "微练习 · 改道显卡线"
		order.detail = "H 定位，左键点 12VHPWR 线当前走线孔，切到下侧走线孔。"
		_point_cable(order, &"gpu")
	elif not saw_blocked:
		order.current = 1
		order.title = "微练习 · 检查鼓包"
		order.detail = "F5 → 试合侧板（间隙检查），看两条改道线是否顶住侧板。"
		order.panel_action = true
	elif not _both_at_default():
		order.current = 2
		order.title = "微练习 · 恢复走线路径"
		# If both occupy one spot, the desktop picks 24-pin first. Move it away
		# before asking the player to click the otherwise overlapping GPU hotspot.
		var same_hole := _route(&"board") == _route(&"gpu")
		var fix_gpu := not same_hole and _route(&"gpu") != _default_route(&"gpu")
		order.detail = "H 定位，先点显卡线当前孔，回到电源仓显卡走线孔。" if fix_gpu else "H 定位，点 24 针线当前孔，循环回 24-Pin 橡胶走线孔。"
		_point_cable(order, &"gpu" if fix_gpu else &"board")
	else:
		order.current = 2
		order.title = "微练习 · 再查间隙"
		order.detail = "两条线已回原孔。F5 → 试合侧板（间隙检查），不会实际装上侧板。"
		order.panel_action = true
