extends "res://assembly/hands/glove_visual_regression.gd"
## Headless checks against the assembled connector triangles and the imported glove's articulated skin.
## Work in millimetres so intersection tolerances remain small relative to the PWM sidewall.
const Connector := preload("res://assembly/cables/cable_connector.gd")
const AXES := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]

func _plug_faces(plug: Node3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for child: MeshInstance3D in plug.find_children("*", "MeshInstance3D", true, false):
		var xf := plug.global_transform.affine_inverse() * child.global_transform
		for vertex in child.mesh.get_faces():
			faces.append((xf * vertex) * 1000.0)
	return faces

# Cast through the real shell from the outside and through the finger pad from
# inside the part. Their signed separation compares the two triangle surfaces at the same XY.
func _pad_gap(plug: TriangleMesh, pad: TriangleMesh, target: Vector3, outward: Vector3, span: Vector2) -> float:
	var side := Vector3.BACK if absf(outward.x) > 0.5 else Vector3.RIGHT
	var gap := INF
	for i in range(-8, 9):
		for j in range(-6, 7):
			var center := target + side * span.x * i / 8.0 + Vector3.UP * span.y * j / 6.0
			var shell := plug.intersect_segment(center + outward * 25, center - outward * 1.0)
			if shell.is_empty():
				continue
			var hit := pad.intersect_segment(center - outward * 8, center + outward * 12)
			if not hit.is_empty():
				gap = minf(gap, ((hit.position - shell.position) as Vector3).dot(outward))
	return gap

# Outermost triangle crossings give a conservative filled-envelope penetration.
# Taking the nearest exit over all three axes bounds depth even at edges and corners.
func _depth(plug: TriangleMesh, p: Vector3) -> float:
	var minimum := INF
	for axis: Vector3 in AXES:
		for sign_value: float in [-1.0, 1.0]:
			var direction := axis * sign_value
			var hit := plug.intersect_segment(p + direction * 90, p)
			if hit.is_empty():
				return 0.0
			minimum = minf(minimum, ((hit.position - p) as Vector3).dot(direction))
	return maxf(minimum, 0.0)

# Each active pad is an open patch of distal fabric triangles. Test its triangle
# edges against the other pads and sample the separation on inward-facing rays.
func _finger_separation(patches: Array, trees: Array[TriangleMesh], active: Array) -> Vector2:
	var crossings := 0
	var nearest := INF
	for a: int in active:
		var source: PackedVector3Array = patches[a]
		var box_a := _bounds(source)
		for b: int in active:
			if b <= a:
				continue
			var target: PackedVector3Array = patches[b]
			var box_b := _bounds(target)
			if box_a.intersects(box_b):
				for i in range(0, source.size(), 3):
					for edge in 3:
						if not trees[b].intersect_segment(source[i + edge], source[i + (edge + 1) % 3]).is_empty():
							crossings += 1
				for i in range(0, target.size(), 3):
					for edge in 3:
						if not trees[a].intersect_segment(target[i + edge], target[i + (edge + 1) % 3]).is_empty():
							crossings += 1
			for p in source:
				var direction := p.direction_to(box_b.get_center())
				var hit := trees[b].intersect_segment(p, p + direction * 100)
				if not hit.is_empty():
					nearest = minf(nearest, p.distance_to(hit.position))
	return Vector2(nearest, crossings)

func _check_grasp(id: StringName, hand_index: int, plug: Node3D, visual: Glove) -> void:
	var spec: Dictionary = Connector.SPECS[id]
	var hand := {"active": true, "pose": Transform3D.IDENTITY, "grip": true, "pinch": false, "press": false, "grip_style": spec.style}
	visual.display(hand, true, 0.2)
	var model: Node3D = visual.get_node("ServiceGlove")
	var geo := _digit_geometry(visual)
	check_finger_shells(visual, "%s/%d" % [id, hand_index], geo)
	var faces := _plug_faces(plug)
	var shell := TriangleMesh.new()
	shell.create_from_faces(faces)
	var box := _bounds(faces)
	var mirror := 1.0 if hand_index == 0 else -1.0
	var fan := Connector.is_fan(id)
	var is_atx := id == &"board"
	var is_gpu := id == &"gpu"
	var active := [0, 1, 2, 4] if is_atx else ([0, 4] if fan else [0, 1, 4])
	var x := [18., 0., -18., -33., 0.] if is_atx else [6.5, -6.5, 0., 0., (0.0 if is_gpu else 4.45)]
	var pad_gap := {}
	var max_depth := PackedFloat32Array([0., 0., 0., 0., 0., 0.])
	var free_clearance := PackedFloat32Array([INF, INF, INF, INF, INF])
	var pad_trees: Array[TriangleMesh] = []
	for f in 5:
		var pad := TriangleMesh.new()
		pad.create_from_faces(geo.pads[f])
		pad_trees.append(pad)
		if active.has(f):
			var dir := Vector3.BACK if f == 4 else Vector3.FORWARD
			var target := Vector3(x[f] * mirror, 2.0 if f == 4 else 4.0, (7.0 if is_gpu else 6.4) if f == 4 else (-3.75 if is_gpu else -4.25))
			var span := Vector2(1.6, 1.5) if f == 4 else Vector2(4.5, 2.5)
			if fan:
				dir = Vector3.RIGHT * mirror * (1.0 if f == 4 else -1.0)
				target = dir * 5.1 + Vector3.UP * 1.8
				span = Vector2(1.0, 2.0)
			var gap := _pad_gap(shell, pad, target, dir, span)
			pad_gap[Glove.FINGERS[f]] = snappedf(gap, 0.01)
			check(absf(gap) < 0.8, "%s/%d %s signed pad gap %.2f mm" % [id, hand_index, Glove.FINGERS[f], gap])
		else:
			# Distance to the tight shell box is a lower bound on free-finger separation.
			for p: Vector3 in geo.pads[f]:
				var nearest := p.clamp(box.position, box.end)
				free_clearance[f] = minf(free_clearance[f], p.distance_to(nearest))
			check(free_clearance[f] > 2.0, "%s/%d free %s lies against housing" % [id, hand_index, Glove.FINGERS[f]])
	for i in geo.points.size():
		var p: Vector3 = geo.points[i]
		if box.has_point(p):
			var owner: int = geo.owner[i]
			var slot := 5 if owner < 0 else owner
			max_depth[slot] = maxf(max_depth[slot], _depth(shell, p))
	for slot in max_depth.size():
		check(max_depth[slot] < 0.8, "%s/%d region %d enters housing %.2f mm" % [id, hand_index, slot, max_depth[slot]])
	var pad_spacing := _finger_separation(geo.pads, pad_trees, active)
	check(pad_spacing.y == 0, "%s/%d distal pad triangles intersect at %d edges" % [id, hand_index, pad_spacing.y])
	print("%s/%d inter_pad_ray_gap_mm=%.2f intersecting_edges=%d" % [id, hand_index, pad_spacing.x, pad_spacing.y])
	# The same canonical transform drives the closed glove and the plug on rotation.
	var tips := tips_mm(model)
	hand.pose = Transform3D(Basis.from_euler(Vector3(0.44, -1.17, 0.81)), Vector3(0.32, 0.93, -0.08))
	visual.display(hand, true, 0.016)
	var moved := tips_mm(model)
	for i in 5:
		check(moved[i].distance_to((hand.pose * (tips[i] * 0.001)) * 1000.) < 0.03, "%s fingertip slipped on rotation" % id)
	print("%s/%d signed_pad_gap_mm=%s penetration_index_to_thumb_and_palm_mm=%s free_pad_aabb_clearance_mm=%s" % [id, hand_index, pad_gap, max_depth, free_clearance])

func _run() -> void:
	for id: StringName in Connector.SPECS:
		var plug := Connector.make(id)
		root.add_child(plug)
		for side in 2:
			var visual := Glove.new()
			root.add_child(visual)
			visual.setup(side)
			_check_grasp(id, side, plug, visual)
			visual.free()
		plug.free()
	print("Connector glove regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
