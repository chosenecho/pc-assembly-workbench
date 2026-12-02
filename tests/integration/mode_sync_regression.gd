extends "res://tests/integration/precision_regression.gd"
## Run with Godot --headless --path . --script res://tests/integration/mode_sync_regression.gd.


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.training_ready, "Workbench initializes")
	if not game.training_ready:
		finish()
		return
	game.set_physics_process(false)
	classic_board()
	classic_cpu_and_ram()
	classic_fit(&"ssd")
	game.interact(game.ssd_lock)
	classic_fit(&"cooler")
	classic_fit(&"psu")
	classic_fit(&"gpu")
	classic_fit(&"fan")
	press_key(KEY_F3)
	session = game.precision
	verify(game.precision_enabled and is_instance_valid(session), "F3 enters precision after a classic cooler installation")
	if not is_instance_valid(session):
		finish()
		return
	verify(session.controls.shield_replaced, "The M.2 cover is refitted and secured underneath the classic-installed cooler")
	verify("M.2 散热盖" not in game.missing_for_post(), "Precision POST accepts the inaccessible cover under the cooler")
	verify(session.controls.paste_applied and session.controls.cooler_mount.ready_for_cooler(), "Classic cooler installation includes the paste and AM5 mounting kit beneath it")
	for id: StringName in [&"psu", &"fan", &"gpu", &"cooler"]:
		verify(session.tools.secured(id), "First precision entry inherits the classic %s mount screws" % id)
	check_gpu_and_post()
	check_mixed_m2_assembly()
	check_precise_ssd_lock()
	check_dimm_clips()
	check_screw_inventory()
	finish()


func check_gpu_and_post() -> void:
	grab_driver()
	var bracket: Fasteners.Fastener = session.tools.mount_fasteners[&"gpu"][0]
	drive_to_depth(bracket, bracket.travel * 0.5)
	frame()
	verify(not session.tools.secured(&"gpu") and not session.tools.mount_clear(&"gpu"), "GPU bracket is partly loosened in precision")
	press_key(KEY_F3)
	game.remove_gpu()
	verify(not game.installed.has(&"gpu"), "Classic mode removes the GPU")
	press_key(KEY_F3)
	verify(is_zero_approx(bracket.depth) and session.pcie_clip_open, "Classic removal releases the bracket screw and opens the PCIe clip")
	verify(not is_zero_approx(session.controls.gpu_clip.rotation.z), "The open PCIe clip is visible immediately after switching")
	press_key(KEY_F3)
	classic_fit(&"gpu")
	press_key(KEY_F3)
	verify(session.tools.secured(&"gpu") and not session.pcie_clip_open, "Classic reinstallation closes the PCIe clip and secures the bracket")
	grab_driver()
	drive_to_depth(bracket, bracket.travel * 0.5)
	frame()
	press_key(KEY_F3)
	game.remove_gpu()
	classic_fit(&"gpu")
	press_key(KEY_F3)
	verify(session.tools.secured(&"gpu") and not session.pcie_clip_open, "Classic remove and reinstall between two F3 presses replaces the previous screw depth")

	grab_driver()
	var fan_mount: Fasteners.Fastener = session.tools.mount_fasteners[&"fan"][0]
	drive_to_depth(fan_mount, fan_mount.travel * 0.5)
	frame()
	var partial_depth := fan_mount.depth
	verify(0.0 < partial_depth and partial_depth < fan_mount.travel, "A fan mount screw has measurable partial depth")
	press_key(KEY_F3)
	game.power_on()
	verify(not game.powered, "Classic POST fails while cables are missing")
	press_key(KEY_F3)
	verify(is_equal_approx(fan_mount.depth, partial_depth), "Failed classic POST preserves the partial precision screw depth")
	press_key(KEY_F3)
	for id: StringName in game.CONNECTIONS:
		game.select_cable(id)
		game.connect_cable(id)
	game.power_on()
	verify(game.powered, "Classic POST succeeds after cabling")
	game.power_on()
	game.connect_cable(&"gpu")
	game.remove_gpu()
	press_key(KEY_F3)
	verify(session.tools.secured(&"fan"), "Successful classic POST completes the fan mount even when the PC is powered down before returning")
	verify(not game.installed.has(&"gpu") and is_zero_approx(bracket.depth) and session.pcie_clip_open, "GPU removal after classic POST takes precedence")
	press_key(KEY_F3)
	classic_fit(&"gpu")
	game.select_cable(&"gpu")
	game.connect_cable(&"gpu")
	game.power_on()
	press_key(KEY_F3)
	verify(game.powered and game.missing_for_post().is_empty(), "Precision recognizes the working PC after a successful classic POST")
	push_power()
	grab_driver()
	drive_to_depth(fan_mount, fan_mount.travel * 0.5)
	frame()
	verify(not game.powered and not game.missing_for_post().is_empty(), "Loosening a fan mount prevents precision POST")
	press_key(KEY_F3)
	game.power_on()
	press_key(KEY_F3)
	verify(game.powered and game.missing_for_post().is_empty() and fan_mount.complete(), "Entering precision with a running classic PC resolves its unfinished physical mount")
	push_power()
	push_power()
	verify(game.powered, "The migrated PC can power cycle using the physical button")


func check_mixed_m2_assembly() -> void:
	game.reset_build()
	press_key(KEY_F3)
	classic_board()
	classic_cpu_and_ram()
	classic_fit(&"ssd")
	press_key(KEY_F3)
	var cover: Node3D = session.controls.m2_cover
	verify(cover.removed() and not cover.liner_peeled and not game.ssd_fastened, "A classic insertion exposes the unlocked SSD without peeling the liner")
	verify(cover.screws.all(func(s: Fasteners.Fastener) -> bool: return is_zero_approx(s.depth)), "The parked cover carries its two released captive screws")
	fit_dual(&"psu", false)
	grab_driver()
	var psu_screw: Fasteners.Fastener = session.tools.mount_fasteners[&"psu"][0]
	drive_to_depth(psu_screw, psu_screw.travel * 0.5)
	frame()
	var psu_depth := psu_screw.depth
	verify(psu_depth > 0 and not psu_screw.complete(), "A precision-installed PSU still has an unfinished mount screw")
	press_key(KEY_F3)
	game.fasten_ssd()
	press_key(KEY_F3)
	verify(cover.replaced() and cover.liner_peeled, "Closing the classic SSD lock reinstalls the peeled and tightened M.2 shield")
	grab_driver()
	drive_to_depth(cover.screws[0], 0.0)
	frame()
	verify(not cover.replaced(), "A player can loosen a refitted captive screw before installing the cooler")
	var kit: CoolerMount = session.controls.cooler_mount
	var stock_screw := kit._stock_screws[0]
	grab_driver()
	turn_kit_screw(kit, stock_screw, 1.0)
	frame()
	verify(stock_screw.state == CoolerMount.State.LOOSE, "The precision driver loosens just one stock cooler screw")
	var paste_center := mount_pose(&"cpu").origin + Vector3.UP * 0.048
	frame(palm(session.controls.paste_tool.global_position), Buttons.GRIP)
	frame(palm(paste_center), Buttons.GRIP)
	frame(palm(paste_center), Buttons.GRIP | Buttons.PRESS)
	frame()
	verify(session.controls.filled_sites.size() == 1, "The center paste deposit is present before changing modes")
	press_key(KEY_F3)
	classic_fit(&"fan")
	press_key(KEY_F3)
	verify(not cover.replaced() and is_zero_approx(cover.screws[0].depth) and cover.screws[1].complete(), "An unrelated classic installation preserves the precise depth of both cover screws")
	verify(session.tools.secured(&"fan") and not session.controls.paste_applied, "The classic fan installation supplies only its own fasteners")
	press_key(KEY_F3)
	press_key(KEY_F3)
	verify(not cover.replaced() and is_zero_approx(cover.screws[0].depth), "A round trip without work preserves the partially disassembled cover")
	verify(stock_screw.state == CoolerMount.State.LOOSE and kit._stock_screws[1].state == CoolerMount.State.ON_BOARD, "A partially unbolted cooler kit survives unrelated classic work and another idle round trip")
	verify(session.controls.filled_sites.size() == 1 and session.controls.filled_sites.has(0), "The individual paste deposit also survives both round trips")
	press_key(KEY_F3)
	classic_fit(&"cooler")
	press_key(KEY_F3)
	verify(cover.replaced() and session.controls.cooler_mount.ready_for_cooler(), "Classic cooler installation refits a previously disassembled cover before blocking access")
	verify(is_equal_approx(psu_screw.depth, psu_depth) and not session.tools.secured(&"psu"), "Work on the classic SSD, fan and cooler leaves the original precision PSU screw untouched")


func check_precise_ssd_lock() -> void:
	game.reset_build()
	remove_m2_cover()
	press_key(KEY_F3)
	classic_board()
	classic_fit(&"ssd")
	press_key(KEY_F3)
	var cover: Node3D = session.controls.m2_cover
	verify(cover.removed() and cover.liner_peeled, "Classic SSD insertion respects an already peeled liner")
	var lock: Vector3 = game.ssd_lock.global_position
	var tail := mount_pose(&"ssd") * Vector3(0.035, 0.002, 0)
	frame(palm(lock + Vector3.RIGHT * 0.008), Buttons.PINCH)
	frame(palm(lock + Vector3.FORWARD * 0.008), Buttons.PINCH, palm(tail), Buttons.PRESS)
	frame()
	verify(game.ssd_fastened and cover.removed(), "Closing the physical lock leaves the peeled cover on the tray")
	press_key(KEY_F3)
	press_key(KEY_F3)
	verify(game.ssd_fastened and cover.removed() and not cover.replaced(), "An idle classic visit preserves a physical SSD lock and leaves cover refitting unfinished")


func check_dimm_clips() -> void:
	game.reset_build()
	for id: StringName in [&"ram_a", &"ram_b"]:
		var end_index := 0 if id == &"ram_a" else 1
		var clip: Node3D = session.controls.clips[id][0][end_index]
		var tip: Vector3 = session.controls.clip_tip_position(id, 0, end_index)
		frame(palm(tip), Buttons.PRESS)
		frame(palm(tip + clip.global_basis.z * float(clip.get_meta(&"side")) * 0.008), Buttons.PRESS)
		frame()
		verify(session.ram_clip_open(id, end_index), "A precision hand opens one clip of %s" % id)
	press_key(KEY_F3)
	classic_board()
	classic_fit(&"ram_a")
	press_key(KEY_F3)
	verify(not session.ram_clip_open(&"ram_a", 0) and not session.ram_clip_open(&"ram_a", 1), "Classic DIMM placement closes both retention clips")
	verify(session.ram_clip_open(&"ram_b", 1) and not session.ram_clip_open(&"ram_b", 0), "The other empty DIMM slot keeps its partially open clip")
	var closed_clip: Node3D = session.controls.clips[&"ram_a"][1][0]
	var open_clip: Node3D = session.controls.clips[&"ram_b"][1][1]
	verify(is_zero_approx(closed_clip.rotation.x) and not is_zero_approx(open_clip.rotation.x), "Seated and empty DIMM slots display the corresponding clip positions on entry")


func check_screw_inventory() -> void:
	game.reset_build()
	press_key(KEY_F3)
	classic_fit(&"standoff")
	classic_fit(&"board")
	var screw: BoardScrew = game.screw_instances[0]
	for i in game.screw_targets.size():
		game.interact(game.screw_piles[BoardScrew.DEFINITION_ID])
	verify(screw.state == BoardScrew.State.STORED, "All motherboard screws can be collected in classic mode")
	press_key(KEY_F3)
	verify(screw.state == BoardScrew.State.TRAY and not game.screw_inventory.has(BoardScrew.DEFINITION_ID), "Entering precision makes the original inventory screws available on the tray")
	var grasp := palm(screw.to_global(Vector3.UP * 0.001))
	frame(PARKED, 0, grasp)
	frame(PARKED, 0, grasp, Buttons.PINCH)
	verify(session.tools.held_screws.get(1) == screw, "The precision hand can pick the same screw from the tray")
	press_key(KEY_F3)
	verify(screw.state == BoardScrew.State.TRAY and screw.visible, "Leaving precision releases the screw to the classic tray")
	game.interact(game.screw_piles[BoardScrew.DEFINITION_ID])
	verify(screw.state == BoardScrew.State.STORED, "Classic pickup can reuse the screw after the return trip")
	game.reset_build()
	classic_board()
	classic_fit(&"ssd")
	game.interact(game.ssd_lock)
	game.reset_build()
	press_key(KEY_F3)
	var cover: Node3D = session.controls.m2_cover
	verify(game.installed.is_empty() and not cover.removed() and not cover.replaced() and not cover.liner_peeled, "Resetting before precision entry discards the pending classic SSD and lock events")


func classic_fit(id: StringName) -> void:
	game.interact(game.source_nodes[id].target)
	game.rotate_part(-game.held_turn)
	game.interact(game.slot_nodes[id].target)
	verify(game.installed.has(id), "Classic placement succeeds for %s" % id)


func classic_board() -> void:
	classic_fit(&"standoff")
	classic_fit(&"board")
	for index in game.screw_targets.size():
		game.interact(game.screw_piles[BoardScrew.DEFINITION_ID])
		game.interact(game.screw_targets[index])
		game.interact(game.occupied_screw_holes[index])
	verify(game.precision_board_available(), "Classic fasteners secure the board")


func classic_cpu_and_ram() -> void:
	game.interact(game.latch_target)
	classic_fit(&"cpu")
	game.interact(game.latch_target)
	classic_fit(&"ram_a")
	classic_fit(&"ram_b")


func finish() -> void:
	print("Mode sync regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
