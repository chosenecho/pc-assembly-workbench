extends "res://tests/integration/precision_full_desktop_regression.gd"
## D1: perform the entire chassis exercise with live Jolt and desktop input.
## Never disable scene physics or assign the chassis pose to complete the exercise.

const PCMachine := preload("res://core/pc_machine.gd")
const PRACTICE_BUTTON := "ChassisPracticeButton"

var _practice: RefCounted
var _world: Node3D
var _chassis: RigidBody3D
var _anchor: Vector3


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.training_ready and game.precision_xr == null and game.is_physics_processing(), "The desktop bench loads with real physics enabled")
	if failures:
		finish()
		return
	session = game.precision
	desktop = game.precision_desktop
	_practice = game.chassis_practice
	_world = game.physics_world
	_chassis = _world.chassis_body
	await _physics_frames(8)

	# The bare case can be practiced on even with preassembly on the mat.
	pick_and_install_part(&"ram_b")
	verify(game.dimm_recognized(&"ram_b") and not game.installed.has(&"board"), "The test has a real DIMM fitted to the board on the mat, not in the case")
	var prior_assembly: Dictionary = game.installed.duplicate()
	var before: Transform3D = _chassis.global_transform
	var recoveries: int = _world.out_of_bounds_recoveries
	_mode_gates()

	await _toggle_from_manual()
	verify(_practice.active and not game.manual_panel.opened(), "F5 launches chassis practice without blocking bench input")
	verify(not _practice.completed and not _practice.saw_pickup and not _practice.saw_flip and not _world.chassis_grabbed, "Entering with a stationary case gives no credit")
	verify(game.installed == prior_assembly and _chassis.global_position.distance_to(before.origin) < 0.01, "Entry preserves both the preassembled part and the physical case")
	verify(not game.dimm_practice.start() and not game.screwdriver_practice.start(), "An active chassis practice blocks both other micro-practices")
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	var focus: Vector3 = desktop.orbit.target_position()
	verify(focus.is_equal_approx(_chassis.global_position), "H locates the actual chassis while it is on the bench")
	await _toggle_from_manual()
	verify(not _practice.active and not _practice.completed and game.installed == prior_assembly, "F5 cancels without resetting assembly")
	await _toggle_from_manual()
	verify(_practice.active, "A new attempt can be started through the same button")
	if failures:
		finish()
		return

	desktop.orbit.set_preset(0, true)
	_grab_case()
	await _physics_frames(16)
	verify(_practice.saw_pickup and not _practice.saw_flip and not _practice.completed, "A genuine C lift gives pickup credit, not flip credit")
	send_key(KEY_X)
	verify(not _world.chassis_grabbed, "X releases the rigid body")
	var wrong_side_landed := await _wait_for_bench_contact()
	await _physics_frames(40)
	verify(wrong_side_landed and _chassis.global_basis.y.y > 0.99, "The first release actually lands on the original side")
	verify(_practice.active and not _practice.completed, "A real landing on the wrong side is not a pass")

	_grab_case()
	_scroll_lift(MOUSE_BUTTON_WHEEL_UP, 4)
	await _physics_frames(25)
	send_key_edge(KEY_R, true)
	verify(desktop.rotate_mode_active, "R enters real desktop chassis rotation")
	_point_to_lift_height(Vector2(0.0, 292.0), true)
	send_key_edge(KEY_R, false)
	var requested: Transform3D = _world.get_chassis_drag_target()
	verify(requested.basis.y.y < -0.99 and _chassis.global_basis.y.y > 0.95 and not _practice.completed, "A requested 180-degree turn does not teleport or complete the actual chassis")

	for _frame in 160:
		await physics_frame
		if _chassis.global_basis.y.y < -0.995 and _chassis.angular_velocity.length() < 0.05:
			break
	verify(_world.chassis_grabbed and _chassis.global_basis.y.y < -0.99 and game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK, "Live physics turns the held body and synchronizes the case posture")
	verify(_practice.saw_flip and not _practice.completed, "The correct physical orientation is recognized but must still be put down")

	_scroll_lift(MOUSE_BUTTON_WHEEL_DOWN, 6)
	await _physics_frames(45)
	var release_y: float = _chassis.global_position.y
	send_key(KEY_X)
	await _physics_frames(2)
	verify(not _world.chassis_grabbed and not _bench_contact() and not _practice.completed, "The case is unheld but still falling, which is not a pass")
	var first_contact := await _wait_for_bench_contact()
	verify(first_contact and not _practice.completed, "First contact is physically on the workbench and is not an instant pass")
	for _frame in 100:
		await physics_frame
		if _practice.completed:
			break
	verify(_practice.completed and not _practice.active and _practice.saw_flip, "Only a settled opposite-side landing finishes practice")
	verify(_bench_contact() and not _chassis.freeze and _chassis.global_position.y < release_y - 0.05, "The chassis fell under gravity and is supported by the real bench")
	verify(_chassis.global_basis.y.y < -0.99 and _chassis.linear_velocity.length() < 0.04 and _chassis.angular_velocity.length() < 0.10, "The real chassis is flat and still at completion")
	verify(game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK and game.machine.posture == PCMachine.ChassisPosture.FLAT_BACK, "Live posture and PCMachine agree with the final rigid body")
	verify(game.installed == prior_assembly and game.dimm_recognized(&"ram_b") and _world.out_of_bounds_recoveries == recoveries, "The intact assembly and recovery counter show no reset or out-of-room recovery")
	verify(not _practice.start(), "A completed case on its reverse face is not silently repositioned to start over")
	await _check_quick_flip_has_no_credit()
	finish()


func _mode_gates() -> void:
	for key: Key in [KEY_F6, KEY_F7]:
		verify(_practice.start(), "A free desktop bench can start before changing mode")
		send_key(key)
		var panel: CanvasLayer = game.service_panel if key == KEY_F6 else game.assessment_panel
		verify(panel.opened() and not _practice.active, "Service or assessment exits the active practice")
		send_key(KEY_F5)
		verify(not game.manual_panel.opened() and not _practice.start(), "F5 cannot enter practice over another mode's dialog")
		send_key(KEY_ESCAPE)
	game.manual_training.start_training()
	verify(game.manual_training.active and not _practice.start(), "Guided assembly cannot overlap chassis practice")
	game.manual_training.pause_training()
	verify(game.dimm_practice.start() and not _practice.start(), "An active DIMM practice blocks the chassis practice")
	game.dimm_practice.cancel()
	game.refresh_work_order()
	verify(game.screwdriver_practice.start() and not _practice.start(), "An active ED-02 practice blocks chassis practice")
	game.screwdriver_practice.cancel()
	game.refresh_work_order()


func _check_quick_flip_has_no_credit() -> void:
	# Set up a separate negative attempt using the existing scripted posture API.
	# The successful attempt above does not use it at any point.
	var back_to_start: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)
	await _physics_frames(80)
	var start_issue: String = _practice.start_issue()
	verify(back_to_start.ok and _bench_contact() and _practice.start(), "A physically landed board-side case is ready for a fresh negative attempt (%s)" % start_issue)
	var result: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	verify(result.ok and not _practice.active and not _practice.completed, "A scripted flip cancels an active attempt instead of granting credit")
	await _physics_frames(80)
	verify(_chassis.global_basis.y.y < -0.99 and not _practice.saw_pickup and not _practice.saw_flip and not _practice.completed, "Even an inverted case produced by the shortcut is not a pass")


func _toggle_from_manual() -> void:
	send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child(PRACTICE_BUTTON, true, false)
	verify(game.manual_panel.opened() and button != null and button.is_visible_in_tree() and not button.disabled, "The chassis practice button is reachable from F5")
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _grab_case() -> void:
	_anchor = _chassis.global_position
	send_key(KEY_C)
	verify(_world.chassis_grabbed and _world.grabber.is_grabbed(&"chassis") and not _chassis.freeze, "C takes a real live PD grip on the case")
	_point_to_lift_height()


func _point_to_lift_height(relative := Vector2.ZERO, shift := false) -> void:
	var world_point := Vector3(_anchor.x, desktop._chassis_lift_y, _anchor.z)
	var motion := InputEventMouseMotion.new()
	motion.position = game.fixed_camera.unproject_position(world_point)
	motion.global_position = motion.position
	motion.relative = relative
	motion.shift_pressed = shift
	root.push_input(motion, true)


func _scroll_lift(button: MouseButton, steps: int) -> void:
	for _step in steps:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = button
		wheel.pressed = true
		wheel.ctrl_pressed = true
		wheel.position = game.fixed_camera.unproject_position(_chassis.global_position)
		wheel.global_position = wheel.position
		root.push_input(wheel, true)
	_point_to_lift_height()


func _bench_contact() -> bool:
	return _chassis.get_colliding_bodies().any(func(body: Node3D) -> bool: return body.name == &"WorkbenchSurfaceStatic")


func _wait_for_bench_contact() -> bool:
	for _frame in 70:
		if _bench_contact():
			return true
		await physics_frame
	return false


func _physics_frames(count: int) -> void:
	for _frame in count:
		await physics_frame
