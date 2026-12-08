extends "res://tests/integration/precision_full_desktop_regression.gd"
## D1 ED-02: use the same keyboard, mouse and physical screw as a desktop player.

const DRIVER_PRACTICE_BUTTON := "ScrewdriverPracticeButton"
const MAX_DRIVE_FRAMES := 240

var _practice: RefCounted


func run() -> void:
	open_workbench()
	if failures:
		finish()
		return
	_practice = game.screwdriver_practice
	var cover: Node3D = session.controls.m2_cover
	var screw: Fasteners.Fastener = cover.screws[0]
	var adjacent: Fasteners.Fastener = cover.screws[1]

	# Keep an unrelated, genuinely installed part on the bench throughout practice.
	pick_and_install_part(&"standoff")
	var before: Dictionary = game.installed.duplicate()
	var cover_pose: Transform3D = cover.cover.global_transform
	verify(screw.complete() and adjacent.complete(), "Both captive screws start at their physical tight limits")
	_check_mode_gates()

	await _toggle_from_manual()
	verify(_practice.active and not game.manual_panel.opened(), "F5 starts ED-02 practice and returns control to the bench")
	verify(not _practice.saw_loosen and not _practice.saw_tighten and not _practice.completed, "An already tightened screw does not grant credit")
	verify(game.installed == before and screw.complete() and adjacent.complete(), "Entry does not change parts or screw depth")
	verify(not game.dimm_practice.start(), "DIMM practice cannot overlap ED-02")
	_check_focus(0, session.tools.driver.global_position)

	await _toggle_from_manual()
	verify(not _practice.active and not _practice.completed and game.installed == before, "Explicit exit keeps the real assembly unchanged")
	await _toggle_from_manual()
	verify(_practice.active, "The same F5 entry can start a fresh attempt")
	if failures:
		finish()
		return

	pick_driver()
	_check_focus(1, screw.contact_point())
	var cursor := _begin_drive(screw, true)
	var initial_stop := _wait_for_limit(screw)
	verify(initial_stop == &"tight" and screw.complete() and _no_drive_credit(), "Trying forward at the existing tight limit does not grant credit")
	_release_drive(cursor, true)

	# Starting alignment is not equivalent to contact. A tap cannot move the screw.
	cursor = _begin_drive(screw, false)
	tick(1)
	_release_drive(cursor, false)
	verify(screw.complete() and _no_drive_credit(), "Releasing before reaching the screw has no effect")

	# Prove target identity is checked even when another real screw hits both limits.
	_drive_to_limit(adjacent, false, &"loose")
	verify(_practice.active and _no_drive_credit() and screw.complete(), "A neighboring screw cannot satisfy the target's loose milestone")

	# Stop while the motor is still moving and require a fresh press to continue.
	cursor = _begin_drive(screw, false)
	for _frame in MAX_DRIVE_FRAMES:
		tick()
		if screw.depth < screw.travel:
			break
	var partial_depth := screw.depth
	verify(0.0 < partial_depth and partial_depth < screw.travel and session.tools.driver_running, "Bit contact turns the target, but has not reached the loose limit")
	_release_drive(cursor, false)
	verify(screw.depth == partial_depth and not session.tools.driver_running and _no_drive_credit(), "Letting go stops the motor without counting a partial turn")

	_drive_to_limit(screw, false, &"loose")
	verify(_practice.active and _practice.saw_loosen and not _practice.saw_tighten and not _practice.completed, "Only a real reverse endpoint grants the loosen step")
	_check_focus(2, screw.contact_point())
	_drive_to_limit(adjacent, true, &"tight")
	verify(_practice.saw_loosen and not _practice.saw_tighten and not _practice.completed, "Even after the target is loosened, tightening its neighbor cannot satisfy the target's tight milestone")

	_drive_to_limit(screw, true, &"tight")
	verify(_practice.active and _practice.saw_loosen and _practice.saw_tighten and not _practice.completed, "Retightening the same screw grants the next step but doesn't put the driver down")
	verify(session.tools.driver_hand == 1 and not session.tools.driver_running, "Letting go of the mouse stops the motor but keeps the driver held")

	send_key(KEY_X)
	wait_idle()
	game.refresh_work_order()
	verify(_practice.completed and not _practice.active and session.tools.driver_hand < 0, "X stows the driver and completes the real ED-02 sequence")
	verify(screw.complete() and adjacent.complete() and cover.cover.global_transform.is_equal_approx(cover_pose), "Both captive screws and the cover are restored physically")
	verify(game.installed == before, "Practice preserves the previously installed part")
	finish()


func _check_mode_gates() -> void:
	for key: Key in [KEY_F6, KEY_F7]:
		verify(_practice.start(), "ED-02 can start on a free bench before changing mode")
		send_key(key)
		var panel: CanvasLayer = game.service_panel if key == KEY_F6 else game.assessment_panel
		verify(panel.opened() and not _practice.active, "Opening service or assessment exits the live practice")
		send_key(KEY_F5)
		verify(not game.manual_panel.opened() and not _practice.start(), "ED-02 cannot start from service or assessment")
		send_key(KEY_ESCAPE)

	game.manual_training.start_training()
	verify(game.manual_training.active and not _practice.start(), "ED-02 cannot start during guided training")
	game.manual_training.pause_training()

	verify(game.dimm_practice.start(), "DIMM practice can begin on the same free bench")
	verify(not _practice.start(), "ED-02 cannot overlap DIMM practice")
	game.dimm_practice.cancel()
	game.refresh_work_order()

	pick_driver()
	verify(not _practice.start(), "ED-02 requires an unoccupied hand on entry")
	send_key(KEY_X)
	wait_idle()
	verify(session.tools.driver_hand < 0, "The test returns the driver before attempting entry")


func _toggle_from_manual() -> void:
	send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child(DRIVER_PRACTICE_BUTTON, true, false)
	verify(game.manual_panel.opened() and button != null and button.is_visible_in_tree() and not button.disabled, "The ED-02 start or exit button is reachable in F5")
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _check_focus(stage: int, target: Vector3) -> void:
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	var focus: Vector3 = desktop.orbit.target_position()
	verify(not game.manual_panel.opened() and game.work_order.current == stage and focus.is_equal_approx(target), "H leads to the practice target for step %d" % (stage + 1))


func _no_drive_credit() -> bool:
	return not _practice.saw_loosen and not _practice.saw_tighten and not _practice.completed


func _begin_drive(target: Fasteners.Fastener, shift: bool) -> Vector2:
	var contact := target.contact_point()
	desktop.orbit.focus_point(contact, 0.28)
	desktop.orbit.snap_to_goal()
	var cursor: Vector2 = game.fixed_camera.unproject_position(contact)
	var motion := InputEventMouseMotion.new()
	motion.position = cursor
	motion.global_position = cursor
	root.push_input(motion, true)
	tick(2)
	var hover: Dictionary = desktop._hover
	verify(hover.get("kind") == &"drive_screw" and hover.get("screw_system") == &"m2_cover" and hover.get("screw_index") == target.index, "Desktop targets M.2 captive screw %d" % (target.index + 1))
	var before := target.depth
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true, shift)
	verify(desktop._drive_phase == desktop.DrivePhase.ALIGN and not session.tools.driver_running and target.depth == before, "Mouse press approaches the screw before any turning")
	return cursor


func _wait_for_limit(expected_target: Fasteners.Fastener) -> StringName:
	var actual_contact := false
	for _frame in MAX_DRIVE_FRAMES:
		tick()
		actual_contact = actual_contact or session.tools.contact == expected_target
		if session.tools.driver_stop_reason != &"":
			break
	verify(actual_contact, "The driver physically engages the requested screw")
	return session.tools.driver_stop_reason


func _release_drive(cursor: Vector2, shift: bool) -> void:
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false, shift)
	tick(24)
	game.refresh_work_order()


func _drive_to_limit(target: Fasteners.Fastener, shift: bool, expected: StringName) -> void:
	var before := target.depth
	var cursor := _begin_drive(target, shift)
	var stop := _wait_for_limit(target)
	verify(stop == expected, "Driver stops at the %s limit (got %s)" % [expected, stop])
	verify(session.tools.driver_reverse == (expected == &"loose"), "The actual motor runs in the requested direction")
	verify(target.depth != before and (target.depth == 0.0 if expected == &"loose" else target.complete()), "The real screw moves to the mechanical limit")
	_release_drive(cursor, shift)
