extends SceneTree

## Exercise the normal game factories and the two independent moving load plates.
const Profiles := preload("res://assembly/precision_profiles.gd")
const ASSETS := "res://assets/closeup/am5/"
var failures := 0
var checks := 0


func _initialize() -> void:
	verify_workbench.call_deferred()


func check(value: bool, detail: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(detail)


func check_cpu(part: Node3D, label: String) -> void:
	var package := part.find_child("BenchMacroRyzen7700X", true, false) as MeshInstance3D
	check(package != null and package.mesh.resource_path == ASSETS + "ryzen_7700x.res", label + " CPU resource")
	if package != null:
		var box := package.mesh.get_aabb()
		check(box.position.is_equal_approx(Vector3(-.020,-.00325,-.020)) and box.end.is_equal_approx(Vector3(.020,.0035,.020)), label + " CPU body datums")
	var underside := part.find_children("*", "MultiMeshInstance3D", true, false)
	check(underside.size() == 1 and underside[0].multimesh.instance_count == 680, label + " underside LGA")


const BOARD := "res://assets/precision/b650_tomahawk.scn"
var geometry := preload("res://blender-assets/closeup/storage/fit_geometry.gd").new()

func check_board(part: Node3D, label: String) -> void:
	var socket := part.find_child("AM5Socket", true, false)
	check(socket != null, label + " has AM5 socket")
	if socket == null:
		return
	var board := socket.get_parent() as Node3D
	check(board.scene_file_path == BOARD, label + " uses the refined board")
	for node_name: String in ["AM5Socket", "SocketContacts", "VRMTop", "VRMSide", "AM5BracketNorth", "AM5BracketSouth"]:
		check(board.get_node_or_null(NodePath(node_name)) is MeshInstance3D, label + " has " + node_name)


func check_seat(board: Node3D, cpu: Node3D) -> void:
	var socket := board.get_node("AM5Socket") as MeshInstance3D
	var package := cpu.find_child("BenchMacroRyzen7700X", true, false) as MeshInstance3D
	for side: float in [-1, 1]:
		for z: float in [8, 12]: # Notch, then neighbouring straight edge, in CPU millimetres.
			var start := Vector3(side * 17, -2.2, z)
			var end := start + Vector3.RIGHT * side * 8
			var edge := geometry.coordinate(package, cpu, start, end, Vector3.AXIS_X)
			var guide := geometry.coordinate(socket, cpu, start, end, Vector3.AXIS_X)
			var clearance := (guide - edge) * side
			check(clearance >= -0.02 and clearance < 0.35, "CPU side %.0f at z=%.0f guide clearance %.3f mm" % [side, z, clearance])
	# Contact banks also contain the DIMM/PCIe terminals. Crop to the CPU land field.
	var bank := board.get_node("SocketContacts") as MeshInstance3D
	var to_cpu := cpu.global_transform.affine_inverse() * bank.global_transform
	var bounds := AABB()
	var first := true
	for surface in bank.mesh.get_surface_count():
		for vertex: Vector3 in bank.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			var tip := to_cpu * vertex
			if absf(tip.x) < 0.018 and absf(tip.z) < 0.019:
				bounds = AABB(tip, Vector3.ZERO) if first else bounds.expand(tip)
				first = false
	var separation := (package.get_aabb().position.y - bounds.end.y) * 1000.0
	check(bounds.size.x > 0.030 and bounds.size.z > 0.030 and separation >= 0.0 and separation < 0.25, "LGA spring field spans lands, tip to substrate %.3f mm" % separation)


func verify_workbench() -> void:
	var game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	check(game.training_ready, "real workbench setup")
	for side: String in ["source", "slot"]:
		var parts: Dictionary = game.source_nodes if side == "source" else game.slot_nodes
		check_cpu(parts[&"cpu"].model, side)
		check_board(parts[&"board"].model, side)
	var session: Node3D = game.precision
	for id: StringName in [&"cpu", &"board"]:
		var source: Node3D = game.source_nodes[id].model
		var profile := Profiles.part(id, game.parts[id].size)
		var pose := Transform3D(source.global_basis, source.to_global(profile.pads[0]))
		var pinch := id == &"cpu"
		session.set_hand(0, pose, pinch, not pinch, false, true)
		session.update_hands(1.0 / 60.0)
		var grabbed: bool = session.part_id == id and session.item != null
		check(grabbed, "%s can be grabbed from the mat" % id)
		if grabbed:
			if id == &"cpu":
				check_cpu(session.item, "held")
			else:
				check_board(session.item, "held")
		session.set_hand(0, pose, false, false, false, true)
		session.update_hands(1.0 / 60.0)
	var source: Node3D = game.source_nodes[&"board"].model
	var chassis: Node3D = game.slot_nodes[&"board"].model
	var cpu: Node3D = game.slot_nodes[&"cpu"].model
	var preview: Node3D = game.make_catalog_preview({"id": "pcpp:LwNxFT"}, game)
	check_board(preview, "F2")
	preview.free()
	check_seat(source, cpu)
	var covers: Array = session.controls.covers
	var lever: MeshInstance3D = game.latch_model
	check(lever.get_parent() == game.latch_target and lever.mesh == source.get_node("AM5Lever").mesh, "live lever uses the original board mesh and hinge")
	check(covers.size() == 2 and covers[0] != covers[1], "one independent plate on each board")
	var board_cpu := source.global_transform.affine_inverse() * cpu.global_transform
	var pivot := lever.global_position
	var closed_tip: Vector3 = session.controls.lever_tip()
	for opened in [true, false]:
		game.set_precision_latch(opened)
		game.precision.controls.tick()
		check(lever.global_position.distance_to(pivot) < 0.0001, "lever hinge stays fixed")
		var rise: float = (session.controls.lever_tip() - closed_tip).dot(cpu.global_basis.y)
		check(rise > 0.030 if opened else absf(rise) < 0.0001, "lever grip rises on release and returns on closure")
		for cover: MeshInstance3D in covers:
			var reference: Transform3D = cover.get_parent_node_3d().global_transform * board_cpu
			var bounds := reference.affine_inverse() * cover.global_transform * cover.get_aabb()
			if opened:
				check(bounds.end.z < -0.020, "open load plate clears 40 mm CPU insertion footprint")
			else:
				check(bounds.position.z < -0.020 and bounds.end.z > 0.020 and bounds.end.y < 0.0045, "closed plate straddles CPU within retention height")
				var local_pose := cover.global_transform.affine_inverse() * reference
				check(geometry.hit(cover, cover, (local_pose * (Vector3.UP * .006)) * 1000.0, (local_pose * (Vector3.DOWN * .006)) * 1000.0) == null, "closed plate leaves heat spreader center exposed")
	for row in ["AM5BracketNorth", "AM5BracketSouth"]:
		check(source.get_node(row).is_visible_in_tree(), "source stock bracket visible: " + row)
	game.installed[&"board"] = true
	session.tray.tick()
	check_seat(chassis, cpu)
	game.free()
	print("AM5 live workbench: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
