extends "res://tests/integration/precision_full_desktop_regression.gd"
## DIMM operation contract: mouse intent moves the part; rendered hands do not install it.
## The lead runs this alongside the existing desktop, DIMM-contact and clearance suites.

var inspect_desktop_input := false
var desktop_input_frames := 0
var forged_desktop_input := false


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	verify(game.training_ready, "DIMM operation scene loads")
	pick_and_install_part(&"standoff")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
	pick_and_install_part(&"cpu")
	aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)

	_two_click_install_during_pickup()
	_changed_slot_conditions()
	_open_clips_and_install()
	_unlock_and_remove()
	_cancel_and_retry()
	_pause_and_reset()
	_simulated_hand_install()
	_tracked_removal_release(false)
	_tracked_removal_release(true)
	_tracked_slot_interruption()
	_blocked_object_motion()
	_tracked_supported_placement()
	_install_after_board_mount()
	finish()


func tick(frames := 1) -> void:
	for frame in frames:
		desktop.sample(STEP)
		if inspect_desktop_input:
			desktop_input_frames += 1
			for hand: Dictionary in session.hands:
				if hand.get("grip", false) or hand.get("press", false):
					forged_desktop_input = true
		session.update_hands(STEP)


func _two_click_install_during_pickup() -> void:
	var id := &"ram_b"
	var mount: Transform3D = game.slot_nodes[id].model.global_transform
	_mouse_click(game.source_nodes[id].model.global_position, &"pick_part")
	verify(session.part_id == id, "First click picks the second DIMM")
	_aim(mount.origin)
	verify(session.dimm.busy() and session.item.global_position.distance_to(mount.origin) > 0.1, "Second click happens during pickup and far from the socket")
	_click_here()
	var opened_before_entry := false
	var entered_guide := false
	var clips: Array = session.controls.clips[id][0]
	for frame in 200:
		tick()
		if session.ram_both_clips_open(id) and not session.guide_entered and not game.installed.has(id):
			opened_before_entry = absf(clips[0].rotation.x) > 0.5 and absf(clips[1].rotation.x) > 0.5
		if session.guide_entered and not game.installed.has(id):
			entered_guide = true
	verify(opened_before_entry and entered_guide, "The two physical hinges open before the DIMM enters its guide")
	verify(game.installed.has(id) and session.item == null, "Two mouse clicks install a tray DIMM without turning or dwelling")
	verify(not session.ram_clip_open(id, 0) and not session.ram_clip_open(id, 1), "Both clips lock after two-click installation")
	if session.item != null:
		right_click_release()
		_settle()


func _changed_slot_conditions() -> void:
	var id := &"ram_a"
	var mount: Vector3 = game.slot_nodes[id].model.global_position
	_mouse_click(game.source_nodes[id].model.global_position, &"pick_part")
	_aim(mount)
	_click_here()
	right_click_release()
	tick(120)
	verify(session.item == null and not game.installed.has(id) and not session.ram_clip_open(id, 0), "Cancelling a selected socket during pickup discards its pending installation")
	_mouse_click(game.source_nodes[id].model.global_position, &"pick_part")
	_aim(mount)
	_click_here()
	game.powered = true
	_settle()
	verify(not game.installed.has(id) and session.part_id == id and not session.ram_clip_open(id, 0), "Powering on after target selection prevents opening clips or seating")
	game.powered = false
	tick(60)
	verify(not session.dimm.busy() and not game.installed.has(id), "Powering down does not resume the old click")
	_mouse_click(mount, &"install_part")
	game.installed[id] = true
	tick(30)
	verify(not session.dimm.busy() and session.part_id == id and not session.ram_clip_open(id, 0), "A slot occupied after the click stops the operation with the original DIMM held")
	game.installed.erase(id)
	right_click_release()
	_settle()


func _open_clips_and_install() -> void:
	_open_clip(&"ram_a", 0)
	verify(not session.dimm.installation_issue(&"ram_a").is_empty(), "One open clip still blocks installation")
	_open_clip(&"ram_a", 1)
	verify(session.ram_both_clips_open(&"ram_a"), "Both independent clip actions open the slot")
	inspect_desktop_input = true
	forged_desktop_input = false
	desktop_input_frames = 0
	_mouse_click(game.source_nodes[&"ram_a"].model.global_position, &"pick_part")
	_settle()
	verify(session.part_id == &"ram_a", "Desktop DIMM pickup is accepted without grip input")
	var mount: Transform3D = game.slot_nodes[&"ram_a"].model.global_transform
	verify(session.item.global_basis.is_equal_approx(mount.basis), "Normal pickup lifts and turns the DIMM into its socket orientation")
	_turn(KEY_RIGHT)
	_turn(KEY_RIGHT)
	verify(session.item.global_basis.z.dot(mount.basis.z) < -0.99, "An explicit half turn reverses the notch")
	_aim(mount.origin)
	tick(90)
	verify(not game.installed.has(&"ram_a") and session.part_id == &"ram_a", "Proximity and hover do not install a held DIMM")
	_mouse_click(mount.origin, &"install_part")
	_settle()
	verify(session.item != null and not game.installed.has(&"ram_a") and not session.guide_entered, "Pressing a reversed DIMM stops outside the guide")
	if session.item == null:
		return
	var stopped: Transform3D = session.item.global_transform
	verify(stopped.origin.y > mount.origin.y and stopped.basis.z.dot(mount.basis.z) < -0.99, "The reversed notch stays visible above the socket")
	verify(desktop.readout().contains("方向键"), "Inspection explains manual rotation recovery")
	var before_camera: Transform3D = game.fixed_camera.global_transform
	_orbit_held_part()
	verify(not game.fixed_camera.global_transform.is_equal_approx(before_camera) and session.item.global_transform.is_equal_approx(stopped), "Orbiting changes the view while the rejected module stays still")
	# Clicking the slot again while still reversed must stay blocked rather than auto-flipping.
	_mouse_click(mount.origin, &"install_part")
	_settle()
	verify(session.item != null and not game.installed.has(&"ram_a") and session.item.global_basis.z.dot(mount.basis.z) < -0.99, "Repeated slot clicks do not auto-flip a reversed DIMM")
	# Manually turn the DIMM 180 degrees to align the notch, then confirm insertion.
	_turn(KEY_RIGHT)
	_turn(KEY_RIGHT)
	verify(not game.installed.has(&"ram_a") and session.item != null and session.item.global_basis.is_equal_approx(mount.basis), "Manual rotation aligns the notch without auto-seating")
	verify(desktop.readout().contains("缺口已对正"), "Readout confirms the notch is aligned and ready to seat")
	_mouse_click(mount.origin, &"install_part")
	# A second click while the target is owned must not start another operation.
	_click_here()
	_settle()
	inspect_desktop_input = false
	verify(desktop_input_frames > 0 and not forged_desktop_input, "Desktop pickup and installation never publish synthetic grip or press")
	verify(game.installed.has(&"ram_a") and session.part_id == &"", "Mouse confirmation seats the DIMM and ends carrying")
	verify(not session.ram_clip_open(&"ram_a", 0) and not session.ram_clip_open(&"ram_a", 1), "Seating closes both clips")
	verify(not session.dimm.busy(), "Repeated confirmation leaves no duplicate operation")
	verify(game.slot_nodes[&"ram_a"].model.is_visible_in_tree() and not game.source_nodes[&"ram_a"].model.visible, "A single installed DIMM visual remains")
	right_click_release()
	verify(game.installed.has(&"ram_a"), "Release after locking preserves the installation")


func _unlock_and_remove() -> void:
	verify(not session.dimm.removal_issue(&"ram_a").is_empty(), "Locked DIMM reports a removal prerequisite")
	_open_clip(&"ram_a", 0)
	verify(game.installed.has(&"ram_a"), "Opening the first installed clip does not remove the DIMM")
	verify(game.missing_for_post(false).has("%s卡扣锁定" % game.parts[&"ram_a"].label), "POST reports an unlocked DIMM even while it occupies the slot")
	verify(not session.dimm.removal_issue(&"ram_a").is_empty(), "The remaining locked end blocks removal")
	_open_clip(&"ram_a", 1)
	verify(game.installed.has(&"ram_a"), "Unlocking both clips preserves in-slot occupancy")
	_mouse_click(game.slot_nodes[&"ram_a"].model.global_position, &"remove_dimm")
	# The extraction must retain occupancy until the part has actually left the socket.
	if session.dimm.busy():
		verify(game.installed.has(&"ram_a"), "Beginning extraction preserves the installed result until disengagement")
	_settle()
	verify(not game.installed.has(&"ram_a") and session.part_id == &"ram_a", "Completed extraction becomes ordinary DIMM carrying")
	verify(session.ram_both_clips_open(&"ram_a"), "Extraction preserves the physically opened clips")
	right_click_release()
	_settle()
	verify(session.part_id == &"" and not game.installed.has(&"ram_a"), "Extracted DIMM can be placed back down")
	verify(game.source_nodes[&"ram_a"].model.is_visible_in_tree(), "Placed DIMM remains available for another pickup")


func _cancel_and_retry() -> void:
	# Cancel early alignment and later insertion independently, then prove a retry works.
	for during_press: bool in [false, true]:
		_mouse_click(game.source_nodes[&"ram_a"].model.global_position, &"pick_part")
		_settle()
		verify(session.part_id == &"ram_a", "Cancelled operation can pick the DIMM again")
		_mouse_click(game.slot_nodes[&"ram_a"].model.global_position, &"install_part")
		if during_press:
			for frame in 180:
				if session.dimm.press_active():
					break
				tick()
			verify(session.guide_entered and session.dimm.press_active(), "Late cancellation reaches bilateral pressure inside the guide")
		tick(2)
		verify(session.dimm.busy() and not game.installed.has(&"ram_a"), "Cancellation starts before the DIMM locks")
		# Short RMB goes through the input adapter, including while it is busy.
		right_click_release()
		_settle()
		verify(not game.installed.has(&"ram_a"), "Cancellation before locking never registers installation")
		verify(not session.dimm.busy(), "Cancellation finishes constrained withdrawal")
		verify(session.ram_both_clips_open(&"ram_a"), "Cancellation does not undo the opened clips")
		# A cancelled operation may finish held or placed; finish with a normal release.
		if session.part_id == &"ram_a":
			right_click_release()
			_settle()
		verify(session.part_id == &"" and game.source_nodes[&"ram_a"].model.is_visible_in_tree(), "Cancelled DIMM returns to an available supported state")
	_mouse_click(game.source_nodes[&"ram_a"].model.global_position, &"pick_part")
	_settle()
	var mouth: Vector3 = game.slot_nodes[&"ram_a"].model.global_position
	var other_mouth: Vector3 = game.slot_nodes[&"ram_b"].model.global_position
	_aim(other_mouth)
	_click_here()
	verify(not session.dimm.busy() and session.part_id == &"ram_a", "Clicking the neighboring slot leaves the current DIMM held")
	_aim(mouth + Vector3.BACK * 0.15)
	_click_here()
	verify(not session.dimm.busy() and not game.installed.has(&"ram_a"), "Clicking beyond the end of the slot does not commit")
	_mouse_click(mouth + Vector3.BACK * 0.052, &"install_part")
	_settle()
	verify(game.installed.has(&"ram_a"), "A fresh click near the end of the chosen slot installs after cancellation")


func _pause_and_reset() -> void:
	_open_clip(&"ram_a", 0)
	_open_clip(&"ram_a", 1)
	_mouse_click(game.slot_nodes[&"ram_a"].model.global_position, &"remove_dimm")
	_settle()
	verify(session.part_id == &"ram_a" and not game.installed.has(&"ram_a"), "DIMM is available for pause recovery test")
	_mouse_click(game.slot_nodes[&"ram_a"].model.global_position, &"install_part")
	tick(2)
	verify(session.dimm.busy(), "Pause interrupts an accepted alignment")
	game.toggle_comfort_settings()
	verify(game.settings_panel.visible, "Settings take over desktop input")
	var paused_pose: Transform3D = session.item.global_transform if is_instance_valid(session.item) else Transform3D.IDENTITY
	for frame in 12:
		game._physics_process(STEP)
	verify(not game.installed.has(&"ram_a"), "Opening settings never completes the pending installation")
	if is_instance_valid(session.item):
		verify(session.item.global_transform.is_equal_approx(paused_pose), "Captured input keeps the part stationary")
	game.toggle_comfort_settings()
	tick(120)
	verify(not game.installed.has(&"ram_a"), "Closing settings does not resume a stale installation")
	game.reset_build()
	verify(game.installed.is_empty() and game.connected.is_empty() and not game.powered, "Restart clears the whole machine result")
	verify(session.item == null and session.part_id == &"" and not session.dimm.busy(), "Restart clears DIMM carry and operation occupancy")
	verify(not session.ram_clip_open(&"ram_a", 0) and not session.ram_clip_open(&"ram_a", 1), "Restart closes both DIMM clips")
	verify(not desktop.is_busy(), "Restart clears desktop choreography")
	for hand: Dictionary in session.hands:
		verify(not hand.get("grip", false) and not hand.get("press", false), "Restart clears held DIMM inputs")
	tick(120)
	verify(game.installed.is_empty() and session.item == null, "No queued operation reappears after restart")


func _simulated_hand_install() -> void:
	# Use the shared tracked-hand seam directly; desktop.sample would overwrite it.
	_open_clip(&"ram_a", 0)
	_open_clip(&"ram_a", 1)
	var id := &"ram_a"
	var spec: Dictionary = load("res://assembly/precision_profiles.gd").part(id, game.parts[id].size)
	var source: Transform3D = game.source_nodes[id].model.global_transform
	_publish_part_hands(source, spec, false, false, false)
	_publish_part_hands(source, spec, true, false, false)
	verify(session.part_id == id and session.primary >= 0, "Simulated tracked hand picks the same DIMM")
	if session.part_id != id:
		return
	_publish_part_hands(source, spec, true, true, false)
	verify(session.secondary >= 0, "A second actual grip supplies the required DIMM support")
	var raised := source.translated(Vector3.UP * 0.18)
	_hand_move(source, raised, spec)
	var mount: Transform3D = game.slot_nodes[id].model.global_transform
	var above := mount.translated(Vector3.UP * 0.18)
	_hand_move(raised, above, spec)
	var entry := mount.translated(Vector3.UP * float(spec.travel))
	_hand_move(above, entry, spec)
	_hand_move(entry, mount, spec)
	verify(not game.installed.has(id), "Tracked grips without bilateral pressure do not complete insertion")
	# Re-enter from the guide mouth, then advance with both real pressure inputs.
	_hand_move(mount, entry, spec)
	_hand_move(entry, mount, spec, true)
	verify(game.installed.has(id), "Simulated bilateral tracked pressure seats through the shared mechanism")
	verify(not session.ram_clip_open(id, 0) and not session.ram_clip_open(id, 1), "Tracked seating closes the same two clips")
	_publish_part_hands(mount, spec, false, false, false)
	verify(game.installed.has(id), "Tracked release after locking preserves the result")


func _tracked_removal_release(tracking_lost: bool) -> void:
	_open_clip(&"ram_a", 0)
	_open_clip(&"ram_a", 1)
	var spec: Dictionary = load("res://assembly/precision_profiles.gd").part(&"ram_a", game.parts[&"ram_a"].size)
	var mount: Transform3D = game.slot_nodes[&"ram_a"].model.global_transform
	_publish_part_hands(mount, spec, false, false, false)
	_publish_part_hands(mount, spec, true, false, false)
	_publish_part_hands(mount, spec, true, true, false)
	var partial := mount.translated(Vector3.UP * 0.010)
	_hand_move(mount, partial, spec)
	verify(session.pending_removal and game.installed.has(&"ram_a"), "Partial tracked extraction keeps the DIMM in its slot")
	if tracking_lost:
		for side in 2:
			session.set_hand(side, session.hands[side].pose, false, false, false, false)
		session.update_hands(STEP)
	else:
		_publish_part_hands(partial, spec, false, false, false)
	for frame in 90:
		session.update_hands(STEP)
	verify(not session.dimm.busy() and session.item == null, "Tracked release/loss completes controlled recovery (%s)" % tracking_lost)
	verify(game.installed.has(&"ram_a") and session.ram_both_clips_open(&"ram_a"), "Recovery preserves slot occupancy and the already opened clips")
	# Refit through actual input so the next case starts from an independently locked state.
	if session.item != null:
		session.clear_hold()
	_mouse_click(mount.origin, &"remove_dimm")
	_settle()
	_mouse_click(mount.origin, &"install_part")
	_settle()
	verify(game.installed.has(&"ram_a") and not session.ram_both_clips_open(&"ram_a"), "Recovered DIMM can be extracted and reinstalled")


func _tracked_slot_interruption() -> void:
	_open_clip(&"ram_a", 0)
	_open_clip(&"ram_a", 1)
	_mouse_click(game.slot_nodes[&"ram_a"].model.global_position, &"remove_dimm")
	_settle()
	right_click_release()
	_settle()
	var spec: Dictionary = load("res://assembly/precision_profiles.gd").part(&"ram_a", game.parts[&"ram_a"].size)
	var source: Transform3D = game.source_nodes[&"ram_a"].model.global_transform
	var mount: Transform3D = game.slot_nodes[&"ram_a"].model.global_transform
	_publish_part_hands(source, spec, false, false, false)
	_publish_part_hands(source, spec, true, false, false)
	_publish_part_hands(source, spec, true, true, false)
	var raised := source.translated(Vector3.UP * 0.18)
	_hand_move(source, raised, spec)
	var above := mount.translated(Vector3.UP * 0.18)
	_hand_move(raised, above, spec)
	var entry := mount.translated(Vector3.UP * float(spec.travel))
	_hand_move(above, entry, spec)
	verify(session.guide_entered, "Tracked DIMM reaches the shared insertion guide")
	var before: Transform3D = session.item.global_transform
	var twisted := Transform3D(entry.basis * Basis(Vector3.UP, deg_to_rad(12.0)), entry.origin)
	_publish_part_hands(twisted, spec, true, true, false)
	verify(session.guide_entered and session.item.global_transform.is_equal_approx(before), "Wrong orientation stops movement without forgetting an already engaged socket")
	game.powered = true
	_publish_part_hands(mount, spec, true, true, true)
	verify(session.item.global_transform.is_equal_approx(before) and not game.installed.has(&"ram_a"), "Changed prerequisites stop tracked movement before changing the object pose")
	game.powered = false
	_publish_part_hands(entry, spec, true, true, false)
	before = session.item.global_transform
	_publish_part_hands(entry.translated(Vector3.RIGHT * 0.04), spec, true, false, false)
	verify(session.item != null and session.item.global_position.distance_to(before.origin) < 0.01, "Loss of one supporting hand starts constrained recovery instead of teleporting to the source")
	for frame in 120:
		session.update_hands(STEP)
	verify(session.item == null and not session.dimm.busy() and not game.installed.has(&"ram_a"), "Single-hand support loss completes a finite controlled withdrawal")


func _blocked_object_motion() -> void:
	game.reset_build()
	var source: Transform3D = game.source_nodes[&"ram_a"].model.global_transform
	var blocker := Node3D.new()
	game.add_child(blocker)
	blocker.global_position = source.origin + Vector3.UP * 0.04
	session.collision.register_box(blocker, AABB(Vector3(-0.1, -0.002, -0.1), Vector3(0.2, 0.004, 0.2)))
	_mouse_click(source.origin, &"pick_part")
	_settle()
	verify(session.part_id == &"ram_a" and not game.installed.has(&"ram_a"), "Blocked pickup preserves the actual held item")
	verify(session.item.global_position.y < source.origin.y + 0.04, "Object sweep stops below a real obstruction")
	blocker.hide()
	right_click_release()
	_settle()
	verify(session.item == null and game.source_nodes[&"ram_a"].model.visible, "Clearing the obstruction allows a normal controlled return")
	blocker.queue_free()

	_mouse_click(source.origin, &"pick_part")
	_settle()
	var mount: Vector3 = game.slot_nodes[&"ram_a"].model.global_position
	var post := Node3D.new()
	game.add_child(post)
	post.global_position = source.origin.lerp(mount, 0.5)
	session.collision.register_box(post, AABB(Vector3(-0.015, -0.02, -0.015), Vector3(0.03, 0.4, 0.03)))
	_mouse_click(mount, &"install_part")
	_settle()
	verify(session.part_id == &"ram_a" and not game.installed.has(&"ram_a") and session.last_message.contains("受阻"), "An obstacle across the high transfer path stops the selected installation")
	post.hide()
	right_click_release()
	_settle()
	verify(session.item == null, "A blocked transfer can be cancelled after clearing the obstacle")
	post.queue_free()


func _tracked_supported_placement() -> void:
	var spec: Dictionary = load("res://assembly/precision_profiles.gd").part(&"ram_a", game.parts[&"ram_a"].size)
	var source: Transform3D = game.source_nodes[&"ram_a"].model.global_transform
	_publish_part_hands(source, spec, false, false, false)
	_publish_part_hands(source, spec, true, false, false)
	_publish_part_hands(source, spec, true, true, false)
	var lifted := source.translated(Vector3.UP * 0.18)
	_hand_move(source, lifted, spec)
	var above := lifted.translated(Vector3.BACK * 0.12)
	_hand_move(lifted, above, spec)
	var placed := above.translated(Vector3.DOWN * 0.18)
	_hand_move(above, placed, spec)
	var accepted: Transform3D = session.item.global_transform
	verify(accepted.origin.distance_to(source.origin) > 0.05, "Tracked placement reaches a distinct supported position")
	_publish_part_hands(placed, spec, false, false, false)
	for frame in 90:
		session.update_hands(STEP)
	verify(session.item == null and not session.dimm.busy(), "Releasing above support ends the tracked operation")
	verify(game.source_nodes[&"ram_a"].model.global_position.distance_to(accepted.origin) < 0.006, "Tracked supported release preserves the accepted placement instead of teleporting to the pickup")


func _install_after_board_mount() -> void:
	game.reset_build()
	pick_and_install_part(&"standoff")
	pick_and_install_part(&"board")
	var id := &"ram_b"
	_mouse_click(game.source_nodes[id].model.global_position, &"pick_part")
	_aim(game.slot_nodes[id].model.global_position)
	_click_here()
	_settle()
	verify(game.dimm_recognized(id), "Two clicks also seat and lock a DIMM after the motherboard is in the case")


func _hand_move(start: Transform3D, goal: Transform3D, spec: Dictionary, press := false) -> void:
	for frame in 48:
		_publish_part_hands(start.interpolate_with(goal, float(frame + 1) / 48.0), spec, true, true, press)


func _publish_part_hands(pose: Transform3D, spec: Dictionary, left_grip: bool, right_grip: bool, press: bool) -> void:
	for side in 2:
		# Grip samples are at the physical contact pads. The hand renderer is irrelevant.
		var at := Transform3D(pose.basis, pose * (spec.pads[side] as Vector3))
		var gripping := left_grip if side == 0 else right_grip
		session.set_hand(side, at, false, gripping, press and gripping, true)
	session.update_hands(STEP)


func _turn(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	desktop.handle_input(event)
	event.pressed = false
	desktop.handle_input(event)
	_settle()


func _orbit_held_part() -> void:
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.position = desktop._pointer
	right.pressed = true
	desktop.handle_input(right)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(64, -18)
	motion.position = right.position + motion.relative
	desktop.handle_input(motion)
	right.position = motion.position
	right.pressed = false
	desktop.handle_input(right)
	tick(45)


func _open_clip(id: StringName, end_index: int) -> void:
	var board_index := 1 if game.installed.has(&"board") else 0
	_mouse_click(session.controls.clip_tip_position(id, board_index, end_index), &"dimm_clip", 0.24)
	_settle()
	verify(session.ram_clip_open(id, end_index), "%s clip %d opens through mouse input" % [id, end_index])


func _settle(max_frames := 360) -> void:
	for frame in max_frames:
		if not desktop.is_busy() and not session.dimm.busy():
			break
		tick()
	tick(2)
	verify(not desktop.is_busy() and not session.dimm.busy(), "Desktop and DIMM operations settle")


func _aim(position: Vector3, distance := 0.48) -> void:
	desktop.orbit.focus_point(position, distance)
	desktop.orbit.snap_to_goal()
	var motion := InputEventMouseMotion.new()
	motion.position = game.fixed_camera.unproject_position(position)
	desktop.handle_input(motion)
	tick(2)


func _mouse_click(position: Vector3, expected_kind: StringName, distance := 0.48) -> void:
	_aim(position, distance)
	verify(desktop._hover.get("kind", &"") == expected_kind, "DIMM mouse target is %s (got %s)" % [expected_kind, desktop._hover.get("kind", &"none")])
	_click_here()


func _click_here() -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = desktop._pointer
		event.pressed = pressed
		desktop.handle_input(event)
