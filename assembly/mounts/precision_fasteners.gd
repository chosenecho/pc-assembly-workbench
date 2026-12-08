extends Node3D

signal drive_limit_reached(part: StringName, index: int, loosened: bool)

const Profiles := preload("res://assembly/precision_profiles.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const DriverVisual := preload("res://assembly/mounts/electric_driver_visual.gd")

const DRIVER_TIP_OFFSET := Vector3(0.0, 0.0, -0.105)
const DRIVER_HOME := Vector3(-0.745, 0.8862, -0.265) # ESD mat at 0.876, housing extends 10.18 mm below the grip.
const DRIVER_TAIL := 0.054
const DRIVER_HALF_WIDTH := 0.0123
const DRIVER_REST_AREA := Rect2(Vector2(-0.855, -0.305), Vector2(0.240, 0.075))
const DRIVER_PICK_RADIUS := 0.030
const SCREW_PICK_RADIUS := 0.011
const SEAT_RADIUS := 0.0024
const SEAT_AXIAL_MIN := 0.003
const SEAT_AXIAL_MAX := 0.009
const SEAT_ALIGNMENT := 0.99756405 # cos(4 degrees)
const DRIVE_ALIGNMENT := 0.99813480 # cos(3.5 degrees)
const DRIVE_RADIUS := 0.0018
const DRIVE_BELOW := 0.0009
const DRIVE_ABOVE := 0.0016
const BOARD_PITCH := 0.0254 / 32.0 # Catalog #6-32, 0.79375 mm per turn.
const BOARD_TRAVEL := BoardScrew.SEATED_LIFT.y
const BOARD_HEAD_HEIGHT := 0.00166
const MOUNT_PITCH := 0.0008 # Simulation values for mount profiles with no verified thread geometry.
const MOUNT_TRAVEL := 0.0024
const PRESS_SECONDS := 0.14
const START_SECONDS := 0.04
const RELEASE_SECONDS := 0.06
const LIGHT_RELEASE_SECONDS := 0.15
const MOTOR_RADIANS_PER_SECOND := TAU * 3.5
const SLOWDOWN_ANGLE := PI
const END_TOLERANCE := 0.0000001


class Fastener:
	var part: StringName
	var index: int
	var anchor: Node3D
	var point: Vector3
	var axis: Vector3 = Vector3.UP
	var pitch: float
	var travel: float
	var depth: float = 0.0
	var rest_roll: float = 0.0
	var alternate_lead: float = 0.0
	var head: Node3D
	var screw: BoardScrew

	func outward() -> Vector3:
		return (anchor.global_basis * axis).normalized()

	func contact_point() -> Vector3:
		return anchor.to_global(point) + outward() * (travel - depth)

	func complete() -> bool:
		return depth == travel

	func head_pose() -> Transform3D:
		var basis := anchor.global_basis.orthonormalized() * Basis(Quaternion(Vector3.UP, axis))
		var point_on_head := contact_point()
		var roll := rest_roll - TAU * depth / pitch
		if screw != null:
			point_on_head -= outward() * BOARD_HEAD_HEIGHT
		return Transform3D(basis.rotated(outward(), roll), point_on_head)

	func update_head() -> void:
		if screw != null:
			screw.state = BoardScrew.State.FASTENED if complete() else BoardScrew.State.SEATED
		head.global_transform = head_pose()


var session: Node3D
var workbench: Node3D
var driver: DriverVisual
var driver_volumes: Array
var _board_screw_volumes: Array
var cooler_ears: Node3D
var driver_hand := -1
var driver_rest: Transform3D
var chest_holster: Node3D
var driver_holstered := false
var driver_reverse := false
var driver_running := false
var driver_stop_reason: StringName = &""
var held_screws: Dictionary[int, BoardScrew] = {}
var board_fasteners: Dictionary[int, Fastener] = {}
var mount_fasteners: Dictionary[StringName, Array] = {}
var contact: Fastener
var _must_release := false
var _press_elapsed := 0.0
var _press_amount := 0.0
var _light_amount := 0.0
var _spindle_roll := 0.0
var _motor_speed := 0.0


func setup(hand_session: Node3D, bench: Node3D) -> void:
	session = hand_session
	workbench = bench
	# The baked model's origin is the grip center and its -Z point meets DRIVER_TIP_OFFSET.
	driver = DriverVisual.new()
	driver.name = "PrecisionDriver"
	add_child(driver)
	driver.setup()
	var collision = session.collision
	driver_volumes = [
		collision.box(AABB(Vector3(-0.0111, -0.01018, -0.024), Vector3(0.0222, 0.0201, 0.0779))),
		collision.cylinder(-0.029, 0.014, 0.0050),
		collision.cylinder(-0.065, 0.058, 0.00285),
		collision.cylinder(-0.0993, 0.0108, 0.00245),
	]
	collision.register(driver, driver_volumes)
	_board_screw_volumes = [
		collision.box(AABB(Vector3(-BoardScrew.HEAD_RADIUS, 0, -BoardScrew.HEAD_RADIUS), Vector3(0.0064, 0.00165, 0.0064))),
		collision.box(AABB(Vector3(-0.0013, -BoardScrew.SHANK_LENGTH, -0.0013), Vector3(0.0026, BoardScrew.SHANK_LENGTH, 0.0026))),
	]
	_register_workbench_mounts()
	reset()


func reset() -> void:
	for index: int in held_screws.keys():
		cancel_hand(index)
	driver_hand = -1
	driver_holstered = false
	_reset_trigger()
	driver_reverse = false
	_press_amount = 0.0
	_light_amount = 0.0
	_spindle_roll = 0.0
	_show_driver()
	board_fasteners.clear()
	driver_rest = workbench.global_transform * Transform3D(Basis(Vector3.UP, -PI * 0.5), DRIVER_HOME)
	driver.global_transform = driver_rest
	for points: Array in mount_fasteners.values():
		for entry: Fastener in points:
			entry.depth = 0.0
	_sync_mounts()


func occupied(index: int) -> bool:
	return driver_hand == index or held_screws.has(index)


## The driver's -Z points to the bit. In a cylinder grip the index finger lies
## nearest the bit and the shaft crosses the row of knuckles, on either hand.
func driver_visual_hand(hand: Dictionary, index: int) -> Dictionary:
	var shown := hand.duplicate()
	var knuckles := driver.global_basis.z * (1.0 if index == 1 else -1.0)
	var dorsal := driver.global_basis.y
	var frame := Basis(knuckles, dorsal, knuckles.cross(dorsal))
	shown.grip_style = &"driver_handle"
	var anchor := driver.global_position
	var wrap := 1.0
	if not is_instance_valid(workbench.precision_xr):
		# Start with two pads above the mat. The wrap follows handle clearance,
		# including the reverse motion when the handle is set down.
		var from_rest := driver.global_position - driver_rest.origin
		wrap = maxf(smoothstep(0.028, 0.108, from_rest.y), smoothstep(0.024, 0.090, from_rest.slide(Vector3.UP).length()))
		wrap = maxf(wrap, smoothstep(0.18, 0.46, absf(knuckles.y)))
		if is_instance_valid(workbench.precision_desktop):
			var progress: float = workbench.precision_desktop.driver_wrap_override()
			if progress >= 0.0:
				wrap = progress
		if wrap < 1.0:
			var above := Vector3.UP.slide(knuckles).normalized()
			var across := above.cross(knuckles)
			var turn := smoothstep(0.12, 0.70, wrap)
			frame = Basis(across, above, across.cross(above)).slerp(frame, turn)
			anchor -= driver.global_basis.z * 0.023 * (1.0 - turn)
	shown.driver_wrap = wrap
	shown.pose = Transform3D(frame, anchor)
	return driver.fit_hand(shown, index, wrap, _press_amount)


func cancel_hand(index: int) -> void:
	if driver_hand == index:
		driver_hand = -1
		if driver_holstered and is_instance_valid(chest_holster):
			driver.global_transform = chest_holster.holster_driver_transform()
		else:
			driver_holstered = false
			driver.global_transform = driver_rest
		_reset_trigger()
		_press_amount = 0.0
		_light_amount = 0.0
		_show_driver()
	if held_screws.has(index):
		held_screws[index].reset_to_tray()
		held_screws.erase(index)


func tick(delta: float) -> void:
	_sync_mounts()
	if driver_hand < 0 and driver_holstered and is_instance_valid(chest_holster):
		driver.global_transform = chest_holster.holster_driver_transform()
		chest_holster.set_docked(true)
	elif is_instance_valid(chest_holster):
		chest_holster.set_docked(false)
	if workbench.powered:
		suspend_driver()
		return
	for index: int in session.hands.size():
		var hand: Dictionary = session.hands[index]
		if hand.frozen:
			if driver_hand == index:
				suspend_driver()
			continue
		if not hand.get("active", false):
			cancel_hand(index)
			continue
		var pose: Transform3D = hand.pose
		if held_screws.has(index):
			var screw := held_screws[index]
			var wanted := Transform3D(Basis(pose.basis.x, pose.basis.z, -pose.basis.y), pose.origin)
			# The shaft is narrower than the board's 3.7 mm through-hole.
			screw.global_transform = session.collision.move_volume(screw, wanted, _board_screw_volumes)
			if not hand.pinch:
				held_screws.erase(index)
				_release_board_screw(screw, index)
		elif driver_hand == index:
			if hand.grip:
				var receivers: Array = []
				var target := _contact_at(pose)
				if target != null:
					receivers.append(target.head)
				driver.global_transform = session.collision.move_volume(driver, pose, driver_volumes, receivers)
				_update_driver(index, driver.global_transform, hand, delta, target != null and not driver.global_transform.is_equal_approx(pose))
			else:
				_drop_driver(driver.global_transform)
		elif not session.hand_busy(index):
			if hand.just_grip and driver_hand < 0 and pose.origin.distance_to(driver.global_position) < driver_pick_radius():
				driver_hand = index
				driver_holstered = false
				driver.global_transform = session.collision.move_volume(driver, pose, driver_volumes)
				_reset_trigger()
				_must_release = hand.press
				driver_reverse = false
				_show_driver()
				session.feedback.emit(index, 0.16)
				session.say("已拿起电动螺丝刀。把批头对准螺丝槽，再按住开关。")
			elif hand.just_pinch:
				_pick_board_screw(index, pose.origin)


func driver_pick_radius() -> float:
	if driver_holstered and is_instance_valid(chest_holster):
		return float(chest_holster.PICK_RADIUS)
	return DRIVER_PICK_RADIUS


func can_holster_driver(pose: Transform3D) -> bool:
	return is_instance_valid(chest_holster) and chest_holster.is_within_dock_zone(pose.origin)


func can_dock_driver(pose: Transform3D) -> bool:
	return can_holster_driver(pose) or can_stow_driver(pose)


func can_stow_driver(pose: Transform3D) -> bool:
	var local_pose := workbench.global_transform.affine_inverse() * pose
	var point := local_pose.origin
	if absf(point.y - DRIVER_HOME.y) > 0.035 or absf(local_pose.basis.z.y) > 0.34:
		return false
	var along := (-local_pose.basis.z).slide(Vector3.UP).normalized()
	var across := along.cross(Vector3.UP) * DRIVER_HALF_WIDTH
	var back := point - along * DRIVER_TAIL
	var tip := point + along * -DRIVER_TIP_OFFSET.z
	for edge in [back + across, back - across, tip]:
		if not DRIVER_REST_AREA.has_point(Vector2(edge.x, edge.z)):
			return false
	return true


func driver_rocker_position() -> Vector3:
	return driver.rocker_position()


func _drop_driver(pose: Transform3D) -> void:
	if can_holster_driver(pose):
		var hand_idx := driver_hand
		driver_holstered = true
		cancel_hand(hand_idx)
		if hand_idx >= 0:
			session.feedback.emit(hand_idx, 0.14)
		session.say("电动螺丝刀已挂回胸口快挂，左右手均可随时抓取。")
		return
	driver_holstered = false
	if can_stow_driver(pose):
		var local_pose := workbench.global_transform.affine_inverse() * pose
		var point := local_pose.origin
		point.y = DRIVER_HOME.y
		var along := (-local_pose.basis.z).slide(Vector3.UP).normalized()
		driver_rest = workbench.global_transform * Transform3D(Basis.looking_at(along, Vector3.UP), point)
	cancel_hand(driver_hand)


func _pick_board_screw(index: int, finger: Vector3) -> void:
	var closest: BoardScrew
	var hole_index := -1
	var distance := SCREW_PICK_RADIUS
	for screw: BoardScrew in workbench.screw_instances:
		if screw.definition_id != BoardScrew.DEFINITION_ID or held_screws.values().has(screw):
			continue
		var seated_index := -1
		if screw.state == BoardScrew.State.SEATED:
			for candidate: int in workbench.occupied_screw_holes:
				if workbench.occupied_screw_holes[candidate] == screw and _board_entry(candidate, screw).depth == 0.0:
					seated_index = candidate
					break
		if screw.state != BoardScrew.State.TRAY and seated_index < 0:
			continue
		var error := finger.distance_to(screw.to_global(Vector3.UP * BOARD_HEAD_HEIGHT))
		if error < distance:
			closest = screw
			hole_index = seated_index
			distance = error
	if closest == null:
		return
	if hole_index >= 0:
		if contact == board_fasteners[hole_index]:
			suspend_driver()
		board_fasteners.erase(hole_index)
		workbench.occupied_screw_holes.erase(hole_index)
		var seated_pose := closest.global_transform
		closest.reset_to_tray()
		closest.global_transform = seated_pose
		workbench.refresh_parts()
	held_screws[index] = closest
	var pose: Transform3D = session.hands[index].pose
	var wanted := Transform3D(Basis(pose.basis.x, pose.basis.z, -pose.basis.y), finger)
	closest.global_transform = session.collision.move_volume(closest, wanted, _board_screw_volumes)
	session.feedback.emit(index, 0.12)
	session.say("已捏起主板螺丝 #%02d。将螺杆朝下，贴近空孔上方再松手。" % closest.serial)


func _release_board_screw(screw: BoardScrew, index: int) -> void:
	var best := -1
	var best_error := INF
	if workbench.installed.has(&"board"):
		for hole_index: int in workbench.screw_targets.size():
			if workbench.occupied_screw_holes.has(hole_index):
				continue
			var hole: Node3D = workbench.screw_targets[hole_index]
			var outward := hole.global_basis.y.normalized()
			var screw_axis := screw.global_basis.y.normalized()
			var offset := screw.global_position - hole.global_position
			var height := offset.dot(outward)
			var alignment := screw_axis.dot(outward)
			if height < SEAT_AXIAL_MIN or height > SEAT_AXIAL_MAX or alignment < SEAT_ALIGNMENT:
				continue
			var radial := (offset - screw_axis * (height / alignment)).length()
			if radial <= SEAT_RADIUS and radial < best_error:
				best = hole_index
				best_error = radial
	if best < 0:
		screw.reset_to_tray()
		session.say("螺丝已回托盘。松手前将螺杆竖直对准空孔上方。")
		return
	var hole: Node3D = workbench.screw_targets[best]
	var grip_x := screw.global_basis.x
	screw.seat(screw.session_parent.to_local(hole.global_position))
	workbench.occupied_screw_holes[best] = screw
	var entry := _board_entry(best, screw)
	entry.depth = 0.0
	entry.rest_roll = Profiles.screw_turn(hole.global_basis.x, grip_x, entry.outward())
	entry.update_head()
	workbench.refresh_parts()
	session.feedback.emit(index, 0.25)
	session.say("主板螺丝 #%02d 已入孔。用驱动器拧紧。" % screw.serial)


func _board_entry(index: int, screw: BoardScrew) -> Fastener:
	var entry: Fastener = board_fasteners.get(index)
	if entry != null and entry.screw == screw and entry.complete() == (screw.state == BoardScrew.State.FASTENED):
		return entry
	entry = Fastener.new()
	entry.part = &"board"
	entry.index = index
	entry.anchor = workbench.screw_targets[index]
	entry.point = Vector3.UP * BOARD_HEAD_HEIGHT
	entry.travel = BOARD_TRAVEL
	entry.pitch = BOARD_PITCH
	entry.head = screw
	entry.screw = screw
	var outward := entry.outward()
	var lift := (screw.global_position - entry.anchor.global_position).dot(outward)
	entry.depth = entry.travel if screw.state == BoardScrew.State.FASTENED else clampf(entry.travel - lift, 0.0, entry.travel)
	entry.rest_roll = Profiles.screw_turn(entry.anchor.global_basis.x, screw.global_basis.x, outward) + TAU * entry.depth / entry.pitch
	board_fasteners[index] = entry
	return entry


func _reset_trigger() -> void:
	contact = null
	driver_running = false
	driver_stop_reason = &""
	_must_release = false
	_press_elapsed = 0.0
	_motor_speed = 0.0


func suspend_driver() -> void:
	if driver_hand < 0:
		return
	_stop_driver(&"interrupted")
	_press_amount = 0.0
	_light_amount = 0.0
	_show_driver()


func _stop_driver(reason: StringName) -> void:
	contact = null
	driver_running = false
	driver_stop_reason = reason
	_must_release = true
	_motor_speed = 0.0


func _show_driver() -> void:
	driver.update_visual(_press_amount, _light_amount, _spindle_roll, driver_reverse, driver_running, _motor_speed)


func _set_direction(index: int, reverse: bool) -> void:
	if driver_reverse == reverse:
		return
	driver_reverse = reverse
	driver.direction_changed()
	session.feedback.emit(index, 0.10)


func _update_driver(index: int, pose: Transform3D, hand: Dictionary, delta: float, obstructed: bool) -> void:
	if not hand.driver_enabled:
		suspend_driver()
		return
	if not hand.press:
		_reset_trigger()
		if hand.driver_toggle:
			_set_direction(index, not driver_reverse)
		_press_amount = move_toward(_press_amount, 0.0, delta / RELEASE_SECONDS)
		_light_amount = move_toward(_light_amount, 0.0, delta / LIGHT_RELEASE_SECONDS)
		_show_driver()
		return
	_press_amount = move_toward(_press_amount, 1.0, delta / PRESS_SECONDS)
	_light_amount = move_toward(_light_amount, 1.0, delta / PRESS_SECONDS)
	if not _must_release:
		var candidate := _contact_at(pose)
		if _press_elapsed == 0.0:
			var direction: int = hand.driver_direction
			if direction >= 0:
				_set_direction(index, direction == 1)
			contact = candidate
			if contact != null:
				# A PH2 bit seats in any of the four equivalent phases.
				var slot := Profiles.screw_turn(pose.basis.x, contact.head.global_basis.x, contact.outward())
				var quarter := TAU / 4.0
				_spindle_roll += wrapf(slot - _spindle_roll, -quarter * 0.5, quarter * 0.5)
				session.feedback.emit(index, 0.12)
		if contact == null or candidate != contact:
			_stop_driver(&"obstructed" if obstructed else &"alignment")
			session.say("工具被挡住了。松开开关，移开挡在螺槽前的部件。" if obstructed else "批头未咬合。松开开关，对准螺槽后再启动。")
		else:
			var motor_delta := minf(delta, maxf(0.0, _press_elapsed + delta - START_SECONDS))
			_press_elapsed += delta
			if motor_delta > 0.0:
				_advance_drive(index, contact, motor_delta)
	_show_driver()


func _advance_drive(index: int, target: Fastener, delta: float) -> void:
	var before := target.depth
	var limit := 0.0 if driver_reverse else target.travel
	if not driver_reverse and target.alternate_lead > 0.0:
		var partner: Fastener = mount_fasteners[target.part][1 - target.index]
		limit = clampf(partner.depth + target.alternate_lead, before, target.travel)
	var remaining := absf(limit - before)
	var ramp := smoothstep(START_SECONDS, PRESS_SECONDS, _press_elapsed)
	var slowdown := smoothstep(0.0, SLOWDOWN_ANGLE, remaining * TAU / target.pitch)
	_motor_speed = ramp * lerpf(0.25, 1.0, slowdown)
	var advance := _motor_speed * MOTOR_RADIANS_PER_SECOND * delta / TAU * target.pitch
	var finished := remaining <= advance + END_TOLERANCE
	target.depth = limit if finished else move_toward(before, limit, advance)
	var accepted := target.depth - before
	_spindle_roll = fposmod(_spindle_roll - accepted * TAU / target.pitch, TAU)
	driver_running = accepted != 0.0
	if driver_running:
		_apply_drive(index, target, before)
	if finished:
		if not driver_reverse and limit < target.travel:
			_stop_driver(&"alternate")
			session.say("散热器需交替拧紧。松开开关，改拧另一侧。")
			session.feedback.emit(index, 0.18)
		else:
			_stop_driver(&"loose" if driver_reverse else &"tight")
			if accepted == 0.0:
				session.say("螺丝已旋松到位。" if driver_reverse else "螺丝已拧紧到位。")
			driver.stop_feedback(not driver_reverse)
			if accepted != 0.0:
				drive_limit_reached.emit(target.part, target.index, driver_reverse)
	elif floori(before / target.pitch) != floori(target.depth / target.pitch):
		session.feedback.emit(index, 0.09)


func _apply_drive(index: int, target: Fastener, before: float) -> void:
	target.update_head()
	match target.part:
		&"m2_cover":
			session.controls.m2_cover.report_drive(index, target)
		&"stock_screw", &"kit_screw":
			session.controls.cooler_mount.report_drive(index, target)
		_:
			if target.complete() != (before == target.travel):
				workbench.refresh_parts()
			if target.complete() or target.depth == 0.0:
				_report_drive(target)
				session.feedback.emit(index, 0.45 if target.complete() else 0.24)


func _contact_at(pose: Transform3D) -> Fastener:
	var tip := pose * DRIVER_TIP_OFFSET
	var tool_outward := pose.basis.z.normalized()
	var targets: Array[Fastener] = []
	if workbench.installed.has(&"board"):
		for index: int in workbench.occupied_screw_holes:
			var screw: BoardScrew = workbench.occupied_screw_holes[index]
			if screw.state in [BoardScrew.State.SEATED, BoardScrew.State.FASTENED]:
				var target := _board_entry(index, screw)
				if _touches(target, tip, tool_outward):
					targets.append(target)
	for id: StringName in mount_fasteners:
		if not workbench.installed.has(id):
			continue
		for target: Fastener in mount_fasteners[id]:
			if is_instance_valid(target.anchor) and _touches(target, tip, tool_outward):
				targets.append(target)
	var cover: Fastener = session.controls.m2_cover.drive_target(tip, tool_outward)
	var bracket: Fastener = session.controls.cooler_mount.drive_target(tip, tool_outward)
	if cover != null:
		targets.append(cover)
	if bracket != null:
		targets.append(bracket)
	var closest: Fastener
	var distance := INF
	for target in targets:
		var error := tip.distance_squared_to(target.contact_point())
		if error < distance:
			distance = error
			closest = target
	return closest


func _touches(target: Fastener, tip: Vector3, tool_outward: Vector3) -> bool:
	var outward := target.outward()
	if tool_outward.dot(outward) < DRIVE_ALIGNMENT:
		return false
	var offset := tip - target.contact_point()
	var axial := offset.dot(outward)
	return axial >= -DRIVE_BELOW and axial <= DRIVE_ABOVE and offset.slide(outward).length_squared() <= DRIVE_RADIUS * DRIVE_RADIUS


func _report_drive(target: Fastener) -> void:
	var part: Dictionary = workbench.parts.get(target.part, {})
	var label: String = part.get("label", String(target.part))
	if not target.complete():
		session.say("%s螺丝已退松。" % label)
	elif target.part == &"board":
		var count: int = workbench.fastened_screw_count()
		var total: int = workbench.screw_targets.size()
		session.say("主板固定完成。" if count == total else "主板螺丝已紧固（%d / %d）。" % [count, total])
	else:
		session.say("%s固定完成。" % label if secured(target.part) else "%s第 %d 颗螺丝已紧固。" % [label, target.index + 1])


## Profile points are the fully fastened top of each head in anchor-local meters.
## Axis points out of the mounting surface. Pitch, travel and optional alternate_lead use meters.
func register_mounts(part: StringName, anchor: Node3D, profile: Dictionary) -> void:
	var points: Array = profile.get("points", [])
	var axis: Vector3 = profile.get("axis", Vector3.UP)
	var pitch: float = profile.get("pitch", MOUNT_PITCH)
	var travel: float = profile.get("travel", MOUNT_TRAVEL)
	var lead: float = profile.get("alternate_lead", 0.0)
	if not is_instance_valid(anchor) or not anchor.is_inside_tree() or not axis.is_finite() or axis.is_zero_approx() or not is_finite(pitch) or pitch <= 0.0 or not is_finite(travel) or travel <= 0.0 or points.is_empty():
		return
	for point in points:
		if not (point is Vector3 and point.is_finite()):
			return
	if mount_fasteners.has(part):
		if contact != null and contact.part == part:
			suspend_driver()
		for old: Fastener in mount_fasteners[part]:
			old.head.hide()
			old.head.queue_free()
	var entries: Array[Fastener] = []
	for index: int in points.size():
		var entry := Fastener.new()
		entry.part = part
		entry.index = index
		entry.anchor = anchor
		entry.point = points[index]
		entry.axis = axis.normalized()
		entry.pitch = pitch
		entry.travel = travel
		entry.alternate_lead = lead if points.size() == 2 else 0.0
		entry.head = Node3D.new()
		entry.head.name = "%sFastener%d" % [part, index + 1]
		add_child(entry.head, true)
		_cylinder(entry.head, 0.0034, 0.0018, Color("af9b6e")).position.y = -0.00092
		if part == &"cooler":
			_cylinder(entry.head, 0.0016, 0.0048, Color("878d90")).position.y = -0.004
		for size: Vector3 in [Vector3(0.0034, 0.00013, 0.00062), Vector3(0.00062, 0.00013, 0.0034)]:
			_box(entry.head, size, Vector3.ZERO, Color("2e3339"))
		entries.append(entry)
	mount_fasteners[part] = entries
	_sync_mounts()


func secured(part: StringName) -> bool:
	if not workbench.installed.has(part):
		return false
	if part == &"board":
		return workbench.fastened_screw_count() == workbench.screw_targets.size()
	if not mount_fasteners.has(part):
		return false
	for entry: Fastener in mount_fasteners[part]:
		if not is_instance_valid(entry.anchor) or not entry.complete():
			return false
	return true


func mount_clear(part: StringName) -> bool:
	if not workbench.installed.has(part) or not mount_fasteners.has(part):
		return false
	for entry: Fastener in mount_fasteners[part]:
		if not is_instance_valid(entry.anchor) or entry.depth != 0.0:
			return false
	return true


func _sync_mounts() -> void:
	for part: StringName in mount_fasteners:
		for entry: Fastener in mount_fasteners[part]:
			var installed: bool = workbench.installed.has(part) and is_instance_valid(entry.anchor)
			var removing_cooler: bool = part == &"cooler" and session.pending_removal and session.part_id == part
			entry.head.visible = installed and not removing_cooler
			if installed and part == &"gpu" and session.pending_removal and session.part_id == part:
				# The released bracket screw is set beside the motherboard screw pile
				# before both hands lift the card through the rear opening.
				var pile: Node3D = workbench.screw_piles[BoardScrew.DEFINITION_ID]
				entry.head.global_position = pile.global_position + Vector3(0.025, 0.0018, 0)
			elif installed and not removing_cooler:
				entry.update_head()
			elif not installed:
				entry.depth = 0.0
	if cooler_ears != null:
		cooler_ears.visible = workbench.installed.has(&"cooler")
		if cooler_ears.visible:
			var anchor: Node3D = workbench.slot_nodes[&"cooler"].model
			cooler_ears.global_transform = anchor.global_transform


func _register_workbench_mounts() -> void:
	# The deep cooler screws use accessible stand-ins beside the heatsink. The PSU
	# pattern follows the training case; the fan points use the imported hole spacing.
	for id: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		if not workbench.slot_nodes.has(id):
			continue
		var part: Dictionary = workbench.parts[id]
		var size: Vector3 = part.size
		var mount: Vector3 = part.mount
		var anchor: Node3D = workbench.slot_nodes[id].model
		var points: Array[Vector3] = []
		var profile := {"axis": Vector3.UP}
		match id:
			&"cooler":
				# Use the real SecuFirm2 spring-screw seats on the crossbar between the
				# twin towers, directly above the AM5 mounting bridges. Hide the static
				# baked screw heads so these live rotating fasteners replace them cleanly.
				for baked_name in ["SecuFirm spring screw", "SecuFirm spring screw_001"]:
					var baked := anchor.find_child(baked_name, true, false) as Node3D
					if baked != null:
						baked.hide()
				for side: float in [-1.0, 1.0]:
					points.append(Vector3(side * 0.036, -0.06575, 0.0))
				profile["alternate_lead"] = MOUNT_PITCH
			&"gpu":
				points.append(Vector3.LEFT * size.x * 0.5 + preload("res://workbench/north_chassis.gd").GPU_SCREW_OFFSET)
			&"psu":
				var plate := preload("res://assembly/precision_kit.gd")
				var head_x: float = -size.x * 0.5 - plate.PSU_PLATE_THICKNESS - 0.00184
				for yz: Vector2 in plate.PSU_SCREW_YZ:
					points.append(Vector3(head_x, yz.x, yz.y))
				profile["axis"] = Vector3.LEFT
			&"fan":
				for y: float in [-0.052, 0.052]:
					for z: float in [-0.052, 0.052]:
						points.append(Vector3(0.127 - mount.x, y, z))
				profile["axis"] = Vector3.LEFT
		profile["points"] = points
		register_mounts(id, anchor, profile)


func _cylinder(parent: Node3D, radius: float, length: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 16
	return _mesh(parent, mesh, color)


func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_mesh(parent, mesh, color).position = at


func _mesh(parent: Node3D, mesh: Mesh, color: Color) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	piece.mesh = mesh
	piece.material_override = material
	parent.add_child(piece)
	return piece
