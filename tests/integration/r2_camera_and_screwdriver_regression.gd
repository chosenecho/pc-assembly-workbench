extends SceneTree
## R2 integration regression: Free anti-clipping camera, glove-free Desktop mode,
## Desktop T hotkey electric driver + continuous screw seating, and PCVR dual-hand chest holster.

const Main := preload("res://workbench/main.tscn")
const ChestHolster := preload("res://input/xr/xr_chest_holster.gd")
const PCMachine := preload("res://core/pc_machine.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	var session: Node3D = game.precision
	var desktop: Node3D = game.precision_desktop
	var tools: Node3D = session.tools
	var cam: Camera3D = game.fixed_camera

	# 1. Desktop 3D virtual hands enabled by default for immersion
	_expect(desktop.show_virtual_gloves, "Desktop defaults to 3D virtual hands enabled")
	desktop.sample(1.0 / 60.0)
	session.update_hands(1.0 / 60.0)
	_expect(is_instance_valid(session.shown_hands[0]) and is_instance_valid(session.shown_hands[1]),
		"Desktop initializes both 3D virtual glove rigs")

	# 2. Free anti-clipping camera: macro zoom + anti-clipping against table & chassis
	desktop.orbit.set_free_pose(Vector3(0.28, 0.91, 0.08), 0.0, 0.45, 0.050, true)
	_expect(cam.near <= 0.012, "Macro zoom tightens camera near plane (near=%.4f)" % cam.near)
	_expect(cam.global_position.distance_to(Vector3(0.28, 0.91, 0.08)) <= 0.08,
		"Camera reaches macro close-up for fine headers")

	# Attempt to dive below the workbench table surface (camera directly over the bench)
	desktop.orbit.set_free_pose(Vector3(-0.35, 0.85, 0.0), 0.0, -0.22, 0.25, true)
	_expect(cam.global_position.y >= desktop.orbit.TABLE_MIN_Y - 0.001,
		"Anti-clipping keeps camera above workbench surface (y=%.4f)" % cam.global_position.y)
	_expect(desktop.orbit.last_clipped, "Table anti-clipping reports clipped state")

	# Attempt to place camera straight inside the solid Fractal North PSU bay/shroud wall
	desktop.orbit.set_free_pose(Vector3(0.24, 0.96, 0.15), -PI * 0.5, 0.0, 0.10, true)
	_expect(cam.global_position.y >= desktop.orbit.TABLE_MIN_Y - 0.001,
		"Anti-clipping prevents chassis floor penetration")

	# Posture-aware preset adapts when chassis stands upright
	game.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	desktop.orbit.set_preset(1, true)
	_expect(desktop.orbit.target_position().y > 1.05, "Preset 2 raises focus for UPRIGHT chassis")
	game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)

	# 3. Desktop T hotkey electric driver + continuous screw seating
	var key_t := InputEventKey.new()
	key_t.physical_keycode = KEY_T
	key_t.pressed = true
	_expect(desktop.handle_input(key_t), "Pressing T is handled by desktop interactor")
	_expect(tools.driver_hand == 1, "T hotkey immediately equips electric screwdriver")
	desktop.sample(1.0 / 60.0)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == 1, "Electric screwdriver stays equipped after simulation tick")

	# Install motherboard and test click-to-seat board screw directly while holding driver
	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.refresh_parts()
	var seated_ok: bool = desktop._seat_board_screw_while_holding_driver(0)
	_expect(seated_ok and game.occupied_screw_holes.has(0),
		"Holding electric driver allows direct continuous board screw seating")
	_expect(tools.driver_hand == 1, "Seating a loose screw keeps the electric driver equipped")

	# Press T again to stow instantly
	_expect(desktop.handle_input(key_t), "Second T press is handled")
	_expect(tools.driver_hand == -1, "Second T press stows the electric screwdriver cleanly")

	# 4. PCVR Dual-Hand Chest Holster
	game.reset_build()
	var holster := ChestHolster.new()
	holster.setup()
	game.add_child(holster)
	tools.chest_holster = holster

	# Verify head-yaw-only tracking (pitching head down 60 deg must not swing chest holster away)
	var head_level := Transform3D(Basis.IDENTITY, Vector3(-0.15, 1.52, 0.55))
	holster.update_from_head(head_level)
	var pos_level := holster.global_position
	_expect(absf(pos_level.y - (1.52 - 0.28)) < 0.005, "Chest holster sits 0.28m below HMD")
	_expect(absf(pos_level.z - (0.55 - 0.16)) < 0.005, "Chest holster sits 0.16m forward of HMD")

	var head_looking_down := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60.0)), Vector3(-0.15, 1.52, 0.55))
	holster.update_from_head(head_looking_down)
	_expect(holster.global_position.distance_to(pos_level) < 0.002,
		"Looking down 60 deg keeps chest holster steady on chest")

	# Right hand (1) picks up driver from desk, docks it into chest holster
	var desk_pose: Transform3D = tools.driver.global_transform
	session.set_hand(0, Transform3D.IDENTITY, false, false, false, false)
	session.set_hand(1, desk_pose, false, false, false, true)
	session.update_hands(1.0 / 60.0)
	session.set_hand(1, desk_pose, false, true, false, true)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == 1 and not tools.driver_holstered, "Right hand picks driver from desk")

	# Move right hand to chest holster and release -> docks to chest
	var chest_pose := holster.holster_driver_transform()
	session.set_hand(1, chest_pose, false, true, false, true)
	session.update_hands(1.0 / 60.0)
	session.set_hand(1, chest_pose, false, false, false, true)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == -1 and tools.driver_holstered,
		"Releasing driver at chest docks it into XRChestHolster")
	_expect(tools.driver.global_position.distance_to(holster.global_position) < 0.005,
		"Holstered driver snaps to chest holster")

	# Left hand (0) grabs driver straight off the chest holster!
	var left_pick := Transform3D(chest_pose.basis, holster.global_position + Vector3(-0.04, 0.0, 0.0))
	session.set_hand(0, left_pick, false, false, false, true)
	session.update_hands(1.0 / 60.0)
	session.set_hand(0, left_pick, false, true, false, true)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == 0 and not tools.driver_holstered,
		"Left hand grabs electric screwdriver directly from chest holster")

	# Left hand re-holsters at chest, then right hand grabs it back!
	session.set_hand(0, chest_pose, false, false, false, true)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == -1 and tools.driver_holstered, "Left hand docks driver back onto chest holster")

	var right_pick := Transform3D(chest_pose.basis, holster.global_position + Vector3(0.04, 0.0, 0.0))
	session.set_hand(1, right_pick, false, false, false, true)
	session.update_hands(1.0 / 60.0)
	session.set_hand(1, right_pick, false, true, false, true)
	session.update_hands(1.0 / 60.0)
	_expect(tools.driver_hand == 1 and not tools.driver_holstered,
		"Right hand grabs electric screwdriver back from chest holster")

	print("R2 camera & screwdriver regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
