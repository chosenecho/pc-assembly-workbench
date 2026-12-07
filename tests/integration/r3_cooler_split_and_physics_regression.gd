extends SceneTree
## R3 integration regression: NH-D15S bare tower + separate NF-A15 fan box-split,
## AM5 auto-pop socket cap, cooler base protective guard thermal effect, removable GPU covers,
## MachineSync live bridge, hardcore live-power PSU trip, and gravity-slip on chassis flip.

const Main := preload("res://workbench/main.tscn")
const PCMachine := preload("res://core/pc_machine.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const HardwareMonitor := preload("res://workbench/hardware_monitor.gd")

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

	# 1. NH-D15S box-split at startup
	var source_cooler: Node3D = game.source_nodes[&"cooler"].model
	var leftover_blades := source_cooler.find_children("Fan swept blade*", "MeshInstance3D", true, false)
	var leftover_housing := source_cooler.find_children("Fan circular housing*", "MeshInstance3D", true, false)
	_expect(leftover_blades.is_empty() and leftover_housing.is_empty(),
		"Source NH-D15S on bench is a bare twin tower with zero fan meshes attached")
	_expect(game.cooler_fan_removed, "cooler_fan_removed starts true (box-split)")
	_expect(is_instance_valid(game.cooler_center_fan) and game.cooler_center_fan.visible,
		"Independent NF-A15 center fan is visibly parked on the bench mat at start")
	_expect(not game.set_cooler_fan_removed(false),
		"Cannot clip NF-A15 fan before mounting the bare NH-D15S tower")

	# 2. AM5 socket protective cap auto-pop
	_expect(game.am5_cap_installed and not game.machine.surfaces[&"am5_socket_cap"].is_complete(),
		"AM5 socket protective cap starts installed")
	game.cpu_latch_open = true
	game.installed[&"cpu"] = true
	game.refresh_parts()
	_expect(game.am5_cap_installed, "AM5 cap remains until lever is closed over seated CPU")
	game.cpu_latch_open = false
	game.refresh_parts()
	_expect(not game.am5_cap_installed and game.machine.surfaces[&"am5_socket_cap"].is_complete(),
		"Closing AM5 lever over CPU auto-pops the socket protective cap")

	# 3. Cooler base protective guard + thermal penalty
	_expect(not game.cooler_base_guard_removed and game.cooler_base_guard_model.visible,
		"Cooler base protective guard starts visible on bare NH-D15S")
	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.installed[&"cooler"] = true
	for i in game.precision.controls.PASTE_SITES.size():
		game.precision.controls.filled_sites[i] = true
	game.precision.controls.paste_applied = true
	_expect(game.set_cooler_fan_removed(false), "Clipping NF-A15 onto mounted bare tower succeeds")
	_expect(game.machine.is_part_mounted(&"cooler_fan"), "MachineSync reflects clipped cooler_fan")
	game.connected[&"cpu_fan"] = true
	game.powered = true
	game.refresh_parts()
	var hot_readings := HardwareMonitor.sample(game)
	_expect(hot_readings.cpu_c == 68, "Leaving cooler base guard unpeeled raises CPU idle temp by +28 C (got %d)" % hot_readings.cpu_c)

	# 4. Hardcore live-power PSU trip protection
	var flip_live: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(not flip_live.ok and flip_live.get("tripped", false), "Flipping chassis while powered triggers PSU overcurrent trip")
	_expect(not game.powered and game.machine.tripped, "Live-power trip cuts power immediately")

	# Peeling base guard after power cut restores normal 40 C CPU temp
	_expect(game.peel_cooler_base_guard(), "Peeling cooler base guard succeeds when powered off")
	_expect(game.machine.surfaces[&"cooler_base_guard"].is_complete(), "MachineSync reflects peeled cooler base guard")
	game.powered = true
	game.refresh_parts()
	var cool_readings := HardwareMonitor.sample(game)
	_expect(cool_readings.cpu_c == 40, "Peeling cooler base guard restores 40 C CPU idle temp (got %d)" % cool_readings.cpu_c)

	# Removing GPU covers while live also trips PSU protection
	_expect(not game.set_gpu_covers_removed(true), "Removing GPU covers while powered triggers live-power trip")
	_expect(not game.powered, "GPU cover live trip cuts power")

	# Removing GPU covers while powered off succeeds and syncs PCMachine
	_expect(game.set_gpu_covers_removed(true), "Removing GPU covers succeeds when powered off")
	var blanks := game.chassis_node.get_node(^"GPUExpansionCovers") as Node3D
	_expect(not blanks.visible and not game.machine.is_part_mounted(&"gpu_cover_0"),
		"Removing GPU covers hides rear blanks and updates PCMachine")

	# 5. Hardcore gravity-slip check via live MachineSync fastener counts
	game.reset_build()
	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.refresh_parts()
	# No board screws fastened -> flipping must slip board off
	var r_slip: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_slip.ok and &"board" in r_slip.slipped_parts and not game.installed.has(&"board"),
		"Unfastened motherboard slips back to tray on chassis flip")

	# Fasten all 9 board screws -> flipping keeps board locked firmly!
	game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)
	game.installed[&"board"] = true
	for i in game.screw_targets.size():
		var s: BoardScrew = game.screw_instances[i]
		s.state = BoardScrew.State.FASTENED
		game.occupied_screw_holes[i] = s
	game.refresh_parts()
	var r_locked: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_locked.ok and r_locked.slipped_parts.is_empty() and game.installed.has(&"board"),
		"Fastened motherboard stays locked during FLAT_BACK flip (slipped=%s)" % [str(r_locked.get("slipped_parts", []))])

	print("R3 cooler split & physics regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
