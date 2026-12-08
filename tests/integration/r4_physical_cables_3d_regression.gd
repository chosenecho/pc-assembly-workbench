extends SceneTree
## R4 integration regression: Back-side grommet cable looms, double-ended PSU modular sockets,
## direct 3D front-panel/front-fan cable plugging, and 3D rear external I/O + PSU rocker switch.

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


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	var phys = game.physical_cables

	_expect(is_instance_valid(phys), "PhysicalCables3D initializes on workbench")
	_expect(phys._grommet_markers.size() == 7, "All 7 chassis routing grommets discovered (got %d)" % phys._grommet_markers.size())

	# 1. Install core hardware & verify back-side looms + double-ended PSU modular plugs
	for id: StringName in [&"standoff", &"board", &"cpu", &"ram_a", &"ram_b", &"ssd", &"cooler", &"gpu", &"psu", &"fan"]:
		game.installed[id] = true
	for i in game.screw_targets.size():
		var s: BoardScrew = game.screw_instances[i]
		s.state = BoardScrew.State.FASTENED
		game.occupied_screw_holes[i] = s
	for part_key: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		for f in game.precision.tools.mount_fasteners.get(part_key, []):
			f.depth = f.travel
	game.ssd_fastened = true
	game.cooler_fan_removed = false
	game.cooler_base_guard_removed = true
	game.refresh_parts()

	_expect(phys._backside_looms.has(&"board") and phys._backside_looms.has(&"gpu"),
		"Back-side 3D cable looms build when PSU is installed")

	# Re-route GPU cable through Grommet_Lower (allowed) and reject Grommet_EPS (disallowed)
	_expect(phys.route_cable_grommet(&"gpu", &"Grommet_Lower"), "GPU cable can re-route through Grommet_Lower")
	_expect(game.machine.cables[&"gpu"].routed_grommet == &"Grommet_Lower", "PCMachine reflects GPU Grommet_Lower routing")
	_expect(not phys.route_cable_grommet(&"gpu", &"Grommet_EPS"), "Disallowed Grommet_EPS is rejected for GPU cable")
	_expect(phys.cycle_cable_grommet(&"gpu") and game.machine.cables[&"gpu"].routed_grommet == &"Grommet_PSU_GPU",
		"Cycling GPU grommet returns to Grommet_PSU_GPU")

	# Double-ended PSU modular plug check
	_expect(phys.set_psu_modular_end(&"board", false), "Unplugging PSU modular end of 24-pin succeeds")
	_expect(game.machine.cables[&"board"].source_connected_socket == &"", "PCMachine clears PSU source socket when unplugged")
	_expect(not game.connect_cable(&"board"), "Cannot connect board-side 24-pin while PSU modular end is unplugged")
	_expect(phys.set_psu_modular_end(&"board", true), "Re-plugging PSU modular end of 24-pin succeeds")
	_expect(game.connect_cable(&"board"), "Board 24-pin connects once PSU modular end is seated")
	for cid: StringName in [&"cpu_1", &"cpu_2", &"gpu", &"cpu_fan", &"rear_fan"]:
		game.connected[cid] = true
	game.refresh_parts()

	# 2. Direct 3D Front-Panel & Front-Fan plugging (no 2D menu / FrontIOStation needed)
	_expect(phys._front_io_pigtails[&"power_sw"].visible, "Unplugged POWER SW 3D pigtail is visible in case")
	for cid: StringName in [&"power_sw", &"hd_audio", &"usb_a_lead", &"usb_c_lead", &"fan_front_top", &"fan_front_bottom"]:
		_expect(phys.toggle_front_io_cable(cid), "Direct 3D plug succeeds for %s" % cid)
	_expect(not phys._front_io_pigtails[&"power_sw"].visible, "Plugged POWER SW pigtail hides loose stub")
	_expect(game.power_switch_connected(), "Direct 3D POWER SW updates power_switch_connected()")
	_expect(game.machine.cables[&"power_sw"].connected_socket == &"jfp1_power", "PCMachine reflects direct POWER SW")
	_expect(game.machine.cables[&"fan_front_top"].connected_socket == &"sys_fan2" and game.machine.cables[&"fan_front_bottom"].connected_socket == &"sys_fan3",
		"Direct 3D front fans auto-assign distinct SYS_FAN2 and SYS_FAN3 headers")

	# 3. 3D Rear External I/O & Physical PSU Rocker Switch
	_expect(not game.mains_on(), "Mains power starts OFF before AC cord & PSU rocker")
	_expect(phys.toggle_ac_cord(), "3D AC C13 cord plugs into PSU rear inlet")
	_expect(phys._ac_cord_visual.get_child_count() > 0, "3D AC C13 cord mesh renders when plugged")
	_expect(phys.toggle_psu_rocker(), "3D PSU rocker flips from O to I")
	_expect(game.mains_on() and phys.psu_rocker_pivot.rotation.y > 0.0, "PSU rocker I enables mains power and rotates toggle")
	_expect(phys.toggle_dp_cable(&"board_dp"), "DP cable can be mis-plugged to motherboard DP port")
	_expect(phys._dp_cable_visual.get_child_count() > 0, "3D DP cable mesh renders to motherboard DP")
	_expect(phys.toggle_keyboard_cable() and phys._kb_cable_visual.get_child_count() > 0, "3D USB keyboard cable plugs and renders")

	# Power on with DP on board_dp -> POST passes, but discrete GPU display has no signal
	game.power_on()
	_expect(game.powered and game.post_passed(), "Full 3D-wired machine passes POST")
	_expect(not game.display_has_signal(), "Mis-plugged board DP produces no discrete GPU display signal")

	# Re-plug DP to GPU DP -> display gets signal!
	_expect(phys.toggle_dp_cable(&"gpu_dp"), "Moving 3D DP cable to GPU rear port succeeds")
	_expect(game.display_has_signal() and game.machine.post_passed() and game.machine.display_has_signal(),
		"GPU rear DP cable restores live display signal in both workbench and PCMachine")

	# Hardcore live-power guard on internal front-IO cable while powered ON
	_expect(not phys.toggle_front_io_cable(&"hd_audio"), "Touching internal front-IO cable while live triggers trip")
	_expect(not game.powered and game.machine.tripped, "Live front-IO touch trips PSU overcurrent protection")

	# The protection trip moves the real rocker to O; a case-button press cannot reset it.
	game.power_on()
	_expect(not game.powered and game.machine.tripped, "Restart remains blocked while protection is tripped")
	_expect(phys.toggle_psu_rocker() and not game.machine.tripped, "Real rocker O to I clears the protection latch")
	game.power_on()
	_expect(game.powered, "Machine powers back on only after trip recovery")
	_expect(phys.toggle_psu_rocker(), "Flipping 3D PSU rocker back to O succeeds")
	_expect(not game.powered and phys.psu_rocker_pivot.rotation.y < 0.0, "3D PSU rocker O cuts power immediately")

	# Verify FLAT_BACK posture exposes back-side hotspots without errors
	var flip_res: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(flip_res.ok, "Switching to FLAT_BACK posture succeeds")
	var spots: Array[Dictionary] = []
	phys.collect_desktop_hotspots(spots)
	var has_modular_spot := false
	var has_grommet_spot := false
	for s in spots:
		if s.kind == &"toggle_psu_modular_end":
			has_modular_spot = true
		elif s.kind == &"cycle_cable_grommet":
			has_grommet_spot = true
	_expect(has_modular_spot and has_grommet_spot, "FLAT_BACK posture exposes 3D PSU modular & back-side grommet hotspots")

	print("R4 physical 3D cables regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
