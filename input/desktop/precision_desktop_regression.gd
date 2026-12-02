extends SceneTree
## End-to-end keyboard & mouse regression for Desktop Precision Mode.
## Run with: Godot --headless --path . --script res://input/desktop/precision_desktop_regression.gd

const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

const STEP := 1.0 / 60.0

var game: Node3D
var session: Node3D
var desktop: Node3D
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func verify(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		var st: String = game.status.text if (is_instance_valid(game) and is_instance_valid(game.status)) else ""
		push_error("FAIL: %s [%s]" % [message, st])


func finish() -> void:
	print("Precision desktop regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func tick(frames := 1) -> void:
	for _i in frames:
		desktop.sample(STEP)
		session.update_hands(STEP)


func wait_idle(max_frames := 180) -> void:
	var n := 0
	while desktop.is_busy() and n < max_frames:
		tick(1)
		n += 1
	tick(2)


func send_key(key: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = pressed
		game._input(ev)
		if not root.is_input_handled():
			game._unhandled_input(ev)


func aim_and_click(world_pos: Vector3, expected_kind: StringName = &"", focus_dist := 0.34, shift := false) -> void:
	desktop.orbit.focus_point(world_pos, focus_dist)
	desktop.orbit.snap_to_goal()
	var cam: Camera3D = game.fixed_camera
	var screen_pt := cam.unproject_position(world_pos)
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pt
	desktop.handle_input(motion)
	tick(2)
	if expected_kind != &"":
		verify(desktop._hover.get("kind") == expected_kind, "Hover detects %s (got %s)" % [expected_kind, desktop._hover.get("kind", &"none")])
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = screen_pt
	down.pressed = true
	down.shift_pressed = shift
	desktop.handle_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = screen_pt
	up.pressed = false
	up.shift_pressed = shift
	desktop.handle_input(up)
	wait_idle()


func aim_and_drive(world_pos: Vector3, shift := false, max_frames := 660) -> void:
	desktop.orbit.focus_point(world_pos, 0.28)
	desktop.orbit.snap_to_goal()
	var cam: Camera3D = game.fixed_camera
	var screen_pt := cam.unproject_position(world_pos)
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pt
	desktop.handle_input(motion)
	tick(2)
	verify(desktop._hover.get("kind") == &"drive_screw", "Hover detects drive_screw (got %s)" % desktop._hover.get("kind", &"none"))
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = screen_pt
	down.pressed = true
	down.shift_pressed = shift
	desktop.handle_input(down)
	var n := 0
	var max_roll := 0.0
	var min_alignment := 1.0
	var held_throughout := true
	while desktop._driving and n < max_frames:
		tick(1)
		var glove: Node3D = session.shown_hands[1]
		held_throughout = held_throughout and glove._grip_style == &"driver_handle"
		min_alignment = minf(min_alignment, glove.global_basis.x.dot(session.tools.driver.global_basis.z))
		max_roll = maxf(max_roll, absf(desktop._drive_roll))
		n += 1
	verify(held_throughout and min_alignment > 0.999, "Fingers stay wrapped across the handle during driving and re-seating")
	verify(max_roll <= deg_to_rad(45.1), "Working and return strokes keep each wrist turn within 45 degrees of neutral")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = screen_pt
	up.pressed = false
	desktop.handle_input(up)
	tick(2)


func right_click_release() -> void:
	var pt := Vector2(300, 300)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_RIGHT
	down.position = pt
	down.pressed = true
	desktop.handle_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_RIGHT
	up.position = pt
	up.pressed = false
	desktop.handle_input(up)
	wait_idle()


func pick_driver() -> void:
	aim_and_click(session.tools.driver.global_position, &"pick_driver", 0.36)
	verify(session.tools.driver_hand == 1, "Left-click picks up screwdriver")


func park_driver() -> void:
	right_click_release()
	verify(session.tools.driver_hand < 0, "Short right-click puts down screwdriver")


func pick_and_install_part(id: StringName) -> void:
	var src: Node3D = game.source_nodes[id].model
	aim_and_click(src.global_position, &"pick_part", 0.45)
	verify(session.part_id == id, "Picked up part %s" % id)
	if session.part_id == id and session.profile.dual:
		verify(session.primary >= 0 and session.secondary >= 0 and session.primary != session.secondary, "%s has two separate supporting hands" % id)
		var expected_style: StringName = &"board_pinch" if id in [&"board", &"ram_a", &"ram_b"] else (&"tray_cradle" if id == &"cooler" else (&"shallow_wrap" if id == &"gpu" else &"edge_wrap"))
		for hand_index in 2:
			var visual: Node3D = session.shown_hands[hand_index]
			var wrist: Node3D = visual.get_node("ServiceGlove")
			var local_wrist: Vector3 = session.item.to_local(wrist.global_position)
			var half: Vector3 = game.parts[id].size * 0.5
			verify(visual._grip_style == expected_style, "%s hand %d uses its part-specific grip" % [id, hand_index])
			verify(not AABB(-half, half * 2).has_point(local_wrist), "%s hand %d keeps wrist outside part" % [id, hand_index])
		var left_wrist: Vector3 = session.shown_hands[0].get_node("ServiceGlove").global_position
		var right_wrist: Vector3 = session.shown_hands[1].get_node("ServiceGlove").global_position
		verify(left_wrist.distance_to(right_wrist) > (0.20 if id == &"gpu" else 0.095) and (right_wrist - left_wrist).dot(Vector3(1, 0, 0.45)) > 0, "%s carries with distinct, uncrossed wrists" % id)
	var dst: Node3D = game.slot_nodes[id].model
	aim_and_click(dst.global_position, &"install_part", 0.48)
	verify(game.installed.has(id), "Installed part %s via mouse" % id)


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.training_ready, "Workbench initialized")
	if not game.training_ready:
		finish()
		return
	game.set_physics_process(false)
	game.set_precision_mode(true)
	session = game.precision
	desktop = game.precision_desktop
	verify(game.precision_enabled and session.running and desktop != null, "Desktop precision mode started")
	verify(game.fixed_camera.current and game.fixed_camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "Orbit camera uses perspective fixed_camera")

	# 1) Camera orbit drag, wheel zoom, presets 1..4
	var yaw_before: float = desktop.orbit._goal_yaw
	var rdown := InputEventMouseButton.new()
	rdown.button_index = MOUSE_BUTTON_RIGHT
	rdown.position = Vector2(400, 300)
	rdown.pressed = true
	desktop.handle_input(rdown)
	var rdrag := InputEventMouseMotion.new()
	rdrag.position = Vector2(460, 320)
	rdrag.relative = Vector2(60, 20)
	desktop.handle_input(rdrag)
	var rup := InputEventMouseButton.new()
	rup.button_index = MOUSE_BUTTON_RIGHT
	rup.position = Vector2(460, 320)
	rup.pressed = false
	desktop.handle_input(rup)
	verify(not is_equal_approx(desktop.orbit._goal_yaw, yaw_before), "Right-mouse drag orbits camera yaw")

	var dist_before: float = desktop.orbit._goal_distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	desktop.handle_input(wheel)
	verify(desktop.orbit._goal_distance < dist_before, "Mouse wheel zooms camera in")
	for i in 32:
		desktop.handle_input(wheel)
	desktop.orbit.snap_to_goal()
	var visible_height: float = 2.0 * desktop.orbit._distance * tan(deg_to_rad(game.fixed_camera.fov / 2.0))
	verify(visible_height > 0.040 and visible_height < 0.060, "At maximum zoom a 40 mm CPU fills most of the desktop view height")
	verify(game.fixed_camera.near < 0.006, "Close-up near plane clears nearby surface detail")

	desktop.set_view_preset(3, true)
	verify(desktop.orbit.preset_index() == 3 and game.fixed_camera.global_position.x < 0.0, "Preset 4 views case rear panel from -X")
	desktop.set_view_preset(2, true)
	verify(desktop.is_close_view(), "Preset 3 is close view showing fine contacts")

	# 2) Standoff (auto-screwing 2 full turns)
	pick_and_install_part(&"standoff")

	# 3) Bench motherboard: AM5 latch -> CPU -> close latch
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	verify(game.cpu_latch_open, "One click opens AM5 CPU latch")
	pick_and_install_part(&"cpu")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	verify(not game.cpu_latch_open, "One click closes AM5 CPU latch")

	# 4) Dual DIMM clips (both ends) + RAM A & B (auto dual-hand + dual press)
	for id: StringName in [&"ram_a", &"ram_b"]:
		var pair: Array = session.controls.clips[id][0]
		verify(pair.size() == 2, "%s has 2 DIMM clips" % id)
		for end_index in pair.size():
			var tip_pos: Vector3 = session.controls.clip_tip_position(id, 0, end_index)
			aim_and_click(tip_pos, &"dimm_clip", 0.24)
			verify(session.ram_clip_open(id, end_index), "One click opens %s DIMM clip %d" % [id, end_index])
		verify(session.ram_both_clips_open(id), "Both %s DIMM clips are open" % id)
		pick_and_install_part(id)

	# 5) M.2 Cover loosen -> lift & park -> peel blue film -> SSD 25 deg -> auto two-hand lock -> refit cover & tighten
	var m2: Node3D = session.controls.m2_cover
	pick_driver()
	for s: Fasteners.Fastener in m2.screws:
		aim_and_drive(s.contact_point())
		verify(is_zero_approx(s.depth), "Hold-LMB loosens M.2 cover screw %d" % (s.index + 1))
	park_driver()
	aim_and_click(m2.cover.global_position, &"pick_m2_cover", 0.28)
	verify(m2._grip_hand == 1, "Picked up M.2 cover")
	aim_and_click(m2.tray_pose().origin, &"park_m2_cover", 0.30)
	verify(m2.removed(), "Parked M.2 cover upside-down on tray")
	aim_and_click(m2.liner_tab.global_position, &"peel_m2_film", 0.24)
	verify(m2.liner_peeled, "One click peels blue M.2 protective film")

	pick_and_install_part(&"ssd")
	aim_and_click(game.ssd_lock.global_position, &"m2_lock", 0.24)
	verify(game.ssd_fastened, "One click auto-supports tail and closes M.2 lock")

	aim_and_click(m2.cover.global_position, &"pick_m2_cover", 0.28)
	aim_and_click(m2.seat_pose().origin, &"refit_m2_cover", 0.28)
	pick_driver()
	for s: Fasteners.Fastener in m2.screws:
		aim_and_drive(s.contact_point())
		verify(s.complete(), "Hold-LMB tightens refitted M.2 cover screw %d" % (s.index + 1))
	verify(m2.replaced(), "M.2 cover fully refitted and secured")
	park_driver()

	# 6) Motherboard into case (dual-hand) + batch-grab all 8 screws into backpack + place all 8 + tighten
	pick_and_install_part(&"board")
	var pile_pos: Vector3 = game.screw_piles[BoardScrew.DEFINITION_ID].global_position
	aim_and_click(pile_pos, &"pick_board_screw", 0.34)
	verify(desktop._bag_board_screws.size() == 8, "Single click batch-grabs all 8 motherboard screws into backpack")
	# Test returning 1 screw with G and re-grabbing it
	desktop.return_one_from_bag()
	verify(desktop._bag_board_screws.size() == 7, "G returns 1 motherboard screw from backpack to tray")
	aim_and_click(pile_pos, &"pick_board_screw", 0.34)
	verify(desktop._bag_board_screws.size() == 8, "Re-grabbing refills backpack to 8 motherboard screws")
	for hole_idx in game.screw_targets.size():
		aim_and_click(game.screw_targets[hole_idx].global_position, &"seat_board_screw_from_bag", 0.26)
		verify(game.occupied_screw_holes.has(hole_idx), "Seated board screw from backpack in hole %d" % (hole_idx + 1))
	verify(desktop._bag_board_screws.is_empty(), "Backpack is empty after seating all 8 board screws")
	pick_driver()
	for hole_idx in game.screw_targets.size():
		var screw: BoardScrew = game.occupied_screw_holes[hole_idx]
		var entry: Fasteners.Fastener = session.tools._board_entry(hole_idx, screw)
		aim_and_drive(entry.contact_point())
		verify(entry.complete(), "Tightened board screw in hole %d" % (hole_idx + 1))
	verify(game.precision_board_available(), "All 8 motherboard screws tightened")
	park_driver()

	# 7) Thermal paste (5 dots on CPU)
	aim_and_click(session.controls.paste_tool.global_position, &"pick_paste", 0.34)
	verify(session.controls.paste_in_hand(), "Picked up thermal paste syringe")
	var cpu_model: Node3D = game.slot_nodes[&"cpu"].model
	for i in session.controls.PASTE_SITES.size():
		var site_pos: Vector3 = cpu_model.to_global(session.controls.PASTE_SITES[i] + Vector3.UP * 0.0038)
		aim_and_click(site_pos, &"apply_paste", 0.20)
	verify(session.controls.paste_applied, "All 5 thermal paste dots applied via clicks")
	right_click_release()
	verify(not session.controls.paste_in_hand(), "Right-click returns paste syringe")

	# 8) AM5 cooler mounting kit swap (using backpack for stock screws, spacers & kit screws!)
	var cm: Node3D = session.controls.cooler_mount
	pick_driver()
	for s in cm._stock_screws:
		aim_and_drive(cm._board_pose(s).origin)
		verify(s.state == CoolerMount.State.LOOSE, "Loosened %s" % s.label)
	park_driver()
	# Batch-grab all 4 loosened stock screws into backpack, then park into tray slots
	aim_and_click(cm._stock_screws[0].model.global_position, &"bag_cooler_pieces", 0.24)
	verify(desktop._count_bag_cooler_kind(CoolerMount.Kind.STOCK_SCREW) == 4, "Batch-grabbed all 4 loosened stock screws into backpack")
	for i in 4:
		var slot_pos: Vector3 = cm._tray.to_global(cm._slot_point(CoolerMount.Kind.STOCK_SCREW, i))
		aim_and_click(slot_pos, &"park_cooler_from_bag", 0.30)
	verify(cm._all(cm._stock_screws, CoolerMount.State.TRAY), "Parked all 4 stock screws from backpack into tray")
	for i in cm._stock_rails.size():
		var r = cm._stock_rails[i]
		aim_and_click(r.model.global_position, &"pick_cooler_piece", 0.26)
		var slot_pos: Vector3 = cm._tray.to_global(cm._slot_point(r.kind, i))
		aim_and_click(slot_pos, &"park_cooler_piece", 0.30)
		verify(r.state == CoolerMount.State.TRAY, "Parked %s in tray" % r.label)
	# Batch-grab all 4 gray spacers into backpack, then seat all 4 holes
	aim_and_click(cm._spacers[0].model.global_position, &"bag_cooler_pieces", 0.28)
	verify(desktop._count_bag_cooler_kind(CoolerMount.Kind.SPACER) == 4, "Batch-grabbed all 4 AM5 spacers into backpack")
	for i in 4:
		var hole_pos: Vector3 = cm._board.to_global(cm._hole_position(i, 0.0))
		aim_and_click(hole_pos, &"place_cooler_from_bag", 0.24)
	verify(cm._all(cm._spacers, CoolerMount.State.ON_BOARD), "Placed all 4 spacers from backpack on board")
	for i in cm._bridges.size():
		var br = cm._bridges[i]
		aim_and_click(br.model.global_position, &"pick_cooler_piece", 0.28)
		aim_and_click(cm._board_pose(br).origin, &"place_cooler_piece", 0.26)
		verify(br.state == CoolerMount.State.ON_BOARD, "Placed %s on spacers" % br.label)
	# Batch-grab all 4 kit screws into backpack, then seat all 4 holes
	aim_and_click(cm._kit_screws[0].model.global_position, &"bag_cooler_pieces", 0.28)
	verify(desktop._count_bag_cooler_kind(CoolerMount.Kind.KIT_SCREW) == 4, "Batch-grabbed all 4 kit screws into backpack")
	for i in 4:
		var hole_pos: Vector3 = cm._board.to_global(cm._hole_position(i, CoolerMount.KIT_HEAD_Y))
		aim_and_click(hole_pos, &"place_cooler_from_bag", 0.24)
	verify(cm._all(cm._kit_screws, CoolerMount.State.ON_BOARD), "Seated all 4 kit screws from backpack")
	pick_driver()
	for ks in cm._kit_screws:
		aim_and_drive(cm._board_pose(ks).origin)
		verify(ks.state == CoolerMount.State.FIXED, "Tightened %s" % ks.label)
	verify(cm.ready_for_cooler(), "AM5 cooler mount kit fully installed")
	park_driver()

	# 9) Open PCIe latch -> install cooler, gpu, psu, fan + tighten all mount screws (including rear panel via preset 4!)
	aim_and_click(session.controls.gpu_latch_position(), &"pcie_clip", 0.28)
	verify(session.pcie_clip_open, "One click opens PCI_E1 retention latch")
	for id: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		pick_and_install_part(id)
	verify(not session.pcie_clip_open, "Installing GPU automatically closes PCI_E1 retention latch")
	pick_driver()
	# Cooler alternating screws
	var cooler_mounts: Array = session.tools.mount_fasteners[&"cooler"]
	for _pass in 4:
		for f: Fasteners.Fastener in cooler_mounts:
			if not f.complete():
				aim_and_drive(f.contact_point())
	verify(session.tools.secured(&"cooler"), "Alternating cooler screws tightened")
	# GPU bracket screw
	for f: Fasteners.Fastener in session.tools.mount_fasteners[&"gpu"]:
		aim_and_drive(f.contact_point())
	verify(session.tools.secured(&"gpu"), "GPU bracket screw tightened")
	# Rear panel screws (PSU + Fan) viewed from rear preset 4
	desktop.set_view_preset(3, true)
	for id: StringName in [&"psu", &"fan"]:
		for f: Fasteners.Fastener in session.tools.mount_fasteners[id]:
			aim_and_drive(f.contact_point())
		verify(session.tools.secured(id), "%s rear screws tightened" % id)
	park_driver()

	# 10) Connect all 6 cables
	desktop.set_view_preset(1, true)
	for id: StringName in game.CONNECTIONS:
		aim_and_click(game.cable_ports[id].start.global_position, &"pick_cable", 0.36)
		verify(session.cable_id == id, "Picked cable %s" % id)
		aim_and_click(game.cable_ports[id].end.global_position, &"connect_cable", 0.34)
		verify(game.connected.has(id), "Connected cable %s" % id)

	# 11) Power ON -> Successful POST -> Power OFF
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(game.powered and "自检通过" in game.status.text, "Completed PC passes simulated POST via mouse click")
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(not game.powered, "Power button shuts PC off")

	# 12) Unplug GPU power -> Shift+LMB loosen GPU screw -> auto two-hand GPU removal
	aim_and_click(game.cable_ports[&"gpu"].end.global_position, &"disconnect_cable", 0.34)
	verify(not game.connected.has(&"gpu"), "Disconnected GPU power cable")
	pick_driver()
	for f: Fasteners.Fastener in session.tools.mount_fasteners[&"gpu"]:
		aim_and_drive(f.contact_point(), false) # completed screw defaults to loosen!
	verify(session.tools.mount_clear(&"gpu"), "Loosened GPU bracket screw")
	park_driver()
	aim_and_click(session.controls.gpu_latch_position(), &"remove_gpu", 0.36)
	verify(not game.installed.has(&"gpu"), "Removed GPU via automatic two-hand choreography")

	# 13) Leaving precision mode restores orthogonal classic camera cleanly
	game.set_precision_mode(false)
	verify(not game.precision_enabled and game.fixed_camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "Leaving precision mode restores orthogonal camera")
	finish()
