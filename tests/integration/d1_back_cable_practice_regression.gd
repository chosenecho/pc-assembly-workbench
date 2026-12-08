extends "res://tests/integration/precision_full_desktop_regression.gd"
## D1: actual desktop routing targets and F5 fit checks over the shared clearance model.
## The exercise does not install the panel. Only the pre-existing PSU fasteners
## are staged in the setup; every practice route change comes from a mouse click.

const PCMachine := preload("res://core/pc_machine.gd")
const PRACTICE_BUTTON := "BackCablePracticeButton"
const FIT_BUTTON := "BackCableTryPanelButton"
const BOARD := &"board"
const GPU := &"gpu"
const ATX_HOLE := &"Grommet_ATX24"
const GPU_HOLE := &"Grommet_PSU_GPU"
const UPPER_HOLE := &"Grommet_Upper"
const LOWER_HOLE := &"Grommet_Lower"

var _cables: Node3D
var _practice: RefCounted


func run() -> void:
	open_workbench()
	if failures:
		finish()
		return
	_cables = game.physical_cables
	_practice = game.back_cable_practice
	verify(not _practice.start(), "An empty bench cannot start back-cable practice")

	# Stand in for a bench that already has a secured PSU and an unrelated DIMM.
	pick_and_install_part(&"ram_b")
	pick_and_install_part(&"psu")
	for screw: Fasteners.Fastener in session.tools.mount_fasteners[&"psu"]:
		screw.depth = screw.travel
		screw.update_head()
	game.refresh_parts()
	verify(session.tools.secured(&"psu") and not _practice.start(), "Secured PSU alone is not enough while board-side up")
	var turn: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	verify(turn.ok and game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK and game.physics_world.chassis_body.global_basis.y.y < -0.99, "The fixture exposes the real back channel")
	verify(game.dimm_recognized(&"ram_b") and session.tools.secured(&"psu"), "The case setup does not disturb preassembled parts")

	var installed_before: Dictionary = game.installed.duplicate()
	var connected_before: Dictionary = game.connected.duplicate()
	var routes_before: Dictionary = _cables.routed_grommets.duplicate()
	var plugs_before: Dictionary = _cables.psu_modular_plugged.duplicate()
	var pose_before: Transform3D = game.physics_world.chassis_body.global_transform
	_check_chassis_at_rest_gate()
	_check_mode_gates()

	await _press_manual_button(PRACTICE_BUTTON)
	verify(_practice.active and not game.manual_panel.opened(), "F5 starts the back-cable exercise and returns to the bench")
	verify(not _practice.saw_blocked and not _practice.completed and _cables.routed_grommets == routes_before, "Entry neither stages a fake problem nor grants credit")
	verify(not game.dimm_practice.start() and not game.screwdriver_practice.start(), "Back-cable practice stays isolated from other micro-practices")
	_h_focus(BOARD)
	await _press_manual_button(FIT_BUTTON)
	verify(_practice.active and not _practice.saw_blocked and not _practice.completed, "The already-flat starting state does not pass")

	_cycle(BOARD, UPPER_HOLE)
	await _press_manual_button(PRACTICE_BUTTON)
	verify(not _practice.active and not _practice.completed and _route_is(BOARD, UPPER_HOLE), "Exiting the practice leaves a player's changed route intact")
	verify(not _practice.start(), "Practice does not silently tidy an already misrouted case")
	_cycle(BOARD, LOWER_HOLE)
	_cycle(BOARD, ATX_HOLE)
	await _press_manual_button(PRACTICE_BUTTON)
	verify(_practice.active and not _practice.saw_blocked, "Restore the starting routes and reopen F5 for a clean attempt")
	if failures:
		finish()
		return

	_cycle(BOARD, UPPER_HOLE)
	_cycle_from_rear_preset(GPU, LOWER_HOLE)
	var squashed: Dictionary = _cables.check_back_panel_clearance()
	verify(not squashed.can_close and squashed.bulge_mm > squashed.clearance_mm and BOARD in squashed.offending_cables and GPU in squashed.offending_cables, "The two mouse-routed cables exceed the real panel allowance")
	verify(not _practice.saw_blocked and not _practice.completed, "Misrouting by itself does not record a trial")
	await _press_manual_button(FIT_BUTTON)
	verify(_practice.active and _practice.saw_blocked and not _practice.completed, "F5 reports the actual blocked fit, which is not a pass")
	verify(game.status.text == squashed.message and _no_panel_installed(), "The shared clearance message reaches the player without mounting steel")

	# Fix GPU first, so its lower hole will not overlap the 24-pin route later.
	_h_focus(GPU)
	_cycle(GPU, GPU_HOLE)
	var partial: Dictionary = _cables.check_back_panel_clearance()
	verify(partial.can_close and partial.bulge_mm <= partial.clearance_mm and _route_is(BOARD, UPPER_HOLE), "Partial correction genuinely fits the model but leaves a target cable in the wrong hole")
	await _press_manual_button(FIT_BUTTON)
	verify(_practice.active and _practice.saw_blocked and not _practice.completed and _no_panel_installed(), "A passing clearance number alone is not exercise completion")

	_h_focus(BOARD)
	_cycle(BOARD, LOWER_HOLE)
	_cycle(BOARD, ATX_HOLE)
	verify(_cables.check_back_panel_clearance().can_close and not _practice.completed, "Restoring both real routes still requires the player to repeat the fit check")
	await _press_manual_button(FIT_BUTTON)
	verify(_practice.completed and not _practice.active and _practice.saw_blocked and not game.manual_panel.opened(), "F5 passes only the full demonstration and correction")
	verify(_no_panel_installed() and not game.is_assessment_active() and not game.assessment.back, "The fit check did not actually install the panel or enter assessment")
	verify(_cables.routed_grommets == routes_before and _cables.psu_modular_plugged == plugs_before, "All routes and PSU plug state are preserved at the end")
	verify(game.installed == installed_before and game.connected == connected_before and game.physics_world.chassis_body.global_transform.is_equal_approx(pose_before), "No reset, fake connections, or chassis repositioning occurred")
	finish()


func _check_chassis_at_rest_gate() -> void:
	# Keep the logical back-up posture while independently testing body conditions.
	var body: RigidBody3D = game.physics_world.chassis_body
	var parked := body.global_transform
	var off_table := parked
	off_table.origin.y = 0.12
	body.global_transform = off_table
	verify(not _practice.start(), "A back-up case on the floor cannot enter practice")
	off_table.origin = Vector3(1.65, parked.origin.y, 0.88)
	body.global_transform = off_table
	verify(not _practice.start(), "A stationary chassis at bench height but beyond the table cannot enter practice")
	body.global_transform = parked
	body.linear_velocity = Vector3(0.15, 0.0, 0.0)
	verify(not _practice.start(), "A case still sliding on the tabletop cannot enter practice")
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3(0.0, 0.35, 0.0)
	verify(not _practice.start(), "A case still turning on the tabletop cannot enter practice")
	body.angular_velocity = Vector3.ZERO


func _check_mode_gates() -> void:
	for key: Key in [KEY_F6, KEY_F7]:
		verify(_practice.start(), "The prepared free bench can start before switching modes")
		send_key(key)
		var panel: CanvasLayer = game.service_panel if key == KEY_F6 else game.assessment_panel
		verify(panel.opened() and not _practice.active, "Service or assessment exits the running practice")
		send_key(KEY_F5)
		verify(not game.manual_panel.opened() and not _practice.start(), "Another mode's overlay excludes the practice")
		send_key(KEY_ESCAPE)

	game.manual_training.start_training()
	verify(game.manual_training.active and not _practice.start(), "Guided assembly cannot overlap back-cable practice")
	game.manual_training.pause_training()

	verify(game.dimm_practice.start() and not _practice.start(), "DIMM practice excludes back-cable practice")
	game.dimm_practice.cancel()
	verify(game.screwdriver_practice.start() and not _practice.start(), "ED-02 practice excludes back-cable practice")
	game.screwdriver_practice.cancel()

	verify(_cables.set_psu_modular_end(BOARD, false) and not _practice.start(), "An unplugged target cable cannot start practice")
	verify(_cables.set_psu_modular_end(BOARD, true), "The fixture restores the original source connection")
	verify(_cables.toggle_ac_cord() and not _practice.start(), "Connecting AC excludes practice even while the PC is off")
	verify(_cables.toggle_ac_cord(), "The AC cable is disconnected again")
	game.delivery_panels.set_panels(false, true)
	verify(not _practice.start(), "An already installed steel panel excludes practice")
	game.delivery_panels.set_panels(false, false)
	game.refresh_work_order()


func _press_manual_button(node_name: String) -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child(node_name, true, false)
	verify(game.manual_panel.opened() and button != null and button.is_visible_in_tree() and not button.disabled, node_name + " is available in the F5 overlay")
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _h_focus(id: StringName) -> void:
	var marker: Node3D = _cables.modular_grommet_marker(id)
	if marker == null:
		verify(false, "The current cable grommet exists for " + str(id))
		return
	send_key(KEY_H)
	desktop.orbit.snap_to_goal()
	var focus: Vector3 = desktop.orbit.target_position()
	verify(not game.manual_panel.opened() and focus.is_equal_approx(marker.global_position), "H locates the current cable grommet for " + str(id))


func _cycle_from_rear_preset(id: StringName, expected: StringName) -> void:
	# Preset 4 previously lined up the power hotspot with this practice target.
	send_key(KEY_4)
	desktop.orbit.snap_to_goal()
	verify(desktop.orbit.preset_index() == 3, "The player is actually using rear preset 4 before pressing H")
	_h_focus(id)
	var marker: Node3D = _cables.modular_grommet_marker(id)
	if marker == null:
		return
	var cursor: Vector2 = game.fixed_camera.unproject_position(marker.global_position)
	verify(cursor.distance_to(root.get_visible_rect().get_center()) < 1.0, "The H-guided cable is centered without another camera move")
	_click_route_at(cursor, id, expected)
	verify(not game.powered and not desktop.is_busy(), "The guided click routes the cable without queuing the power button")


func _cycle(id: StringName, expected: StringName) -> void:
	for spot: Dictionary in desktop._collect_hotspots():
		if spot.kind != &"cycle_cable_grommet" or spot.cable_id != id:
			continue
		desktop.orbit.focus_point(spot.pos, spot.focus_dist)
		desktop.orbit.snap_to_goal()
		_click_route_at(game.fixed_camera.unproject_position(spot.pos), id, expected)
		return
	verify(false, "Missing live 3D grommet hotspot for " + str(id))


func _click_route_at(cursor: Vector2, id: StringName, expected: StringName) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = cursor
	motion.global_position = cursor
	root.push_input(motion, true)
	tick(2)
	var hovered: Dictionary = desktop._hover
	verify(hovered.get("kind") == &"cycle_cable_grommet" and hovered.get("cable_id") == id, "Pointer selects the exact 3D cable route %s (got %s)" % [id, hovered.get("kind", &"none")])
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(cursor, MOUSE_BUTTON_LEFT, false)
	tick(2)
	verify(_route_is(id, expected), "Mouse routes %s to %s in the scene and PCMachine" % [id, expected])


func _route_is(id: StringName, grommet: StringName) -> bool:
	return _cables.routed_grommets.get(id) == grommet and game.machine.cables[id].routed_grommet == grommet


func _no_panel_installed() -> bool:
	return not game.delivery_panels.cable_panel.visible and not game.machine.is_part_mounted(&"cable_panel")
