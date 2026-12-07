extends SceneTree
## R5 integration regression: Unified ModeController convergence (Free / Guided / Assessment / Service)
## over the single shared PCMachine + 3D Workbench, plus full R1-R4 end-to-end 100/100 delivery verification.

const Main := preload("res://workbench/main.tscn")
const PCMachine := preload("res://core/pc_machine.gd")
const ModeController := preload("res://workbench/mode_controller.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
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


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	var mc = game.mode_controller
	var phys = game.physical_cables

	# 1. Mode switching across all 4 modes over single shared workbench
	_expect(mc.active_mode() == ModeController.Mode.FREE and mc.mode_label() == "自由装配",
		"Workbench boots cleanly in FREE assembly mode")
	_expect(is_instance_valid(game.mode_badge) and "自由装配" in game.mode_badge.text,
		"HUD mode badge shows FREE mode")

	game.manual_training.start_training()
	_expect(mc.active_mode() == ModeController.Mode.GUIDED and "手册引导" in game.mode_badge.text,
		"Starting manual training switches ModeController & HUD badge to GUIDED")
	mc.switch_to_free()
	_expect(mc.active_mode() == ModeController.Mode.FREE, "switch_to_free returns from GUIDED cleanly")

	game.assessment.open()
	game.assessment.choose(&"start")
	game.assessment.choose(&"confirm_start")
	_expect(mc.active_mode() == ModeController.Mode.ASSESSMENT and game.is_assessment_active(),
		"Starting assessment switches ModeController to ASSESSMENT")

	# 2. Complete full physical R1+R2+R3+R4 build inside Assessment mode using real 3D systems
	# Stand-off + Board + 9 fastened screws
	for id: StringName in [&"standoff", &"board", &"cpu", &"ram_a", &"ram_b", &"ssd", &"cooler", &"gpu", &"psu", &"fan"]:
		game.installed[id] = true
	for i in game.screw_targets.size():
		var s: BoardScrew = game.screw_instances[i]
		s.state = BoardScrew.State.FASTENED
		game.occupied_screw_holes[i] = s

	# AM5 cooler mount kit + M.2 SSD latch + peeled M.2 cover + 5-dot paste + peeled cooler base guard + NF-A15 fan
	var kit: Node3D = game.precision.controls.cooler_mount
	for p in kit._stock_screws + kit._stock_rails:
		p.state = CoolerMount.State.TRAY
		p.slot = p.index
	for p in kit._spacers + kit._bridges + kit._kit_screws:
		p.state = CoolerMount.State.FIXED if p.kind == CoolerMount.Kind.KIT_SCREW else CoolerMount.State.ON_BOARD
		kit._seat_piece(p, p.index)
	kit._sync_visuals()

	game.ssd_fastened = true
	var m2: Node3D = game.precision.controls.m2_cover
	m2._location = M2Cover.Location.REFITTED
	m2.liner_peeled = true
	for sc in m2.screws:
		sc.depth = sc.travel
	game.precision.controls.shield_replaced = true

	for i in game.precision.controls.PASTE_SITES.size():
		game.precision.controls.filled_sites[i] = true
	game.precision.controls.paste_applied = true

	_expect(game.peel_cooler_base_guard(), "Peel NH-D15S copper base guard")
	_expect(game.set_gpu_covers_removed(true), "Remove rear GPU slot covers")
	for part_key: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		for f in game.precision.tools.mount_fasteners.get(part_key, []):
			f.depth = f.travel
	_expect(game.set_cooler_fan_removed(false), "Clip independent NF-A15 fan onto bare NH-D15S tower")

	# Connect all 6 internal cables (with PSU modular ends seated)
	for cid: StringName in game.CONNECTIONS:
		game.connected[cid] = true
	game.refresh_parts()

	# Route back-side cables in FLAT_BACK posture, then stand UPRIGHT for delivery!
	var r_back: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_back.ok and r_back.slipped_parts.is_empty(), "Fastened full build flips to FLAT_BACK with zero slipped parts")
	_expect(phys.route_cable_grommet(&"gpu", &"Grommet_PSU_GPU"), "Route GPU 12VHPWR through Grommet_PSU_GPU")

	# Direct 3D front-panel + front-fan cables
	for cid: StringName in [&"power_sw", &"hd_audio", &"usb_a_lead", &"usb_c_lead", &"fan_front_top", &"fan_front_bottom"]:
		_expect(phys.toggle_front_io_cable(cid), "Direct 3D plug %s" % cid)

	# Stand UPRIGHT, close glass + steel delivery panels, plug 3D rear external cords, flip PSU rocker I, power ON!
	var r_up: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	_expect(r_up.ok and r_up.slipped_parts.is_empty(), "Stand chassis UPRIGHT for final delivery with zero slipped parts")
	game.assessment.choose(&"delivery")
	game.assessment.choose(&"cover")
	_expect(game.delivery_panels.glass_panel.visible and game.delivery_panels.cable_panel.visible,
		"Both high-res tempered glass & steel panels mounted on upright chassis")

	_expect(phys.toggle_ac_cord(), "3D AC C13 cord plugged on upright chassis")
	_expect(phys.toggle_dp_cable(&"gpu_dp"), "3D DisplayPort cable plugged on GPU rear")
	_expect(phys.toggle_keyboard_cable(), "3D USB keyboard cable plugged on board rear")
	_expect(phys.toggle_psu_rocker(), "3D PSU rocker flipped to I")

	game.power_on()
	var diag: Dictionary = mc.diagnostics_snapshot()
	_expect(diag.post_passed and diag.machine_post_passed, "Unified Workbench & PCMachine both pass POST")
	_expect(diag.display_signal and diag.machine_display_signal, "Unified Workbench & PCMachine both report live display signal")
	_expect(diag.cpu_c == 40 and diag.ssd_c == 37, "Thermal equilibrium at 40 C CPU / 37 C SSD (got %d/%d)" % [diag.cpu_c, diag.ssd_c])
	_expect(not diag.am5_cap_installed and diag.cooler_base_guard_removed and not diag.cooler_fan_removed,
		"R3 physical states fully converged in diagnostics snapshot")

	# Submit assessment -> 100 / 100!
	var report: Dictionary = AssemblyScore.evaluate(game, game.assessment.glass, game.assessment.back)
	_expect(report.total == 100, "Full R1-R4 physical build scores 100/100 in Assessment (got %d)" % report.total)

	# 3. Verify Service mode + switch_to_free clean teardown
	mc.switch_to_free()
	_expect(mc.active_mode() == ModeController.Mode.FREE and not game.is_assessment_active(),
		"switch_to_free cleanly exits ASSESSMENT and restores FREE mode")
	_expect(not game.delivery_panels.glass_panel.visible and not game.delivery_panels.cable_panel.visible,
		"Exiting assessment reopens both side panels cleanly")

	game.open_service_desk()
	_expect(mc.active_mode() == ModeController.Mode.SERVICE, "Opening service desk switches ModeController to SERVICE")
	mc.switch_to_free()
	_expect(mc.active_mode() == ModeController.Mode.FREE, "switch_to_free cleanly exits SERVICE mode")

	print("R5 mode convergence regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
