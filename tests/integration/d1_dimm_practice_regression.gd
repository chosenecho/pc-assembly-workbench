extends "res://tests/integration/dimm_operation_regression.gd"
## D1: enter through F5, try the real keyed stop, then seat the module using mouse input.

const DIMM_ID := &"ram_a"


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	verify(game.training_ready, "Precision workbench loads")
	var before: Dictionary = game.installed.duplicate()
	var practice = game.dimm_practice

	await _start_from_manual()
	verify(practice.active and not game.manual_panel.opened(), "F5 practice closes the manual and restores workbench input")
	verify(not game.manual_training.active and not game.is_assessment_active(), "Practice does not start training or assessment")
	verify(game.installed == before, "Starting practice preserves existing assembly")
	await _exit_from_manual()
	verify(not practice.active and game.installed == before, "Cancel through F5 leaves assembly intact")

	await _start_from_manual()
	verify(practice.active and not practice.saw_key_rejection and not practice.completed, "A fresh practice clears prior progress")
	_mouse_click(game.source_nodes[DIMM_ID].model.global_position, &"pick_part")
	_settle()
	verify(session.part_id == DIMM_ID, "Practice uses the original DIMM pickup")
	if session.item == null:
		finish()
		return

	var mount: Transform3D = game.slot_nodes[DIMM_ID].model.global_transform
	_turn(KEY_RIGHT)
	_turn(KEY_RIGHT)
	_mouse_click(mount.origin, &"install_part")
	_settle()
	await process_frame
	practice.refresh()
	verify(practice.saw_key_rejection, "The physical key refusal is recorded")
	verify(not game.installed.has(DIMM_ID) and not practice.completed, "Refusal does not install or complete practice")
	if session.item == null:
		finish()
		return

	_turn(KEY_RIGHT)
	_turn(KEY_RIGHT)
	verify(not practice.completed, "Alignment alone does not complete practice")
	_mouse_click(mount.origin, &"install_part")
	_settle()
	await process_frame
	practice.refresh()
	verify(game.dimm_recognized(DIMM_ID), "The seated DIMM is recognized from real assembly state")
	verify(not session.ram_clip_open(DIMM_ID, 0) and not session.ram_clip_open(DIMM_ID, 1), "Both clips lock")
	verify(practice.completed, "Practice completes only after the production lock path")
	verify(not practice.active and game.dimm_recognized(DIMM_ID), "Completing practice returns to free assembly and preserves the DIMM")

	send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child("DimmPracticeButton", true, false)
	verify(button != null, "F5 still has the practice entry")
	if button != null and not button.disabled:
		button.grab_focus()
		send_key(KEY_SPACE)
		await process_frame
	verify(not practice.active and game.dimm_recognized(DIMM_ID), "An occupied practice slot is neither reset nor auto-cleared")
	finish()


func _start_from_manual() -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child("DimmPracticeButton", true, false)
	verify(button != null and button.is_visible_in_tree() and not button.disabled, "F5 offers DIMM practice on a free workbench")
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame


func _exit_from_manual() -> void:
	if not game.manual_panel.opened():
		send_key(KEY_F5)
	await process_frame
	var button: Button = game.manual_panel.find_child("DimmPracticeButton", true, false)
	verify(button != null and button.is_visible_in_tree() and not button.disabled, "F5 offers an explicit exit from practice")
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return
	button.grab_focus()
	send_key(KEY_SPACE)
	await process_frame
