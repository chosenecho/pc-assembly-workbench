extends SceneTree

const Main := preload("res://workbench/main.tscn")
const Collision := preload("res://assembly/precision_collision.gd")
const Connector := preload("res://assembly/cables/cable_connector.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	for id: StringName in game.parts:
		game.installed[id] = true
	game.cooler_fan_removed = false
	game.refresh_parts()
	for id: StringName in game.CONNECTIONS:
		_check(game.connect_cable(id), "Connect %s in the assembled case" % id)
	for id: StringName in game.CONNECTIONS:
		_check_lead(game, id, game.cable_ports[id].seated, game.cable_meshes[id])
	for id: StringName in game.CONNECTIONS:
		_check(game.disconnect_cable(id), "Disconnect %s" % id)
	for id: StringName in game.CONNECTIONS:
		_check_lead(game, id, game.cable_ports[id].loose, game.cable_meshes[id])
	_check_outlet_stubs(game)
	_check_molded_fan_wires(game)
	_check_blocked_move_and_seat(game)
	_check_eps_before_gpu(game)
	game.reset_build()
	_check(game.connected.is_empty() and game.installed.is_empty(), "Reset clears assembly and cable state")
	for lead: Node3D in game.cable_meshes.values():
		_check(not lead.visible, "Reset hides the previously connected cable")
	print("Cable clearance regression failures: ", failures)
	quit(int(failures > 0))


func _check_lead(game: Node3D, id: StringName, plug: Node3D, lead: Node3D) -> void:
	var collision: Collision = game.precision.collision
	collision.sync()
	var drawn := 0
	for piece in lead.get_children():
		if not piece is MeshInstance3D or not piece.visible:
			continue
		drawn += 1
		_check_span(game, id, piece.global_transform, piece.mesh.top_radius)
	_check(lead.visible and drawn > 0, "%s has visible lead geometry" % id)
	var tails := lead.get_child(0) as MultiMeshInstance3D
	var spans: Array[Transform3D] = tails.get_meta(&"spans")
	var empty: Array[RID] = []
	var terminal := collision.bodies_for(plug)
	for i in spans.size():
		_check_span(game, id, tails.global_transform * spans[i], tails.multimesh.mesh.top_radius, terminal if i % 2 == 0 else empty)


func _check_span(game: Node3D, id: StringName, pose: Transform3D, radius: float, exclude: Array[RID] = []) -> void:
	var space := game.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = Collision.LAYER
	query.hit_from_inside = true
	query.exclude = exclude
	for offset in [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var radial: Vector3 = offset * radius * 0.96
		query.from = pose * (radial - Vector3.UP * 0.4999)
		query.to = pose * (radial + Vector3.UP * 0.4999)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			for obstacle in game.precision.collision._obstacles:
				if obstacle.body == hit.rid:
					_check(false, "%s lead intersects %s at %s" % [id, obstacle.owner.name, hit.position])
					return


func _check_outlet_stubs(game: Node3D) -> void:
	var psu: Node3D = game.slot_nodes[&"psu"].model
	var stubs := psu.find_children("ModularLead_*", "Node3D", false, false)
	stubs.append(game.cooler_center_fan.get_node(^"PWMOutlet"))
	stubs.append(game.slot_nodes[&"fan"].model.get_node(^"PWMOutlet"))
	for stub: Node3D in stubs:
		for segment: MeshInstance3D in stub.get_children():
			var size: Vector3 = segment.mesh.size
			var pose := segment.global_transform
			# The rectangular outlet runs along local Z. Orient the sampling axis
			# along that span and use the cross-section's diagonal to sample corners.
			var basis := pose.basis
			pose.basis = Basis(basis.x, basis.z, -basis.y) * Basis(Vector3.UP, PI / 4.0)
			pose.basis.y *= size.z - 0.0006
			_check_span(game, stub.name, pose, Vector2(size.x, size.y).length() * 0.5)


func _check_molded_fan_wires(game: Node3D) -> void:
	var fan: Node3D = game.slot_nodes[&"fan"].model
	var wires := fan.find_children("PWM fan lead*", "MeshInstance3D", true, false)
	_check(wires.size() == 4, "The rear fan retains all four molded PWM wires")
	var space := game.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = Collision.LAYER
	query.hit_from_inside = true
	# The baked wires start inside the fan's own outlet. The separate extension
	# is checked against all hardware by _check_outlet_stubs.
	query.exclude = game.precision.collision.bodies_for(fan)
	for wire: MeshInstance3D in wires:
		var faces := wire.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			for edge in 3:
				query.from = wire.to_global(faces[i + edge])
				query.to = wire.to_global(faces[i + (edge + 1) % 3])
				var hit := space.intersect_ray(query)
				if not hit.is_empty():
					_check(false, "%s intersects adjacent hardware at %s" % [wire.name, hit.position])
					return


func _check_blocked_move_and_seat(game: Node3D) -> void:
	var session = game.precision
	var id := &"board"
	var port: Dictionary = game.cable_ports[id]
	var hand := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), port.loose.global_position)
	session.set_hand(1, hand, true, false, false, true)
	session.update_hands(1.0 / 60.0)
	_check(session.cable_id == id, "Pinch the parked cable through the shared hand input")
	if session.cable_id != id:
		return
	var clear_pose: Transform3D = session.item.global_transform.translated(Vector3.UP * 0.11)
	_check(session.move_cable_lead(clear_pose), "Pull the plug and loom above the service opening")
	_check_lead(game, id, session.item, session.cable_lead)
	var target := clear_pose.translated(Vector3.RIGHT * 0.086)
	var tail := Connector.lead_exit(id, target * session.item.get_node(^"Connector").transform)
	var blocker := _block_at(game, tail)
	_check(not session.move_cable_lead(target), "Reject motion where only the tail is blocked")
	_check(session.item.global_transform.is_equal_approx(clear_pose) and not game.connected.has(id), "Keep the last clear held pose and connection state")
	_check_lead(game, id, session.item, session.cable_lead)
	blocker.free()
	_check(session.move_cable_lead(target), "Continue dragging after clearing the obstruction")
	session.set_hand(1, hand, false, false, false, false)
	session.update_hands(1.0 / 60.0)
	_check(session.cable_id == &"" and port.start.visible, "Tracking loss returns the plug to its parked geometry")
	var seat: Transform3D = port.seated.global_transform
	blocker = _block_at(game, Connector.lead_exit(id, seat))
	_check(not game.connect_cable(id) and not game.connected.has(id) and port.start.visible, "Leave the cable parked if exact seating would block the loom")
	blocker.free()
	_check(game.connect_cable(id) and game.disconnect_cable(id), "Seat and unplug after clearing the obstruction")


func _check_eps_before_gpu(game: Node3D) -> void:
	var gpu := &"gpu"
	var eps := &"cpu_1"
	game.installed.erase(gpu)
	game.refresh_parts()
	for screw in game.screw_instances:
		screw.state = screw.State.FASTENED
	_check(game.connect_cable(eps), "Seat EPS with the GPU bay empty")
	var eps_port: Dictionary = game.cable_ports[eps]
	var gpu_model: Node3D = game.slot_nodes[gpu].model
	var blocker := _block_at(game, Connector.lead_exit(eps, eps_port.seated.global_transform), gpu_model)
	var before: PackedVector3Array = game._cable_paths[eps].duplicate()
	_check(not game.finish_precision_install(gpu), "Reject a candidate part that would cut through the connected lead")
	_check(not game.installed.has(gpu) and game.connected.has(eps) and game._cable_paths[eps] == before, "Do not commit either state when candidate routing fails")
	blocker.free()
	_check(game.finish_precision_install(gpu), "Install the GPU with a connected EPS lead")
	_check(game.installed.has(gpu) and game.connected.has(eps), "Preserve both the GPU install and EPS connection")
	_check_lead(game, eps, game.cable_ports[eps].seated, game.cable_meshes[eps])


func _block_at(game: Node3D, at: Vector3, parent: Node3D = null) -> Node3D:
	var blocker := Node3D.new()
	var owner := parent if parent != null else game
	owner.add_child(blocker)
	blocker.global_position = at
	game.precision.collision.register_box(blocker, AABB(-Vector3.ONE * 0.002, Vector3.ONE * 0.004))
	game.precision.collision.sync()
	return blocker


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
