extends SceneTree
## Probe the shipped power sockets and expansion slot at the workbench's seated poses.
var geometry := preload("res://blender-assets/closeup/storage/fit_geometry.gd").new()
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)

func y_hit(mesh: MeshInstance3D, frame: Node3D, x: float, z: float, top: float, bottom: float) -> float:
	return geometry.coordinate(mesh, frame, Vector3(x, top, z), Vector3(x, bottom, z), Vector3.AXIS_Y)

func check_power(game: Node, board: Node3D, id: StringName, name_in_board: String, columns: int) -> void:
	var plug: Node3D = game.cable_ports[id].seated
	var socket := board.get_node(name_in_board) as MeshInstance3D
	var housings := plug.find_children("Housing*", "MeshInstance3D", true, false)
	var keyed_cells := 0
	for col in columns:
		var x := (col - (columns - 1) * 0.5) * 4.2
		# Each EPS half has its own depth and lateral position.
		var housing: MeshInstance3D = housings[0] if columns == 12 or col < 2 else housings[1]
		for row in 2:
			var z := (row - 0.5) * 4.2
			var label := "%s pin %d/%d" % [name_in_board, col + 1, row + 1]
			var pin_top := y_hit(socket, plug, x, z, 12, -20)
			var well := y_hit(housing, plug, x, z, -20, 15)
			var mouth := y_hit(housing, plug, x, z + 1.85, -20, 15)
			check(pin_top > mouth + 0.2 and well > pin_top + 3.0, label + " pin enters the open terminal well")
			var corners := 0
			for side: float in [-1, 1]:
				var corner_x := x + (1.35 if columns == 12 or col < 2 else -1.35)
				var corner_z := z + side * 1.35
				var socket_y := y_hit(socket, plug, corner_x, corner_z, 12, -20)
				var plug_y := y_hit(housing, plug, corner_x, corner_z, -20, 15)
				var key := socket_y > -8
				check(is_finite(socket_y) and is_finite(plug_y) and key == (plug_y < -3), label + " socket and plug corner profile")
				if key: corners += 1
			if corners > 0: keyed_cells += 1
	check(keyed_cells == columns, "%s has %d distinct keyed cells" % [name_in_board, keyed_cells])

func check_pwm(game: Node, board: Node3D, id: StringName) -> void:
	var plug: Node3D = game.cable_ports[id].seated
	var header := board.get_node("BoardComponents") as MeshInstance3D
	var housing := plug.find_child("Housing*", true, false) as MeshInstance3D
	for column in 4:
		var x := (column - 1.5) * 2.54
		var pin := y_hit(header, plug, x, 0, 12, -14)
		var well := y_hit(housing, plug, x, 0, -14, 12)
		var mouth := y_hit(housing, plug, x, 1.0, -14, 12)
		check(absf(pin) < 0.1 and mouth < pin - 2 and well >= pin - 0.05, "%s pin %d seats inside well" % [id, column + 1])
	# An offset, 6.8 mm-wide guide stands beside the 4-pin row. At its working
	# height a horizontal ray from inside the guide should reach either channel wall.
	for x: float in [-4.1, 0, 2.1]:
		var guide_top := y_hit(header, plug, x, -1.6, 12, -14)
		check(absf(guide_top + 2) < 0.11, "%s guide present at x=%.1f" % [id, x])
		for height: float in [-3.5, -2.05]:
			var p := Vector3(x, height, -1.6)
			var low := geometry.coordinate(housing, plug, p, p + Vector3.FORWARD * 2, Vector3.AXIS_Z)
			var high := geometry.coordinate(housing, plug, p, p + Vector3.BACK * 2, Vector3.AXIS_Z)
			check(low < -2.01 and low > -3.4 and high > -1.23 and high < -0.7, "%s guide channel at x=%.1f y=%.2f spans %.2f..%.2f mm" % [id, x, height, low, high])
	var index_z := y_hit(header, plug, -3.25, -2.25, 12, -14)
	check(absf(index_z + 2) < 0.11, "%s pin-1 guide index present" % id)
	check(geometry.hit(housing, plug, Vector3(-3.25, -4.2, -2.25), Vector3(-3.25, -1.93, -2.25)) == null, "%s guide index enters the entire channel" % id)
	var positive_stop := y_hit(housing, plug, 0, 1.3, -14, 12)
	check(positive_stop < -2.0, "%s reversed flat face blocks the polarizing wall" % id)

func check_pcie(game: Node, board: Node3D) -> void:
	var gpu: Node3D = game.slot_nodes.gpu.model
	var slot := board.get_node("PCIe1Slot") as MeshInstance3D
	var fingers := gpu.find_child("PCIeKeyedEdge", true, false) as MeshInstance3D
	check(fingers != null, "GPU keyed edge present")
	if fingers == null: return
	for x: float in [-128, -119, -65]:
		var card_y := y_hit(fingers, gpu, x, 0, -80, -60)
		var slot_y := y_hit(slot, gpu, x, 0, -60, -80)
		var gap := card_y - slot_y
		if x == -119:
			check(card_y > -67 and gap > 0 and gap < 0.6, "PCI_E1 pillar enters GPU notch, clearance %.3f mm" % gap)
		else:
			check(card_y < -70 and gap > 0 and gap < 2.0, "PCI_E1 accepts GPU fingers, clearance %.3f mm" % gap)

func run() -> void:
	var game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.installed[&"board"] = true
	game.precision.tray.tick()
	var board: Node3D = game.slot_nodes.board.model
	check_pcie(game, board)
	check_power(game, board, &"board", "ATX24Socket", 12)
	check_power(game, board, &"cpu_1", "EPS1Socket", 4)
	check_power(game, board, &"cpu_2", "EPS2Socket", 4)
	check_pwm(game, board, &"cpu_fan")
	check_pwm(game, board, &"rear_fan")
	game.free()
	print("Board ports: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
