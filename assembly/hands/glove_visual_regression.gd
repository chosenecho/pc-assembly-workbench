extends SceneTree
## Exercises the hand meshes and gestures used by both input adapters.
const Glove := preload("res://assembly/hands/glove_visual.gd")
const POSES := ["open", "press", "pinch", "grip", "drive", "pinch_press", "brace"]
const INPUTS := [[false,false,false], [false,false,true], [true,false,false], [false,true,false], [false,true,true], [true,false,true], [false,true,true]]

var failures := 0
var checks := 0

## Skin in the same bind space as Godot's vertex shader; available with the headless renderer.
func current_surface(node: MeshInstance3D, arrays: Array) -> PackedVector3Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	if not node.skin:
		return verts
	var skeleton := node.get_node(node.skeleton) as Skeleton3D
	var transforms: Array[Transform3D] = []
	for j in node.skin.get_bind_count():
		var bone := node.skin.get_bind_bone(j)
		if bone < 0:
			bone = skeleton.find_bone(node.skin.get_bind_name(j))
		transforms.append(skeleton.get_bone_global_pose(bone) * node.skin.get_bind_pose(j))
	for k in verts.size():
		var result := Vector3.ZERO
		for s in 4:
			var weight: float = arrays[Mesh.ARRAY_WEIGHTS][4*k+s]
			if weight > 0:
				result += (transforms[arrays[Mesh.ARRAY_BONES][4*k+s]] * verts[k]) * weight
		verts[k] = result
	return verts

func check_brace(visual: Glove, model: Node3D, side: int) -> void:
	var body := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var points := current_surface(body, body.mesh.surface_get_arrays(0))
	var plane_min := INF
	var pad_min := PackedFloat32Array([INF,INF,INF,INF,INF])
	var tips: Array[Vector3] = []
	for finger: String in Glove.FINGERS:
		tips.append((model.find_child("*__" + finger + "_tip",true,false) as Node3D).global_position)
	for p in points:
		var pos := body.global_transform * p
		plane_min = minf(plane_min, pos.y)
		for i in tips.size():
			if pos.distance_to(tips[i]) < .016:
				pad_min[i] = minf(pad_min[i], pos.y)
	for i in tips.size():
		check(pad_min[i] >= -.002 and pad_min[i] < .003, "brace %s finger pad farther than 3mm from wall or more than 2mm inside" % Glove.FINGERS[i])
	check(plane_min >= -.002 and plane_min <= .002, "brace surface contact outside +/-2mm")
	check(absf(model.position.x) < .002 and model.position.z > .090 and model.position.z < .105, "brace center of pressure under proximal pads")
	check(visual._gesture == Glove.Gesture.BRACE, "brace precedence")
	var pad_mm: Array = Array(pad_min).map(func(value: float) -> float: return snappedf(value*1000, .01))
	print("brace side=%d wrist_to_anchor_mm=%.1f lowest_surface_mm=%.2f finger_pad_mm=%s" % [side,model.position.z*1000,plane_min*1000,pad_mm])


func surface_mm(model: Node3D) -> PackedVector3Array:
	var body := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var points := PackedVector3Array()
	for surface in body.mesh.get_surface_count():
		for vertex in current_surface(body, body.mesh.surface_get_arrays(surface)):
			points.append((body.global_transform * vertex) * 1000.0)
	return points

# Shared knuckle webbing belongs to the palm. Compare triangles owned entirely by
# one digit, beginning 9 mm beyond its root, including the sides of curled fingers.
func _digit_geometry(visual: Glove) -> Dictionary:
	var body := visual._model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var bind_roles := PackedInt32Array()
	for bind in body.skin.get_bind_count():
		var bone := body.skin.get_bind_bone(bind)
		if bone < 0:
			bone = visual._skeleton.find_bone(body.skin.get_bind_name(bind))
		bind_roles.append(visual._bone_ids.find(bone))
	var points := PackedVector3Array()
	var owner := PackedInt32Array()
	var shells: Array[PackedVector3Array] = []
	var pads: Array[PackedVector3Array] = []
	for finger in Glove.FINGERS:
		shells.append(PackedVector3Array())
		pads.append(PackedVector3Array())
	for surface in body.mesh.get_surface_count():
		var arrays := body.mesh.surface_get_arrays(surface)
		var vertices := current_surface(body, arrays)
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var roles := PackedInt32Array()
		for i in vertices.size():
			vertices[i] = (body.global_transform * vertices[i]) * 1000.0
			var strongest := 4 * i
			for k in range(1, 4):
				if weights[4 * i + k] > weights[strongest]:
					strongest = 4 * i + k
			var role := bind_roles[bones[strongest]]
			roles.append(role)
			owner.append(role / 3 if role >= 0 else -1)
		points.append_array(vertices)
		for i in range(0, indices.size(), 3):
			var a := indices[i]
			var b := indices[i + 1]
			var c := indices[i + 2]
			if mini(roles[a], mini(roles[b], roles[c])) < 0:
				continue
			var digit := roles[a] / 3
			if roles[b] / 3 != digit or roles[c] / 3 != digit:
				continue
			if maxi(roles[a], maxi(roles[b], roles[c])) % 3 == 0:
				var center := (vertices[a] + vertices[b] + vertices[c]) / 3.0
				if center.distance_to(visual._joints[digit * 3].global_position * 1000.0) <= 9.0:
					continue
			var is_pad := roles[a] % 3 == 2 and roles[a] == roles[b] and roles[a] == roles[c]
			for corner in [a, b, c]:
				shells[digit].append(vertices[corner])
				if is_pad:
					pads[digit].append(vertices[corner])
	return {"points": points, "owner": owner, "pads": pads, "shells": shells}

func _bounds(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	return box

func _edge_crosses_shell(source: PackedVector3Array, target: TriangleMesh) -> bool:
	for i in range(0, source.size(), 3):
		for edge in 3:
			if not target.intersect_segment(source[i + edge], source[i + (edge + 1) % 3]).is_empty():
				return true
	return false

func check_finger_shells(visual: Glove, label: String, geometry: Dictionary = {}) -> void:
	var geo := _digit_geometry(visual) if geometry.is_empty() else geometry
	var trees: Array[TriangleMesh] = []
	var boxes: Array[AABB] = []
	for patch: PackedVector3Array in geo.shells:
		if patch.is_empty():
			check(false, "%s missing finger shell" % label)
			return
		var tree := TriangleMesh.new()
		tree.create_from_faces(patch)
		trees.append(tree)
		boxes.append(_bounds(patch))
	for a in trees.size():
		for b in range(a + 1, trees.size()):
			var crossing := boxes[a].intersects(boxes[b]) and (_edge_crosses_shell(geo.shells[a], trees[b]) or _edge_crosses_shell(geo.shells[b], trees[a]))
			check(not crossing, "%s %s/%s finger shells intersect" % [label, Glove.FINGERS[a], Glove.FINGERS[b]])

func tips_mm(model: Node3D) -> PackedVector3Array:
	var tips := PackedVector3Array()
	for finger: String in Glove.FINGERS:
		var tip := model.find_child("*__" + finger + "_tip", true, false) as Node3D
		tips.append(tip.global_position * 1000.0)
	return tips

func check_corner(model: Node3D, style: StringName) -> void:
	var tips := tips_mm(model)
	var points := surface_mm(model)
	var penetration := 0.0
	var lowest := INF
	var shallow := style == &"shallow_wrap"
	var contact := PackedFloat32Array([INF, INF, INF, INF, INF])
	for p in points:
		lowest = minf(lowest, p.y)
		penetration = maxf(penetration, minf(-p.y, p.z))
		for i in tips.size():
			if p.distance_to(tips[i]) > 14:
				continue
			if i < 4 and p.y < -10:
				contact[i] = minf(contact[i], absf(p.z))
			elif i == 4 and p.z > 3:
				contact[i] = minf(contact[i], absf(p.y))
	for i in 4:
		check(tips[i].y < (-8.0 if shallow else -15.0) and absf(tips[i].z) < 7, "%s %s misses lateral face" % [style, Glove.FINGERS[i]])
	if shallow:
		check(lowest > -20, "shallow hook runs %.2f mm below the rim" % -lowest)
		print("shallow_wrap lowest_glove_vertex_mm=%.2f" % lowest)
	for i in tips.size():
		check(contact[i] < 2.5, "%s %s pad gap %.2f mm" % [style, Glove.FINGERS[i], contact[i]])
	check(penetration < 2.0, "%s shell penetrates corner by %.2f mm" % [style, penetration])
	print("%s pad_gap_mm=%s max_penetration_mm=%.2f" % [style, contact, penetration])

func check_driver(model: Node3D) -> void:
	var tips := tips_mm(model)
	var contact := PackedFloat32Array([INF, INF, INF, INF, INF])
	var penetration := 0.0
	for p in surface_mm(model):
		if absf(p.x) > 33:
			continue
		var radius := Vector2(p.y, p.z).length()
		penetration = maxf(penetration, 12 - radius)
		for i in tips.size():
			if p.distance_to(tips[i]) < 14:
				contact[i] = minf(contact[i], absf(radius - 12))
	for i in tips.size():
		check(contact[i] < 2, "driver %s pad gap %.2f mm" % [Glove.FINGERS[i], contact[i]])
	check(penetration < 1.5, "driver handle penetrates glove by %.2f mm" % penetration)
	check(tips[0].z > 10 and tips[4].z < -10, "driver thumb opposes the folded fingers")
	print("driver_handle pad_gap_mm=%s max_penetration_mm=%.2f" % [contact, penetration])

func check_syringe(model: Node3D, side: float) -> void:
	var tips := tips_mm(model)
	var pad_gap := Vector3(INF, INF, INF)
	var penetration := 0.0
	var lowest := INF
	for p in surface_mm(model):
		var radius := Vector2(p.x, p.y).length()
		var barrel_depth := minf(5.5 - radius, 27.5 - absf(p.z + 4))
		var plunger_depth := minf(8 - radius, 1.5 - absf(p.z - 24))
		penetration = maxf(penetration, maxf(barrel_depth, plunger_depth))
		lowest = minf(lowest, p.y)
		for i in 2:
			var face := side if i == 0 else -side
			if p.x * face > 3 and absf(p.z + 5) < 14 and p.distance_to(tips[i]) < 13:
				pad_gap[i] = minf(pad_gap[i], absf(radius - 5.5))
		if radius < 7.8 and p.distance_to(tips[4]) < 13:
			pad_gap.z = minf(pad_gap.z, absf(p.z - 25.5))
	check(pad_gap.x < 2 and pad_gap.y < 2, "syringe index/middle miss opposite barrel walls: %s" % pad_gap)
	check(pad_gap.z < 2, "syringe thumb misses plunger cap: %.2f mm" % pad_gap.z)
	check(lowest > -8 and penetration < 1.8, "syringe glove crosses resting plane or tool mesh")
	print("paste_syringe finger/pad gaps_mm=%s max_penetration_mm=%.2f" % [pad_gap, penetration])

func check_precision(model: Node3D, style: StringName, width: float, side: float) -> void:
	var board := style == &"board_pinch"
	var axis := Vector3.UP if board else Vector3.LEFT * side
	var half_width := width * 500.0
	var tips := tips_mm(model)
	var gap := Vector2(INF, INF)
	var penetration := 0.0
	var lowest := INF
	for p in surface_mm(model):
		lowest = minf(lowest, p.y)
		var depth := minf(half_width - absf(p.y), 7 - p.z) if board else minf(half_width - absf(p.x), minf(2 - absf(p.y), 20 - absf(p.z)))
		penetration = maxf(penetration, depth)
		if p.distance_to(tips[0]) < 14:
			gap.x = minf(gap.x, p.distance_to(axis * half_width))
		if p.distance_to(tips[4]) < 14:
			gap.y = minf(gap.y, p.distance_to(-axis * half_width))
	check(tips[0].dot(axis) > 0 and tips[4].dot(axis) < 0, "%s thumb and index oppose" % style)
	check(gap.x < 4 and gap.y < 4, "%s %.1f mm surface contact error %s" % [style, width * 1000, gap])
	check(penetration < 2, "%s %.1f mm rolled into object by %.2f mm" % [style, width*1000, penetration])
	if not board:
		check(lowest > -2.5, "precision lift crosses work surface by %.2f mm" % (-2 - lowest))
	print("%s width_mm=%.1f opposed_pad_gap_mm=%s max_penetration_mm=%.2f" % [style, width*1000, gap, penetration])

func check_carry_shapes(visual: Glove, model: Node3D, hand: Dictionary) -> void:
	hand.brace = false
	hand.grip = true
	hand.pinch = false
	hand.press = false
	for style in [&"edge_wrap", &"tray_cradle", &"shallow_wrap"]:
		hand.grip_style = style
		visual.display(hand, true, 0.2)
		check_corner(model, style)
		check_finger_shells(visual, style)
	# A tracked wrist remains free after pickup. Each fingertip must follow the
	# controller rigidly, including rotations away from the tabletop plane.
	var before_turn := tips_mm(model)
	var tracked := Transform3D(Basis.from_euler(Vector3(0.49, -0.82, 0.63)), Vector3(0.11, 0.07, -0.09))
	hand.pose = tracked
	visual.display(hand, true, 0.016)
	var after_turn := tips_mm(model)
	for i in after_turn.size():
		var expected_tip := tracked * (before_turn[i] / 1000.0)
		check(after_turn[i].distance_to(expected_tip * 1000.0) < 0.1, "tracked shallow grip slipped on wrist rotation")
	hand.pose = Transform3D.IDENTITY
	visual.display(hand, false, 0.016)
	var table_clearance := INF
	for frame in 8:
		visual.display(hand, true, 1.0 / 60.0)
		for p in surface_mm(model):
			table_clearance = minf(table_clearance, 26 + p.y)
	check(table_clearance >= 0, "shallow pickup crosses tabletop during curling by %.2f mm" % -table_clearance)
	print("shallow_wrap pickup_table_clearance_mm=%.2f" % table_clearance)
	hand.grip_style = &"driver_handle"
	visual.display(hand, true, 0.2)
	check_driver(model)
	check_finger_shells(visual, "driver_handle")
	var held_tip := visual._index_tip.global_position
	hand.press = true
	visual.display(hand, true, 0.2)
	check(held_tip.distance_to(visual._index_tip.global_position) < 0.0001, "squeezing driver maintains handle contact")
	hand.grip_style = &"paste_syringe"
	hand.press = false
	visual.display(hand, true, 0.2)
	check_syringe(model, visual._side)
	check_finger_shells(visual, "paste_syringe")
	visual.display(hand, false, 0.016)
	var syringe_clearance := INF
	for frame in 8:
		visual.display(hand, true, 1.0 / 60.0)
		for p in surface_mm(model):
			syringe_clearance = minf(syringe_clearance, p.y + 8)
	check(syringe_clearance >= 0, "syringe pickup crosses the resting plane by %.2f mm" % -syringe_clearance)
	print("paste_syringe pickup_table_clearance_mm=%.2f" % syringe_clearance)
	var barrel_contacts := tips_mm(model)
	hand.press = true
	visual.display(hand, true, 0.2)
	check(barrel_contacts == tips_mm(model), "dispensing maintains the three syringe contacts")
	for style in [&"board_pinch", &"precision_pinch"]:
		hand.grip_style = style
		var widths := [0.0016, 0.005, 0.009] if style == &"board_pinch" else [0.022, 0.031, 0.04]
		for width: float in widths:
			hand.grip_thickness = width
			visual.display(hand, true, 0.2)
			check_precision(model, style, width, visual._side)
			check_finger_shells(visual, "%s/%.1f mm" % [style, width * 1000.0])
	# A DIMM lying flat can be lifted by its 35 mm cross-section before the
	# carried module is regripped. Its lower face is 4.5 mm below this frame.
	hand.grip_style = &"precision_pinch"
	hand.grip_thickness = 0.035
	hand.grip_approach = 0.045
	visual.display(hand, false, 0.02)
	var dimm_clearance := INF
	for frame in 8:
		visual.display(hand, true, 1.0 / 60.0)
		for p in surface_mm(model):
			dimm_clearance = minf(dimm_clearance, p.y + 4.5)
	check(dimm_clearance > 0, "DIMM pickup crosses tabletop by %.2f mm" % -dimm_clearance)
	check_precision(model, &"precision_pinch", 0.035, visual._side)
	print("flat_dimm pickup_table_clearance_mm=%.2f" % dimm_clearance)
	# Interrupt a running pose transition and change the contact frame, too.
	hand.grip_style = &"edge_wrap"
	visual.display(hand, true, 0.034)
	var previous := tips_mm(model)
	hand.pose = Transform3D(Basis(Vector3.UP, 0.65), Vector3(0.025, 0.017, 0.005))
	hand.erase("grip_style")
	hand.erase("grip_thickness")
	hand.grip = false
	hand.press = true
	visual.display(hand, true, 0)
	var interrupted := tips_mm(model)
	for i in previous.size():
		check(previous[i].distance_to(interrupted[i]) < 0.1, "interrupted %s snaps on first frame" % Glove.FINGERS[i])
	visual.display(hand, true, 0.2)
	check(visual._index_tip.global_position.distance_to(hand.pose.origin) < 0.0001, "press ends on its new contact")

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, detail: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(detail)

func _run() -> void:
	for side in 2:
		var visual := Glove.new()
		root.add_child(visual)
		visual.setup(side)
		var model: Node3D = visual.get_node("ServiceGlove")
		var skins := 0
		for child in model.find_children("*", "MeshInstance3D", true, false):
			if child.skin != null and child.skin.get_bind_count() >= 16:
				skins += 1
		check(skins == 1, "side %d has %d continuous wrist-and-five-digit skins" % [side, skins])
		var hand := {"active": true, "pose": Transform3D.IDENTITY, "pinch": false, "grip": false, "press": false}
		for i in POSES.size():
			hand.brace = POSES[i] == "brace"
			hand.pinch = INPUTS[i][0]
			hand.grip = INPUTS[i][1]
			hand.press = INPUTS[i][2]
			visual.display(hand, true, 0.2)
			check(visual.visible and model.visible, POSES[i] + " glove missing")
			var separation := visual._thumb_tip.global_position.distance_to(visual._index_tip.global_position)
			print("side=%d pose=%s meshes=%d skin=%d tip_distance_mm=%.2f" % [side, POSES[i], model.find_children("*", "MeshInstance3D", true, false).size(), skins, separation * 1000.0])
			if hand.pinch:
				check(separation > 0.002 and separation < 0.007, POSES[i] + " pinch tip separation outside 2–7mm")
			if POSES[i] == "grip":
				# Without an object the tips fold back toward the palm, past the base knuckles.
				for digit in 4:
					var finger: String = Glove.FINGERS[digit]
					var end := model.find_child("*__" + finger + "_tip", true, false) as Node3D
					var tip := model.to_local(end.global_position) * 1000.0
					var knuckle := model.to_local(visual._joints[digit * 3].global_position) * 1000.0
					check(tip.y > -31.0 and tip.y < -12.0 and tip.z > knuckle.z, "free fist %s fingertip outside folded position: %s mm" % [finger, tip])
				check_finger_shells(visual, "free fist")
			if hand.brace:
				check_brace(visual, model, side)
			if has_method(&"capture"):
				call(&"capture", model, side, POSES[i])
		check_carry_shapes(visual, model, hand)
		visual.display(hand, false, 0.2)
		check(visual.visible and visual.get_node("ContactPoint").is_visible_in_tree() and not model.visible, "idle cursor")
		hand.active = false
		visual.display(hand, true, 0.2)
		check(not visual.visible, "tracking lost")
		visual.free()
	print("Glove regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
