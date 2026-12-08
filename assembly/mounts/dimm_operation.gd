extends RefCounted
## DIMM rules and object motion. Desktop assistance and tracked hands share this
## mechanism; rendered palms never supply the desktop installation conditions.

signal key_rejected(id: StringName)

const Profiles := preload("res://assembly/precision_profiles.gd")
const IDS: Array[StringName] = [&"ram_a", &"ram_b"]
const LIFT := 0.067
const EXIT_MARGIN := 0.018
# Cross the board above neighboring modules, then lower along the selected socket's axis.
const TRANSFER_HEIGHT := 0.105
const MOUTH_GAP := 0.006

enum Phase { IDLE, LIFTING, CARRYING, TURNING, INSPECTING, OPENING, TRANSFERRING, ALIGNING, CONTACTING, INSERTING, REMOVING, RETURNING, RELEASING, BLOCKED }
enum Finish { PICKUP, INSTALL_AFTER_PICKUP, CARRY, INSPECT, INSTALL, RELEASE }

class Motion:
	var target: Transform3D
	var duration: float
	var phase: Phase
	var clip_end: int

	func _init(pose: Transform3D, seconds: float, stage: Phase, open_end := -1) -> void:
		target = pose
		duration = seconds
		phase = stage
		clip_end = open_end

var phase := Phase.IDLE
var _session: Node3D
var _game: Node3D
var _clips := {&"ram_a": [false, false], &"ram_b": [false, false]}
var _desktop := false
var _motions: Array[Motion] = []
var _finish := Finish.CARRY
var _elapsed := 0.0
var _release_remaining := 0.0
var _from := Transform3D.IDENTITY
var _inspection_point := Vector3.ZERO


func _init(session: Node3D, game: Node3D) -> void:
	_session = session
	_game = game


static func supports(id: StringName) -> bool:
	return id in IDS


func reset() -> void:
	clear_motion()
	for id in IDS:
		_clips[id] = [false, false]


func clear_motion() -> void:
	_motions.clear()
	_desktop = false
	phase = Phase.IDLE
	_elapsed = 0.0
	_release_remaining = 0.0


func finish_release() -> void:
	# Give the outgoing fingers time to clear before another scripted contact.
	# Installation is already committed; this tail owns presentation only.
	phase = Phase.RELEASING
	_release_remaining = 0.22


func clip_open(id: StringName, end_index: int) -> bool:
	return _clips[id][end_index]


func both_clips_open(id: StringName) -> bool:
	return clip_open(id, 0) and clip_open(id, 1)


func set_clip(id: StringName, end_index: int, opened: bool) -> void:
	if clip_open(id, end_index) == opened:
		return
	_clips[id][end_index] = opened
	var board := 1 if _game.installed.has(&"board") else 0
	var point: Vector3 = _session.controls.clip_tip_position(id, board, end_index)
	_game.feedback.click_clip(point, opened)


func lock(id: StringName) -> void:
	for end_index in 2:
		set_clip(id, end_index, false)


func clip_issue(_id: StringName) -> String:
	if _game.powered:
		return "先关闭模拟整机，再操作内存卡扣。"
	if not _game.board_accepts_components():
		return "先将主板放稳并完成必要的固定。"
	return ""


func desktop_installation_issue(id: StringName) -> String:
	if _game.powered:
		return "先关闭模拟整机，再安装内存。"
	if _game.installed.has(id):
		return "此内存插槽已被占用。"
	return _game.installation_issue(id)


func installation_issue(id: StringName) -> String:
	var issue := desktop_installation_issue(id)
	if not issue.is_empty():
		return issue
	if not both_clips_open(id):
		return "先向外掰开 DIMM 插槽两侧卡扣。" if not clip_open(id, 0) and not clip_open(id, 1) else "还有一侧 DIMM 卡扣未打开，请先向外掰开。"
	return ""


func removal_issue(id: StringName) -> String:
	var issue := clip_issue(id)
	if not issue.is_empty():
		return issue
	if not _game.installed.has(id):
		return "此内存尚未装入插槽。"
	if not both_clips_open(id):
		return "先打开内存插槽两侧卡扣，再沿插槽轴拔出。"
	return ""


func desktop_active() -> bool:
	return _desktop


func busy() -> bool:
	return not _motions.is_empty() or _release_remaining > 0.0


func accepts_slot_click() -> bool:
	if not _desktop or _session.item == null or _session.pending_removal:
		return false
	return not busy() or _finish == Finish.PICKUP


func press_active() -> bool:
	return _desktop and phase == Phase.INSERTING


func press_pose_active() -> bool:
	return _desktop and phase in [Phase.CONTACTING, Phase.INSERTING]


func regrip_progress(_index: int) -> float:
	if not _desktop or _session.item == null:
		return -1.0
	var height: float = _session.item.global_position.y - _session.pickup_pose.origin.y
	return smoothstep(0.025, 0.061, height) if phase == Phase.LIFTING else 1.0


func readout() -> String:
	match phase:
		Phase.LIFTING, Phase.TURNING:
			if _finish == Finish.PICKUP:
				return "正在拿起内存，点击亮起的插槽安装 · 按 X 放回"
			if _finish == Finish.INSTALL_AFTER_PICKUP:
				return "已选中插槽，正在拿起内存 · 按 X 撤回"
			return "正在转动内存 · 按 X 撤回"
		Phase.INSPECTING:
			if _needs_turn():
				return "缺口与槽键错开，按方向键转正内存（右键拖拽转镜头查看） · 按 X 放回"
			return "缺口已对正，点击亮起的插槽压入 · 按 X 放回"
		Phase.OPENING: return "正在打开插槽两端的卡扣 · 按 X 撤回"
		Phase.TRANSFERRING: return "正在移动到所选插槽上方 · 按 X 撤回"
		Phase.ALIGNING: return "缺口已对准，进入槽口… · 按 X 撤回"
		Phase.CONTACTING: return "双手就位，准备均匀按压… · 按 X 撤回"
		Phase.INSERTING: return "沿插槽轴压入内存… · 按 X 撤回"
		Phase.RELEASING: return "松开内存，双手撤回…"
		Phase.REMOVING: return "沿插槽轴拔出内存… · 按 X 撤回"
		Phase.RETURNING: return "沿允许路径放回内存…"
	return ""


func begin_pick(id: StringName, removing := false) -> void:
	if _session.item != null or busy():
		return
	var issue := removal_issue(id) if removing else ("先关闭模拟整机，再拿取内存。" if _game.powered else "")
	if not issue.is_empty():
		_session.say(issue)
		return
	_session.grab_part(0, id, 0, removing)
	_session.secondary = 1
	_session.secondary_pad = 1
	_desktop = true
	_session.guide_entered = removing
	var lifted: Transform3D = _session.item.global_transform.translated(Vector3.UP * LIFT)
	if removing:
		_start([Motion.new(lifted, 0.39, Phase.REMOVING)], Finish.CARRY)
		return
	var upright := Transform3D(_session.mount_pose().basis, lifted.origin)
	_start([Motion.new(lifted, 0.39, Phase.LIFTING), Motion.new(upright, 0.25, Phase.TURNING)], Finish.PICKUP)
	_session.say("已拿住%s，点击亮起的 %s 安装。" % [_game.parts[id].label, _game.parts[id].socket])


func turn_held(yaw: bool, angle: float) -> void:
	if not _desktop or busy() or _session.pending_removal or _session.guide_entered:
		return
	var pose: Transform3D = _session.item.global_transform
	var inspecting := phase == Phase.INSPECTING
	var motions: Array[Motion] = []
	var axis := Vector3.UP if yaw else pose.basis.z.normalized()
	var turned := Transform3D(pose.basis.rotated(axis, angle).orthonormalized(), pose.origin)
	# Lift clear of a neighboring module or tool when the turn needs room.
	if inspecting or not _session.resolve_part_pose(turned).is_equal_approx(turned):
		var resting_point := _inspection_point if inspecting else pose.origin
		pose.origin = resting_point + Vector3.UP * LIFT
		motions.append(Motion.new(pose, 0.16, Phase.TURNING))
		turned.origin = pose.origin
		motions.append(Motion.new(turned, 0.22, Phase.TURNING))
		turned.origin = resting_point
		motions.append(Motion.new(turned, 0.16, Phase.TURNING))
	else:
		motions.append(Motion.new(turned, 0.22, Phase.TURNING))
	_start(motions, Finish.INSPECT if inspecting else Finish.CARRY)


func begin_install() -> void:
	if not accepts_slot_click():
		return
	var id: StringName = _session.part_id
	var issue := desktop_installation_issue(id)
	if not issue.is_empty():
		_session.say(issue)
		return
	if busy():
		# Only the active pickup can consume this click. Cancel and interrupt discard its finish.
		_finish = Finish.INSTALL_AFTER_PICKUP
		return
	var mount: Transform3D = _session.mount_pose()
	var axis: Vector3 = mount.basis * _session.profile.axis
	var travel: float = _session.profile.travel
	var held: Transform3D = _session.item.global_transform
	var motions: Array[Motion] = []
	var needs_turn := _needs_turn()
	if not needs_turn:
		for end_index in 2:
			if not clip_open(id, end_index):
				motions.append(Motion.new(held, 0.12, Phase.OPENING, end_index))
	if not _session.guide_entered:
		var raised := held
		raised.origin.y = maxf(held.origin.y, _transfer_height())
		var above := Transform3D(held.basis, Vector3(mount.origin.x, raised.origin.y, mount.origin.z))
		if not held.is_equal_approx(raised):
			motions.append(Motion.new(raised, 0.16, Phase.TRANSFERRING))
		if not raised.is_equal_approx(above):
			motions.append(Motion.new(above, 0.30, Phase.TRANSFERRING))
		if needs_turn:
			key_rejected.emit(id)
			_inspection_point = above.origin
			_session.say("缺口与槽键错开，无法压入。按方向键转正内存后，再点此槽安装。")
			if motions.is_empty():
				phase = Phase.INSPECTING
			else:
				_start(motions, Finish.INSPECT)
			return
	motions.append(Motion.new(mount.translated(axis * (travel + MOUTH_GAP)), 0.20, Phase.ALIGNING))
	var stop := mount.translated(axis * (travel * 0.54))
	motions.append(Motion.new(stop, 0.16, Phase.CONTACTING))
	motions.append(Motion.new(stop, 0.12, Phase.CONTACTING))
	motions.append(Motion.new(mount, 0.18, Phase.INSERTING))
	_start(motions, Finish.INSTALL)


func _needs_turn() -> bool:
	if _session.item == null or _session.profile.is_empty():
		return false
	return Profiles.rotation_error(_session.item.global_basis, _session.mount_pose().basis) > deg_to_rad(_session.profile.degrees)


func _transfer_height() -> float:
	var height: float = _session.mount_pose().origin.y + TRANSFER_HEIGHT
	if _game.installed.has(&"board"):
		var chassis: MeshInstance3D = _game.get_node(^"FractalNorthChassis/Geometry")
		var bounds: AABB = chassis.global_transform * chassis.get_aabb()
		# The whole DIMM, including a manually tilted end, must pass over the rim.
		var size: Vector3 = _game.parts[_session.part_id].size
		height = maxf(height, bounds.end.y + size.length() * 0.5 + MOUTH_GAP)
	return height


func cancel() -> void:
	if _session.item == null or not supports(_session.part_id):
		return
	var current: Transform3D = _session.item.global_transform
	var motions: Array[Motion] = []
	if _session.pending_removal:
		# Opening a latch is retained; returning an engaged module does not relock it.
		motions.append(Motion.new(_session.mount_pose(), 0.22, Phase.RETURNING))
	else:
		if _session.guide_entered:
			var mount: Transform3D = _session.mount_pose()
			var axis: Vector3 = mount.basis * _session.profile.axis
			current = mount.translated(axis * (float(_session.profile.travel) + EXIT_MARGIN + 0.002))
			motions.append(Motion.new(current, 0.18, Phase.RETURNING))
		var rest: Transform3D = _session.pickup_pose
		var height := maxf(maxf(current.origin.y, rest.origin.y), _transfer_height())
		var raised := current
		raised.origin.y = height
		var above := rest
		above.origin.y = height
		motions.append(Motion.new(raised, 0.16, Phase.RETURNING))
		motions.append(Motion.new(above, 0.25, Phase.RETURNING))
		motions.append(Motion.new(rest, 0.24, Phase.RETURNING))
	_start(motions, Finish.RELEASE)


func interrupt() -> void:
	if not _desktop:
		return
	_motions.clear()
	phase = Phase.CARRYING
	if _session.pending_removal:
		_session.say("内存拔出已暂停。按 X 放回原插槽。")
	else:
		_session.say("内存操作已暂停。左键点插槽继续安装，或按 X 放回。")


func release_tracked() -> void:
	if phase == Phase.BLOCKED:
		return
	if not _session.pending_removal and not _session.guide_entered:
		var current: Transform3D = _session.item.global_transform
		var rest: Transform3D = _session.resolve_part_pose(current.translated(Vector3.DOWN * 0.012))
		if current.origin.y - rest.origin.y <= 0.006:
			_start([Motion.new(rest, 0.12, Phase.RETURNING)], Finish.RELEASE)
			return
	cancel()


func _start(motions: Array[Motion], finish: Finish) -> void:
	_motions = motions
	_finish = finish
	_elapsed = 0.0
	_from = _session.item.global_transform
	phase = _motions[0].phase


func tick(delta: float) -> void:
	if _release_remaining > 0.0:
		_release_remaining = maxf(_release_remaining - delta, 0.0)
		if _release_remaining == 0.0:
			phase = Phase.IDLE
		return
	if _motions.is_empty():
		return
	if _finish == Finish.INSTALL:
		var issue := desktop_installation_issue(_session.part_id)
		if not issue.is_empty():
			_motions.clear()
			phase = Phase.BLOCKED
			_session.say(issue)
			return
	var motion := _motions[0]
	phase = motion.phase
	_elapsed += delta
	var t := minf(_elapsed / motion.duration, 1.0)
	var wanted := _from.interpolate_with(motion.target, smoothstep(0.0, 1.0, t))
	if phase in [Phase.CONTACTING, Phase.INSERTING]:
		guide(wanted)
	elif _session.pending_removal:
		update_removal(wanted)
	else:
		_move_raw(wanted)
	if _session.item == null:
		return
	if t < 1.0:
		return
	if not _session.item.global_transform.is_equal_approx(motion.target):
		_motions.clear()
		phase = Phase.BLOCKED
		if not _desktop:
			_session.say("内存移动受阻。请移开障碍后再试。")
		elif _session.pending_removal:
			_session.say("内存移动受阻。移开障碍后按 X 放回原插槽。")
		else:
			_session.say("内存移动受阻。移开障碍后再点插槽，或按 X 放回。")
		return
	if motion.clip_end >= 0:
		set_clip(_session.part_id, motion.clip_end, true)
	_motions.pop_front()
	if not _motions.is_empty():
		_from = _session.item.global_transform
		_elapsed = 0.0
		phase = _motions[0].phase
	elif _finish == Finish.RELEASE:
		# Preserve the visible rest pose when returning an uninstalled module.
		if not _game.installed.has(_session.part_id):
			_game.source_nodes[_session.part_id].model.global_transform = _session.item.global_transform
		var desktop_release := _desktop
		_session.clear_hold()
		if desktop_release:
			finish_release()
	elif _finish == Finish.INSTALL_AFTER_PICKUP:
		phase = Phase.CARRYING
		begin_install()
	elif _finish == Finish.INSPECT:
		phase = Phase.INSPECTING
		if not _needs_turn():
			_session.say("缺口已对正，点击亮起的 %s 安装。" % _game.parts[_session.part_id].socket)
	elif _finish == Finish.INSTALL:
		phase = Phase.CARRYING
		_session.say("内存尚未到位，请检查对位与安装条件后重新安装。")
	else:
		phase = Phase.CARRYING


func move(wanted: Transform3D) -> void:
	if busy() or not _desktop or phase == Phase.INSPECTING:
		return
	if _session.pending_removal:
		update_removal(wanted)
	elif _session.guide_entered:
		# After interruption only axial withdrawal is allowed until the socket clears.
		var mount: Transform3D = _session.mount_pose()
		var axis: Vector3 = mount.basis * _session.profile.axis
		var along: float = maxf((_session.item.global_position - mount.origin).dot(axis), (wanted.origin - mount.origin).dot(axis))
		_move_raw(mount.translated(axis * along))
		if (_session.item.global_position - mount.origin).dot(axis) >= float(_session.profile.travel) + EXIT_MARGIN:
			_session.guide_entered = false
	else:
		_move_raw(wanted)


func _move_raw(wanted: Transform3D) -> void:
	_session.item.global_transform = _session.resolve_part_pose(wanted)


func move_tracked(wanted: Transform3D) -> void:
	phase = Phase.CARRYING
	if _session.pending_removal:
		update_removal(wanted)
	else:
		guide(wanted)


func guide(wanted: Transform3D) -> void:
	var mount: Transform3D = _session.mount_pose()
	var spec: Dictionary = _session.profile
	var axis: Vector3 = mount.basis * spec.axis
	var offset := wanted.origin - mount.origin
	var along := offset.dot(axis)
	if offset.length() > 0.055:
		if _session.guide_entered:
			# An engaged module must clear the channel before following lateral input.
			var current_along: float = (_session.item.global_position - mount.origin).dot(axis)
			_move_raw(mount.translated(axis * maxf(along, current_along)))
			if (_session.item.global_position - mount.origin).dot(axis) >= float(spec.travel) + EXIT_MARGIN:
				_session.guide_entered = false
		else:
			_move_raw(wanted)
		return
	var issue := installation_issue(_session.part_id)
	if not issue.is_empty():
		_session.say(issue)
		return
	if offset.slide(axis).length() > float(spec.clearance) or Profiles.rotation_error(wanted.basis, mount.basis) > deg_to_rad(spec.degrees):
		if not _desktop and not _session.guide_entered:
			# Follow the hands above the mouth even while the key faces the wrong way.
			var mouth: float = float(spec.travel) + MOUTH_GAP
			_move_raw(wanted.translated(axis * maxf(mouth - along, 0.0)))
		if wanted.basis.z.dot(mount.basis.z) < -0.9:
			_session.say("内存两端装反了。抬离槽口，水平转动 180°，对正缺口再压入。")
		else:
			_session.say("沿内存插槽轴对正缺口，再均匀压入两端。")
		return
	if not _desktop and not _session.support_at_pose(wanted):
		_session.say("两只手分别托住内存两端，保持水平。")
		return
	var travel: float = spec.travel
	if along >= travel - _session.ENTRY_MARGIN and along <= travel + EXIT_MARGIN:
		_session.guide_entered = true
	if not _session.guide_entered:
		_session.say("从插槽外侧对位，再沿插槽轴推进。")
		return
	var press := press_active() if _desktop else bool(_session.ready_to_press())
	var fitted := mount.translated(axis * maxf(along, 0.0 if press else travel * 0.54))
	_move_raw(fitted)
	if not _session.item.global_transform.is_equal_approx(fitted):
		return
	if press and along >= -0.003 and along <= 0.001:
		_session.commit_part()


func commit_install() -> bool:
	var id: StringName = _session.part_id
	var issue := installation_issue(id)
	if not issue.is_empty():
		_session.say(issue)
		return false
	# The staged item is hidden during the whole-machine fit check. A failure
	# restores the same held item instead of throwing away the player's operation.
	_session.item.hide()
	if not _game.finish_precision_install(id):
		_session.item.show()
		return false
	lock(id)
	return true


func update_removal(wanted: Transform3D) -> void:
	var issue := removal_issue(_session.part_id)
	if not issue.is_empty():
		_session.say(issue)
		return
	var mount: Transform3D = _session.mount_pose()
	var axis: Vector3 = mount.basis * _session.profile.axis
	if not _desktop and phase != Phase.RETURNING and not _session.support_at_pose(wanted):
		_session.say("两只手托住内存两端，再沿插槽轴抬起。")
		return
	var along := maxf((wanted.origin - mount.origin).dot(axis), 0.0)
	_session.guide_entered = true
	_move_raw(mount.translated(axis * along))
	if (_session.item.global_position - mount.origin).dot(axis) >= float(_session.profile.travel) + EXIT_MARGIN:
		_game.installed.erase(_session.part_id)
		_session.pending_removal = false
		_session.guide_entered = false
		_game.refresh_parts()
		_session.say("内存已完全脱离插槽，可放回工作垫或重新安装。")
