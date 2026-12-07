extends SceneTree
## End-to-end keyboard & mouse regression for Desktop Precision Mode.
## Run with: Godot --headless --path . --script res://tests/integration/precision_full_desktop_regression.gd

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
		var st: String = game.status.text if is_instance_valid(game) and is_instance_valid(game.get("status")) else ""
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


func send_key_edge(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	root.push_input(event, true)


func send_key(key: Key) -> void:
	send_key_edge(key, true)
	send_key_edge(key, false)


func send_mouse_button(at: Vector2, button: MouseButton, pressed: bool, shift := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button
	event.pressed = pressed
	event.shift_pressed = shift
	root.push_input(event, true)


func aim_and_click(world_pos: Vector3, expected_kind: StringName = &"", focus_dist := 0.34, shift := false, hover_frames := 2) -> void:
	desktop.orbit.focus_point(world_pos, focus_dist)
	desktop.orbit.snap_to_goal()
	var cam: Camera3D = game.fixed_camera
	var screen_pt := cam.unproject_position(world_pos)
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pt
	motion.global_position = screen_pt
	root.push_input(motion, true)
	tick(hover_frames)
	if expected_kind != &"":
		verify(desktop._hover.get("kind") == expected_kind, "Hover detects %s (got %s)" % [expected_kind, desktop._hover.get("kind", &"none")])
	send_mouse_button(screen_pt, MOUSE_BUTTON_LEFT, true, shift)
	send_mouse_button(screen_pt, MOUSE_BUTTON_LEFT, false, shift)
	wait_idle()


func click_in_current_view(at: Vector3) -> void:
	var cursor: Vector2 = game.fixed_camera.unproject_position(at)
	var motion := InputEventMouseMotion.new()
	motion.position = cursor
	motion.global_position = cursor
	root.push_input(motion, true)
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)


func aim_and_drive(world_pos: Vector3, shift := false, max_frames := 150) -> void:
	desktop.orbit.focus_point(world_pos, 0.28)
	desktop.orbit.snap_to_goal()
	var cam: Camera3D = game.fixed_camera
	var screen_pt := cam.unproject_position(world_pos)
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pt
	motion.global_position = screen_pt
	root.push_input(motion, true)
	tick(2)
	verify(desktop._hover.get("kind") == &"drive_screw", "Hover detects drive_screw (got %s)" % desktop._hover.get("kind", &"none"))
	send_mouse_button(screen_pt, MOUSE_BUTTON_LEFT, true, shift)
	var n := 0
	while session.tools.driver_stop_reason == &"" and n < max_frames:
		tick(1)
		n += 1
	verify(session.tools.driver_stop_reason in [&"tight", &"loose", &"alternate"], "Driver stops at a mechanical limit (%s)" % session.tools.driver_stop_reason)
	send_mouse_button(screen_pt, MOUSE_BUTTON_LEFT, false, shift)
	tick(2)


func right_click_release() -> void:
	var pt := Vector2(300, 300)
	send_mouse_button(pt, MOUSE_BUTTON_RIGHT, true)
	send_mouse_button(pt, MOUSE_BUTTON_RIGHT, false)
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
	var dst: Node3D = game.slot_nodes[id].model
	aim_and_click(dst.global_position, &"install_part", 0.48)
	verify(game.installed.has(id), "Installed part %s via mouse" % id)


func run() -> void:
	open_workbench()
	if failures == 0:
		verify(assemble_desktop_pc(true), "Reached the complete internal assembly")
	if failures:
		finish()
		return
	await check_free_assembly_repair()
	finish()


func open_workbench() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	verify(game.get("training_ready") == true and game.get("precision_xr") == null, "Normal desktop boot")
	if failures:
		return
	session = game.precision
	desktop = game.precision_desktop


func assemble_desktop_pc(check_training_hints: bool) -> bool:
	# 2) Standoff (auto-screwing 2 full turns)
	pick_and_install_part(&"standoff")

	# 3) Bench motherboard: AM5 latch -> CPU -> close latch
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	verify(game.cpu_latch_open, "One click opens AM5 CPU latch")
	pick_and_install_part(&"cpu")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	verify(not game.cpu_latch_open, "One click closes AM5 CPU latch")

	# Two clicks in the normal overview, with both latches still shut. The
	# second click comes during pickup and lands near an end of the slot.
	desktop.set_view_preset(0, true)
	for id: StringName in [&"ram_a", &"ram_b"]:
		var source: Node3D = game.source_nodes[id].model
		var slot: Node3D = game.slot_nodes[id].model
		click_in_current_view(source.global_position)
		tick(2)
		verify(session.part_id == id, "Overview click selects %s" % id)
		if check_training_hints:
			game.refresh_work_order()
			verify(game.work_order.target.is_equal_approx(slot.global_position), "Held DIMM guidance points at its slot")
		else:
			verify(desktop.readout() == "手持：%s" % game.parts[id].label, "Assessment readout names only the held DIMM")
			verify(not desktop._dimm_slot_guide.is_visible_in_tree() and not desktop._part_dest_guide.is_visible_in_tree(), "Assessment hides screen-space destination badges")
			verify(not desktop._hover_marker.is_visible_in_tree() and not desktop._target_markers.any(func(marker): return marker.is_visible_in_tree()), "Assessment hides hover and destination rings")
		var along_slot := -0.047 if id == &"ram_a" else 0.047
		click_in_current_view(slot.to_global(Vector3(0, 0, along_slot)))
		wait_idle()
		verify(game.installed.has(id) and game.dimm_recognized(id), "Two overview clicks seat and lock %s" % id)
		if failures:
			return false

	# 5) M.2 Cover loosen -> lift & park -> peel blue film -> SSD 25 deg -> auto two-hand lock -> refit cover & tighten
	var m2: Node3D = session.controls.m2_cover
	if check_training_hints:
		aim_and_click(m2.liner_tab.global_position, &"blocked", 0.24)
		verify("螺钉" in game.status.text and not m2.liner_peeled, "Factory cover explains the screw prerequisite instead of starting a peel")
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
	if check_training_hints:
		aim_and_click(m2.cover.global_position, &"pick_m2_cover", 0.28)
		aim_and_click(m2.seat_pose().origin, &"blocked", 0.28)
		verify(m2.is_held() and "固态硬盘" in game.status.text, "Premature refit explains the missing SSD and keeps the cover held")
		aim_and_click(m2.tray_pose().origin, &"park_m2_cover", 0.30)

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

	# 6) Carry the motherboard, collect its nine screws, seat and tighten each one.
	pick_and_install_part(&"board")
	var pile_pos: Vector3 = game.screw_piles[BoardScrew.DEFINITION_ID].global_position
	aim_and_click(pile_pos, &"pick_board_screw", 0.34)
	verify(desktop._bag_board_screws.size() == 9, "Single click collects all nine motherboard screws")
	# Test returning 1 screw with G and re-grabbing it
	send_key(KEY_G)
	verify(desktop._bag_board_screws.size() == 8, "G returns one motherboard screw to the tray")
	aim_and_click(pile_pos, &"pick_board_screw", 0.34)
	verify(desktop._bag_board_screws.size() == 9, "Re-grabbing restores the ninth motherboard screw")
	for hole_idx in game.screw_targets.size():
		aim_and_click(game.screw_targets[hole_idx].global_position, &"seat_board_screw_from_bag", 0.26)
		verify(game.occupied_screw_holes.has(hole_idx), "Seated board screw from backpack in hole %d" % (hole_idx + 1))
	verify(desktop._bag_board_screws.is_empty(), "Backpack is empty after seating all nine board screws")
	pick_driver()
	for hole_idx in game.screw_targets.size():
		var screw: BoardScrew = game.occupied_screw_holes[hole_idx]
		var entry: Fasteners.Fastener = session.tools._board_entry(hole_idx, screw)
		aim_and_drive(entry.contact_point())
		verify(entry.complete(), "Tightened board screw in hole %d" % (hole_idx + 1))
	verify(game.precision_board_available(), "All nine motherboard screws tightened")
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
		aim_and_drive(s.fastener.contact_point())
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
		aim_and_drive(ks.fastener.contact_point())
		verify(ks.state == CoolerMount.State.FIXED, "Tightened %s" % ks.label)
	verify(cm.ready_for_cooler(), "AM5 cooler mount kit fully installed")
	park_driver()

	# Remove the center NF-A15 fan to expose the real SecuFirm2 spring screws, tighten alternatingly, then refit the fan.
	pick_and_install_part(&"cooler")
	aim_and_click(game.cooler_center_fan.global_position, &"toggle_cooler_fan", 0.36)
	verify(game.cooler_fan_removed, "Removed center NF-A15 fan to expose the SecuFirm2 bridge screws")
	pick_driver()
	var cooler_mounts: Array = session.tools.mount_fasteners[&"cooler"]
	for _pass in 4:
		for f: Fasteners.Fastener in cooler_mounts:
			if not f.complete():
				aim_and_drive(f.contact_point())
	verify(session.tools.secured(&"cooler"), "Alternating cooler screws tightened")
	park_driver()
	aim_and_click(game.cooler_center_fan.global_position, &"toggle_cooler_fan", 0.36)
	verify(not game.cooler_fan_removed, "Refitted center NF-A15 fan between the twin towers")
	aim_and_click(session.controls.gpu_latch_position(), &"pcie_clip", 0.28)
	verify(session.pcie_clip_open, "One click opens PCI_E1 retention latch")
	for id: StringName in [&"gpu", &"psu", &"fan"]:
		pick_and_install_part(id)
	verify(not session.pcie_clip_open, "Installing GPU automatically closes PCI_E1 retention latch")
	pick_driver()
	# GPU bracket screw
	for f: Fasteners.Fastener in session.tools.mount_fasteners[&"gpu"]:
		aim_and_drive(f.contact_point())
	verify(session.tools.secured(&"gpu"), "GPU bracket screw tightened")
	# Rear panel screws (PSU + Fan) viewed from rear preset 4
	send_key(KEY_4)
	for id: StringName in [&"psu", &"fan"]:
		for f: Fasteners.Fastener in session.tools.mount_fasteners[id]:
			aim_and_drive(f.contact_point())
		verify(session.tools.secured(id), "%s rear screws tightened" % id)
	park_driver()

	# 10) Connect all 6 cables
	send_key(KEY_2)
	for id: StringName in game.CONNECTIONS:
		aim_and_click(game.cable_ports[id].start.global_position, &"pick_cable", 0.36)
		verify(session.cable_id == id, "Picked cable %s" % id)
		aim_and_click(game.cable_ports[id].end.global_position, &"connect_cable", 0.34)
		verify(game.connected.has(id), "Connected cable %s" % id)
	return failures == 0


func check_free_assembly_repair() -> void:
	# Leave only the front switch unplugged, then diagnose it on this same PC.
	await check_power_wiring()
	if failures:
		return
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(game.powered and game.post_passed() and "自检通过" in game.status.text, "Pressing the case button starts the repaired PC")
	var fan: Node3D = game.cooling_rotors[&"cpu_fan"]
	var stopped := fan.basis
	game._physics_process(STEP)
	verify(not fan.basis.is_equal_approx(stopped), "The CPU fan turns after the repaired switch starts the PC")
	verify_firmware_screen()
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(not game.powered, "Power button shuts PC off")

	await open_reference(52)
	connect_external(&"psu_switch", &"switch_o")
	send_key(KEY_F5)
	# Remove the GPU with the PSU off and preserve the rest of the build.
	aim_and_click(game.cable_ports[&"gpu"].end.global_position, &"disconnect_cable", 0.34)
	verify(not game.connected.has(&"gpu"), "Disconnected GPU power cable")
	pick_driver()
	for f: Fasteners.Fastener in session.tools.mount_fasteners[&"gpu"]:
		aim_and_drive(f.contact_point(), false) # completed screw defaults to loosen!
	verify(session.tools.mount_clear(&"gpu"), "Loosened GPU bracket screw")
	park_driver()
	aim_and_click(session.controls.gpu_latch_position(), &"remove_gpu", 0.36)
	verify(not game.installed.has(&"gpu"), "Removed GPU via automatic two-hand choreography")
	var ports: RefCounted = game.manual_training.procedures
	verify(not ports.has_placement(52, &"video_cable", &"gpu_dp"), "GPU removal unplugs its DisplayPort cable")
	verify(ports.has_placement(52, &"ac_cord", &"psu_ac") and ports.has_placement(52, &"monitor", &"monitor_dp_input") and ports.has_placement(52, &"keyboard", &"rear_usb"), "GPU removal preserves monitor input, keyboard and AC cord")
	await verify_restart()


func open_reference(page: int) -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await process_frame
	var pages: ItemList = game.manual_panel.find_child("StepIndex", true, false)
	verify(pages.is_visible_in_tree(), "F5 opens the manual step index")
	if not pages.is_visible_in_tree():
		return
	pages.grab_focus()
	var current := pages.get_selected_items()[0] + 1
	for step in absi(page - current):
		send_key(KEY_DOWN if page > current else KEY_UP)
	verify(pages.is_selected(page - 1), "Manual navigates to page %d (selected %s)" % [page, pages.get_selected_items()])


func choose_option(menu: OptionButton, id: StringName) -> void:
	var index := -1
	for i in range(1, menu.item_count):
		if menu.get_item_metadata(i) == id:
			index = i
			break
	verify(index >= 0 and menu.is_visible_in_tree(), "Manual offers %s in %s" % [id, menu.name])
	if index < 0 or not menu.is_visible_in_tree():
		return
	menu.grab_focus()
	send_key(KEY_SPACE)
	var popup := menu.get_popup()
	verify(popup.visible, "Keyboard opens %s options" % menu.name)
	if not popup.visible:
		return
	for i in menu.item_count:
		if popup.get_focused_item() == index:
			break
		send_key(KEY_DOWN)
	send_key(KEY_ENTER)
	verify(menu.get_selected_metadata() == id, "Keyboard selects %s in %s" % [id, menu.name])


func activate_manual_action() -> void:
	var action: Button = game.manual_panel.find_child("StepAction", true, false)
	verify(action.is_visible_in_tree() and not action.disabled, "Manual action is available")
	if action.is_visible_in_tree() and not action.disabled:
		action.grab_focus()
		send_key(KEY_SPACE)


func connect_external(source: StringName, target: StringName) -> void:
	choose_option(game.manual_panel.find_child("Source", true, false), source)
	choose_option(game.manual_panel.find_child("Target", true, false), target)
	activate_manual_action()
	var connected: bool = game.manual_training.procedures.has_placement(52, source, target)
	if target == &"switch_o":
		connected = not game.mains_on()
	verify(connected, "Page 52 applies %s to %s" % [source, target])


func click_front_panel_contact(id: StringName) -> void:
	var station: Node3D = game.front_io
	for hit: Dictionary in station._hits:
		if hit.id != id:
			continue
		var box: AABB = hit.box
		var screen_pos: Vector2 = game.fixed_camera.unproject_position(station.to_global(box.get_center()))
		send_mouse_button(screen_pos, MOUSE_BUTTON_LEFT, true)
		send_mouse_button(screen_pos, MOUSE_BUTTON_LEFT, false)
		return
	verify(false, "Wiring station exposes %s" % id)


func check_power_wiring() -> void:
	await open_reference(52)
	var connections := {
		&"video_cable": &"gpu_dp", &"monitor": &"monitor_dp_input",
		&"keyboard": &"rear_usb", &"ac_cord": &"psu_ac", &"psu_switch": &"switch_i",
	}
	for source: StringName in connections:
		if failures:
			return
		connect_external(source, connections[source])
	send_key(KEY_F5)
	verify(not game.manual_training.active and game.missing_for_post(false).is_empty(), "All parts, fasteners and internal cables complete in free assembly")
	verify(game.mains_on() and not game.power_switch_connected(), "AC is on and only the case switch lead is missing")
	var fan: Node3D = game.cooling_rotors[&"cpu_fan"]
	var before := fan.basis
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	game._physics_process(STEP)
	verify(not game.powered and fan.basis.is_equal_approx(before), "Missing POWER SW leaves the CPU fan stopped")
	verify("电源灯未亮" in game.status.text and game.guide_display._screen_readout.text == "无信号", "Case button produces no power light or monitor signal")
	await open_reference(52)
	connect_external(&"psu_switch", &"switch_o")
	await open_reference(45)
	activate_manual_action()
	verify(not game.manual_panel.opened() and game.front_io.is_active(), "Page 45 opens the 3D wiring station with the PSU off")
	desktop.orbit.snap_to_goal()
	click_front_panel_contact(&"power_sw")
	click_front_panel_contact(&"jfp1_power")
	verify(game.power_switch_connected() and not game.front_io.is_active(), "Mouse seats POWER SW on JFP1 and closes the wiring station")
	await open_reference(52)
	connect_external(&"psu_switch", &"switch_i")
	send_key(KEY_F5)
	verify(game.mains_on() and not game.powered, "Restoring AC waits for a fresh case-button press")


func verify_firmware_screen() -> void:
	var readout: String = game.manual_training.firmware_readout()
	for expected in ["Ryzen 7 7700X", "32 GB", "DIMMA2 + DIMMB2", "990 PRO 2 TB"]:
		verify(expected in readout, "Firmware identifies %s in the assembled PC" % expected)
	var screen: Label3D = game.guide_display._screen_readout
	verify(screen.is_visible_in_tree() and screen.text == readout, "Workbench monitor displays the detected hardware")


func verify_restart() -> void:
	pick_and_install_part(&"gpu")
	pick_driver()
	for fastener: Fasteners.Fastener in session.tools.mount_fasteners[&"gpu"]:
		aim_and_drive(fastener.contact_point())
	park_driver()
	var gpu: Dictionary = game.cable_ports[&"gpu"]
	aim_and_click(gpu.start.global_position, &"pick_cable", 0.36)
	aim_and_click(gpu.end.global_position, &"connect_cable", 0.34)
	await open_reference(52)
	connect_external(&"video_cable", &"gpu_dp")
	connect_external(&"psu_switch", &"switch_i")
	send_key(KEY_F5)
	aim_and_click(game.power_light.global_position, &"power", 0.34)
	verify(game.powered and game.display_has_signal(), "Second POST after GPU removal, refit and DP reconnection")
	verify_firmware_screen()
	send_key_edge(KEY_R, true)
	for frame in ceili(game.RESET_HOLD_SECONDS / STEP):
		game._physics_process(STEP)
	send_key_edge(KEY_R, false)
	verify(game.installed.is_empty() and game.connected.is_empty() and not game.powered and session.item == null, "Reset after POST and GPU refit")
