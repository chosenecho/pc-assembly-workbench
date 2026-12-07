extends SceneTree
## P0 Jolt Physics Foundation Regression:
## Verifies Jolt 90Hz + interpolation settings, 7-layer collision matrix isolation from
## PrecisionCollision (Bit 23), real PhysicsMaterial library, multi-box compound colliders
## (zero dynamic ConcavePolygonShapes), floor drop vs out-of-room anti-tunneling recovery,
## F9 reset rebind (freeing R for 6DoF rotation), and assessment tidy-button hiding.

const Main := preload("res://workbench/main.tscn")
const PhysicsWorld := preload("res://workbench/physics_world.gd")
const PrecisionCollision := preload("res://assembly/precision_collision.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _step_physics(frames: int) -> void:
	for _i in frames:
		await physics_frame


func _count_box_shapes(body: RigidBody3D) -> int:
	var n := 0
	for child in body.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			n += 1
	return n


func _has_concave_shape(body: RigidBody3D) -> bool:
	for child in body.get_children():
		if child is CollisionShape3D and child.shape is ConcavePolygonShape3D:
			return true
	return false


func _run() -> void:
	# 1. Engine settings: Jolt Physics @ 90 Hz + physics interpolation
	_expect(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics",
		"3D physics engine is Godot 4.7 built-in Jolt Physics")
	_expect(Engine.physics_ticks_per_second == 90,
		"Physics tick rate is 90 Hz (got %d)" % Engine.physics_ticks_per_second)
	_expect(bool(ProjectSettings.get_setting("physics/common/physics_interpolation")),
		"Physics interpolation is enabled globally")

	var game := Main.instantiate()
	root.add_child(game)
	await _step_physics(6)

	var pw: PhysicsWorld = game.physics_world
	_expect(game.fixed_camera.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF,
		"Desktop free camera disables physics interpolation for zero-lag unproject")

	# 2. Collision layer matrix & Bit 23 isolation
	_expect(pw.chassis_body.collision_layer == PhysicsWorld.LAYER_CHASSIS,
		"Chassis uses LAYER_CHASSIS")
	_expect((pw.chassis_body.collision_layer & PrecisionCollision.LAYER) == 0 and (pw.chassis_body.collision_mask & PrecisionCollision.LAYER) == 0,
		"Chassis is isolated from PrecisionCollision Bit 23")
	for id: StringName in [&"board", &"psu", &"gpu", &"cooler", &"fan", &"cooler_fan"]:
		_expect(pw.part_bodies[id].collision_layer == PhysicsWorld.LAYER_LARGE_PART,
			"Large part %s uses LAYER_LARGE_PART" % id)
	for id: StringName in [&"cpu", &"ram_a", &"ram_b", &"ssd"]:
		_expect(pw.part_bodies[id].collision_layer == PhysicsWorld.LAYER_SMALL_PART,
			"Small part %s uses LAYER_SMALL_PART" % id)
	_expect(pw.part_bodies[&"standoff"].collision_layer == PhysicsWorld.LAYER_FASTENER,
		"Standoff uses LAYER_FASTENER")
	for id: StringName in [&"driver", &"paste"]:
		_expect(pw.part_bodies[id].collision_layer == PhysicsWorld.LAYER_TOOL,
			"Tool %s uses LAYER_TOOL" % id)

	# 3. PhysicsMaterial library calibration
	_expect(is_equal_approx(pw.materials[&"esd_mat"].friction, 0.88), "ESD mat friction = 0.88")
	_expect(is_equal_approx(pw.materials[&"tempered_glass"].friction, 0.30), "Tempered glass friction = 0.30")
	_expect(is_equal_approx(pw.materials[&"painted_steel"].friction, 0.48), "Painted steel friction = 0.48")
	_expect(is_equal_approx(pw.materials[&"pcb_fr4"].friction, 0.55), "PCB FR-4 friction = 0.55")
	_expect(pw.part_bodies[&"standoff"].angular_damp >= 4.0, "Fastener has high angular damping against endless rolling")

	# 4. Multi-box compound colliders & zero dynamic ConcavePolygonShapes
	_expect(_count_box_shapes(pw.chassis_body) >= 9 and not _has_concave_shape(pw.chassis_body),
		"Chassis uses refined multi-box hollow+feet compound collider (no dynamic concave)")
	_expect(_count_box_shapes(pw.part_bodies[&"board"]) == 3, "Motherboard uses 3-box compound collider")
	_expect(_count_box_shapes(pw.part_bodies[&"cooler"]) == 3, "NH-D15S cooler uses 3-box twin-tower compound collider")
	_expect(_count_box_shapes(pw.part_bodies[&"gpu"]) == 2, "GPU uses 2-box compound collider")
	_expect(_count_box_shapes(pw.part_bodies[&"driver"]) == 2, "Driver uses 2-box handle+shaft compound collider")
	var any_concave := false
	for id: StringName in pw.part_bodies:
		if _has_concave_shape(pw.part_bodies[id]):
			any_concave = true
	_expect(not any_concave, "Zero dynamic RigidBody3D uses ConcavePolygonShape3D")

	# 5. Floor drop stays on floor (y ~ 0.0..0.15) for manual stoop-and-pickup; out-of-room recovers safely
	var floor_drop_tf := Transform3D(Basis.IDENTITY, Vector3(-1.35, 0.55, 0.30))
	_expect(pw.drop_part(&"psu", floor_drop_tf, Vector3.ZERO), "Drop PSU off workbench over workshop floor")
	await _step_physics(90)
	var psu_y: float = pw.part_bodies[&"psu"].global_position.y
	_expect(psu_y >= 0.01 and psu_y < 0.20,
		"PSU dropped off desk rests on workshop floor for manual pickup (y=%.3f)" % psu_y)
	_expect(pw.out_of_bounds_recoveries == 0, "Legitimate floor drop does not trigger out-of-room teleport")

	# Simulate out-of-room tunneling -> auto-recovers safely
	pw.part_bodies[&"cpu"].global_position = Vector3(0.0, -1.5, 0.0)
	await _step_physics(4)
	_expect(pw.out_of_bounds_recoveries >= 1 and pw.part_bodies[&"cpu"].global_position.y > 0.85,
		"Out-of-room tunneled part is automatically recovered onto workbench")

	# 6. F9 reset rebind (R is freed for P1 6DoF object rotation)
	var ev_r := InputEventKey.new()
	ev_r.keycode = KEY_R
	ev_r.physical_keycode = KEY_R
	ev_r.pressed = true
	root.push_input(ev_r, true)
	await _step_physics(2)
	_expect(game.reset_hold_elapsed < 0.0, "Holding R no longer triggers build reset (freed for 6DoF rotation)")

	var ev_f9 := InputEventKey.new()
	ev_f9.keycode = KEY_F9
	ev_f9.physical_keycode = KEY_F9
	ev_f9.pressed = true
	root.push_input(ev_f9, true)
	await _step_physics(2)
	_expect(game.reset_hold_elapsed >= 0.0, "Holding F9 starts build reset confirmation")
	ev_f9.pressed = false
	root.push_input(ev_f9, true)
	await _step_physics(2)
	_expect(game.reset_hold_elapsed < 0.0, "Releasing F9 cancels build reset cleanly")

	# 7. Tidy button visible in free mode, hidden & blocked in Independent Assessment
	_expect(game.tidy_button.visible, "Tidy workbench button is visible in free assembly")
	_expect(pw.tidy_loose_parts(), "Tidy workbench works in free assembly")
	game.assessment_action(&"start")
	game.assessment_action(&"confirm_start")
	_expect(game.is_assessment_active() and not game.tidy_button.visible,
		"Independent Assessment hides the tidy workbench button")
	_expect(not pw.tidy_loose_parts(), "Independent Assessment blocks tidy_loose_parts()")
	# Out-of-room safety still runs in assessment!
	var prev_rec := pw.out_of_bounds_recoveries
	pw.part_bodies[&"ssd"].global_position = Vector3(4.5, 0.5, 0.0)
	await _step_physics(4)
	_expect(pw.out_of_bounds_recoveries > prev_rec,
		"Out-of-room anti-tunneling protection remains active in Independent Assessment")

	print("P0 Jolt physics foundation regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
