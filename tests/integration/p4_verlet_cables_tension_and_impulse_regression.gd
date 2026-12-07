extends SceneTree
## P4 Integration Regression:
## 1) 15 Verlet gravity cables with catenary sag & workbench surface clearance + rigid external plugs
## 2) External cord elastic tension pullback (0.85..1.05 L_max) & over-stretch unplug (>1.05 L_max) cutting live power
## 3) Back-channel cable bulge (>18 mm) bouncing back rear steel side panel until routed into proper grommets
## 4) Graded impulse telemetry (light/moderate/heavy), camera micro-shake, and non-blocking assessment handling deduction

const Main := preload("res://workbench/main.tscn")
const VerletCable := preload("res://workbench/verlet_cable.gd")
const AssemblyScore := preload("res://workbench/assessment/assembly_score.gd")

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
	# 1. Pure VerletCable solver stability, gravity sag, surface clamp & tension math
	var rope := VerletCable.new(&"test_cord", 1.20, 0.004, 10)
	rope.reset_between(Vector3(-0.30, 1.15, 0.0), Vector3(0.30, 1.15, 0.0))
	for _i in 35:
		rope.step(Vector3(-0.30, 1.15, 0.0), Vector3(0.30, 1.15, 0.0), 1.0 / 90.0)
	var mid_pt: Vector3 = rope.points[5]
	_expect(is_finite(mid_pt.y) and mid_pt.y < 1.10 and mid_pt.y >= 0.876,
		"Verlet cable sags naturally under gravity and clamps above workbench surface (mid_y=%.3f)" % mid_pt.y)
	var taut_res := rope.step(Vector3(0.0, 1.0, 0.0), Vector3(1.10, 1.0, 0.0), 1.0 / 90.0) # 1.10 / 1.20 = 0.916
	_expect(float(taut_res.tension_n) > 5.0 and not bool(taut_res.overstretched) and (taut_res.pull_force as Vector3).x < -5.0,
		"Span between 85%% and 105%% of rest length exerts elastic pullback force (%.1f N)" % float(taut_res.tension_n))
	var yank_res := rope.step(Vector3(0.0, 1.0, 0.0), Vector3(1.30, 1.0, 0.0), 1.0 / 90.0) # 1.30 / 1.20 = 1.083
	_expect(bool(yank_res.overstretched), "Span > 105%% of rest length flags overstretched unplug")

	var game := Main.instantiate()
	root.add_child(game)
	await _step_physics(6)

	var pw = game.physics_world
	var cables = game.physical_cables
	var orbit = game.precision_desktop.orbit

	# 2. 15 Verlet cables & 3 rigid external plugs created
	_expect(cables.verlet_cables.size() == 15,
		"All 15 internal & external cables have Verlet solvers (got %d)" % cables.verlet_cables.size())
	_expect(cables.cable_plug_bodies.size() == 3,
		"All 3 external cables have rigid plug bodies")

	# 3. External cable tension pullback & live powered yank-unplug cutting power!
	game.installed[&"psu"] = true
	game.installed[&"board"] = true
	game.installed[&"gpu"] = true
	game.refresh_parts()
	_expect(cables.toggle_ac_cord(), "Plug AC C13 cord into installed PSU")
	_expect(cables.toggle_dp_cable(&"gpu_dp"), "Plug DisplayPort cable into installed GPU")
	await _step_physics(2)

	# Move chassis so AC port is ~1.10 m from AC wall anchor (taut zone: 0.85..1.05 * 1.20 m = 1.02..1.26 m)
	var ac_anchor: Vector3 = cables._external_anchor_pos(&"ac_cord")
	var port_offset: Vector3 = cables.psu_ac_port.global_position - pw.chassis_body.global_position
	pw.chassis_body.global_position = ac_anchor + Vector3(0.55, 0.15, -0.95) - port_offset
	pw.sync_chassis_composite(true)
	var t_res: Dictionary = cables.tick_cable_physics(1.0 / 90.0, pw.chassis_body)
	_expect(&"ac_cord" in t_res.taut and float(t_res.tension_n) > 4.0 and not (&"ac_cord" in t_res.yanked),
		"Stretching AC cord to 1.11 m pulls back on chassis without unplugging (tension=%.1f N)" % float(t_res.tension_n))

	# Power ON, then yank chassis far away (>1.35 m) -> AC cord force-unplugs and immediately cuts power!
	game.powered = true
	game.machine.powered = true
	pw.chassis_body.global_position = ac_anchor + Vector3(1.42, 0.15, 0.0) - port_offset
	pw.sync_chassis_composite(true)
	var y_res: Dictionary = cables.tick_cable_physics(1.0 / 90.0, pw.chassis_body)
	_expect(&"ac_cord" in y_res.yanked, "Dragging chassis past 105%% length force-unplugs AC C13 cord")
	_expect(not game.powered, "Force-unplugging AC cord while running cuts system power immediately")
	_expect(not game.manual_training.procedures.has_placement(52, &"ac_cord", &"psu_ac"),
		"Yanked AC cord is removed from active external connections")
	_expect(not cables.cable_plug_bodies[&"ac_cord"].freeze,
		"Yanked AC plug drops as a live RigidBody3D")

	# Reset before back-panel bulge test
	game.reset_build()
	await _step_physics(4)

	# 4. Back-channel cable bulge blocks rear steel side panel until routed cleanly
	var clear_ok: Dictionary = cables.check_back_panel_clearance()
	_expect(bool(clear_ok.can_close) and float(clear_ok.bulge_mm) <= 18.0,
		"Properly routed modular cables clear the 18 mm back channel (%.1f mm)" % float(clear_ok.bulge_mm))

	# Misroute 2 heavy modular cables into the same wrong grommet -> bulge > 18 mm!
	cables.routed_grommets[&"board"] = &"Grommet_Lower"
	cables.routed_grommets[&"gpu"] = &"Grommet_Lower"
	var clear_bad: Dictionary = cables.check_back_panel_clearance()
	_expect(not bool(clear_bad.can_close) and float(clear_bad.bulge_mm) > 18.0,
		"Crossed/bunched modular cables bulge beyond 18 mm (%.1f mm)" % float(clear_bad.bulge_mm))

	# Verify Independent Assessment bounces back back_panel close while bulging, then allows once tidied!
	game.assessment_action(&"start")
	game.assessment_action(&"confirm_start")
	cables.routed_grommets[&"board"] = &"Grommet_Lower"
	cables.routed_grommets[&"gpu"] = &"Grommet_Lower"
	game.assessment_action(&"back_panel")
	_expect(not game.assessment.back and "鼓包" in game.assessment.feedback,
		"Back-channel bulge bounces back steel side panel with guidance")
	cables.routed_grommets[&"board"] = &"Grommet_ATX24"
	cables.routed_grommets[&"gpu"] = &"Grommet_PSU_GPU"
	game.assessment_action(&"back_panel")
	_expect(game.assessment.back, "Tidying modular cables into proper grommets allows closing back steel panel")

	# 5. Graded impulse telemetry, camera micro-shake & non-blocking assessment handling deduction
	game.machine.handling_incidents.clear()
	orbit._shake_trauma = 0.0
	var imp_light: Dictionary = pw.report_impact_event(&"cpu", pw.part_bodies[&"cpu"], 0.35)
	_expect(imp_light.severity == &"light" and game.machine.handling_incidents.is_empty() and orbit._shake_trauma == 0.0,
		"Light 0.35 m/s touch registers light tier with zero shake and zero incident")

	var imp_mod: Dictionary = pw.report_impact_event(&"gpu", pw.part_bodies[&"gpu"], 0.95)
	_expect(imp_mod.severity == &"moderate" and orbit._shake_trauma > 0.05 and game.machine.handling_deduction() == 0,
		"Moderate 0.95 m/s GPU drop adds subtle micro-shake without score penalty")

	orbit._shake_trauma = 0.0
	var imp_heavy_board: Dictionary = pw.report_impact_event(&"board", pw.part_bodies[&"board"], 2.35)
	var imp_heavy_glass: Dictionary = pw.report_impact_event(&"glass_panel", pw.panel_bodies[&"glass_panel"], 2.10)
	_expect(imp_heavy_board.severity == &"heavy" and imp_heavy_glass.severity == &"heavy" and orbit._shake_trauma >= 0.40,
		"Heavy >1.6 m/s slams trigger heavy tier, impulse calculation, and strong camera shake")
	_expect(game.machine.handling_incidents.size() == 2 and game.machine.handling_deduction() == 4,
		"Heavy board + glass slams record 2 handling incidents and 4-point non-blocking deduction")

	var report_clean_check := AssemblyScore.evaluate(game, true, true)
	_expect(report_clean_check.rows.size() == 7 and int(report_clean_check.handling_deduction) == 4 and report_clean_check.handling_incidents.size() == 2,
		"Assessment scorecard preserves 7 rows and attaches handling incidents & deduction without locking build")

	print("P4 Verlet cables, tension & impulse regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
