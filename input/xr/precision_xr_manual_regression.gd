extends "res://tests/integration/precision_regression.gd"
## Replay actual tracker poses through the workbench, from an empty mat to delivery.
## Shared physical gestures (screws, clips, etc.) come from the precision regression.
const XRTest := preload("res://input/xr/precision_xr_regression.gd")
const XR := preload("res://input/xr/precision_xr.gd")
const Manual := preload("res://workbench/manual/assembly_manual.gd")

var adapter := XRTest.SimulatedXR.new()
var trackers: Array[XRControllerTracker] = []
var menu: Node3D
var training: RefCounted
var power_history: Array[bool] = []
var firmware_visible := false


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_precision_mode(true)
	session = game.precision
	training = game.manual_training
	for hand in XR.HAND_TRACKERS:
		var tracker := XRControllerTracker.new()
		tracker.name = hand
		XRServer.add_tracker(tracker)
		trackers.append(tracker)
	game.add_child(adapter)
	game.precision_xr = adapter
	adapter.attach(session)
	game.hud_canvas.hide()
	game.guide_display.set_headset(true)
	menu = adapter.find_child("WorkbenchMenu", true, false)
	for hand in 2:
		set_input(hand, PARKED)
	tick(4)
	check_immediate_alignment()
	menu_button(45)
	verify(shows("开始训练") and adapter.is_manual_menu_open(), "Holding the menu button opens the training entry inside the headset")
	check_text_layout()
	simple_select()
	verify(training.active and shows("第 01 步") and shows("本机配置工单"), "Select enrolls in the handbook and displays the first object")
	if failures == 0:
		check_selection()
	if failures == 0:
		assemble()
	if failures == 0:
		verify(shows("整机已交付") and power_history == [true, false, true], "The headset shows delivery after shutdown and the second successful boot")
		for number in range(1, 55):
			verify(training.step_done(number), "Delivered PC satisfies step %d" % number)
		simple_select()
		verify(not adapter.is_workbench_menu_open(), "Confirming delivery returns both controllers to the workbench")
	adapter.stop()
	game.precision_xr = null
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	print("XR manual regression: %d checks, %d failures; current step %d, delivery power %s" % [checks, failures, training.current_step(), power_history])
	quit(int(failures != 0))


func set_input(index: int, pose: Transform3D, buttons := 0, menu_down := false, select := false, tracked := true) -> void:
	var tracker := trackers[index]
	var confidence := XRTest.HIGH if tracked else XRTest.LOW
	tracker.set_pose(XR.GRIP_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_pose(XR.AIM_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_input(XR.TRIGGER, 0.90 if buttons & Buttons.PRESS else (0.50 if buttons & Buttons.PINCH else 0.0))
	tracker.set_input(XR.SQUEEZE, 1.0 if buttons & Buttons.GRIP else 0.0)
	tracker.set_input(XR.SIMPLE_SELECT, select)
	tracker.set_input(XR.WORKBENCH_MENU, menu_down)


func tick(frames := 1) -> void:
	for i in frames:
		adapter.clock_ms += 17
		game._physics_process(STEP)


func frame(left := PARKED, left_buttons := 0, right := PARKED, right_buttons := 0, left_tracked := true, right_tracked := true) -> void:
	set_input(0, left, left_buttons, false, false, left_tracked)
	set_input(1, right, right_buttons, false, false, right_tracked)
	tick()


func menu_button(frames := 1, hand := 0) -> void:
	set_input(hand, PARKED, 0, true)
	tick(frames)
	set_input(hand, PARKED)
	tick()


func simple_select(pose := PARKED, hand := 0) -> void:
	set_input(hand, pose, 0, false, true)
	tick()
	set_input(hand, pose)
	tick()


func shows(text: String) -> bool:
	for label: Label3D in menu.find_children("*", "Label3D", true, false):
		if label.is_visible_in_tree() and text in label.text:
			return true
	return false


func cycle_to(text: String) -> bool:
	for i in 32:
		if shows(text):
			return true
		menu_button()
	verify(false, "A controller can reach visible choice %s" % text)
	return false


func text_height(label: Label3D, text: String) -> float:
	var breaks := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var measured := label.font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, label.width, label.font_size, -1, breaks)
	return measured.y * label.pixel_size


func check_text_layout() -> void:
	var heading: Label3D = menu._title
	var detail: Label3D = menu._detail
	var context: Label3D = menu._context
	for step: Dictionary in Manual.STEPS:
		verify(text_height(heading, step.title) < heading.position.y - detail.position.y, "Headset heading fits above its instructions: %s" % step.title)
		verify(text_height(detail, step.detail) < detail.position.y - context.position.y, "Headset instructions fit above selection: %s" % step.title)


func check_immediate_alignment() -> void:
	var head := XRPositionalTracker.new()
	head.type = XRServer.TRACKER_HEAD
	head.name = &"head"
	XRServer.add_tracker(head)
	head.set_pose(&"default", Transform3D(Basis.IDENTITY, Vector3.UP * 1.65), Vector3.ZERO, Vector3.ZERO, XRTest.HIGH)
	set_input(0, PARKED, 0, true)
	tick(3)
	set_input(1, PARKED, Buttons.PRESS)
	tick()
	verify(not menu.visible and adapter._recenter_requested, "Opposite-hand trigger confirms alignment while the menu button is still down")
	set_input(0, PARKED)
	set_input(1, PARKED)
	tick(6)
	XRServer.remove_tracker(head)


func check_selection() -> void:
	simple_select()
	verify(shows("已选对象") and shows("目标 1/"), "An object selection opens the target list")
	menu_button()
	verify(shows("包装材料格"), "A short menu press highlights the next target")
	simple_select()
	verify(training.current_step() == 1 and shows(game.status.text), "A wrong placement leaves the selected object and explains the mismatch in the headset")
	menu_button()
	verify(shows("返回重新选择对象"), "Target list has a way back to object selection")
	simple_select()
	menu_button(45, 1)
	verify(not adapter.is_manual_menu_open(), "Either hand can close the manual with a long hold")
	menu_button(45, 1)
	verify(shows("本机配置工单"), "Opening again resumes the same training step")


func station(number: int) -> void:
	if failures != 0:
		return
	verify(training.current_step() == number, "Workbench requests station %d in training order" % number)
	if not adapter.is_manual_menu_open():
		menu_button(45)
	for placement in 40:
		if training.step_done(number) or not training.can_act(number) or failures != 0:
			return
		if number == 53 and shows("内存 32 GB · DIMMA2 + DIMMB2") and shows("M.2_1 ·") and shows("CPU_FAN1 / SYS_FAN1"):
			firmware_visible = true
		var choices: Dictionary = training.options(number)
		var recognized := false
		for s in choices.sources.size():
			if shows("已选对象"):
				if not cycle_to("返回重新选择对象"):
					return
				simple_select()
			if not cycle_to("对象 %d/%d   %s" % [s + 1, choices.sources.size(), choices.sources[s].label]):
				return
			simple_select()
			for t in choices.targets.size():
				if not cycle_to("目标 %d/%d   %s" % [t + 1, choices.targets.size(), choices.targets[t].label]):
					return
				simple_select()
				if number == 54 and power_history.back() != game.powered:
					power_history.append(game.powered)
				recognized = training.step_done(number) or choices != training.options(number)
				if recognized:
					break
			if recognized:
				break
		verify(recognized, "Step %d accepts the indicated assembly objects using controller input" % number)
	verify(training.step_done(number), "Station %d completes within its placement budget" % number)


func inspect_world(number: int) -> void:
	if not adapter.is_manual_menu_open():
		menu_button(45)
	verify(training.current_step() == number and shows("对象 1/"), "Inspection %d shows identifiable objects" % number)
	menu_button()
	verify(shows("对象 2/"), "The tracked controller can browse the inspection objects")
	simple_select()
	var mark := adapter.find_child("InspectionMark", true, false) as Label3D
	var target: Vector3 = training.inspection_target(number)
	verify(not menu.visible and mark.is_visible_in_tree() and mark.global_position.distance_to(target) < 0.10, "Inspection leaves a world-space label next to the real part")
	simple_select()
	verify(training.current_step() == number and mark.is_visible_in_tree(), "A press aimed away from the indicated part leaves the inspection pending")
	var pointing := Transform3D(Basis.IDENTITY, target + Vector3.BACK * 0.40)
	simple_select(pointing)
	verify(training.step_done(number) and not mark.is_visible_in_tree(), "Pointing at the physical target confirms inspection %d" % number)


func assemble() -> void:
	station(1)
	if not cycle_to("暂停训练，返回工作台"):
		return
	simple_select()
	verify(not training.active and training.procedures.complete(1) and not adapter.is_workbench_menu_open(), "Pausing from the headset saves the inventory and releases the workbench")
	menu_button(45)
	simple_select()
	verify(training.current_step() == 2 and shows("第 02 步"), "The headset resumes at the saved step")
	for number in range(2, 7):
		station(number)
	if failures != 0:
		return
	inspect_world(7)
	menu_button(45)
	verify(shows("第 08 步"), "The manual resumes at the first live assembly step")
	var at := palm(session.controls.lever_tip())
	set_input(0, at, Buttons.PRESS)
	tick(3)
	verify(not menu.visible and not game.cpu_latch_open and session.hands[0].frozen, "Returning to the bench consumes the confirming trigger until release")
	frame()
	var unhook: Vector3 = -game.latch_target.global_basis.x * 0.005
	var lift: Vector3 = game.latch_target.global_basis.y * 0.018
	frame(at, Buttons.PINCH)
	frame(at.translated(unhook), Buttons.PINCH)
	frame(at.translated(unhook + lift), Buttons.PINCH)
	frame()
	grab_part(&"cpu", Buttons.PINCH)
	move_part(&"cpu", approach(&"cpu"), Buttons.PINCH)
	move_part(&"cpu", mount_pose(&"cpu"), Buttons.PINCH)
	frame(contact_pose(&"cpu", mount_pose(&"cpu"), 0))
	at = palm(session.controls.lever_tip())
	frame(at, Buttons.PINCH)
	frame(at.translated(Vector3.DOWN * 0.016), Buttons.PINCH)
	frame()
	verify(training.current_step() == 12, "The real XR hand seats the CPU and closes the latch")
	if failures != 0:
		return
	for id: StringName in [&"ram_a", &"ram_b"]:
		for i in 2:
			var clip: Node3D = session.controls.clips[id][0][i]
			at = palm(session.controls.clip_tip_position(id, 0, i))
			frame(at, Buttons.PRESS)
			frame(at.translated(clip.global_basis.z * float(clip.get_meta(&"side")) * 0.008), Buttons.PRESS)
			frame()
		fit_dual(id, true)
	check_m2()
	if failures != 0:
		return
	inspect_world(19)
	check_board()
	if failures != 0:
		return
	inspect_world(24)
	check_cooler_kit()
	station(28)
	if failures != 0:
		return
	simple_select()
	frame(palm(session.controls.paste_tool.global_position), Buttons.GRIP)
	for site: Vector3 in session.controls.PASTE_SITES:
		at = palm(mount_pose(&"cpu") * site + Vector3.UP * 0.048)
		frame(at, Buttons.GRIP)
		frame(at, Buttons.GRIP | Buttons.PRESS)
	frame()
	fit_dual(&"cooler", false)
	secure(&"cooler")
	station(32)
	if failures != 0:
		return
	simple_select()
	fit_dual(&"psu", false)
	secure(&"psu")
	grab_part(&"fan", Buttons.GRIP)
	move_part(&"fan", approach(&"fan"), Buttons.GRIP)
	move_part(&"fan", mount_pose(&"fan"), Buttons.GRIP)
	frame()
	secure(&"fan")
	station(36)
	if failures != 0:
		return
	verify(training.current_step() == 36 and not training.can_act(36) and shows("返回工作台操作"), "The opened rear slot hands off to the actual PCIe latch before step 37")
	simple_select()
	at = palm(session.controls.gpu_latch_position())
	frame(at, Buttons.PRESS)
	frame(at.translated(Vector3.DOWN * 0.005), Buttons.PRESS)
	frame()
	fit_dual(&"gpu", true)
	secure(&"gpu")
	for id: StringName in [&"board", &"cpu_1", &"cpu_2", &"gpu", &"cpu_fan", &"rear_fan"]:
		grab_cable(id)
		connect_cable(id)
	for number: int in [45, 46, 47, 48, 49, 50, 52]:
		station(number)
	if failures != 0:
		return
	simple_select()
	push_power()
	verify(game.powered and training.current_step() == 53, "Physical case power button reaches POST on the assembled PC")
	power_history.append(game.powered)
	station(53)
	verify(firmware_visible, "After entering UEFI the headset shows the assembled system's real memory, storage and fan readout")
	station(54)


func secure(id: StringName) -> void:
	grab_driver()
	var passes := 3 if id == &"cooler" else 1
	for turn in range(1, passes + 1):
		for screw: Fasteners.Fastener in session.tools.mount_fasteners[id]:
			drive_to_depth(screw, screw.travel * turn / float(passes))
	frame()
	verify(session.tools.secured(id), "Controller screwdriver tightens the %s mount" % id)
