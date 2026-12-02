extends SceneTree

## Verify the negative spaces of the shipped meshes at the workbench's mating datums.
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


func intersects(mesh: MeshInstance3D, from: Vector3, to: Vector3) -> bool:
	# Geometry3D's determinant epsilon is absolute. Test millimetre geometry in mm.
	var faces := mesh.mesh.get_faces()
	var a := from * 1000.0
	var b := to * 1000.0
	for i in range(0, faces.size(), 3):
		if Geometry3D.segment_intersects_triangle(a, b, faces[i] * 1000.0, faces[i + 1] * 1000.0, faces[i + 2] * 1000.0) != null:
			return true
	return false


func verify_workbench() -> void:
	var game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	var drive := "990_pro.scn"
	var dimm := "fury_ddr5.scn"
	var assets := {&"ram_a": dimm, &"ram_b": dimm, &"ssd": drive}
	for id: StringName in assets:
		var path: String = SOURCE + assets[id]
		check(ResourceLoader.get_dependencies(path).is_empty(), "%s bundles all art" % id)
		for station: Dictionary in [game.source_nodes, game.slot_nodes]:
			check(station[id].model.get_child(0).scene_file_path == path, "%s tray and socket use shipped model" % id)
		game.pick_part(id)
		check(game.held_model.get_child(0).scene_file_path == path, "%s held model uses matching scene" % id)
		game.clear_held_part()
	for pair: Array in [["pcpp:34ytt6", drive], ["pcpp:hMLFf7", dimm]]:
		var preview: Node3D = game.make_catalog_preview({"id": pair[0]}, game)
		check(preview.get_child(0).scene_file_path == SOURCE + pair[1], "F2 factory uses shipped mesh " + pair[0])
		preview.free()

	var ram: Node3D = game.source_nodes[&"ram_a"].model
	var module_pcb := ram.find_child("Keyed module PCB", true, false) as MeshInstance3D
	var key: float = game.DIMM_KEY_OFFSET
	for offset: float in [-.003, 0, .003]:
		var p := Vector3(0, -.0162, key + offset)
		check(intersects(module_pcb, p + Vector3.RIGHT * .004, p + Vector3.LEFT * .004) == (offset != 0.0), "DDR5 key clears slot pillar, material on either side")

	var ssd: Node3D = game.source_nodes[&"ssd"].model
	var pcb := ssd.find_child("M-key 2280 laminate", true, false) as MeshInstance3D
	var width: float = game.parts[&"ssd"].size.z
	var slot_key: float = game.M2_KEY_OFFSET_FROM_EDGE - width / 2.0
	for offset: float in [-.002, 0, .002]:
		var p := Vector3(-.038, 0, slot_key + offset)
		check(intersects(pcb, p + Vector3.UP * .003, p + Vector3.DOWN * .003) == (offset != 0.0), "SSD M-key opens at connector only")
	for x: float in [.036, .0385]:
		var p := Vector3(x, 0, 0)
		check(intersects(pcb, p + Vector3.UP * .003, p + Vector3.DOWN * .003) == (x < .037), "SSD tail half-hole clears the fastener")
	print("Storage art integration: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
