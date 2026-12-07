extends "res://tests/integration/precision_full_desktop_regression.gd"
## Click through both DIMMs, measuring both rendered index pads during the seating stroke.

const Capture := preload("res://blender-assets/north-7700x-kit/library/hands/godot-check/capture_poses.gd")
const CONTACT_TOLERANCE_MM := 1.0
var press_frames := 0
var worst_gap_mm := 0.0


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	desktop.show_virtual_gloves = true
	pick_and_install_part(&"standoff")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	pick_and_install_part(&"cpu")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	for id: StringName in [&"ram_a", &"ram_b"]:
		for end_index in 2:
			aim_and_click(session.controls.clip_tip_position(id, 0, end_index), &"dimm_clip", 0.24)
			verify(session.ram_clip_open(id, end_index), "%s latch %d opens" % [id, end_index])
		press_frames = 0
		worst_gap_mm = 0.0
		pick_and_install_part(id)
		verify(press_frames > 0, "%s receives pressure from both hands" % id)
		verify(worst_gap_mm <= CONTACT_TOLERANCE_MM, "%s both index pads touch the upper fins" % id)
		for end_index in 2:
			verify(not session.ram_clip_open(id, end_index), "%s latch %d locks" % [id, end_index])
		print("%s: %d bilateral press frames, maximum glove-to-fin gap %.2f mm" % [id, press_frames, worst_gap_mm])
		if failures: break
	finish()


func tick(frames := 1) -> void:
	for frame in frames:
		super.tick(1)
		if session.part_id not in [&"ram_a", &"ram_b"] or not session.dimm.press_active():
			continue
		press_frames += 1
		var crown := session.item.find_child("Ventilated fin crown", true, false) as MeshInstance3D
		var ends := Vector2.ZERO
		for side in 2:
			var glove: Node3D = session.shown_hands[side]
			var pulp: Vector3 = glove._index_tip.to_global(Vector3(0, -0.0055, 0.006))
			ends[side] = session.item.to_local(pulp).z
			worst_gap_mm = maxf(worst_gap_mm, absf(_glove_gap_mm(glove, pulp, crown)))
		verify(ends.x * ends.y < 0.0 and minf(absf(ends.x), absf(ends.y)) > 0.045, "Index pads press opposite ends")


func _glove_gap_mm(glove: Node3D, pulp: Vector3, crown: MeshInstance3D) -> float:
	if crown == null or not glove._model.is_visible_in_tree():
		return INF
	var top_points: Array[Vector3] = []
	var top_y := (crown.global_transform * crown.get_aabb()).end.y
	var faces := crown.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var center := crown.to_global((faces[i] + faces[i + 1] + faces[i + 2]) / 3.0)
		if absf(center.y - top_y) < 0.00025 and center.distance_to(pulp) < 0.008:
			top_points.append(center)
	var lowest := INF
	glove._skeleton.force_update_all_bone_transforms()
	for mesh: MeshInstance3D in glove._model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var data := mesh.mesh.surface_get_arrays(surface)
			var vertices := Capture.current_surface(mesh, data)
			var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
			for i in range(0, indices.size(), 3):
				var a := mesh.to_global(vertices[indices[i]])
				if a.distance_to(pulp) > 0.022:
					continue
				var b := mesh.to_global(vertices[indices[i + 1]])
				var c := mesh.to_global(vertices[indices[i + 2]])
				for top in top_points:
					# Probe the skin above actual tooth faces in millimetres. Negative is penetration.
					var hit = Geometry3D.segment_intersects_triangle(Vector3.DOWN * 10, Vector3.UP * 15,
						(a - top) * 1000, (b - top) * 1000, (c - top) * 1000)
					if hit != null:
						lowest = minf(lowest, hit.y)
	return lowest
