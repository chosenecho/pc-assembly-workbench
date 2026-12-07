extends SceneTree
## P2 Integration Regression:
## 1) Refined 14-box internal chassis colliders (PSU shroud, divider, rails, toggleable PCIe cover)
## 2) Dynamic total mass & custom center-of-mass recomputation when loading PSU/GPU/Board/Cooler/Panels
## 3) Real-time posture inference directly from manual RigidBody3D rotation (no quick-flip buttons)
## 4) Continuous per-tick tilt gravity-slip (holds at 12 deg, slips out into live gravity past 55 deg)
## 5) High-shock impact detachment (>18 m/s^2 shakes loose unfastened cooler while fastened board holds)
## 6) Detachable 1.65 kg tempered glass side panel RigidBody3D with low friction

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


func _count_boxes(body: RigidBody3D) -> int:
	var n := 0
	for c in body.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D:
			n += 1
	return n


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await _step_physics(6)

	var pw = game.physics_world
	var cp = pw.chassis_physics
	var tools = game.precision.tools

	# 1. Refined 14-box internal chassis structure + PCIe cover collider toggle
	_expect(_count_boxes(pw.chassis_body) == 14,
		"Chassis has 14 internal+external box colliders (got %d)" % _count_boxes(pw.chassis_body))
	_expect(is_instance_valid(pw.pcie_cover_collider) and not pw.pcie_cover_collider.disabled,
		"PCIe dual-slot cover collider blocks GPU bracket before covers are removed")
	game.set_gpu_covers_removed(true)
	await _step_physics(2)
	_expect(pw.pcie_cover_collider.disabled,
		"Removing PCIe slot covers disables PCIeSlotCoverCollider")

	# 2. Dynamic total mass & custom Center of Mass recomputation
	var empty_mass: float = pw.chassis_body.mass
	var empty_com: Vector3 = pw.chassis_body.center_of_mass
	_expect(absf(empty_mass - 7.70) < 0.05 and empty_com.length() < 0.01,
		"Empty chassis starts at 7.70 kg centered CoM (mass=%.2f, com=%s)" % [empty_mass, str(empty_com)])

	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.installed[&"psu"] = true
	game.installed[&"gpu"] = true
	game.installed[&"cooler"] = true
	for i in game.screw_targets.size():
		var s: BoardScrew = game.screw_instances[i]
		s.state = BoardScrew.State.FASTENED
		game.occupied_screw_holes[i] = s
	for f in tools.mount_fasteners.get(&"psu", []):
		f.depth = f.travel
	for f in tools.mount_fasteners.get(&"cooler", []):
		f.depth = f.travel
	for f in tools.mount_fasteners.get(&"gpu", []):
		f.depth = f.travel
	game.precision.pcie_clip_open = false
	game.refresh_parts()
	await _step_physics(3)

	var loaded_mass: float = pw.chassis_body.mass
	var loaded_com: Vector3 = pw.chassis_body.center_of_mass
	_expect(pw.chassis_body.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM,
		"Chassis uses CENTER_OF_MASS_MODE_CUSTOM")
	_expect(loaded_mass > 13.0 and loaded_mass < 14.5,
		"Loaded open-side chassis total mass reflects mounted hardware (%.2f kg)" % loaded_mass)
	_expect(loaded_com.distance_to(empty_com) > 0.012,
		"Loaded chassis Center of Mass shifts significantly toward heavy PSU/GPU/cooler (com=%s)" % str(loaded_com))

	# Fitting glass & steel delivery panels adds 2.95 kg more
	game.delivery_panels.set_panels(true, true)
	await _step_physics(3)
	_expect(pw.chassis_body.mass > loaded_mass + 2.8,
		"Fitting glass + steel side panels updates total chassis mass (%.2f kg)" % pw.chassis_body.mass)
	game.delivery_panels.set_panels(false, false)
	await _step_physics(2)

	# 3. Real-time orientation posture inference from manual RigidBody3D tilt/flip
	pw.begin_chassis_drag()
	var upright_basis := Basis(Vector3.RIGHT, -PI * 0.5) # +Y -> +Z, +Z -> -Y (feet down!)
	pw.set_chassis_drag_pose(Transform3D(upright_basis, Vector3(0.35, 1.24, 0.0)), true)
	await _step_physics(3)
	_expect(cp.detected_posture == PCMachine.ChassisPosture.UPRIGHT and game.chassis_posture == PCMachine.ChassisPosture.UPRIGHT,
		"Manual 90 deg rotation automatically infers UPRIGHT posture")
	_expect("竖立" in game.posture_badge.text,
		"HUD posture badge updates live to 竖立 from physical orientation")

	var back_basis := Basis(Vector3.RIGHT, PI) # +Y -> -Y (back routing face up!)
	pw.set_chassis_drag_pose(Transform3D(back_basis, Vector3(0.35, 1.24, 0.0)), true)
	await _step_physics(3)
	_expect(cp.detected_posture == PCMachine.ChassisPosture.FLAT_BACK and game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK,
		"Manual 180 deg flip automatically infers FLAT_BACK posture")

	# Return flat before slip tests
	pw.set_chassis_drag_pose(Transform3D(Basis.IDENTITY, Vector3(0.35, 1.18, 0.0)), true)
	await _step_physics(3)

	# 4. Continuous tilt gravity-slip: unfasten GPU -> holds at 12 deg, slips out past 55 deg!
	for f in tools.mount_fasteners.get(&"gpu", []):
		f.depth = 0.0
	game.precision.pcie_clip_open = true
	var slight_tilt := Basis(Vector3.RIGHT, deg_to_rad(12.0))
	pw.set_chassis_drag_pose(Transform3D(slight_tilt, Vector3(0.35, 1.18, 0.0)), true)
	await _step_physics(4)
	_expect(game.installed.has(&"gpu"), "Unfastened GPU stays seated at gentle 12 deg tilt")

	var steep_tilt := Basis(Vector3.RIGHT, deg_to_rad(58.0))
	pw.set_chassis_drag_pose(Transform3D(steep_tilt, Vector3(0.35, 1.24, 0.0)), true)
	await _step_physics(6)
	_expect(not game.installed.has(&"gpu"), "Tilting chassis to 58 deg continuously slips unfastened GPU out")
	_expect(not pw.part_bodies[&"gpu"].freeze, "Slipped GPU falls immediately as live RigidBody3D")
	_expect(game.installed.has(&"board") and game.installed.has(&"psu") and game.installed.has(&"cooler"),
		"Properly fastened board, PSU, and cooler stay rock solid at 58 deg tilt")

	# 5. Shock-impact detachment on flat chassis: unfasten cooler and simulate hard slam (>18 m/s^2)
	pw.set_chassis_drag_pose(Transform3D(Basis.IDENTITY, Vector3(0.35, 1.18, 0.0)), true)
	pw.release_chassis_drag(Vector3.ZERO)
	await _step_physics(6)
	for f in tools.mount_fasteners.get(&"cooler", []):
		f.depth = 0.0
	# Simulate instantaneous downward slam deceleration delta_v = 0.55 m/s in 1/90s => ~49.5 m/s^2 shock!
	var shock_slipped: Array[StringName] = cp.check_continuous_slips(Basis.IDENTITY, 28.0)
	_expect(&"cooler" in shock_slipped and not (&"board" in shock_slipped),
		"Hard shock impact (>18 m/s^2) detaches unfastened cooler while fastened motherboard stays locked")

	# 6. Detachable tempered glass side panel RigidBody3D
	var gp: RigidBody3D = pw.panel_bodies[&"glass_panel"]
	_expect(is_equal_approx(gp.mass, 1.65) and is_equal_approx(gp.physics_material_override.friction, 0.30),
		"Glass side panel is 1.65 kg with 0.30 low-friction tempered glass PhysicsMaterial")
	_expect(pw.drop_side_panel(&"glass_panel", Transform3D(Basis.IDENTITY, Vector3(-0.45, 1.15, 0.0))),
		"Drop glass side panel onto bench")
	await _step_physics(50)
	_expect(gp.global_position.y < 0.96 and gp.global_position.y > 0.85,
		"Dropped glass panel falls under gravity and lands cleanly on workbench (y=%.3f)" % gp.global_position.y)

	print("P2 chassis CoM & continuous slip regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
