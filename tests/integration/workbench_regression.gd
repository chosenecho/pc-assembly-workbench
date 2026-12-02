extends SceneTree

const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

var game: Node3D
var failures := PackedStringArray()
var assertions := 0
var ray_hits := 0
var fixed_hits := 0


func _initialize() -> void:
	call_deferred("run")


func verify(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures.append(message)
		push_error(message)


func click(target: Area3D) -> void:
	if game.fixed_view:
		await click_in_fixed_view(target)
		return
	# Approach from the same accessible edges of the table as a player.
	var point := target.global_position
	for side in [0.65, -0.65]:
		game.player.global_position = Vector3(point.x, 0, side)
		game.player.velocity = Vector3.ZERO
		game.camera.look_at(point, Vector3.UP)
		await physics_frame
		await physics_frame
		if game.focused == target:
			ray_hits += 1
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = true
			game._unhandled_input(event)
			await physics_frame
			await physics_frame
			return
	verify(false, "Unreachable target: %s %s" % [target.get_meta(&"kind"), target.get_meta(&"part_id")])


func click_in_fixed_view(target: Area3D) -> void:
	var test_views := [2, 1, 0] if target.global_position.x > 0.10 else [0]
	for index: int in test_views:
		press_key(KEY_1 + index)
		await physics_frame
		await physics_frame
		var center: Vector2 = game.fixed_camera.unproject_position(target.global_position)
		for offset in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
			var point: Vector2 = center + offset
			if not root.get_visible_rect().has_point(point) or game.target_at(point) != target:
				continue
			var motion := InputEventMouseMotion.new()
			motion.position = point
			game._unhandled_input(motion)
			await physics_frame
			await physics_frame
			verify(game.focused == target, "Fixed cursor highlights the intended target")
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = point
			event.pressed = true
			game._unhandled_input(event)
			await physics_frame
			await physics_frame
			fixed_hits += 1
			return
	verify(false, "Unreachable in fixed view: %s %s" % [target.get_meta(&"kind"), target.get_meta(&"part_id")])


func grab(id: StringName) -> void:
	await click(game.source_nodes[id].target)
	verify(game.held_part == id, "Pickup: %s" % id)


func fit(id: StringName) -> void:
	await grab(id)
	game.rotate_part(-game.held_turn)
	await click(game.slot_nodes[id].target)
	verify(game.installed.has(id), "Installation: %s" % id)


func press_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	game._unhandled_input(event)


func scroll(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	game._unhandled_input(event)


func check_camera() -> void:
	var wide: float = game.camera.fov
	scroll(MOUSE_BUTTON_WHEEL_UP)
	verify(game.camera.fov < wide, "Wheel zooms in while keeping the first-person camera")
	for step in 12:
		scroll(MOUSE_BUTTON_WHEEL_UP)
	verify(is_equal_approx(game.camera.fov, 25.0), "Wheel stops at the narrowest FOV")
	scroll(MOUSE_BUTTON_WHEEL_DOWN)
	verify(game.camera.fov > 25.0, "Wheel down zooms back out")
	press_key(KEY_Z)
	verify(is_equal_approx(game.camera.fov, wide), "Z restores default FOV")
	scroll(MOUSE_BUTTON_WHEEL_UP)
	game.reset_build()
	verify(is_equal_approx(game.camera.fov, wide), "Reset restores default FOV")
	game.player.global_position = Vector3(1.1, 0, 0)
	game.player.velocity = Vector3.ZERO
	await physics_frame
	await physics_frame
	var origin: Vector3 = game.camera.global_position
	var target: Area3D = game.add_target(origin + Vector3.FORWARD * 1.60, Vector3.ONE * 0.08, &"test_reach")
	game.camera.look_at(target.global_position, Vector3.UP)
	await physics_frame
	await physics_frame
	verify(game.focused == target, "First-person aim reaches a target 1.60 m away")
	target.position.z -= 0.32
	await physics_frame
	await physics_frame
	verify(game.focused != target, "Targets outside the interaction distance stay out of reach")
	target.queue_free()
	game.reset_build()

func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	verify(game.training_ready, "Sample data loaded")
	if not game.training_ready:
		quit(1)
		return
	var case_mesh := game.get_node("FractalNorthChassis/Geometry") as MeshInstance3D
	verify(case_mesh.get_aabb().size.is_equal_approx(Vector3(0.447, 0.215, 0.469)), "The case mesh matches the documented envelope on its side")
	verify(case_mesh.mesh.get_surface_count() == 1, "Chassis details are batched in one mesh surface")
	verify(game.fixed_view and game.fixed_camera.current and not game.crosshair.visible, "The game starts with a fixed view and visible pointer")
	press_key(KEY_3)
	verify(game.view_index == 2 and game.contact_details[0].visible, "Board close-up shows fine contacts")
	press_key(KEY_1)
	verify(not game.contact_details[0].visible, "Overview hides subpixel contacts")
	press_key(KEY_V)
	verify(game.camera.current and game.crosshair.visible, "V switches back to first-person with its crosshair")
	await check_camera()
	await assemble()
	press_key(KEY_1)
	await assemble()
	print("Workbench regression: %d assertions, %d first-person and %d fixed-view clicks, %d failures" % [assertions, ray_hits, fixed_hits, failures.size()])
	quit(int(not failures.is_empty()))


func assemble() -> void:
	var power := find_target(&"power")
	var radiator := find_target(&"radiator")
	await click(power)
	verify(not game.powered, "POST rejects missing parts")
	await grab(&"board")
	await click(game.slot_nodes[&"board"].target)
	verify("方向" in game.status.text and not game.installed.has(&"board"), "Motherboard orientation required")
	game.rotate_part(-game.held_turn)
	await click(game.slot_nodes[&"board"].target)
	verify("铜柱" in game.status.text and not game.installed.has(&"board"), "Standoff required")
	game.return_part()
	var pile: Area3D = game.screw_piles[BoardScrew.DEFINITION_ID]
	var first: BoardScrew = game.screw_instances[0]
	var home := first.global_position
	verify(game.screw_piles.size() == 1 and pile.get_meta(&"remaining") == 8, "All eight motherboard screws start in one pile")
	for screw: BoardScrew in game.screw_instances:
		verify(screw.global_position.distance_to(pile.global_position) < 0.025 and screw.collision_layer == 0, "Loose screws share the pile target")
	await click(pile)
	verify(pile.get_meta(&"remaining") == 7, "One click decrements the pile by one")
	var stack: Array = game.screw_inventory[BoardScrew.DEFINITION_ID]
	verify(stack == [first] and first.state == BoardScrew.State.STORED and not first.visible, "Inventory retains the original picked up screw")
	verify(game.hands_empty() and game.screw_instances[1].state == BoardScrew.State.TRAY, "Storing a screw leaves the hands free")
	press_key(KEY_G)
	verify(game.screw_inventory.is_empty() and first.state == BoardScrew.State.TRAY and first.global_position.is_equal_approx(home) and pile.get_meta(&"remaining") == 8, "G returns one screw to the same pile")
	for _index in game.screw_instances.size():
		await click(pile)
	verify(game.screw_inventory.size() == 1 and game.screw_inventory[BoardScrew.DEFINITION_ID].size() == 8, "Eight clicks on the same target collect eight individual screws")
	verify(pile.get_meta(&"remaining") == 0 and pile.collision_layer == 0, "An empty pile is no longer a pickup target")
	press_key(KEY_G)
	verify(pile.get_meta(&"remaining") == 1 and pile.collision_layer == 1, "Returning one screw reactivates an empty pile")
	await click(pile)
	await fit(&"standoff")
	await fit(&"board")
	var other_type := "startech.screw6_32"
	var extra_screws: Array[BoardScrew] = []
	for number in range(100, 228):
		var extra := BoardScrew.new()
		game.add_child(extra)
		extra.setup(number, Vector3.ZERO, 32, other_type)
		extra_screws.append(extra)
		game.interact_with_screw(extra)
	verify(game.screw_inventory.size() == 2 and game.screw_inventory[other_type].size() == 128, "Types sharing a thread designation are stored separately and stacks go past conventional limits")
	press_key(KEY_F)
	verify(game.selected_screw_type == other_type, "F cycles to the alternative stack")
	await click(game.screw_targets[0])
	verify(game.occupied_screw_holes.is_empty() and game.screw_inventory[other_type].size() == 128, "Wrong type does not fill the hole or decrement the stack")
	press_key(KEY_F)
	for index in game.screw_targets.size():
		var screw: BoardScrew = game.screw_instances[game.screw_instances.size() - 1 - index]
		var hole: Area3D = game.screw_targets[index]
		await click(hole)
		verify(game.occupied_screw_holes.get(index) == screw and screw.state == BoardScrew.State.SEATED and screw.visible, "Screw #%d remains the same object in an arbitrary free hole" % screw.serial)
		verify(game.fastened_screw_count() == index and hole.collision_layer == 0, "Seated screw reserves the hole without counting as tightened")
		await click(screw)
		verify(screw.state == BoardScrew.State.FASTENED, "Screw #%d tightens independently" % screw.serial)
	verify(game.fastened_screw_count() == 8 and not game.screw_inventory.has(BoardScrew.DEFINITION_ID) and game.selected_screw_type == other_type, "The empty stack disappears and the next type becomes active")
	game.screw_inventory.erase(other_type)
	game.selected_screw_type = ""
	for extra in extra_screws:
		extra.queue_free()
	game.refresh_parts()
	await grab(&"cpu")
	game.rotate_part(-game.held_turn)
	await click(game.slot_nodes[&"cpu"].target)
	verify("压杆" in game.status.text and not game.installed.has(&"cpu"), "CPU lock must be opened")
	game.return_part()
	await click(game.latch_target)
	await fit(&"cpu")
	await click(game.latch_target)
	verify(not game.cpu_latch_open, "CPU latch closes")
	await fit(&"ram_a")
	await fit(&"ram_b")
	await fit(&"ssd")
	verify(is_equal_approx(game.ssd_lock_model.rotation.y, PI / 2.0), "M.2 retainer starts clear of the PCB")
	await click(game.ssd_lock)
	verify(game.ssd_fastened and is_zero_approx(game.ssd_lock_model.rotation.y), "M.2 retainer closes over the PCB")
	await fit(&"cooler")
	await fit(&"psu")
	await fit(&"fan")
	await click(radiator)
	verify(game.radiator_installed and "超 38 mm" in game.diagnostics.text, "Front radiator limits GPU to 300 mm")
	await grab(&"gpu")
	game.rotate_part(-game.held_turn)
	await click(game.slot_nodes[&"gpu"].target)
	verify(not game.installed.has(&"gpu") and game.held_part == &"gpu" and "38 mm" in game.status.text, "GPU physically rejected by scenario rule")
	game.return_part()
	await click(radiator)
	verify(not game.radiator_installed and "余 17 mm" in game.diagnostics.text, "Baseline restores GPU clearance")
	await fit(&"gpu")
	await click(radiator)
	verify(not game.radiator_installed and "38 mm" in game.status.text, "Radiator cannot occupy installed GPU space")
	await click(game.cable_ports[&"board"].start)
	await click(game.cable_ports[&"gpu"].end)
	verify(not game.connected.has(&"gpu") and game.selected_cable == &"board", "Reject mismatched cable")
	await click(game.cable_ports[&"board"].end)
	for id: StringName in game.CONNECTIONS:
		if id == &"board":
			continue
		await click(game.cable_ports[id].start)
		await click(game.cable_ports[id].end)
		verify(game.connected.has(id), "Cable seated: %s" % id)
	await click(power)
	verify(game.powered and "模拟自检通过" in game.status.text, "Fully assembled PC passes simulated POST")
	await click(power)
	verify(not game.powered, "Power switch shuts down")
	await click(game.gpu_removal)
	verify(game.installed.has(&"gpu"), "GPU cannot be removed while connected")
	await click(game.cable_ports[&"gpu"].end)
	await click(game.gpu_removal)
	verify(not game.installed.has(&"gpu") and game.held_part == &"gpu", "GPU removal requires disconnect and lifts the part")
	game.return_part()
	await click(radiator)
	verify(game.radiator_installed, "Front radiator can be fitted after GPU removal")
	game.reset_build()
	verify(game.connected.is_empty() and game.installed.is_empty() and not game.radiator_installed and game.occupied_screw_holes.is_empty(), "Reset clears scenario state")
	verify(game.screw_inventory.is_empty() and game.selected_screw_type.is_empty() and game.fastened_screw_count() == 0 and first.state == BoardScrew.State.TRAY and first.global_position.is_equal_approx(home), "Reset restores the original screw instances to the tray")
	await click(pile)
	verify(not game.screw_inventory.is_empty(), "An original screw is stocked before resetting")
	await check_reset_hold(first, pile)


func reset_key(pressed: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_R
	event.pressed = pressed
	event.echo = echo
	root.push_input(event)


func check_reset_hold(first: BoardScrew, pile: Area3D) -> void:
	var display = game.guide_display
	reset_key(true)
	await physics_frame
	verify(display._reset_panel.visible and not game.screw_inventory.is_empty(), "Reset starts with work-order feedback and preserves the bag")
	game._physics_process(0.52)
	verify(display._reset_progress.value > 0.4 and display._reset_progress.value < 0.6, "Work order shows partial hold progress")
	reset_key(false)
	await physics_frame
	verify(not display._reset_panel.visible and first.state != BoardScrew.State.TRAY, "Releasing R preserves the screw")
	reset_key(true)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game._physics_process(1.3)
	verify(not display._reset_panel.visible and not game.screw_inventory.is_empty(), "Losing focus cancels reset")
	reset_key(false)
	reset_key(true)
	game._physics_process(0.80)
	reset_key(true, true)
	game._physics_process(0.39)
	verify(not game.screw_inventory.is_empty(), "Key repeat does not complete the hold early")
	game._physics_process(0.03)
	verify(game.screw_inventory.is_empty() and first.state == BoardScrew.State.TRAY and first.visible and pile.get_meta(&"remaining") == 8, "Full R hold refills the pile and clears inventory")
	reset_key(false)


func find_target(kind: StringName) -> Area3D:
	for child in game.get_children():
		if child is Area3D and child.get_meta(&"kind") == kind:
			return child
	return null
