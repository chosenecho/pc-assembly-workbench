extends SceneTree
## Run against the normal workbench scene with deterministic hand samples.

const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const STEP := 1.0 / 60.0
const TRANSFER_HEIGHT := 1.30
const SCREW_APPROACH := 0.014
const SIDE_CLEARANCE := 0.080

var game: Node3D
var session: Node3D
var tools: Fasteners
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	session = game.precision
	tools = session.tools
	check(game.training_ready and game.precision_xr == null, "normal startup chooses desktop input")
	check(tools.can_stow_driver(tools.driver_rest), "default rest fits the tool area")
	hand(tools.driver_rest, true, true)
	check(tools.driver_hand == 1, "driver is picked up with grip")
	check_cover()
	check_board()
	check_cooler_mount()
	check_mounts_and_post()
	print("Electric driver regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func check_cover() -> void:
	var cover: Node3D = session.controls.m2_cover
	var first: Fasteners.Fastener = cover.screws[0]
	var second: Fasteners.Fastener = cover.screws[1]
	var pose := tip_pose(first)
	move_driver(pose, true, true, 1)
	for frame in 12:
		hand(pose, true, true, 1)
	check(first.complete(), "trigger held during grab must be released before start")
	hand(pose, true, false)
	var missed := pose.translated(pose.basis.z * SCREW_APPROACH)
	hand(missed, true, true, 1)
	for frame in 12:
		hand(pose, true, true, 1)
	check(first.complete() and tools.driver_stop_reason == &"alignment", "contact after a missed start requires a new press")
	hand(pose, true, false)
	var roll := 0.0
	var depth := first.depth
	for frame in 10:
		hand(tip_pose(first), true, true, 1)
		if frame == 0:
			roll = tools._spindle_roll
	check(first.depth < depth and first.depth > 0.0 and tools.driver_running, "stationary hand drives the M.2 screw in reverse")
	check(is_zero_approx(wrapf(tools._spindle_roll - roll - (depth - first.depth) * TAU / first.pitch, -PI, PI)), "spindle matches accepted screw rotation")
	depth = first.depth
	move_driver(tip_pose(second), true, true, 0)
	for frame in 6:
		hand(tip_pose(second), true, true, 0)
	check(first.depth == depth and second.complete() and tools.driver_reverse and tools.driver_stop_reason == &"alignment", "held input locks target and direction")
	drive(first, true, &"loose")
	drive(second, true, &"loose")
	check(first.depth == 0.0 and second.depth == 0.0 and cover._screws_released(), "M.2 screws stop and remain captive")
	stow_driver()
	check(tools.driver_hand < 0, "rest releases ownership")
	var seat: Transform3D = cover.seat_pose()
	hand(seat, true, false)
	hand(seat.translated_local(Vector3.UP * 0.016), true, false)
	var tray: Transform3D = cover.tray_pose()
	hand(overhead(seat), true, false)
	hand(overhead(tray), true, false)
	hand(tray, false, false)
	check(cover.removed(), "loose M.2 cover lifts vertically and parks")
	# Stage the SSD lock and peeled liner to isolate the cover and motor interaction.
	game.installed[&"ssd"] = true
	game.ssd_fastened = true
	cover.liner_peeled = true
	hand(tray, true, false)
	hand(overhead(tray), true, false)
	hand(overhead(seat), true, false)
	hand(seat.translated_local(Vector3.UP * 0.012), true, false)
	hand(seat, false, false)
	check(cover.can_drive(), "refitted M.2 cover exposes its screw targets")
	hand(tools.driver_rest, true, false)
	drive(first, false, &"tight")
	drive(second, false, &"tight")
	check(cover.replaced(), "M.2 cover reaches assembly completion only after both screws tighten")


func check_board() -> void:
	stow_driver()
	# Stage the chassis and tray, then seat and drive each physical board screw.
	game.installed[&"standoff"] = true
	game.installed[&"board"] = true
	game.refresh_parts()
	for i in game.screw_targets.size():
		var screw: Node3D = game.screw_instances[i]
		var head: Vector3 = screw.to_global(Vector3.UP * Fasteners.BOARD_HEAD_HEIGHT)
		var pickup := Transform3D(screw.global_basis, head)
		sample_screw(pickup, true)
		var hole: Node3D = game.screw_targets[i]
		seat_board_screw(pickup, hole.global_transform)
	check(game.occupied_screw_holes.size() == game.screw_targets.size(), "board screws still seat by pinch and release")
	hand(tools.driver_rest, true, false)
	for i: int in game.occupied_screw_holes:
		var target := tools._board_entry(i, game.occupied_screw_holes[i])
		drive(target, false, &"tight")
	check(game.precision_board_available(), "all board screws reach FASTENED")
	if not game.occupied_screw_holes.has(0):
		return
	var first := tools._board_entry(0, game.occupied_screw_holes[0])
	drive(first, true, &"loose")
	check(not game.precision_board_available(), "loosening a board screw removes the board completion gate")
	stow_driver()
	var pickup := Transform3D(first.screw.global_basis, first.contact_point())
	sample_screw(pickup, true)
	check(tools.held_screws.get(1) == first.screw and not game.occupied_screw_holes.has(0), "fully loosened board screw can be removed by hand")
	seat_board_screw(pickup, first.anchor.global_transform)
	hand(tools.driver_rest, true, false)
	if game.occupied_screw_holes.has(0):
		drive(tools._board_entry(0, game.occupied_screw_holes[0]), false, &"tight")
	check(game.precision_board_available(), "reseated board screw restores the completion gate after tightening")


func check_cooler_mount() -> void:
	var mount: Node3D = session.controls.cooler_mount
	var stock: CoolerMount.Piece = mount._stock_screws[0]
	drive(stock.fastener, true, &"loose")
	check(stock.state == CoolerMount.State.LOOSE and mount._can_pick(stock), "factory screw remains on board and can be picked after reverse")
	drive(stock.fastener, false, &"tight")
	check(stock.state == CoolerMount.State.ON_BOARD and not mount._can_pick(stock), "retightening restores the factory screw hold")
	for piece: CoolerMount.Piece in mount._stock_screws:
		drive(piece.fastener, true, &"loose")
		check(mount.store_to_bag(piece), "loose factory screw can be stored")
	# Stage installed rails and spacers, then tighten the seated kit screws.
	for piece: CoolerMount.Piece in mount._kit_screws:
		piece.state = CoolerMount.State.ON_BOARD
		mount._seat_piece(piece, piece.index)
		drive(piece.fastener, false, &"tight")
	check(mount.ready_for_cooler(), "all kit screws reach FIXED and enable the cooler")


func check_mounts_and_post() -> void:
	stow_driver()
	# Follow the work order: fasten the tower before fitting the rear fan.
	for id: StringName in game.parts:
		if id != &"fan":
			game.installed[id] = true
	game.refresh_parts()
	hand(tools.driver_rest, true, false)
	var sides: Array = tools.mount_fasteners[&"cooler"]
	drive(sides[0], false, &"obstructed")
	check(not tools.secured(&"cooler"), "center fan blocks the SecuFirm2 bridge screws until removed")
	check(game.set_cooler_fan_removed(true), "center fan removes cleanly when CPU_FAN is unplugged")
	for turn in 3:
		for target: Fasteners.Fastener in sides:
			drive(target, false, &"alternate" if turn == 0 and target.index == 0 else &"")
			check(target.depth <= sides[1 - target.index].depth + target.alternate_lead + Fasteners.END_TOLERANCE, "cooler screw honors the opposite side lead")
	check(tools.secured(&"cooler"), "alternating sides fastens the cooler")
	stow_driver()
	check(game.set_cooler_fan_removed(false), "center fan refits between the twin towers after fastening")
	game.installed[&"fan"] = true
	for id: StringName in game.CONNECTIONS:
		game.connected[id] = true
	game.refresh_parts()
	var ports: RefCounted = game.manual_training.procedures
	ports.perform(45, &"power_sw", &"jfp1_power")
	ports.perform(52, &"video_cable", &"gpu_dp")
	ports.perform(52, &"monitor", &"monitor_dp_input")
	ports.perform(52, &"keyboard", &"rear_usb")
	ports.perform(52, &"ac_cord", &"psu_ac")
	ports.perform(52, &"psu_switch", &"switch_i")
	game.power_on()
	check(game.post_passed() and not game.missing_for_post().is_empty(), "POST and outstanding mechanical work are independent")
	game.power_on()
	hand(tools.driver_rest, true, false)
	for id in [&"gpu", &"fan", &"psu"]:
		for target: Fasteners.Fastener in tools.mount_fasteners[id]:
			drive(target, false, &"tight")
		check(tools.secured(id), "%s fasteners reach fully secured" % id)
	check(game.missing_for_post().is_empty(), "fastener completion clears the POST requirements")
	game.power_on()
	check(game.powered and tools.driver_stop_reason == &"interrupted", "POST succeeds and immediately interrupts driver input")
	game.power_on()
	check(not game.powered, "case power button shuts down after POST")
	game.reset_build()
	check(tools.driver_hand < 0 and not tools.driver_running and tools.driver.global_transform.is_equal_approx(tools.driver_rest), "workbench reset returns the idle driver to its rest")


func drive(target: Fasteners.Fastener, reverse: bool, reason: StringName) -> void:
	move_driver(tip_pose(target), true, false)
	for frame in 150:
		hand(tip_pose(target), true, true, int(reverse))
		if tools.driver_stop_reason != &"":
			break
	if reason.is_empty():
		check(tools.driver_stop_reason in [&"tight", &"alternate"], "cooler pass stops at a mechanical limit")
	else:
		check(tools.driver_stop_reason == reason, "%s %d reaches %s (got %s)" % [target.part, target.index, reason, tools.driver_stop_reason])
	var stopped := target.depth
	hand(tip_pose(target), true, true, int(reverse))
	check(target.depth == stopped and not tools.driver_running, "held trigger stays stopped at the limit")
	hand(tip_pose(target), true, false)


func tip_pose(target: Fasteners.Fastener) -> Transform3D:
	var axis := target.outward()
	var up := Vector3.FORWARD if absf(axis.dot(Vector3.UP)) > 0.95 else Vector3.UP
	return Transform3D(Basis.looking_at(-axis, up), target.contact_point() + axis * -Fasteners.DRIVER_TIP_OFFSET.z)


static func overhead(pose: Transform3D) -> Transform3D:
	pose.origin.y = maxf(pose.origin.y, TRANSFER_HEIGHT)
	return pose


static func driver_waypoints(start: Transform3D, destination: Transform3D, rest: Transform3D, toward_screw: bool) -> Array[Transform3D]:
	var points: Array[Transform3D] = []
	if absf(start.basis.z.y) < 0.3 and start.origin.distance_to(rest.origin) > 0.05:
		# Horizontal screw heads need an axial withdrawal before rising past the case.
		start = start.translated(start.basis.z * SIDE_CLEARANCE)
		points.append(start)
	points.append(overhead(start))
	var entry := destination
	if toward_screw:
		var gap := SCREW_APPROACH if absf(entry.basis.z.y) >= 0.3 else SIDE_CLEARANCE
		entry = entry.translated(entry.basis.z * gap)
	points.append(overhead(entry))
	points.append(entry)
	if toward_screw:
		points.append(destination)
	return points


func move_driver(destination: Transform3D, toward_screw: bool, press: bool, direction := -1) -> void:
	for pose in driver_waypoints(tools.driver.global_transform, destination, tools.driver_rest, toward_screw):
		hand(pose, true, press, direction)


func stow_driver() -> void:
	move_driver(tools.driver_rest, false, false)
	hand(tools.driver_rest, false, false)


func seat_board_screw(pickup: Transform3D, hole: Transform3D) -> void:
	sample_screw(overhead(pickup), true)
	sample_screw(overhead(hole), true)
	sample_screw(hole.translated_local(Vector3.UP * 0.005), false)


func hand(pose: Transform3D, grip: bool, press: bool, direction := -1) -> void:
	session.set_hand(1, pose, false, grip, press, true)
	session.set_driver_input(1, direction)
	session.update_hands(STEP)


func sample_screw(pose: Transform3D, pinch: bool) -> void:
	# PrecisionFasteners maps the palm's +Z to the held screw's +Y.
	var fingers := Transform3D(Basis(pose.basis.x, -pose.basis.z, pose.basis.y), pose.origin)
	session.set_hand(1, fingers, pinch, false, false, true)
	session.update_hands(STEP)


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", description)
