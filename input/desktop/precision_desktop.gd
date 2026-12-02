extends Node3D

## Smart keyboard-and-mouse adapter for Precision VR assembly mode.
## Drives the real PrecisionSession hands via set_hand() while providing:
##  - 3D orbit workbench camera (RMB drag orbit, WASD/MMB pan, wheel zoom, 1-4 presets, F focus)
##  - Context-aware hover targeting & 3D highlight markers
##  - Automatic single/dual-hand choreography for every physical assembly step
##  - Hold-LMB continuous screwdriver turning (auto tighten/loosen, Shift+LMB reverses)

const OrbitCamera := preload("res://input/desktop/precision_orbit_camera.gd")
const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

const CONTROLS: String = "左键 拿起/安装/批量抓螺丝/按住拧螺丝（Shift+左键单拿或反向） · 右键短按 放下 · G 放回背包螺丝\n右键拖拽 旋转视角 · WASD/中键 平移 · Q/E 旋转 · 滚轮 缩放 · F 聚焦 · 1-4 视角 · Tab 接触点"

const REST_BASIS := Basis(Vector3.RIGHT, -PI * 0.5)
const PARK_LEFT := Transform3D(REST_BASIS, Vector3(-1.35, 1.18, 0.52))
const PARK_RIGHT := Transform3D(REST_BASIS, Vector3(0.95, 1.18, 0.52))
const MAX_TARGET_MARKERS := 12

enum Btn { NONE = 0, PINCH = 1, GRIP = 2, PRESS = 4 }


class Hand:
	var palm := Transform3D(REST_BASIS, Vector3.ZERO)
	var pinch := false
	var grip := false
	var press := false
	var active := true

	func set_buttons(mask: int) -> void:
		pinch = bool(mask & Btn.PINCH)
		grip = bool(mask & Btn.GRIP)
		press = bool(mask & Btn.PRESS)

	func buttons_mask() -> int:
		return (Btn.PINCH if pinch else 0) | (Btn.GRIP if grip else 0) | (Btn.PRESS if press else 0)


var orbit := OrbitCamera.new()
var _session: Node3D
var _workbench: Node3D
var _viewport: Viewport
var _hands: Array[Hand] = []
var _pointer := Vector2.ZERO
var _lmb_down := false
var _cable_palm_basis := REST_BASIS
var _hover: Dictionary = {}
var _hotspots: Array[Dictionary] = []

# Sequenced multi-frame hand choreography queue
var _queue: Array[Dictionary] = []
var _active_step: Dictionary = {}
var _step_start_left := Transform3D.IDENTITY
var _step_start_right := Transform3D.IDENTITY
var _step_elapsed := 0.0
var _step_held := 0

# Continuous screwdriver driving state
var _driving := false
var _drive_target: Dictionary = {}
var _drive_dir := -1.0 # -1 tighten (CW), +1 loosen (CCW)
const DRIVER_NEUTRAL_ROLL := PI * 0.76
const DRIVER_HALF_STROKE := PI / 4.0 # A Phillips bit can re-seat a quarter turn back.
var _drive_roll := 0.0
var _drive_returning := false
var _drive_engaged := false

# Precision backpack (stores multiple screws & small fasteners on player)
var _bag_board_screws: Array[BoardScrew] = []
var _bag_cooler_pieces: Array = []

# Visual 3D markers
var _markers_root: Node3D
var _hover_marker: Node3D
var _hover_ring_mat: StandardMaterial3D
var _target_markers: Array[Node3D] = []
var _pulse_time := 0.0


func start(session: Node3D, workbench: Node3D) -> void:
	_session = session
	_workbench = workbench
	_viewport = workbench.get_viewport()
	_hands = [Hand.new(), Hand.new()]
	_hands[0].palm = PARK_LEFT
	_hands[1].palm = PARK_RIGHT
	_clear_actions()
	orbit.start(workbench)
	var screen := _viewport.get_visible_rect()
	_pointer = _viewport.get_mouse_position().clamp(screen.position, screen.end)
	_ensure_markers()
	_markers_root.visible = true
	_refresh_hover()


func stop() -> void:
	_clear_actions()
	_restore_all_bag_items()
	orbit.stop()
	if is_instance_valid(_markers_root):
		_markers_root.visible = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func release_pointer_buttons() -> void:
	_lmb_down = false
	_stop_driving()
	orbit.release_pointer_buttons()


func on_reset() -> void:
	_clear_actions()
	_bag_board_screws.clear()
	_bag_cooler_pieces.clear()
	if _hands.size() == 2:
		_hands[0].palm = PARK_LEFT
		_hands[0].set_buttons(Btn.NONE)
		_hands[1].palm = PARK_RIGHT
		_hands[1].set_buttons(Btn.NONE)


func set_view_preset(index: int, instant := false) -> void:
	orbit.set_preset(index, instant)


func is_close_view() -> bool:
	return orbit.is_close_view()


func is_busy() -> bool:
	return not _active_step.is_empty() or not _queue.is_empty()


func sample(delta: float = 1.0 / 60.0) -> void:
	if not is_instance_valid(_session) or not is_instance_valid(_workbench):
		return
	_pulse_time += delta
	orbit.step(delta)
	if is_instance_valid(_workbench) and _workbench.has_method(&"update_contact_detail"):
		_workbench.call(&"update_contact_detail")

	if is_busy():
		_step_queue(delta)
	elif _driving:
		_step_driving(delta)
	else:
		_refresh_hover()
		_update_idle_or_carry(delta)

	_update_markers()
	for index in _hands.size():
		var hand := _hands[index]
		_session.call(&"set_hand", index, hand.palm, hand.pinch, hand.grip, hand.press, hand.active)


func handle_input(event: InputEvent) -> bool:
	if not is_instance_valid(_session) or not is_instance_valid(_viewport):
		return false

	var cam_result := orbit.handle_input(event)
	if cam_result == "consumed":
		if event is InputEventMouseMotion:
			_pointer = (event as InputEventMouseMotion).position
		return true
	if cam_result == "right_click":
		_handle_right_click()
		return true

	if event is InputEventMouseMotion:
		_pointer = (event as InputEventMouseMotion).position
		return true

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_pointer = mb.position
			_lmb_down = mb.pressed
			if mb.pressed:
				_handle_left_click(mb.shift_pressed)
			else:
				_stop_driving()
			return true
		return false

	if event is InputEventKey:
		var ke := event as InputEventKey
		var key: Key = ke.physical_keycode if ke.physical_keycode != KEY_NONE else ke.keycode
		if _session.cable_id != &"" and not is_busy() and key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			if ke.pressed:
				var camera := _viewport.get_camera_3d()
				var axis := camera.global_basis.y if key in [KEY_LEFT, KEY_RIGHT] else camera.global_basis.x
				var turn := deg_to_rad(8.0) if key in [KEY_RIGHT, KEY_DOWN] else deg_to_rad(-8.0)
				_cable_palm_basis = _cable_palm_basis.rotated(axis, turn).orthonormalized()
			return true
		if ke.pressed and not ke.echo:
			match key:
				KEY_F:
					_focus_current()
					return true
				KEY_G:
					if ke.shift_pressed:
						return_all_from_bag()
					else:
						return_one_from_bag()
					return true
				KEY_ESCAPE:
					_handle_right_click()
					return true
				KEY_1, KEY_2, KEY_3, KEY_4:
					set_view_preset(key - KEY_1)
					return true
		if key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			return true
	return false


func readout() -> String:
	if is_busy():
		var action_name: String = _active_step.get("label", "正在执行...")
		if not action_name.is_empty():
			return action_name
	if _driving and not _drive_target.is_empty():
		var verb := "拧松" if _drive_dir > 0.0 else "拧紧"
		var pct := _screw_progress_text(_drive_target)
		return "正在%s %s%s（松开左键停止）" % [verb, _drive_target.get("name", "螺丝"), pct]
	if not _hover.is_empty():
		return _hover.get("prompt", "")
	var held_desc := _held_summary()
	if not held_desc.is_empty():
		return "手持：%s · 移动到高亮位置左键安装 · 右键短按放回" % held_desc
	return "把鼠标移到标记处，左键操作。"


# =============================================================================
# User Actions (Click / Cancel / Focus)
# =============================================================================

func _handle_left_click(shift_pressed: bool) -> void:
	if is_busy() or _driving:
		return
	_refresh_hover()
	if _hover.is_empty():
		return
	var kind: StringName = _hover.get("kind", &"")
	match kind:
		&"blocked":
			var msg: String = _hover.get("message", "")
			if not msg.is_empty():
				_session.call(&"say", msg)
		&"power":
			_queue_power()
		&"pick_driver":
			_queue_pick_driver()
		&"park_driver":
			_queue_release_all()
		&"pick_paste":
			_queue_pick_paste()
		&"apply_paste":
			_queue_apply_paste(int(_hover.site_index))
		&"pick_board_screw":
			_bag_board_screws_action(not shift_pressed)
		&"seat_board_screw":
			_queue_seat_board_screw(int(_hover.hole_index))
		&"seat_board_screw_from_bag":
			_queue_seat_board_screw_from_bag(int(_hover.hole_index))
		&"drive_screw":
			_begin_driving(_hover, shift_pressed)
		&"am5_latch":
			_queue_am5_latch()
		&"dimm_clip":
			_queue_dimm_clip(_hover.part_id, _hover.clip, float(_hover.side))
		&"pcie_clip":
			_queue_pcie_clip()
		&"m2_lock":
			_queue_m2_lock()
		&"peel_m2_film":
			_queue_peel_m2_film()
		&"pick_m2_cover":
			_queue_pick_m2_cover()
		&"park_m2_cover":
			_queue_park_m2_cover()
		&"refit_m2_cover":
			_queue_refit_m2_cover()
		&"pick_cooler_piece":
			_queue_pick_cooler_piece(_hover.piece)
		&"bag_cooler_pieces":
			_bag_cooler_pieces_action(_hover.piece, not shift_pressed)
		&"park_cooler_piece":
			_queue_park_cooler_piece(_hover.piece, int(_hover.slot))
		&"park_cooler_from_bag":
			_queue_park_cooler_from_bag(int(_hover.slot))
		&"place_cooler_piece":
			_queue_place_cooler_piece(_hover.piece, int(_hover.hole))
		&"place_cooler_from_bag":
			_queue_place_cooler_from_bag(_hover.piece_kind, int(_hover.hole))
		&"pick_part":
			_queue_pick_part(_hover.part_id)
		&"install_part":
			_queue_install_part()
		&"pick_cable":
			_queue_pick_cable(_hover.cable_id)
		&"connect_cable":
			_queue_connect_cable(_hover.cable_id)
		&"disconnect_cable":
			_queue_disconnect_cable(_hover.cable_id)
		&"remove_gpu":
			_queue_remove_gpu()


func _handle_right_click() -> void:
	if _driving:
		_stop_driving()
		return
	if is_busy():
		return
	if not _held_summary().is_empty():
		_queue_release_all()


func _focus_current() -> void:
	_refresh_hover()
	if not _hover.is_empty():
		var dist: float = _hover.get("focus_dist", 0.36)
		orbit.focus_point(_hover.pos, dist)
		return
	# If holding something with destination hotspots, focus the first destination
	for h in _hotspots:
		if h.get("is_destination", false):
			orbit.focus_point(h.pos, h.get("focus_dist", 0.42))
			return
	# Otherwise focus the motherboard
	orbit.set_preset(2)


func _clear_actions() -> void:
	_queue.clear()
	_active_step = {}
	_driving = false
	_drive_target = {}
	_drive_returning = false
	_drive_engaged = false
	_lmb_down = false
	_hover = {}
	_hotspots.clear()


func _held_summary() -> String:
	if not is_instance_valid(_session):
		return ""
	if _session.part_id != &"":
		return _workbench.parts[_session.part_id].label
	if _session.cable_id != &"":
		return "%s线头" % _workbench.CONNECTIONS[_session.cable_id][0]
	if _session.tools.driver_hand >= 0:
		return "十字螺丝刀"
	if not _session.tools.held_screws.is_empty():
		var screw: BoardScrew = _session.tools.held_screws.values()[0]
		return "主板螺丝 #%02d" % screw.serial
	if _session.controls.paste_in_hand():
		return "硅脂针管 (NT-H1)"
	if _session.controls.m2_cover._grip_hand >= 0:
		return "M.2 散热盖"
	var cm: Node3D = _session.controls.cooler_mount
	for idx in 2:
		if cm.occupied(idx):
			return cm._holds[idx].piece.label
	return ""


# =============================================================================
# Hotspot Collection & Smart Hover Picking
# =============================================================================

func _refresh_hover() -> void:
	if is_instance_valid(_viewport) and _viewport.gui_get_hovered_control() != null:
		_hotspots = _collect_hotspots()
		_hover = {}
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		return
	_hotspots = _collect_hotspots()
	_hover = _pick_hotspot(_hotspots)
	var cursor := Input.CURSOR_POINTING_HAND if (not _hover.is_empty() and _hover.get("kind") != &"blocked") else Input.CURSOR_ARROW
	if orbit.is_dragging():
		cursor = Input.CURSOR_MOVE
	Input.set_default_cursor_shape(cursor)


func _collect_hotspots() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if not is_instance_valid(_session) or not is_instance_valid(_workbench):
		return list

	# 1) Holding a PC part
	if _session.part_id != &"":
		var id: StringName = _session.part_id
		var mount: Transform3D = _session.mount_pose()
		var part: Dictionary = _workbench.parts[id]
		var size: Vector3 = part.size
		var hit_r := clampf(maxf(size.x, maxf(size.y, size.z)) * 0.55, 0.028, 0.16)
		var hint := "[左键] 安装 %s 到 %s · [右键] 放回" % [part.label, part.socket]
		if id == &"ssd" and not _session.controls.shield_parked:
			hint = "%s（需先取下 M.2 散热盖 · [右键] 放回）" % part.socket
		elif id in [&"ram_a", &"ram_b"] and not _session.ram_both_clips_open(id):
			var ends: Array = _session.ram_clip_ends.get(id, [false, false])
			var opened := int(bool(ends[0])) + int(bool(ends[1]))
			hint = "%s（需先掰开两侧卡扣：已开 %d/2 · [右键] 放回）" % [part.socket, opened]
		elif id == &"gpu" and not _session.pcie_clip_open:
			hint = "%s（需先按下打开显卡插槽卡扣 · [右键] 放回）" % part.socket
		elif id == &"cooler" and not _session.controls.cooler_mount.ready_for_cooler():
			hint = "CPU 扣具（需先换装 NH-D15S 扣具 · [右键] 放回）"
		elif id == &"cooler" and not _session.controls.paste_applied:
			hint = "CPU 扣具（需先涂抹 5 点硅脂 · [右键] 放回）"
		list.append({
			"kind": &"install_part",
			"part_id": id,
			"pos": mount.origin,
			"normal": (mount.basis * (_session.profile.axis as Vector3)).normalized(),
			"hit_radius": hit_r,
			"min_px": 48.0,
			"max_px": 140.0,
			"priority": 3,
			"is_destination": true,
			"focus_dist": clampf(hit_r * 4.5, 0.30, 0.72),
			"prompt": hint,
		})
		return list

	# 2) Holding a cable
	if _session.cable_id != &"":
		var id: StringName = _session.cable_id
		var end_node: Node3D = _workbench.cable_ports[id].end
		list.append({
			"kind": &"connect_cable",
			"cable_id": id,
			"pos": end_node.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.022,
			"min_px": 40.0,
			"max_px": 96.0,
			"priority": 4,
			"is_destination": true,
			"focus_dist": 0.34,
			"prompt": "%s · 移动鼠标平移 · 方向键转动插头 · 左键安装" % _workbench.CONNECTIONS[id][0],
		})
		return list

	# 3) Holding a motherboard screw
	if not _session.tools.held_screws.is_empty():
		if _workbench.installed.has(&"board"):
			for hole_index in _workbench.screw_targets.size():
				if _workbench.occupied_screw_holes.has(hole_index):
					continue
				var hole: Node3D = _workbench.screw_targets[hole_index]
				list.append({
					"kind": &"seat_board_screw",
					"hole_index": hole_index,
					"pos": hole.global_position,
					"normal": hole.global_basis.y.normalized(),
					"hit_radius": 0.014,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"is_destination": true,
					"focus_dist": 0.28,
					"prompt": "[左键] 放入主板螺丝孔 #%d · [右键] 放回托盘" % (hole_index + 1),
				})
		return list

	# 4) Holding M.2 cover
	var m2: Node3D = _session.controls.m2_cover
	if m2._grip_hand >= 0:
		var tray_p: Transform3D = m2.tray_pose()
		list.append({
			"kind": &"park_m2_cover",
			"pos": tray_p.origin,
			"normal": Vector3.UP,
			"hit_radius": 0.048,
			"min_px": 44.0,
			"max_px": 110.0,
			"priority": 3,
			"is_destination": m2._location != M2Cover.Location.TRAY or not m2.liner_peeled,
			"focus_dist": 0.34,
			"prompt": "[左键] 翻面停放到 M.2_1 托位 · [右键] 取消",
		})
		if m2._location == M2Cover.Location.TRAY:
			var seat_p: Transform3D = m2.seat_pose()
			var ready: bool = m2.liner_peeled and _workbench.ssd_fastened and _workbench.installed.has(&"ssd")
			var msg := "[左键] 装回 M.2 散热盖 · [右键] 放回托位" if ready else "M.2_1 盖位（%s · [右键] 放回托位）" % ("需先揭除蓝膜" if not m2.liner_peeled else "需先装好并锁紧 M.2 固态硬盘")
			list.append({
				"kind": &"refit_m2_cover",
				"pos": seat_p.origin,
				"normal": seat_p.basis.y.normalized(),
				"hit_radius": 0.048,
				"min_px": 44.0,
				"max_px": 110.0,
				"priority": 4 if ready else 2,
				"is_destination": ready,
				"focus_dist": 0.32,
				"prompt": msg,
			})
		return list

	# 5) Holding a cooler mount piece
	var cm: Node3D = _session.controls.cooler_mount
	for idx in 2:
		if cm.occupied(idx):
			var hold = cm._holds[idx]
			var piece = hold.piece
			if hold.previous_state != CoolerMount.State.TRAY:
				var count := 2 if cm._uses_grip(piece) else 4
				for slot in count:
					if _cooler_slot_open(cm, piece, slot):
						var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
						list.append({
							"kind": &"park_cooler_piece",
							"piece": piece,
							"slot": slot,
							"pos": target_pos,
							"normal": Vector3.UP,
							"hit_radius": 0.020 if cm._uses_grip(piece) else 0.014,
							"min_px": 34.0,
							"max_px": 74.0,
							"priority": 4,
							"is_destination": true,
							"focus_dist": 0.34,
							"prompt": "[左键] 将 %s 放入原件收纳槽 %d · [右键] 取消" % [piece.label, slot + 1],
						})
			else:
				if piece.kind == CoolerMount.Kind.BRIDGE:
					var bp: Transform3D = cm._board_pose(piece)
					list.append({
						"kind": &"place_cooler_piece",
						"piece": piece,
						"hole": piece.index,
						"pos": bp.origin,
						"normal": bp.basis.y.normalized(),
						"hit_radius": 0.030,
						"min_px": 38.0,
						"max_px": 84.0,
						"priority": 4,
						"is_destination": true,
						"focus_dist": 0.28,
						"prompt": "[左键] 安装 %s 到隔柱上 · [右键] 放回托盘" % piece.label,
					})
				else:
					for h in 4:
						if not cm._hole_free(piece.kind, h):
							continue
						var y_h: float = CoolerMount.KIT_HEAD_Y if piece.kind == CoolerMount.Kind.KIT_SCREW else 0.0
						var hpos: Vector3 = cm._board.to_global(cm._hole_position(h, y_h))
						list.append({
							"kind": &"place_cooler_piece",
							"piece": piece,
							"hole": h,
							"pos": hpos,
							"normal": cm._board.global_basis.y.normalized(),
							"hit_radius": 0.012,
							"min_px": 28.0,
							"max_px": 60.0,
							"priority": 4,
							"is_destination": true,
							"focus_dist": 0.26,
							"prompt": "[左键] 将 %s 放入孔位 %d · [右键] 放回托盘" % [piece.label, h + 1],
						})
			return list

	# 6) Holding thermal paste syringe
	if _session.controls.paste_in_hand():
		if _session.controls.board_ready_for_paste():
			var cpu: Node3D = _workbench.slot_nodes[&"cpu"].model
			for i in _session.controls.PASTE_SITES.size():
				if _session.controls.filled_sites.has(i):
					continue
				var site_pos: Vector3 = cpu.to_global(_session.controls.PASTE_SITES[i] + Vector3.UP * 0.0038)
				var spot_name := "中央主点" if i == 0 else "边角点 %d" % i
				list.append({
					"kind": &"apply_paste",
					"site_index": i,
					"pos": site_pos,
					"normal": cpu.global_basis.y.normalized(),
					"hit_radius": 0.006,
					"min_px": 24.0,
					"max_px": 50.0,
					"priority": 5,
					"is_destination": true,
					"focus_dist": 0.22,
					"prompt": "[左键] 点涂硅脂 · %s（%d/5） · [右键] 放下针管" % [spot_name, _session.controls.filled_sites.size()],
				})
		return list

	# 7) Holding screwdriver -> collect all accessible screws!
	if _session.tools.driver_hand >= 0:
		_collect_screw_hotspots(list, true)
		list.append({
			"kind": &"park_driver",
			"pos": _session.tools.driver_rest.origin,
			"normal": Vector3.UP,
			"hit_radius": 0.036,
			"min_px": 28.0,
			"max_px": 64.0,
			"priority": 1,
			"is_destination": false,
			"focus_dist": 0.45,
			"prompt": "[左键/右键] 放回十字螺丝刀",
		})
		return list

	# 8) Empty-handed (Idle) -> Power button ALWAYS available
	var power_pos: Vector3 = _workbench.power_light.global_position + Vector3.RIGHT * 0.001
	list.append({
		"kind": &"power",
		"pos": power_pos,
		"normal": Vector3.RIGHT,
		"hit_radius": 0.022,
		"min_px": 32.0,
		"max_px": 72.0,
		"priority": 4,
		"focus_dist": 0.36,
		"prompt": "[左键] 关闭模拟整机" if _workbench.powered else "[左键] 按下开机键（运行模拟自检）",
	})
	if _workbench.powered:
		return list

	# Tools on desk
	list.append({
		"kind": &"pick_driver",
		"pos": _session.tools.driver.global_position,
		"normal": Vector3.UP,
		"hit_radius": 0.042,
		"min_px": 36.0,
		"max_px": 86.0,
		"priority": 3,
		"focus_dist": 0.40,
		"prompt": "[左键] 拿起 十字螺丝刀",
	})
	list.append({
		"kind": &"pick_paste",
		"pos": _session.controls.paste_tool.global_position,
		"normal": Vector3.UP,
		"hit_radius": 0.032,
		"min_px": 32.0,
		"max_px": 76.0,
		"priority": 3,
		"focus_dist": 0.36,
		"prompt": "[左键] 拿起 硅脂针管 (NT-H1)",
	})

	# Board screw tray (pick next loose #6-32 screw)
	var loose_screw: BoardScrew = null
	var loose_count := 0
	for s: BoardScrew in _workbench.screw_instances:
		if s.definition_id == BoardScrew.DEFINITION_ID and s.state == BoardScrew.State.TRAY:
			loose_count += 1
			if loose_screw == null:
				loose_screw = s
	if loose_screw != null:
		var pile_node: Node3D = _workbench.screw_piles.get(BoardScrew.DEFINITION_ID)
		var pile_pos := pile_node.global_position if pile_node else loose_screw.global_position
		var tray_prompt := "[左键] 全部装入背包（主板螺丝 ×%d） · [Shift+左键] 单拿 1 颗" % loose_count if loose_count > 1 else "[左键] 装入背包（主板螺丝 ×1）"
		list.append({
			"kind": &"pick_board_screw",
			"screw": loose_screw,
			"pos": pile_pos,
			"normal": Vector3.UP,
			"hit_radius": 0.038,
			"min_px": 34.0,
			"max_px": 78.0,
			"priority": 3,
			"focus_dist": 0.36,
			"prompt": tray_prompt,
		})

	# Place motherboard screws directly from backpack into empty holes
	if _workbench.installed.has(&"board") and not _bag_board_screws.is_empty():
		var bag_n := _bag_board_screws.size()
		for hole_index in _workbench.screw_targets.size():
			if _workbench.occupied_screw_holes.has(hole_index):
				continue
			var hole: Node3D = _workbench.screw_targets[hole_index]
			list.append({
				"kind": &"seat_board_screw_from_bag",
				"hole_index": hole_index,
				"pos": hole.global_position,
				"normal": hole.global_basis.y.normalized(),
				"hit_radius": 0.014,
				"min_px": 30.0,
				"max_px": 64.0,
				"priority": 4,
				"is_destination": true,
				"focus_dist": 0.26,
				"prompt": "[左键] 从背包放入主板螺丝到孔位 #%d（背包余 %d 颗）" % [hole_index + 1, bag_n],
			})

	# Board controls (AM5 latch, dual DIMM clips, PCIe clip, M.2 lock, M.2 cover & liner)
	var board_ready: bool = _workbench.board_accepts_components()
	var board_idx := 1 if _workbench.installed.has(&"board") else 0
	if _workbench.precision_board_available() and not _workbench.installed.has(&"gpu") and not _session.pcie_clip_open:
		list.append({
			"kind": &"pcie_clip",
			"pos": _session.controls.gpu_latch_position(),
			"normal": Vector3.UP,
			"hit_radius": 0.018,
			"min_px": 32.0,
			"max_px": 68.0,
			"priority": 4,
			"is_destination": true,
			"focus_dist": 0.28,
			"prompt": "[左键] 按下打开 PCI_E1 显卡插槽卡扣",
		})
	if board_ready:
		if not _workbench.installed.has(&"cooler"):
			if not _workbench.cpu_latch_open:
				list.append({
					"kind": &"am5_latch",
					"pos": _session.controls.lever_tip(),
					"normal": Vector3.UP,
					"hit_radius": 0.016,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 拨开并抬起 AM5 压杆",
				})
			elif _workbench.installed.has(&"cpu"):
				list.append({
					"kind": &"am5_latch",
					"pos": _session.controls.lever_tip(),
					"normal": Vector3.UP,
					"hit_radius": 0.016,
					"min_px": 30.0,
					"max_px": 64.0,
					"priority": 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 压下并扣紧 AM5 压杆",
				})
		for id: StringName in _session.controls.clips:
			if _workbench.installed.has(id):
				continue
			var pair: Array = _session.controls.clips[id][board_idx]
			for end_index in pair.size():
				if _session.ram_clip_open(id, end_index):
					continue
				var clip: Node3D = pair[end_index]
				var side: float = float(clip.get_meta(&"side"))
				var tip_pos: Vector3 = _session.controls.clip_tip_position(id, board_idx, end_index)
				var end_name := "上端" if end_index == 0 else "下端"
				list.append({
					"kind": &"dimm_clip",
					"part_id": id,
					"clip": clip,
					"end_index": end_index,
					"side": side,
					"pos": tip_pos,
					"normal": Vector3.UP,
					"hit_radius": 0.015,
					"min_px": 28.0,
					"max_px": 60.0,
					"priority": 4,
					"focus_dist": 0.26,
					"prompt": "[左键] 掰开 %s %s卡扣" % [_workbench.parts[id].socket, end_name],
				})
		if _workbench.installed.has(&"ssd") and not _workbench.ssd_fastened:
			list.append({
				"kind": &"m2_lock",
				"pos": _workbench.ssd_lock.global_position,
				"normal": Vector3.UP,
				"hit_radius": 0.016,
				"min_px": 30.0,
				"max_px": 64.0,
				"priority": 4,
				"focus_dist": 0.26,
				"prompt": "[左键] 自动压住尾端并旋紧 M.2 锁扣",
			})

	# M.2 cover & blue film tab
	if m2.liner_tab.visible:
		list.append({
			"kind": &"peel_m2_film",
			"pos": m2.liner_tab.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.015,
			"min_px": 30.0,
			"max_px": 64.0,
			"priority": 5,
			"focus_dist": 0.26,
			"prompt": "[左键] 捏住金色膜舌，揭除 M.2 蓝色离型膜",
		})
	if m2._location == M2Cover.Location.TRAY:
		list.append({
			"kind": &"pick_m2_cover",
			"pos": m2.cover.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.032,
			"min_px": 30.0,
			"max_px": 70.0,
			"priority": 3,
			"focus_dist": 0.30,
			"prompt": "[左键] 拿起 M.2 散热盖" if m2.liner_peeled else "[左键] 拿起 M.2 散热盖（建议先揭除蓝色离型膜）",
		})
	elif _m2_screws_free(m2):
		list.append({
			"kind": &"pick_m2_cover",
			"pos": m2.cover.global_position,
			"normal": m2.cover.global_basis.y.normalized(),
			"hit_radius": 0.036,
			"min_px": 34.0,
			"max_px": 76.0,
			"priority": 4,
			"focus_dist": 0.30,
			"prompt": "[左键] 取下 M.2 散热盖",
		})

	# Cooler mount kit pieces (when board secured in case and cooler not yet installed)
	if _workbench.precision_board_available() and not _workbench.installed.has(&"cooler"):
		for piece in cm._pieces:
			if not cm._can_pick(piece):
				continue
			var small_baggable: bool = piece.kind in [CoolerMount.Kind.STOCK_SCREW, CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]
			if small_baggable:
				var avail := _count_pickable_cooler_kind(cm, piece.kind)
				var kind_title := _cooler_kind_name(piece.kind)
				var prompt_txt := "[左键] 全部装入背包（%s ×%d） · [Shift+左键] 单拿 1 件" % [kind_title, avail] if avail > 1 else "[左键] 装入背包（%s）" % piece.label
				list.append({
					"kind": &"bag_cooler_pieces",
					"piece": piece,
					"pos": piece.model.global_position,
					"normal": Vector3.UP,
					"hit_radius": 0.013,
					"min_px": 26.0,
					"max_px": 62.0,
					"priority": 4,
					"focus_dist": 0.28,
					"prompt": prompt_txt,
				})
			else:
				var verb := "取下" if piece.state != CoolerMount.State.TRAY else "拿起"
				list.append({
					"kind": &"pick_cooler_piece",
					"piece": piece,
					"pos": piece.model.global_position,
					"normal": Vector3.UP,
					"hit_radius": 0.022,
					"min_px": 26.0,
					"max_px": 62.0,
					"priority": 4,
					"focus_dist": 0.28,
					"prompt": "[左键] %s %s" % [verb, piece.label],
				})
		# Destinations for bagged cooler mount pieces
		var bagged_stock := _count_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
		if bagged_stock > 0:
			var sample_stock = _peek_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
			for slot in 4:
				if _cooler_slot_open(cm, sample_stock, slot):
					var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(CoolerMount.Kind.STOCK_SCREW, slot))
					list.append({
						"kind": &"park_cooler_from_bag",
						"slot": slot,
						"pos": target_pos,
						"normal": Vector3.UP,
						"hit_radius": 0.015,
						"min_px": 32.0,
						"max_px": 68.0,
						"priority": 4,
						"is_destination": true,
						"focus_dist": 0.32,
						"prompt": "[左键] 从背包收纳原厂螺钉到槽 %d（背包余 %d 颗）" % [slot + 1, bagged_stock],
					})
		for place_kind in [CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]:
			var bagged_n := _count_bag_cooler_kind(place_kind)
			if bagged_n <= 0:
				continue
			var kind_label := _cooler_kind_name(place_kind)
			for h in 4:
				if not cm._hole_free(place_kind, h):
					continue
				var y_h: float = CoolerMount.KIT_HEAD_Y if place_kind == CoolerMount.Kind.KIT_SCREW else 0.0
				var hpos: Vector3 = cm._board.to_global(cm._hole_position(h, y_h))
				list.append({
					"kind": &"place_cooler_from_bag",
					"piece_kind": place_kind,
					"hole": h,
					"pos": hpos,
					"normal": cm._board.global_basis.y.normalized(),
					"hit_radius": 0.013,
					"min_px": 28.0,
					"max_px": 60.0,
					"priority": 4,
					"is_destination": true,
					"focus_dist": 0.24,
					"prompt": "[左键] 从背包放入 %s 到孔位 %d（背包余 %d）" % [kind_label, h + 1, bagged_n],
				})

	# Uninstalled PC parts on workbench mat
	for id: StringName in _workbench.parts:
		if _workbench.installed.has(id):
			continue
		var visual: Node3D = _workbench.source_nodes[id].model
		if not visual.visible:
			continue
		var part: Dictionary = _workbench.parts[id]
		var spec := Profiles.part(id, part.size)
		var size: Vector3 = part.size
		var hit_r := clampf(maxf(size.x, maxf(size.y, size.z)) * 0.45, 0.020, 0.14)
		# Lower priority for bench motherboard so clips/latch/M.2 cover on it take precedence!
		var prio := 1 if id == &"board" else 2
		list.append({
			"kind": &"pick_part",
			"part_id": id,
			"model": visual,
			"box_size": size,
			"pos": visual.global_position,
			"normal": Vector3.UP,
			"hit_radius": hit_r,
			"min_px": 32.0,
			"max_px": 110.0,
			"priority": prio,
			"focus_dist": clampf(hit_r * 4.5, 0.32, 0.72),
			"prompt": "[左键] 拿起 %s（%s）" % [part.label, "双手自动协同" if spec.dual else "单手"],
		})

	# Cables (start ports to connect, end ports to disconnect)
	for id: StringName in _workbench.cable_ports:
		var attached: bool = _workbench.connected.has(id)
		var port: Node3D = _workbench.cable_ports[id].end if attached else _workbench.cable_ports[id].start
		if not port.visible:
			continue
		var wire_name: String = _workbench.CONNECTIONS[id][0]
		list.append({
			"kind": &"disconnect_cable" if attached else &"pick_cable",
			"cable_id": id,
			"pos": port.global_position,
			"normal": Vector3.UP,
			"hit_radius": 0.018,
			"min_px": 30.0,
			"max_px": 68.0,
			"priority": 4,
			"focus_dist": 0.34,
			"prompt": "[左键] 拔出 %s" % wire_name if attached else "[左键] 拿起 %s 线头" % wire_name,
		})

	# GPU removal (when installed, cable unplugged, bracket screw loosened)
	if _workbench.installed.has(&"gpu") and not _workbench.connected.has(&"gpu") and _session.tools.mount_clear(&"gpu"):
		list.append({
			"kind": &"remove_gpu",
			"pos": _session.controls.gpu_latch_position(),
			"normal": Vector3.UP,
			"hit_radius": 0.032,
			"min_px": 36.0,
			"max_px": 84.0,
			"priority": 4,
			"focus_dist": 0.40,
			"prompt": "[左键] 拔出 显卡（自动按住 PCIe 锁扣并双手托起）",
		})

	# Informational screw hints when empty-handed (so player immediately knows to pick screwdriver)
	_collect_screw_hotspots(list, false)
	return list


func _collect_screw_hotspots(list: Array[Dictionary], with_driver: bool) -> void:
	# 1) Seated motherboard screws
	if _workbench.installed.has(&"board"):
		for hole_idx: int in _workbench.occupied_screw_holes:
			var screw: BoardScrew = _workbench.occupied_screw_holes[hole_idx]
			var entry: Fasteners.Fastener = _session.tools._board_entry(hole_idx, screw)
			var done := entry.complete()
			var name := "主板螺丝 #%02d" % screw.serial
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"fastener",
					"fastener": entry,
					"default_dir": 1.0 if done else -1.0,
					"need_action": not done,
					"name": name,
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.011,
					"min_px": 26.0,
					"max_px": 56.0,
					"priority": 4 if not done else 2,
					"is_destination": not done,
					"focus_dist": 0.26,
					"prompt": _screw_prompt(name, entry.depth / maxf(0.0001, entry.travel), not done, false),
				})
			elif not done:
				list.append({
					"kind": &"blocked",
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.28,
					"prompt": "%s（需先左键拿起十字螺丝刀）" % name,
					"message": "先左键拿起工作台上的十字螺丝刀，再按住左键拧紧螺丝。",
				})

	# 2) M.2 Cover captive screws
	var m2: Node3D = _session.controls.m2_cover
	if m2._location != M2Cover.Location.TRAY and m2._grip_hand < 0:
		for s: Fasteners.Fastener in m2.screws:
			var wants_loosen: bool = (m2._location == M2Cover.Location.FACTORY) or (m2._location == M2Cover.Location.REFITTED and s.complete())
			var need: bool = (m2._location == M2Cover.Location.FACTORY and s.depth > 0.00001) or (m2._location == M2Cover.Location.REFITTED and not s.complete())
			var name := "M.2 散热盖螺钉 %d" % (s.index + 1)
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"m2_cover",
					"fastener": s,
					"default_dir": 1.0 if wants_loosen else -1.0,
					"need_action": need,
					"name": name,
					"pos": s.contact_point(),
					"normal": s.outward(),
					"hit_radius": 0.011,
					"min_px": 26.0,
					"max_px": 54.0,
					"priority": 4 if need else 2,
					"is_destination": need,
					"focus_dist": 0.24,
					"prompt": _screw_prompt(name, s.depth / maxf(0.0001, s.travel), need, wants_loosen),
				})
			elif need:
				list.append({
					"kind": &"blocked",
					"pos": s.contact_point(),
					"normal": s.outward(),
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.26,
					"prompt": "%s（需先左键拿起十字螺丝刀）" % name,
					"message": "先左键拿起工作台上的十字螺丝刀，再按住左键旋动 M.2 盖螺钉。",
				})

	# 3) Cooler mount kit screws (stock loosen / kit tighten)
	var cm: Node3D = _session.controls.cooler_mount
	if _workbench.precision_board_available() and not _workbench.installed.has(&"cooler"):
		for screw in cm._stock_screws + cm._kit_screws:
			if screw.state != CoolerMount.State.ON_BOARD:
				continue
			var loosening: bool = screw.kind == CoolerMount.Kind.STOCK_SCREW
			var pos: Vector3 = cm._board_pose(screw).origin
			var normal: Vector3 = cm._board.global_basis.y.normalized()
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"cooler_kit",
					"piece": screw,
					"default_dir": 1.0 if loosening else -1.0,
					"need_action": true,
					"name": screw.label,
					"pos": pos,
					"normal": normal,
					"hit_radius": 0.010,
					"min_px": 26.0,
					"max_px": 54.0,
					"priority": 5,
					"is_destination": true,
					"focus_dist": 0.24,
					"prompt": _screw_prompt(screw.label, screw.turn / CoolerMount.TURN_REQUIRED, true, loosening),
				})
			else:
				list.append({
					"kind": &"blocked",
					"pos": pos,
					"normal": normal,
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.26,
					"prompt": "%s（需先左键拿起十字螺丝刀）" % screw.label,
					"message": "先左键拿起十字螺丝刀，再按住左键%s%s。" % ["拧松" if loosening else "拧紧", screw.label],
				})

	# 4) Installed component mount fasteners (cooler, gpu, psu, fan)
	for id: StringName in _session.tools.mount_fasteners:
		if not _workbench.installed.has(id):
			continue
		var label: String = _workbench.parts[id].label
		for entry: Fasteners.Fastener in _session.tools.mount_fasteners[id]:
			if not is_instance_valid(entry.anchor):
				continue
			var done := entry.complete()
			var gpu_can_loosen: bool = (id == &"gpu" and done and not _workbench.connected.has(&"gpu"))
			var name := "%s螺丝 %d" % [label, entry.index + 1]
			if with_driver:
				list.append({
					"kind": &"drive_screw",
					"screw_system": &"fastener",
					"fastener": entry,
					"default_dir": 1.0 if done else -1.0,
					"need_action": not done,
					"name": name,
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.012,
					"min_px": 28.0,
					"max_px": 58.0,
					"priority": 4 if (not done or gpu_can_loosen) else 2,
					"is_destination": not done,
					"focus_dist": 0.28,
					"prompt": _screw_prompt(name, entry.depth / maxf(0.0001, entry.travel), not done, done),
				})
			elif not done:
				list.append({
					"kind": &"blocked",
					"pos": entry.contact_point(),
					"normal": entry.outward(),
					"hit_radius": 0.010,
					"min_px": 22.0,
					"max_px": 44.0,
					"priority": 3,
					"focus_dist": 0.28,
					"prompt": "%s（需先左键拿起十字螺丝刀）" % name,
					"message": "先左键拿起十字螺丝刀，再按住左键拧紧%s。" % name,
				})


func _screw_prompt(screw_name: String, ratio: float, needed: bool, wants_loosen: bool) -> String:
	var pct := roundi(clampf(ratio, 0.0, 1.0) * 100.0)
	if not needed:
		return "%s（已就位 · [按住左键/Shift+左键] 反向拧动 · [右键] 放下螺丝刀）" % screw_name
	if wants_loosen:
		return "[按住左键] 拧松 %s（%d%%） · [Shift+左键] 反向" % [screw_name, pct]
	return "[按住左键] 拧紧 %s（%d%%） · [Shift+左键] 反向" % [screw_name, pct]


func _screw_progress_text(target: Dictionary) -> String:
	match target.get("screw_system"):
		&"fastener", &"m2_cover":
			var f: Fasteners.Fastener = target.fastener
			return "（%d%%）" % roundi(clampf(f.depth / maxf(0.0001, f.travel), 0.0, 1.0) * 100.0)
		&"cooler_kit":
			var p = target.piece
			return "（%d%%）" % roundi(clampf(p.turn / CoolerMount.TURN_REQUIRED, 0.0, 1.0) * 100.0)
	return ""


func _pick_hotspot(list: Array[Dictionary]) -> Dictionary:
	var cam := _viewport.get_camera_3d()
	if cam == null or list.is_empty():
		return {}
	var vp_rect := _viewport.get_visible_rect()
	if not vp_rect.has_point(_pointer) or _viewport.gui_get_hovered_control() != null:
		return {}

	var ray_o := cam.project_ray_origin(_pointer)
	var ray_d := cam.project_ray_normal(_pointer)
	var tan_half := tan(deg_to_rad(cam.fov * 0.5))
	var best: Dictionary = {}
	var best_prio := -999
	var best_score := INF

	for h in list:
		var pos: Vector3 = h.pos
		if cam.is_position_behind(pos):
			continue
		var screen_pt := cam.unproject_position(pos)
		var screen_dist := screen_pt.distance_to(_pointer)
		var cam_dist := cam.global_position.distance_to(pos)
		var proj_px: float = (float(h.get("hit_radius", 0.02)) / maxf(0.05, cam_dist * tan_half)) * (vp_rect.size.y * 0.5)
		var radius_px := clampf(proj_px, float(h.get("min_px", 26.0)), float(h.get("max_px", 72.0)))

		var box_hit := false
		if h.has("model") and h.has("box_size"):
			box_hit = _ray_hits_node_box(ray_o, ray_d, h.model as Node3D, h.box_size as Vector3)

		if not box_hit and screen_dist > radius_px:
			continue

		var prio: int = int(h.get("priority", 1))
		var score := screen_dist * 0.65 if box_hit else screen_dist
		if prio > best_prio or (prio == best_prio and score < best_score):
			best_prio = prio
			best_score = score
			best = h
	return best


func _ray_hits_node_box(ray_o: Vector3, ray_d: Vector3, node: Node3D, size: Vector3) -> bool:
	if not is_instance_valid(node):
		return false
	var inv := node.global_transform.affine_inverse()
	var lo := inv * ray_o
	var ld := inv.basis * ray_d
	var half := size * 0.52
	var aabb := AABB(-half, half * 2.0)
	return aabb.intersects_ray(lo, ld) != null


func _cooler_slot_open(cm: Node3D, piece, slot: int) -> bool:
	for other in cm._pieces:
		if other != piece and other.kind == piece.kind and other.slot == slot:
			return false
	return true


func _m2_screws_free(m2: Node3D) -> bool:
	for s in m2.screws:
		if s.depth > 0.00001:
			return false
	return true


# =============================================================================
# Idle / Carry Hand Tracking (Smooth visual hands following cursor)
# =============================================================================

func _update_idle_or_carry(delta: float) -> void:
	var alpha := clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0)
	var cam := _viewport.get_camera_3d()

	# Carrying a PC part (single or dual hand)
	if _session.part_id != &"" and is_instance_valid(_session.item):
		var target_item := _desired_carry_part_pose(cam)
		_set_part_hand_poses(target_item, alpha)
		return

	# Carrying a cable plug
	if _session.cable_id != &"" and is_instance_valid(_session.item):
		var target_pos := _project_cursor(cam, 0.96)
		if not _hover.is_empty() and _hover.get("kind") == &"connect_cable":
			var socket: Vector3 = _hover.pos
			# Let the plug follow the mouse across the socket face until the click
			# starts the existing alignment and press sequence. A player can pause
			# at any offset to inspect the local guide, even in the overview.
			var offset := _project_cursor(cam, socket.y) - socket
			target_pos = socket + offset.limit_length(0.033) + Vector3.UP * 0.022
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(_cable_palm_basis, target_pos), alpha)
		return

	# Carrying a board screw
	if _session.tools.held_screws.has(1):
		var target_pos := _project_cursor(cam, 0.94)
		if not _hover.is_empty() and _hover.get("kind") == &"seat_board_screw":
			target_pos = _hover.pos + (_hover.normal as Vector3) * 0.018
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, target_pos), alpha)
		return

	# Carrying M.2 cover
	var m2: Node3D = _session.controls.m2_cover
	if m2._grip_hand == 1:
		var cover_pose := Transform3D(Basis.IDENTITY, _project_cursor(cam, 0.96))
		if not _hover.is_empty() and _hover.get("kind") == &"park_m2_cover":
			cover_pose = m2.tray_pose().translated(Vector3.UP * 0.016)
		elif not _hover.is_empty() and _hover.get("kind") == &"refit_m2_cover":
			cover_pose = m2.seat_pose().translated(Vector3.UP * 0.016)
		var hand_goal: Transform3D = cover_pose * m2._offset.affine_inverse()
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(hand_goal, alpha)
		return

	# Carrying a cooler mount kit piece
	var cm: Node3D = _session.controls.cooler_mount
	if cm.occupied(1):
		var hold = cm._holds[1]
		var piece_pose := Transform3D(Basis.IDENTITY, _project_cursor(cam, 0.95))
		if not _hover.is_empty() and _hover.get("kind") == &"park_cooler_piece":
			piece_pose = Transform3D(Basis.IDENTITY, _hover.pos + Vector3.UP * 0.018)
		elif not _hover.is_empty() and _hover.get("kind") == &"place_cooler_piece":
			piece_pose = Transform3D(Basis.IDENTITY, _hover.pos + Vector3.UP * 0.018)
		var hand_goal: Transform3D = piece_pose * hold.offset.affine_inverse()
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(hand_goal, alpha)
		return

	# Holding thermal paste syringe
	if _session.controls.paste_in_hand():
		var tip_goal := _project_cursor(cam, 0.96) + Vector3.UP * 0.044
		if not _hover.is_empty() and _hover.get("kind") == &"apply_paste":
			tip_goal = _hover.pos + Vector3.UP * 0.052
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, tip_goal), alpha)
		return

	# Holding screwdriver
	if _session.tools.driver_hand == 1:
		var driver_goal := Transform3D(_basis_with_z(Vector3.UP, DRIVER_NEUTRAL_ROLL), _project_cursor(cam, 0.98) + Vector3.UP * (-Fasteners.DRIVER_TIP_OFFSET.z))
		if not _hover.is_empty() and _hover.get("kind") == &"drive_screw":
			var outward: Vector3 = _hover.normal
			var basis := _basis_with_z(outward, DRIVER_NEUTRAL_ROLL + _drive_roll)
			driver_goal = Transform3D(basis, _hover.pos + outward * (-Fasteners.DRIVER_TIP_OFFSET.z + 0.014))
		_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
		_hands[1].palm = _hands[1].palm.interpolate_with(driver_goal, alpha)
		return

	# Empty-handed: keep left hand parked, gently hover right hand near hovered item
	_hands[0].palm = _hands[0].palm.interpolate_with(PARK_LEFT, alpha)
	if not _hover.is_empty():
		var hover_normal: Vector3 = _hover.get("normal", Vector3.UP)
		var hover_pose := Transform3D(_basis_with_z(hover_normal, 0.0), _hover.pos + hover_normal * 0.032)
		_hands[1].palm = _hands[1].palm.interpolate_with(hover_pose, alpha)
	else:
		var idle_pos := _project_cursor(cam, 0.94)
		_hands[1].palm = _hands[1].palm.interpolate_with(Transform3D(REST_BASIS, idle_pos), alpha)


func _desired_carry_part_pose(cam: Camera3D) -> Transform3D:
	var mount: Transform3D = _session.mount_pose()
	if not _hover.is_empty() and _hover.get("kind") == &"install_part":
		var axis: Vector3 = (mount.basis * (_session.profile.axis as Vector3)).normalized()
		if _session.part_id == &"psu":
			return _session.item.global_transform
		return Transform3D(_session.item.global_basis, mount.origin + axis * (float(_session.profile.travel) + 0.065))
	var half_y: float = (_workbench.parts[_session.part_id].size as Vector3).y * 0.5
	var pos := _project_cursor(cam, 0.96 + half_y)
	return Transform3D(_session.item.global_basis, pos)


func _set_part_hand_poses(item_pose: Transform3D, alpha: float) -> void:
	var p: int = _session.primary
	var s: int = _session.secondary
	if p < 0:
		return
	var p_goal: Transform3D = item_pose * _session.hold_offset.affine_inverse()
	if s >= 0:
		var s_goal: Transform3D = _session.grip_target(item_pose, _session.secondary_pad)
		if alpha >= 1.0:
			_hands[p].palm = p_goal
			_hands[s].palm = s_goal
		else:
			# Interpolate via item pose so dual-hand rigid distance NEVER drifts!
			var cur_item: Transform3D = _hands[p].palm * _session.hold_offset
			var next_item: Transform3D = cur_item.interpolate_with(item_pose, alpha)
			var next_p: Transform3D = next_item * _session.hold_offset.affine_inverse()
			_hands[p].palm = next_p
			_hands[s].palm = _session.grip_target(next_item, _session.secondary_pad)
	else:
		var other := 1 - p
		_hands[p].palm = p_goal if alpha >= 1.0 else _hands[p].palm.interpolate_with(p_goal, alpha)
		var park := PARK_LEFT if other == 0 else PARK_RIGHT
		_hands[other].palm = park if alpha >= 1.0 else _hands[other].palm.interpolate_with(park, alpha)


func _project_cursor(cam: Camera3D, height: float) -> Vector3:
	if cam == null:
		return Vector3(-0.18, height, 0.0)
	var plane := Plane(Vector3.UP, height)
	var hit = plane.intersects_ray(cam.project_ray_origin(_pointer), cam.project_ray_normal(_pointer))
	if hit is Vector3:
		return (hit as Vector3).clamp(Vector3(-1.10, height, -0.52), Vector3(0.82, height, 0.52))
	return Vector3(-0.18, height, 0.0)


# =============================================================================
# Continuous Screwdriver Turning
# =============================================================================

func _begin_driving(target: Dictionary, shift_pressed: bool) -> void:
	if _session.tools.driver_hand != 1:
		return
	_driving = true
	_drive_target = target
	_drive_dir = float(target.get("default_dir", -1.0))
	if shift_pressed:
		_drive_dir = -_drive_dir
	_drive_engaged = false


func _stop_driving() -> void:
	if not _driving:
		return
	_driving = false
	_drive_target = {}
	_drive_returning = false
	_drive_engaged = false
	if _hands.size() == 2:
		_hands[1].press = false


func _step_driving(delta: float) -> void:
	if not _lmb_down or _session.tools.driver_hand != 1 or _drive_target.is_empty():
		_stop_driving()
		return

	var contact_pt := Vector3.ZERO
	var outward := Vector3.UP
	var finished := false
	match _drive_target.get("screw_system"):
		&"fastener":
			var f: Fasteners.Fastener = _drive_target.fastener
			if not is_instance_valid(f.anchor):
				_stop_driving()
				return
			contact_pt = f.contact_point()
			outward = f.outward()
			finished = f.complete() if _drive_dir < 0.0 else is_zero_approx(f.depth)
		&"m2_cover":
			var f: Fasteners.Fastener = _drive_target.fastener
			contact_pt = f.contact_point()
			outward = f.outward()
			finished = f.complete() if _drive_dir < 0.0 else is_zero_approx(f.depth)
		&"cooler_kit":
			var piece = _drive_target.piece
			var cm: Node3D = _session.controls.cooler_mount
			if piece.state != CoolerMount.State.ON_BOARD:
				_stop_driving()
				return
			contact_pt = cm._board_pose(piece).origin
			outward = cm._board.global_basis.y.normalized()
			finished = piece.state != CoolerMount.State.ON_BOARD

	if finished:
		_stop_driving()
		return

	if not _drive_engaged:
		# Snap cleanly onto screw head with press = true so session locks contact on first tick
		_drive_engaged = true
		var b := _basis_with_z(outward, DRIVER_NEUTRAL_ROLL + _drive_roll)
		_hands[1].palm = Transform3D(b, contact_pt + outward * (-Fasteners.DRIVER_TIP_OFFSET.z))
		_hands[1].set_buttons(Btn.GRIP | Btn.PRESS)
		return

	# Apply torque over a comfortable quarter-turn. Lift the Phillips bit clear
	# of the recess while the wrist returns, then re-seat for the next stroke.
	var turning_back := _drive_returning
	var limit := _drive_dir * DRIVER_HALF_STROKE * (-1.0 if turning_back else 1.0)
	var angular_speed := deg_to_rad(420.0 if turning_back else 330.0)
	_drive_roll = move_toward(_drive_roll, limit, minf(angular_speed * delta, deg_to_rad(24.0)))
	var basis := _basis_with_z(outward, DRIVER_NEUTRAL_ROLL + _drive_roll)
	var lift := 0.003 if turning_back else 0.0
	_hands[1].palm = Transform3D(basis, contact_pt + outward * (lift - Fasteners.DRIVER_TIP_OFFSET.z))
	_hands[1].set_buttons(Btn.GRIP if turning_back else Btn.GRIP | Btn.PRESS)
	if is_equal_approx(_drive_roll, limit):
		_drive_returning = not turning_back
		if turning_back:
			_drive_engaged = false


# =============================================================================
# Sequenced Choreography Queue Engine
# =============================================================================

func _push_step(left: Transform3D, lb: int, right: Transform3D, rb: int, duration := 0.08, hold_frames := 1, label := "") -> void:
	_queue.append({
		"left": left,
		"lb": lb,
		"right": right,
		"rb": rb,
		"duration": duration,
		"hold_frames": hold_frames,
		"label": label,
	})


func _push_part_step(item_pose: Transform3D, primary_btn: int, secondary_btn: int, duration := 0.08, hold_frames := 1, label := "") -> void:
	_queue.append({
		"part_pose": item_pose,
		"pb": primary_btn,
		"sb": secondary_btn,
		"duration": duration,
		"hold_frames": hold_frames,
		"label": label,
	})


func _step_queue(delta: float) -> void:
	if _active_step.is_empty():
		if _queue.is_empty():
			return
		_active_step = _queue.pop_front()
		if _active_step.has("part_pose"):
			if _session.part_id == &"" or _session.primary < 0:
				_active_step = {}
				_queue.clear()
				return
			var p: int = _session.primary
			var s: int = _session.secondary
			var target_item: Transform3D = _active_step.part_pose
			var p_pose: Transform3D = target_item * _session.hold_offset.affine_inverse()
			var s_pose: Transform3D = _session.grip_target(target_item, _session.secondary_pad) if s >= 0 else (PARK_LEFT if p == 1 else PARK_RIGHT)
			if p == 0:
				_active_step["left"] = p_pose
				_active_step["lb"] = _active_step.pb
				_active_step["right"] = s_pose
				_active_step["rb"] = _active_step.sb if s >= 0 else Btn.NONE
			else:
				_active_step["left"] = s_pose
				_active_step["lb"] = _active_step.sb if s >= 0 else Btn.NONE
				_active_step["right"] = p_pose
				_active_step["rb"] = _active_step.pb
			_active_step["is_dual_part"] = (s >= 0)
			_active_step["start_item"] = _hands[p].palm * _session.hold_offset
		_step_start_left = _hands[0].palm
		_step_start_right = _hands[1].palm
		_step_elapsed = 0.0
		_step_held = 0

	var duration: float = float(_active_step.get("duration", 0.0))
	_step_elapsed += delta
	var t := 1.0 if duration <= 0.0001 else clampf(_step_elapsed / duration, 0.0, 1.0)
	var ease_t := t * t * (3.0 - 2.0 * t)

	if _active_step.get("is_dual_part", false) and _session.primary >= 0 and _session.secondary >= 0:
		var start_item: Transform3D = _active_step.start_item
		var goal_item: Transform3D = _active_step.part_pose
		var cur_item: Transform3D = start_item.interpolate_with(goal_item, ease_t)
		var p_pose: Transform3D = cur_item * _session.hold_offset.affine_inverse()
		var s_pose: Transform3D = _session.grip_target(cur_item, _session.secondary_pad)
		if _session.primary == 0:
			_hands[0].palm = p_pose
			_hands[1].palm = s_pose
		else:
			_hands[1].palm = p_pose
			_hands[0].palm = s_pose
	else:
		_hands[0].palm = _step_start_left.interpolate_with(_active_step.left, ease_t)
		_hands[1].palm = _step_start_right.interpolate_with(_active_step.right, ease_t)

	_hands[0].set_buttons(int(_active_step.lb))
	_hands[1].set_buttons(int(_active_step.rb))

	if t >= 1.0:
		_step_held += 1
		if _step_held >= int(_active_step.get("hold_frames", 1)):
			_active_step = {}


# =============================================================================
# Concrete Action Choreographies (All 18 Precision Mechanics)
# =============================================================================

func _queue_release_all() -> void:
	_stop_driving()
	_queue.clear()
	_active_step = {}
	# If holding screwdriver, drop it cleanly back onto desk rest area
	if _session.tools.driver_hand == 1:
		var rest := _driver_pickup_pose(_session.tools.driver_rest)
		_push_step(PARK_LEFT, Btn.NONE, rest.translated(Vector3.UP * 0.14), Btn.GRIP, 0.18, 1, "放回十字螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, rest, Btn.GRIP, 0.17, 1, "放回十字螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, rest, Btn.NONE, 0.0, 1, "放回十字螺丝刀...")
		_push_step(PARK_LEFT, Btn.NONE, rest.translated(Vector3.UP * 0.04), Btn.NONE, 0.06, 1)
		return
	_push_step(_hands[0].palm, Btn.NONE, _hands[1].palm, Btn.NONE, 0.0, 2, "已松手")
	_push_step(PARK_LEFT, Btn.NONE, _hands[1].palm.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1)


func _queue_power() -> void:
	var p: Vector3 = _workbench.power_light.global_position + Vector3.RIGHT * 0.001
	var b := _basis_with_z(Vector3.RIGHT, 0.0)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.RIGHT * 0.025), Btn.NONE, 0.08, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p), Btn.NONE, 0.03, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p), Btn.PRESS, 0.0, 1, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.LEFT * 0.004), Btn.PRESS, 0.04, 2, "按下开机键...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(b, p + Vector3.RIGHT * 0.025), Btn.NONE, 0.06, 1)


func _driver_pickup_pose(rest: Transform3D) -> Transform3D:
	# Approach the horizontal handle from above, with its bit still on the mat.
	return Transform3D(Basis.looking_at(-rest.basis.z, Vector3.UP), rest.origin)


func _queue_pick_driver() -> void:
	var grab := _driver_pickup_pose(_session.tools.driver.global_transform)
	var lifted := grab.translated(Vector3.UP * 0.14)
	_drive_roll = 0.0
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.05), Btn.NONE, 0.10, 1, "拿起十字螺丝刀...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.06, 1, "拿起十字螺丝刀...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.GRIP, 0.0, 1, "拿起十字螺丝刀...")
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.GRIP, 0.15, 1)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(_basis_with_z(Vector3.UP, DRIVER_NEUTRAL_ROLL), lifted.origin), Btn.GRIP, 0.20, 1)


func _queue_pick_paste() -> void:
	var grab: Transform3D = _session.controls.paste_tool.global_transform
	var lifted := grab.translated(Vector3.UP * 0.075)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, "拿起硅脂针管...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.04, 1)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.GRIP, 0.0, 6)
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.GRIP, 0.14, 1)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, lifted.origin), Btn.GRIP, 0.16, 1)


func _queue_apply_paste(site_index: int) -> void:
	var cpu: Node3D = _workbench.slot_nodes[&"cpu"].model
	var site: Vector3 = _session.controls.PASTE_SITES[site_index]
	var tip_target := cpu.to_global(site + Vector3.UP * 0.004)
	var hand_pos := tip_target + Vector3.UP * 0.044
	var above := Transform3D(REST_BASIS, hand_pos + Vector3.UP * 0.014)
	var contact := Transform3D(REST_BASIS, hand_pos)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.06, 1, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, contact, Btn.GRIP, 0.04, 1, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, contact, Btn.GRIP | Btn.PRESS, 0.0, 2, "点涂硅脂...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.05, 1)


func _queue_pick_board_screw(screw: BoardScrew) -> void:
	if not is_instance_valid(screw):
		return
	var head := screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
	var grab := Transform3D(REST_BASIS, head)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, "捏起主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.05), Btn.PINCH, 0.06, 1)


func _queue_seat_board_screw(hole_index: int) -> void:
	var hole: Node3D = _workbench.screw_targets[hole_index]
	var outward := hole.global_basis.y.normalized()
	var basis := _basis_with_z(outward, 0.0)
	var above := Transform3D(basis, hole.global_position + outward * 0.020)
	var seat := Transform3D(basis, hole.global_position + outward * 0.006)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.07, 1, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.05, 1, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.05, 1)


func _queue_am5_latch() -> void:
	var tip: Vector3 = _session.controls.lever_tip()
	var latch: Node3D = _workbench.latch_target
	var grab := Transform3D(REST_BASIS, tip)
	if not _workbench.cpu_latch_open:
		var unhook := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(-0.006, 0.0, 0.0))
		var lifted := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(-0.006, 0.018, 0.0))
		_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, unhook, Btn.PINCH, 0.06, 2, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.PINCH, 0.10, 2, "打开 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, lifted.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1)
	else:
		var pushed := Transform3D(REST_BASIS, tip + latch.global_basis * Vector3(0.002, -0.016, 0.0))
		_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, pushed, Btn.PINCH, 0.10, 2, "扣紧 AM5 压杆...")
		_push_step(PARK_LEFT, Btn.NONE, pushed.translated(Vector3.UP * 0.03), Btn.NONE, 0.05, 1)


func _queue_dimm_clip(_id: StringName, clip: Node3D, side: float = 1.0) -> void:
	if not is_instance_valid(clip):
		return
	var tip_pos := clip.to_global(Vector3(0.0, 0.0055, 0.0))
	var start := Transform3D(REST_BASIS, tip_pos)
	var pushed := Transform3D(REST_BASIS, tip_pos + clip.global_basis * Vector3(0.0, 0.0, side * 0.009))
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, "掰开 DIMM 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.NONE, 0.03, 1, "掰开 DIMM 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.PINCH, 0.0, 1, "掰开 DIMM 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, pushed, Btn.PINCH, 0.06, 2, "掰开 DIMM 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, pushed.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1)


func _queue_pcie_clip() -> void:
	var latch: Vector3 = _session.controls.gpu_latch_position()
	var start := Transform3D(REST_BASIS, latch)
	var pressed := Transform3D(REST_BASIS, latch + Vector3(0.003, -0.006, 0.0))
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, "打开 PCI_E1 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.NONE, 0.03, 1, "打开 PCI_E1 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, start, Btn.PRESS, 0.0, 1, "打开 PCI_E1 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, pressed, Btn.PRESS, 0.06, 2, "打开 PCI_E1 卡扣...")
	_push_step(PARK_LEFT, Btn.NONE, start.translated(Vector3.UP * 0.025), Btn.NONE, 0.05, 1)


# =============================================================================
# Precision Backpack (Batch Grab & Fast Placement of Screws / Small Fasteners)
# =============================================================================

func bag_is_empty() -> bool:
	return _bag_board_screws.is_empty() and _bag_cooler_pieces.is_empty()


func bag_total_count() -> int:
	return _bag_board_screws.size() + _bag_cooler_pieces.size()


func bag_summary_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if not _bag_board_screws.is_empty():
		lines.append("▸ 主板螺丝 #6-32  ×%d" % _bag_board_screws.size())
	for kind in [CoolerMount.Kind.STOCK_SCREW, CoolerMount.Kind.SPACER, CoolerMount.Kind.KIT_SCREW]:
		var n := _count_bag_cooler_kind(kind)
		if n > 0:
			lines.append("▸ %s  ×%d" % [_cooler_kind_name(kind), n])
	return lines


func _cooler_kind_name(kind: int) -> String:
	match kind:
		CoolerMount.Kind.STOCK_SCREW: return "AM5 原厂螺钉"
		CoolerMount.Kind.SPACER: return "AM5 灰色隔柱"
		CoolerMount.Kind.KIT_SCREW: return "扣具长螺钉"
		CoolerMount.Kind.STOCK_RAIL: return "原厂塑料支架"
		CoolerMount.Kind.BRIDGE: return "安装桥"
	return "扣具零件"


func _count_pickable_cooler_kind(cm: Node3D, kind: int) -> int:
	var n := 0
	for p in cm._pieces:
		if p.kind == kind and cm._can_pick(p):
			n += 1
	return n


func _count_bag_cooler_kind(kind: int) -> int:
	var n := 0
	for p in _bag_cooler_pieces:
		if p.kind == kind:
			n += 1
	return n


func _peek_bag_cooler_kind(kind: int):
	for p in _bag_cooler_pieces:
		if p.kind == kind:
			return p
	return null


func _pop_bag_cooler_kind(kind: int):
	for i in range(_bag_cooler_pieces.size() - 1, -1, -1):
		if _bag_cooler_pieces[i].kind == kind:
			var p = _bag_cooler_pieces[i]
			_bag_cooler_pieces.remove_at(i)
			return p
	return null


func _bag_board_screws_action(grab_all: bool) -> void:
	var taken := 0
	for s: BoardScrew in _workbench.screw_instances:
		if s.definition_id != BoardScrew.DEFINITION_ID or s.state != BoardScrew.State.TRAY:
			continue
		if _session.tools.held_screws.values().has(s):
			continue
		s.store()
		_bag_board_screws.append(s)
		taken += 1
		if not grab_all:
			break
	if taken <= 0:
		return
	_workbench.refresh_parts()
	var total := _bag_board_screws.size()
	if _workbench.installed.has(&"board"):
		_session.call(&"say", "已将 %d 颗主板螺丝 #6-32 装入背包（共 %d 颗）。直接点击主板空孔放入。" % [taken, total])
	else:
		_session.call(&"say", "已将 %d 颗主板螺丝 #6-32 装入背包（共 %d 颗）。主板入箱后可直接点击空孔放入。" % [taken, total])


func _bag_cooler_pieces_action(clicked_piece, grab_all: bool) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var kind: int = clicked_piece.kind
	var taken := 0
	if not grab_all:
		if cm.store_to_bag(clicked_piece):
			_bag_cooler_pieces.append(clicked_piece)
			taken = 1
	else:
		for p in cm._pieces:
			if p.kind == kind and cm.store_to_bag(p):
				_bag_cooler_pieces.append(p)
				taken += 1
	if taken <= 0:
		return
	var kind_name := _cooler_kind_name(kind)
	var total := _count_bag_cooler_kind(kind)
	if kind == CoolerMount.Kind.STOCK_SCREW:
		_session.call(&"say", "已将 %d 颗%s装入背包（共 %d 颗）。点击收纳托盘空槽放入。" % [taken, kind_name, total])
	else:
		_session.call(&"say", "已将 %d 个%s装入背包（共 %d 个）。直接点击主板安装孔放入。" % [taken, kind_name, total])


func return_one_from_bag() -> void:
	if is_busy() or _driving:
		return
	if not _bag_cooler_pieces.is_empty():
		var piece = _bag_cooler_pieces.pop_back()
		_session.controls.cooler_mount.return_from_bag(piece)
		_session.call(&"say", "已从背包放回 1 件 %s。" % piece.label)
		return
	if not _bag_board_screws.is_empty():
		var screw: BoardScrew = _bag_board_screws.pop_back()
		screw.reset_to_tray()
		_workbench.refresh_parts()
		_session.call(&"say", "已从背包放回主板螺丝 #%02d（背包余 %d 颗）。" % [screw.serial, _bag_board_screws.size()])


func return_all_from_bag() -> void:
	if is_busy() or _driving or bag_is_empty():
		return
	var count := bag_total_count()
	_restore_all_bag_items()
	_session.call(&"say", "已将背包中的全部 %d 件螺丝/小件放回原位。" % count)


func _restore_all_bag_items() -> void:
	if not _bag_board_screws.is_empty():
		for screw: BoardScrew in _bag_board_screws:
			if is_instance_valid(screw) and screw.state == BoardScrew.State.STORED:
				screw.reset_to_tray()
		_bag_board_screws.clear()
		if is_instance_valid(_workbench):
			_workbench.refresh_parts()
	if not _bag_cooler_pieces.is_empty():
		var cm: Node3D = _session.controls.cooler_mount if (is_instance_valid(_session) and is_instance_valid(_session.controls)) else null
		for piece in _bag_cooler_pieces:
			if cm != null:
				cm.return_from_bag(piece)
		_bag_cooler_pieces.clear()


func _queue_seat_board_screw_from_bag(hole_index: int) -> void:
	if _bag_board_screws.is_empty():
		return
	var screw: BoardScrew = _bag_board_screws.pop_back()
	var hole: Node3D = _workbench.screw_targets[hole_index]
	var outward := hole.global_basis.y.normalized()
	var basis := _basis_with_z(outward, 0.0)
	var spawn_pos := hole.global_position + outward * 0.016
	screw.state = BoardScrew.State.TRAY
	screw.global_transform = Transform3D(Basis.IDENTITY, spawn_pos)
	screw.show()
	var grab_pos := screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
	var grab := Transform3D(basis, grab_pos)
	var seat := Transform3D(basis, hole.global_position + outward * 0.006)
	var above := Transform3D(basis, hole.global_position + outward * 0.024)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 1, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "从背包放入主板螺丝...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.04, 1)


func _queue_park_cooler_from_bag(slot: int) -> void:
	var piece = _pop_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW)
	if piece == null:
		return
	var cm: Node3D = _session.controls.cooler_mount
	var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
	var above := Transform3D(Basis.IDENTITY, target_pos + Vector3.UP * 0.016)
	var seat := Transform3D(Basis.IDENTITY, target_pos)
	if not cm.begin_hand_from_bag(1, piece, above):
		_bag_cooler_pieces.append(piece)
		return
	_hands[1].palm = above
	_hands[1].set_buttons(Btn.PINCH)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.03, 1, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 2, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "从背包收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.04, 1)


func _queue_place_cooler_from_bag(kind: int, hole: int) -> void:
	var piece = _pop_bag_cooler_kind(kind)
	if piece == null:
		return
	var cm: Node3D = _session.controls.cooler_mount
	var y_h: float = CoolerMount.KIT_HEAD_Y if kind == CoolerMount.Kind.KIT_SCREW else 0.0
	var target_pose: Transform3D = cm._board.global_transform * Transform3D(Basis.IDENTITY, cm._hole_position(hole, y_h))
	var approach := target_pose.translated_local(Vector3.UP * 0.011)
	if not cm.begin_hand_from_bag(1, piece, approach):
		_bag_cooler_pieces.append(piece)
		return
	_hands[1].palm = approach
	_hands[1].set_buttons(Btn.PINCH)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.PINCH, 0.04, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, target_pose, Btn.PINCH, 0.06, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, target_pose, Btn.NONE, 0.0, 2, "从背包放入 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.04, 1)


func _queue_m2_lock() -> void:
	var lock: Vector3 = _workbench.ssd_lock.global_position
	var ssd_model: Node3D = _workbench.slot_nodes[&"ssd"].model
	var tail: Vector3 = ssd_model.to_global(Vector3(0.035, 0.002, 0.0))
	var left_tail := Transform3D(REST_BASIS, tail)
	var r_start := Transform3D(REST_BASIS, lock + Vector3.RIGHT * 0.008)
	_push_step(left_tail.translated(Vector3.UP * 0.02), Btn.NONE, r_start.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "锁紧 M.2 尾端...")
	_push_step(left_tail, Btn.PRESS, r_start, Btn.NONE, 0.03, 1, "锁紧 M.2 尾端...")
	_push_step(left_tail, Btn.PRESS, r_start, Btn.PINCH, 0.0, 1, "锁紧 M.2 尾端...")
	# Smooth arc around lock center (0 -> PI/2, angle >= 1.22 rad)
	for i in range(1, 7):
		var a := (PI * 0.52) * float(i) / 6.0
		var pt := lock + Vector3(cos(a), 0.0, -sin(a)) * 0.008
		_push_step(left_tail, Btn.PRESS, Transform3D(REST_BASIS, pt), Btn.PINCH, 0.025, 1, "锁紧 M.2 尾端...")
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, lock + Vector3.UP * 0.03), Btn.NONE, 0.06, 1)


func _queue_peel_m2_film() -> void:
	var m2: Node3D = _session.controls.m2_cover
	var tab: Vector3 = m2.liner_tab.global_position
	var tray: Transform3D = m2.tray_pose()
	var grab := Transform3D(REST_BASIS, tab)
	var lifted := Transform3D(REST_BASIS, tab - tray.basis.y * 0.007)
	var pulled := Transform3D(REST_BASIS, tab - tray.basis.y * 0.008 + tray.basis.x * 0.072)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 1, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, lifted, Btn.PINCH, 0.06, 2, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.PINCH, 0.22, 2, "揭除蓝色离型膜...")
	_push_step(PARK_LEFT, Btn.NONE, pulled.translated(Vector3.UP * 0.03), Btn.NONE, 0.05, 1)


func _queue_pick_m2_cover() -> void:
	var m2: Node3D = _session.controls.m2_cover
	var cover_pose: Transform3D = m2.cover.global_transform
	var lift_pose := cover_pose.translated(cover_pose.basis.y * 0.018)
	if m2._location == M2Cover.Location.TRAY:
		lift_pose = cover_pose.translated(Vector3.UP * 0.025)
	_push_step(PARK_LEFT, Btn.NONE, cover_pose.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, cover_pose, Btn.NONE, 0.03, 1, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, cover_pose, Btn.GRIP, 0.0, 2, "拿起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, lift_pose, Btn.GRIP, 0.08, 2, "拿起 M.2 散热盖...")


func _queue_park_m2_cover() -> void:
	var m2: Node3D = _session.controls.m2_cover
	var offset_inv: Transform3D = m2._offset.affine_inverse()
	var tray: Transform3D = m2.tray_pose()
	var above := tray.translated(Vector3.UP * 0.022) * offset_inv
	var seat := tray * offset_inv
	if not m2._lifted:
		var lift: Transform3D = m2.seat_pose().translated_local(Vector3.UP * 0.016) * offset_inv
		_push_step(PARK_LEFT, Btn.NONE, lift, Btn.GRIP, 0.08, 2, "竖直提起 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.GRIP, 0.14, 1, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.GRIP, 0.08, 2, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "翻面停放 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.06, 1)


func _queue_refit_m2_cover() -> void:
	var m2: Node3D = _session.controls.m2_cover
	var offset_inv: Transform3D = m2._offset.affine_inverse()
	var seat_pose: Transform3D = m2.seat_pose()
	var approach := seat_pose.translated_local(Vector3.UP * 0.010) * offset_inv
	var seat := seat_pose * offset_inv
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.GRIP, 0.14, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.GRIP, 0.08, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "对孔装回 M.2 散热盖...")
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.06, 1)


func _queue_pick_cooler_piece(piece) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var pose: Transform3D = piece.model.global_transform
	var lift := pose.translated(Vector3.UP * 0.016)
	_push_step(PARK_LEFT, Btn.NONE, pose.translated(Vector3.UP * 0.02), Btn.NONE, 0.05, 1, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, pose, Btn.NONE, 0.03, 1, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, pose, btn, 0.0, 2, "拿起 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, lift, btn, 0.08, 2, "拿起 %s..." % piece.label)


func _queue_park_cooler_piece(piece, slot: int) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var hold = cm._holds[1]
	if hold == null:
		return
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var offset_inv: Transform3D = hold.offset.affine_inverse()
	if not hold.lifted:
		var home: Transform3D = cm._board_pose(piece)
		var lift := home.translated(home.basis.y * 0.015) * offset_inv
		_push_step(PARK_LEFT, Btn.NONE, lift, btn, 0.07, 2, "竖直取下 %s..." % piece.label)
	var target_pos: Vector3 = cm._tray.to_global(cm._slot_point(piece.kind, slot))
	var target_pose := Transform3D(Basis.IDENTITY, target_pos)
	var above := target_pose.translated(Vector3.UP * 0.020) * offset_inv
	var seat := target_pose * offset_inv
	_push_step(PARK_LEFT, Btn.NONE, above, btn, 0.12, 1, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, btn, 0.06, 2, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "收纳 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.NONE, 0.05, 1)


func _queue_place_cooler_piece(piece, hole: int) -> void:
	var cm: Node3D = _session.controls.cooler_mount
	var hold = cm._holds[1]
	if hold == null:
		return
	var btn := Btn.GRIP if cm._uses_grip(piece) else Btn.PINCH
	var offset_inv: Transform3D = hold.offset.affine_inverse()
	var target_pose: Transform3D
	if piece.kind == CoolerMount.Kind.BRIDGE:
		target_pose = cm._board_pose(piece)
	else:
		var y_h: float = CoolerMount.KIT_HEAD_Y if piece.kind == CoolerMount.Kind.KIT_SCREW else 0.0
		target_pose = cm._board.global_transform * Transform3D(Basis.IDENTITY, cm._hole_position(hole, y_h))
	var approach := target_pose.translated_local(Vector3.UP * 0.010) * offset_inv
	var seat := target_pose * offset_inv
	_push_step(PARK_LEFT, Btn.NONE, approach, btn, 0.12, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, btn, 0.07, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.0, 2, "安装 %s..." % piece.label)
	_push_step(PARK_LEFT, Btn.NONE, approach, Btn.NONE, 0.05, 1)


func _queue_pick_part(id: StringName) -> void:
	var visual: Node3D = _workbench.source_nodes[id].model
	var pose: Transform3D = visual.global_transform
	var part: Dictionary = _workbench.parts[id]
	var spec := Profiles.part(id, part.size)
	var btn := Btn.PINCH if id in [&"cpu", &"ssd", &"standoff"] else Btn.GRIP
	var label := "拿起 %s..." % part.label

	if spec.dual:
		var first := 2 if id == &"psu" else 0
		var p0 := pose * Transform3D(Profiles.grip_frame(id, first), spec.pads[first])
		var p1 := pose * Transform3D(Profiles.grip_frame(id, first + 1), spec.pads[first + 1])
		# The operator stands in front of the mat. Break fore/aft ties with
		# the near end in the right hand, so the two forearms stay apart.
		if (p0.origin - p1.origin).dot(Vector3(1, 0, 0.45)) > 0:
			var swap := p0
			p0 = p1
			p1 = swap
		_push_step(p0.translated(Vector3.UP * 0.03), Btn.NONE, p1.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, label)
		_push_step(p0, Btn.NONE, p1, Btn.NONE, 0.03, 1, label)
		_push_step(p0, btn, p1, Btn.NONE, 0.0, 1, label)
		_push_step(p0, btn, p1, btn, 0.0, 1 if id == &"board" else 2, label)
		_push_step(p0.translated(Vector3.UP * 0.067), btn, p1.translated(Vector3.UP * 0.067), btn, 0.15, 1, label)
		if id in [&"ram_a", &"ram_b"]:
			# Clear the mat before moving the thumb under the spreader.
			_push_step(p0.translated(Vector3.UP * 0.067), btn, p1.translated(Vector3.UP * 0.067), btn, 0.11, 1, label)
	else:
		var p0 := pose * Transform3D(Profiles.grip_frame(id, 0), spec.pads[0])
		if id == &"standoff":
			p0.basis = REST_BASIS
		_push_step(PARK_LEFT, Btn.NONE, p0.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, label)
		_push_step(PARK_LEFT, Btn.NONE, p0, Btn.NONE, 0.03, 1, label)
		_push_step(PARK_LEFT, Btn.NONE, p0, btn, 0.0, 2, label)
		_push_step(PARK_LEFT, Btn.NONE, p0.translated(Vector3.UP * 0.045), btn, 0.08, 1, label)


func _queue_install_part() -> void:
	var id: StringName = _session.part_id
	if id == &"" or _session.primary < 0:
		return
	var mount: Transform3D = _session.mount_pose()
	var spec: Dictionary = _session.profile
	var label := "安装 %s..." % _workbench.parts[id].label

	# Special case 1: M.2 SSD 25-degree tilted insertion + flatten + press
	if id == &"ssd":
		var length: float = _workbench.parts[id].size.x
		var pivot := Vector3(-length * 0.5, 0.0, 0.0)
		var tilt := Basis(Vector3.BACK, deg_to_rad(25.0))
		var approach_25 := mount * Transform3D(tilt, pivot - tilt * pivot + Vector3(0.006, 0.0, 0.0))
		var engaged_25 := mount * Transform3D(tilt, pivot - tilt * pivot)
		_push_part_step(approach_25, Btn.PINCH, Btn.NONE, 0.12, 2, "以 25° 对准 M.2 接口...")
		_push_part_step(engaged_25, Btn.PINCH, Btn.NONE, 0.08, 2, "沿板面插入 M.2 金手指...")
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.12, 2, "压平 M.2 尾端...")
		_push_part_step(mount, Btn.PINCH | Btn.PRESS, Btn.NONE, 0.0, 2, "压平 M.2 尾端...")
		_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + Vector3.UP * 0.04), Btn.NONE, 0.06, 1)
		return

	# Special case 2: Standoff (approach -> engage -> 2 full clockwise turns)
	if id == &"standoff":
		var approach := mount.translated(Vector3.UP * (float(spec.travel) + 0.005))
		_push_part_step(approach, Btn.PINCH, Btn.NONE, 0.10, 2, "对准铜柱孔...")
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.06, 2, "拧紧备用铜柱...")
		# After standoff_engaged triggers, turn_standoff() reads primary hand rotation around UP!
		var p_idx: int = _session.primary
		var total_steps := 32
		for i in range(1, total_steps + 1):
			var angle := -deg_to_rad(24.0) * float(i)
			var rot_basis := Basis(Vector3.UP, angle) * REST_BASIS
			var hp := Transform3D(rot_basis, mount.origin)
			if p_idx == 0:
				_push_step(hp, Btn.PINCH, PARK_RIGHT, Btn.NONE, 0.0, 1, "拧紧备用铜柱...")
			else:
				_push_step(PARK_LEFT, Btn.NONE, hp, Btn.PINCH, 0.0, 1, "拧紧备用铜柱...")
		_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + Vector3.UP * 0.04), Btn.NONE, 0.06, 1)
		return

	# Special case 3: CPU (approach -> rest on socket -> release pinch to drop in)
	if id == &"cpu":
		var approach := mount.translated(Vector3.UP * (float(spec.travel) + 0.005))
		_push_part_step(approach, Btn.PINCH, Btn.NONE, 0.12, 2, label)
		_push_part_step(mount, Btn.PINCH, Btn.NONE, 0.10, 2, label)
		_push_part_step(mount, Btn.NONE, Btn.NONE, 0.0, 2, "松开放入 CPU...")
		_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + Vector3.UP * 0.04), Btn.NONE, 0.06, 1)
		return

	# Standard single-hand or dual-hand axial insertion (board, ram_a, ram_b, cooler, gpu, psu, fan)
	var axis: Vector3 = (mount.basis * (spec.axis as Vector3)).normalized()
	var travel: float = float(spec.travel)
	var approach := Transform3D(mount.basis, mount.origin + axis * (travel + 0.006))
	var hold_btn := Btn.GRIP
	var seat_btn := Btn.GRIP | (Btn.PRESS if bool(spec.press) else Btn.NONE)
	var sec_hold := Btn.GRIP if bool(spec.dual) else Btn.NONE
	var sec_seat := seat_btn if bool(spec.dual) else Btn.NONE

	if id == &"psu":
		# Lift before rolling; carry above loose parts, then lower outside the rear panel.
		var entry := mount.translated(axis * (float(_workbench.parts[id].size.x) + 0.008))
		var raised_entry := entry.translated(Vector3.UP * 0.170)
		var lifted: Transform3D = _session.item.global_transform
		lifted.origin.y = maxf(lifted.origin.y, raised_entry.origin.y)
		_push_part_step(lifted, hold_btn, sec_hold, 0.16, 2, label)
		var staging := lifted.interpolate_with(raised_entry, 0.80)
		_push_part_step(staging, hold_btn, sec_hold, 0.23, 2, "转向机箱后方开口...")
		var pad_left: int = _session.primary_pad if _session.primary == 0 else _session.secondary_pad
		var pad_right: int = _session.secondary_pad if _session.primary == 0 else _session.primary_pad
		if pad_left >= 2 and pad_right >= 2:
			_queue_regrip(staging, pad_left, pad_right, 0, pad_left % 2)
			_queue_regrip(staging, pad_left % 2, pad_right, 1, pad_right % 2)
		_push_part_step(raised_entry, hold_btn, sec_hold, 0.23, 2, "将风扇朝向底部滤网...")
		_push_part_step(entry, hold_btn, sec_hold, 0.18, 2, "对准机箱后方开口...")
	elif id in [&"board", &"gpu"]:
		var left: int = _session.primary_pad if _session.primary == 0 else _session.secondary_pad
		var right: int = _session.secondary_pad if _session.primary == 0 else _session.primary_pad
		if (_session.grip_target(mount, left).origin as Vector3).x > (_session.grip_target(mount, right).origin as Vector3).x:
			# A half-turn reverses the ends. Take the free rim before handing the
			# far end over, so both hands stay on their own side at the socket.
			var turning: Transform3D = _session.item.global_transform.interpolate_with(approach, 0.50)
			turning.origin.y = maxf(turning.origin.y, mount.origin.y + 0.18)
			_push_part_step(turning, hold_btn, sec_hold, 0.25, 2, label)
			_queue_regrip(turning, left, right, 0, 2)
			_queue_regrip(turning, 2, right, 1, left)
			_queue_regrip(turning, 2, left, 0, right)
	_push_part_step(approach, hold_btn, sec_hold, 0.20, 2, label)
	_push_part_step(mount, seat_btn, sec_seat, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, Transform3D(REST_BASIS, mount.origin + axis * 0.05), Btn.NONE, 0.08, 1)


## Keep one hand on the part while the other clears the lip and takes its next pad.
func _queue_regrip(pose: Transform3D, left_pad: int, right_pad: int, moving: int, next_pad: int) -> void:
	var left: Transform3D = _session.grip_target(pose, left_pad)
	var right: Transform3D = _session.grip_target(pose, right_pad)
	var next: Transform3D = _session.grip_target(pose, next_pad)
	var previous := left if moving == 0 else right
	var arc := previous.interpolate_with(next, 0.5)
	arc.origin.y = maxf(previous.origin.y, next.origin.y) + 0.075
	var lb := Btn.NONE if moving == 0 else Btn.GRIP
	var rb := Btn.GRIP if moving == 0 else Btn.NONE
	_push_step(left, lb, right, rb, 0.0, 1)
	_push_step(arc if moving == 0 else left, lb, right if moving == 0 else arc, rb, 0.10, 1)
	_push_step(next if moving == 0 else left, lb, right if moving == 0 else next, rb, 0.10, 1)
	_push_step(next if moving == 0 else left, Btn.GRIP, right if moving == 0 else next, Btn.GRIP, 0.0, 2)


func _queue_pick_cable(id: StringName) -> void:
	_cable_palm_basis = REST_BASIS
	var start_pos: Vector3 = _workbench.cable_ports[id].start.global_position
	var grab := Transform3D(REST_BASIS, start_pos)
	var label := "拿起 %s 线头..." % _workbench.CONNECTIONS[id][0]
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.03), Btn.NONE, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.NONE, 0.03, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, grab, Btn.PINCH, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, grab.translated(Vector3.UP * 0.04), Btn.PINCH, 0.06, 1, label)


func _queue_connect_cable(id: StringName) -> void:
	var end_pos: Vector3 = _workbench.cable_ports[id].end.global_position
	var above := Transform3D(REST_BASIS, end_pos + Vector3.UP * 0.012)
	var seat := Transform3D(REST_BASIS, end_pos)
	var label := "连接 %s..." % _workbench.CONNECTIONS[id][0]
	_push_step(PARK_LEFT, Btn.NONE, above, Btn.PINCH, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH | Btn.PRESS, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, above.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1)


func _queue_disconnect_cable(id: StringName) -> void:
	var end_pos: Vector3 = _workbench.cable_ports[id].end.global_position
	var seat := Transform3D(REST_BASIS, end_pos)
	var pulled := Transform3D(REST_BASIS, end_pos + Vector3.UP * 0.018)
	var label := "拔出 %s..." % _workbench.CONNECTIONS[id][0]
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.NONE, 0.06, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.NONE, 0.03, 1, label)
	_push_step(PARK_LEFT, Btn.NONE, seat, Btn.PINCH | Btn.PRESS, 0.0, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, pulled, Btn.PINCH | Btn.PRESS, 0.10, 2, label)
	_push_step(PARK_LEFT, Btn.NONE, pulled.translated(Vector3.UP * 0.025), Btn.NONE, 0.06, 1)


func _queue_remove_gpu() -> void:
	var latch: Vector3 = _session.controls.gpu_latch_position()
	var gpu_pose: Transform3D = (_workbench.slot_nodes[&"gpu"].model as Node3D).global_transform
	var spec := Profiles.part(&"gpu", _workbench.parts[&"gpu"].size)
	var pad0 := gpu_pose * Transform3D(Profiles.grip_frame(&"gpu", 0), spec.pads[0])
	var pad1 := gpu_pose * Transform3D(Profiles.grip_frame(&"gpu", 1), spec.pads[1])
	var latch_up := Transform3D(REST_BASIS, latch)
	var latch_down := Transform3D(REST_BASIS, latch + Vector3.DOWN * 0.004)
	var label := "按住 PCIe 锁扣并拔出显卡..."

	# 1) Right hand depresses PCIe release clip
	_push_step(pad0.translated(Vector3.UP * 0.03), Btn.NONE, latch_up.translated(Vector3.UP * 0.02), Btn.NONE, 0.06, 1, label)
	_push_step(pad0, Btn.NONE, latch_up, Btn.NONE, 0.03, 1, label)
	_push_step(pad0, Btn.NONE, latch_up, Btn.PRESS, 0.0, 1, label)
	_push_step(pad0, Btn.NONE, latch_down, Btn.PRESS, 0.05, 1, label)
	# 2) Left hand grips GPU pad 0 while right hand holds clip depressed
	_push_step(pad0, Btn.GRIP, latch_down, Btn.PRESS, 0.0, 2, label)
	# 3) Right hand moves off clip onto GPU pad 1 and grips
	_push_step(pad0, Btn.GRIP, pad1, Btn.NONE, 0.05, 1, label)
	_push_step(pad0, Btn.GRIP, pad1, Btn.GRIP, 0.0, 2, label)
	# 4) Both hands lift GPU straight up out of PCIe slot
	_push_step(pad0.translated(Vector3.UP * 0.020), Btn.GRIP, pad1.translated(Vector3.UP * 0.020), Btn.GRIP, 0.14, 2, label)
	# 5) Release cleanly so GPU returns to desk mat
	_push_step(PARK_LEFT, Btn.NONE, pad1.translated(Vector3.UP * 0.05), Btn.NONE, 0.08, 1)


# =============================================================================
# Visual Highlight Markers & Math Helpers
# =============================================================================

func _ensure_markers() -> void:
	if is_instance_valid(_markers_root):
		return
	_markers_root = Node3D.new()
	_markers_root.name = "DesktopPrecisionMarkers"
	add_child(_markers_root)

	_hover_ring_mat = StandardMaterial3D.new()
	_hover_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hover_ring_mat.albedo_color = Color("5fe7ff")
	_hover_ring_mat.no_depth_test = true
	_hover_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hover_marker = _build_ring_marker(_hover_ring_mat, 1.0)
	_markers_root.add_child(_hover_marker)
	_hover_marker.hide()

	var dest_mat := StandardMaterial3D.new()
	dest_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dest_mat.albedo_color = Color(0.98, 0.78, 0.34, 0.85)
	dest_mat.no_depth_test = true
	dest_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_target_markers.clear()
	for i in MAX_TARGET_MARKERS:
		var marker := _build_ring_marker(dest_mat, 0.85)
		_markers_root.add_child(marker)
		marker.hide()
		_target_markers.append(marker)


func _build_ring_marker(material: StandardMaterial3D, scale_factor: float) -> Node3D:
	var root := Node3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.0085 * scale_factor
	torus.outer_radius = 0.0115 * scale_factor
	torus.rings = 24
	torus.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = material
	root.add_child(ring)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0022 * scale_factor
	dot_mesh.height = 0.0044 * scale_factor
	var dot := MeshInstance3D.new()
	dot.mesh = dot_mesh
	dot.material_override = material
	root.add_child(dot)
	return root


func _update_markers() -> void:
	if not is_instance_valid(_markers_root):
		return
	for m in _target_markers:
		m.hide()
	_hover_marker.hide()
	if is_busy() or _driving:
		return

	var pulse := 1.0 + 0.14 * sin(_pulse_time * 5.2)
	var dest_idx := 0
	for h in _hotspots:
		if not h.get("is_destination", false) or dest_idx >= _target_markers.size():
			continue
		if not _hover.is_empty() and h.pos.is_equal_approx(_hover.pos):
			continue
		var marker := _target_markers[dest_idx]
		var radius_scale := clampf(float(h.get("hit_radius", 0.015)) / 0.016, 0.65, 2.8) * pulse
		marker.global_transform = Transform3D(_basis_with_y(h.get("normal", Vector3.UP)), h.pos)
		marker.scale = Vector3.ONE * radius_scale
		marker.show()
		dest_idx += 1

	if not _hover.is_empty():
		var is_blocked: bool = _hover.get("kind") == &"blocked"
		_hover_ring_mat.albedo_color = Color(0.95, 0.52, 0.36, 0.90) if is_blocked else Color(0.37, 0.93, 1.0, 0.95)
		var hover_scale := clampf(float(_hover.get("hit_radius", 0.018)) / 0.015, 0.72, 3.0) * (1.0 + 0.08 * sin(_pulse_time * 8.0))
		_hover_marker.global_transform = Transform3D(_basis_with_y(_hover.get("normal", Vector3.UP)), _hover.pos)
		_hover_marker.scale = Vector3.ONE * hover_scale
		_hover_marker.show()


static func _basis_with_z(outward: Vector3, roll := 0.0) -> Basis:
	var z := outward.normalized()
	if z.is_zero_approx():
		z = Vector3.UP
	# Match REST_BASIS when outward == Vector3.UP and roll == 0.0:
	# REST_BASIS has x=(1,0,0), y=(0,0,-1), z=(0,1,0)
	var bx: Vector3
	if absf(z.dot(Vector3.UP)) > 0.99:
		bx = Vector3.RIGHT * signf(z.y)
	else:
		bx = Vector3.UP.cross(z).normalized()
	var by := z.cross(bx).normalized()
	var base := Basis(bx, by, z)
	if not is_zero_approx(roll):
		base = Basis(z, roll) * base
	return base.orthonormalized()


static func _basis_with_y(normal: Vector3) -> Basis:
	var y := normal.normalized()
	if y.is_zero_approx():
		y = Vector3.UP
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z).orthonormalized()
