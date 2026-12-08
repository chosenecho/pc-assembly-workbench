extends SceneTree
## P1 Integration Regression:
## 1) Velocity-driven PD physics grabber with mass inertia differentiation (CPU vs PSU vs Chassis)
## 2) Live PD collision shoving (carried PSU genuinely pushes aside loose fan on ESD mat)
## 3) Anti-snag obstruction telemetry (never teleports through solid desk/wall)
## 4) 6DoF hybrid controls: wheel height & press force, R+mouse 3-axis rotation (Shift 15 deg), Alt 0.25x micro
## 5) Pure manual chassis carry: quick-flip buttons removed, Ctrl+LMB grabs chassis live via PD + R-flips
## 6) Magnetic screwdriver bit latches onto nearby loose fastener and carries it

const Main := preload("res://workbench/main.tscn")
const PhysicsGrabber := preload("res://workbench/physics_grabber.gd")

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
	# 1. Weight profile calibration checks
	var prof_cpu := PhysicsGrabber.weight_profile(0.045)
	var prof_psu := PhysicsGrabber.weight_profile(2.10)
	var prof_case := PhysicsGrabber.weight_profile(7.70)
	var prof_loaded := PhysicsGrabber.weight_profile(13.50)
	_expect(prof_cpu.v_max > prof_psu.v_max and prof_psu.v_max > prof_case.v_max and prof_case.v_max > prof_loaded.v_max,
		"Heavier objects have strictly slower peak PD tracking velocity")
	_expect(prof_cpu.w_max > prof_psu.w_max and prof_psu.w_max > prof_case.w_max,
		"Heavier objects have strictly slower peak angular PD velocity")

	var game := Main.instantiate()
	root.add_child(game)
	await _step_physics(6)

	var pw = game.physics_world
	var desktop = game.precision_desktop
	var cam: Camera3D = game.fixed_camera

	# 2. Live PD collision shoving: carry 2.1 kg PSU directly into loose fan on ESD mat!
	var fan_body: RigidBody3D = pw.part_bodies[&"fan"]
	var psu_body: RigidBody3D = pw.part_bodies[&"psu"]
	fan_body.global_transform = Transform3D(Basis.IDENTITY, Vector3(-0.45, 0.905, 0.0))
	fan_body.linear_velocity = Vector3.ZERO
	fan_body.angular_velocity = Vector3.ZERO
	fan_body.freeze = false
	fan_body.sleeping = false
	var fan_start := fan_body.global_position

	var psu_start_tf := Transform3D(Basis.IDENTITY, Vector3(-0.72, 0.925, 0.0))
	psu_body.global_transform = psu_start_tf
	psu_body.reset_physics_interpolation()
	_expect(pw.begin_pd_grab(&"psu", psu_start_tf), "Begin live PD grab on 2.1 kg PSU")
	_expect(not psu_body.freeze and pw.grabber.is_grabbed(&"psu"), "PD-grabbed PSU remains live unfrozen RigidBody3D")
	# Sweep PSU across the desk through the fan's position
	for i in 35:
		var t := float(i + 1) / 35.0
		var tgt := Transform3D(Basis.IDENTITY, Vector3(lerpf(-0.72, -0.32, t), 0.925, 0.0))
		pw.set_pd_grab_target(&"psu", tgt)
		await _step_physics(1)
	var fan_disp := fan_body.global_position.distance_to(fan_start)
	_expect(fan_disp > 0.06, "Live PD-grabbed PSU genuinely shoves loose fan aside on ESD mat (disp=%.3fm)" % fan_disp)

	# 3. Anti-snag / obstruction telemetry when target is pushed deep below solid desk slab
	pw.set_pd_grab_target(&"psu", Transform3D(Basis.IDENTITY, Vector3(-0.32, 0.55, 0.0)), 14.0)
	await _step_physics(18)
	var st = pw.grabber.get_state(&"psu")
	_expect(st != null and st.obstructed and st.anti_snag and psu_body.global_position.y > 0.85,
		"Solid workbench blocks PD-grabbed PSU and reports obstruction/anti-snag (y=%.3f, sep=%.3f)" % [psu_body.global_position.y, st.separation if st else -1.0])
	_expect(st != null and st.downward_force_n > 20.0,
		"Pressing PD-grabbed part against surface accumulates downward seating force (%.1f N)" % (st.downward_force_n if st else 0.0))
	pw.release_pd_grab(&"psu")
	pw.tidy_loose_parts()
	await _step_physics(6)

	# 4. Pure manual chassis carry: no quick-flip buttons + Ctrl+LMB grabs chassis via live PD
	_expect(game.posture_buttons.is_empty(), "Top quick-flip posture buttons are completely removed in P1")
	_expect(is_instance_valid(game.posture_badge), "Read-only chassis posture badge is displayed")

	var chassis_center: Vector3 = pw.chassis_body.global_position
	desktop.orbit.set_preset(0, true)
	await _step_physics(2)
	var screen_case := cam.unproject_position(chassis_center)
	var ctrl_click := InputEventMouseButton.new()
	ctrl_click.button_index = MOUSE_BUTTON_LEFT
	ctrl_click.pressed = true
	ctrl_click.ctrl_pressed = true
	ctrl_click.position = screen_case
	ctrl_click.global_position = screen_case
	desktop.handle_input(ctrl_click)
	ctrl_click.pressed = false
	desktop.handle_input(ctrl_click)
	_expect(pw.chassis_grabbed and not pw.chassis_body.freeze and pw.grabber.is_grabbed(&"chassis"),
		"Ctrl+Left-Click grabs Fractal North chassis directly into live PD control")

	# 5. Standard 3D viewport mouse ergonomics + 6DoF controls while holding chassis:
	# 5a) Bare mouse wheel ALWAYS zooms camera (never hijacked while holding objects!)
	var cam_dist_before: float = desktop.orbit._goal_distance
	var lift_before: float = desktop._chassis_lift_y
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	wheel_up.position = screen_case
	desktop.handle_input(wheel_up)
	_expect(desktop.orbit._goal_distance < cam_dist_before - 0.05 and is_equal_approx(desktop._chassis_lift_y, lift_before),
		"Bare mouse wheel ALWAYS zooms camera even while holding chassis (dist %.3f -> %.3f)" % [cam_dist_before, desktop.orbit._goal_distance])

	# 5b) Short right-click NEVER accidentally drops the held chassis (RMB is pure camera orbit)
	var rmb_tap := InputEventMouseButton.new()
	rmb_tap.button_index = MOUSE_BUTTON_RIGHT
	rmb_tap.pressed = true
	rmb_tap.position = screen_case
	desktop.handle_input(rmb_tap)
	rmb_tap.pressed = false
	desktop.handle_input(rmb_tap)
	_expect(pw.chassis_grabbed, "Short right-click does not accidentally drop held chassis")

	# 5c) Ctrl+Wheel raises chassis height without zooming camera; Ctrl+Alt+Wheel scales to 0.25x micro
	var cam_dist_after_zoom: float = desktop.orbit._goal_distance
	var ctrl_wheel := InputEventMouseButton.new()
	ctrl_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	ctrl_wheel.pressed = true
	ctrl_wheel.ctrl_pressed = true
	ctrl_wheel.position = screen_case
	desktop.handle_input(ctrl_wheel)
	_expect(desktop._chassis_lift_y > lift_before + 0.015 and is_equal_approx(desktop.orbit._goal_distance, cam_dist_after_zoom),
		"Ctrl+Wheel adjusts grabbed chassis height without zooming camera")

	var lift_mid: float = desktop._chassis_lift_y
	var ctrl_alt_wheel := InputEventMouseButton.new()
	ctrl_alt_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	ctrl_alt_wheel.pressed = true
	ctrl_alt_wheel.ctrl_pressed = true
	ctrl_alt_wheel.alt_pressed = true
	ctrl_alt_wheel.position = screen_case
	desktop.handle_input(ctrl_alt_wheel)
	var delta_normal := lift_mid - lift_before
	var delta_micro: float = desktop._chassis_lift_y - lift_mid
	_expect(absf(delta_micro - delta_normal * 0.25) < 0.001,
		"Ctrl+Alt+Wheel scales 6DoF height step to exact 0.25x micro precision")

	# 5d) R + Mouse Motion (+ Shift 15 deg snap) freely tilts/flips the grabbed chassis in 3 axes!
	var basis_before: Basis = pw.get_chassis_drag_target().basis
	var r_down := InputEventKey.new()
	r_down.keycode = KEY_R
	r_down.physical_keycode = KEY_R
	r_down.pressed = true
	desktop.handle_input(r_down)
	_expect(desktop.rotate_mode_active, "Holding R enters 3-axis rotation mode while carrying object")
	var rot_motion := InputEventMouseMotion.new()
	rot_motion.relative = Vector2(30.0, 26.0)
	rot_motion.shift_pressed = true
	rot_motion.position = screen_case
	desktop.handle_input(rot_motion)
	var basis_after: Basis = pw.get_chassis_drag_target().basis
	var rot_angle_deg := rad_to_deg(basis_before.get_rotation_quaternion().angle_to(basis_after.get_rotation_quaternion()))
	_expect(rot_angle_deg >= 14.5, "R+Mouse+Shift snaps chassis 3-axis rotation cleanly (%.1f deg)" % rot_angle_deg)
	r_down.pressed = false
	desktop.handle_input(r_down)
	_expect(not desktop.rotate_mode_active, "Releasing R exits 3-axis rotation mode")

	# Step live physics so PD controller physically rotates the 7.7 kg chassis body
	await _step_physics(25)
	var body_angle_deg := rad_to_deg(Basis.IDENTITY.get_rotation_quaternion().angle_to(pw.chassis_body.global_basis.get_rotation_quaternion()))
	_expect(body_angle_deg > 10.0, "PD controller physically rotates 7.7 kg chassis toward target (%.1f deg)" % body_angle_deg)

	# Release chassis back onto bench cleanly via dedicated X key
	var x_key := InputEventKey.new()
	x_key.keycode = KEY_X
	x_key.physical_keycode = KEY_X
	x_key.pressed = true
	desktop.handle_input(x_key)
	_expect(not pw.chassis_grabbed, "Pressing X releases grabbed chassis back under gravity")
	await _step_physics(15)
	pw.reset_all()
	await _step_physics(6)

	# 6. Magnetic screwdriver bit latches onto nearby loose standoff and releases cleanly,
	#    and bare mouse wheel STILL zooms camera while holding screwdriver!
	_expect(desktop.toggle_driver_hotkey(), "Equip electric screwdriver")
	var dist_with_driver: float = desktop.orbit._goal_distance
	desktop.handle_input(wheel_up)
	_expect(desktop.orbit._goal_distance < dist_with_driver - 0.02,
		"Bare mouse wheel zooms camera smoothly even while holding electric screwdriver")
	await _step_physics(25)
	var st_body: RigidBody3D = pw.part_bodies[&"standoff"]
	var driver_tip: Vector3 = game.precision.tools.driver.global_transform * game.precision.tools.DRIVER_TIP_OFFSET
	st_body.global_position = driver_tip + Vector3(0.003, 0.0, 0.0)
	st_body.linear_velocity = Vector3.ZERO
	st_body.freeze = false
	st_body.sleeping = false
	await _step_physics(3)
	_expect(pw.magnetic_attached_id == &"standoff", "Magnetic screwdriver bit automatically latches nearby loose fastener")
	pw.release_magnetic_fastener(Vector3.ZERO, true)
	_expect(pw.magnetic_attached_id == &"", "Magnetic fastener releases back into gravity cleanly")

	print("P1 PD grab & 6DoF chassis regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
