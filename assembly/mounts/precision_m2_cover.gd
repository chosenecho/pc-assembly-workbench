extends Node3D

const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const Collision := preload("res://assembly/precision_collision.gd")

const THREAD_PITCH := 0.0006
const SCREW_TRAVEL := 3.0 * THREAD_PITCH
const TRAY_CENTER := Vector3(-0.460, 0.879, -0.265)
const FILM_LENGTH := 0.068
const FILM_Y := -0.00345
const TAB_START := Vector3(-0.038, FILM_Y - 0.0005, 0)
const HOLE_TOLERANCE := 0.0026

enum Location { FACTORY, TRAY, REFITTED }
enum Blocker { NONE, PARK_COVER, LOOSEN_SCREWS, PEEL_FILM, LOCK_SSD }

const SCREW_ACTION_DEPTH := 0.00001

var cover: Node3D
var screws: Array[Fasteners.Fastener] = []
var liner_tab: MeshInstance3D
var liner_peeled := false
var _session: Node3D
var _game: Node3D
var _source: Node3D
var _installed: Node3D
var _tray: Node3D
var _label: Label3D
var _holes: Node3D
var _liner: MeshInstance3D
var _flap: MeshInstance3D
var _carry_volumes: Array[Collision.Volume] = []
var _tray_reversed := false
var _location := Location.FACTORY
var _grip_hand := -1
var _offset := Transform3D.IDENTITY
var _lifted := false
var _entered := false
var _peel_hand := -1
var _peel_start := Vector3.ZERO
var _tab_lifted := false


func setup(session: Node3D, game: Node3D) -> void:
	_session = session
	_game = game
	_source = game.source_nodes[&"board"].model.get_node("PrimaryM2Shield")
	_installed = game.slot_nodes[&"board"].model.get_node("PrimaryM2Shield")
	cover = Node3D.new()
	cover.name = "M2CaptiveCover"
	add_child(cover)
	var shell := _source.duplicate() as MeshInstance3D
	cover.add_child(shell)
	shell.transform = Transform3D.IDENTITY
	shell.show()
	_source.hide()
	_installed.hide()
	_holes = Node3D.new()
	_holes.name = "M2CoverMountingHoles"
	add_child(_holes)
	for screw_name in ["CoverScrew1", "CoverScrew2"]:
		_build_screw(shell.get_node(screw_name), cover)
	var pad: MeshInstance3D = game.add_box(cover, Vector3(0, -0.00285, 0), Vector3(FILM_LENGTH, 0.001, 0.018), Color("9aafb5"))
	# Keep the chamfered ends clear of nearby clips and model the pad separately.
	_carry_volumes.append(Collision.Volume.new(shell.mesh.create_convex_shape(), shell.transform, shell.get_aabb().size.length() * 0.5))
	_carry_volumes.append(session.collision.box(pad.transform * pad.get_aabb()))
	_liner = game.add_box(cover, Vector3(0, FILM_Y, 0), Vector3(FILM_LENGTH, 0.0002, 0.0185), Color("53b9dd"))
	_flap = game.add_box(cover, TAB_START, Vector3(0.010, 0.0002, 0.0185), Color("53b9dd"))
	liner_tab = game.add_box(cover, TAB_START, Vector3(0.009, 0.0006, 0.010), Color("ffc878"))
	_build_tray()
	session.collision.register_model(_tray)
	session.collision.register_model(_holes)
	reset()


func _build_screw(head: Node3D, holder: Node3D) -> void:
	var screw := Fasteners.Fastener.new()
	screw.part = &"m2_cover"
	screw.index = screws.size()
	screw.anchor = cover
	screw.axis = Vector3.UP
	screw.pitch = THREAD_PITCH
	screw.travel = SCREW_TRAVEL
	head.reparent(holder, true)
	screw.point = head.position
	screw.head = head
	screws.append(screw)
	var point := Vector3(screw.point.x, -0.0038, screw.point.z)
	_game.board_disc(_holes, point, 0.0026, 0.003, Color("979181"), 0.45)
	_game.board_disc(_holes, point + Vector3.UP * 0.00152, 0.00125, 0.00012, Color("282a2f"))


func _build_tray() -> void:
	_tray = Node3D.new()
	_tray.name = "M2CoverCradle"
	add_child(_tray)
	_tray.global_transform = _game.global_transform * Transform3D(Basis.IDENTITY, TRAY_CENTER)
	_game.add_box(_tray, Vector3.ZERO, Vector3(0.116, 0.004, 0.055), Color("334950"))
	for x: float in [-0.037, 0.037]:
		_game.add_box(_tray, Vector3(x, 0.004, -0.004), Vector3(0.005, 0.004, 0.025), Color("52666b"))
	_label = Label3D.new()
	_tray.add_child(_label)
	_label.position = Vector3(0, 0.0024, 0.018)
	_label.rotation.x = -PI / 2.0
	_label.font_size = 28
	_label.pixel_size = 0.00020
	_label.outline_size = 3


func _original() -> Node3D:
	return _installed if _game.installed.has(&"board") else _source


func seat_pose() -> Transform3D:
	return _original().global_transform


func tray_pose() -> Transform3D:
	var orientation := Basis(Vector3.RIGHT, PI)
	if _tray_reversed:
		orientation *= Basis(Vector3.UP, PI)
	return _tray.global_transform * Transform3D(orientation, Vector3(0, 0.009, -0.004))


func removed() -> bool:
	return _location == Location.TRAY and _grip_hand < 0


func replaced() -> bool:
	return _location == Location.REFITTED and _grip_hand < 0 and screws.all(func(s: Fasteners.Fastener) -> bool: return s.complete())


func occupied(index: int) -> bool:
	return index >= 0 and (index == _grip_hand or index == _peel_hand)


func is_held(hand := -1) -> bool:
	return _grip_hand >= 0 and (hand < 0 or hand == _grip_hand)


## A cover picked up from its mounting holes must clear them vertically first.
func needs_lift() -> bool:
	return is_held() and not _lifted


func hand_pose_for(cover_pose: Transform3D) -> Transform3D:
	return cover_pose * _offset.affine_inverse()


## Include blocked targets the player can still point at. Refit can be attempted
## from the tray, with the actual release checked again against the hand pose.
func cover_targets() -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	if is_held():
		targets.append(_target(&"park_m2_cover", tray_pose()))
		if _location == Location.TRAY:
			targets.append(_target(&"refit_m2_cover", seat_pose(), _refit_blocker()))
		return targets
	if liner_tab.visible:
		var tab_pose := Transform3D(tray_pose().basis, liner_tab.global_position)
		var blocker := Blocker.NONE
		if not removed():
			blocker = Blocker.PARK_COVER if _screws_released() else Blocker.LOOSEN_SCREWS
		targets.append(_target(&"peel_m2_film", tab_pose, blocker))
	if _location == Location.TRAY:
		targets.append(_target(&"pick_m2_cover_from_tray", cover.global_transform))
	elif screws.all(func(s: Fasteners.Fastener) -> bool: return s.depth <= SCREW_ACTION_DEPTH):
		var blocker := Blocker.NONE if _screws_released() else Blocker.LOOSEN_SCREWS
		targets.append(_target(&"lift_m2_cover", cover.global_transform, blocker))
	return targets


func can_drive() -> bool:
	return _location != Location.TRAY and not is_held() and not _game.powered and _game.board_accepts_components() and _session.part_id != &"board"


func has_factory_screws_on_board() -> bool:
	return _location == Location.FACTORY and can_drive()


func screw_targets() -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	if can_drive():
		for index in screws.size():
			targets.append(screw_target(index))
	return targets


func screw_target(index: int) -> Dictionary:
	var screw := screws[index]
	var factory := _location == Location.FACTORY
	var tight := screw.complete()
	return {
		"index": index,
		"pos": screw.contact_point(),
		"normal": screw.outward(),
		"ratio": screw.depth / maxf(0.0001, screw.travel),
		"loosen_by_default": factory or tight,
		"needs_turn": screw.depth > SCREW_ACTION_DEPTH if factory else not tight,
		"loose": screw.depth == 0.0,
		"tight": tight,
	}


func _target(action: StringName, pose: Transform3D, blocker := Blocker.NONE) -> Dictionary:
	return {"action": action, "pose": pose, "available": blocker == Blocker.NONE, "blocker": blocker}


func _refit_blocker() -> Blocker:
	if _game.manual_training.active and not liner_peeled:
		return Blocker.PEEL_FILM
	if not _game.ssd_fastened or not _game.installed.has(&"ssd"):
		return Blocker.LOCK_SSD
	return Blocker.NONE


func _screws_released() -> bool:
	return screws.all(func(s: Fasteners.Fastener) -> bool: return s.depth == 0.0)


func reset() -> void:
	_location = Location.FACTORY
	_tray_reversed = false
	liner_peeled = false
	for screw in screws:
		screw.depth = screw.travel
	clear_contacts()


func clear_contacts() -> void:
	_grip_hand = -1
	_peel_hand = -1
	_lifted = false
	_entered = false
	_tab_lifted = false
	_set_film(0.0, 0.0)
	_sync()


func _sync() -> void:
	_holes.visible = _location == Location.TRAY or _lifted
	var original := _original()
	var board := original.get_parent() as Node3D
	if _holes.get_parent() != board:
		_holes.reparent(board, false)
	_holes.transform = original.transform
	var on_board := _location != Location.TRAY and _grip_hand < 0
	var parent: Node3D = board if on_board else self
	if cover.get_parent() != parent:
		cover.reparent(parent, true)
	if on_board:
		cover.transform = _holes.transform
	elif _grip_hand < 0:
		cover.global_transform = tray_pose()
	for screw in screws:
		screw.update_head()
	_label.visible = not _game.is_assessment_active()
	_label.text = "M.2_1 · 翻面停放"
	if _location == Location.TRAY:
		_label.text = "对孔装回" if liner_peeled else ("← 捏起金色膜舌" if _tray_reversed else "捏起金色膜舌 →")


func tick() -> void:
	if not _game.board_accepts_components() or _game.powered or _session.part_id == &"board":
		clear_contacts()
		return
	_sync()
	for index in 2:
		var hand: Dictionary = _session.hands[index]
		if hand.frozen:
			continue
		if not hand.active:
			if occupied(index):
				clear_contacts()
		elif index == _grip_hand:
			_update_hold(index, hand)
		elif index == _peel_hand:
			_update_peel(index, hand)
		elif not _session.hand_busy(index) and not _session.tools.occupied(index):
			_begin(index, hand)
	_sync()


func _begin(index: int, hand: Dictionary) -> void:
	if _grip_hand >= 0 or _peel_hand >= 0:
		return
	var pose: Transform3D = hand.pose
	if removed() and not liner_peeled and hand.just_pinch and pose.origin.distance_to(liner_tab.global_position) <= 0.009:
		_peel_hand = index
		_peel_start = cover.to_local(pose.origin)
		_tab_lifted = false
		_report(index, "先提起膜舌，再沿导热垫长边揭到另一端。", 0.12)
		return
	if not hand.just_grip:
		return
	var p := cover.to_local(pose.origin)
	if p.distance_to(Vector3(clampf(p.x, -0.037, 0.037), 0, 0)) > 0.015:
		return
	if _location != Location.TRAY and not _screws_released():
		_report(index, "先将电动螺丝刀对准两颗螺钉，分别反转至停机。", 0.0)
		return
	_grip_hand = index
	_offset = pose.affine_inverse() * cover.global_transform
	_lifted = _location == Location.TRAY
	_entered = false
	_report(index, "从孔位竖直提起，再翻面放到 M.2_1 托位。" if not _lifted else "导热垫朝下，两端对孔后放平。", 0.15)


func _update_hold(index: int, hand: Dictionary) -> void:
	var wanted: Transform3D = hand.pose * _offset
	var seat := seat_pose()
	var inverse := seat.affine_inverse()
	var local := inverse * wanted
	if not _lifted and not _clears_mount(local):
		wanted = seat.translated_local(Vector3.UP * clampf(local.origin.y, 0.0, 0.011))
	var receivers: Array[Node3D] = []
	# Once both holes are aligned, allow the cover to rest on their guide collars.
	if _entered and _aligned_holes(local) and local.origin.y >= -0.002 and local.origin.y <= 0.022:
		receivers.append(_holes)
	cover.global_transform = _session.collision.move_volume(cover, wanted, _carry_volumes, receivers)
	var accepted := cover.global_transform
	local = inverse * accepted
	if not _lifted:
		_lifted = _clears_mount(local)
	var aligned := _aligned_holes(local)
	if not aligned or local.origin.y < -0.002 or local.origin.y > 0.022:
		_entered = false
	elif local.origin.y >= 0.004:
		_entered = true
	if hand.grip:
		return
	var tray_gap := tray_pose().affine_inverse() * accepted
	var rests_on_cradle := tray_gap.basis.y.y > 0.952 and absf(tray_gap.basis.x.x) > 0.952
	var refit_blocker := _refit_blocker()
	if _lifted and tray_gap.origin.length() < 0.013 and rests_on_cradle:
		if tray_gap.basis.x.x < 0:
			_tray_reversed = not _tray_reversed
		_location = Location.TRAY
		_report(index, "散热盖已停放。" if liner_peeled else "散热盖已停放。捏住金色膜舌，沿蓝膜长边揭除。", 0.2)
	elif _location == Location.TRAY and refit_blocker == Blocker.NONE and _entered and aligned and absf(local.origin.y) <= 0.002:
		_location = Location.REFITTED
		_report(index, "盖板两端已入孔。对准两颗螺钉，分别正转至停机。", 0.24)
	else:
		var hint := "翻面放进 M.2_1 托位，导热垫朝上。"
		if _location == Location.TRAY:
			hint = "先揭下导热垫离型膜。" if refit_blocker == Blocker.PEEL_FILM else "先锁住固态硬盘，再从孔位正上方放平盖板。"
		_report(index, hint, 0.0)
	_grip_hand = -1
	_lifted = false
	_entered = false


func _clears_mount(local: Transform3D) -> bool:
	return local.origin.y >= 0.012 and Vector2(local.origin.x, local.origin.z).length() <= 0.007 and local.basis.y.y > 0.985


func _aligned_holes(local: Transform3D) -> bool:
	if local.basis.y.y < 0.995:
		return false
	for screw in screws:
		var error := local * screw.point - screw.point
		if Vector2(error.x, error.z).length() > HOLE_TOLERANCE or absf(error.y - local.origin.y) > 0.0015:
			return false
	return true


func _update_peel(index: int, hand: Dictionary) -> void:
	if not hand.pinch:
		_peel_hand = -1
		_set_film(0.0, 0.0)
		return
	var motion := cover.to_local(hand.pose.origin) - _peel_start
	var lift := -motion.y
	if not _tab_lifted:
		_tab_lifted = lift >= 0.003 and absf(motion.x) <= 0.012 and absf(motion.z) <= 0.010
	if not _tab_lifted or lift < 0.001 or lift > 0.050 or absf(motion.z) > 0.018:
		return
	var distance := clampf(motion.x, 0.0, FILM_LENGTH)
	_set_film(distance, lift)
	if distance >= FILM_LENGTH - 0.001:
		liner_peeled = true
		_peel_hand = -1
		_set_film(0.0, 0.0)
		_report(index, "蓝色离型膜已揭下。硬盘锁好后，握盖翻面装回。", 0.20)


func _set_film(distance: float, lift: float) -> void:
	_liner.visible = not liner_peeled
	liner_tab.visible = not liner_peeled
	_liner.scale.x = maxf(0.001, 1.0 - distance / FILM_LENGTH)
	_liner.position.x = distance * 0.5
	liner_tab.position = TAB_START + Vector3(distance, -lift, 0)
	_flap.visible = not liner_peeled and lift > 0.0
	if _flap.visible:
		var edge := Vector3(distance - FILM_LENGTH * 0.5, FILM_Y, 0)
		var span := liner_tab.position - edge
		_flap.position = edge + span * 0.5
		_flap.rotation.z = atan2(span.y, span.x)
		_flap.scale.x = span.length() / 0.010


func drive_target(tip: Vector3, outward: Vector3) -> Fasteners.Fastener:
	if not can_drive():
		return null
	for screw in screws:
		if _session.tools._touches(screw, tip, outward):
			return screw
	return null


func report_drive(index: int, target: Fasteners.Fastener) -> void:
	if target.depth == 0.0:
		_report(index, "M.2 盖螺钉 %d 已旋松，螺钉留在盖上。" % (target.index + 1), 0.28)
	elif target.complete():
		_report(index, "M.2 散热盖已固定。" if replaced() else "M.2 盖螺钉 %d 已拧紧。" % (target.index + 1), 0.32)


func _report(index: int, message: String, strength: float) -> void:
	_session.say(message)
	if strength > 0.0:
		_session.feedback.emit(index, strength)
