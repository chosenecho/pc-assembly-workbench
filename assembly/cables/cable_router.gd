extends RefCounted
## Routes the rendered wire against the same query layer as the held connector.

const Collision := preload("res://assembly/precision_collision.gd")
const Connector := preload("res://assembly/cables/cable_connector.gd")
const CLEARANCE := 0.00015
# Open service-side lanes above the GPU and around either end of the tower.
const SERVICE_LANES := [
	Vector3(0.394, 1.055, 0.175), Vector3(0.394, 1.105, 0.149),
	Vector3(0.394, 1.105, -0.060), Vector3(0.334, 1.002, -0.040),
	Vector3(0.334, 1.105, -0.187), Vector3(0.337, 0.977, -0.187),
	Vector3(0.241, 1.105, -0.032), Vector3(0.169, 1.105, -0.032),
	Vector3(0.178, 1.105, -0.187), Vector3(0.178, 0.977, -0.187),
	Vector3(0.392, 0.982, 0.004), Vector3(0.395, 0.982, -0.081),
	Vector3(0.158, 0.986, -0.111), Vector3(0.170, 0.986, -0.110),
	Vector3(0.174, 0.977, -0.081), Vector3(0.174, 0.964, -0.033),
]

var _collision: Collision
var _space: PhysicsDirectSpaceState3D
var _shape := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _init(world: World3D, collision: Collision) -> void:
	_collision = collision
	_space = world.direct_space_state
	_query.collision_mask = Collision.LAYER
	_query.shape = _shape


## Call after syncing obstacle transforms. The empty path means the plug pose is blocked.
func route(lead: Node3D, id: StringName, anchor: Vector3, plug: Transform3D, housing: Node3D, previous := PackedVector3Array()) -> PackedVector3Array:
	var terminal := _collision.bodies_for(housing)
	if not _tails_clear(lead.get_child(0), plug, terminal):
		return PackedVector3Array()
	var turn := Connector.lead_exit(id, plug)
	var radius := Connector.lead_radius(id) + CLEARANCE
	if previous.size() >= 2 and previous[0].is_equal_approx(anchor):
		var adjusted := previous.duplicate()
		adjusted[adjusted.size() - 1] = turn
		if _path_clear(adjusted, radius):
			return adjusted
		# Keep the last cleared bend while the new plug pose travels around it.
		# Only the rendered dogleg is accepted, after retesting its full radius.
		adjusted.insert(adjusted.size() - 1, previous[-1])
		if adjusted.size() <= SERVICE_LANES.size() and _path_clear(adjusted, radius):
			return _prune_path(adjusted, radius)
	var slack := clampf(anchor.distance_to(turn) * 0.19, 0.006, 0.047)
	var crown := Vector3(anchor.x, maxf(anchor.y, turn.y) + slack, anchor.z)
	var approach := turn + plug.basis.y * slack
	var curved := PackedVector3Array([anchor])
	for i in range(1, 5):
		curved.append(anchor.bezier_interpolate(crown, approach, turn, i * 0.25))
	if _path_clear(curved, radius):
		return curved
	# Every candidate includes both endcaps. A blocked end cannot be routed around.
	if not _span_clear(anchor, anchor, radius) or not _span_clear(turn, turn, radius):
		return PackedVector3Array()
	var points := PackedVector3Array([anchor, turn])
	points.append_array(SERVICE_LANES)
	var above := turn + Vector3.UP * maxf(0.012, 1.099 - turn.y)
	points.append(above)
	points.append(turn + plug.basis.y * 0.012)
	points.append(anchor + Vector3.UP * 0.04)
	return _shortest_clear_path(points, radius)


func _tails_clear(tails: MultiMeshInstance3D, plug: Transform3D, terminal: Array[RID]) -> bool:
	var spans: Array[Transform3D] = tails.get_meta(&"spans")
	var radius: float = tails.multimesh.mesh.top_radius + CLEARANCE
	# The first span starts in its own terminal, where contact is by design.
	var world: Array[RID] = []
	for i in spans.size():
		var wire := plug * spans[i]
		var half_span := wire.basis.y * 0.5
		if not _span_clear(wire.origin - half_span, wire.origin + half_span, radius, terminal if i % 2 == 0 else world):
			return false
	return true


func _shortest_clear_path(points: PackedVector3Array, radius: float) -> PackedVector3Array:
	var parents := PackedInt32Array()
	var costs := PackedFloat32Array()
	parents.resize(points.size())
	parents.fill(-1)
	costs.resize(points.size())
	costs.fill(INF)
	costs[0] = 0.0
	var visited := PackedByteArray()
	visited.resize(points.size())
	for _step in points.size():
		var current := -1
		var best := INF
		for i in points.size():
			var score := costs[i] + points[i].distance_to(points[1])
			if not visited[i] and score < best:
				current = i
				best = score
		if current < 0:
			break
		# From the lowest estimated cost, a clear direct finish meets that
		# estimate exactly. No other queued route can be shorter.
		if _span_clear(points[current], points[1], radius):
			var path := PackedVector3Array([points[1]])
			while current >= 0:
				path.append(points[current])
				current = parents[current]
			path.reverse()
			return path
		visited[current] = 1
		for i in range(2, points.size()):
			if visited[i]:
				continue
			var cost := costs[current] + points[current].distance_to(points[i])
			if cost < costs[i] and _span_clear(points[current], points[i], radius):
				costs[i] = cost
				parents[i] = current
	return PackedVector3Array()


func _prune_path(points: PackedVector3Array, radius: float) -> PackedVector3Array:
	for i in range(points.size() - 2):
		if _span_clear(points[i], points[-1], radius):
			var end := points[-1]
			points.resize(i + 1)
			points.append(end)
			break
	return points


func _path_clear(points: PackedVector3Array, radius: float) -> bool:
	for i in range(1, points.size()):
		if not _span_clear(points[i - 1], points[i], radius):
			return false
	return true


func _span_clear(a: Vector3, b: Vector3, radius: float, exclude: Array[RID] = []) -> bool:
	var delta := b - a
	var length := delta.length()
	_shape.radius = radius
	_shape.height = maxf(length, 0.00001) + 2.0 * radius
	var basis := Basis(Quaternion(Vector3.UP, delta / length)) if length > 0.00001 else Basis.IDENTITY
	_query.transform = Transform3D(basis, (a + b) * 0.5)
	_query.exclude = exclude
	return _space.intersect_shape(_query, 1).is_empty()
