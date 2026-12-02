extends SceneTree
## Exercise the live baked PSU, case aperture, air filter and cable geometry.

const Profiles := preload("res://assembly/precision_profiles.gd")
const CASE_LAYER := 1 << 15
const PART_LAYER := 1 << 16
var failures := PackedStringArray()
var checks := 0
var game: Node3D

func _initialize() -> void:
	call_deferred(&"run")

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr(label)

func solid(mesh: MeshInstance3D, layer: int) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	# Run the probes in millimetres; Jolt otherwise discards tiny grille and pin triangles.
	var faces := mesh.mesh.get_faces()
	for i in faces.size():
		faces[i] = (mesh.global_transform * faces[i]) * 1000.0
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	collision.shape = shape
	body.add_child(collision)
	body.set_meta(&"visual", mesh)
	game.add_child(body)

func ray(from: Vector3, to: Vector3, layer := CASE_LAYER) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from * 1000, to * 1000, layer)
	var hit := game.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		hit.position /= 1000.0
		hit["visual"] = hit.collider.get_meta(&"visual")
	return hit

func mesh_bounds(model: Node3D) -> AABB:
	var bounds := AABB()
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = node.global_transform * node.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	return bounds

func check_tray(kit: Node3D) -> void:
	var tray := mesh_bounds(kit._tray)
	var blockers: Array[AABB] = []
	for id: StringName in game.source_nodes:
		var surface := mesh_bounds(game.source_nodes[id].model)
		check(not surface.intersects(tray), "Cooler tray clears staged part " + str(id))
		blockers.append(surface)
	var m2 := mesh_bounds(kit._game.precision.controls.m2_cover._tray)
	check(not m2.intersects(tray), "Cooler tray clears M.2 cover cradle")
	blockers.append(m2)
	var eye: Vector3 = game.fixed_camera.global_position
	var blocked := 0
	for piece in kit._pieces:
		var target: Vector3 = kit._tray.to_global(kit._slot_point(piece.kind, piece.index))
		for surface in blockers:
			if surface.intersects_segment(eye, target) != null:
				blocked += 1
				break
	check(blocked == 0, "All %d tray cells are visible from the initial camera (%d occlusions)" % [kit._pieces.size(), blocked])

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	var src: Node3D = game.source_nodes[&"psu"].model
	var model: Node3D = game.slot_nodes[&"psu"].model
	var baked: Node3D = model.get_node("PrecisionKitModel")
	var source_bounds := mesh_bounds(src)
	var gpu_bounds := mesh_bounds(game.source_nodes[&"gpu"].model)
	var size: Vector3 = game.parts[&"psu"].size
	# Atlas cell center (499,1153) on the 1912×1320 px, 956×660 mm mat.
	var station := Vector2(-0.968, -0.320) + Vector2(499, 1153) * 0.0005
	check(Vector2(src.global_position.x, src.global_position.z).distance_to(station) < 0.0001, "PSU centered on A850G printed station")
	check(absf(source_bounds.position.y - 0.876) < 0.0002, "Source enclosure rests on the mat")
	check(source_bounds.end.z <= 0.34, "Source enclosure and carrier fit inside the mat")
	check(gpu_bounds.end.x <= -0.012 and gpu_bounds.end.z <= 0.34, "The staged graphics card fits on the same mat")
	for id: StringName in game.source_nodes:
		if id != &"gpu":
			check(not gpu_bounds.intersects(mesh_bounds(game.source_nodes[id].model)), "Staged GPU clears the " + str(id) + " station")
	check((src.get_node("PrecisionKitModel") as Node3D).global_basis.y.dot(Vector3.UP) > 0.999, "Source intake faces up")
	var intake := baked.global_basis.y
	var rear := baked.to_global(Vector3(0, 0.043, 0.075))
	var case_rear_x := 0.34 + 0.447 / 2 - 0.4335
	var setback_mm := (rear.x - case_rear_x) * 1000.0
	check(intake.dot(Vector3.BACK) > 0.999, "Installed intake faces the case floor")
	check(absf(setback_mm) < 0.1, "IEC face meets the chassis rear plane")
	var bound := mesh_bounds(baked)
	check(bound.size.distance_to(Vector3(0.150, 0.150, 0.086)) < 0.0002, "Installed envelope is 150×150×86 mm in bench axes")
	var pads: Dictionary = Profiles.part(&"psu", size)
	check(Profiles.grip_frame(&"psu", 0).y.is_equal_approx(Vector3.LEFT) and Profiles.grip_frame(&"psu", 1).y.is_equal_approx(Vector3.LEFT), "Both palms push the rear carrier on insertion")
	check(Profiles.grip_frame(&"psu", 2).y.dot(Profiles.grip_frame(&"psu", 3).y) < -0.99, "Lifting pads oppose each other across the housing")
	var carrier := model.get_node("RearCarrier/Geometry") as MeshInstance3D
	var chassis := game.get_node("FractalNorthChassis/Geometry") as MeshInstance3D
	solid(chassis, CASE_LAYER)
	for visual: MeshInstance3D in baked.find_children("*", "MeshInstance3D", true, false):
		solid(visual, PART_LAYER)
	solid(carrier, PART_LAYER)
	await physics_frame
	await physics_frame
	for pad: Vector3 in pads.pads.slice(0, 2):
		var hand := model.to_global(pad)
		var touched := ray(hand + Vector3.LEFT * 0.020, hand + Vector3.RIGHT * 0.002, CASE_LAYER | PART_LAYER)
		check(not touched.is_empty() and touched.visual == carrier and touched.position.distance_to(hand) < 0.0002, "Seated grip touches the exposed carrier")
		check(hand.x < case_rear_x and hand.y > 0.90, "Wrist stays behind the rear plane and above the table")
	# Sweep the real fitted envelope through the whole fixed case, including cage, shroud and rails.
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = bound.size * 1000 - Vector3.ONE * 0.2 # Contact allowance at the support runners.
	query.shape = box
	query.collision_mask = CASE_LAYER
	query.transform = Transform3D(Basis.IDENTITY, bound.get_center() * 1000 + Vector3.LEFT * 165.0)
	query.motion = Vector3.RIGHT * 165.0
	query.margin = 0.0
	var motion := game.get_world_3d().direct_space_state.cast_motion(query)
	check(motion[0] > 0.9999, "Full rear insertion clears the chassis (fraction %.5f)" % motion[0])
	for sample in [[0.044, 0.024, "IEC C14 terminals"], [0.049, 0.029, "IEC C14 terminals"], [0.054, 0.024, "IEC C14 terminals"], [0.044, 0.044, "Mains rocker switch"], [0.049, 0.026, "IEC terminal well"]]:
		var point := baked.to_global(Vector3(sample[0], sample[1], 0.074))
		var hit := ray(point + Vector3.LEFT * 0.025, point + Vector3.RIGHT * 0.012, CASE_LAYER | PART_LAYER)
		check(not hit.is_empty() and str(hit.visual.name) == sample[2], "Exposed rear %s at %.0f/%.0f mm" % [sample[2], sample[0] * 1000, sample[1] * 1000])
	var floor_z := (450.0 - 469.0 * 0.5) * 0.001
	var gap_mm := (floor_z - bound.end.z) * 1000.0
	check(gap_mm > 1.8 and gap_mm < 2.2, "Intake clears bottom filter by 2 mm")
	var open := 0
	var total := 0
	for ix in range(-26, 27):
		for iy in range(-26, 27):
			var offset := Vector2(ix, iy) * 0.0025
			if offset.length() > 0.065:
				continue
			var pos := Vector3(model.global_position.x + offset.x, model.global_position.y + offset.y, bound.end.z)
			if ray(pos, pos + Vector3.BACK * 0.035).is_empty():
				open += 1
			total += 1
	var open_ratio := float(open) / total
	check(open_ratio > 0.65 and open_ratio < 0.95, "Bottom filter has both open airflow and physical mesh")
	var exterior_entry := model.global_position.x - size.x - 0.008
	var gpu_gap_mm := (exterior_entry - size.x * 0.5 - 0.002 - gpu_bounds.end.x) * 1000
	check(gpu_gap_mm > 0.0, "Staged GPU clears PSU body and bracket throughout straight insertion")
	var sockets := {&"board": ["MB 18-pin housing", "MB 10-pin housing"], &"cpu_1": ["CPU PCIe 8-pin A housing"], &"cpu_2": ["CPU PCIe 8-pin B housing"], &"gpu": ["PCIe Gen 5 16-pin housing"]}
	for id: StringName in sockets:
		var lead := model.get_node("ModularLead_" + str(id)) as Node3D
		for index in sockets[id].size():
			var socket := baked.get_node(NodePath(sockets[id][index])) as MeshInstance3D
			var face: AABB = socket.global_transform * socket.get_aabb()
			var segment := lead.get_child(index * 2) as MeshInstance3D
			var extent: AABB = segment.global_transform * segment.get_aabb()
			check(absf(extent.position.x - face.end.x) < 0.0001 and extent.get_center().distance_to(Vector3(face.end.x + 0.006, face.get_center().y, face.get_center().z)) < 0.0001, "Cable exits modeled socket " + str(socket.name))
		var free: Node3D = game.cable_ports[id].start
		check(free.global_position.x > bound.end.x and free.global_position.y > bound.end.y, "Loose connector remains accessible on the service side")
	game.set_precision_mode(true, false)
	check_tray(game.precision.controls.cooler_mount)
	for entry in game.precision.tools.mount_fasteners[&"psu"]:
		var head: Vector3 = model.to_global(entry.point)
		check(absf(head.x - (rear.x - 0.00384)) < 0.0001 and (model.global_basis * entry.axis).dot(Vector3.LEFT) > 0.999, "Screw head meets rear carrier when seated")
		check(ray(head + Vector3.LEFT * 0.08, head, CASE_LAYER | PART_LAYER).is_empty(), "Screwdriver has an unobstructed approach")
	print("PSU: rear=", rear, ", setback_mm=%.3f, filter_gap_mm=%.2f, intake_open=%.1f%%, slide=%.3f, source_mat_gap_mm=%.3f, staged_gpu_gap_mm=%.1f" % [setback_mm, gap_mm, open_ratio * 100, motion[0], (source_bounds.position.y - 0.876) * 1000, gpu_gap_mm])
	print("PSU fit regression: %d checks, %d failures" % [checks, failures.size()])
	quit(int(not failures.is_empty()))
