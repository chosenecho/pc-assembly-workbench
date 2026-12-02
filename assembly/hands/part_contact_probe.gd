extends SceneTree
## Sample the actual skinned gloves at 60 Hz, from contact on the mat through
## pickup. Exercise placing the DIMM back down flat and seating it upright.
const SkinProbe := preload("res://assembly/hands/glove_visual_regression.gd")
const STEP := 1.0 / 60.0
const MAT_TOP := 0.876
var checks := 0
var failures := 0
var skin_probe := SkinProbe.new()
var game: Node3D
var session: Node3D
var desktop: Node3D


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func advance() -> void:
	desktop.sample(STEP)
	session.update_hands(STEP)


func measure_motion(styles: Array[StringName] = []) -> float:
	var lowest := INF
	while desktop.is_busy():
		advance()
		for visual: Node3D in session.shown_hands:
			if not visual._model.is_visible_in_tree():
				continue
			if not visual._grip_style in styles:
				styles.append(visual._grip_style)
			var body := visual._model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var vertices := skin_probe.current_surface(body, body.mesh.surface_get_arrays(0))
			var transform := body.global_transform
			for point in vertices:
				lowest = minf(lowest, (transform * point).y)
	return (lowest - MAT_TOP) * 1000.0


func measure_dimm_placement(source: Transform3D) -> void:
	var grip: int = desktop.Btn.GRIP
	var carried: Transform3D = session.item.global_transform
	desktop._push_part_step(source, grip, grip, 0.22, 8)
	var return_clearance := measure_motion()
	check(is_finite(return_clearance) and return_clearance > 0 and not session.dimm_above_mat, "Flat DIMM return clears the mat")
	desktop._push_part_step(carried, grip, grip, 0.22, 8)
	while desktop.is_busy():
		advance()
	for end_index in 2:
		session.set_ram_clip_open(&"ram_a", end_index, true)
	desktop._queue_install_part()
	var insert_clearance := measure_motion()
	check(game.installed.has(&"ram_a"), "DIMM seated during monitored insertion")
	check(is_finite(insert_clearance) and insert_clearance > 0, "DIMM insertion clears the mat")
	print("DIMM return %.2f mm, insertion %.2f mm above mat" % [return_clearance, insert_clearance])


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_precision_mode(true, false)
	session = game.precision
	desktop = game.precision_desktop
	for id: StringName in [&"psu", &"gpu", &"cooler", &"ram_a", &"board", &"fan", &"ssd", &"cpu"]:
		var styles: Array[StringName] = []
		var source: Transform3D = game.source_nodes[id].model.global_transform
		desktop._queue_pick_part(id)
		var clearance := measure_motion(styles)
		check(session.part_id == id, str(id) + " acquired from tray")
		check(is_finite(clearance) and clearance > 0, "%s pickup clearance %.2f mm" % [id, clearance])
		print("%s pickup %.2f mm above mat" % [id, clearance])
		if session.profile.dual:
			var left: Node3D = session.shown_hands[0]._model
			var right: Node3D = session.shown_hands[1]._model
			var span := right.global_position - left.global_position
			check(span.length() > (0.20 if id == &"gpu" else 0.095) and span.dot(Vector3(1, 0, 0.45)) > 0, str(id) + " separates the two wrists")
			if id == &"psu":
				check(left.global_basis.y.dot(right.global_basis.y) < -0.95, "PSU has opposing lifting contacts")
		if id == &"ram_a":
			check(styles == [&"precision_pinch", &"board_pinch"], "DIMM clears mat before thumb moves under edge")
			measure_dimm_placement(source)
		desktop._queue_release_all()
		while desktop.is_busy():
			advance()
	skin_probe.free()
	print("Part contact probe: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
