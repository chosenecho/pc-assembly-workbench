extends "res://input/xr/precision_xr_regression.gd"
## Exercise the shared local guide with real controller trackers and desktop mouse input.
const PALM_DOWN := Basis(Vector3.RIGHT, -PI * 0.5)


func run() -> void:
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	verify(game.cable_ports.size() == 6, "The main scene builds all six connector pairs")
	if failures:
		quit(1)
		return
	game.set_physics_process(false)
	game.set_precision_mode(true)
	session = game.precision
	# Isolate cable work. The full precision regression assembles these prerequisites.
	for part: StringName in game.parts:
		game.installed[part] = true
	game.refresh_parts()
	for hand in XRAdapter.HAND_TRACKERS:
		var tracker := XRControllerTracker.new()
		tracker.name = hand
		XRServer.add_tracker(tracker)
		trackers.append(tracker)
	game.add_child(adapter)
	game.precision_xr = adapter
	adapter.attach(session)
	game.hud_canvas.hide()
	for hand in 2:
		input(hand, PARK)
	tick(4)
	for id: StringName in game.CONNECTIONS:
		_check_cable(id)
	_check_cleanup()
	adapter.stop()
	game.precision_xr = null
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	game.hud_canvas.show()
	_check_desktop()
	print("Cable guide regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))


func _hand(point: Vector3, rotation := Basis.IDENTITY, trigger := 0.50) -> void:
	input(1, Transform3D(rotation * PALM_DOWN, point), trigger)
	tick()


func _pick(id: StringName) -> void:
	input(1, PARK)
	tick(3)
	_hand(game.cable_ports[id].start.global_position)
	verify(session.cable_id == id, "%s selectable with a tracked pinch" % id)


func _check_cable(id: StringName) -> void:
	_pick(id)
	if session.cable_id != id:
		return
	var guide: Node3D = session.cable_guide
	var at: Vector3 = game.cable_ports[id].end.global_position
	var mouth := at + Vector3.UP * 0.012
	var offset := Vector3.RIGHT * 0.003
	var axis := Vector3(0.75, 0.45, -0.5).normalized()
	var tilted := Basis(axis, deg_to_rad(16))
	_hand(mouth + offset)
	verify(guide.is_visible_in_tree() and guide.caption.is_visible_in_tree() and guide.arrow.visible and not guide.arc.visible, "%s shows the local position arrow with the XR canvas hidden" % id)
	verify("机箱后板" in guide.caption.text and "3.0 mm" in game.status.text and guide.arrow.global_basis.y.normalized().dot(Vector3.LEFT) > 0.999, "%s 3 mm offset points toward chassis rear" % id)
	_hand(at + offset, Basis.IDENTITY, 0.9)
	verify(not game.connected.has(id) and not session.guide_entered, "%s rejects off-center press" % id)
	_hand(mouth, tilted)
	verify(not guide.arrow.visible and guide.arc.visible and "顺时针" in guide.caption.text and "16°" in guide.caption.text and guide.arc.global_basis.z.dot(-axis) > 0.999, "%s arc follows the shortest rotation around an oblique axis" % id)
	_hand(at, tilted, 0.9)
	verify(not game.connected.has(id) and not session.guide_entered, "%s rejects a 16-degree press" % id)
	_hand(mouth + offset, tilted)
	verify(guide.arrow.visible and guide.arc.visible and "3.0 mm" in guide.caption.text and "16°" in guide.caption.text, "%s shows simultaneous position and angular correction" % id)
	_hand(at)
	verify(not session.guide_entered and guide.arrow.global_basis.y.normalized().dot(Vector3.UP) > 0.999 and "抬起" in guide.caption.text, "%s entering below the approach band asks to lift" % id)
	_hand(at + Vector3.UP * 0.052)
	verify(not guide.is_visible_in_tree() and session.cable_hint.is_empty() and "抬起" not in game.status.text, "%s clears the local guide and status beyond 50 mm" % id)
	_hand(mouth + Vector3.RIGHT * 0.0024, Basis(Vector3.UP, deg_to_rad(11.9)))
	verify(session.guide_entered and guide.arrow.visible and not guide.arc.visible and "沿轴压入" in guide.caption.text and "扳机" in guide.caption.text and guide.arrow.global_basis.y.normalized().dot(Vector3.DOWN) > 0.999, "%s retains the 2.5 mm / 12 degree tolerance and requests a real axial press" % id)
	_hand(at)
	verify(not game.connected.has(id), "%s waits for pressure" % id)
	_hand(at, Basis.IDENTITY, 0.9)
	verify(game.connected.has(id) and session.cable_id == &"" and not guide.is_visible_in_tree() and session.cable_hint.is_empty() and "已接好" in game.status.text, "%s clears the guide while retaining the completion receipt" % id)


func _check_cleanup() -> void:
	var id := &"board"
	game.connected.erase(id)
	game.refresh_parts()
	_pick(id)
	if session.cable_id != id:
		return
	var guide: Node3D = session.cable_guide
	var mouth: Vector3 = game.cable_ports[id].end.global_position + Vector3.UP * 0.012
	var camera: Camera3D = root.get_camera_3d()
	var original := camera.global_transform
	for side: float in [-1.0, 1.0]:
		camera.global_position = mouth + Vector3(side * 0.4, 0.15, 0.04)
		camera.look_at(mouth)
		_hand(mouth + Vector3.FORWARD * 0.004, Basis(Vector3.FORWARD, deg_to_rad(16)))
		verify(guide.arrow.global_basis.y.normalized().dot(Vector3.BACK) > 0.999 and guide.arc.global_basis.z.dot(Vector3.BACK) > 0.999 and "机箱底脚" in guide.caption.text and "逆时针" in guide.caption.text, "Opposite observer positions retain the same physical directions")
	camera.global_transform = original
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		for sign_value: float in [-1, 1]:
			_hand(mouth, Basis(axis, sign_value * deg_to_rad(16)))
			verify(guide.arc.global_basis.z.dot(-sign_value * axis) > 0.999, "Twist and both tilt axes have a signed correction")
	session.toggle_guides()
	verify(not guide.visible, "Tab hides the optional local drawing")
	session.toggle_guides()
	verify(guide.visible, "Tab restores the active local drawing")
	var before_loss: String = guide.caption.text
	var before_arc: Transform3D = guide.arc.global_transform
	input(1, PARK, 0.0, 0.0, LOW)
	tick(3)
	verify(guide.is_visible_in_tree() and guide.caption.text == before_loss and guide.arc.global_transform.is_equal_approx(before_arc), "Brief tracking loss freezes the guide with the same wrist pose")
	tick(37)
	verify(not guide.visible and session.cable_id == &"" and not game.connected.has(id), "Sustained tracking loss clears the cable and both cues")
	_pick(id)
	_hand(mouth + Vector3.RIGHT * 0.004)
	input(1, PARK)
	tick()
	verify(not guide.visible and session.cable_hint.is_empty(), "Releasing pinch dismisses the local guide and status")
	_pick(id)
	_hand(mouth + Vector3.RIGHT * 0.004)
	session.set_running(false)
	verify(not guide.visible and session.cable_hint.is_empty(), "Leaving precision mode clears a live hint")
	session.set_running(true)


func _mouse_at(point: Vector3, click: bool) -> void:
	var desktop: Node3D = game.precision_desktop
	desktop.orbit.focus_point(point, 0.34)
	desktop.orbit.snap_to_goal()
	var screen: Vector2 = game.fixed_camera.unproject_position(point)
	var move := InputEventMouseMotion.new()
	move.position = screen
	root.push_input(move, true)
	game._physics_process(STEP)
	if click:
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = screen
			event.pressed = pressed
			root.push_input(event, true)


func _turn_key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _check_desktop() -> void:
	var id := &"board"
	var source: Vector3 = game.cable_ports[id].start.global_position
	var socket: Vector3 = game.cable_ports[id].end.global_position
	_mouse_at(source, true)
	for frame in 26:
		game._physics_process(STEP)
	verify(session.cable_id == id, "Desktop click takes the same plug")
	var guide: Node3D = session.cable_guide
	_mouse_at(socket + Vector3.RIGHT * 0.008, false)
	for frame in 40:
		game._physics_process(STEP)
	var translated_frames := 0
	for frame in 120:
		game._physics_process(STEP)
		if guide.is_visible_in_tree() and "机箱后板" in guide.caption.text and "平移" in guide.caption.text:
			translated_frames += 1
	verify(translated_frames == 120 and not game.connected.has(id), "A stationary off-center mouse retains actionable translation feedback for two seconds")
	verify("方向键" in game.precision_desktop.readout(), "Desktop turn controls are advertised at the socket")
	_turn_key(KEY_UP)
	_turn_key(KEY_UP)
	for frame in 35:
		game._physics_process(STEP)
	verify(guide.arrow.visible and guide.arc.visible and "16°" in guide.caption.text and guide.arc.global_basis.z.dot(game.fixed_camera.global_basis.x) > 0.999, "Two desktop tilt steps give a persistent 16-degree corrective arc beside the lateral arrow")
	_turn_key(KEY_DOWN)
	_turn_key(KEY_DOWN)
	_turn_key(KEY_LEFT)
	_turn_key(KEY_LEFT)
	for frame in 35:
		game._physics_process(STEP)
	verify(guide.arc.visible and guide.arc.global_basis.z.dot(game.fixed_camera.global_basis.y) > 0.999, "Horizontal turn keys use the second view-relative wrist axis")
	_turn_key(KEY_RIGHT)
	_turn_key(KEY_RIGHT)
	_mouse_at(socket, false)
	for frame in 35:
		game._physics_process(STEP)
	var ready_frames := 0
	for frame in 120:
		game._physics_process(STEP)
		if guide.is_visible_in_tree() and "沿轴压入" in guide.caption.text and "左键" in guide.caption.text:
			ready_frames += 1
	verify(ready_frames == 120 and not game.connected.has(id), "Centering the mouse sustains the insertion prompt and waits for the click")
	_mouse_at(socket, true)
	var click_requests := 0
	var narrated_press := false
	for frame in 35:
		game._physics_process(STEP)
		if guide.is_visible_in_tree():
			click_requests += int("左键" in guide.caption.text)
			narrated_press = narrated_press or "正在" in guide.caption.text
	verify(click_requests == 0 and narrated_press, "The running press tells the player it is inserting and never asks for a second click")
	verify(game.connected.has(id) and not guide.is_visible_in_tree(), "Desktop click presses the plug and removes the drawing")
