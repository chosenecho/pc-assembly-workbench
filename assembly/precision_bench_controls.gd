extends Node3D

## Noctua NT-H1 AM5 guide: one 3–4 mm central dot and four ~2 mm dots near the corners.
## Offsets on the simulated 7700X lid are training targets, in metres.
const PASTE_SITES: Array[Vector3] = [Vector3.ZERO, Vector3(-0.010, 0, -0.010), Vector3(-0.010, 0, 0.010), Vector3(0.010, 0, -0.010), Vector3(0.010, 0, 0.010)]
const PASTE_HOME := Vector3(-0.595, 0.892, -0.265)
# Reach the exposed top of the NF-A15 frame between the fin towers.
const FAN_GRIP := Vector3(0.0, 0.073, 0.0)
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")

var session: Node3D
var game: Node3D
var cooler_mount: Node3D
var paste_tool: Node3D
var _paste_volumes: Array = []
var paste_dots: Array[Node3D] = []
var filled_sites := {}
var paste_applied: bool:
	get: return filled_sites.size() == PASTE_SITES.size()
var gpu_release_held := false
var gpu_clip: Node3D
var m2_cover: Node3D
var shield_parked: bool:
	get: return m2_cover != null and m2_cover.removed()
var shield_replaced: bool:
	get: return m2_cover != null and m2_cover.replaced()
var clips := {}
var covers: Array[Node3D] = []
var hand_contact: Array[Dictionary] = [{}, {}]


func setup(interaction: Node3D, bench: Node3D) -> void:
	session = interaction
	game = bench
	cooler_mount = CoolerMount.new()
	add_child(cooler_mount)
	cooler_mount.setup(session, game)
	m2_cover = M2Cover.new()
	add_child(m2_cover)
	m2_cover.setup(session, game)
	paste_tool = Node3D.new()
	paste_tool.name = "ThermalPasteSyringe"
	add_child(paste_tool)
	var barrel := game.board_disc(paste_tool, Vector3(0, 0, -0.004), 0.0055, 0.055, Color("d9e6e9")) as MeshInstance3D
	barrel.rotation.x = PI / 2
	var nozzle := game.board_disc(paste_tool, Vector3(0, 0, -0.036), 0.002, 0.015, Color("65747b")) as MeshInstance3D
	nozzle.rotation.x = PI / 2
	var plunger := game.board_disc(paste_tool, Vector3(0, 0, 0.024), 0.008, 0.003, Color("39576a")) as MeshInstance3D
	plunger.rotation.x = PI / 2
	for segment: MeshInstance3D in [barrel, nozzle, plunger]:
		var shape: CylinderMesh = segment.mesh
		_paste_volumes.append(session.collision.cylinder(segment.position.z, shape.height, shape.top_radius))
	for i in PASTE_SITES.size():
		var r := 0.0018 if i == 0 else 0.001
		paste_dots.append(game.board_disc(self, Vector3.ZERO, r, 0.0007, Color("889198")))
	var source_board: Node3D = game.source_nodes[&"board"].model
	var case_board: Node3D = game.slot_nodes[&"board"].model
	gpu_clip = case_board.get_node("PCIe1Latch")
	for board: Node3D in [source_board, case_board]:
		covers.append(board.get_node("AM5LoadPlate"))
		for id: StringName in [&"ram_a", &"ram_b"]:
			var slot := "DimmA2" if id == &"ram_a" else "DimmB2"
			var pair: Array[Node3D] = []
			for end_index in 2:
				var clip := board.get_node(slot + ("North" if end_index == 0 else "South")) as Node3D
				clip.set_meta(&"side", -1.0 if end_index == 0 else 1.0)
				clip.set_meta(&"end_index", end_index)
				pair.append(clip)
			if not clips.has(id):
				clips[id] = []
			clips[id].append(pair)
	reset()


func reset() -> void:
	cooler_mount.reset()
	clear_contacts()
	filled_sites.clear()
	for dot in paste_dots:
		dot.hide()
	m2_cover.reset()
	for id in clips:
		for pair: Array in clips[id]:
			for clip: Node3D in pair:
				clip.rotation.x = 0.0
	for cover in covers:
		cover.rotation.x = 0.0
	gpu_clip.visible = game.installed.has(&"board")
	gpu_clip.rotation.z = 0.0


func clear_contacts() -> void:
	cooler_mount.clear_contacts()
	m2_cover.clear_contacts()
	for index in 2:
		finish(index)
	park_paste_tool()
	gpu_release_held = false


func occupied(index: int) -> bool:
	return not hand_contact[index].is_empty() or cooler_mount.occupied(index) or m2_cover.occupied(index)


func park_paste_tool() -> void:
	paste_tool.global_transform = Transform3D(Basis(Vector3.UP, PI / 2.0), PASTE_HOME)


func installed_position(id: StringName) -> Vector3:
	return (game.slot_nodes[id].model as Node3D).global_position


func gpu_latch_position() -> Vector3:
	return gpu_clip.to_global(Vector3(0.003, 0.0007, 0))


func _set_gpu_clip(opened: bool) -> void:
	var angle := -0.62 if opened else 0.0
	if is_equal_approx(gpu_clip.rotation.z, angle):
		return
	gpu_clip.rotation.z = angle
	game.feedback.click_clip(gpu_latch_position(), opened, true)


func ssd_lock_grip() -> Vector3:
	return game.ssd_lock_model.to_global(Vector3(0.0014, 0.0051, 0))


func clip_tip_position(id: StringName, board_idx: int, end_index: int) -> Vector3:
	var clip: Node3D = clips[id][board_idx][end_index]
	return clip.to_global(Vector3(0.0, 0.0055, 0.0))


func _sync_dimm_clips() -> void:
	for id: StringName in clips:
		for pair: Array in clips[id]:
			for end_index in pair.size():
				var clip: Node3D = pair[end_index]
				var side: float = float(clip.get_meta(&"side"))
				clip.rotation.x = side * 0.62 if session.ram_clip_open(id, end_index) else 0.0


func part_installed(id: StringName) -> void:
	if id in [&"ram_a", &"ram_b"]:
		_sync_dimm_clips()
	elif id == &"gpu":
		_set_gpu_clip(false)
	if id == &"cooler":
		for dot in paste_dots:
			dot.hide()


func tick() -> void:
	cooler_mount.tick()
	m2_cover.tick()
	var board_in_case: bool = game.installed.has(&"board")
	gpu_clip.visible = board_in_case
	_sync_dimm_clips()
	var board_ready: bool = game.board_accepts_components()
	var physical_index := 1 if board_in_case else 0
	for cover in covers:
		cover.rotation.x = -1.80 if game.cpu_latch_open else 0.0
	var cpu_visual: Node3D = game.slot_nodes[&"cpu"].model
	for i: int in filled_sites:
		paste_dots[i].global_position = cpu_visual.to_global(PASTE_SITES[i] + Vector3.UP * 0.0038)
		paste_dots[i].visible = game.installed.has(&"cpu") and not game.installed.has(&"cooler")
	gpu_release_held = false
	for index in 2:
		var hand: Dictionary = session.hands[index]
		if hand.frozen:
			continue
		if not hand.active:
			finish(index)
			continue
		if not hand_contact[index].is_empty():
			update_contact(index, hand)
		elif not session.hand_busy(index) and not session.tools.occupied(index):
			begin_contact(index, hand, board_ready, physical_index)
	_set_gpu_clip(session.pcie_clip_open or gpu_release_held)


func begin_contact(index: int, hand: Dictionary, board_ready: bool, board_index: int) -> void:
	var at: Vector3 = hand.pose.origin
	var power: Vector3 = game.power_light.global_position + Vector3.RIGHT * 0.001
	if hand.just_press and at.distance_to(power) <= 0.012:
		begin(index, &"power", at)
		return
	if game.powered:
		return
	if hand.just_grip and game.installed.has(&"cooler") and not cooler_fan_held() and session.part_id != &"cooler" and at.distance_to(cooler_fan_grip_position(game.cooler_fan_removed)) <= 0.021:
		var issue: String = game.cooler_fan_change_issue(not game.cooler_fan_removed)
		if issue.is_empty():
			var offset: Transform3D = hand.pose.affine_inverse() * game.cooler_center_fan.global_transform
			begin(index, &"cooler_fan", at, {"offset": offset})
			session.feedback.emit(index, 0.15)
			session.say("翻正风扇，对准双塔中央竖直放回。" if game.cooler_fan_removed else "握住风扇向上提离双塔，再平放到暂存位。")
		else:
			session.say(issue)
		return
	if hand.just_grip and at.distance_to(paste_tool.global_position) < 0.020 and not paste_in_hand():
		begin(index, &"paste", at)
		return
	if game.installed.has(&"gpu") and hand.just_press and at.distance_to(gpu_latch_position()) <= 0.015 and session.tools.mount_clear(&"gpu"):
		begin(index, &"gpu_clip", at)
		return
	if game.installed.has(&"board") and not game.installed.has(&"gpu") and (hand.just_press or hand.just_pinch) and at.distance_to(gpu_latch_position()) <= 0.015:
		begin(index, &"pcie_close" if session.pcie_clip_open else &"pcie_open", at)
		return
	if not board_ready:
		return
	if hand.just_pinch and not game.installed.has(&"cooler") and at.distance_to(lever_tip()) < 0.014:
		begin(index, &"am5", at)
		return
	if hand.just_pinch or hand.just_press:
		for id: StringName in clips:
			if not session.dimm.clip_issue(id).is_empty():
				continue
			var pair: Array = clips[id][board_index]
			for end_index in pair.size():
				var clip: Node3D = pair[end_index]
				var tip_pos := clip.to_global(Vector3(0.0, 0.0055, 0.0))
				if at.distance_to(tip_pos) < 0.012:
					begin(index, &"dimm", at, {"id": id, "clip": clip, "end_index": end_index, "side": float(clip.get_meta(&"side")), "closing": session.ram_clip_open(id, end_index)})
					return
	if game.installed.has(&"ssd") and not game.ssd_fastened and hand.just_pinch and at.distance_to(ssd_lock_grip()) < 0.013:
		begin(index, &"m2_lock", at, {"radial": at - game.ssd_lock.global_position})


func cooler_fan_held() -> bool:
	return hand_contact[0].get("kind") == &"cooler_fan" or hand_contact[1].get("kind") == &"cooler_fan"


func cooler_fan_pose(removed: bool) -> Transform3D:
	return game.cooler_fan_park_pose() if removed else game.slot_nodes[&"cooler"].model.global_transform


func cooler_fan_grip_position(removed: bool) -> Vector3:
	return cooler_fan_pose(removed) * FAN_GRIP


func _move_cooler_fan(index: int, hand: Dictionary, state: Dictionary) -> void:
	var target_removed := not bool(game.cooler_fan_removed)
	var issue: String = game.cooler_fan_change_issue(target_removed)
	if not issue.is_empty():
		finish(index)
		session.say(issue)
		return
	var fan: Node3D = game.cooler_center_fan
	var seat := cooler_fan_pose(false)
	var wanted: Transform3D = hand.pose * state.offset
	# The narrow gap guides the frame vertically until it clears both towers.
	var local := seat.affine_inverse() * wanted
	var current := seat.affine_inverse() * fan.global_transform
	var aligned_to_channel := Vector2(current.origin.x, current.origin.z).length() <= 0.004 and current.basis.get_rotation_quaternion().get_angle() < deg_to_rad(6.0)
	var receivers: Array[Node3D] = []
	if aligned_to_channel and current.origin.y <= 0.15:
		wanted = seat.translated_local(Vector3.UP * maxf(local.origin.y, 0.0))
		# The convex frame envelope includes the clip ears that straddle the fins.
		# Only the seated cooler receives them on this axial, rotation-locked path.
		receivers.append(game.slot_nodes[&"cooler"].model)
	fan.global_transform = session.collision.move_mesh(fan, wanted, receivers)
	if hand.grip:
		return
	var target := cooler_fan_pose(target_removed)
	var aligned := fan.global_position.distance_to(target.origin) <= 0.012 and fan.global_basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion()) < deg_to_rad(12.0)
	finish(index)
	if aligned and game.set_cooler_fan_removed(target_removed):
		session.feedback.emit(index, 0.3)
	else:
		session.say("把风扇平放到暂存位再松手。" if target_removed else "把边框对准双塔中央，竖直放到底再松手。")


func board_ready_for_paste() -> bool:
	return game.board_accepts_components() and game.installed.has(&"cpu") and not game.cpu_latch_open and not game.installed.has(&"cooler")


func lever_tip() -> Vector3:
	return (game.latch_model as Node3D).to_global(Vector3(0.019, 0.002, -0.046))


func begin(index: int, kind: StringName, at: Vector3, extras := {}) -> void:
	hand_contact[index] = {"kind": kind, "start": at}
	hand_contact[index].merge(extras)


func update_contact(index: int, hand: Dictionary) -> void:
	var state := hand_contact[index]
	var at: Vector3 = hand.pose.origin
	var origin: Vector3 = state.start
	var motion := at - origin
	match state.kind:
		&"cooler_fan":
			_move_cooler_fan(index, hand, state)
		&"power":
			if hand.press and motion.x <= -0.0018 and Vector2(motion.y, motion.z).length() < 0.006 and not state.get("fired", false):
				state.fired = true
				game.feedback.press_power(game.power_light)
				game.power_on()
				session.feedback.emit(index, 0.22)
			elif not hand.press:
				finish(index)
		&"dimm":
			var issue: String = session.dimm.clip_issue(state.id)
			if not issue.is_empty():
				finish(index)
				session.say(issue)
				return
			motion = (state.clip as Node3D).global_basis.inverse() * motion
			var side: float = float(state.side)
			var closing: bool = bool(state.get("closing", false))
			if not hand.press and not hand.pinch:
				finish(index)
			elif not closing and motion.z * side > 0.005 and absf(motion.x) < 0.009:
				session.set_ram_clip_open(state.id, int(state.end_index), true)
				_sync_dimm_clips()
				var socket_name: String = game.parts[state.id].socket
				var action := "可沿插槽轴拔出内存。" if game.installed.has(state.id) else "可以插入内存。"
				var msg := "%s 两侧卡扣均已打开，%s" % [socket_name, action] if session.ram_both_clips_open(state.id) else "%s 一侧卡扣已打开，请再掰开另一侧卡扣。" % socket_name
				complete(index, msg, 0.24)
			elif closing and motion.z * side < -0.005 and absf(motion.x) < 0.009:
				session.set_ram_clip_open(state.id, int(state.end_index), false)
				_sync_dimm_clips()
				var socket_name: String = game.parts[state.id].socket
				var end_name := "上端" if int(state.end_index) == 0 else "下端"
				complete(index, "%s %s卡扣已扣回。" % [socket_name, end_name], 0.24)
		&"pcie_open":
			if not hand.press and not hand.pinch:
				finish(index)
			elif motion.y <= -0.003 or motion.x >= 0.004:
				session.pcie_clip_open = true
				_set_gpu_clip(true)
				complete(index, "PCI_E1 显卡插槽卡扣已按下打开，可以插入显卡。", 0.24)
		&"pcie_close":
			if not hand.press and not hand.pinch:
				finish(index)
			elif motion.y >= 0.003 or motion.x <= -0.004:
				session.pcie_clip_open = false
				_set_gpu_clip(false)
				complete(index, "PCI_E1 显卡插槽卡扣已扣回。", 0.24)
		&"am5":
			motion = (game.latch_target as Node3D).global_basis.inverse() * motion
			if not hand.pinch:
				finish(index)
			elif not game.cpu_latch_open:
				if motion.x >= 0.003:
					state.unhooked = true
				if state.get("unhooked", false) and motion.y >= 0.014 and absf(motion.z) < 0.022:
					game.set_precision_latch(true)
					game.feedback.click_clip(lever_tip(), true, true)
					complete(index, "AM5 压杆已脱钩并抬起。捏住处理器两侧，按三角标放入。", 0.24)
				else:
					session.say("捏住压杆末端，先向插座外侧拨出挂钩，再抬起。")
			elif motion.y <= -0.013 and motion.x <= 0.002 and absf(motion.z) < 0.022:
				if game.installed.has(&"cpu"):
					game.set_precision_latch(false)
					game.feedback.click_clip(lever_tip(), false, true)
					complete(index, "压杆已压下并扣回挂钩。", 0.43)
				else:
					finish(index)
		&"paste":
			if not hand.grip:
				finish(index)
				return
			paste_tool.global_transform = session.collision.move_volume(paste_tool, hand.pose, _paste_volumes)
			var tip := paste_tool.to_global(Vector3(0, 0, -0.044))
			if hand.just_press and board_ready_for_paste():
				var cpu: Node3D = game.slot_nodes[&"cpu"].model
				var local := cpu.to_local(tip) - Vector3.UP * 0.004
				if (-paste_tool.global_basis.z).dot(-cpu.global_basis.y) > 0.92:
					for i in PASTE_SITES.size():
						if not filled_sites.has(i) and local.distance_to(PASTE_SITES[i]) <= 0.0032:
							filled_sites[i] = true
							session.feedback.emit(index, 0.18)
							break
				session.say("五个膏点已完成，可安装散热器。" if paste_applied else "NT-H1 · 中央一大点、四角各一小点（%d/5），松开再按压活塞。" % filled_sites.size())
		&"gpu_clip":
			if not hand.press or at.distance_to(gpu_latch_position()) > 0.020:
				finish(index)
			elif motion.y < -0.003:
				gpu_release_held = true
				_set_gpu_clip(true)
		&"m2_lock":
			if not hand.pinch:
				finish(index)
				return
			var tail := (game.slot_nodes[&"ssd"].model as Node3D).to_global(Vector3(0.035, 0.002, 0))
			if not session.other_hand_supports(index, tail, 0.013):
				session.say("用另一只手压住固态盘尾端，再旋转锁扣。")
				return
			var axis: Vector3 = game.ssd_lock.global_basis.y.normalized()
			var radial: Vector3 = (at - game.ssd_lock.global_position).slide(axis)
			var start: Vector3 = (state.radial as Vector3).slide(axis)
			# The raised thumb fin spans only 3 mm around the pivot.
			if start.length() >= 0.001 and radial.length() >= 0.001 and radial.length() <= 0.016:
				var turn := -start.signed_angle_to(radial, axis)
				game.ssd_lock_model.rotation.y = maxf(0.0, PI * 0.5 - turn)
				if turn >= 1.22:
					game.fasten_ssd()
					game.feedback.click_clip(game.ssd_lock.global_position, false, false)
					complete(index, "M.2 锁扣已闭合。复位散热盖。", 0.32)


func paste_visual_hand(input: Dictionary) -> Dictionary:
	var hand := input.duplicate()
	hand.grip_style = &"paste_syringe"
	hand.pose = paste_tool.global_transform
	return hand


func paste_in_hand() -> bool:
	return hand_contact[0].get("kind") == &"paste" or hand_contact[1].get("kind") == &"paste"


func finish(index: int) -> void:
	var kind: StringName = hand_contact[index].get("kind", &"")
	hand_contact[index] = {}
	if kind == &"cooler_fan":
		game.cooler_center_fan.global_transform = cooler_fan_pose(game.cooler_fan_removed)
	if kind == &"paste":
		park_paste_tool()
	if kind == &"m2_lock" and not game.ssd_fastened:
		game.ssd_lock_model.rotation.y = PI / 2


func complete(index: int, message: String, strength: float) -> void:
	finish(index)
	session.say(message)
	session.feedback.emit(index, strength)