extends Node3D
## Magnified, touchable wiring bench. The manual owns every placement and the
## shared acceptance rules, including operations made through the handbook.

const SWITCH := preload("res://assets/assembly_library/cables/cable-front-power-led.scn")
const AUDIO := preload("res://assets/assembly_library/cables/cable-front-hd-audio.scn")
const USB_A := preload("res://assets/assembly_library/cables/cable-front-usb3-dual-a.scn")
const USB_C := preload("res://assets/assembly_library/cables/cable-front-type-e-usbc.scn")
const FAN := preload("res://assets/assembly_library/cables/cable-pwm-extension.scn")
const JFP := preload("res://assets/assembly_library/cables/socket-front-panel.scn")
const JAUD := preload("res://assets/assembly_library/cables/socket-hd-audio.scn")
const USB19 := preload("res://assets/assembly_library/cables/socket-usb3-19.scn")
const TYPE_E := preload("res://assets/assembly_library/cables/socket-type-e.scn")
const PWM := preload("res://assets/assembly_library/cables/socket-pwm-4.scn")
const ORIGIN := Vector3(-0.169, 0.882, 0.243)
const PCB := Color("234d46")
const INK := Color("e5f0e6")
const AMBER := Color("ffcc71")
# Source art, mating node, cable exit depth (m), engraved short label, sleeve color.
const PLUGS := {
	&"power_sw": [SWITCH, "MATE_PWR_SW", 0.009, "POWER SW", Color("eab55d")],
	&"hd_audio": [AUDIO, "MATE_HD_AUDIO", 0.016, "HD AUDIO", Color("a3b99a")],
	&"usb_a_lead": [USB_A, "MATE_USB3_19", 0.015, "USB-A  /  19 针", Color("679bc4")],
	&"usb_c_lead": [USB_C, "MATE_USB_TYPE_E", 0.023, "USB-C  /  Type-E", Color("c4a3b9")],
	&"fan_front_top": [FAN, "MATE_PWM_BOARD", 0.0084, "前上风扇  /  PWM", Color("e7ae6b")],
	&"fan_front_bottom": [FAN, "MATE_PWM_BOARD", 0.0084, "前下风扇  /  PWM", Color("80bfc1")],
}
# Board-local service positions. JAUD1 and JFP1 share the main board model's
# printed bottom-edge anchors. USB and front PWM headers use its free outer rim.
const HEADERS := {
	&"jfp1_power": [JFP, "MATE_FPANEL", "JFP1", Vector3(0.018, 0.009, 0.144)],
	&"jaud1": [JAUD, "MATE_AUDIO", "JAUD1", Vector3(-0.098, 0.009, 0.144)],
	&"front_usb_a_header": [USB19, "MATE_USB19", "USB 3.x  /  19 针", Vector3(0.107, 0.010, 0.119)],
	&"front_usb_c_header": [TYPE_E, "MATE_TYPE_E", "Type-E  /  USB-C", Vector3(0.111, 0.010, 0.004)],
	&"sys_fan2": [PWM, "MATE_PWM4", "SYS_FAN2", Vector3(0.097, 0.011, 0.143)],
	&"sys_fan3": [PWM, "MATE_PWM4", "SYS_FAN3", Vector3(0.058, 0.011, 0.144)],
	&"cpu_fan1": [PWM, "MATE_PWM4", "CPU_FAN1", Vector3.ZERO],
}
const STEPS := {45: [&"power_sw"], 46: [&"hd_audio"], 47: [&"usb_a_lead", &"usb_c_lead"], 48: [&"fan_front_top", &"fan_front_bottom"]}
const LOCATIONS := {45: "主板底边 JFP1 · 核对 1 脚和缺针", 46: "主板左下角 · 音频插头堵孔对缺针", 47: "主板 USB 接口 · 观察宽度与外壳缺口", 48: "机箱前框 · 分别追踪上、下风扇引线"}
const SOCKET_BASIS := Basis(Vector3.RIGHT, Vector3.BACK, Vector3.UP)
const DISPLAY_MESHES := preload("res://assets/closeup/io/IOMacro.res")
const LOOSE_TILT := -0.56
const DISPLAY_HEADERS := {
	&"jfp1_power": "JFP1", &"jaud1": "JAUD1", &"front_usb_a_header": "USB19", &"front_usb_c_header": "TYPE_E",
	&"sys_fan2": "PWM", &"sys_fan3": "PWM", &"cpu_fan1": "PWM",
}
# Shell, loose cable, insertion depth from the mating face to the cable exit.
const DISPLAY_LEADS := {
	&"power_sw": ["POWER_SW", "POWER_WIRES", 0.0254],
	&"hd_audio": ["HD_AUDIO", "AUDIO_WIRES", 0.0209],
	&"usb_a_lead": ["USB19_PLUG", "USB19_CABLE", 0.0242],
	&"usb_c_lead": ["TYPE_E_PLUG", "TYPEE_CABLE", 0.0241],
	&"fan_front_top": ["PWM_PLUG", "PWM_UPPER", 0.0204],
	&"fan_front_bottom": ["PWM_PLUG", "PWM_LOWER", 0.0204],
}

var _game: Node3D
var _training: RefCounted
var _tray: Node3D
var _case_wires: Node3D
var _message: Label3D
var _selected := &""
var _step := 0
var _options := {}
var _hits: Array[Dictionary] = []
var _marks := {}
var _installed := {}
var _xr_held := [false, false]

func setup(game: Node3D, training: RefCounted) -> void:
	_game = game
	_training = training
	position = ORIGIN
	_case_wires = Node3D.new()
	_case_wires.name = "InstalledHarnesses"
	add_child(_case_wires)
	refresh()

func focus_point() -> Vector3:
	return to_global(Vector3(0, 0.013, 0))

func is_active() -> bool:
	return _training != null and _training.active and STEPS.has(_step)

func refresh() -> void:
	if _training == null:
		return
	var number: int = _training.current_step() if _training.active else 0
	_sync_case_wires()
	if not STEPS.has(number):
		number = 0
	var choices: Dictionary = _training.options(number) if number != 0 else {}
	if _step == number and choices == _options:
		return
	if _step != number or not _contains_id(choices.get("sources", []), _selected):
		_selected = &""
	_step = number
	_options = choices
	_hits.clear()
	_marks.clear()
	if is_instance_valid(_tray):
		remove_child(_tray)
		_tray.queue_free()
		_tray = null
	if _step == 0:
		return
	_build_tray()
	_update_selection()

func click_at(screen_pt: Vector2) -> bool:
	refresh()
	if not is_active():
		return false
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return false
	var origin := to_local(camera.project_ray_origin(screen_pt))
	var direction := global_basis.inverse() * camera.project_ray_normal(screen_pt)
	if direction.y >= -0.03:
		return false
	var best_distance := INF
	var nearest: Dictionary = {}
	for hit in _hits:
		var box: AABB = hit.box
		var point: Variant = box.intersects_ray(origin, direction)
		if point != null:
			var distance := origin.distance_squared_to(point)
			if distance < best_distance:
				best_distance = distance
				nearest = hit
	if nearest.is_empty():
		return false
	_activate(nearest)
	return true

## Call after XR.sample(), in place of PrecisionSession.update_hands() for this
## physics tick. Advance the visible gloves here without advancing the ordinary tools.
func tick_xr(session: Node3D) -> void:
	if not is_active():
		return
	var consumed := false
	for i in session.hands.size():
		var hand: Dictionary = session.hands[i]
		if hand.get("frozen", false):
			continue
		var down: bool = hand.active and (hand.pinch or hand.press)
		var edge: bool = down and not _xr_held[i] and (hand.just_pinch or hand.just_press)
		_xr_held[i] = down
		if i < session.shown_hands.size():
			session.shown_hands[i].display(hand, true, get_physics_process_delta_time())
		if not edge or consumed:
			continue
		var local_point := to_local((hand.pose as Transform3D).origin)
		var best := INF
		var nearest: Dictionary = {}
		for hit in _hits:
			var box: AABB = hit.box
			if box.grow(0.006).has_point(local_point):
				var distance := box.get_center().distance_squared_to(local_point)
				if distance < best:
					best = distance
					nearest = hit
		if not nearest.is_empty():
			consumed = true
			_activate(nearest)
			session.emit_signal(&"feedback", i, 0.32)

func _activate(hit: Dictionary) -> void:
	var id: StringName = hit.id
	if hit.source:
		_selected = id if _selected != id else &""
		_update_selection()
		_game.status.text = _message.text
	elif _selected == &"":
		_message.text = "先选前排线头，再选主板上的针位。"
		_game.status.text = _message.text
	else:
		var source := _selected
		var number := _step
		var result: String = _training.perform(number, source, id)
		refresh()
		_game.status.text = result
		if _step == number and _selected == source:
			# Failed placements keep the plug in hand so another socket can be tried.
			_set_message(result)

func _contains_id(entries: Array, id: StringName) -> bool:
	for entry: Dictionary in entries:
		if entry.id == id:
			return true
	return false

func _build_tray() -> void:
	_tray = Node3D.new()
	_tray.name = "MagnifiedWiringBench"
	add_child(_tray)
	_box(_tray, Vector3(0, -0.003, 0), Vector3(0.383, 0.008, 0.232), Color("303d43"))
	_box(_tray, Vector3(0, 0.002, -0.046), Vector3(0.376, 0.004, 0.132), PCB)
	_box(_tray, Vector3(0, 0.002, 0.066), Vector3(0.376, 0.004, 0.087), Color("243139"))
	_message = _print(_tray, "", Vector3(0, 0.005, -0.097), 0.0085, INK)
	_display_mesh("WORKSURFACE", Vector3.UP * 0.004)
	var targets: Array = _options.targets
	var ports := {}
	if _step == 45:
		_build_jfp(targets)
	else:
		for i in targets.size():
			var id: StringName = targets[i].id
			var x := (i - (targets.size() - 1) / 2.0) * 0.110
			var center := Vector3(x, 0.022, -0.045)
			var foot := Vector3(x, 0.004, center.z)
			ports[id] = foot + Vector3.UP * (0.006 if id != &"front_usb_c_header" else 0.005)
			var spec: Array = HEADERS[id]
			# The large JFP1 specimen uses eightfold pitch on its dedicated page.
			var scale_factor := 7.9 / 20.32 if id == &"jfp1_power" else 1.0
			_display_mesh(DISPLAY_HEADERS[id], foot, Basis.from_scale(Vector3.ONE * scale_factor))
			_print(_tray, spec[2], Vector3(x, 0.005, 0.001), 0.010, INK)
			_hit(id, false, Vector3(x, 0.019, -0.028), Vector3(0.094, 0.045, 0.082))
	for i in STEPS[_step].size():
		var id: StringName = STEPS[_step][i]
		var x: float = (i - (STEPS[_step].size() - 1) / 2.0) * 0.153
		var center := Vector3(x, 0.023, 0.064)
		var placed: StringName = _training.procedures.placed_target(_step, id)
		if placed != &"" and ports.has(placed):
			var end: Vector3 = ports[placed]
			_display_mesh(DISPLAY_LEADS[id][0], end, Basis(Vector3.RIGHT, PI / 2))
			_seated_cable(id, end + Vector3.UP * float(DISPLAY_LEADS[id][2]), x)
			_print(_tray, "已接 · " + str(PLUGS[id][3]), Vector3(x, 0.006, 0.091), 0.009, Color("96d8b4"))
		elif _contains_id(_options.sources, id):
			_display_mesh(DISPLAY_LEADS[id][0], center, Basis(Vector3.RIGHT, LOOSE_TILT))
			_display_mesh(DISPLAY_LEADS[id][1], center)
			_print(_tray, PLUGS[id][3], Vector3(x, 0.006, 0.090), 0.010, INK)
			_marks[id] = _box(_tray, Vector3(x, 0.006, 0.104), Vector3(0.073, 0.0015, 0.002), AMBER)
			_hit(id, true, Vector3(x, 0.017, 0.063), Vector3(0.121, 0.042, 0.082))

func _build_jfp(choices: Array) -> void:
	# Same physical header for all three choices. Pin 10 is absent on the
	# near row. Pin 1 is opposite it, on the far left as viewed from the front.
	var center := Vector3(0, 0.020, -0.045)
	_display_mesh("JFP1", Vector3(center.x, 0.004, center.z))
	var pairs := {
		&"jfp1_led": [Vector2(-0.03048, 0.01016), Vector2(-0.108, -0.010), "PLED  2·4"],
		&"jfp1_power": [Vector2(0.01016, 0.01016), Vector2(0.090, -0.010), "PWR SW  6·8"],
		&"jfp1_reset": [Vector2(0.01016, -0.01016), Vector2(0.110, -0.069), "RESET  5·7"],
	}
	_print(_tray, "JFP1", Vector3(-0.108, 0.006, -0.070), 0.012, INK)
	_print(_tray, "1", Vector3(-0.050, 0.007, -0.073), 0.0068, AMBER)
	for entry: Dictionary in choices:
		var id: StringName = entry.id
		var pair: Array = pairs[id]
		var pins := center + Vector3(pair[0].x, 0, pair[0].y)
		var label_pos := Vector3(pair[1].x, 0.007, pair[1].y)
		var ledge := pins + Vector3(0, -0.0137, 0.0137 if pair[0].y > 0 else -0.0137)
		_box(_tray, ledge, Vector3(0.030, 0.0018, 0.0022), AMBER)
		var near_label := label_pos + Vector3(0.035 if label_pos.x < 0 else -0.039, 0, 0)
		_wire(_tray, [ledge, near_label], AMBER, 0.00075)
		_print(_tray, pair[2], label_pos, 0.0095, INK)
		_hit(id, false, pins, Vector3(0.038, 0.043, 0.018))
		_hit(id, false, label_pos, Vector3(0.077, 0.020, 0.027))

func _set_message(text: String) -> void:
	_message.text = text
	_message.pixel_size = minf(0.0105, 0.324 / maxf(1.0, text.length())) / _message.font_size

func _update_selection() -> void:
	for id: StringName in _marks:
		_marks[id].visible = id == _selected
	if _selected == &"":
		_set_message("放大接线台  /  %s  ·  先选线头" % LOCATIONS[_step])
	else:
		_set_message("已选 %s  ·  请选择主板针位" % PLUGS[_selected][3])

func _hit(id: StringName, source: bool, center: Vector3, size: Vector3) -> void:
	_hits.append({"id": id, "source": source, "box": AABB(center - size / 2, size)})

func _display_mesh(item: String, at: Vector3, axes := Basis.IDENTITY) -> void:
	var piece := MeshInstance3D.new()
	piece.name = item
	piece.mesh = DISPLAY_MESHES.get_item_mesh(DISPLAY_MESHES.find_item_by_name(item))
	piece.transform = Transform3D(axes, at)
	_tray.add_child(piece)

func _seated_cable(id: StringName, exit: Vector3, source_x: float) -> void:
	# Only USB and fan steps can show a seated plug alongside a remaining loose one.
	var offsets: Array = [0.0]
	var colors: Array = [Color("393e42")]
	var radius := 0.00315
	if id == &"usb_a_lead":
		offsets = [-0.0034, 0.0034]
		colors.append(colors[0])
		radius = 0.00285
	elif id in [&"fan_front_top", &"fan_front_bottom"]:
		offsets = [-0.0114, -0.0038, 0.0038, 0.0114]
		colors = [Color("393e42"), PLUGS[id][4], Color("393e42"), Color("c5bba0")]
		radius = 0.00124
	var sides := 10
	var rings := 23
	for strand in offsets.size():
		var start := exit + Vector3.RIGHT * float(offsets[strand])
		var end := Vector3(source_x - 0.037 + (strand - (offsets.size() - 1) * 0.5) * (radius * 2.1), 0.004, 0.079)
		# Pass beside the socket legend before turning into the source tray.
		var direction := -1.0 if exit.x < 0.0 else 1.0
		var strand_offset := (strand - (offsets.size() - 1) * 0.5) * (radius * 2.15)
		var corner := Vector3(exit.x + direction * 0.052 + strand_offset, 0.012, 0.005)
		var rise := start + Vector3(direction * 0.015, 0.033, 0.001)
		var approach := end + Vector3(direction * 0.019, 0.004, -0.026)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(_game.make_material(colors[strand]))
		var side := Vector3.RIGHT
		for ring in rings:
			var t := float(ring) / (rings - 1)
			var path: Vector3
			var tangent: Vector3
			if t <= 0.5:
				path = start.bezier_interpolate(rise, corner + Vector3.FORWARD * 0.027, corner, 2.0 * t)
				tangent = start.bezier_derivative(rise, corner + Vector3.FORWARD * 0.027, corner, 2.0 * t).normalized()
			else:
				path = corner.bezier_interpolate(corner + Vector3.BACK * 0.027, approach, end, 2.0 * t - 1.0)
				tangent = corner.bezier_derivative(corner + Vector3.BACK * 0.027, approach, end, 2.0 * t - 1.0).normalized()
			side = side.slide(tangent).normalized()
			var perpendicular := tangent.cross(side)
			for k in sides:
				var angle := TAU * k / sides
				var normal := side * cos(angle) + perpendicular * sin(angle)
				surface.set_normal(normal)
				surface.add_vertex(path + radius * normal)
				if ring + 1 < rings:
					var a := ring * sides + k
					var b := ring * sides + (k + 1) % sides
					for index: int in [a, a + sides, b, b, a + sides, b + sides]:
						surface.add_index(index)
		var segment := MeshInstance3D.new()
		segment.mesh = surface.commit()
		_tray.add_child(segment)

func _model(parent: Node3D, spec: Array, at: Vector3, axes: Basis, size: Vector3) -> void:
	var harness: Node3D = (spec[0] as PackedScene).instantiate()
	var end := harness.find_child(str(spec[1]) + "*", true, false) as Node3D
	assert(end != null, "Missing cable library endpoint %s" % spec[1])
	end.get_parent().remove_child(end)
	harness.free()
	end.transform = Transform3D(axes * Basis.from_scale(size), at)
	parent.add_child(end)

func _print(parent: Node3D, text: String, at: Vector3, height: float, color: Color) -> Label3D:
	var label: Label3D = _game.add_model_label(parent, text, at, height / 32.0)
	label.rotation.x = -PI / 2
	label.modulate = color
	label.double_sided = false
	return label

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _game.add_box(parent, at, size, color)

func _wire(parent: Node3D, points: Array, color: Color, radius: float) -> void:
	var material: StandardMaterial3D = _game.make_material(color)
	for i in range(1, points.size()):
		var a: Vector3 = points[i - 1]
		var b: Vector3 = points[i]
		var strand := CylinderMesh.new()
		strand.height = a.distance_to(b)
		strand.top_radius = radius
		strand.bottom_radius = radius
		strand.radial_segments = 8
		strand.rings = 0
		var segment := MeshInstance3D.new()
		segment.mesh = strand
		segment.material_override = material
		segment.transform = Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), (a + b) * 0.5)
		parent.add_child(segment)

func _sync_case_wires() -> void:
	_case_wires.visible = _training.active and _game.installed.has(&"board")
	if not _case_wires.visible and _installed.is_empty():
		return
	for step: int in STEPS:
		for source: StringName in STEPS[step]:
			var target: StringName = _training.procedures.placed_target(step, source) if _case_wires.visible else &""
			var previous: Dictionary = _installed.get(source, {})
			if target == previous.get("target", &""):
				continue
			if not previous.is_empty():
				previous.node.queue_free()
				_installed.erase(source)
			if target != &"":
				_install_wire(source, target)

func _install_wire(source: StringName, target: StringName) -> void:
	var strand := Node3D.new()
	strand.name = "%s_to_%s" % [source, target]
	_case_wires.add_child(strand)
	_installed[source] = {"target": target, "node": strand}
	var board: Node3D = _game.slot_nodes[&"board"].model
	var mate: Vector3 = to_local(board.to_global(HEADERS[target][3]))
	if target not in [&"jaud1", &"jfp1_power"]:
		_model(strand, HEADERS[target], mate, SOCKET_BASIS, Vector3.ONE)
	if target == &"jfp1_power":
		mate += Vector3(0.00127, 0, 0.00127)
	_model(strand, PLUGS[source], mate, Basis(Vector3.RIGHT, PI / 2), Vector3.ONE)
	var exit := mate + Vector3.UP * float(PLUGS[source][2])
	# Keep the visible portion along the PCB edge, then behind the tray. The
	# short exposed fan leads emerge at the front frame, clear of the blades.
	var edge_z := 0.126 - ORIGIN.z
	var side_x := 0.418 - ORIGIN.x
	var bend := Vector3(mate.x, exit.y + 0.005, edge_z)
	if target == &"front_usb_c_header":
		bend = Vector3(side_x, exit.y + 0.005, mate.z)
	var grommet := Vector3(side_x, 0.905 - ORIGIN.y, bend.z)
	_wire(strand, [exit, exit + Vector3.UP * 0.005, bend, grommet], PLUGS[source][4], 0.0015)
	if source in [&"fan_front_top", &"fan_front_bottom"]:
		var z := -0.107 if source == &"fan_front_top" else 0.033
		_wire(strand, [Vector3(0.479, 0.906, z) - ORIGIN, Vector3(0.528, 0.918, z + 0.059) - ORIGIN, Vector3(0.536, 0.953, z + 0.059) - ORIGIN], PLUGS[source][4], 0.0013)
