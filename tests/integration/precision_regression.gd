extends SceneTree
## Run with Godot --headless --path . --script res://tests/integration/precision_regression.gd.
## Load the main scene and enter through F3. The test supplies deterministic hand
## samples in place of an input adapter and assembles the PC without seeding state.

const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const STEP := 1.0 / 60.0
const DOWN_TOOL := Basis(Vector3.RIGHT, -PI / 2.0)
const PARKED := Transform3D(DOWN_TOOL, Vector3(-2.0, 1.4, 1.4))
const DRIVE_STEP := PI * 2.0 / 15.0
enum Buttons { PINCH = 1, GRIP = 2, PRESS = 4 }

var game: Node3D
var session: Node3D
var pickup_bases: Dictionary[StringName, Basis] = {}
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.training_ready, "main.tscn initializes the workbench catalog")
	if not game.training_ready:
		finish()
		return
	# Keep automatic desktop samples from replacing the explicit two-hand samples.
	game.set_physics_process(false)
	press_key(KEY_F3)
	session = game.precision
	verify(game.precision_enabled and is_instance_valid(session) and session.running, "F3 starts the real precision session")
	if not is_instance_valid(session) or not session.running:
		finish()
		return
	verify(game.fixed_camera.current, "F3 selects the workbench fixed camera")
	var guides_on: bool = session.guides_visible
	press_key(KEY_TAB)
	verify(session.guides_visible != guides_on, "Tab toggles the contact guides in precision mode")
	press_key(KEY_TAB)
	push_power()
	verify(not game.powered and "自检未通过" in game.status.text, "physical power button rejects an empty build")
	verify(session.tray.is_on_bench() and game.board_accepts_components(), "uninstalled board accepts CPU, DIMMs and M.2 on its tray")
	check_cpu()
	check_memory()
	check_m2()
	check_board()
	check_m2_cover_in_case()
	check_mounts()
	check_cables_and_post()
	check_gpu_removal()
	finish()


func verify(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("%s [%s]" % [message, game.status.text] if is_instance_valid(game) and is_instance_valid(game.status) else message)


func finish() -> void:
	print("Precision regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func press_key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func frame(left := PARKED, left_buttons := 0, right := PARKED, right_buttons := 0, left_tracked := true, right_tracked := true) -> void:
	session.set_hand(0, left, bool(left_buttons & Buttons.PINCH), bool(left_buttons & Buttons.GRIP), bool(left_buttons & Buttons.PRESS), left_tracked)
	session.set_hand(1, right, bool(right_buttons & Buttons.PINCH), bool(right_buttons & Buttons.GRIP), bool(right_buttons & Buttons.PRESS), right_tracked)
	session.update_hands(STEP)


func palm(point: Vector3, basis := DOWN_TOOL) -> Transform3D:
	return Transform3D(basis, point)


func source_pose(id: StringName) -> Transform3D:
	return game.source_nodes[id].model.global_transform


func mount_pose(id: StringName) -> Transform3D:
	return game.slot_nodes[id].model.global_transform


func part_profile(id: StringName) -> Dictionary:
	return Profiles.part(id, game.parts[id].size)


func contact_pose(id: StringName, pose: Transform3D, pad: int) -> Transform3D:
	var offset: Vector3 = part_profile(id).pads[pad]
	var grasp_basis: Basis = pickup_bases.get(id, source_pose(id).basis)
	var grip_basis := pose.basis * grasp_basis.inverse() * DOWN_TOOL
	return palm(pose * offset, grip_basis)


func grab_part(id: StringName, buttons: int, dual := false) -> void:
	frame()
	var source := source_pose(id)
	pickup_bases[id] = source.basis
	frame(contact_pose(id, source, 0), buttons)
	verify(session.part_id == id, "picked up %s at its contact pad" % id)
	if dual:
		move_part(id, source, buttons, Buttons.GRIP)
		verify(session.secondary == 1, "second hand holds the other %s pad" % id)


func move_part(id: StringName, pose: Transform3D, left_buttons: int, right_buttons := 0) -> void:
	var right := contact_pose(id, pose, 1) if right_buttons != 0 else PARKED
	frame(contact_pose(id, pose, 0), left_buttons, right, right_buttons)


func approach(id: StringName) -> Transform3D:
	var pose := mount_pose(id)
	var profile := part_profile(id)
	var axis: Vector3 = profile.axis
	pose.origin += axis * float(profile.travel)
	return pose


func fit_dual(id: StringName, needs_press: bool) -> void:
	grab_part(id, Buttons.GRIP, true)
	move_part(id, approach(id), Buttons.GRIP, Buttons.GRIP)
	var seat_buttons := Buttons.GRIP | Buttons.PRESS if needs_press else Buttons.GRIP
	move_part(id, mount_pose(id), seat_buttons, seat_buttons)
	verify(game.installed.has(id), "%s seats using both hands along its insertion axis" % id)
	frame()


func check_board() -> void:
	grab_part(&"board", Buttons.GRIP, true)
	move_part(&"board", approach(&"board"), Buttons.GRIP, Buttons.GRIP)
	move_part(&"board", mount_pose(&"board"), Buttons.GRIP, Buttons.GRIP)
	verify(not game.installed.has(&"board"), "board does not install without the spare standoff")
	frame()
	grab_part(&"standoff", Buttons.PINCH)
	move_part(&"standoff", approach(&"standoff"), Buttons.PINCH)
	move_part(&"standoff", mount_pose(&"standoff"), Buttons.PINCH)
	verify(session.standoff_engaged and not game.installed.has(&"standoff"), "vertical placement starts the standoff threads")
	var standoff := mount_pose(&"standoff").origin
	for step in range(1, 16):
		frame(palm(standoff, DOWN_TOOL.rotated(Vector3.UP, -step * DRIVE_STEP)), Buttons.PINCH)
	verify(not game.installed.has(&"standoff"), "one turn alone does not install the standoff")
	frame(palm(standoff))
	frame(palm(standoff), Buttons.PINCH)
	for step in range(1, 16):
		frame(palm(standoff, DOWN_TOOL.rotated(Vector3.UP, -step * DRIVE_STEP)), Buttons.PINCH)
	verify(game.installed.has(&"standoff"), "two turns of the wrist install the standoff")
	grab_part(&"board", Buttons.GRIP)
	move_part(&"board", approach(&"board"), Buttons.GRIP)
	move_part(&"board", mount_pose(&"board"), Buttons.GRIP)
	verify(not game.installed.has(&"board"), "one hand cannot seat the motherboard")
	frame()
	grab_part(&"board", Buttons.GRIP, true)
	var before_carry := mount_pose(&"cpu").origin
	var source := source_pose(&"board")
	move_part(&"board", source.translated(Vector3.UP * 0.035), Buttons.GRIP, Buttons.GRIP)
	verify(mount_pose(&"cpu").origin.is_equal_approx(before_carry + Vector3.UP * 0.035), "preinstalled CPU moves with the board during two-hand carry")
	var case_board: Node3D = game.slot_nodes[&"board"].model
	move_part(&"board", approach(&"board"), Buttons.GRIP, Buttons.GRIP)
	move_part(&"board", mount_pose(&"board"), Buttons.GRIP, Buttons.GRIP)
	verify(game.installed.has(&"board"), "two hands lower the preassembled board into the case")
	frame()
	verify(not game.board_accepts_components(), "unfastened motherboard in the case cannot accept components")
	verify(game.installed.has(&"cpu") and game.installed.has(&"ram_a") and game.installed.has(&"ram_b") and game.ssd_fastened, "moving the motherboard preserves its populated components and M.2 lock")
	verify(mount_pose(&"cpu").origin.distance_to(case_board.global_position) < 0.16, "CPU mount follows the board into the case")
	if not game.installed.has(&"board"):
		return
	var first: BoardScrew = game.screw_instances[0]
	var hole: Area3D = game.screw_targets[0]
	var at := hole.global_position + Vector3.UP * 0.006
	frame(palm(first.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)), Buttons.PINCH)
	frame(palm(at, Basis.IDENTITY), Buttons.PINCH)
	frame(palm(at, Basis.IDENTITY))
	verify(game.occupied_screw_holes.is_empty(), "misaligned screw returns to the tray")
	for index: int in game.screw_targets.size():
		var screw: BoardScrew = game.screw_instances[index]
		hole = game.screw_targets[index]
		at = hole.global_position + Vector3.UP * 0.006
		frame(palm(screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)), Buttons.PINCH)
		frame(palm(at), Buttons.PINCH)
		frame(palm(at))
		verify(game.occupied_screw_holes.get(index) == screw and screw.state == BoardScrew.State.SEATED, "screw %d seats in its intended hole" % (index + 1))
	verify(game.fastened_screw_count() == 0, "seated screws are not counted as tightened")
	grab_driver()
	for index: int in session.tools.board_fasteners:
		var entry: Fasteners.Fastener = session.tools.board_fasteners[index]
		if index == 0:
			var aligned := driver_pose(entry, 0.0)
			var wrong := Transform3D(aligned.basis.rotated(Vector3.RIGHT, deg_to_rad(20.0)), aligned.origin)
			frame(PARKED, 0, wrong, Buttons.GRIP | Buttons.PRESS)
			verify(session.tools.contact == null and is_zero_approx(entry.depth), "misaligned screwdriver cannot acquire the screw")
		drive_to_depth(entry, entry.travel)
		verify(entry.complete(), "driver roll tightens screw %d" % (index + 1))
	frame()
	verify(game.precision_board_available(), "all eight tightened screws unlock the board")


func grab_driver() -> void:
	frame()
	frame(PARKED, 0, palm(session.tools.driver.global_position), Buttons.GRIP)
	verify(session.tools.driver_hand == 1, "right hand grips the screwdriver")


func driver_pose(entry: Fasteners.Fastener, roll: float) -> Transform3D:
	var axis := entry.outward()
	var reference := Vector3.FORWARD if absf(axis.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var basis := Basis.looking_at(-axis, reference).rotated(axis, roll)
	return palm(entry.contact_point() - basis * Fasteners.DRIVER_TIP_OFFSET, basis)


func drive_to_depth(entry: Fasteners.Fastener, depth: float) -> void:
	frame(PARKED, 0, driver_pose(entry, 0.0), Buttons.GRIP)
	frame(PARKED, 0, driver_pose(entry, 0.0), Buttons.GRIP | Buttons.PRESS)
	var difference := depth - entry.depth
	var direction := signf(difference)
	var steps := ceili(absf(difference) / entry.pitch * TAU / DRIVE_STEP) + 2
	for step in range(1, steps + 1):
		if (depth - entry.depth) * direction <= 0.000001:
			break
		frame(PARKED, 0, driver_pose(entry, -step * DRIVE_STEP * direction), Buttons.GRIP | Buttons.PRESS)


func check_cpu() -> void:
	var id := &"cpu"
	var source: Node3D = game.source_nodes[id].model
	frame(palm(source.global_position), Buttons.PINCH)
	verify(session.item == null, "pinching the CPU center does not grab a side pad")
	frame()
	frame(contact_pose(id, source.global_transform, 0), Buttons.GRIP)
	verify(session.item == null, "CPU pad requires a pinch")
	grab_part(id, Buttons.PINCH)
	frame(palm(Vector3(0.0, 1.1, 0.0)), Buttons.PINCH, PARKED, 0, false)
	verify(session.item == null and source.visible and not session.shown_hands[0].visible, "lost tracking releases CPU, restores tray model and hides hand")
	frame()
	verify(session.item == null and session.shown_hands[0].visible, "tracking recovery restores cursor without a ghost grab")
	grab_part(id, Buttons.PINCH)
	move_part(id, approach(id), Buttons.PINCH)
	move_part(id, mount_pose(id), Buttons.PINCH)
	verify(not game.installed.has(id), "closed AM5 lever blocks a correctly oriented CPU")
	frame()
	var lever: Vector3 = session.controls.lever_tip()
	var lever_basis: Basis = game.latch_target.global_basis
	var unhook := -lever_basis.x * 0.005
	var lift := lever_basis.y * 0.018
	frame(palm(lever), Buttons.PINCH)
	frame(palm(lever + lift), Buttons.PINCH)
	verify(not game.cpu_latch_open, "lifting AM5 lever before unhooking has no effect")
	frame(palm(lever + unhook), Buttons.PINCH)
	frame(palm(lever + unhook + lift), Buttons.PINCH)
	verify(game.cpu_latch_open, "AM5 lever unhooks sideways, then opens upward")
	grab_part(id, Buttons.PINCH)
	var reversed := mount_pose(id)
	reversed.basis = reversed.basis.rotated(Vector3.UP, PI / 2.0)
	move_part(id, reversed, Buttons.PINCH)
	verify(not game.installed.has(id), "wrong CPU orientation is rejected at the correct location")
	var offset := mount_pose(id)
	offset.origin.x += 0.012
	move_part(id, offset, Buttons.PINCH)
	verify(not game.installed.has(id), "correctly oriented CPU is rejected at the wrong contact location")
	move_part(id, approach(id), Buttons.PINCH)
	move_part(id, mount_pose(id), Buttons.PINCH)
	frame(contact_pose(id, offset, 0))
	verify(not game.installed.has(id) and session.item == null, "moving the pinch away in the release frame does not seat the CPU")
	grab_part(id, Buttons.PINCH)
	move_part(id, approach(id), Buttons.PINCH)
	move_part(id, mount_pose(id), Buttons.PINCH)
	verify(session.cpu_resting and not game.installed.has(id), "CPU rests in the socket pending release")
	frame(contact_pose(id, mount_pose(id), 0))
	verify(game.installed.has(id), "releasing the pinch seats the aligned CPU")
	frame()
	lever = session.controls.lever_tip()
	frame(palm(lever), Buttons.PINCH)
	frame(palm(lever + Vector3.DOWN * 0.016), Buttons.PINCH)
	verify(not game.cpu_latch_open, "installed CPU allows closing the AM5 lever")
	frame()


func check_memory() -> void:
	grab_part(&"ram_a", Buttons.GRIP, true)
	move_part(&"ram_a", approach(&"ram_a"), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
	move_part(&"ram_a", mount_pose(&"ram_a"), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
	verify(not game.installed.has(&"ram_a"), "closed DIMM clip blocks two-handed insertion")
	frame()
	for id: StringName in [&"ram_a", &"ram_b"]:
		var board_index := 1 if game.installed.has(&"board") else 0
		var pair: Array = session.controls.clips[id][board_index]
		verify(pair.size() == 2, "%s slot has two retention clips" % id)
		for end_index in pair.size():
			var clip: Node3D = pair[end_index]
			var side: float = float(clip.get_meta(&"side"))
			var at: Vector3 = session.controls.clip_tip_position(id, board_index, end_index)
			frame(palm(at), Buttons.PRESS)
			frame(palm(at + clip.global_basis.z * (side * 0.008)), Buttons.PRESS)
			verify(session.ram_clip_open(id, end_index), "%s clip %d opens with outward hand movement" % [id, end_index])
			frame()
			if end_index == 0 and id == &"ram_a":
				verify(not session.ram_both_clips_open(id), "opening only one DIMM clip does not unlock insertion")
				grab_part(id, Buttons.GRIP, true)
				move_part(id, approach(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
				move_part(id, mount_pose(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
				verify(not game.installed.has(id), "one closed DIMM clip still blocks insertion")
				frame()
		verify(session.ram_both_clips_open(id) and session.ram_clips.get(id, false), "%s opens both clips before insertion" % id)
		grab_part(id, Buttons.GRIP, true)
		move_part(id, approach(id), Buttons.GRIP, Buttons.GRIP)
		if id == &"ram_a":
			var source := approach(id)
			frame(contact_pose(id, source, 0), Buttons.GRIP | Buttons.PRESS, contact_pose(id, source, 1), Buttons.GRIP | Buttons.PRESS, true, false)
			verify(session.secondary == -1 and not game.installed.has(id), "loss of either DIMM contact prevents seating")
			move_part(id, source, Buttons.GRIP, Buttons.GRIP)
			verify(session.secondary == 1, "tracked support hand can reacquire its DIMM pad")
		move_part(id, mount_pose(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP)
		verify(not game.installed.has(id), "%s stays unseated while only one end presses" % id)
		move_part(id, mount_pose(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
		verify(game.installed.has(id) and not session.ram_clips.get(id, false), "%s seats and closes clip with simultaneous press" % id)
		frame()


func check_m2() -> void:
	var id := &"ssd"
	var seat := mount_pose(id)
	remove_m2_cover()
	grab_part(id, Buttons.PINCH)
	move_part(id, seat, Buttons.PINCH | Buttons.PRESS)
	verify(not session.ssd_socket_engaged and not game.installed.has(id), "flat M.2 placement misses the edge connector")
	var length: float = game.parts[id].size.x
	var edge := Vector3.LEFT * length * 0.5
	var tilt := Basis(Vector3.BACK, deg_to_rad(25.0))
	var at_mouth := seat * Transform3D(tilt, edge - tilt * edge)
	move_part(id, at_mouth.translated(seat.basis.x * 0.007), Buttons.PINCH)
	move_part(id, at_mouth, Buttons.PINCH)
	verify(session.ssd_socket_engaged and not game.installed.has(id), "tilted axial motion engages the M.2 edge connector before flattening")
	move_part(id, seat, Buttons.PINCH)
	verify(not game.installed.has(id), "flattened M.2 still requires downward pressure")
	move_part(id, seat, Buttons.PINCH | Buttons.PRESS)
	verify(game.installed.has(id) and not game.ssd_fastened, "pressing the M.2 tail seats the drive and leaves the lock open")
	frame()
	var lock: Vector3 = game.ssd_lock.global_position
	var from := lock + Vector3.RIGHT * 0.008
	var to := lock + Vector3.FORWARD * 0.008
	var tail := seat * Vector3(0.035, 0.002, 0.0)
	frame(palm(from), Buttons.PINCH)
	frame(palm(to), Buttons.PINCH)
	verify(not game.ssd_fastened, "M.2 lock does not close without tail support")
	frame(palm(to), Buttons.PINCH, palm(tail), Buttons.PRESS)
	verify(game.ssd_fastened, "one hand holds the M.2 tail while the other rotates the lock")
	frame()
	verify("M.2 散热盖" in game.missing_for_post(), "POST requires the locked M.2 cover to be refitted")
	replace_m2_cover()


func remove_m2_cover() -> void:
	var shield: Node3D = session.controls.m2_cover
	var at: Transform3D = shield.seat_pose()
	var lift := at.translated(at.basis.y * 0.016)
	frame(at, Buttons.GRIP)
	frame(lift, Buttons.GRIP)
	verify(not shield.occupied(0) and shield.cover.global_transform.is_equal_approx(at), "tight M.2 cover screws prevent lifting")
	frame()
	grab_driver()
	for screw: Fasteners.Fastener in shield.screws:
		drive_to_depth(screw, 0.0)
		verify(is_zero_approx(screw.depth), "M.2 cover screw %d backs out with driver roll" % (screw.index + 1))
	frame()
	var tray: Transform3D = shield.tray_pose()
	frame(shield.cover.global_transform, Buttons.GRIP)
	frame(lift, Buttons.GRIP)
	frame(tray, Buttons.GRIP)
	frame(tray)
	verify(shield.removed(), "lifted M.2 cover settles in tray with liner facing up")
	if shield.liner_peeled:
		return
	var tab: Vector3 = shield.liner_tab.global_position
	frame(palm(tab), Buttons.PINCH)
	frame(palm(tab - tray.basis.y * 0.006), Buttons.PINCH)
	frame(palm(tab - tray.basis.y * 0.008 + tray.basis.x * 0.072), Buttons.PINCH)
	frame()
	verify(shield.liner_peeled and not shield.liner_tab.visible, "lifting and pulling the liner tab removes the protective film")


func replace_m2_cover() -> void:
	var shield: Node3D = session.controls.m2_cover
	var at: Transform3D = shield.seat_pose()
	frame(shield.cover.global_transform, Buttons.GRIP)
	frame(at.translated(at.basis.y * 0.008), Buttons.GRIP)
	frame(at, Buttons.GRIP)
	frame(at)
	verify(not shield.replaced(), "resting M.2 cover still requires both screws to be tightened")
	grab_driver()
	for screw: Fasteners.Fastener in shield.screws:
		drive_to_depth(screw, screw.travel)
		verify(screw.complete(), "M.2 cover screw %d tightens with driver roll" % (screw.index + 1))
	frame()
	verify(shield.replaced(), "both tightened screws secure the refitted M.2 cover")


func check_m2_cover_in_case() -> void:
	var shield: Node3D = session.controls.m2_cover
	verify(shield.liner_peeled and shield.replaced(), "M.2 lid and peeled liner state survive the board transfer")
	# Keep the installed SSD and its tail lock. Exercise the same lid at the case-board pose.
	remove_m2_cover()
	verify(game.ssd_fastened and shield.liner_peeled, "removing the case-mounted M.2 cover leaves the SSD locked and liner peeled")
	replace_m2_cover()


func check_mounts() -> void:
	var paste_at: Vector3 = session.controls.paste_tool.global_position
	frame(palm(paste_at), Buttons.GRIP)
	var above_cpu := mount_pose(&"cpu").origin + Vector3.UP * 0.048
	for i in session.controls.PASTE_SITES.size():
		var dot: Vector3 = above_cpu + mount_pose(&"cpu").basis * session.controls.PASTE_SITES[i]
		frame(palm(dot), Buttons.GRIP)
		frame(palm(dot), Buttons.GRIP | Buttons.PRESS)
		verify(session.controls.filled_sites.size() == i + 1, "a new press deposits NT-H1 at AM5 site %d" % i)
		if i == 0:
			frame(palm(dot), Buttons.GRIP)
			frame(palm(dot), Buttons.GRIP | Buttons.PRESS)
			verify(not session.controls.paste_applied and session.controls.filled_sites.size() == 1, "repeated deposits at the center do not satisfy the four corner sites")
	verify(session.controls.paste_applied, "all five AM5 thermal paste sites are filled")
	frame()
	check_cooler_kit()
	for id: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		if id == &"gpu":
			# Closed PCIe latch blocks GPU insertion until pressed open
			grab_part(id, Buttons.GRIP, true)
			move_part(id, approach(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
			move_part(id, mount_pose(id), Buttons.GRIP | Buttons.PRESS, Buttons.GRIP | Buttons.PRESS)
			verify(not game.installed.has(id), "closed PCIe latch blocks GPU insertion")
			frame()
			var pcie_latch: Vector3 = session.controls.gpu_latch_position()
			frame(palm(pcie_latch), Buttons.PRESS)
			frame(palm(pcie_latch + Vector3.DOWN * 0.005), Buttons.PRESS)
			verify(session.pcie_clip_open, "pressing the PCIe latch opens it for GPU insertion")
			frame()
		if part_profile(id).dual:
			fit_dual(id, id == &"gpu")
			if id == &"gpu":
				verify(not session.pcie_clip_open, "seating the GPU closes the PCIe latch")
		else:
			grab_part(id, Buttons.GRIP)
			move_part(id, approach(id), Buttons.GRIP)
			move_part(id, mount_pose(id), Buttons.GRIP)
			verify(game.installed.has(id), "%s seats along its insertion axis" % id)
			frame()
		verify(not session.tools.secured(id), "%s remains loose until its mount fasteners turn" % id)
		if not game.installed.has(id):
			continue
		grab_driver()
		var mounts: Array = session.tools.mount_fasteners[id]
		if id == &"cooler":
			var first: Fasteners.Fastener = mounts[0]
			drive_to_depth(first, first.travel)
			verify(not first.complete() and first.depth > 0.0, "cooler screw limits uneven tightening")
			for pass_number in range(1, 4):
				for entry: Fasteners.Fastener in mounts:
					drive_to_depth(entry, entry.travel * pass_number / 3.0)
		else:
			for entry: Fasteners.Fastener in mounts:
				drive_to_depth(entry, entry.travel)
		verify(session.tools.secured(id), "%s mount fasteners tighten with screwdriver roll" % id)
		frame()


func check_cooler_kit() -> void:
	var kit: CoolerMount = session.controls.cooler_mount
	grab_part(&"cooler", Buttons.GRIP, true)
	move_part(&"cooler", approach(&"cooler"), Buttons.GRIP, Buttons.GRIP)
	move_part(&"cooler", mount_pose(&"cooler"), Buttons.GRIP, Buttons.GRIP)
	verify(not game.installed.has(&"cooler"), "stock AM5 brackets prevent seating the replacement cooler")
	frame()
	grab_driver()
	for screw in kit._stock_screws:
		turn_kit_screw(kit, screw, 1.0)
		verify(screw.state == CoolerMount.State.LOOSE, "%s loosens with reverse driver rotation" % screw.label)
	frame()
	for screw in kit._stock_screws:
		park_kit_piece(kit, screw, Buttons.PINCH)
	for rail in kit._stock_rails:
		park_kit_piece(kit, rail, Buttons.GRIP)
	for spacer in kit._spacers:
		seat_kit_piece(kit, spacer, Buttons.PINCH)
	var bridge := kit._bridges[0]
	var target := kit._board_pose(bridge)
	var reversed := Transform3D(target.basis.rotated(Vector3.UP, PI), target.origin)
	move_kit_piece(bridge, reversed, Buttons.GRIP)
	verify(bridge.state == CoolerMount.State.TRAY, "reversed cooler bridge does not seat")
	for rail in kit._bridges:
		seat_kit_piece(kit, rail, Buttons.GRIP)
	for screw in kit._kit_screws:
		seat_kit_piece(kit, screw, Buttons.PINCH)
	verify(not kit.ready_for_cooler(), "seated bracket screws still require tightening")
	grab_driver()
	for screw in kit._kit_screws:
		turn_kit_screw(kit, screw, -1.0)
		verify(screw.state == CoolerMount.State.FIXED, "%s tightens with forward driver rotation" % screw.label)
	frame()
	verify(kit.ready_for_cooler(), "replacement spacers, bridges and four fixed screws enable the cooler")


func turn_kit_screw(kit: CoolerMount, screw: CoolerMount.Piece, direction: float) -> void:
	var axis := kit._board.global_basis.y
	for step in range(46):
		var basis := DOWN_TOOL.rotated(axis, step * DRIVE_STEP * direction)
		var grip := palm(screw.model.global_position - basis * Fasteners.DRIVER_TIP_OFFSET, basis)
		frame(PARKED, 0, grip, Buttons.GRIP | Buttons.PRESS)
	frame(PARKED, 0, PARKED, Buttons.GRIP)


func park_kit_piece(kit: CoolerMount, piece: CoolerMount.Piece, buttons: int) -> void:
	var start := piece.model.global_position
	var tray_point := kit._tray.to_global(kit._slot_point(piece.kind, piece.index))
	frame(palm(start), buttons)
	frame(palm(start + Vector3.UP * 0.014), buttons)
	frame(palm(tray_point), buttons)
	frame(palm(tray_point))
	verify(piece.state == CoolerMount.State.TRAY, "%s lifts out and parks in the parts tray" % piece.label)


func seat_kit_piece(kit: CoolerMount, piece: CoolerMount.Piece, buttons: int) -> void:
	var target: Transform3D
	if piece.kind == CoolerMount.Kind.BRIDGE:
		target = kit._board_pose(piece)
	else:
		var height := CoolerMount.KIT_HEAD_Y if piece.kind == CoolerMount.Kind.KIT_SCREW else 0.0
		target = kit._board.global_transform * Transform3D(Basis.IDENTITY, kit._hole_position(piece.index, height))
	move_kit_piece(piece, target, buttons)
	verify(piece.state == CoolerMount.State.ON_BOARD and piece.hole == piece.index, "%s seats in the matching board location" % piece.label)


func move_kit_piece(piece: CoolerMount.Piece, target: Transform3D, buttons: int) -> void:
	var source := piece.model.global_transform
	var basis := target.basis * source.basis.inverse() * DOWN_TOOL
	frame(palm(source.origin), buttons)
	frame(palm(target.origin + Vector3.UP * 0.008, basis), buttons)
	frame(palm(target.origin, basis), buttons)
	frame(palm(target.origin, basis))


func cable_end(id: StringName) -> Vector3:
	return game.cable_ports[id].end.global_position


func grab_cable(id: StringName) -> void:
	frame()
	frame(palm(game.cable_ports[id].start.global_position), Buttons.PINCH)
	verify(session.cable_id == id and game.selected_cable == id, "%s plug can be pinched at the correct source" % id)


func connect_cable(id: StringName) -> void:
	var at := cable_end(id)
	frame(palm(at + Vector3.UP * 0.012), Buttons.PINCH)
	frame(palm(at), Buttons.PINCH | Buttons.PRESS)
	verify(game.connected.has(id), "%s connects after aligned axial approach and press" % id)
	frame()


func push_power() -> void:
	var at: Vector3 = game.power_light.global_position + Vector3.RIGHT * 0.001
	frame()
	frame(palm(at), Buttons.PRESS)
	frame(palm(at + Vector3.LEFT * 0.003), Buttons.PRESS)
	frame()


func check_cables_and_post() -> void:
	var id := &"board"
	var at := cable_end(id)
	grab_cable(id)
	frame(palm(cable_end(&"cpu_1") + Vector3.UP * 0.012), Buttons.PINCH)
	frame(palm(cable_end(&"cpu_1")), Buttons.PINCH | Buttons.PRESS)
	verify(not game.connected.has(id) and not game.connected.has(&"cpu_1"), "ATX plug cannot enter the EPS port")
	frame(palm(at + Vector3.UP * 0.012, Basis.IDENTITY), Buttons.PINCH)
	frame(palm(at, Basis.IDENTITY), Buttons.PINCH | Buttons.PRESS)
	verify(not game.connected.has(id), "wrong plug orientation is rejected at the correct port")
	frame(palm(at), Buttons.PINCH | Buttons.PRESS)
	verify(not game.connected.has(id), "touching the port directly does not bypass axial approach")
	frame(palm(at + Vector3.UP * 0.012), Buttons.PINCH)
	frame(palm(at), Buttons.PINCH)
	verify(not game.connected.has(id), "aligned plug stays disconnected without press")
	connect_cable(id)
	for cable: StringName in [&"cpu_1", &"cpu_2", &"gpu", &"cpu_fan"]:
		grab_cable(cable)
		connect_cable(cable)
	push_power()
	verify(not game.powered and "SYS_FAN" in game.status.text, "POST identifies the missing fan cable")
	grab_cable(&"rear_fan")
	connect_cable(&"rear_fan")
	verify(game.missing_for_post().is_empty(), "completed precision assembly satisfies all POST requirements")
	push_power()
	verify(game.powered and "自检通过" in game.status.text, "physical power push reaches successful POST")
	press_key(KEY_F3)
	verify(not game.precision_enabled and not session.running and game.powered, "leaving precision mode preserves powered build state")
	verify(game.installed.size() == game.parts.size() and game.connected.size() == game.cable_ports.size(), "quick mode inherits the precision-installed parts and cables")
	press_key(KEY_F3)
	verify(game.precision_enabled and game.powered, "re-entering precision does not reset successful POST")
	push_power()
	verify(not game.powered and "关机" in game.status.text, "physical power button can switch the completed build off")


func check_gpu_removal() -> void:
	var id := &"gpu"
	if not game.connected.has(id) or not game.installed.has(id):
		return
	var plug := cable_end(id)
	frame(palm(plug), Buttons.PINCH)
	verify(session.cable_id == &"" and game.connected.has(id), "GPU power plug needs latch pressure to disconnect")
	frame()
	frame(palm(plug), Buttons.PINCH | Buttons.PRESS)
	frame(palm(plug + Vector3.RIGHT * 0.01 + Vector3.UP * 0.015), Buttons.PINCH | Buttons.PRESS)
	verify(game.connected.has(id), "pulling GPU power sideways does not remove it")
	frame(palm(plug + Vector3.UP * 0.015), Buttons.PINCH | Buttons.PRESS)
	verify(not game.connected.has(id), "pinch, depress and lift disconnects GPU power")
	frame()
	var latch: Vector3 = session.controls.gpu_latch_position()
	frame(PARKED, 0, palm(latch), Buttons.PRESS)
	frame(PARKED, 0, palm(latch + Vector3.DOWN * 0.004), Buttons.PRESS)
	verify(not session.controls.gpu_release_held, "GPU latch stays blocked with bracket screws tight")
	grab_driver()
	for entry: Fasteners.Fastener in session.tools.mount_fasteners[id]:
		drive_to_depth(entry, 0.0)
	frame()
	verify(session.tools.mount_clear(id), "reverse driver roll frees the GPU bracket")
	var seated := mount_pose(id)
	var lifted := seated.translated(Vector3.UP * 0.016)
	frame(PARKED, 0, palm(latch), Buttons.PRESS)
	frame(PARKED, 0, palm(latch + Vector3.DOWN * 0.004), Buttons.PRESS)
	verify(session.controls.gpu_release_held, "pressing the unlocked PCIe latch permits removal")
	frame(contact_pose(id, seated, 0), Buttons.GRIP, palm(latch + Vector3.DOWN * 0.004), Buttons.PRESS)
	verify(session.pending_removal and session.part_id == id, "first hand grasps GPU while other holds latch")
	move_part(id, lifted, Buttons.GRIP)
	verify(game.installed.has(id), "one hand cannot lift GPU from the PCIe slot")
	move_part(id, seated, Buttons.GRIP, Buttons.GRIP)
	move_part(id, lifted, Buttons.GRIP, Buttons.GRIP)
	verify(not game.installed.has(id), "two supported hands lift GPU along the PCIe slot axis")
	frame()
	verify(game.source_nodes[id].model.visible, "released GPU returns to the tray")
	fit_dual(id, true)
	grab_driver()
	for entry: Fasteners.Fastener in session.tools.mount_fasteners[id]:
		drive_to_depth(entry, entry.travel)
	frame()
	grab_cable(id)
	connect_cable(id)
	push_power()
	verify(game.powered, "reinstalling the GPU and its cable restores POST")
