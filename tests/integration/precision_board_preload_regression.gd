extends "res://tests/integration/precision_full_desktop_regression.gd"
## In free assembly the storage and memory each depend on their own hardware.
## Check both orders and keep the very same installed models through carry,
## cancellation and seating in the chassis.

const PRELOADED := [&"cpu", &"ram_a", &"ram_b", &"ssd"]


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	desktop = game.precision_desktop
	for storage_first in [true, false]:
		game.reset_build()
		if storage_first:
			_install_storage()
			_install_memory()
		else:
			_install_memory()
			_install_storage()
		pick_and_install_part(&"standoff")
		aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
		pick_and_install_part(&"cpu")
		aim_and_click(session.controls.lever_tip(), &"am5_latch", 0.24)
		_check_board_transfer()
	finish()


func _install_memory() -> void:
	for id: StringName in [&"ram_b", &"ram_a"]:
		for end_index in 2:
			aim_and_click(session.controls.clip_tip_position(id, 0, end_index), &"dimm_clip", 0.24)
		pick_and_install_part(id)


func _install_storage() -> void:
	var cover: M2Cover = session.controls.m2_cover
	pick_driver()
	for screw in cover.screws:
		aim_and_drive(screw.contact_point())
	park_driver()
	aim_and_click(cover.cover.global_position, &"pick_m2_cover", 0.28)
	aim_and_click(cover.tray_pose().origin, &"park_m2_cover", 0.30)
	aim_and_click(cover.liner_tab.global_position, &"peel_m2_film", 0.24)
	pick_and_install_part(&"ssd")
	aim_and_click(session.controls.ssd_lock_grip(), &"m2_lock", 0.24)
	aim_and_click(cover.cover.global_position, &"pick_m2_cover", 0.28)
	aim_and_click(cover.seat_pose().origin, &"refit_m2_cover", 0.28)
	pick_driver()
	for screw in cover.screws:
		aim_and_drive(screw.contact_point())
	park_driver()
	verify(game.ssd_fastened and cover.replaced(), "SSD and M.2 cover are physically fastened")


func _check_board_transfer() -> void:
	var board: Node3D = game.source_nodes[&"board"].model
	var installed_board: Node3D = game.slot_nodes[&"board"].model
	var poses := {}
	for id in PRELOADED:
		var component: Node3D = game.slot_nodes[id].model
		poses[component] = board.global_transform.affine_inverse() * component.global_transform
	var cover: Node3D = session.controls.m2_cover.cover
	poses[cover] = board.global_transform.affine_inverse() * cover.global_transform
	aim_and_click(board.global_position, &"pick_part", 0.45)
	verify(session.part_id == &"board", "Populated board can be lifted")
	_check_offsets(board, poses)
	right_click_release()
	verify(session.tray.is_on_bench(), "Cancel returns the board to its mat")
	_check_offsets(board, poses)
	pick_and_install_part(&"board")
	_check_offsets(installed_board, poses)
	verify(game.installed.has_all(PRELOADED) and game.ssd_fastened and session.controls.shield_replaced, "Installing the board preserves every preloaded component and its fixings")


func _check_offsets(board: Node3D, poses: Dictionary) -> void:
	for child: Node3D in poses:
		verify(child.is_visible_in_tree() and child.global_transform.is_equal_approx(board.global_transform * poses[child]), "Installed model stays visible at its board-local seat: %s" % child.name)
