extends SceneTree

## Exercise the normal game factories and the two independent moving load plates.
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


func check_board(part: Node3D, label: String) -> void:
	var socket := part.find_child("BenchMacroAM5Socket", true, false) as Node3D
	check(socket != null and socket.position.is_equal_approx(Vector3(-.034,.0054,-.074)), label + " socket datum")
	if socket == null:
		return
	check(socket.get_node("BenchMacroSocketBody").mesh.resource_path == ASSETS + "socket_body.res", label + " stationary guide")
	check(socket.get_node("StockRetentionBrackets").mesh.resource_path == ASSETS + "retention_brackets.res", label + " stock brackets")
	var bank: MultiMesh = socket.get_node("BenchMacroContactField").multimesh
	check(bank.mesh.resource_path == ASSETS + "socket_contact.res" and bank.instance_count == 1536, label + " spring grid")
	check(part.get_node("BenchMacroVRMBanks").mesh.resource_path == ASSETS + "vrm_banks.res", label + " VRM")


func verify_workbench() -> void:
	var game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	check(game.training_ready, "real workbench setup")
	for side: String in ["source", "slot"]:
		var parts: Dictionary = game.source_nodes if side == "source" else game.slot_nodes
		check_cpu(parts[&"cpu"].model, side)
		check_board(parts[&"board"].model, side)
	game.pick_part(&"cpu")
	check_cpu(game.held_model, "held")
	game.clear_held_part()
	game.pick_part(&"board")
	check_board(game.held_model, "held")
	game.clear_held_part()
	game.set_precision_mode(true)
	var covers: Array = game.precision.controls.covers
	var lever: MeshInstance3D = game.latch_model
	check(lever.mesh.resource_path == ASSETS + "socket_lever.res" and lever.material_override == null, "lever uses its own nickel finish")
	check(lever.get_parent() == game.latch_target, "lever uses the existing interaction frame")
	check(covers.size() == 2 and covers[0] != covers[1], "one independent plate on each board")
	for opened in [true, false]:
		game.set_precision_latch(opened)
		game.precision.controls.tick()
		check(is_equal_approx(lever.rotation.x, -1.08 if opened else 0.0), "lever rotation for open/closed")
		check(is_equal_approx(lever.position.y, .010 if opened else 0.0), "lever elevation for open/closed")
		for cover: Node3D in covers:
			check(is_equal_approx(cover.rotation.x, -1.39 if opened else 0.0), "load plate pivot")
	check(game.source_nodes[&"board"].model.find_child("StockRetentionBrackets",true,false).visible, "source stock brackets")
	check(not game.slot_nodes[&"board"].model.find_child("StockRetentionBrackets",true,false).visible, "separate precision stock brackets")
	print("AM5 live workbench: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
