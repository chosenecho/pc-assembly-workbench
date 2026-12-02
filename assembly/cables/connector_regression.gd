extends SceneTree
## Godot --headless --path . --script res://assembly/cables/connector_regression.gd
## Exercises the real quick and precision entry points. Mesh measurements are in metres.

const REF := Basis(Vector3.RIGHT, -PI * 0.5)
const WIDTHS := {&"board": 0.05073, &"cpu_1": 0.01763, &"cpu_2": 0.01763, &"gpu": 0.01930, &"cpu_fan": 0.01035, &"rear_fan": 0.01035}
const DEPTHS := {&"board": 0.014, &"cpu_1": 0.0151, &"cpu_2": 0.0151, &"gpu": 0.0164, &"cpu_fan": 0.0084, &"rear_fan": 0.0084}
const STYLES := {&"board": &"plug_atx", &"cpu_1": &"plug_eps", &"cpu_2": &"plug_eps", &"gpu": &"plug_gpu", &"cpu_fan": &"plug_pwm", &"rear_fan": &"plug_pwm"}
var failures := 0
var checks := 0
var game: Node3D
var session: Node3D
var hardware: Array[MeshInstance3D] = []
var mesh_faces := {}

func _initialize() -> void:
	run.call_deferred()

func check(test: bool, label: String) -> void:
	checks += 1
	if not test:
		failures += 1
		push_error(label)

func frame(point := Vector3(-2.0, 1.3, 1.0), pinch := false, press := false, basis := REF) -> void:
	session.set_hand(0, Transform3D(basis, point), pinch, false, press, true)
	session.set_hand(1, Transform3D.IDENTITY, false, false, false, false)
	session.update_hands(1.0 / 60.0)

func bounds(plug: Node3D) -> AABB:
	var total := AABB()
	for mesh: MeshInstance3D in plug.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (plug.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		total = total.merge(b) if total.has_volume() else b
	return total

func signature(plug: Node3D) -> Array:
	# Mesh resource identity and local transform include the wells, spring and split shells.
	var result := []
	for mesh: MeshInstance3D in plug.find_children("*", "MeshInstance3D", true, false):
		result.append([mesh.mesh.get_rid(), mesh.transform, mesh.get_parent().transform])
	return result

func test_rear(lead: Node3D, plug: Node3D, b: AABB, label: String) -> void:
	var tails := lead.get_node("WireTails") as MultiMeshInstance3D
	var loom := lead.get_child(3) as MeshInstance3D
	var join := plug.to_local(loom.global_transform * (Vector3.UP * 0.5))
	var id := StringName(label.get_slice(" ", 0))
	var n := 24 if id == &"board" else (16 if id == &"gpu" else (4 if id in [&"cpu_fan", &"rear_fan"] else 8))
	check(tails.is_visible_in_tree() and tails.global_transform.is_equal_approx(plug.global_transform) and tails.multimesh.instance_count == n * 2, label + " each terminal has a straight exit and a fan-in to the loom")
	check(join.y > b.end.y + 0.008 and join.slide(Vector3.UP).length() < 0.0001, label + " wire bundle joins behind the plug along its axis")

func blockers(plug: Node3D, b: AABB, offset := Vector2.ZERO) -> Array[String]:
	# Shoot vertical rays above the housing. Rendered triangles above it can
	# occlude the overhead picking view and block an axial approach.
	var to := plug.to_global(Vector3(offset.x, b.end.y + 0.001, offset.y))
	var from := to + Vector3.UP * 0.18
	var hits: Array[String] = []
	for m in hardware:
		if not m.is_visible_in_tree():
			continue
		var a := m.to_local(from)
		var z := m.to_local(to)
		if m.get_aabb().intersects_segment(a, z) == null:
			continue
		if not mesh_faces.has(m.mesh):
			mesh_faces[m.mesh] = m.mesh.generate_triangle_mesh()
		var faces: TriangleMesh = mesh_faces[m.mesh]
		if faces and not faces.intersect_segment(a, z).is_empty():
			hits.append(str(m.get_parent().name, "/", m.name))
	return hits

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	for key: StringName in game.parts:
		game.installed[key] = true
		for m in game.slot_nodes[key].model.find_children("*", "MeshInstance3D", true, false):
			hardware.append(m)
	game.refresh_parts()
	var fan: Node3D = game.slot_nodes[&"fan"].model
	check(fan.find_children("4-pin PWM connector*", "MeshInstance3D", true, false).is_empty() and fan.find_children("PWM fan lead*", "MeshInstance3D", true, false).size() == 4, "mounted fan retains its four lead strands and single movable connector")
	for id: StringName in WIDTHS:
		var ports: Dictionary = game.cable_ports[id]
		var b := bounds(ports.loose)
		check(absf(b.size.x - WIDTHS[id]) < 0.0001 and absf(b.size.y - DEPTHS[id]) < 0.0001, "%s real dimensions: %s mm" % [id, b.size * 1000])
		check(signature(ports.loose) == signature(ports.seated), "%s uses identical meshes in its parked and installed housing" % id)
		for fx: float in [-0.48, 0.0, 0.48]:
			for z: float in [0.90 * b.position.z, 0.0, 0.90 * b.end.z]:
				var offset := Vector2(fx * b.size.x, z)
				var obscured := blockers(ports.loose, b, offset)
				check(obscured.is_empty(), "%s parked occluders at %s: %s" % [id, offset, obscured])
				var end_blockers := blockers(ports.seated, b, offset)
				check(end_blockers.is_empty(), "%s seated occluders at %s: %s" % [id, offset, end_blockers])
		test_rear(game.cable_meshes[id], ports.loose, b, str(id) + " parked")
		game.select_cable(id)
		check(ports.carry.is_visible_in_tree() and ports.loose.get_parent() == ports.carry and not ports.start.visible and not ports.seated.visible, "%s classic selection moves one device housing to the camera" % id)
		game.connect_cable(id)
		check(ports.seated.is_visible_in_tree() and not ports.loose.is_visible_in_tree(), "%s only the seated head remains" % id)
		test_rear(game.cable_meshes[id], ports.seated, b, str(id) + " seated")
		game.connect_cable(id)
	game.set_precision_mode(true)
	session = game.precision
	for id: StringName in WIDTHS:
		test_precision(id)
	# Hit within both EPS pickup envelopes, closer to the second shell. This is
	# inside the old first-match radius of EPS 1 when measured from its right edge.
	var e1: Node3D = game.cable_ports[&"cpu_1"].start
	var e2: Node3D = game.cable_ports[&"cpu_2"].start
	var near_second := e1.global_position.lerp(e2.global_position, 0.56)
	frame()
	frame(near_second, true)
	check(session.cable_id == &"cpu_2", "overlapping EPS grip envelopes choose the nearer second housing")
	frame()
	print("Connector regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func test_precision(id: StringName) -> void:
	var ports: Dictionary = game.cable_ports[id]
	var b := bounds(ports.loose)
	var end: Vector3 = ports.end.global_position
	var device: Node3D = game.slot_nodes[&"gpu" if id == &"gpu" else &"board"].model
	var socket: Node3D = device.get_node("CableSocket_" + str(id))
	var mate: Node3D = ports.seated.get_child(0)
	var offset := socket.to_local(mate.global_position)
	check(offset.slide(Vector3.UP).length() < 0.00005 and offset.y < -0.002 and offset.y > -0.006, "%s housing axis centred and tongue enters the matching socket" % id)
	frame()
	frame(ports.start.global_position, true)
	if session.cable_id != id:
		check(false, "%s failed normal pickup" % id)
		return
	var held: Node3D = session.item.get_node("Connector")
	check(signature(held) == signature(ports.loose) and not ports.start.visible and not ports.seated.visible, "%s held housing matches the parked meshes with no duplicate" % id)
	var roll := Basis(Vector3(0.3, 0.4, 0.8).normalized(), deg_to_rad(42))
	frame(ports.start.global_position + Vector3.UP * 0.05, true, false, roll * REF)
	var glove: Node3D = session.shown_hands[0]
	check(held.global_basis.is_equal_approx(roll * ports.end.global_basis) and glove.global_transform.is_equal_approx(held.global_transform) and glove._grip_style == STYLES[id], "%s glove and keyed housing follow controller roll" % id)
	test_rear(session.cable_lead, held, b, str(id) + " rotated")
	frame(end + Vector3.UP * 0.012, true)
	frame(end, true, true)
	check(game.connected.has(id) and ports.seated.is_visible_in_tree() and not held.is_visible_in_tree() and not ports.loose.is_visible_in_tree(), "%s seated frame has one visible head" % id)
	frame()
	frame(end, true, true)
	check(session.cable_id == id and not ports.seated.visible and not ports.loose.is_visible_in_tree(), "%s removal grip hides installed and parked copies" % id)
	frame(end + Vector3.UP * 0.016, true, true)
	check(not game.connected.has(id) and ports.loose.is_visible_in_tree() and not ports.seated.visible, "%s extracted head returns to its wire" % id)
	frame()
