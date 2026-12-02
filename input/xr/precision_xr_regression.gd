extends SceneTree
## Synthetic OpenXR controller poses and buttons drive the real workbench physics loop.
const XRAdapter := preload("res://input/xr/precision_xr.gd")
const Profiles := preload("res://assembly/precision_profiles.gd")
const STEP := 1.0 / 60.0
const PARK := Transform3D(Basis.IDENTITY, Vector3(-2, 1.4, 1.4))
const HIGH := XRPose.XR_TRACKING_CONFIDENCE_HIGH
const LOW := XRPose.XR_TRACKING_CONFIDENCE_LOW

class SimulatedXR extends XRAdapter:
	var focused := true
	var clock_ms := 1000

	func attach(session: Node3D) -> void:
		_session = session
		contact_offset = Vector3.ZERO
		_create_rig(Vector3.ZERO)

	func _has_input_focus() -> bool:
		return focused

	func _now_msec() -> int:
		return clock_ms

var game: Node3D
var session: Node3D
var adapter := SimulatedXR.new()
var trackers: Array[XRControllerTracker] = []
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_precision_mode(true)
	session = game.precision
	for hand in XRAdapter.HAND_TRACKERS:
		var tracker := XRControllerTracker.new()
		tracker.name = hand
		XRServer.add_tracker(tracker)
		trackers.append(tracker)
	game.add_child(adapter)
	game.precision_xr = adapter
	adapter.attach(session)
	for hand in 2:
		input(hand, PARK)
	tick(4)
	check_single_hand(0)
	check_single_hand(1)
	check_focus_loss()
	check_driver()
	check_dual_assembly()
	check_cable()
	check_profiles()
	check_menu()
	adapter.stop()
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	print("XR regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func input(index: int, pose: Transform3D, trigger := 0.0, squeeze := 0.0, confidence := HIGH, menu := false, select := false) -> void:
	var tracker := trackers[index]
	tracker.set_pose(XRAdapter.GRIP_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_pose(XRAdapter.AIM_POSE, pose, Vector3.ZERO, Vector3.ZERO, confidence)
	tracker.set_input(XRAdapter.TRIGGER, trigger)
	tracker.set_input(XRAdapter.SQUEEZE, squeeze)
	tracker.set_input(XRAdapter.SIMPLE_SELECT, select)
	tracker.set_input(&"workbench_menu", menu)

func tick(frames := 1) -> void:
	for frame in frames:
		adapter.clock_ms += 17
		adapter.sample()
		session.update_hands(STEP)

func verify(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)

func check_focus_loss() -> void:
	var source: Node3D = game.source_nodes[&"cpu"].model
	var spec := Profiles.part(&"cpu", game.parts[&"cpu"].size)
	var at_source := Transform3D(Basis.IDENTITY, source.global_transform * spec.pads[0])
	input(0, at_source, 0.6)
	tick()
	input(1, PARK, 0.0, 0.0, HIGH, true)
	tick()
	var menu: Node3D = adapter.find_child("WorkbenchMenu", true, false)
	verify(session.primary == 0 and menu.visible, "Opening the menu preserves held parts")
	adapter.focused = false
	tick()
	verify(session.item == null and source.visible and not session.shown_hands[0].visible and not menu.visible, "Lost focus immediately closes the menu and releases what was held")
	adapter.focused = true
	tick(4)
	verify(session.item == null and not menu.visible, "Holding both buttons through focus change produces no new action")
	input(1, PARK)
	input(0, at_source)
	tick()
	input(0, at_source, 0.6)
	tick()
	verify(session.primary == 0, "A fresh pinch after focus recovery can pick up the CPU")
	input(0, PARK)
	tick(4)

func check_driver() -> void:
	var tool: Node3D = session.tools
	var screw: RefCounted = session.controls.m2_cover.screws[0]
	input(1, tool.driver.global_transform, 0.0, 1.0)
	tick()
	verify(tool.driver_hand == 1, "Right hand grips the real screwdriver")
	var basis := Basis(Vector3.RIGHT, -PI * 0.5)
	var tip: Vector3 = screw.contact_point()
	var pose := Transform3D(basis, tip - basis * tool.DRIVER_TIP_OFFSET)
	input(1, pose, 1.0, 1.0)
	tick(2)
	var depth_before: float = screw.depth
	pose.basis = basis.rotated(Vector3.UP, 0.22)
	input(1, pose, 1.0, 1.0, LOW)
	tick(4)
	verify(is_equal_approx(screw.depth, depth_before) and tool.driver.global_basis.is_equal_approx(basis) and tool.driver_hand == 1, "Lost wrist rotation freezes the driver and screw depth")
	input(1, pose, 1.0, 1.0)
	tick(4)
	verify(is_equal_approx(screw.depth, depth_before), "The unobserved twist is not counted on recovery")
	pose.basis = basis.rotated(Vector3.UP, 0.47)
	input(1, pose, 1.0, 1.0)
	tick()
	verify(screw.depth < depth_before - 0.000001, "The next observed twist loosens the same screw")
	input(1, pose, 1.0, 1.0, LOW)
	tick(20)
	verify(tool.driver_hand < 0 and tool.driver.global_transform.is_equal_approx(tool.driver_rest), "Sustained loss returns the driver normally")
	input(1, PARK)
	tick(4)

func check_dual_assembly() -> void:
	var id := &"ram_a"
	for end_index in 2:
		session.set_ram_clip_open(id, end_index, true)
	var source: Node3D = game.source_nodes[id].model
	var mount: Transform3D = game.slot_nodes[id].model.global_transform
	var spec := Profiles.part(id, game.parts[id].size)
	for index in 2:
		input(index, Transform3D(source.global_basis, source.global_transform * spec.pads[index]), 0.0, 1.0)
		tick()
	verify(session.part_id == id and session.primary == 0 and session.secondary == 1, "Both hands own opposite DIMM grip pads")
	if session.part_id != id:
		return
	var entry := mount.translated(Vector3.UP * (float(spec.travel) + 0.005))
	for index in 2:
		input(index, Transform3D(entry.basis, entry * spec.pads[index]), 0.0, 1.0)
	tick()
	verify(session.guide_entered, "Two tracked hands put the DIMM in its guide")
	var frozen: Transform3D = session.item.global_transform
	for lost in [1, 0]:
		for index in 2:
			input(index, Transform3D(mount.basis, mount * spec.pads[index]), 1.0, 1.0, LOW if lost == index else HIGH)
		tick(4)
		verify(not game.installed.has(id) and session.item.global_transform.is_equal_approx(frozen), "A lost hand %d prevents two-hand seating even when the other presses" % lost)
		input(1 - lost, PARK, 0.0, 0.0, LOW)
		tick()
		verify(session.primary == 0 and session.secondary == 1 and session.shown_hands[0].visible and session.shown_hands[1].visible and session.item.global_transform.is_equal_approx(frozen), "Both pad contacts and the DIMM hold when both controllers drop together")
		for index in 2:
			input(index, Transform3D(entry.basis, entry * spec.pads[index]), 0.0, 1.0)
		tick(4)
	for index in 2:
		input(index, Transform3D(mount.basis, mount * spec.pads[index]), 1.0, 1.0)
	tick()
	verify(game.installed.has(id), "Reliable two-hand motion seats the original DIMM")
	for index in 2:
		input(index, PARK)
	tick(4)

func check_cable() -> void:
	var id := &"board"
	game.finish_precision_install(&"psu")
	game.finish_precision_install(&"standoff")
	game.finish_precision_install(&"board")
	var ports: Dictionary = game.cable_ports[id]
	var down := Basis(Vector3.RIGHT, -PI * 0.5)
	input(0, Transform3D(down, ports.start.global_position), 0.6)
	tick()
	verify(session.cable_id == id, "Controller pinches ATX cable")
	if session.cable_id != id:
		return
	var at_port := Transform3D(down, ports.end.global_position)
	input(0, at_port.translated(Vector3.UP * 0.012), 0.6)
	tick()
	verify(session.guide_entered, "ATX plug enters the socket guide")
	var held: Transform3D = session.item.global_transform
	input(0, at_port, 1.0, 0.0, LOW)
	tick(4)
	verify(not game.connected.has(id) and session.item.global_transform.is_equal_approx(held), "A lost hand cannot seat or move its plug")
	input(0, at_port, 1.0)
	tick()
	verify(not game.connected.has(id), "One high-confidence frame does not resume the insertion")
	tick(3)
	verify(game.connected.has(id), "Stable tracking lets the previously engaged plug seat: %s, selected=%s, guide=%s, hand=%s" % [game.status.text, game.selected_cable, session.guide_entered, session.hands[0]])
	input(0, PARK)
	tick(4)

func check_profiles() -> void:
	var path: String = ProjectSettings.get_setting("xr/openxr/default_action_map")
	var action_map := load(path) as OpenXRActionMap
	var pairs := {
		"/interaction_profiles/oculus/touch_controller": ["x", "a"],
		"/interaction_profiles/valve/index_controller": ["a", "a"],
		"/interaction_profiles/khr/simple_controller": ["menu", "menu"],
	}
	for profile: OpenXRInteractionProfile in action_map.interaction_profiles:
		var menu_paths: Array[String] = []
		for binding: OpenXRIPBinding in profile.bindings:
			if binding.action.resource_name == "workbench_menu":
				menu_paths.append(binding.binding_path)
		var keys: Array = pairs.get(profile.interaction_profile_path, [])
		for index in 2:
			var side := "left" if index == 0 else "right"
			verify(keys.size() == 2 and ("/user/hand/%s/input/%s/click" % [side, keys[index]]) in menu_paths, "%s maps the menu on %s" % [profile.interaction_profile_path, side])
		pairs.erase(profile.interaction_profile_path)
	verify(pairs.is_empty(), "All three advertised controller profiles are configured")

func check_menu() -> void:
	var head := XRPositionalTracker.new()
	head.type = XRServer.TRACKER_HEAD
	head.name = &"head"
	XRServer.add_tracker(head)
	for index in 2:
		input(1 - index, PARK, 0.0, 0.0, LOW)
		input(index, PARK)
		tick(18)
		var start := Transform3D(Basis.IDENTITY, Vector3(0.4 + float(index), 1.6, 0.3))
		head.set_pose(&"default", start, Vector3.ZERO, Vector3.ZERO, HIGH)
		var before := adapter._origin.global_transform
		input(index, PARK, 1.0, 0.0, HIGH, true)
		tick(4)
		var menu := adapter.find_child("WorkbenchMenu", true, false) as Node3D
		verify(menu != null and menu.is_visible_in_tree(), "Hand %d opens the visible workbench menu" % index)
		if menu == null:
			break
		input(index, PARK, 1.0)
		tick(4)
		verify(menu.visible and adapter._origin.global_transform.is_equal_approx(before), "Held trigger cannot confirm alignment")
		input(index, PARK)
		tick()
		input(index, PARK, 0.0, 0.0, HIGH, true)
		tick()
		verify(not menu.visible and adapter._origin.global_transform.is_equal_approx(before), "Menu button cancels without moving the bench")
		input(index, PARK)
		tick()
		input(index, PARK, 0.0, 0.0, HIGH, true)
		tick()
		input(index, PARK)
		tick()
		input(index, PARK, 1.0 if index == 0 else 0.0, 0.0, HIGH, false, index == 1)
		tick(2)
		verify(not menu.visible and (adapter._origin.global_transform * start.origin).is_equal_approx(Vector3.UP * 1.6), "Hand %d confirms alignment with trigger/select" % index)
		input(index, PARK)
		tick(4)
	var moved := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.6, 1.72, -0.7))
	head.set_pose(&"default", moved, Vector3.ZERO, Vector3.ZERO, HIGH)
	for down in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F4
		key.pressed = down
		root.push_input(key, true)
	tick()
	var recentered: Transform3D = adapter._origin.global_transform * moved
	verify(recentered.origin.is_equal_approx(Vector3.UP * 1.72) and recentered.basis.is_equal_approx(Basis.IDENTITY), "F4 still aligns position and heading and retains eye height")
	XRServer.remove_tracker(head)

func check_single_hand(index: int) -> void:
	var source: Node3D = game.source_nodes[&"cpu"].model
	var spec := Profiles.part(&"cpu", game.parts[&"cpu"].size)
	var palm := Transform3D(Basis.IDENTITY, source.global_transform * spec.pads[0])
	input(index, palm, 0.6)
	tick()
	verify(session.primary == index and session.part_id == &"cpu", "Hand %d pinches the CPU" % index)
	var carried: Node3D = session.item
	if not carried:
		return
	palm.origin += Vector3.UP * 0.05
	input(index, palm, 0.6)
	tick()
	var held_pose := carried.global_transform
	var glove: Transform3D = session.shown_hands[index].global_transform
	var other_pose: Transform3D = session.tools.driver.global_transform
	input(1 - index, other_pose, 0.0, 1.0)
	input(index, PARK)
	trackers[index].invalidate_pose(XRAdapter.AIM_POSE if index == 0 else XRAdapter.GRIP_POSE)
	tick(3)
	verify(session.item == carried and session.shown_hands[index].visible and carried.global_transform.is_equal_approx(held_pose) and session.shown_hands[index].global_transform.is_equal_approx(glove), "Hand %d and its CPU remain frozen with one missing pose" % index)
	verify(session.tools.driver_hand == 1 - index and session.hands[1 - index].pose.is_equal_approx(other_pose), "The independently tracked hand moves and grabs the screwdriver")
	input(1 - index, other_pose)
	tick()
	input(1 - index, PARK)
	input(index, palm.translated(Vector3.UP * 0.3), 0.6)
	tick()
	verify(session.item == carried and carried.global_transform.is_equal_approx(held_pose), "A single high-confidence frame cannot move hand %d's CPU" % index)
	input(index, PARK, 0.0, 0.0, LOW)
	tick()
	input(index, palm, 0.6)
	tick(4)
	palm.origin += Vector3.UP * 0.012
	input(index, palm, 0.6)
	tick()
	verify(session.item == carried and carried.global_position.is_equal_approx(held_pose.origin + Vector3.UP * 0.012), "Hand %d resumes carrying the same CPU" % index)
	input(index, PARK, 0.6, 0.0, LOW)
	tick(24)
	verify(session.item == null and source.visible and not session.shown_hands[index].visible, "Sustained loss releases hand %d's CPU and hides the glove" % index)
	input(index, PARK)
	tick(4)
