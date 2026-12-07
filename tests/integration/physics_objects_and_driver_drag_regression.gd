extends SceneTree
## Integration regression for real-play feedback fixes:
## 1) Dragging the electric screwdriver cleanly over the chassis rim and into the interior cavity
## 2) Desktop 3D virtual hands enabled & visibly gripping the screwdriver / hovering on bench
## 3) Unified RigidBody3D chassis composite (installed motherboard/parts/screws move rigidly with case)
## 4) Real Godot RigidBody3D gravity & tabletop collision for motherboard, parts, tools, and chassis

const Main := preload("res://workbench/main.tscn")
const PCMachine := preload("res://core/pc_machine.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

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


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	# Keep real Godot physics active so RigidBody3D gravity & collisions genuinely run!
	await _step_physics(4)

	var desktop: Node3D = game.precision_desktop
	var session: Node3D = game.precision
	var tools: Node3D = session.tools
	var pw = game.physics_world
	var cam: Camera3D = game.fixed_camera

	# 1. Desktop virtual hands visible by default
	_expect(desktop.show_virtual_gloves, "Desktop virtual hands are enabled by default")
	_expect(session.shown_hands[1]._model.visible, "Desktop idle 3D right virtual hand is visible in live mode")

	# 2. Screwdriver drags freely from mat over chassis rim and down INSIDE the open chassis cavity!
	_expect(desktop.toggle_driver_hotkey() and tools.driver_hand == 1, "T hotkey equips electric screwdriver")
	await _step_physics(2)
	_expect(session.shown_hands[1]._model.visible, "3D virtual right hand visibly grips the held electric screwdriver")

	# Move cursor over the center of the chassis interior (motherboard area)
	desktop.orbit.set_preset(0, true)
	await _step_physics(2)
	var case_interior_target := Vector3(0.30, 0.94, -0.04)
	desktop._pointer = cam.unproject_position(case_interior_target)
	var max_tip_y := 0.0
	for _f in 50:
		desktop._pointer = cam.unproject_position(case_interior_target)
		await _step_physics(1)
		var tip_y: float = (tools.driver.global_transform * tools.DRIVER_TIP_OFFSET).y
		max_tip_y = maxf(max_tip_y, tip_y)
	var final_tip: Vector3 = tools.driver.global_transform * tools.DRIVER_TIP_OFFSET
	_expect(max_tip_y > 1.11, "Screwdriver automatically lifts over chassis rim (max tip y=%.3f)" % max_tip_y)
	_expect(final_tip.x > 0.19 and final_tip.x < 0.45 and final_tip.y < 1.08,
		"Screwdriver smoothly enters inside chassis cavity (final tip=%s)" % str(final_tip))

	# Drop screwdriver with real gravity -> falls onto desk/chassis instead of staying frozen in mid-air
	var drop_start_y: float = tools.driver.global_position.y
	desktop._queue_release_all()
	_expect(tools.driver_hand == -1, "Right-click releases screwdriver")
	await _step_physics(45)
	var drv_body: RigidBody3D = pw.part_bodies[&"driver"]
	_expect(drv_body.global_position.y < drop_start_y - 0.04 and drv_body.global_position.y > 0.85,
		"Released screwdriver falls under real gravity and lands on surface (start=%.3f -> end=%.3f)" % [drop_start_y, drv_body.global_position.y])

	# 3. Motherboard & all hardware parts are real RigidBody3D objects that obey gravity
	_expect(pw.chassis_body is RigidBody3D and pw.chassis_body.mass >= 7.0, "Chassis is a heavy RigidBody3D object")
	for id: StringName in [&"board", &"cpu", &"ram_a", &"gpu", &"psu", &"cooler"]:
		_expect(pw.part_bodies.has(id) and pw.part_bodies[id] is RigidBody3D and pw.part_bodies[id].gravity_scale == 1.0,
			"Part %s has a gravity-enabled RigidBody3D" % id)

	# Drop motherboard from 26 cm above the ESD mat -> falls under gravity and rests on mat!
	var board_start := Transform3D(Basis.IDENTITY, Vector3(-0.48, 1.14, 0.02))
	_expect(pw.drop_part(&"board", board_start, Vector3.ZERO), "Drop motherboard in mid-air above ESD mat")
	await _step_physics(55)
	var board_landed_y: float = game.source_nodes[&"board"].target.global_position.y
	_expect(board_landed_y < 0.94 and board_landed_y >= 0.86,
		"Dropped motherboard falls under gravity and rests solidly on ESD mat (y=%.4f)" % board_landed_y)

	# Tidy loose parts returns dropped motherboard and driver cleanly to mat
	pw.tidy_loose_parts()
	await _step_physics(4)
	_expect(game.source_nodes[&"board"].target.global_position.distance_to(pw.part_home_tfs[&"board"].origin) < 0.015,
		"Tidy workbench restores dropped loose parts cleanly")

	# 4. Unified Chassis Composite: installed motherboard & GPU move rigidly with chassis in UPRIGHT & gravity drop!
	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.installed[&"gpu"] = true
	for i in game.screw_targets.size():
		var s: BoardScrew = game.screw_instances[i]
		s.state = BoardScrew.State.FASTENED
		game.occupied_screw_holes[i] = s
	for f in tools.mount_fasteners.get(&"gpu", []):
		f.depth = f.travel
	game.refresh_parts()
	await _step_physics(2)

	var board_flat_y: float = game.slot_nodes[&"board"].model.global_position.y
	var r_up: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	_expect(r_up.ok and r_up.slipped_parts.is_empty(), "Fastened chassis flips to UPRIGHT cleanly")
	await _step_physics(55)
	var board_upright_y: float = game.slot_nodes[&"board"].model.global_position.y
	_expect(board_upright_y > board_flat_y + 0.14,
		"Installed motherboard rotates and lifts rigidly WITH upright chassis (flat=%.3f -> upright=%.3f)" % [board_flat_y, board_upright_y])

	# Grab the entire 7.7 kg chassis with C, lift it 16 cm higher, release -> whole chassis + board fall together under gravity!
	_expect(desktop.toggle_chassis_grab_hotkey() and pw.chassis_grabbed, "C hotkey lifts the entire chassis object")
	var lifted_chassis_y: float = pw.chassis_body.global_position.y
	var lifted_board_y: float = game.slot_nodes[&"board"].model.global_position.y
	_expect(lifted_board_y > board_upright_y + 0.08, "Installed motherboard lifts with grabbed chassis")
	pw.release_chassis_drag(Vector3.ZERO)
	await _step_physics(50)
	_expect(pw.chassis_body.global_position.y < lifted_chassis_y - 0.08 and pw.chassis_body.global_position.y > 0.90,
		"Released 7.7 kg chassis falls under real gravity and settles on workbench (lifted=%.3f -> landed=%.3f)" % [lifted_chassis_y, pw.chassis_body.global_position.y])
	_expect(game.slot_nodes[&"board"].model.global_position.y < lifted_board_y - 0.08,
		"Installed motherboard falls rigidly together with the chassis")

	# 5. Unfastened GPU physically falls out under gravity when chassis flips
	for f in tools.mount_fasteners.get(&"gpu", []):
		f.depth = 0.0
	game.refresh_parts()
	var r_back: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_back.ok and &"gpu" in r_back.slipped_parts and not game.installed.has(&"gpu"),
		"Unfastened GPU detaches on chassis flip")
	await _step_physics(55)
	var gpu_body: RigidBody3D = pw.part_bodies[&"gpu"]
	_expect(not gpu_body.freeze and gpu_body.global_position.y > 0.85 and gpu_body.global_position.y < 1.10,
		"Slipped GPU drops onto workbench under real gravity (y=%.3f)" % gpu_body.global_position.y)

	print("Physics objects & driver drag regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
