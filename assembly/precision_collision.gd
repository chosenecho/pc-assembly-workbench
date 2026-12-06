extends RefCounted

## The assembly poses are kinematic. Keep obstacles in a separate query layer
## so the existing picking rays and UI keep their own semantics.
const LAYER := 1 << 23
const SKIN := 0.00015
const ANGULAR_STEP := 0.002
const MAX_STEPS := 64

class Volume:
	var shape: Shape3D
	var local: Transform3D
	var radius: float

	func _init(geometry: Shape3D, pose: Transform3D, extent := 0.0) -> void:
		shape = geometry
		local = pose
		radius = pose.origin.length() + extent

class Obstacle:
	var owner: Node3D
	var body: RID
	var volumes: Array
	var enabled := false
	var pose := Transform3D.IDENTITY

var _world: World3D
var _obstacles: Array[Obstacle] = []
var _movers: Dictionary = {}
var _query := PhysicsShapeQueryParameters3D.new()


func _init(world: World3D) -> void:
	_world = world
	_query.collision_mask = LAYER


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for entry in _obstacles:
			PhysicsServer3D.free_rid(entry.body)


func box(bounds: AABB, inset := SKIN) -> Volume:
	var shape := BoxShape3D.new()
	shape.size = (bounds.size - Vector3.ONE * (2.0 * inset)).max(Vector3.ONE * 0.0002)
	return Volume.new(shape, Transform3D(Basis.IDENTITY, bounds.get_center()), shape.size.length() * 0.5)


func cylinder(center_z: float, length: float, radius: float) -> Volume:
	var shape := CylinderShape3D.new()
	shape.height = length
	shape.radius = radius
	return Volume.new(shape, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, center_z)), Vector2(length * 0.5, radius).length())


func register_box(owner: Node3D, bounds: AABB) -> void:
	register(owner, [box(bounds, 0.0)])


func register(owner: Node3D, volumes: Array) -> void:
	var entry := Obstacle.new()
	entry.owner = owner
	entry.volumes = volumes
	entry.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(entry.body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(entry.body, 0)
	PhysicsServer3D.body_set_collision_mask(entry.body, 0)
	for volume: Volume in volumes:
		PhysicsServer3D.body_add_shape(entry.body, volume.shape.get_rid(), volume.local)
	PhysicsServer3D.body_set_space(entry.body, _world.space)
	_obstacles.append(entry)


func register_model(owner: Node3D, excluded: Array = []) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(owner, meshes, excluded)
	register_meshes(owner, meshes)


func _collect_meshes(node: Node3D, meshes: Array[MeshInstance3D], excluded: Array) -> void:
	if node.name in excluded or node.has_meta(&"cable_wire"):
		return
	if node is MeshInstance3D and node.mesh != null and node.visible:
		meshes.append(node)
	for child in node.get_children():
		if child is Node3D and child.visible:
			_collect_meshes(child, meshes, excluded)


func register_meshes(owner: Node3D, meshes: Array[MeshInstance3D]) -> void:
	var inverse := owner.global_transform.affine_inverse()
	var faces := PackedVector3Array()
	for visual in meshes:
		var pose := inverse * visual.global_transform
		faces.append_array(pose_mesh_faces(pose, visual.mesh.get_faces()))
	if faces.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	register(owner, [Volume.new(shape, Transform3D.IDENTITY)])


func pose_mesh_faces(pose: Transform3D, faces: PackedVector3Array) -> PackedVector3Array:
	for index in faces.size():
		faces[index] = pose * faces[index]
	return faces


func move_volume(owner: Node3D, wanted: Transform3D, volumes: Array, receivers: Array = []) -> Transform3D:
	return sweep(owner.global_transform, wanted, volumes, owner, receivers)


func move_mesh(owner: Node3D, wanted: Transform3D, receivers: Array = []) -> Transform3D:
	var id := owner.get_instance_id()
	if not _movers.has(id):
		_movers[id] = model_boxes(owner)
	return move_volume(owner, wanted, _movers[id], receivers)


## One box for a small part and optional extra child volumes for a carried board.
func model_boxes(owner: Node3D) -> Array:
	var inverse := owner.global_transform.affine_inverse()
	var bounds := AABB()
	for visual: Node in owner.find_children("*", "MeshInstance3D", true, false):
		if not visual.is_visible_in_tree() or visual.mesh == null or visual.has_meta(&"collision_decoration"):
			continue
		var piece: AABB = (inverse * visual.global_transform) * visual.get_aabb()
		bounds = piece if not bounds.has_volume() else bounds.merge(piece)
	return [box(bounds)] if bounds.has_volume() else []


func bodies_for(owner: Node3D) -> Array[RID]:
	var bodies: Array[RID] = []
	for entry in _obstacles:
		if is_instance_valid(entry.owner) and (entry.owner == owner or owner.is_ancestor_of(entry.owner)):
			bodies.append(entry.body)
	return bodies


func sync(installing: Node3D = null) -> void:
	for index in range(_obstacles.size() - 1, -1, -1):
		var entry := _obstacles[index]
		if not is_instance_valid(entry.owner):
			PhysicsServer3D.free_rid(entry.body)
			_obstacles.remove_at(index)
			continue
		var enabled := entry.owner.is_visible_in_tree()
		if not enabled and installing != null and (entry.owner == installing or installing.is_ancestor_of(entry.owner)):
			enabled = true
			var child := entry.owner
			while child != installing:
				if not child.visible:
					enabled = false
					break
				child = child.get_parent_node_3d()
		enabled = enabled and not entry.owner.is_queued_for_deletion()
		if enabled != entry.enabled:
			entry.enabled = enabled
			PhysicsServer3D.body_set_collision_layer(entry.body, LAYER if enabled else 0)
		if enabled:
			var pose := entry.owner.global_transform
			if pose != entry.pose:
				entry.pose = pose
				PhysicsServer3D.body_set_state(entry.body, PhysicsServer3D.BODY_STATE_TRANSFORM, pose)


func sweep(from: Transform3D, wanted: Transform3D, volumes: Array, owner: Node3D = null, receivers: Array = []) -> Transform3D:
	if from.is_equal_approx(wanted) or volumes.is_empty():
		return wanted
	sync()
	var excluded: Array[RID] = []
	for entry in _obstacles:
		if not entry.enabled:
			continue
		if entry.owner == owner or (owner != null and owner.is_ancestor_of(entry.owner)) or receivers.has(entry.owner):
			excluded.append(entry.body)
	_query.exclude = excluded
	var space := _world.direct_space_state
	var radius := 0.0
	for volume: Volume in volumes:
		radius = maxf(radius, volume.radius)
	var rotation := from.basis.get_rotation_quaternion().angle_to(wanted.basis.get_rotation_quaternion())
	var steps := clampi(ceili(rotation * radius / ANGULAR_STEP), 1, MAX_STEPS)
	var accepted := from
	for step in range(1, steps + 1):
		var next := from.interpolate_with(wanted, float(step) / steps)
		var fraction := 1.0
		for volume: Volume in volumes:
			_query.shape = volume.shape
			_query.transform = accepted * volume.local
			_query.motion = (next * volume.local).origin - _query.transform.origin
			if _query.motion.length_squared() > 0.000000000001:
				var cast := space.cast_motion(_query)
				fraction = minf(fraction, cast[0])

		if fraction < 1.0:
			next = accepted.interpolate_with(next, fraction)
		# Shape casts translate a fixed orientation. Check the rotated endpoint too.
		if rotation > 0.0001 and _new_overlap(space, accepted, next, volumes):
			return accepted
		accepted = next
		if fraction < 1.0:
			break
	return accepted


func _new_overlap(space: PhysicsDirectSpaceState3D, from: Transform3D, to: Transform3D, volumes: Array) -> bool:
	_query.motion = Vector3.ZERO
	for volume: Volume in volumes:
		_query.shape = volume.shape
		_query.transform = to * volume.local
		var hits := space.intersect_shape(_query)
		if hits.is_empty():
			continue
		_query.transform = from * volume.local
		var old_rids: Array[RID] = []
		for hit: Dictionary in space.intersect_shape(_query):
			old_rids.append(hit.rid)
		for hit: Dictionary in hits:
			if hit.rid not in old_rids:
				return true
	return false
