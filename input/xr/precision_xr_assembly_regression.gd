extends "res://input/xr/precision_xr_driver_regression.gd"
## End-to-end controller actions sampled by the shipping XR adapter and workbench.

var feedback_hands: Array[int] = []


func run() -> void:
	setup_trackers()
	session.feedback.connect(func(index: int, strength: float):
		if strength > 0.0:
			feedback_hands.append(index))
	check_case_placement()
	check_pcie_latch()
	game.reset_build()
	check_memory()
	game.reset_build()
	check_center_fan()
	check_repair_menu()
	finish("XR assembly")


func stick(index: int, pose: Transform3D, trigger := 0.0, squeeze := 0.0, direction := false, confidence := HIGH, menu := false) -> void:
	# Pose denotes the desired fingertip. The tracker supplies the physical grip center.
	super.stick(index, pose.translated_local(-adapter.contact_offset), trigger, squeeze, direction, confidence, menu)


func part_sample(id: StringName, pose: Transform3D, left: bool, right: bool, left_press := false, right_press := false) -> void:
	var pads: Array = Profiles.part(id, game.parts[id].size).pads
	stick(0, Transform3D(pose.basis, pose * pads[0]), float(left_press), float(left))
	stick(1, Transform3D(pose.basis, pose * pads[1]), float(right_press), float(right))
	tick()


func carry(id: StringName, start: Transform3D, end: Transform3D, left_press := false, right_press := false) -> void:
	# Intermediate poses are tracked samples. Both hands remain attached at their physical grips.
	for frame in range(1, 13):
		part_sample(id, start.interpolate_with(end, frame / 12.0), true, true, left_press, right_press)


func check_case_placement() -> void:
	var id := &"board"
	var source: Transform3D = game.source_nodes[id].model.global_transform
	var mount: Transform3D = game.slot_nodes[id].model.global_transform
	part_sample(id, source, true, false)
	part_sample(id, source, true, true)
	verify(session.part_id == id and session.secondary == 1, "Two controller squeezes grasp opposite sides of the board")
	if session.part_id != id:
		return
	var label := adapter.find_child("MountTarget", true, false) as Label3D
	verify(is_instance_valid(label) and label.is_visible_in_tree() and str(game.parts[id].socket) in label.text and "铜柱" in label.text,
		"A visible world-space mount label names the blocked destination and its missing standoff")
	part_sample(id, source, false, false)
	game.installed[&"standoff"] = true
	game.refresh_parts()
	part_sample(id, source, true, false)
	part_sample(id, source, true, true)
	var raised := source.translated(Vector3.UP * 0.40)
	carry(id, source, raised)
	var directly_above := Transform3D(mount.basis, Vector3(mount.origin.x, raised.origin.y, mount.origin.z))
	carry(id, raised, directly_above)
	var entry := mount.translated(Vector3.UP * 0.0025)
	part_sample(id, entry, true, true)
	verify(session.item != null and session.item.global_position.y > entry.origin.y + 0.01 and not game.installed.has(id), "Case rim stops the tracked board before the mounting plane")
	part_sample(id, directly_above, true, true)
	part_sample(id, directly_above.translated(Vector3.RIGHT * 0.030), true, true)
	part_sample(id, entry.translated(Vector3.RIGHT * 0.030), true, true)
	part_sample(id, entry, true, true)
	part_sample(id, mount, true, true)
	part_sample(id, mount, false, false)
	verify(game.installed.has(id), "Raising, clearing the rear rim and sliding to the standoffs seats the board")
	verify(is_instance_valid(label) and not label.is_visible_in_tree(), "The destination label clears after seating")


func flick_latch(point: Vector3, displacement: Vector3) -> void:
	var fingertip := Transform3D(Basis.IDENTITY, point)
	stick(0, fingertip)
	tick()
	stick(0, fingertip, 0.84)
	tick()
	stick(0, fingertip.translated(displacement), 0.84)
	tick()
	stick(0, PARK)
	tick()


func check_pcie_latch() -> void:
	var at: Vector3 = session.controls.gpu_latch_position()
	feedback_hands.clear()
	flick_latch(at, Vector3.DOWN * 0.006)
	verify(session.pcie_clip_open and feedback_hands.has(0), "Left trigger opens the PCIe latch and sends feedback to the same hand")
	flick_latch(session.controls.gpu_latch_position(), Vector3.UP * 0.006)
	verify(not session.pcie_clip_open, "Lifting the empty PCIe latch closes it again")


func move_dimm_clip(id: StringName, end: int, closing: bool) -> void:
	var clip: Node3D = session.controls.clips[id][0][end]
	var outward := clip.global_basis.z * float(clip.get_meta(&"side"))
	flick_latch(session.controls.clip_tip_position(id, 0, end), outward * (-0.009 if closing else 0.009))
	verify(session.ram_clip_open(id, end) != closing, "Contact stroke %s DIMM clip %d" % ["closes" if closing else "opens", end])


func check_memory() -> void:
	var id := &"ram_a"
	game.installed[&"cpu"] = true
	game.refresh_parts()
	for end in 2:
		move_dimm_clip(id, end, false)
		move_dimm_clip(id, end, true)
		move_dimm_clip(id, end, false)
	var source: Transform3D = game.source_nodes[id].model.global_transform
	var mount: Transform3D = game.slot_nodes[id].model.global_transform
	part_sample(id, source, true, true)
	tick()
	verify(session.part_id == id and session.secondary == 1, "Simultaneous left/right squeezes grasp both DIMM ends")
	if session.part_id != id or session.secondary < 0:
		return
	var raised := source.translated(Vector3.UP * 0.18)
	carry(id, source, raised)
	verify(session.item.global_transform.is_equal_approx(raised), "Held DIMM follows both controllers off the work mat")
	var above := mount.translated(Vector3.UP * 0.18)
	var reversed := Transform3D(mount.basis * Basis(Vector3.UP, PI), above.origin)
	carry(id, raised, reversed)
	var inverted_at_slot := Transform3D(reversed.basis, mount.origin)
	carry(id, reversed, inverted_at_slot, true, true)
	verify(not game.installed.has(id) and not session.guide_entered and "180°" in game.status.text, "Bilateral pressure cannot seat a reversed module; the shared readout explains the half-turn")
	carry(id, inverted_at_slot, reversed)
	carry(id, reversed, above)
	verify(session.item.global_basis.is_equal_approx(above.basis), "Turning both wrists away from the slot restores the keyed orientation")
	var entry := mount.translated(Vector3.UP * 0.007)
	carry(id, above, entry)
	verify(session.guide_entered, "Correctly oriented DIMM enters the slot mouth")
	carry(id, entry, mount, true, false)
	verify(not game.installed.has(id), "Pressure at one end cannot complete seating")
	carry(id, mount, entry)
	feedback_hands.clear()
	carry(id, entry, mount, true, true)
	verify(game.installed.has(id) and not session.ram_clip_open(id, 0) and not session.ram_clip_open(id, 1), "Two tracked trigger presses seat the DIMM and latch both ends")
	verify(not feedback_hands.is_empty(), "Seating generates controller feedback")
	part_sample(id, mount, false, false)


func fan_hand(pose: Transform3D, gripping: bool) -> void:
	if trackers[0].profile == XRAdapter.SIMPLE_PROFILE:
		select(0, pose, gripping)
	else:
		stick(0, pose, 0.0, float(gripping))
	tick()


func carry_fan(start: Transform3D, end: Transform3D) -> void:
	for frame in range(1, 13):
		fan_hand(start.interpolate_with(end, frame / 12.0), true)


func drive_center_screw(target: RefCounted) -> StringName:
	var axis: Vector3 = target.outward()
	var basis := Basis.looking_at(-axis, Vector3.FORWARD)
	var pose := Transform3D(basis, target.contact_point() - basis * tools.DRIVER_TIP_OFFSET)
	move_driver(1, pose, true, false)
	for frame in 150:
		pose.origin = target.contact_point() - basis * tools.DRIVER_TIP_OFFSET
		stick(1, pose, 1.0, 1.0)
		tick()
		if tools.driver_stop_reason != &"":
			break
	var stopped: StringName = tools.driver_stop_reason
	stick(1, pose, 0.0, 1.0)
	tick()
	return stopped


func check_center_fan() -> void:
	game.installed[&"board"] = true
	game.installed[&"cooler"] = true
	game.cooler_fan_removed = false
	game.connected[&"cpu_fan"] = true
	game.refresh_parts()
	var fan: Node3D = game.cooler_center_fan
	var seat := fan.global_transform
	var park: Transform3D = game.cooler_fan_park_pose()
	var grip := Transform3D(seat.basis, session.controls.cooler_fan_grip_position(false))
	var drop := Transform3D(park.basis, session.controls.cooler_fan_grip_position(true))
	var lifted := grip.translated(Vector3.UP * 0.30)
	var over_mat := drop.translated(Vector3.UP * 0.30)
	fan_hand(grip, true)
	verify(not session.controls.cooler_fan_held() and "CPU_FAN" in game.status.text, "Connected fan cable blocks controller pickup and names the cable")
	fan_hand(grip, false)
	game.connected.erase(&"cpu_fan")
	game.refresh_parts()
	var screws: Array = tools.mount_fasteners[&"cooler"]
	stick(1, tools.driver_rest, 0.0, 1.0)
	tick()
	verify(screws.size() == 2 and drive_center_screw(screws[0]) == &"obstructed" and is_zero_approx(screws[0].depth), "Fitted NF-A15 physically blocks the driver above the two spring screws")
	move_driver(1, tools.driver_rest, false, false)
	stick(1, tools.driver_rest)
	tick()
	fan_hand(grip, true)
	carry_fan(grip, lifted)
	verify(fan.global_position.y > seat.origin.y + 0.20 and not game.cooler_fan_removed, "Center fan visibly follows the held controller; lifting alone does not park it")
	var label := adapter.find_child("MountTarget", true, false) as Label3D
	verify(label.is_visible_in_tree() and "暂存" in label.text and label.global_position.distance_to(drop.origin) < 0.10, "While removing the fan the headset marks its parking location")
	fan_hand(lifted, false)
	verify(not game.cooler_fan_removed and fan.global_transform.is_equal_approx(seat), "Releasing between the twin tower and mat restores the seated fan")
	fan_hand(grip, true)
	carry_fan(grip, lifted)
	carry_fan(lifted, over_mat)
	carry_fan(over_mat, drop)
	fan_hand(drop, false)
	verify(game.cooler_fan_removed and fan.global_transform.is_equal_approx(park), "The physical lift, wrist rotation and release park the center fan")
	if not game.cooler_fan_removed:
		return
	stick(1, tools.driver_rest, 0.0, 1.0)
	tick()
	var first_limit := drive_center_screw(screws[0])
	verify(first_limit == &"alternate" and screws[0].depth > 0.0 and not screws[0].complete(), "Exposed central screw engages and stops at the cross-tightening limit")
	for cycle in 3:
		for index in [1, 0]:
			if not screws[index].complete():
				drive_center_screw(screws[index])
	verify(screws[0].complete() and screws[1].complete() and tools.secured(&"cooler"), "Alternating the controller-driven bit between both central screws secures the cooler")
	move_driver(1, tools.driver_rest, false, false)
	stick(1, tools.driver_rest)
	tick()
	trackers[0].profile = XRAdapter.SIMPLE_PROFILE
	fan_hand(drop, false)
	fan_hand(drop, true)
	verify(session.controls.cooler_fan_held(), "Select grasps the parked fan")
	carry_fan(drop, over_mat)
	carry_fan(over_mat, lifted)
	# A foreign obstruction must still stop a correctly aligned downward stroke.
	var obstruction := Node3D.new()
	game.add_child(obstruction)
	obstruction.global_position = seat.origin + Vector3.UP * 0.09
	session.collision.register_box(obstruction, AABB(Vector3(-0.015, 0.0, -0.015), Vector3(0.030, 0.005, 0.030)))
	carry_fan(lifted, grip)
	verify(game.cooler_fan_removed and fan.global_position.y > seat.origin.y + 0.1, "A foreign object still stops insertion along the fan channel")
	carry_fan(grip, lifted)
	obstruction.queue_free()
	carry_fan(lifted, grip)
	verify(fan.global_position.distance_to(seat.origin) < 0.012, "Refit reaches the channel seat before release (offset %.1f mm; %s)" % [fan.global_position.distance_to(seat.origin) * 1000.0, game.status.text])
	fan_hand(grip, false)
	verify(not game.cooler_fan_removed and fan.global_transform.is_equal_approx(seat), "KHR Select can lift the parked fan, turn it upright and refit it between the towers")


func check_repair_menu() -> void:
	select(0, PARK)
	tick()
	select(0, PARK, false, HIGH, true)
	tick(42)
	select(0, PARK)
	tick()
	verify(adapter.is_manual_menu_open(), "Long menu hold opens the in-headset reader")
	select(0, PARK, false, HIGH, true)
	tick()
	select(0, PARK)
	tick()
	select(0, PARK, true)
	tick()
	select(0, PARK)
	tick()
	select(0, PARK, true)
	tick()
	verify(game.service_desk.current != null and "维修" in game.service_desk.title(), "Selecting the headset service desk and its first ticket opens the repair scenario")
