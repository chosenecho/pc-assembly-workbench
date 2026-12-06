extends "res://input/desktop/precision_desktop_regression.gd"
## The North rear fan overlaps the rear corner motherboard screw. Cycle only
## that fan through the normal mouse controls and retain adjacent work.

func _run() -> void:
	root.size = Vector2i(1600, 900)
	bench = Main.instantiate()
	root.add_child(bench)
	bench.set_physics_process(false)
	desktop = bench.precision_desktop
	tools = bench.precision.tools
	for id: StringName in [&"standoff", &"board", &"cpu", &"ssd", &"ram_a", &"ram_b", &"psu"]:
		bench.installed[id] = true
	bench.ssd_fastened = true
	for i in bench.screw_targets.size():
		var screw: BoardScrew = bench.screw_instances[i]
		screw.seat(bench.screw_targets[i].global_position)
		bench.occupied_screw_holes[i] = screw
		var entry := tools._board_entry(i, screw)
		if i == 0:
			entry.depth = entry.pitch
		elif i > 1:
			entry.depth = entry.travel
		entry.update_head()
	bench.refresh_parts()
	_expect(bench.connect_cable(&"cpu_1"), "Unrelated EPS lead starts connected")
	var corner: Fasteners.Fastener = tools.board_fasteners[0]
	var neighbor: Fasteners.Fastener = tools.board_fasteners[1]
	_expect(bench.installation_issue(&"gpu").is_empty(), "PCIe card may be fitted while the board has two screws left")
	_install_fan()
	_click(tools.driver_rest.origin, &"pick_driver")
	_drive(corner, &"obstructed")
	_expect(corner.depth == corner.pitch, "Rear fan blocks the corner screw without losing its partial depth")
	_drive(neighbor, &"tight")
	_expect(neighbor.complete(), "The same fan leaves the next motherboard screw accessible")
	desktop.set_view_preset(3, true)
	for screw: Fasteners.Fastener in tools.mount_fasteners[&"fan"]:
		_drive(screw, &"tight")
	_park_driver()
	var fan: Node3D = bench.slot_nodes[&"fan"].model
	var lead: Dictionary = bench.cable_ports[&"rear_fan"]
	desktop.set_view_preset(1, true)
	_click(lead.start.global_position, &"pick_cable")
	_click(lead.end.global_position, &"connect_cable")
	_expect(bench.connected.has(&"rear_fan"), "Rear fan lead connects to SYS_FAN1")
	_click(fan.global_position, &"blocked")
	_expect(bench.installed.has(&"fan") and tools.secured(&"fan"), "Connected and fastened fan remains mounted")
	_click(lead.end.global_position, &"disconnect_cable")
	_click(fan.global_position, &"blocked")
	_expect(not bench.connected.has(&"rear_fan") and bench.installed.has(&"fan"), "Unplugging does not release the screws")
	_click(tools.driver_rest.origin, &"pick_driver")
	desktop.set_view_preset(3, true)
	for screw: Fasteners.Fastener in tools.mount_fasteners[&"fan"]:
		_drive(screw, &"loose")
	_park_driver()
	desktop.set_view_preset(1, true)
	_click(fan.global_position, &"remove_mount")
	_expect(not bench.installed.has(&"fan"), "Released rear fan lifts out via its mouse target")
	if not bench.installed.has(&"fan"):
		_click(tools.driver_rest.origin, &"pick_driver")
		_drive(corner, &"tight")
		_park_driver()
		_expect(corner.complete() and bench.precision_board_available(), "Same corner screw tightens after moving the fan")
		_install_fan()
		_expect(tools.mount_clear(&"fan") and not bench.connected.has(&"rear_fan"), "Refitting the fan leaves its screws loose and its lead disconnected")
	_expect(bench.connected.has(&"cpu_1"), "Unrelated EPS cable stays connected throughout rework")
	_expect(bench.installed.has_all([&"cpu", &"ssd", &"ram_a", &"ram_b"]) and bench.ssd_fastened, "Fan rework keeps the preloaded board intact")
	print("Board rework failures: ", failures)
	quit(int(failures > 0))


func _install_fan() -> void:
	_click(bench.source_nodes[&"fan"].model.global_position, &"pick_part")
	_click(bench.slot_nodes[&"fan"].model.global_position, &"install_part")
	_expect(bench.installed.has(&"fan"), "Rear fan seats via normal mouse pickup and insertion")


func _click(point: Vector3, kind: StringName) -> void:
	var at := _aim_at(point)
	_left(true, at)
	_expect(desktop._hover.get("kind") == kind, "Click resolves to %s (got %s)" % [kind, desktop._hover.get("kind")])
	_left(false, at)
	_ticks(110)


func _drive(entry: Fasteners.Fastener, expected: StringName) -> void:
	var at := _aim_at(entry.contact_point())
	_left(true, at)
	_expect(desktop._hover.get("kind") == &"drive_screw", "Click resolves to the screw")
	for i in 180:
		_ticks(1)
		if tools.driver_stop_reason != &"":
			break
	var tip := tools.driver.global_transform * tools.DRIVER_TIP_OFFSET
	print("%s hole %d: stop=%s, tip gap %.1f mm, depth %.3f mm" % [entry.part, entry.index + 1, tools.driver_stop_reason, tip.distance_to(entry.contact_point()) * 1000, entry.depth * 1000])
	_expect(tools.driver_stop_reason == expected, "Driver reaches %s" % expected)
	_left(false, at)
	_ticks(12)


func _park_driver() -> void:
	var at := Vector2(600, 300)
	desktop.handle_input(_mouse(MOUSE_BUTTON_RIGHT, true, at))
	desktop.handle_input(_mouse(MOUSE_BUTTON_RIGHT, false, at))
	_ticks(110)
