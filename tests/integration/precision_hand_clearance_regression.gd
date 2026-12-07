extends SceneTree

## Replay the five desktop hand paths and measure the skinned geometry at 60 Hz.
const Main := preload("res://workbench/main.tscn")
const STEP := 1.0 / 60.0
const TABLE := Rect2(-1.06, -0.385, 1.86, 0.77)
const MAT := Rect2(-0.968, -0.32, 0.956, 0.66)
const CASE_BED := Rect2(0.045, -0.30, 0.62, 0.60)
const SURFACE_TOLERANCE := 0.001

var game: Node3D
var session: Node3D
var desktop: Node3D
var failures := 0
var frames := 0
var update_usec := 0
var minimum_gap := INF
var clearance_frame := 0
var clearance_side := 0
var clearance_vertex := Vector3.ZERO
var maximum_drift := 0.0
var measured_contacts := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	game = Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	desktop.show_virtual_gloves = true
	_expect(game.training_ready, "Training scene loads")
	_tick()

	_install(&"standoff")
	_report("Standoff", 0.002)

	desktop._queue_am5_latch()
	_wait_idle()
	_expect(game.cpu_latch_open, "The AM5 latch opens")
	_report("AM5 latch open", 0.002)
	_install(&"cpu")
	_reset_measurement()
	desktop._queue_am5_latch()
	_wait_idle()
	_expect(not game.cpu_latch_open, "The AM5 latch closes")
	_report("AM5 latch close", 0.002)

	for id: StringName in [&"ram_a", &"ram_b"]:
		var pair: Array = session.controls.clips[id][0]
		for index in pair.size():
			var clip: Node3D = pair[index]
			desktop._queue_dimm_clip(id, clip, clip.get_meta(&"side"))
			_wait_idle()
			_expect(session.ram_clip_open(id, index), "%s clip %d opens" % [id, index])
		_report("%s DIMM clips" % id, 0.009)
		if id == &"ram_a":
			_install(id)
			_reset_measurement()

	var cover: Node3D = session.controls.m2_cover
	cover._location = cover.Location.TRAY
	cover.tick()
	game.installed[&"ssd"] = true
	game.refresh_parts()
	desktop._queue_m2_lock()
	_wait_idle()
	_expect(game.ssd_fastened, "The supporting hand and pinch close the M.2 lock")
	_report("M.2 lock", 0.002)

	_install(&"psu")
	_report("PSU", 0.003)
	print("Hand clearance regression: %d failures across %d frames, mean session update %.0f µs" % [failures, frames, float(update_usec) / max(1, frames)])
	quit(int(failures > 0))


func _install(id: StringName) -> void:
	if id in [&"ram_a", &"ram_b"]:
		_aim_at(game.source_nodes[id].model.global_position)
	desktop._queue_pick_part(id)
	_wait_idle()
	_expect(session.part_id == id, "%s can be picked up" % id)
	if session.part_id != id:
		return
	if id in [&"ram_a", &"ram_b"]:
		_aim_at(game.slot_nodes[id].model.global_position)
	desktop._queue_install_part()
	_wait_idle()
	_expect(game.installed.has(id), "%s can be seated" % id)


func _aim_at(point: Vector3) -> void:
	desktop.orbit.focus_point(point, 0.48)
	desktop.orbit.snap_to_goal()
	var motion := InputEventMouseMotion.new()
	motion.position = game.fixed_camera.unproject_position(point)
	desktop.handle_input(motion)


func _wait_idle() -> void:
	for frame in 180:
		if not desktop.is_busy():
			break
		_tick()
	_expect(not desktop.is_busy(), "The desktop action finishes")
	_tick()


func _tick() -> void:
	desktop.sample(STEP)
	var start := Time.get_ticks_usec()
	session.update_hands(STEP)
	update_usec += Time.get_ticks_usec() - start
	frames += 1
	for side in 2:
		var glove: Node3D = session.shown_hands[side]
		if not glove._model.is_visible_in_tree():
			continue
		_measure_surface(glove, side)
		var anchor: Node3D = glove._brace_reference if glove._psu_ear else null
		if anchor != null:
			_record_contact(anchor.global_position, glove.global_position)
		elif glove._bench_pinch and session.hands[side].pinch and glove._blend >= 1.0:
			var index_tip: Vector3 = glove._index_tip.global_position
			var thumb_tip: Vector3 = glove._thumb_tip.global_position
			var midpoint := index_tip.lerp(thumb_tip, 0.5)
			_record_contact(midpoint, glove.global_position)
		elif desktop._hands[side].bench_support and session.hands[side].press and glove._blend >= 1.0:
			_record_contact(glove._index_tip.global_position, glove.global_position)


func _record_contact(actual: Vector3, target: Vector3) -> void:
	maximum_drift = maxf(maximum_drift, actual.distance_to(target))
	measured_contacts += 1


func _measure_surface(glove: Node3D, side: int) -> void:
	var skeleton: Skeleton3D = glove._skeleton
	skeleton.force_update_all_bone_transforms()
	for mesh: MeshInstance3D in glove._model.find_children("*", "MeshInstance3D", true, false):
		var binds: Array[Transform3D] = []
		if mesh.skin:
			for i in mesh.skin.get_bind_count():
				var bone := mesh.skin.get_bind_bone(i)
				if bone < 0:
					bone = skeleton.find_bone(mesh.skin.get_bind_name(i))
				binds.append(skeleton.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(i))
		for surface in mesh.mesh.get_surface_count():
			var data := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = data[Mesh.ARRAY_BONES] if mesh.skin else PackedInt32Array()
			var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS] if mesh.skin else PackedFloat32Array()
			@warning_ignore("integer_division")
			var influences := weights.size() / vertices.size()
			var world := mesh.global_transform
			for i in vertices.size():
				var point := vertices[i] if influences == 0 else Vector3.ZERO
				for j in influences:
					var at := i * influences + j
					if weights[at] > 0.0:
						point += (binds[bones[at]] * vertices[i]) * weights[at]
				point = world * point
				var xz := Vector2(point.x, point.z)
				if TABLE.has_point(xz):
					var height := 0.876 if MAT.has_point(xz) else (0.874 if CASE_BED.has_point(xz) else 0.870)
					var gap := point.y - height
					if gap < minimum_gap:
						minimum_gap = gap
						clearance_frame = frames
						clearance_side = side
						clearance_vertex = point


func _report(action: String, drift_limit: float) -> void:
	print("%s: minimum gap %.2f mm (frame %d, hand %d, vertex %s), maximum settled contact drift %.2f mm" % [
		action, minimum_gap * 1000.0, clearance_frame, clearance_side, clearance_vertex, maximum_drift * 1000.0])
	_expect(is_finite(minimum_gap) and minimum_gap >= -SURFACE_TOLERANCE, "%s clears the horizontal surfaces" % action)
	_expect(measured_contacts > 0 and maximum_drift <= drift_limit, "%s stays at its contact" % action)
	_reset_measurement()


func _reset_measurement() -> void:
	minimum_gap = INF
	maximum_drift = 0.0
	measured_contacts = 0


func _expect(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
