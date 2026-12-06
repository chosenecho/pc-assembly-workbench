extends SceneTree

## Verify the negative spaces of the shipped meshes at the workbench's mating datums.
const Profiles := preload("res://assembly/precision_profiles.gd")
const SOURCE := "res://assets/closeup/storage/"
var checks := 0
var failures := 0


func _initialize() -> void:
	verify_workbench.call_deferred()


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


var geometry := preload("res://blender-assets/closeup/storage/fit_geometry.gd").new()

func check_dimm(board: Node3D, ram: Node3D, slot_name: String) -> void:
	var socket := board.get_node(slot_name) as MeshInstance3D
	var pcb := ram.find_child("Keyed module PCB", true, false) as MeshInstance3D
	for z: float in [-47, 5, 8, 11, 47]:
		var top := Vector3(0, -12, z)
		var bottom := Vector3(0, -24, z)
		var floor_y := geometry.coordinate(socket, ram, top, bottom, Vector3.AXIS_Y)
		var edge_y := geometry.coordinate(pcb, ram, bottom, top, Vector3.AXIS_Y)
		check(absf(edge_y - floor_y) < 0.13, "%s at z=%.0f mm, socket/PCB gap %.3f mm" % [slot_name, z, edge_y - floor_y])
		var center := Vector3(0, -16, z)
		if z == 8:
			check(floor_y > -15 and geometry.hit(pcb, ram, center + Vector3.LEFT * 2, center + Vector3.RIGHT * 2) == null, slot_name + " pillar occupies the notch")
		else:
			for side: float in [-1, 1]:
				var end := center + Vector3.RIGHT * side * 4
				var rail := geometry.coordinate(socket, ram, center, end, Vector3.AXIS_X)
				var pcb_edge := geometry.coordinate(pcb, ram, center, end, Vector3.AXIS_X)
				var gap := (rail - pcb_edge) * side
				check(gap > 0 and gap < 0.5, "%s side %.0f rail clearance %.3f mm" % [slot_name, side, gap])


func check_ssd(game: Node3D, board: Node3D, drive: Node3D) -> void:
	var socket := board.get_node("M2Socket") as MeshInstance3D
	var pcb := drive.find_child("M-key 2280 laminate", true, false) as MeshInstance3D
	for z: float in [-8, -5, 0, 6]:
		var center := Vector3(-38, -0.75, z)
		var top := center + Vector3.UP * 4
		var bottom := center + Vector3.DOWN * 4
		var ceiling := geometry.coordinate(socket, drive, center, top, Vector3.AXIS_Y)
		var floor_y := geometry.coordinate(socket, drive, center, bottom, Vector3.AXIS_Y)
		if z == -5:
			check(geometry.hit(pcb, drive, top, bottom) == null and floor_y < -0.8 and ceiling > -0.7 and ceiling - floor_y < 1.2, "M.2 physical key occupies the cutout")
		else:
			var upper := geometry.coordinate(pcb, drive, top, bottom, Vector3.AXIS_Y)
			var lower := geometry.coordinate(pcb, drive, bottom, top, Vector3.AXIS_Y)
			check(ceiling >= upper - 0.05 and floor_y <= lower + 0.05 and ceiling - floor_y < 2.0, "M.2 PCB fits between both socket decks at z=%.0f mm" % z)
	var pivot := drive.to_local(game.ssd_lock_model.global_position) * 1000.0
	check(Vector2(pivot.x - 40.0, pivot.z).length() < 0.15, "2280 lock pivot centered on half-hole")
	var lock: MeshInstance3D = game.ssd_lock_model
	var fin := lock.to_local(game.precision.controls.ssd_lock_grip()) * 1000.0
	var wall_a := geometry.coordinate(lock, lock, fin, fin + Vector3.FORWARD * 3, Vector3.AXIS_Z)
	var wall_b := geometry.coordinate(lock, lock, fin, fin + Vector3.BACK * 3, Vector3.AXIS_Z)
	check(wall_a < -0.25 and wall_a > -0.9 and wall_b > 0.25 and wall_b < 0.9, "both sides of the rotary fin straddle the fingertip grip")
	var open_angle := lock.rotation.y
	var land := Vector3(35.6, -0.35, 0)
	check(geometry.hit(lock, drive, land + Vector3.UP * 5, land + Vector3.DOWN * 2) == null, "open rotary tongue clears the SSD tail")
	lock.rotation.y = 0.0
	var tongue := geometry.coordinate(lock, drive, land + Vector3.DOWN, land + Vector3.UP * 3, Vector3.AXIS_Y)
	check(absf(tongue - land.y) < 0.15, "closed rotary tongue holds tail against ground land")
	lock.rotation.y = open_angle
	for x: float in [36, 38.5]:
		var p := Vector3(x, 0, 0)
		check((geometry.hit(pcb, drive, p + Vector3.UP * 3, p + Vector3.DOWN * 3) != null) == (x < 37), "SSD tail opens onto latch axis")



func verify_workbench() -> void:
	var game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	var drive := "990_pro.scn"
	var dimm := "fury_ddr5.scn"
	var assets := {&"ram_a": dimm, &"ram_b": dimm, &"ssd": drive}
	var session: Node3D = game.precision
	for id: StringName in assets:
		var path: String = SOURCE + assets[id]
		check(ResourceLoader.get_dependencies(path).is_empty(), "%s bundles all art" % id)
		for station: Dictionary in [game.source_nodes, game.slot_nodes]:
			check(station[id].model.get_child(0).scene_file_path == path, "%s tray and socket use shipped model" % id)
		var source: Node3D = game.source_nodes[id].model
		var profile := Profiles.part(id, game.parts[id].size)
		var pose := Transform3D(source.global_basis, source.to_global(profile.pads[0]))
		var pinch := id == &"ssd"
		session.set_hand(0, pose, pinch, not pinch, false, true)
		session.update_hands(1.0 / 60.0)
		check(session.part_id == id and session.item != null and session.item.get_child(0).scene_file_path == path, "%s held model uses matching scene" % id)
		session.set_hand(0, pose, false, false, false, true)
		session.update_hands(1.0 / 60.0)
	for pair: Array in [["pcpp:34ytt6", drive], ["pcpp:hMLFf7", dimm]]:
		var preview: Node3D = game.make_catalog_preview({"id": pair[0]}, game)
		check(preview.get_child(0).scene_file_path == SOURCE + pair[1], "F2 factory uses shipped mesh " + pair[0])
		preview.free()

	for board: Node3D in [game.source_nodes.board.model, game.slot_nodes.board.model]:
		if board == game.slot_nodes.board.model:
			game.installed[&"board"] = true
			session.tray.tick()
		check_dimm(board, game.slot_nodes.ram_a.model, "DIMMA2")
		check_dimm(board, game.slot_nodes.ram_b.model, "DIMMB2")
		check_ssd(game, board, game.slot_nodes.ssd.model)
	game.free()
	print("Storage art integration: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
