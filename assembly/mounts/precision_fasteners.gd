extends Node3D

const Profiles := preload("res://assembly/precision_profiles.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

const DRIVER_TIP_OFFSET := Vector3(0.0, 0.0, -0.105)
const DRIVER_HOME := Vector3(-0.52, 0.8824, -0.342)
const DRIVER_REST_AREA := Rect2(Vector2(-0.775, -0.371), Vector2(0.55, 0.039))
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
const MAX_HAND_STEP := 0.012
const MOUNT_PITCH := 0.0008 # Simulation values for mount profiles with no verified thread geometry.
const MOUNT_TRAVEL := 0.0024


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
		return is_equal_approx(depth, travel)

	func update_head() -> void:
		var basis := anchor.global_basis.orthonormalized() * Basis(Quaternion(Vector3.UP, axis))
		var contact := contact_point()
		var roll := rest_roll - TAU * depth / pitch
		if screw != null:
			contact -= outward() * BOARD_HEAD_HEIGHT
			screw.state = BoardScrew.State.FASTENED if complete() else BoardScrew.State.SEATED
		head.global_transform = Transform3D(basis.rotated(outward(), roll), contact)


var session: Node3D
var workbench: Node3D
var driver: Node3D
var cooler_ears: Node3D
var driver_hand := -1
var driver_rest: Transform3D
var held_screws: Dictionary[int, BoardScrew] = {}
var board_fasteners: Dictionary[int, Fastener] = {}
var mount_fasteners: Dictionary[StringName, Array] = {}
var contact: Fastener
var previous_drive_pose: Transform3D
var alternate_notice := false


func setup(hand_session: Node3D, bench: Node3D) -> void:
	session = hand_session
	workbench = bench
	driver = Node3D.new()
	driver.name = "PrecisionDriver"
	add_child(driver)
	var handle := _cylinder(driver, 0.012, 0.066, Color("225369"))
	handle.rotation.x = PI * 0.5
	for z in [-0.024, 0.018]:
		var ring := _cylinder(driver, 0.0124, 0.003, Color("e3ad61"))
		ring.rotation.x = PI * 0.5
		ring.position.z = z
	var shaft := _cylinder(driver, 0.0021, 0.064, Color("8c9ba8"))
	shaft.rotation.x = PI * 0.5
	shaft.position.z = -0.065
	for size: Vector3 in [Vector3(0.0018, 0.0007, 0.008), Vector3(0.0007, 0.0018, 0.008)]:
		_box(driver, size, Vector3(0, 0, DRIVER_TIP_OFFSET.z + 0.004), Color("55626c"))
	_register_workbench_mounts()
	reset()


func reset() -> void:
	for index: int in held_screws.keys():
		cancel_hand(index)
	driver_hand = -1
	_clear_contact()
	board_fasteners.clear()
	driver_rest = workbench.global_transform * Transform3D(Basis(Vector3.UP, -PI * 0.5), DRIVER_HOME)
	driver.global_transform = driver_rest
	for points: Array in mount_fasteners.values():
		for entry: Fastener in points:
			entry.depth = 0.0
	_sync_mounts()


## Desktop and XR both pick physical screws from the same tray.
func return_classic_inventory_to_tray() -> void:
	var stacks: Dictionary = workbench.screw_inventory
	for stack: Array in stacks.values():
		for screw: BoardScrew in stack:
			screw.reset_to_tray()
	stacks.clear()
	workbench.selected_screw_type = ""


func occupied(index: int) -> bool:
	return driver_hand == index or held_screws.has(index)


## The driver's -Z points to the bit. In a cylinder grip the index finger lies
## nearest the bit and the shaft crosses the row of knuckles, on either hand.
func driver_visual_hand(hand: Dictionary, index: int) -> Dictionary:
	var shown := hand.duplicate()
	# On the mat there is no room for a fist below the handle. Take it from
	# above with two fingertips and close the rest of the hand as it lifts.
	if not is_instance_valid(workbench.precision_xr) and driver.global_position.distance_to(driver_rest.origin) < 0.041 and absf(driver.global_basis.z.y) < 0.20:
		var along := driver.global_basis.z.slide(Vector3.UP).normalized()
		# The two pinch pads span local X, across the diameter of the handle.
		var thumb_axis := Vector3.UP.cross(along) * (1.0 if index == 1 else -1.0)
		shown.pose = Transform3D(Basis(thumb_axis, Vector3.UP, thumb_axis.cross(Vector3.UP)), driver.global_position)
		shown.grip_style = &"precision_pinch"
		shown.grip_thickness = 0.024
		return shown
	var knuckles := driver.global_basis.z * (1.0 if index == 1 else -1.0)
	var dorsal := driver.global_basis.y
	shown.pose = Transform3D(Basis(knuckles, dorsal, knuckles.cross(dorsal)), driver.global_position)
	shown.grip_style = &"driver_handle"
	return shown


func cancel_hand(index: int) -> void:
	if driver_hand == index:
		driver_hand = -1
		driver.global_transform = driver_rest
		_clear_contact()
	if held_screws.has(index):
		held_screws[index].reset_to_tray()
		held_screws.erase(index)


func tick(delta: float) -> void:
	_sync_mounts()
	if workbench.powered:
		_clear_contact()
		return
	for index: int in session.hands.size():
		var hand: Dictionary = session.hands[index]
		if hand.frozen:
			if driver_hand == index:
				_clear_contact() # Reacquire the screw at the first reliable angle.
			continue
		if not hand.get("active", false):
			cancel_hand(index)
			continue
		var pose: Transform3D = hand.pose
		if held_screws.has(index):
			var screw := held_screws[index]
			screw.global_transform = Transform3D(Basis(pose.basis.x, pose.basis.z, -pose.basis.y), pose.origin)
			if not hand.pinch:
				held_screws.erase(index)
				_release_board_screw(screw, index)
		elif driver_hand == index:
			if hand.grip:
				driver.global_transform = pose
				_update_driver(index, pose, hand.press, delta)
			else:
				_drop_driver(pose)
		elif not session.hand_busy(index):
			if hand.just_grip and driver_hand < 0 and pose.origin.distance_to(driver.global_position) < DRIVER_PICK_RADIUS:
				driver_hand = index
				driver.global_transform = pose
				_clear_contact()
				session.feedback.emit(index, 0.16)
				session.say("握住驱动器，把批头对准螺丝槽，轻按并转动手腕。")
			elif hand.just_pinch:
				_pick_board_screw(index, pose.origin)


func _drop_driver(pose: Transform3D) -> void:
	var local_pose := workbench.global_transform.affine_inverse() * pose
	var point := local_pose.origin
	var along := (-local_pose.basis.z).slide(Vector3.UP).normalized()
	if absf(point.y - DRIVER_HOME.y) <= 0.035 and absf(local_pose.basis.z.y) <= 0.34:
		var back := point - along * 0.046
		var tip := point + along * 0.109
		if DRIVER_REST_AREA.has_point(Vector2(back.x, back.z)) and DRIVER_REST_AREA.has_point(Vector2(tip.x, tip.z)):
			point.y = DRIVER_HOME.y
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
				if workbench.occupied_screw_holes[candidate] == screw and is_zero_approx(_board_entry(candidate, screw).depth):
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
			_clear_contact()
		board_fasteners.erase(hole_index)
		workbench.occupied_screw_holes.erase(hole_index)
		closest.reset_to_tray()
		workbench.refresh_parts()
	held_screws[index] = closest
	var pose: Transform3D = session.hands[index].pose
	closest.global_transform = Transform3D(Basis(pose.basis.x, pose.basis.z, -pose.basis.y), finger)
	session.feedback.emit(index, 0.12)
	session.say("已捏起主板螺丝 #%02d。将螺杆朝下，贴近空孔上方再松手。" % closest.serial)


func _release_board_screw(screw: BoardScrew, index: int) -> void:
	var best := -1
	var best_error := INF
	if workbench.installed.has(&"board"):
		for hole_index: int in workbench.screw_targets.size():
			if workbench.occupied_screw_holes.has(hole_index):
				continue
			var hole: Area3D = workbench.screw_targets[hole_index]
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
	var hole: Area3D = workbench.screw_targets[best]
	var grip_x := screw.global_basis.x
	screw.seat(screw.session_parent.to_local(hole.global_position))
	workbench.occupied_screw_holes[best] = screw
	var entry := _board_entry(best, screw)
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


func _clear_contact() -> void:
	contact = null
	alternate_notice = false


func _update_driver(index: int, pose: Transform3D, press: bool, delta: float) -> void:
	if not press:
		_clear_contact()
		return
	var target := _contact_at(pose)
	if target == null:
		_clear_contact()
		return
	if target != contact:
		contact = target
		alternate_notice = false
		previous_drive_pose = pose
		session.feedback.emit(index, 0.12)
		return
	var previous := previous_drive_pose
	previous_drive_pose = pose
	var angle := Profiles.screw_turn(previous.basis.x, pose.basis.x, target.outward())
	var angle_limit := minf(deg_to_rad(42.0), maxf(deg_to_rad(8.0), delta * deg_to_rad(1800.0)))
	if previous.origin.distance_to(pose.origin) > MAX_HAND_STEP or absf(angle) > angle_limit:
		_clear_contact()
		return
	var old_depth := target.depth
	var desired := clampf(old_depth - angle / TAU * target.pitch, 0.0, target.travel)
	if desired > old_depth and target.alternate_lead > 0.0:
		var partner: Fastener = mount_fasteners[target.part][1 - target.index]
		var limit := maxf(old_depth, partner.depth + target.alternate_lead)
		if desired > limit:
			desired = limit
			if not alternate_notice:
				session.say("交替拧紧散热器的两颗螺丝，先转动另一侧。")
				alternate_notice = true
	if desired == old_depth:
		return
	var was_complete := target.complete()
	target.depth = desired
	if target.screw != null and target.screw.tighten_animation:
		target.screw.tighten_animation.kill()
		target.screw.tighten_animation = null
	target.update_head()
	if target.complete() != was_complete:
		workbench.refresh_parts()
		session.feedback.emit(index, 0.45 if target.complete() else 0.2)
		_report_drive(target)
	elif floori(old_depth / target.pitch) != floori(desired / target.pitch):
		session.feedback.emit(index, 0.09)


func _contact_at(pose: Transform3D) -> Fastener:
	var tip := pose * DRIVER_TIP_OFFSET
	var tool_outward := pose.basis.z.normalized()
	if workbench.installed.has(&"board"):
		for index: int in workbench.occupied_screw_holes:
			var screw: BoardScrew = workbench.occupied_screw_holes[index]
			if screw.state == BoardScrew.State.SEATED or screw.state == BoardScrew.State.FASTENED:
				var target := _board_entry(index, screw)
				if _touches(target, tip, tool_outward):
					return target
	for id: StringName in mount_fasteners:
		if not workbench.installed.has(id):
			continue
		for target: Fastener in mount_fasteners[id]:
			if is_instance_valid(target.anchor) and _touches(target, tip, tool_outward):
				return target
	return null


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
		session.say("主板固定完成。抬起 AM5 压杆，继续安装 CPU。" if count == total else "主板螺丝已紧固（%d / %d）。" % [count, total])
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
			_clear_contact()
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
		for size: Vector3 in [Vector3(0.0034, 0.00013, 0.00062), Vector3(0.00062, 0.00013, 0.0034)]:
			_box(entry.head, size, Vector3.ZERO, Color("2e3339"))
		entries.append(entry)
	mount_fasteners[part] = entries
	_sync_mounts()


func apply_classic_mounts(changes: Dictionary[StringName, bool]) -> void:
	var passed_post: bool = changes.get(&"post", false)
	for id: StringName in mount_fasteners:
		if not changes.has(id) and not passed_post:
			continue
		for entry: Fastener in mount_fasteners[id]:
			entry.depth = entry.travel if workbench.installed.has(id) else 0.0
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
		if not is_instance_valid(entry.anchor) or not is_zero_approx(entry.depth):
			return false
	return true


func _sync_mounts() -> void:
	for part: StringName in mount_fasteners:
		for entry: Fastener in mount_fasteners[part]:
			var installed: bool = workbench.installed.has(part) and is_instance_valid(entry.anchor)
			entry.head.visible = installed
			if installed:
				entry.update_head()
			else:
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
				cooler_ears = Node3D.new()
				cooler_ears.name = "CoolerTrainingBrackets"
				add_child(cooler_ears)
				var ear_x := size.x * 0.5 + 0.014
				var ear_y := -size.y * 0.5 + 0.017
				for side: float in [-1.0, 1.0]:
					points.append(Vector3(side * ear_x, ear_y, 0.0))
					_box(cooler_ears, Vector3(0.024, 0.003, 0.020), Vector3(side * (ear_x - 0.007), ear_y - 0.0033, 0.0), Color("878d90"))
				profile["alternate_lead"] = MOUNT_PITCH
			&"gpu":
				points.append(Vector3(-size.x * 0.5 + 0.005, 0.0547, 0.0))
			&"psu":
				var plate := preload("res://assembly/precision_kit.gd")
				var head_x: float = -size.x * 0.5 - plate.PSU_PLATE_THICKNESS - 0.00184
				for yz: Vector2 in plate.PSU_SCREW_YZ:
					points.append(Vector3(head_x, yz.x, yz.y))
				profile["axis"] = Vector3.LEFT
			&"fan":
				for y: float in [-0.052, 0.052]:
					for z: float in [-0.052, 0.052]:
						points.append(Vector3(0.131 - mount.x, y, z))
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
