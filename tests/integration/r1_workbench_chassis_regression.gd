extends SceneTree
## R1 integration regression: 4-zone workbench layout, complete Fractal North chassis
## with 7 routing anchors, high-res side panels, and 3-posture chassis switching.

const Main := preload("res://workbench/main.tscn")
const PCMachine := preload("res://core/pc_machine.gd")
const WorkbenchLayout := preload("res://platform/north_7700x/workbench_layout.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	game.set_physics_process(false)

	# 1. Verify 7 named RoutingAnchors on FractalNorthChassis
	var chassis: Node3D = game.get_node_or_null(^"FractalNorthChassis")
	_expect(chassis != null, "FractalNorthChassis exists as direct child")
	var anchors: Node3D = game.get_node_or_null(^"FractalNorthChassis/RoutingAnchors")
	_expect(anchors != null, "RoutingAnchors group exists under FractalNorthChassis")
	var expected_anchors := [
		"Grommet_Upper", "Grommet_ATX24", "Grommet_Lower",
		"Grommet_EPS", "Grommet_FrontIO", "Grommet_PSU_GPU", "Grommet_FrontFans",
	]
	for a_name: String in expected_anchors:
		var marker := anchors.get_node_or_null(a_name) if anchors != null else null
		_expect(marker is Marker3D, "Routing anchor %s exists" % a_name)

	# 2. Verify high-res delivery panels exist
	_expect(game.delivery_panels.glass_panel.get_node_or_null("HighResGlass") != null, "High-res glass side panel loaded")
	_expect(game.delivery_panels.cable_panel.get_node_or_null("HighResSteel") != null, "High-res steel side panel loaded")

	# 3. Verify 4-zone workbench dividers and all staging anchors strictly inside ESD mat
	_expect(game.get_node_or_null(^"WorkbenchZoneGuides") != null, "WorkbenchZoneGuides created")
	var mat_rect := Rect2(Vector2(-0.968, -0.320), Vector2(0.956, 0.660))
	for key: StringName in WorkbenchLayout.STAGING_ANCHORS:
		var pos: Vector3 = WorkbenchLayout.STAGING_ANCHORS[key]
		_expect(mat_rect.has_point(Vector2(pos.x, pos.z)), "Staging anchor %s inside ESD mat" % key)

	# 4. Verify pure-manual chassis HUD (no quick-flip buttons) & posture math API
	_expect(game.posture_buttons.is_empty() and is_instance_valid(game.posture_badge), "Quick-flip posture buttons removed in favor of manual carrying + read-only posture badge")
	_expect(game.chassis_posture == PCMachine.ChassisPosture.FLAT_BOARD, "Starts in FLAT_BOARD")
	var base_tf: Transform3D = chassis.transform
	var geom: MeshInstance3D = chassis.get_node(^"Geometry")

	# Switch to FLAT_BACK
	var r_back: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_back.ok, "Switch to FLAT_BACK succeeds")
	_expect(game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK, "Posture state is FLAT_BACK")
	_expect(game.machine.posture == PCMachine.ChassisPosture.FLAT_BACK, "PCMachine posture synced to FLAT_BACK")
	var back_aabb := geom.global_transform * geom.get_aabb()
	_expect(absf(back_aabb.position.y - 0.880) < 0.015, "FLAT_BACK rests near bench surface (y=%.4f)" % back_aabb.position.y)
	_expect(game.delivery_panels.transform.is_equal_approx(game.chassis_posture_delta(PCMachine.ChassisPosture.FLAT_BACK)), "Delivery panels follow FLAT_BACK")

	# Switch to UPRIGHT
	var r_up: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	_expect(r_up.ok, "Switch to UPRIGHT succeeds")
	_expect(game.chassis_posture == PCMachine.ChassisPosture.UPRIGHT, "Posture state is UPRIGHT")
	var up_aabb := geom.global_transform * geom.get_aabb()
	_expect(absf(up_aabb.position.y - 0.874) < 0.008, "UPRIGHT feet rest flush on service bed (y=%.4f)" % up_aabb.position.y)
	_expect(absf(up_aabb.get_center().z) < 0.015, "UPRIGHT chassis centered on Z (z=%.4f)" % up_aabb.get_center().z)

	# Flipping away from UPRIGHT while AC cord is plugged safely pulls external cords loose
	game.installed[&"psu"] = true
	game.refresh_parts()
	var r_ac: bool = game.physical_cables.toggle_ac_cord()
	_expect(r_ac and game.machine.cables[&"ac_cord"].connected_socket == &"psu_ac", "AC cord plugs into installed PSU")
	var r_flat: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)
	_expect(r_flat.ok and &"ac_cord" in r_flat.disconnected_external and game.manual_training.procedures.placed_target(52, &"ac_cord") == &"",
		"Flipping away from UPRIGHT disconnects external AC cord safely")
	_expect(chassis.transform.is_equal_approx(base_tf), "FLAT_BOARD restores exact original transform")
	# Unfastened board slips back when flipped
	game.machine.install_part(&"standoff")
	game.machine.install_part(&"board")
	game.installed[&"board"] = true
	var r_slip: Dictionary = game.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	_expect(r_slip.ok and &"board" in r_slip.slipped_parts, "Unfastened board slips on flip")
	_expect(not game.installed.has(&"board"), "Slipped board cleared from workbench.installed")

	# reset_build restores FLAT_BOARD cleanly
	game.reset_build()
	_expect(game.chassis_posture == PCMachine.ChassisPosture.FLAT_BOARD and chassis.transform.is_equal_approx(base_tf), "reset_build restores FLAT_BOARD")

	print("R1 workbench & chassis regression: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
