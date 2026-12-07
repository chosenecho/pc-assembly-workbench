extends SceneTree
## P3 Integration Regression:
## 1) Hardcore micro-chamfer (<3mm & <5deg), keying-notch hard stop, and 12-18N press-force click-in
## 2) M.2 SSD 15..30 deg angled insertion + 15 deg unloaded spring pop-up + latch flat-lock
## 3) Twin-tower NH-D15S alternating spring-screw cant detection & leveling
## 4) All 9 BoardScrews + M.2 cover + AM5 cap + PCIe covers + cooler kit pieces as RigidBody3D
## 5) Magnetic parts tray damps & holds dropped metallic screws
## 6) Dropped screw inside chassis can be fished out by magnetic screwdriver OR poured out by flipping chassis

const Main := preload("res://workbench/main.tscn")
const SlotConstraints := preload("res://workbench/slot_constraints.gd")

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
	await _step_physics(6)

	var pw = game.physics_world
	var sc: SlotConstraints = pw.slot_constraints
	var desktop = game.precision_desktop

	# 1. Hardcore Micro-Chamfer + Keying Notch + Interference Press Force
	var ram_mount: Transform3D = game.slot_nodes[&"ram_a"].model.global_transform
	# 1a) Reversed 180 deg DDR5 notch -> KEY_BLOCKED
	var rev_tf := Transform3D(ram_mount.basis * Basis(Vector3.UP, PI), ram_mount.origin + Vector3.UP * 0.004)
	var r_rev := sc.evaluate_insertion(&"ram_a", rev_tf, ram_mount, 18.0, {"clips_open": true})
	_expect(r_rev.status == SlotConstraints.EvalStatus.KEY_BLOCKED,
		"Reversed DDR5 RAM is hard-blocked by keying notch")

	# 1b) Misaligned 4.5 mm (>3 mm) -> MISALIGNED_HARD_STOP
	var off_pos_tf := Transform3D(ram_mount.basis, ram_mount.origin + Vector3(0.0045, 0.003, 0.0))
	var r_off := sc.evaluate_insertion(&"ram_a", off_pos_tf, ram_mount, 18.0, {"clips_open": true})
	_expect(r_off.status == SlotConstraints.EvalStatus.MISALIGNED_HARD_STOP,
		"4.5 mm lateral error is hard-stopped with zero wide auto-snap")

	# 1c) Misaligned 8 deg (>5 deg) -> MISALIGNED_HARD_STOP
	var off_ang_tf := Transform3D(ram_mount.basis * Basis(Vector3.RIGHT, deg_to_rad(8.0)), ram_mount.origin + Vector3.UP * 0.002)
	var r_ang := sc.evaluate_insertion(&"ram_a", off_ang_tf, ram_mount, 18.0, {"clips_open": true})
	_expect(r_ang.status == SlotConstraints.EvalStatus.MISALIGNED_HARD_STOP,
		"8 deg tilt error is hard-stopped outside 5 deg micro-chamfer")

	# 1d) Precisely aligned (<3 mm & <5 deg) with insufficient press force (6 N < 14 N) -> GUIDED_RAIL
	var aligned_tf := Transform3D(ram_mount.basis * Basis(Vector3.RIGHT, deg_to_rad(2.0)), ram_mount.origin + Vector3(0.0012, 0.0005, 0.0))
	var r_low_f := sc.evaluate_insertion(&"ram_a", aligned_tf, ram_mount, 6.0, {"clips_open": true})
	_expect(r_low_f.status == SlotConstraints.EvalStatus.GUIDED_RAIL,
		"Aligned RAM under insufficient 6 N force stops at clip resistance without locking")

	# 1e) Precisely aligned with >= 14 N downward press -> SEATED_LOCKED
	var r_seat := sc.evaluate_insertion(&"ram_a", aligned_tf, ram_mount, 15.5, {"clips_open": true})
	_expect(r_seat.status == SlotConstraints.EvalStatus.SEATED_LOCKED,
		"Aligned RAM pressed with 15.5 N overcomes detent and clicks into SEATED_LOCKED")

	# 1f) GPU PCIe cover precondition & CPU ZIF check & Board standoff thread alignment
	var gpu_mount: Transform3D = game.slot_nodes[&"gpu"].model.global_transform
	var r_gpu_blk := sc.evaluate_insertion(&"gpu", gpu_mount, gpu_mount, 18.0, {"pcie_covers_removed": false, "pcie_clip_open": true})
	_expect(r_gpu_blk.status == SlotConstraints.EvalStatus.PRECONDITION_BLOCKED,
		"Unremoved rear PCIe slot covers block GPU seating")
	var r_gpu_ok := sc.evaluate_insertion(&"gpu", gpu_mount, gpu_mount, 18.0, {"pcie_covers_removed": true, "pcie_clip_open": true})
	_expect(r_gpu_ok.status == SlotConstraints.EvalStatus.SEATED_LOCKED,
		"GPU seats cleanly once PCIe covers removed, clip open, and >= 16 N pressed")

	var cpu_mount: Transform3D = game.slot_nodes[&"cpu"].model.global_transform
	var r_cpu_ok := sc.evaluate_insertion(&"cpu", cpu_mount, cpu_mount, 0.0, {"am5_latch_open": true})
	var r_cpu_over := sc.evaluate_insertion(&"cpu", cpu_mount, cpu_mount, 12.0, {"am5_latch_open": true})
	_expect(r_cpu_ok.status == SlotConstraints.EvalStatus.SEATED_LOCKED and r_cpu_over.status == SlotConstraints.EvalStatus.MISALIGNED_HARD_STOP,
		"AM5 CPU accepts zero-insertion-force drop-in and rejects excessive >8 N force")

	var board_mount: Transform3D = game.slot_nodes[&"board"].model.global_transform
	_expect(sc.is_board_hole_aligned(board_mount.translated(Vector3(0.002, 0.0, 0.0)), board_mount),
		"Board within 2 mm aligns with standoff screw threads")
	_expect(not sc.is_board_hole_aligned(board_mount.translated(Vector3(0.0045, 0.0, 0.0)), board_mount),
		"Board offset by 4.5 mm misaligns from standoff holes (screws cannot start)")

	# 2. M.2 SSD angled insertion & 15 deg unloaded spring pop-up
	var ssd_mount: Transform3D = game.slot_nodes[&"ssd"].model.global_transform
	var r_ssd_flat := sc.evaluate_insertion(&"ssd", ssd_mount, ssd_mount, 0.0, {"ssd_engaged": false})
	_expect(r_ssd_flat.status == SlotConstraints.EvalStatus.MISALIGNED_HARD_STOP,
		"M.2 SSD rejects flat 0 deg initial insertion")
	var ssd_22 := Transform3D(ssd_mount.basis * Basis(Vector3.BACK, deg_to_rad(22.0)), ssd_mount.origin)
	var r_ssd_22 := sc.evaluate_insertion(&"ssd", ssd_22, ssd_mount, 0.0, {"ssd_engaged": false})
	_expect(r_ssd_22.status == SlotConstraints.EvalStatus.GUIDED_RAIL,
		"M.2 SSD accepts 22 deg angled insertion into M.2_1 mouth")
	var r_ssd_pop := sc.evaluate_insertion(&"ssd", ssd_mount, ssd_mount, 0.0, {"ssd_engaged": true, "ssd_fastened": false})
	_expect(is_equal_approx(float(r_ssd_pop.spring_angle_deg), 15.0),
		"Unlatched M.2 SSD springs back up to 15 deg when hand force is released")
	var r_ssd_hold := sc.evaluate_insertion(&"ssd", ssd_mount, ssd_mount, 6.0, {"ssd_engaged": true, "ssd_fastened": false})
	_expect(is_equal_approx(float(r_ssd_hold.spring_angle_deg), 0.0),
		"Pressing M.2 tail with >= 5 N holds it flat at 0 deg for latching")

	# 3. Twin-tower NH-D15S alternating spring screw clamp
	var r_cant := sc.evaluate_cooler_alternating_clamp(0.0048, 0.0, 0.006)
	_expect(r_cant.cant_blocked and absf(float(r_cant.cant_deg)) > 4.0,
		"Over-tightening one cooler spring screw cants heatsink and blocks uneven clamping")
	var r_even := sc.evaluate_cooler_alternating_clamp(0.006, 0.006, 0.006)
	_expect(not r_even.cant_blocked and r_even.evenly_seated and is_equal_approx(float(r_even.cant_deg), 0.0),
		"Alternating both cooler spring screws seats copper base evenly at 0 deg")

	# 4. Full RigidBody3D inventory for all 9 screws & small hardware pieces
	_expect(pw.screw_bodies.size() == 9, "All 9 motherboard BoardScrews have RigidBody3D physics bodies")
	for req_small: StringName in [&"m2_cover", &"am5_cap", &"pcie_cover_1", &"pcie_cover_2"]:
		_expect(pw.small_part_bodies.has(req_small) and pw.small_part_bodies[req_small] is RigidBody3D,
			"Small part %s is a real RigidBody3D" % req_small)
	_expect(pw.small_part_bodies.size() >= 10,
		"Cooler mount kit pieces + small hardware are all rigid-bodied (%d total)" % pw.small_part_bodies.size())

	# 5. Magnetic parts tray stabilizes a rolling screw dropped into it
	var tray_c: Vector3 = pw.magnetic_tray_bounds.get_center()
	_expect(pw.drop_board_screw(0, Transform3D(Basis.IDENTITY, tray_c + Vector3(-0.02, 0.008, 0.0)), Vector3(0.45, 0.0, 0.20)),
		"Drop BoardScrew_01 with horizontal velocity into magnetic parts tray")
	await _step_physics(30)
	var s0_body: RigidBody3D = pw.screw_bodies[0]
	_expect(pw.is_inside_magnetic_tray(s0_body.global_position) and s0_body.linear_velocity.length() < 0.06,
		"Magnetic parts tray damps and retains metallic screw cleanly (vel=%.3f)" % s0_body.linear_velocity.length())

	# 6a. Magnetic screwdriver fishes a dropped screw out of the open chassis interior
	var case_pos: Vector3 = pw.chassis_body.global_position
	var dropped_inside := Vector3(case_pos.x, case_pos.y + 0.04, case_pos.z)
	_expect(pw.drop_board_screw(1, Transform3D(Basis.IDENTITY, dropped_inside), Vector3.ZERO),
		"Drop BoardScrew_02 inside open Fractal North chassis cavity")
	await _step_physics(35)
	var s1_body: RigidBody3D = pw.screw_bodies[1]
	_expect(s1_body.global_position.y > 0.87 and s1_body.global_position.y < 1.02,
		"Dropped screw settles inside chassis tray (y=%.3f)" % s1_body.global_position.y)
	_expect(desktop.toggle_driver_hotkey(), "Equip magnetic electric screwdriver")
	await _step_physics(25)
	var tip_pos: Vector3 = game.precision.tools.driver.global_transform * game.precision.tools.DRIVER_TIP_OFFSET
	s1_body.global_position = tip_pos + Vector3(0.004, 0.0, 0.0)
	await _step_physics(3)
	_expect(pw.magnetic_attached_id == &"board_screw_02",
		"Magnetic screwdriver bit fishes BoardScrew_02 right up onto bit tip")
	pw.release_magnetic_fastener(Vector3.ZERO, false)
	desktop.toggle_driver_hotkey()

	# 6b. Pouring a dropped screw out of the open chassis by manually inverting the chassis!
	_expect(pw.drop_board_screw(2, Transform3D(Basis.IDENTITY, case_pos + Vector3(0.0, 0.04, 0.0)), Vector3.ZERO),
		"Drop BoardScrew_03 inside chassis for pour-out test")
	await _step_physics(25)
	var s2_body: RigidBody3D = pw.screw_bodies[2]
	pw.begin_chassis_drag()
	var inv_basis := Basis(Vector3.RIGHT, PI) # Flip open glass side facing straight DOWN!
	pw.set_chassis_drag_pose(Transform3D(inv_basis, Vector3(case_pos.x, 1.32, case_pos.z)), true)
	s2_body.global_position = Vector3(case_pos.x, 1.24, case_pos.z)
	s2_body.sleeping = false
	await _step_physics(55)
	_expect(s2_body.global_position.y < 0.96,
		"Inverting chassis pours loose BoardScrew_03 out under live gravity (y=%.3f)" % s2_body.global_position.y)

	print("P3 micro-chamfer & rigid fasteners regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
