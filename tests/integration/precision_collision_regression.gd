extends SceneTree

const MAIN := preload("res://workbench/main.tscn")
const Profiles := preload("res://assembly/precision_profiles.gd")
const BenchControls := preload("res://assembly/precision_bench_controls.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const STEP := 1.0 / 60.0


func _initialize() -> void:
	call_deferred("_run")


var _failures := 0


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _sample(session: Node3D, pose: Transform3D, grip := true, pinch := false) -> void:
	session.set_hand(1, pose, pinch, grip, false, true)
	session.update_hands(STEP)


func _run() -> void:
	var game := MAIN.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	var session: Node3D = game.precision
	var tools: Node3D = session.tools
	var rest: Transform3D = tools.driver_rest
	_sample(session, rest)
	_check(tools.driver_hand == 1, "Shared hand input failed to pick up the driver")
	_sample(session, rest.translated(Vector3.DOWN * 0.20))
	_check(tools.driver.global_position.y >= rest.origin.y - 0.001, "Driver tunneled through the table in one 200 mm sample")

	# Rotating in place tests the bit's arc independently of palm translation.
	var tilt := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0) * rest.basis, rest.origin)
	_sample(session, tilt)
	var tip: Vector3 = tools.driver.global_transform * tools.DRIVER_TIP_OFFSET
	_check(tip.y >= rest.origin.y - 0.012, "Driver rotation swept its bit below the tabletop")

	var above := Transform3D(rest.basis, Vector3(0.67, 1.25, 0.0))
	_sample(session, Transform3D(rest.basis, Vector3(rest.origin.x, above.origin.y, rest.origin.z)))
	_sample(session, above)
	var outside := Transform3D(above.basis, Vector3(0.67, 1.004, 0.0))
	_sample(session, outside)
	_check(tools.driver.global_transform.is_equal_approx(outside), "Driver could not move freely outside the case")
	_sample(session, Transform3D(outside.basis, Vector3(0.34, outside.origin.y, 0.0)))
	_check(tools.driver.global_position.x >= 0.54, "Driver went through the front case panel")

	_sample(session, above)
	var opening := Transform3D(rest.basis, Vector3(0.33, 1.25, 0.0))
	_sample(session, opening)
	var inside := opening.translated(Vector3.DOWN * 0.25)
	_sample(session, inside)
	_check(tools.driver.global_transform.is_equal_approx(inside), "Driver could not enter through the open case side")
	_sample(session, inside, false)

	var cpu: Node3D = game.source_nodes[&"cpu"].model
	var pick := cpu.global_transform * Transform3D(Basis.IDENTITY, Vector3(-game.parts[&"cpu"].size.x * 0.5, 0, 0))
	_sample(session, pick, false, true)
	_check(session.part_id == &"cpu", "Shared hand input failed to pick up the CPU")
	if session.part_id == &"cpu":
		_sample(session, pick.translated(Vector3.DOWN * 0.20), false, true)
		_check(session.item.global_position.y >= 0.876, "Held CPU tunneled through its work surface")
	_sample(session, pick, false)
	_check_board(game)
	_check_cooler(game)
	print("Collision regression failures: ", _failures)
	quit(int(_failures > 0))


func _check_board(game: Node3D) -> void:
	var session: Node3D = game.precision
	var board: Node3D = game.source_nodes[&"board"].model
	var pcb := board.get_node("PCB") as MeshInstance3D
	var vrm := board.get_node("VRMSide") as MeshInstance3D
	var pads: Array = Profiles.part(&"board", game.parts[&"board"].size).pads
	var pickup := board.global_transform
	_check_preloaded_board_tracking_loss(game, pickup, pads)
	var m2: Node3D = session.controls.m2_cover
	m2._location = M2Cover.Location.TRAY
	m2.clear_contacts()
	var parked_cover := (m2.cover as Node3D).global_transform
	_board_pickup(session, pickup, pads)
	var held: bool = session.part_id == &"board" and session.secondary == 1
	_check(held, "Shared input failed to pick up the board with two hands")
	if not held:
		return

	# The first push reaches the mat. Another downwards sample must not deepen contact.
	var into_mat := pickup.translated(Vector3.DOWN * 0.020)
	_board_sample(session, into_mat, pads)
	var at_mat := board.global_position.y
	_board_sample(session, into_mat, pads)
	_check(board.global_position.y >= at_mat - 0.0002 and at_mat >= pickup.origin.y - 0.0015,
		"Pressing the board against the mat must not deepen contact")

	var raised := pickup.translated(Vector3.UP * 0.33)
	for step in range(1, 34):
		_board_sample(session, pickup.translated(Vector3.UP * (0.010 * step)), pads)
	_check(board.global_transform.is_equal_approx(raised), "Board lift reached %.2f of 330 mm" % ((board.global_position.y - pickup.origin.y) * 1000.0))
	_check((m2.cover as Node3D).global_transform.is_equal_approx(parked_cover), "A cover parked in its tray must stay behind")
	var cap := _highest_vertex(vrm)
	var pcb_top := (pcb.global_transform * pcb.get_aabb()).end.y
	var lip_bottom := (cap.y + pcb_top) * 0.5 + 0.030
	var lip := Node3D.new()
	game.add_child(lip)
	lip.global_position = Vector3(cap.x, lip_bottom, cap.z)
	session.collision.register_box(lip, AABB(Vector3(-0.012, 0.0, -0.012), Vector3(0.024, 0.010, 0.024)))
	var obstructed := raised.translated(Vector3.UP * 0.030)
	_check(lip_bottom - pcb_top - 0.030 >= 0.009, "Raised lip must leave about 10 mm of PCB clearance")
	_board_sample(session, obstructed, pads)
	var penetration := _highest_vertex(vrm).y - lip_bottom
	var clearance := lip_bottom - (pcb.global_transform * pcb.get_aabb()).end.y
	print("Board lift: VRM clearance %.2f mm, PCB clearance %.2f mm" % [-penetration * 1000.0, clearance * 1000.0])
	_check(penetration <= 0.001, "Board VRM cap penetrated the raised lip by %.2f mm with %.2f mm of PCB clearance" % [penetration * 1000.0, clearance * 1000.0])

	lip.hide()
	_board_sample(session, obstructed, pads)
	_check(board.global_transform.is_equal_approx(obstructed), "Board must keep moving once the lip is removed")
	_board_sample(session, raised, pads)
	_check_board_roll(session, pcb, vrm, raised, pads, lip)
	_board_sample(session, raised, pads, false)
	_check(board.global_transform.is_equal_approx(pickup), "Releasing both hands must return the board to the mat")
	_check_board_seat(game, pcb, pickup, pads, lip)
	game.reset_build()
	_check_board_seat(game, pcb, pickup, pads, lip, true)
	lip.queue_free()


func _check_preloaded_board_tracking_loss(game: Node3D, pickup: Transform3D, pads: Array) -> void:
	var session: Node3D = game.precision
	var fitted: Array[Node3D] = []
	var poses: Array[Transform3D] = []
	for id in [&"cpu", &"ram_a", &"ram_b", &"ssd"]:
		game.installed[id] = true
		fitted.append(game.slot_nodes[id].model)
	game.ssd_fastened = true
	game.refresh_parts()
	fitted.append(game.latch_model)
	fitted.append(session.controls.m2_cover.cover)
	for part in fitted:
		poses.append(part.global_transform)
	_board_pickup(session, pickup, pads)
	var lifted := pickup.translated(Vector3.UP * 0.080)
	_board_sample(session, lifted, pads)
	for index in fitted.size():
		_check(fitted[index].global_transform.is_equal_approx(lifted * pickup.affine_inverse() * poses[index]),
			"Preloaded board must carry part %d in its original seated pose" % index)
	session.set_hand(0, Transform3D.IDENTITY, false, false, false, false)
	session.update_hands(STEP)
	_check(session.part_id == &"" and session.tray.is_on_bench(), "Loss of primary hand tracking must return the board to the mat")
	for index in fitted.size():
		_check(fitted[index].global_transform.is_equal_approx(poses[index]) and fitted[index].is_visible_in_tree(),
			"Tracking loss must restore preloaded part %d and its visibility" % index)
	for id in [&"cpu", &"ram_a", &"ram_b", &"ssd"]:
		game.installed.erase(id)
	game.ssd_fastened = false
	game.refresh_parts()


func _check_board_roll(session: Node3D, pcb: MeshInstance3D, vrm: MeshInstance3D, raised: Transform3D, pads: Array, lip: Node3D) -> void:
	var rolled := Transform3D(raised.basis * Basis(Vector3.BACK, deg_to_rad(-15.0)), raised.origin)
	var delta := rolled * raised.affine_inverse()
	var cap := _highest_vertex(vrm, delta)
	var pcb_top := (delta * pcb.global_transform * pcb.get_aabb()).end.y
	var lip_bottom := (cap.y + maxf(pcb_top, _highest_vertex(vrm).y)) * 0.5
	_check(cap.y > lip_bottom + 0.004 and pcb_top < lip_bottom, "Roll fixture must intersect the VRM without touching the PCB")
	lip.global_position = Vector3(cap.x, lip_bottom, cap.z)
	lip.show()
	_board_sample(session, rolled, pads)
	var board := pcb.get_parent_node_3d()
	_check(not board.global_transform.is_equal_approx(rolled) and _highest_vertex(vrm).y <= lip_bottom + 0.001,
		"Board must stop an obstructed rotation with its center fixed")
	lip.hide()
	_board_sample(session, rolled, pads)
	_check(board.global_transform.is_equal_approx(rolled), "Board must resume rotation once the lip is removed")


func _check_board_seat(game: Node3D, pcb: MeshInstance3D, pickup: Transform3D, pads: Array, lip: Node3D, preloaded := false) -> void:
	var session: Node3D = game.precision
	game.installed[&"standoff"] = true
	var components: Array[StringName] = []
	if preloaded:
		components.assign([&"cpu", &"ram_a", &"ram_b", &"ssd"])
		for id in components:
			game.installed[id] = true
		game.ssd_fastened = true
	game.refresh_parts()
	var before: Array[Transform3D] = []
	for id in components:
		before.append(game.slot_nodes[id].model.global_transform)
	var configuration := "Preloaded board" if preloaded else "Empty board"
	_board_pickup(session, pickup, pads)
	var above_mat := pickup.translated(Vector3.UP * 0.40)
	for step in range(1, 41):
		_board_sample(session, pickup.interpolate_with(above_mat, step / 40.0), pads)
	var mounted: Node3D = game.slot_nodes[&"board"].model
	var mount := mounted.global_transform
	# Lower the I/O housing on the inside of the rear panel, then slide it into the opening.
	var above_case := Transform3D(mount.basis, Vector3(mount.origin.x + 0.030, above_mat.origin.y, mount.origin.z))
	for step in range(1, 41):
		_board_sample(session, above_mat.interpolate_with(above_case, step / 40.0), pads)
	var entry := mount.translated(Vector3.UP * 0.0025)
	var above_seat := Transform3D(mount.basis, Vector3(mount.origin.x, above_case.origin.y, mount.origin.z))
	_board_sample(session, above_seat, pads)
	_board_sample(session, entry, pads)
	_check(session.item.global_position.y > entry.origin.y + 0.01 and not session.guide_entered,
		"%s must clear the rear window rim before it can reach the tray" % configuration)
	_board_sample(session, above_seat, pads)
	_board_sample(session, above_case, pads)
	_board_sample(session, entry.translated(Vector3.RIGHT * 0.030), pads)
	_board_sample(session, entry, pads)
	_check(session.guide_entered, "%s must reach the tray alignment guides" % configuration)

	# The obstruction only intrudes into the last 0.8 mm of the seating path.
	var bottom := (mount * pcb.transform * pcb.get_aabb()).position.y
	lip.global_position = Vector3(mount.origin.x, bottom + 0.0008 - 0.010, mount.origin.z)
	lip.show()
	_board_sample(session, mount.translated(Vector3.UP * 0.00095), pads)
	_check(not game.installed.has(&"board"), "Board must validate the exact seat before committing")
	lip.hide()
	_board_sample(session, mount, pads)
	_check(game.installed.has(&"board") and mounted.global_transform.is_equal_approx(mount),
		"%s must seat on the tray once the obstruction is removed" % configuration)
	for index in components.size():
		var id := components[index]
		var component: Node3D = game.slot_nodes[id].model
		_check(component.is_visible_in_tree() and component.global_transform.is_equal_approx(mount * pickup.affine_inverse() * before[index]),
			"%s must seat with the board and keep its socket alignment" % id)
	_check(game.screw_targets.size() == 9 and game.screw_targets.all(func(target): return target.is_visible_in_tree()),
		"%s aligns with all nine tray screw targets" % configuration)
	if not preloaded:
		_check_board_mount_geometry(game, mounted.get_node("PCB"))
	_board_sample(session, mount, pads, false)


func _check_board_mount_geometry(game: Node3D, pcb: MeshInstance3D) -> void:
	var pcb_points: PackedVector3Array = pcb.global_transform * pcb.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var supports: Array = game.slot_nodes[&"standoff"].model.find_children("*", "MeshInstance3D", true, false)
	supports.append(game.get_node("FractalNorthChassis/Geometry"))
	var support_points := PackedVector3Array()
	for support: MeshInstance3D in supports:
		support_points.append_array(support.global_transform * support.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	for target: Node3D in game.screw_targets:
		var center := Vector2(target.global_position.x, target.global_position.z)
		# The 3.64 mm drilled bore has vertices on both faces of the laminate.
		var bore := _nearby_vertices(pcb_points, center, 0.004)
		var flange := _nearby_vertices(support_points, center, 0.003, bore.end.y + 0.002)
		var axis := Vector2(bore.get_center().x, bore.get_center().z)
		_check(axis.distance_to(center) < 0.0001 and absf(bore.size.x - 0.00364) < 0.0001 and absf(bore.size.z - 0.00364) < 0.0001,
			"Board drill must be concentric with screw target at %s" % center)
		_check(absf(bore.position.y - flange.end.y) < 0.0001,
			"Standoff at %s must touch the underside of the PCB" % center)


func _nearby_vertices(points: PackedVector3Array, center: Vector2, radius: float, max_y := INF) -> AABB:
	var bounds := AABB()
	var found := false
	for point in points:
		if point.y <= max_y and Vector2(point.x, point.z).distance_squared_to(center) <= radius * radius:
			bounds = bounds.expand(point) if found else AABB(point, Vector3.ZERO)
			found = true
	return bounds


func _highest_vertex(mesh: MeshInstance3D, delta := Transform3D.IDENTITY) -> Vector3:
	var highest := Vector3(0.0, -INF, 0.0)
	var pose := delta * mesh.global_transform
	for point: Vector3 in mesh.mesh.get_faces():
		var world_point := pose * point
		if world_point.y > highest.y:
			highest = world_point
	return highest


func _board_pickup(session: Node3D, pose: Transform3D, pads: Array) -> void:
	session.set_hand(0, Transform3D(pose.basis, pose * pads[0]), false, true, false, true)
	session.set_hand(1, Transform3D.IDENTITY, false, false, false, false)
	session.update_hands(STEP)
	_board_sample(session, pose, pads)


func _board_sample(session: Node3D, pose: Transform3D, pads: Array, grip := true) -> void:
	for index in 2:
		session.set_hand(index, Transform3D(pose.basis, pose * pads[index]), false, grip, false, true)
	session.update_hands(STEP)


func _check_cooler(game: Node3D) -> void:
	var session: Node3D = game.precision
	var source: Node3D = game.source_nodes[&"cooler"].model
	var pads: Array = Profiles.part(&"cooler", game.parts[&"cooler"].size).pads
	var start := source.global_transform
	session.set_hand(1, Transform3D.IDENTITY, false, false, false, false)
	session.set_hand(0, Transform3D(start.basis, start * pads[0]), false, true, false, true)
	session.update_hands(STEP)
	_cooler_sample(session, start, pads)
	var held: bool = session.part_id == &"cooler" and session.secondary == 1
	_check(held, "Shared input failed to pick up the cooler with two hands")
	if not held:
		return
	var free := Transform3D(Basis.IDENTITY, Vector3(-0.70, 1.30, -0.11))
	var above := free.translated(Vector3.UP * 0.12)
	_cooler_sample(session, start.translated(Vector3.UP * 0.5), pads)
	_cooler_sample(session, above, pads)

	# This post fits below the fin stacks, directly under a solid fan mounting boss.
	var boss := session.item.find_child("Through-hole fan mounting boss", true, false) as MeshInstance3D
	var cooler: Node3D = session.item
	var boss_local := cooler.global_transform.affine_inverse() * boss.global_transform * boss.get_aabb()
	var post := Node3D.new()
	game.add_child(post)
	var foot := free * boss_local.get_center()
	var top := free.origin.y + boss_local.position.y + 0.006
	post.global_position = Vector3(foot.x, top - 0.020, foot.z - 0.006)
	session.collision.register_box(post, AABB(Vector3(-0.002, -0.020, -0.002), Vector3(0.004, 0.040, 0.004)))
	_cooler_sample(session, free, pads)
	var bottom: float = session.item.global_position.y + boss_local.position.y
	_check(bottom >= top - 0.001, "Held cooler's fan mount penetrated a post by %.1f mm" % ((top - bottom) * 1000.0))

	# Stage the completed prerequisites before exercising the shared seating path.
	for id: StringName in [&"standoff", &"board", &"cpu", &"ram_a", &"ram_b", &"ssd"]:
		game.installed[id] = true
	for screw: BoardScrew in game.screw_instances:
		screw.state = BoardScrew.State.FASTENED
	game.cpu_latch_open = false
	game.ssd_fastened = true
	var controls: Node3D = session.controls
	controls.m2_cover._location = M2Cover.Location.REFITTED
	for screw in controls.m2_cover.screws:
		screw.depth = screw.travel
	var mount_kit: Node3D = controls.cooler_mount
	for pieces in [mount_kit._stock_rails, mount_kit._stock_screws]:
		for piece: CoolerMount.Piece in pieces:
			piece.state = CoolerMount.State.BAG
	for piece: CoolerMount.Piece in mount_kit._spacers:
		piece.state = CoolerMount.State.ON_BOARD
		mount_kit._seat_piece(piece, piece.index)
	for piece: CoolerMount.Piece in mount_kit._bridges:
		piece.state = CoolerMount.State.ON_BOARD
	for piece: CoolerMount.Piece in mount_kit._kit_screws:
		piece.state = CoolerMount.State.FIXED
		mount_kit._seat_piece(piece, piece.index)
		piece.fastener.depth = piece.fastener.travel
	for index in BenchControls.PASTE_SITES.size():
		controls.filled_sites[index] = true
	game.refresh_parts()
	session.tray.tick()

	var mounted: Node3D = game.slot_nodes[&"cooler"].model
	var base := mounted.get_node("PrecisionKitModel/Nickel-plated cooler contact base") as MeshInstance3D
	var cpu := game.slot_nodes[&"cpu"].model.get_child(0) as MeshInstance3D
	var gap := (base.global_transform * base.get_aabb()).position.y - (cpu.global_transform * cpu.get_aabb()).end.y
	_check(gap >= -0.0002 and gap <= 0.001, "Seated cooler's CPU contact gap is %.2f mm" % (gap * 1000.0))

	var fit: Dictionary = Profiles.part(&"cooler", game.parts[&"cooler"].size)
	var mount := mounted.global_transform
	var entry := mount.translated(Vector3.UP * float(fit.travel))
	_cooler_sample(session, above, pads)
	_cooler_sample(session, Transform3D(mount.basis, Vector3(mount.origin.x, above.origin.y, mount.origin.z)), pads)
	_cooler_sample(session, entry, pads)
	_check(session.guide_entered, "Aligned cooler should enter the AM5 guides")

	# A narrow obstruction inside the original snap window must stop the final seat.
	var contact := base.global_transform * base.get_aabb()
	post.global_position = Vector3(contact.get_center().x, contact.position.y - 0.0195, contact.get_center().z)
	_cooler_sample(session, mount.translated(Vector3.UP * 0.0009), pads, true)
	_check(not game.installed.has(&"cooler"), "Cooler must sweep the last millimeter before seating")
	post.hide()
	_cooler_sample(session, mount, pads, true)
	_check(game.installed.has(&"cooler"), "Cooler should seat with the AM5 kit installed and the path clear")


func _cooler_sample(session: Node3D, pose: Transform3D, pads: Array, press := false) -> void:
	for index in pads.size():
		session.set_hand(index, Transform3D(pose.basis, pose * pads[index]), false, true, press, true)
	session.update_hands(STEP)
