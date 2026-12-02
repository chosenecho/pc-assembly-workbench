extends Node3D

const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")

# Use the training board’s existing socket and hole positions.
const SOCKET_SURFACE_Y := 0.0054
const HOLE_HALF_X := 0.0205
const ROW_Z := [-0.038, 0.038]
const SPACER_HEIGHT := 0.008
const BRIDGE_HEIGHT := 0.003
const STOCK_HEAD_Y := 0.007
const KIT_HEAD_Y := SPACER_HEIGHT + BRIDGE_HEIGHT + 0.0018
const SCREW_LIFT := 0.002
const TURN_REQUIRED := TAU * 3.0 # Training travel, not the hardware thread specification.
const UPRIGHT := 0.985
const ENTRY_RADIAL := 0.0028
const ENTRY_HEIGHT := 0.003
const ENTRY_MAX_HEIGHT := 0.017
const SEAT_HEIGHT := 0.002
# Rear tools row, beside the M.2 cradle and behind the staged case fan.
const TRAY_CENTER := Vector3(-0.048, 0.878, -0.289)

enum Kind { STOCK_SCREW, STOCK_RAIL, SPACER, BRIDGE, KIT_SCREW }
enum State { ON_BOARD, LOOSE, TRAY, HELD, FIXED, BAG }

class Piece:
	var kind: Kind
	var index: int
	var label: String
	var model: Node3D
	var state: State
	var hole := -1
	var slot := -1
	var turn := 0.0

class Hold:
	var piece: Piece
	var offset: Transform3D
	var previous_state: State
	var entry := -1
	var lifted := false

var _session: Node3D
var _game: Node3D
var _board: Node3D
var _socket_offset := Vector3.ZERO
var _tray: Node3D
var _step_label: Label3D
var _pieces: Array[Piece] = []
var _stock_screws: Array[Piece] = []
var _stock_rails: Array[Piece] = []
var _bridges: Array[Piece] = []
var _spacers: Array[Piece] = []
var _kit_screws: Array[Piece] = []
var _hole_markers: Array[MeshInstance3D] = []
var _holds: Array[Hold] = [null, null]
var _drive_target: Piece
var _drive_hand := -1
var _previous_drive_pose := Transform3D.IDENTITY


func setup(session: Node3D, game: Node3D) -> void:
	_session = session
	_game = game
	_board = game.slot_nodes[&"board"].model
	var socket_delta: Vector3 = game.parts[&"cpu"].mount - game.parts[&"board"].mount
	_socket_offset = Vector3(socket_delta.x, SOCKET_SURFACE_Y, socket_delta.z)
	_build_tray()
	for hole in 4:
		_stock_screws.append(_new_piece(Kind.STOCK_SCREW, hole, "原厂螺钉 %d" % (hole + 1)))
		_spacers.append(_new_piece(Kind.SPACER, hole, "AM5 灰色隔柱 %d" % (hole + 1)))
		_kit_screws.append(_new_piece(Kind.KIT_SCREW, hole, "扣具长螺钉 %d" % (hole + 1)))
		var marker := game.board_disc(self, Vector3.ZERO, 0.006, 0.00045, Color("b99156")) as MeshInstance3D
		_hole_markers.append(marker)
	for row in 2:
		var side := "NORTH" if row == 0 else "SOUTH"
		_stock_rails.append(_new_piece(Kind.STOCK_RAIL, row, "原厂塑料支架 %d" % (row + 1)))
		_bridges.append(_new_piece(Kind.BRIDGE, row, "%s 安装桥" % side))
	reset()


func tick() -> void:
	var available: bool = _game.precision_board_available()
	if not available or _game.powered or _game.installed.has(&"cooler"):
		clear_contacts()
		_sync_visuals()
		return
	for index in 2:
		var hand: Dictionary = _session.hands[index]
		if hand.frozen:
			continue
		if not hand.active:
			_cancel_hold(index)
		elif occupied(index):
			_update_hold(index, hand)
		elif not _session.hand_busy(index) and not _session.tools.occupied(index):
			_begin_hold(index, hand)
	_update_driver()
	_sync_visuals()


func reset() -> void:
	clear_contacts()
	for piece in _pieces:
		piece.turn = 0.0
		piece.hole = -1
		piece.slot = -1
		if piece.kind in [Kind.STOCK_SCREW, Kind.STOCK_RAIL]:
			piece.state = State.ON_BOARD
			piece.hole = piece.index
		else:
			piece.state = State.TRAY
			piece.slot = piece.index
	_sync_visuals()


func finish_classic_install() -> void:
	if ready_for_cooler():
		return
	for piece in _pieces:
		if piece.kind in [Kind.STOCK_SCREW, Kind.STOCK_RAIL]:
			piece.state = State.TRAY
			piece.hole = -1
			piece.slot = piece.index
		else:
			piece.state = State.FIXED if piece.kind == Kind.KIT_SCREW else State.ON_BOARD
			piece.hole = piece.index
			piece.slot = -1
		if piece.kind in [Kind.STOCK_SCREW, Kind.KIT_SCREW]:
			piece.turn = TURN_REQUIRED
	_sync_visuals()


func clear_contacts() -> void:
	for index in 2:
		_cancel_hold(index)
	_drive_target = null
	_drive_hand = -1


func occupied(index: int) -> bool:
	return index >= 0 and index < _holds.size() and _holds[index] != null


func ready_for_cooler() -> bool:
	return _game.precision_board_available() and _all(_kit_screws, State.FIXED)


func store_to_bag(piece: Piece) -> bool:
	if piece == null or not _can_pick(piece):
		return false
	piece.state = State.BAG
	piece.model.visible = false
	return true


func return_from_bag(piece: Piece) -> void:
	if piece == null or piece.state != State.BAG:
		return
	piece.state = State.LOOSE if piece.kind == Kind.STOCK_SCREW else State.TRAY
	_sync_visuals()


func begin_hand_from_bag(index: int, piece: Piece, pose: Transform3D) -> bool:
	if piece == null or piece.state != State.BAG or index < 0 or index >= _holds.size() or _holds[index] != null:
		return false
	var hold := Hold.new()
	hold.piece = piece
	hold.previous_state = State.LOOSE if piece.kind == Kind.STOCK_SCREW else State.TRAY
	hold.offset = Transform3D.IDENTITY
	hold.lifted = true
	_holds[index] = hold
	piece.state = State.HELD
	piece.model.global_transform = pose
	piece.model.visible = true
	return true


func _all(pieces: Array[Piece], state: State) -> bool:
	for piece in pieces:
		if piece.state != state:
			return false
	return true


func _begin_hold(index: int, hand: Dictionary) -> void:
	if not hand.just_pinch and not hand.just_grip:
		return
	var pose: Transform3D = hand.pose
	var picked: Piece
	var nearest := INF
	for piece in _pieces:
		if not _can_pick(piece) or not (hand.just_grip if _uses_grip(piece) else hand.just_pinch):
			continue
		var pick_point := piece.model.global_position
		if _uses_grip(piece):
			var along := piece.model.global_basis.x
			pick_point += along * clampf((pose.origin - pick_point).dot(along), -0.017, 0.017)
		var distance := pose.origin.distance_to(pick_point)
		var radius := 0.014 if _uses_grip(piece) else 0.010
		if distance < radius and distance < nearest:
			picked = piece
			nearest = distance
	if picked == null:
		return
	var hold := Hold.new()
	hold.piece = picked
	hold.previous_state = picked.state
	hold.offset = pose.affine_inverse() * picked.model.global_transform
	_holds[index] = hold
	picked.state = State.HELD
	var guidance := "竖直提起，再放入原件区空位。"
	match picked.kind:
		Kind.SPACER: guidance = "保持隔柱竖直，从空孔正上方落下，松开捏持。"
		Kind.BRIDGE: guidance = "使 CPU 标记朝向处理器，两端同时对准隔柱，放平后松手。"
		Kind.KIT_SCREW: guidance = "螺杆朝下，从安装桥空孔正上方放入，再用驱动器拧紧。"
	_report(index, "拿起%s。%s" % [picked.label, guidance], 0.12)


func _uses_grip(piece: Piece) -> bool:
	return piece.kind == Kind.BRIDGE or piece.kind == Kind.STOCK_RAIL


func _can_pick(piece: Piece) -> bool:
	match piece.kind:
		Kind.STOCK_SCREW: return piece.state == State.LOOSE
		Kind.STOCK_RAIL:
			var row := piece.index * 2
			return piece.state == State.ON_BOARD and _stock_screws[row].state == State.TRAY and _stock_screws[row + 1].state == State.TRAY
		Kind.SPACER: return piece.state == State.TRAY and _all(_stock_rails, State.TRAY)
		Kind.BRIDGE: return piece.state == State.TRAY and _all(_spacers, State.ON_BOARD)
		Kind.KIT_SCREW:
			return piece.state == State.TRAY and (_bridges[0].state == State.ON_BOARD or _bridges[1].state == State.ON_BOARD)
	return false


func _update_hold(index: int, hand: Dictionary) -> void:
	var hold := _holds[index]
	var piece := hold.piece
	var palm: Transform3D = hand.pose
	var desired := palm * hold.offset
	if hold.previous_state != State.TRAY and not hold.lifted:
		var home := _board_pose(piece)
		var axis := home.basis.y
		var motion := desired.origin - home.origin
		var height := motion.dot(axis)
		if height >= 0.011 and motion.slide(axis).length() <= 0.009:
			hold.lifted = true
		else:
			desired = Transform3D(home.basis, home.origin + axis * clampf(height, 0.0, 0.010))
	piece.model.global_transform = desired
	var held: bool = hand.grip if _uses_grip(piece) else hand.pinch
	if hold.previous_state == State.TRAY:
		_update_entry(hold, desired)
	if not held:
		_release(index, hold, desired)


func _update_entry(hold: Hold, pose: Transform3D) -> void:
	var piece := hold.piece
	if piece.kind == Kind.BRIDGE:
		return
	var local := _board.global_transform.affine_inverse() * pose
	if local.basis.y.dot(Vector3.UP) < UPRIGHT:
		hold.entry = -1
		return
	var closest := -1
	var distance := ENTRY_RADIAL
	for hole in 4:
		if not _hole_free(piece.kind, hole):
			continue
		var offset := local.origin - _hole_position(hole, KIT_HEAD_Y if piece.kind == Kind.KIT_SCREW else 0.0)
		var radial := Vector2(offset.x, offset.z).length()
		if radial < distance and offset.y >= -0.0015 and offset.y <= ENTRY_MAX_HEIGHT:
			if offset.y >= ENTRY_HEIGHT or hold.entry == hole:
				closest = hole
				distance = radial
	hold.entry = closest


func _release(index: int, hold: Hold, pose: Transform3D) -> void:
	var piece := hold.piece
	if hold.previous_state != State.TRAY:
		var slot := _open_tray_slot(piece, pose.origin)
		if hold.lifted and slot >= 0:
			piece.state = State.TRAY
			piece.slot = slot
			_report(index, "%s已放入原件槽 %d。%s" % [piece.label, slot + 1, _step_text()], 0.20)
		else:
			piece.state = hold.previous_state
			_report(index, "先垂直取下%s，再放到托盘原件区的空槽。" % piece.label, 0.0)
	else:
		var location := _placement(hold, pose)
		if location >= 0:
			piece.state = State.ON_BOARD
			piece.hole = location
			piece.slot = -1
			_report(index, "%s已就位。%s" % [piece.label, _step_text()], 0.24)
		else:
			piece.state = State.TRAY
			var slot := _open_tray_slot(piece, pose.origin)
			if slot >= 0:
				piece.slot = slot
			_report(index, "%s已回托盘。%s" % [piece.label, _step_text()], 0.0)
	_holds[index] = null


func _cancel_hold(index: int) -> void:
	var hold := _holds[index]
	if hold == null:
		return
	hold.piece.state = hold.previous_state
	_holds[index] = null


func _placement(hold: Hold, pose: Transform3D) -> int:
	var piece := hold.piece
	var local := _board.global_transform.affine_inverse() * pose
	if local.basis.y.dot(Vector3.UP) < UPRIGHT:
		return -1
	if piece.kind == Kind.BRIDGE:
		if local.basis.z.dot(Vector3.BACK) < UPRIGHT:
			return -1
		for end in 2:
			var offset := Vector3((-HOLE_HALF_X if end == 0 else HOLE_HALF_X), 0, 0)
			var target := _hole_position(piece.index * 2 + end, SPACER_HEIGHT)
			if (local * offset).distance_to(target) > 0.0032:
				return -1
		return piece.index
	if hold.entry < 0 or not _hole_free(piece.kind, hold.entry):
		return -1
	var seat_y := KIT_HEAD_Y if piece.kind == Kind.KIT_SCREW else 0.0
	var error := local.origin - _hole_position(hold.entry, seat_y)
	return hold.entry if absf(error.y) <= SEAT_HEIGHT else -1


func _hole_free(kind: Kind, hole: int) -> bool:
	var pieces := _spacers if kind == Kind.SPACER else _kit_screws
	if kind == Kind.KIT_SCREW and _bridges[hole / 2].state != State.ON_BOARD:
		return false
	for piece in pieces:
		if piece.hole == hole:
			return false
	return true


func _update_driver() -> void:
	var index: int = _session.tools.driver_hand
	if index < 0 or _session.hands[index].frozen or not _session.hands[index].active or not _session.hands[index].grip or not _session.hands[index].press:
		_drive_target = null
		_drive_hand = -1
		return
	var pose: Transform3D = _session.hands[index].pose
	var screw := _screw_at_tip(pose)
	if screw == null or _drive_target != screw or _drive_hand != index:
		_drive_target = screw
		_drive_hand = index
		_previous_drive_pose = pose
		return
	var axis := _board.global_basis.y.normalized()
	var turn := Profiles.screw_turn(_previous_drive_pose.basis.x, pose.basis.x, axis)
	var step := _previous_drive_pose.origin.distance_to(pose.origin)
	_previous_drive_pose = pose
	if step > 0.012 or absf(turn) > deg_to_rad(40):
		_drive_target = null
		return
	var loosening := screw.kind == Kind.STOCK_SCREW
	screw.turn = clampf(screw.turn + (turn if loosening else -turn), 0.0, TURN_REQUIRED)
	if not is_equal_approx(screw.turn, TURN_REQUIRED):
		return
	screw.state = State.LOOSE if loosening else State.FIXED
	var action := "已松开，捏起后放入原件空槽。" if loosening else "已拧紧。"
	_report(index, "%s%s %s" % [screw.label, action, _step_text()], 0.36)
	_drive_target = null


func _screw_at_tip(pose: Transform3D) -> Piece:
	var axis := _board.global_basis.y.normalized()
	if pose.basis.z.dot(axis) < 0.992:
		return null
	var tip := pose * Fasteners.DRIVER_TIP_OFFSET
	var result: Piece
	var best := 0.0032
	for screw in _stock_screws + _kit_screws:
		if screw.state != State.ON_BOARD:
			continue
		var offset := tip - _board_pose(screw).origin
		var distance := offset.length()
		if distance < best and offset.slide(axis).length() <= 0.0028:
			result = screw
			best = distance
	return result


func _hole_position(hole: int, height: float) -> Vector3:
	return _socket_offset + Vector3(-HOLE_HALF_X if hole % 2 == 0 else HOLE_HALF_X, height, ROW_Z[hole / 2])


func _board_pose(piece: Piece) -> Transform3D:
	var origin := Vector3.ZERO
	var roll := 0.0
	match piece.kind:
		Kind.STOCK_SCREW:
			origin = _hole_position(piece.hole, STOCK_HEAD_Y + SCREW_LIFT * piece.turn / TURN_REQUIRED)
			roll = piece.turn
		Kind.STOCK_RAIL: origin = _socket_offset + Vector3(0, 0.0052, ROW_Z[piece.index])
		Kind.SPACER: origin = _hole_position(piece.hole, 0.0)
		Kind.BRIDGE: origin = _socket_offset + Vector3(0, SPACER_HEIGHT, ROW_Z[piece.index])
		Kind.KIT_SCREW:
			origin = _hole_position(piece.hole, KIT_HEAD_Y + SCREW_LIFT * (1.0 - piece.turn / TURN_REQUIRED))
			roll = -piece.turn
	return _board.global_transform * Transform3D(Basis(Vector3.UP, roll), origin)


func _slot_point(kind: Kind, slot: int) -> Vector3:
	match kind:
		Kind.STOCK_RAIL: return Vector3(-0.055, 0.010, -0.032 + slot * 0.018)
		Kind.STOCK_SCREW: return Vector3(-0.091 + slot * 0.023, 0.010, 0.018)
		Kind.BRIDGE: return Vector3(0.058, 0.004, -0.044 + slot * 0.017)
		Kind.SPACER: return Vector3(0.022 + slot * 0.023, 0.004, -0.002)
		Kind.KIT_SCREW: return Vector3(0.022 + slot * 0.023, 0.012, 0.025)
	return Vector3.ZERO


func _open_tray_slot(piece: Piece, point: Vector3) -> int:
	var count := 2 if _uses_grip(piece) else 4
	var best := -1
	var distance := 0.017 if _uses_grip(piece) else 0.0115
	for slot in count:
		var target := _tray.to_global(_slot_point(piece.kind, slot))
		var error := point.distance_to(target)
		if error >= distance:
			continue
		var taken := false
		for other in _pieces:
			if other != piece and other.kind == piece.kind and other.slot == slot:
				taken = true
				break
		if not taken:
			best = slot
			distance = error
	return best


func _sync_visuals() -> void:
	var mounted: bool = _game.installed.has(&"board")
	var cooler_installed: bool = _game.installed.has(&"cooler")
	for piece in _pieces:
		if piece.state == State.HELD:
			continue
		if piece.state == State.BAG:
			piece.model.visible = false
			continue
		if piece.state == State.TRAY:
			piece.model.visible = not cooler_installed
			piece.model.global_transform = Transform3D(_tray.global_basis, _tray.to_global(_slot_point(piece.kind, piece.slot)))
		else:
			piece.model.visible = mounted
			piece.model.global_transform = _board_pose(piece)
	for hole in _hole_markers.size():
		var marker := _hole_markers[hole]
		marker.visible = mounted and not cooler_installed and _all(_stock_rails, State.TRAY) and _hole_free(Kind.SPACER, hole)
		marker.global_transform = _board.global_transform * Transform3D(Basis.IDENTITY, _hole_position(hole, 0.0005))
	_step_label.text = _step_text() if not cooler_installed else "NH-D15S 扣具固定完成"


func _step_text() -> String:
	if not _game.precision_board_available():
		return "先固定主板，再准备散热器扣具"
	if not _all(_stock_screws, State.TRAY):
		return "轻按批头，逆时针转三圈，捏起收纳"
	if not _all(_stock_rails, State.TRAY):
		return "握住两条原厂支架，垂直提起收纳"
	if not _all(_spacers, State.ON_BOARD):
		return "捏住灰色隔柱，竖直落入四个空孔"
	if not _all(_bridges, State.ON_BOARD):
		return "放平两条安装桥，CPU 标记朝内"
	if not _all(_kit_screws, State.FIXED):
		return "放入扣具长螺钉，顺时针各转三圈"
	return "扣具已固定，可以安装散热器"


func _report(index: int, message: String, strength: float) -> void:
	_session.say(message)
	if strength > 0.0:
		_session.feedback.emit(index, strength)


func _build_tray() -> void:
	_tray = Node3D.new()
	_tray.name = "CoolerMountTray"
	add_child(_tray)
	_tray.global_transform = _game.global_transform * Transform3D(Basis.IDENTITY, TRAY_CENTER)
	_game.add_box(_tray, Vector3.ZERO, Vector3(0.236, 0.004, 0.140), Color("35494e"))
	_game.add_box(_tray, Vector3(0, 0.003, -0.066), Vector3(0.234, 0.004, 0.006), Color("55666a"))
	_game.add_box(_tray, Vector3(0, 0.003, 0.066), Vector3(0.234, 0.004, 0.006), Color("55666a"))
	_game.add_box(_tray, Vector3(-0.110, 0.003, 0), Vector3(0.005, 0.004, 0.130), Color("55666a"))
	_game.add_box(_tray, Vector3(0.114, 0.003, 0), Vector3(0.005, 0.004, 0.130), Color("55666a"))
	_game.add_box(_tray, Vector3(-0.006, 0.003, -0.012), Vector3(0.003, 0.004, 0.102), Color("55666a"))
	_game.board_print(_tray, "AM5 原件收纳", Vector3(-0.057, 0.003, -0.054), 0.00023)
	_game.board_print(_tray, "NH-D15S 扣具 · 0 偏置", Vector3(0.055, 0.003, -0.057), 0.00020)
	for kind: Kind in [Kind.STOCK_SCREW, Kind.STOCK_RAIL, Kind.SPACER, Kind.BRIDGE, Kind.KIT_SCREW]:
		var wide := kind == Kind.STOCK_RAIL or kind == Kind.BRIDGE
		for slot in (2 if wide else 4):
			var at := _slot_point(kind, slot)
			at.y = 0.0028
			var size := Vector3(0.056, 0.001, 0.013) if wide else Vector3(0.014, 0.001, 0.014)
			_game.add_box(_tray, at, size, Color("233238"))
	_step_label = Label3D.new()
	_step_label.position = Vector3(0, 0.0035, 0.047)
	_step_label.rotation.x = -PI / 2.0
	_step_label.pixel_size = 0.00033
	_step_label.font_size = 32
	_step_label.outline_size = 4
	_tray.add_child(_step_label)


func _new_piece(kind: Kind, index: int, label: String) -> Piece:
	var piece := Piece.new()
	piece.kind = kind
	piece.index = index
	piece.label = label
	piece.model = Node3D.new()
	piece.model.name = "CoolerMountPiece"
	add_child(piece.model, true)
	var model := piece.model
	var grey := Color("8e959c")
	var steel := Color("aeb9c2")
	match kind:
		Kind.STOCK_SCREW, Kind.KIT_SCREW:
			var length := 0.006 if kind == Kind.STOCK_SCREW else 0.009
			_game.board_disc(model, Vector3.DOWN * 0.001, 0.0028, 0.0019, steel, 0.6)
			_game.board_disc(model, Vector3.DOWN * (length * 0.5 + 0.001), 0.00145, length, grey, 0.6)
			for size in [Vector3(0.0031, 0.00018, 0.00065), Vector3(0.00065, 0.00018, 0.0031)]:
				_game.add_box(model, Vector3.ZERO, size, Color("303944"))
		Kind.STOCK_RAIL:
			_game.add_box(model, Vector3.DOWN * 0.0026, Vector3(0.051, 0.0052, 0.0085), Color("242a30"))
			_game.add_box(model, Vector3(0, 0.0007, 0), Vector3(0.016, 0.0024, 0.008), Color("303944"))
		Kind.SPACER:
			_sleeve(model, 0.0048, 0.0020, SPACER_HEIGHT, grey)
		Kind.BRIDGE:
			var outward := -1.0 if index == 0 else 1.0
			for x: float in [-HOLE_HALF_X, HOLE_HALF_X]:
				var washer := Node3D.new()
				washer.position.x = x
				model.add_child(washer)
				_sleeve(washer, 0.005, 0.0019, BRIDGE_HEIGHT, steel)
				_game.add_box(model, Vector3(x, 0.0015, outward * 0.006), Vector3(0.008, BRIDGE_HEIGHT, 0.005), steel)
			_game.add_box(model, Vector3(0, 0.0015, outward * 0.007), Vector3(0.045, BRIDGE_HEIGHT, 0.005), steel)
			_game.board_disc(model, Vector3(0, 0.005, outward * 0.005), 0.0025, 0.006, grey, 0.65)
			_game.board_print(model, "SOUTH ↑ CPU" if index == 1 else "NORTH ↓ CPU", Vector3(0, 0.0034, outward * 0.007), 0.00013)
	_pieces.append(piece)
	return piece


func _sleeve(parent: Node3D, outer: float, inner: float, height: float, color: Color) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 16:
		var a := Vector2.from_angle(TAU * i / 16.0)
		var b := Vector2.from_angle(TAU * (i + 1) / 16.0)
		var oa := Vector3(a.x * outer, 0, a.y * outer)
		var ob := Vector3(b.x * outer, 0, b.y * outer)
		var ia := Vector3(a.x * inner, 0, a.y * inner)
		var ib := Vector3(b.x * inner, 0, b.y * inner)
		var up := Vector3.UP * height
		for p: Vector3 in [oa, oa + up, ob + up, oa, ob + up, ob, ib, ib + up, ia + up, ib, ia + up, ia, oa + up, ia + up, ib + up, oa + up, ib + up, ob + up]:
			surface.add_vertex(p)
	surface.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = material
	parent.add_child(mesh)
