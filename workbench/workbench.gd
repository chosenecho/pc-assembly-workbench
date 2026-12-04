extends Node3D

const HardwareRules := preload("res://catalog/hardware_rules.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const CatalogBrowser := preload("res://catalog/catalog_browser.gd")
const NorthChassis := preload("res://workbench/north_chassis.gd")
const PrecisionKit := preload("res://assembly/precision_kit.gd")
const CableConnector := preload("res://assembly/cables/cable_connector.gd")
const PrecisionSession := preload("res://assembly/precision_session.gd")
const PrecisionDesktop := preload("res://input/desktop/precision_desktop.gd")
const PrecisionXR := preload("res://input/xr/precision_xr.gd")
const WorkOrder := preload("res://workbench/work_order.gd")
const ManualTraining := preload("res://workbench/manual/manual_training.gd")
const ManualPanel := preload("res://workbench/manual/manual_panel.gd")
const ProcedureVisuals := preload("res://workbench/manual/procedure_visuals.gd")
const FrontIOStation := preload("res://workbench/manual/front_io_station.gd")
const ServiceDesk := preload("res://workbench/service/service_desk.gd")
const ServicePanel := preload("res://workbench/service/service_panel.gd")
const BenchDisplay := preload("res://workbench/bench_display.gd")
const WorkshopSurface := preload("res://workbench/workshop_surface.gd")
const BOARD_ID := "msi.mag.b650.tomahawk.wifi"
const GPU_EDGE_START := -0.136
const GPU_EDGE_KEY := -0.119
const GPU_EDGE_END := -0.047
const GPU_POWER_X := 0.103
const DIMM_KEY_OFFSET := 0.008
const M2_KEY_OFFSET_FROM_EDGE := 0.006
const PART_LAYOUT := {
	&"standoff": ["fractal.north.mainboard_standoff", "备用铜柱", "空铜柱孔", Vector3(-0.90, 0.891, 0.19), Vector3(0.37, 0.897, 0.094), 0, Color("cc9f54")],
	&"board": [BOARD_ID, "主板", "ATX 托盘", Vector3(-0.45, 0.897, -0.16), Vector3(0.275, 0.909, -0.038), 2, Color("21403c")],
	&"cpu": ["amd.ryzen7.7700x", "处理器", "AM5 插槽", Vector3(-0.84, 0.891, 0.073), Vector3(0.241, 0.921, -0.112), 1, Color("c1c5c8")],
	&"ram_a": ["kingston.fury.kf560c36bbek2-32", "内存 A", "DIMMA2", Vector3(-0.61, 0.90, 0.08), Vector3(0.328, 0.93, -0.100), 2, Color("38454e")],
	&"ram_b": ["kingston.fury.kf560c36bbek2-32", "内存 B", "DIMMB2", Vector3(-0.49, 0.90, 0.08), Vector3(0.357, 0.93, -0.100), 2, Color("38454e")],
	&"ssd": ["samsung.990pro.2tb.bw", "M.2 固态硬盘", "M.2_1", Vector3(-0.32, 0.883, 0.022), Vector3(0.257, 0.921, -0.012), 1, Color("31383e")],
	&"cooler": ["noctua.nh-d15s", "风冷散热器", "CPU 扣具", Vector3(-0.75, 0.952, -0.115), Vector3(0.241, 0.998, -0.112), 1, Color("a7aeb3")],
	&"gpu": ["msi.rtx4070.gaming.x.trio.12g", "显卡", "PCI_E1", Vector3(-0.270, 0.907, 0.207), Vector3(0.307, 0.991, 0.042), 2, Color("414b53")],
	&"psu": ["msi.mpg.a850g.pcie5", "电源", "ATX 电源仓", Vector3(-0.7185, 0.919, 0.2565), Vector3.ZERO, 2, Color("333d46")],
	&"fan": ["arctic.p12.pwm.pst", "机箱风扇", "后置 120 mm 风扇位", Vector3(-0.11, 0.888, -0.145), Vector3(0.145, 0.965, -0.16), 1, Color("323d45")],
}
# For modular cables the last vector parks the free plug relative to the PSU's
# installed front-face center. Fan leads start at their bench-space positions.
const CONNECTIONS := {
	&"board": ["主板 24 针", "msi.mpg.a850g.cable.atx", "ATX 24-pin (20+4)", &"board", Vector3(0.402, 0.929, -0.061), Vector3(0.027, 0.082, 0.016)],
	&"cpu_1": ["CPU EPS 1", "msi.mpg.a850g.cable.eps", "EPS 8-pin (4+4)", &"cpu", Vector3(0.153, 0.928, -0.184), Vector3(0.055, 0.082, 0.029)],
	&"cpu_2": ["CPU EPS 2", "msi.mpg.a850g.cable.eps", "EPS 8-pin (4+4)", &"cpu", Vector3(0.182, 0.928, -0.184), Vector3(0.083, 0.082, 0.029)],
	&"gpu": ["显卡 16 针", "msi.mpg.a850g.cable.16pin", "PCIe 16-pin", &"gpu", Vector3.ZERO, Vector3(0.042, 0.082, -0.017)],
	&"cpu_fan": ["CPU_FAN", "", "4-pin PWM", &"cooler", Vector3(0.334, 0.929, -0.193), Vector3(0.294, 1.068, -0.105)],
	&"rear_fan": ["SYS_FAN · 后风扇", "", "4-pin PWM", &"fan", Vector3(0.165, 0.929, -0.044), Vector3(0.149, 0.976, -0.104)],
}
const BOARD_SCREWS := [Vector2(0.167, -0.174), Vector2(0.284, -0.179), Vector2(0.38, -0.168), Vector2(0.167, -0.083), Vector2(0.382, -0.033), Vector2(0.167, 0.085), Vector2(0.276, 0.095), Vector2(0.37, 0.094)]
const LATCH_POSITION := Vector3(0.212, 0.927, -0.112)
const POWER_POSITION := Vector3(0.563, 0.958, 0.124)
const RADIATOR_POSITION := Vector3(0.565, 0.995, -0.064)
const SPAWN := Vector3(-0.49, 0, 0.86)
const REACH := 1.75
const CAMERA_ZOOM_FOV := [76.0, 60.0, 46.0, 34.0, 25.0]
const SPEED := 1.75
const COMFORT_CONFIG := "user://comfort.cfg"
const RESET_HOLD_SECONDS := 1.2
const VIEW_NAMES := ["工作台全景", "机箱俯视", "主板近景"]
const VIEW_CENTERS := [Vector3(-0.13, 0.88, 0), Vector3(0.34, 0.90, 0), Vector3(0.275, 0.91, -0.037)]
const VIEW_EXTENTS := [Vector2(2.06, 1.00), Vector2(0.68, 0.58), Vector2(0.47, 0.43)]
const VIEW_HEIGHTS := [1.18, 0.92, 0.52]
const FPS_HINT := "WASD 移动 · 滚轮缩放 · Q/E 转向 · Tab 检查 · Esc 释放鼠标 · F3 精细装配"
const FIXED_HINT := "鼠标指向并左键操作 · Q/E 转向 · Tab 检查 · F3 精细装配"
const MOUSE_SENSITIVITY := 0.0025

var catalog := HardwareRules.new()
var parts := {}
var held_part: StringName = &""
var held_turn := 0
var held_model: Node3D
var powered := false
var cpu_latch_open := false
var radiator_installed := false
var ssd_fastened := false
var training_ready := false
var source_nodes := {}
var slot_nodes := {}
var cable_meshes := {}
var cable_ports := {}
var installed := {}
var classic_changes: Dictionary[StringName, bool] = {}
var connected := {}
var screw_instances: Array[BoardScrew] = []
var screw_piles: Dictionary[String, Area3D] = {}
var screw_targets: Array[Area3D] = []
var occupied_screw_holes: Dictionary[int, BoardScrew] = {}
var screw_inventory: Dictionary[String, Array] = {}
var selected_screw_type := ""
var zoom_step := 0
var selected_cable: StringName = &""
var interact_pending := false
var focused: Area3D
var player: CharacterBody3D
var camera: Camera3D
var fixed_camera: Camera3D
var fixed_view := true
var view_index := 0
var look_multiplier := 0.65
var movement_speed := 1.10
var shadow_quality := 1
var key_light: DirectionalLight3D
var settings_panel: Control
var settings_button: Button
var first_setting: HSlider
var view_buttons: Array[Button] = []
var rear_view_button: Button
var precise_button: Button
var mode_button: Button
var controls_hint: Label
var pointer_position := Vector2(-1, -1)
var click_position := Vector2.ZERO
var detail_update_time := 0.0
var contact_details: Array[GeometryInstance3D] = []
var power_light: MeshInstance3D
var gpu_rotors: Array[Node3D] = []
var cooling_rotors: Array[Node3D] = []
var latch_model: MeshInstance3D
var latch_target: Area3D
var ssd_lock: Area3D
var ssd_lock_model: MeshInstance3D
var radiator_model: Node3D
var gpu_removal: Area3D
var status: Label
var count_label: Label
var prompt: Label
var crosshair: Label
var screw_inventory_label: Label
var precision_bag_panel: PanelContainer
var precision_bag_label: Label
var precision_bag_actions: HBoxContainer
var diagnostics: Label
var catalog_browser: CatalogBrowser
var catalog_mouse_mode: Input.MouseMode
var precision: Node3D
var precision_desktop: Node3D
var precision_xr: Node3D
var headset_requested := false
var precision_enabled := false
var precision_restore_fixed := true
var hud_canvas: CanvasLayer
var guide_display := BenchDisplay.new()
var manual_training := ManualTraining.new(self)
var manual_panel := ManualPanel.new()
var manual_visuals := ProcedureVisuals.new()
var front_io := FrontIOStation.new()
var service_desk := ServiceDesk.new(catalog)
var service_panel := ServicePanel.new()
var service_launcher: Button
var service_mouse_mode: Input.MouseMode
var service_xr_station: FrontIOStation
var service_wiring_xr: bool:
	get: return service_xr_station != null
var work_order: Dictionary = {}
var guide_elapsed := 0.0
var reset_hold_elapsed := -1.0
var fixed_focus := Vector3.INF


func _ready() -> void:
	get_window().min_size = Vector2i(720, 405)
	RenderingServer.set_default_clear_color(Color("202a32"))
	load_comfort_settings()
	build_lighting()
	build_player()
	build_hud()
	if not catalog.load_catalog():
		status.text = catalog.error_text
		return
	for id in PART_LAYOUT:
		var layout: Array = PART_LAYOUT[id]
		var record := catalog.definition(layout[0])
		if record.is_empty():
			status.text = "硬件目录缺少零件：%s" % layout[0]
			return
		parts[id] = {"definition": layout[0], "label": layout[1], "socket": layout[2], "source": layout[3], "mount": layout[4], "turn": layout[5], "color": layout[6], "size": part_size(id, record)}
	build_workbench()
	add_child(manual_panel)
	manual_panel.setup(self, manual_training)
	manual_panel.visibility_changed_for_game.connect(_on_manual_opened)
	manual_panel.live_step_requested.connect(observe_manual_step)
	settings_panel.visibility_changed.connect(_sync_manual_launcher)
	catalog_browser.visibility_changed.connect(_sync_manual_launcher)
	add_child(manual_visuals)
	manual_visuals.setup(self, manual_training)
	add_child(front_io)
	front_io.setup(self, manual_training.front_io_task, manual_training.installed_front_io_harnesses)
	front_io.feedback_presented.connect(func(text: String) -> void: status.text = text)
	add_child(service_panel)
	service_panel.setup(self)
	service_panel.closed.connect(_service_panel_closed)
	service_launcher = Button.new()
	service_launcher.name = "ServiceLauncher"
	service_launcher.text = "客户委托 F6"
	BenchDisplay.style_button(service_launcher)
	manual_panel.add_child(service_launcher)
	service_launcher.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	service_launcher.offset_left = -312
	service_launcher.offset_right = -177
	service_launcher.offset_top = -170
	service_launcher.offset_bottom = -132
	service_launcher.pressed.connect(open_service_desk)
	service_launcher.theme = (manual_panel.get_node("ManualLauncher") as Button).theme
	training_ready = true
	reset_build()
	apply_camera_mode()
	var args := OS.get_cmdline_user_args()
	var engine_args := OS.get_cmdline_args()
	var xr_flag := engine_args.find("--xr-mode")
	var request_vr := args.has("--vr") or (xr_flag >= 0 and engine_args.size() > xr_flag + 1 and engine_args[xr_flag + 1] == "on")
	if args.has("--precision") or request_vr:
		set_precision_mode(true, request_vr)


func part_size(id: StringName, record: Dictionary) -> Vector3:
	var d: Dictionary = record.get("dimensions_mm", {})
	match id:
		&"board": return Vector3(d.width, 7, d.length) / 1000.0
		&"cpu": return Vector3(0.04, 0.007, 0.04)
		&"ram_a", &"ram_b": return Vector3(0.008, record.reported_module_height_mm / 1000.0, 0.133)
		&"ssd": return Vector3(d.length, d.thickness, d.width) / 1000.0
		&"cooler": return Vector3(d.width, d.height, d.depth) / 1000.0
		&"gpu": return Vector3(d.length, d.height, d.thickness) / 1000.0
		&"psu": return Vector3(d.depth, d.height, d.width) / 1000.0
		&"fan": return Vector3(d.thickness, d.height, d.width) / 1000.0
	return Vector3(0.01, 0.012, 0.01)

func build_lighting() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("d8e6ff")
	environment.ambient_light_energy = 0.60
	world_environment.environment = environment
	add_child(world_environment)
	key_light = DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-58, -28, 0)
	key_light.light_color = Color("fff1df")
	key_light.light_energy = 0.85
	add_child(key_light)
	apply_shadow_quality()


func build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.collision_layer = 0
	player.collision_mask = 2
	var shape := CapsuleShape3D.new()
	shape.radius = 0.19
	shape.height = 1.6
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = 0.8
	player.add_child(collider)
	add_child(player)
	fixed_camera = Camera3D.new()
	fixed_camera.name = "WorkbenchCamera"
	fixed_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	fixed_camera.near = 0.035
	add_child(fixed_camera)
	get_viewport().size_changed.connect(update_fixed_camera)
	camera = Camera3D.new()
	camera.name = "Eyes"
	camera.position.y = 1.59
	camera.fov = CAMERA_ZOOM_FOV[0]
	camera.near = 0.035
	player.add_child(camera)
	camera.make_current()


func build_workbench() -> void:
	add_solid(Vector3(0, -0.08, 0), Vector3(5, 0.16, 5), Color("293138"))
	for x in [-2.5, 2.5]:
		add_solid(Vector3(x, 1.25, 0), Vector3(0.1, 2.5, 5.1), Color("414950"))
	for z in [-2.5, 2.5]:
		add_solid(Vector3(0, 1.25, z), Vector3(5, 2.5, 0.1), Color("37434a"))
	add_solid(Vector3(-0.13, 0.825, 0), Vector3(1.86, 0.09, 0.77), Color("9f7959"))
	for x in [-0.94, 0.67]:
		for z in [-0.31, 0.31]:
			add_box(self, Vector3(x, 0.40, z), Vector3(0.065, 0.80, 0.065), Color("253039"))
	add_box(self, Vector3(-0.49, 0.873, 0.01), Vector3(0.956, 0.006, 0.66), Color("233840"))
	WorkshopSurface.dress(self)
	build_case()
	for id: StringName in parts:
		var part: Dictionary = parts[id]
		var mesh_size: Vector3 = part.size
		var tray_model_rotation := Vector3(0, part.turn * PI / 2.0, 0)
		if id == &"gpu":
			tray_model_rotation.x = -PI / 2.0
		elif id in [&"fan", &"ram_a", &"ram_b"]:
			tray_model_rotation.z = PI / 2.0
		var orientation := Basis.from_euler(tray_model_rotation)
		var tray_size := orientation.x.abs() * mesh_size.x + orientation.y.abs() * mesh_size.y + orientation.z.abs() * mesh_size.z
		var tray_position: Vector3 = part.source
		tray_position.y = 0.877 + tray_size.y * 0.5
		if id == &"psu":
			tray_position.y = 0.876 + tray_size.y * 0.5 # Feet rest on the component mat.
		var source := add_target(tray_position, tray_size + Vector3(0.016, 0.022, 0.012), &"source", id)
		var source_model := make_part_model(source, Vector3.ZERO, id)
		source_model.rotation = tray_model_rotation
		var slot_at: Vector3 = part.mount
		slot_at.y -= mesh_size.y * 0.5
		var pad_size := Vector3(maxf(mesh_size.x, 0.023), 0.018, maxf(mesh_size.z, 0.022))
		if id == &"gpu":
			slot_at.x += (GPU_EDGE_START + GPU_EDGE_END) * 0.5
			pad_size = Vector3(GPU_EDGE_END - GPU_EDGE_START + 0.009, 0.018, 0.025)
		elif id == &"psu":
			slot_at = part.mount - Vector3.UP * mesh_size.z * 0.5
			pad_size = Vector3(mesh_size.x, 0.018, mesh_size.y)
		var slot := add_target(slot_at, pad_size, &"slot", id)
		var outline := add_box(slot, Vector3.DOWN * 0.003, Vector3(pad_size.x, 0.003, pad_size.z), Color("40666b"))
		var corner_z := pad_size.z * 0.32 if id == &"cpu" else -pad_size.z * 0.32
		add_box(outline, Vector3(-pad_size.x * 0.39, 0.002, corner_z), Vector3(0.009, 0.003, 0.007), Color("f5bd69"))
		source_nodes[id] = {"target": source, "model": source_model}
		var slot_model := make_part_model(slot, part.mount - slot_at, id)
		if id == &"psu":
			slot_model.rotation.x = PI * 0.5
		slot_nodes[id] = {"target": slot, "outline": outline, "model": slot_model}
	prepare_fan_rotors()
	build_board_fasteners()
	latch_target = add_target(LATCH_POSITION, Vector3(0.028, 0.028, 0.048), &"latch")
	latch_model = MeshInstance3D.new()
	latch_model.name = "BenchMacroAM5Lever"
	latch_model.mesh = preload("res://assets/closeup/am5/socket_lever.res")
	latch_target.add_child(latch_model)
	var ssd: Dictionary = parts[&"ssd"]
	var lock_base: Vector3 = ssd.mount + Vector3(ssd.size.x * 0.5 + 0.003, 0.001, 0)
	ssd_lock = add_target(lock_base, Vector3(0.019, 0.022, 0.023), &"ssd_lock")
	add_box(ssd_lock, Vector3.DOWN * 0.0015, Vector3(0.0055, 0.004, 0.006), Color("8f764f"))
	ssd_lock_model = add_box(ssd_lock, Vector3.UP * 0.0017, Vector3(0.015, 0.0024, 0.004), Color("d3aa68"))
	build_connections()
	var power := add_target(POWER_POSITION, Vector3(0.038, 0.034, 0.04), &"power")
	var bezel := board_disc(power, Vector3(0.001, 0, 0), 0.009, 0.004, Color("302b28"))
	bezel.rotation.z = PI / 2.0
	power_light = board_disc(power, Vector3(0.003, 0, 0), 0.0057, 0.002, Color("ae742d"))
	power_light.rotation.z = PI / 2.0
	var radiator_switch := add_target(RADIATOR_POSITION, Vector3(0.033, 0.045, 0.058), &"radiator")
	add_box(radiator_switch, Vector3(0.001, 0, 0), Vector3(0.006, 0.014, 0.025), Color("2c3540"))
	add_box(radiator_switch, Vector3(0.0045, 0, 0), Vector3(0.002, 0.007, 0.014), Color("568aab"))
	gpu_removal = add_target(Vector3(0.285, 1.067, 0.042), Vector3(0.070, 0.025, 0.043), &"remove_gpu")
	add_box(gpu_removal, Vector3.ZERO, Vector3(0.031, 0.004, 0.013), Color("708d87"))


func build_board_fasteners() -> void:
	var board: Dictionary = parts[&"board"]
	var board_surface: float = board.mount.y + board.size.y * 0.5
	var ring := TorusMesh.new()
	ring.inner_radius = 0.0020
	ring.outer_radius = 0.0051
	ring.rings = 20
	ring.ring_segments = 8
	for index in BOARD_SCREWS.size():
		var point: Vector2 = BOARD_SCREWS[index]
		var hole := add_target(Vector3(point.x, board_surface, point.y), Vector3(0.024, 0.022, 0.024), &"screw_hole", StringName(str(index)))
		var rim := MeshInstance3D.new()
		rim.mesh = ring
		rim.material_override = make_material(Color("6b7d82"))
		rim.position.y = 0.00085
		hole.add_child(rim)
		screw_targets.append(hole)
	build_screw_pile(BoardScrew.DEFINITION_ID, screw_targets.size(), Vector3(-0.905, 0.880, -0.235))


func build_screw_pile(definition_id: String, count: int, center: Vector3) -> void:
	var thread: Dictionary = catalog.definition(definition_id).thread
	var target := add_target(center + Vector3.UP * 0.007, Vector3(0.084, 0.022, 0.068), &"screw_pile", StringName(definition_id))
	screw_piles[definition_id] = target
	add_box(self, center, Vector3(0.084, 0.006, 0.068), Color("414d55"))
	add_box(self, center + Vector3.UP * 0.0034, Vector3(0.076, 0.001, 0.060), Color("2a363d"))
	for side in [-1.0, 1.0]:
		add_box(self, center + Vector3(0, 0.005, side * 0.032), Vector3(0.084, 0.006, 0.004), Color("606e75"))
		add_box(self, center + Vector3(side * 0.040, 0.005, 0), Vector3(0.004, 0.006, 0.060), Color("606e75"))
	for index in count:
		# Scatter the loose screws across the bottom so they read as one pile.
		var offset := Vector2.from_angle(index * 2.39996) * (sqrt(index) * 0.0073)
		var home := center + Vector3(offset.x, 0.0071, offset.y)
		var screw := BoardScrew.new()
		add_child(screw)
		screw.setup(screw_instances.size() + 1, home, thread.threads_per_inch, definition_id)
		screw_instances.append(screw)


func build_case() -> void:
	var definition := catalog.definition(HardwareRules.CASE_ID)
	var gpu: Dictionary = parts[&"gpu"]
	var rear_plane: float = gpu.mount.x - gpu.size.x * 0.5
	var origin := Vector3(0.34, 0.88, 0)
	var psu_size: Vector3 = parts[&"psu"].size
	parts[&"psu"].mount = origin + NorthChassis.psu_center(definition, psu_size)
	add_child(NorthChassis.build(definition, origin, BOARD_SCREWS, parts[&"fan"].mount, rear_plane, psu_size))
	radiator_model = Node3D.new()
	add_child(radiator_model)
	var rad: Dictionary = catalog.definition("arctic.liquid.freezer.iii.360").radiator_dimensions_mm
	var radiator_length: float = rad.length / 1000.0
	var radiator_width: float = rad.width / 1000.0
	var radiator_thickness: float = rad.thickness / 1000.0
	var clearance := catalog.gpu_clearance(gpu.definition, true)
	# Place the sample so its inner face represents the documented length limit.
	var clearance_plane: float = rear_plane + clearance.get("limit_mm", 355.0) / 1000.0
	radiator_model.position = Vector3(clearance_plane + radiator_thickness * 0.5 + 0.006, 0.952, 0)
	add_box(radiator_model, Vector3.ZERO, Vector3(radiator_thickness, radiator_width, radiator_length), Color("424a50"))
	for z in [-0.12, 0.0, 0.12]:
		var fan := add_fan(radiator_model, Vector3(-radiator_thickness * 0.5, 0, z), 0.052)
		fan.rotation_degrees.z = 90.0


func build_connections() -> void:
	for id: StringName in CONNECTIONS:
		var wire: Array = CONNECTIONS[id]
		var device: Node3D = slot_nodes[&"gpu" if id == &"gpu" else &"board"].model
		var mouth := (device.get_node("CableSocket_" + str(id)) as Node3D).global_position
		var at := mouth + Vector3.UP * CableConnector.seated_offset(id)
		var start: Vector3 = wire[5]
		var anchor: Vector3
		if PrecisionKit.PSU_PORTS.has(id):
			var psu: Node3D = slot_nodes[&"psu"].model
			start += psu.global_position + Vector3.RIGHT * float(parts[&"psu"].size.x) * 0.5
			anchor = start + Vector3(0.004, -0.021, 0)
			var lead := Node3D.new()
			add_child(lead)
			var housing_names: Array = [PrecisionKit.PSU_PORTS[id]]
			if id == &"board":
				housing_names.append("MB 10-pin housing")
			for housing: String in housing_names:
				var socket := PrecisionKit.psu_socket(psu, housing)
				var exit := socket + Vector3.RIGHT * 0.012
				add_cable_segment(lead, socket, exit, 0.004)
				add_cable_segment(lead, exit, anchor, 0.004)
			for segment: MeshInstance3D in lead.get_children():
				segment.material_override.albedo_color = Color("394047")
			lead.name = "ModularLead_" + str(id)
			lead.reparent(psu, true)
		elif id == &"rear_fan":
			var fan: Node3D = slot_nodes[&"fan"].model
			# Keep the four molded leads attached to the fan. Their old fixed head
			# is replaced by the movable device end, including during extraction.
			for old in fan.find_children("4-pin PWM connector*", "MeshInstance3D", true, false):
				old.free()
			var wire_tip := fan.find_child("PWM fan lead", true, false) as MeshInstance3D
			var bound := wire_tip.global_transform * wire_tip.get_aabb()
			anchor = Vector3(bound.get_center().x, bound.end.y + 0.001, bound.end.z)
			start += Vector3(0.008, 0.005, 0.019)
		else:
			var cooler: Node3D = slot_nodes[&"cooler"].model
			anchor = cooler.global_position + Vector3(0, 0.059, 0.069)
			start = anchor + Vector3(0.035, 0.012, 0.022)
		var width := float(CableConnector.SPECS[id].width)
		var hit_size := Vector3(width + 0.005, 0.017, 0.014)
		var start_port := add_target(start, hit_size, &"wire_start", id)
		var end_port := add_target(at, hit_size, &"connector", id)
		start_port.basis = CableConnector.orientation(id)
		end_port.basis = start_port.basis
		var loose := CableConnector.make(id)
		var seated := CableConnector.make(id)
		start_port.add_child(loose)
		end_port.add_child(seated)
		var cable := CableConnector.new_lead(self, id)
		cable_meshes[id] = cable
		var carry := CableConnector.ClassicCarry.new()
		carry.cable_id = id
		carry.fixed_anchor = anchor
		carry.lead = cable
		add_child(carry)
		carry.hide()
		cable_ports[id] = {"start": start_port, "end": end_port, "anchor": anchor, "loose": loose, "seated": seated, "carry": carry}


func make_part_model(parent: Node3D, at: Vector3, id: StringName) -> Node3D:
	var part: Dictionary = parts[id]
	var s: Vector3 = part.size
	var mesh := Node3D.new()
	parent.add_child(mesh)
	mesh.position = at
	if PrecisionKit.populate(mesh, id, s):
		return mesh
	match id:
		&"ram_a", &"ram_b":
			mesh.add_child(preload("res://assets/closeup/storage/fury_ddr5.scn").instantiate())
			return mesh
		&"ssd":
			mesh.add_child(preload("res://assets/closeup/storage/990_pro.scn").instantiate())
			return mesh
		&"cpu":
			build_ryzen(mesh, s)
			return mesh
		&"gpu":
			build_gpu(mesh, s)
			return mesh
		&"board":
			build_motherboard(mesh, s)
			return mesh
	add_box(mesh, Vector3.ZERO, s, part.color)
	match id:
		&"cooler":
			for fin in range(-6, 7):
				add_box(mesh, Vector3(0, fin * 0.010, 0), Vector3(s.x + 0.001, 0.002, s.z + 0.001), Color("68757e"))
		&"psu":
			add_fan(mesh, Vector3.UP * s.y * 0.5, 0.059)
		&"fan":
			var fan := add_fan(mesh, Vector3.RIGHT * s.x * 0.5, 0.052)
			fan.rotation_degrees.z = 90.0
	add_box(mesh, Vector3(-s.x * 0.39, s.y * 0.5 + 0.001, -s.z * 0.37), Vector3(0.006, 0.002, 0.006), Color("f5bd69"))
	return mesh

func build_motherboard(board: Node3D, size: Vector3) -> void:
	var origin: Vector3 = parts[&"board"].mount
	var top := size.y * 0.5
	var holes := PackedVector2Array()
	for point: Vector2 in BOARD_SCREWS:
		holes.append(point - Vector2(origin.x, origin.z))
	build_pcb(board, size, holes)
	for hole in holes:
		var pad := TorusMesh.new()
		pad.inner_radius = 0.00185
		pad.outer_radius = 0.00355
		pad.rings = 24
		pad.ring_segments = 8
		var rim := MeshInstance3D.new()
		rim.mesh = pad
		rim.material_override = make_material(Color("a99a78"))
		rim.material_override.metallic = 0.55
		board.add_child(rim)
		rim.position = Vector3(hole.x, top, hole.y)
		var washer := rim.duplicate() as MeshInstance3D
		board.add_child(washer)
		washer.position.y = -top
	build_processor_socket(board)
	build_storage_slots(board)
	build_pcie_slots(board)
	build_board_heatsinks(board)
	build_board_components(board)
	build_board_headers(board, origin)
	build_rear_io(board)
	batch_board_boxes(board)


func batch_board_boxes(parent: Node3D) -> void:
	# Keep animated and distance-based detail groups separate from the rest of the board.
	var boxes_by_material := {}
	for child in parent.get_children():
		if child is MeshInstance3D and child.mesh is BoxMesh:
			var material: StandardMaterial3D = child.material_override
			var key := [material.albedo_color, material.metallic, material.roughness]
			if not boxes_by_material.has(key):
				boxes_by_material[key] = []
			boxes_by_material[key].append(child)
		elif child is Node3D and child.get_child_count() > 0:
			batch_board_boxes(child)
	var combined := ArrayMesh.new()
	for boxes: Array in boxes_by_material.values():
		if boxes.size() < 2:
			continue
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		for box: MeshInstance3D in boxes:
			builder.append_from(box.mesh, 0, box.transform)
		builder.set_material(boxes[0].material_override)
		builder.index()
		builder.commit(combined)
		for box: MeshInstance3D in boxes:
			parent.remove_child(box)
			box.free()
	if combined.get_surface_count() > 0:
		var batch := MeshInstance3D.new()
		batch.mesh = combined
		parent.add_child(batch)


func build_pcb(board: Node3D, size: Vector3, holes: PackedVector2Array) -> void:
	var x := size.x * 0.5
	var z := size.z * 0.5
	var height := size.y * 0.5
	var boundary := PackedVector2Array([Vector2(-x, -z), Vector2(x, -z), Vector2(x, z), Vector2(-x, z)])
	var vertices := boundary.duplicate()
	const SEGMENTS := 24
	for hole in holes:
		for index in SEGMENTS:
			vertices.append(hole + Vector2.from_angle(TAU * index / SEGMENTS) * 0.00185)
	var triangles := Geometry2D.triangulate_delaunay(vertices)
	var face := SurfaceTool.new()
	face.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(0, triangles.size(), 3):
		var a := triangles[index]
		var b := triangles[index + 1]
		var c := triangles[index + 2]
		# The points on a bore form a loop, so omit its interior triangles.
		if a >= 4 and b >= 4 and c >= 4 and floori((a - 4) / float(SEGMENTS)) == floori((b - 4) / float(SEGMENTS)) and floori((a - 4) / float(SEGMENTS)) == floori((c - 4) / float(SEGMENTS)):
			continue
		var p := vertices[a]
		var q := vertices[b]
		var r := vertices[c]
		if (q - p).cross(r - p) < 0.0:
			var swap := q
			q = r
			r = swap
		for point in [p, q, r]:
			face.set_normal(Vector3.UP)
			face.add_vertex(Vector3(point.x, height, point.y))
		for point in [r, q, p]:
			face.set_normal(Vector3.DOWN)
			face.add_vertex(Vector3(point.x, -height, point.y))
	face.set_material(make_material(Color("20262b")))
	var mesh := face.commit()
	var edges := SurfaceTool.new()
	edges.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in boundary.size():
		add_pcb_wall(edges, boundary[index], boundary[(index + 1) % boundary.size()], height)
	for hole in holes.size():
		var start := 4 + hole * SEGMENTS
		for index in SEGMENTS:
			add_pcb_wall(edges, vertices[start + (index + 1) % SEGMENTS], vertices[start + index], height)
	edges.generate_normals()
	edges.set_material(make_material(Color("4a493b")))
	edges.commit(mesh)
	var pcb := MeshInstance3D.new()
	pcb.name = "PCB"
	pcb.mesh = mesh
	board.add_child(pcb)


func add_pcb_wall(surface: SurfaceTool, from: Vector2, to: Vector2, height: float) -> void:
	var a := Vector3(from.x, height, from.y)
	var b := Vector3(to.x, height, to.y)
	var c := Vector3(to.x, -height, to.y)
	var d := Vector3(from.x, -height, from.y)
	for point in [a, d, b, b, d, c]:
		surface.add_vertex(point)


func board_print(board: Node3D, text: String, at: Vector3, pixel_size: float) -> void:
	var mark := add_model_label(board, text, at, pixel_size)
	mark.rotation.x = -PI / 2.0


func board_disc(board: Node3D, at: Vector3, radius: float, height: float, color: Color, metallic: float = 0.0) -> MeshInstance3D:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = 16
	var part := MeshInstance3D.new()
	part.mesh = cylinder
	var material := make_material(color)
	material.metallic = metallic
	part.material_override = material
	board.add_child(part)
	part.position = at
	return part


func build_board_heatsinks(board: Node3D) -> void:
	# Both VRM extrusions are baked in the board frame, clear of the three mounting bores.
	var vrm := MeshInstance3D.new()
	vrm.name = "BenchMacroVRMBanks"
	vrm.mesh = preload("res://assets/closeup/am5/vrm_banks.res")
	board.add_child(vrm)
	var emblem := add_model_label(board, "MSI", Vector3(-0.0965, 0.02432, -0.054), 0.00020)
	emblem.rotation = Vector3(-PI * 0.5, -PI * 0.5, 0)
	board_print(board, "MAG", Vector3(-0.056, 0.02432, -0.1362), 0.00018)
	board_heatsink(board, Vector3(0.073, 0.009, 0.077), Vector2(0.069, 0.063), 0.010, "TOMAHAWK", 0.00014)
	var shield := Node3D.new()
	shield.name = "PrimaryM2Shield"
	board.add_child(shield)
	var drive: Vector3 = parts[&"ssd"].mount - parts[&"board"].mount
	board_heatsink(shield, Vector3(drive.x, drive.y + 0.0056, drive.z), Vector2(0.090, 0.026), 0.0046, "01", 0.00014)
	board_heatsink(board, Vector3(0.045, 0.008, 0.136), Vector2(0.078, 0.022), 0.008, "02", 0.00013)


func board_heatsink(board: Node3D, at: Vector3, size: Vector2, height: float, label: String, label_scale: float) -> void:
	var x := size.x * 0.5
	var z := size.y * 0.5
	var chamfer := minf(size.x, size.y) * 0.30
	var shape := PackedVector2Array([Vector2(-x + chamfer, -z), Vector2(x - chamfer, -z), Vector2(x, -z + chamfer), Vector2(x, z - chamfer), Vector2(x - chamfer, z), Vector2(-x + chamfer, z), Vector2(-x, z - chamfer), Vector2(-x, -z + chamfer)])
	var block := add_extruded_outline(board, shape, height, Color("3b434c"))
	block.rotation.x = -PI / 2.0
	block.position = at
	block.material_override.metallic = 0.26
	block.material_override.roughness = 0.55
	var top := at.y + height * 0.5
	var face := PackedVector2Array()
	for point in shape:
		face.append(point * Vector2(0.88, 0.80))
	var inset := add_extruded_outline(board, face, 0.00045, Color("454d56"))
	inset.rotation.x = -PI / 2.0
	inset.position = Vector3(at.x, top + 0.00024, at.z)
	inset.material_override.metallic = 0.34
	top += 0.00047
	for index in 5:
		var lane := Vector3(at.x + size.x * (0.09 + index * 0.057), top + 0.00012, at.z - size.y * 0.03)
		var stripe := add_box(board, lane, Vector3(0.00085, 0.00024, minf(size.x, size.y) * 0.65), Color("272c33"))
		stripe.rotation.y = -0.48
	for side in [-1.0, 1.0]:
		var at_screw := Vector3(at.x + side * size.x * 0.35, top + 0.00018, at.z + side * size.y * 0.18)
		board_disc(board, at_screw, 0.00155, 0.0004, Color("262b31"), 0.45)
	board_print(board, label, Vector3(at.x - size.x * 0.15, top + 0.00023, at.z + size.y * 0.19), label_scale)

func build_board_components(board: Node3D) -> void:
	var solder := Color("a4a9a7")
	for index in 10:
		var x := -0.067 + index * 0.009
		board_disc(board, Vector3(x, 0.006, -0.116), 0.0022, 0.005, Color("37424a"), 0.3)
		board_disc(board, Vector3(x, 0.0086, -0.116), 0.0019, 0.00035, solder, 0.42)
		add_box(board, Vector3(x, 0.005, -0.126), Vector3(0.0062, 0.003, 0.0065), Color("30343a"))
	for index in 6:
		var z := -0.105 + index * 0.011
		board_disc(board, Vector3(-0.065, 0.006, z), 0.0022, 0.005, Color("45555c"), 0.3)
		board_disc(board, Vector3(-0.065, 0.0086, z), 0.00185, 0.00035, solder, 0.42)
	for row in 2:
		for column in 3:
			var position := Vector3(-0.107 + column * 0.006, 0.0065, 0.104 + row * 0.010)
			board_disc(board, position, 0.0024, 0.006, Color("77653b"), 0.45)
			board_disc(board, position + Vector3.UP * 0.0031, 0.00205, 0.0003, Color("cbbb81"), 0.5)
	var battery := Vector3(-0.028, 0.006, 0.100)
	board_disc(board, battery, 0.0112, 0.005, Color("171d23"))
	board_disc(board, battery + Vector3.UP * 0.0024, 0.0099, 0.0024, Color("b0b8ba"), 0.62)
	add_box(board, battery + Vector3(0.0096, 0.0030, 0), Vector3(0.0028, 0.0025, 0.0063), solder)
	board_print(board, "+  CR2032", battery + Vector3.UP * 0.004, 0.000057)
	board_print(board, "MS-7D75", Vector3(-0.027, 0.0037, 0.113), 0.00010)
	for location in [Vector3(0.014, 0.0045, 0.095), Vector3(-0.094, 0.0045, 0.127), Vector3(0.021, 0.0045, 0.113)]:
		add_box(board, location, Vector3(0.009, 0.0020, 0.008), Color("12171d"))
		for side in [-1.0, 1.0]:
			var edge: Vector3 = location + Vector3(-0.004, -0.0007, side * 0.0045)
			add_contacts(board, edge, edge + Vector3.RIGHT * 0.008, Vector3(0.00036, 0.00030, 0.00125), 9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7605
	var segment := BoxMesh.new()
	segment.size = Vector3(0.00028, 0.00010, 1.0)
	segment.material = make_material(Color("333a40"))
	var traces := MultiMesh.new()
	traces.transform_format = MultiMesh.TRANSFORM_3D
	traces.mesh = segment
	traces.instance_count = 18
	for index in traces.instance_count:
		var position := Vector3(0.012 + index * 0.00155, 0.00357, -0.064 + index * 0.0018)
		var scale := Vector3(1.0, 1.0, rng.randf_range(0.014, 0.039))
		var basis := Basis(Vector3.UP, -0.60) * Basis.from_scale(scale)
		traces.set_instance_transform(index, Transform3D(basis, position))
	var tracks := MultiMeshInstance3D.new()
	tracks.multimesh = traces
	tracks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.add_child(tracks)
	register_contact_detail(tracks)
	for origin in [Vector2(-0.082, 0.064), Vector2(0.104, -0.089), Vector2(-0.050, 0.141), Vector2(-0.073, -0.026)]:
		for index in 12:
			var p: Vector2 = origin + Vector2((index % 4) * 0.0027, floori(index / 4.0) * 0.0032)
			add_box(board, Vector3(p.x, 0.0040, p.y), Vector3(0.0017, 0.00095, 0.0009), Color("695d4d"))


func build_board_headers(board: Node3D, origin: Vector3) -> void:
	for id in [&"board", &"cpu_1", &"cpu_2", &"cpu_fan", &"rear_fan"]:
		var anchor: Vector3 = CONNECTIONS[id][4] - origin
		# Keep the housing, pin base and solder feet on the PCB. The node origin
		# is the actual mating plane, shared with the interaction and route.
		anchor.x = clampf(anchor.x, -0.1115, 0.115)
		anchor.z = clampf(anchor.z, -0.146, 0.146)
		if id == &"cpu_1" or id == &"cpu_2":
			# Clear the rear fan ring at EPS1 and the edge of the CPU tower at EPS2.
			anchor += Vector3(0.006, 0, -0.0014)
		elif id == &"rear_fan":
			anchor.z += 0.020 # Clear the tower's left edge.
		var socket := CableConnector.make_socket(id)
		board.add_child(socket)
		anchor.y = float(parts[&"board"].size.y) * 0.5 + (0.00795 if CableConnector.is_fan(id) else 0.01555)
		socket.transform = Transform3D(CableConnector.orientation(id), anchor)
	var sata := Color("252d34")
	for z in [0.070, 0.097]:
		for y in [0.008, 0.015]:
			add_box(board, Vector3(0.118, y, z), Vector3(0.009, 0.0065, 0.013), sata)
			add_box(board, Vector3(0.1226, y, z), Vector3(0.00045, 0.0038, 0.010), Color("101519"))
			add_box(board, Vector3(0.1229, y, z), Vector3(0.0004, 0.00065, 0.007), Color("68727b"))
	for x in [0.076, 0.098]:
		add_box(board, Vector3(x, 0.0068, 0.146), Vector3(0.015, 0.0065, 0.010), sata)
		add_box(board, Vector3(x, 0.0070, 0.1512), Vector3(0.011, 0.0035, 0.00055), Color("101519"))
	for index in 5:
		var x := -0.098 + index * 0.029
		add_box(board, Vector3(x, 0.0051, 0.144), Vector3(0.013, 0.0032, 0.0065), Color("242b30"))
		for side in [-1.0, 1.0]:
			add_contacts(board, Vector3(x - 0.0048, 0.008, 0.144 + side * 0.0012), Vector3(x + 0.0048, 0.008, 0.144 + side * 0.0012), Vector3(0.0007, 0.0038, 0.0007), 5)
		board_print(board, ["JAUD1", "JRGB1", "JUSB1", "JUSB2", "JFP1"][index], Vector3(x, 0.0038, 0.136), 0.000070)
	board_print(board, "ATX_PWR1", Vector3(0.109, 0.0037, -0.034), 0.000072)
	for index in 4:
		add_box(board, Vector3(0.112 + index * 0.0022, 0.004, -0.117), Vector3(0.0016, 0.001, 0.0015), Color("e3e2d2"))


func build_rear_io(board: Node3D) -> void:
	var shield := add_box(board, Vector3(-0.121, 0.021, -0.082), Vector3(0.0035, 0.034, 0.126), Color("2e363f"))
	shield.material_override.metallic = 0.40
	var rear := Node3D.new()
	board.add_child(rear)
	rear.position.x = -0.123
	var blue := Color("4377a8")
	var red := Color("b74b40")
	var dark := Color("23272e")
	for y in [0.013, 0.024]:
		board_io_port(rear, Vector3(0, y, -0.137), Vector2(0.012, 0.005), dark)
		for z in [-0.100, -0.083]:
			board_io_port(rear, Vector3(0, y, z), Vector2(0.012, 0.005), blue)
	for y in [0.011, 0.021, 0.031]:
		board_io_port(rear, Vector3(0, y, -0.065), Vector2(0.012, 0.005), red)
	var flash := board_disc(rear, Vector3(-0.0016, 0.034, -0.137), 0.00165, 0.0025, Color("676b72"), 0.45)
	flash.rotation.z = PI / 2.0
	board_io_port(rear, Vector3(0, 0.010, -0.014), Vector2(0.005, 0.005), Color("231c20"))
	board_io_port(rear, Vector3(0, 0.013, -0.119), Vector2(0.013, 0.005), Color("575b65"))
	board_io_port(rear, Vector3(0, 0.026, -0.119), Vector2(0.014, 0.005), Color("6b6660"))
	board_io_port(rear, Vector3(0, 0.027, -0.047), Vector2(0.015, 0.011), Color("65674e"))
	board_io_port(rear, Vector3(0, 0.013, -0.047), Vector2(0.009, 0.0038), red)
	for y in [0.013, 0.028]:
		var antenna := board_disc(rear, Vector3(-0.0016, y, -0.031), 0.0033, 0.005, Color("ad874c"), 0.58)
		antenna.rotation.z = PI / 2.0
		var bore := board_disc(rear, Vector3(-0.0042, y, -0.031), 0.0017, 0.0006, Color("393126"))
		bore.rotation.z = PI / 2.0
	for jack in [Vector3(-0.001, 0.010, -0.022), Vector3(-0.001, 0.020, -0.022), Vector3(-0.001, 0.030, -0.022), Vector3(-0.001, 0.020, -0.014), Vector3(-0.001, 0.030, -0.014)]:
		var collar := board_disc(rear, jack, 0.0027, 0.0028, Color("818a90"), 0.45)
		collar.rotation.z = PI / 2.0
		var opening := board_disc(rear, jack + Vector3.LEFT * 0.0015, 0.00165, 0.00045, dark)
		opening.rotation.z = PI / 2.0


func board_io_port(panel: Node3D, at: Vector3, dimensions: Vector2, insert: Color) -> void:
	var bezel := Color("a4afb5")
	for side in [-1.0, 1.0]:
		add_box(panel, at + Vector3(-0.0016, side * dimensions.y * 0.5, 0), Vector3(0.004, 0.0008, dimensions.x + 0.001), bezel)
		add_box(panel, at + Vector3(-0.0016, 0, side * dimensions.x * 0.5), Vector3(0.004, dimensions.y, 0.0008), bezel)
	add_box(panel, at + Vector3.LEFT * 0.0005, Vector3(0.0006, dimensions.y, dimensions.x), Color("171c22"))
	add_box(panel, at + Vector3(-0.0015, -dimensions.y * 0.14, 0), Vector3(0.0014, dimensions.y * 0.32, dimensions.x * 0.78), insert)

func build_ryzen(model: Node3D, _size: Vector3) -> void:
	var package := MeshInstance3D.new()
	package.name = "BenchMacroRyzen7700X"
	package.mesh = preload("res://assets/closeup/am5/ryzen_7700x.res")
	model.add_child(package)
	var nameplate := add_model_label(model, "AMD RYZEN", Vector3(0, 0.00358, -0.0025), 0.00012)
	nameplate.rotation.x = -PI / 2.0
	nameplate.modulate = Color("202830")
	var sku := add_model_label(model, "7 7700X", Vector3(0, 0.00358, 0.0035), 0.00009)
	sku.rotation.x = -PI / 2.0
	sku.modulate = Color("3f484c")
	var pads := PackedVector3Array()
	for x in range(-13, 14):
		for z in range(-13, 14):
			if absi(x) > 3 or absi(z) > 3:
				pads.append(Vector3(x * 0.00127, -0.00338, z * 0.00127))
	add_contact_instances(model, pads, Vector3(0.00065, 0.00013, 0.00065))


func build_processor_socket(board: Node3D) -> void:
	var offset: Vector3 = parts[&"cpu"].mount - parts[&"board"].mount
	var socket := Node3D.new()
	board.add_child(socket)
	socket.position = Vector3(offset.x, 0.0054, offset.z)
	socket.name = "BenchMacroAM5Socket"
	var body := MeshInstance3D.new()
	body.name = "BenchMacroSocketBody"
	body.mesh = preload("res://assets/closeup/am5/socket_body.res")
	socket.add_child(body)
	# Both opposing spring banks use the same contact origin and 0.86 mm pitch.
	var springs := MultiMesh.new()
	springs.transform_format = MultiMesh.TRANSFORM_3D
	springs.mesh = preload("res://assets/closeup/am5/socket_contact.res")
	springs.instance_count = 39 * 41 - 7 * 9
	var index := 0
	for x in range(-19, 20):
		var lay := Basis(Vector3.UP, PI) if x < 0 else Basis.IDENTITY
		for z in range(-20, 21):
			if absi(x) > 3 or absi(z) > 4:
				var at := Vector3(x * 0.00086, 0.00265, z * 0.00086)
				springs.set_instance_transform(index, Transform3D(lay, at))
				index += 1
	var field := MultiMeshInstance3D.new()
	field.name = "BenchMacroContactField"
	field.multimesh = springs
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	socket.add_child(field)
	var stock := MeshInstance3D.new()
	stock.name = "StockRetentionBrackets"
	stock.mesh = preload("res://assets/closeup/am5/retention_brackets.res")
	socket.add_child(stock)
	board_print(socket, "SOCKET AM5", Vector3(0, 0.0006, 0.029), 0.000078)

func build_gpu(model: Node3D, size: Vector3) -> void:
	var cooler := preload("res://assets/closeup/gpu/cooler.scn").instantiate() as Node3D
	cooler.name = "GraphicsCardCooler"
	model.add_child(cooler)
	for x: float in [-0.103, 0.001, 0.105]:
		build_gpu_rotor(model, Vector3(x, 0.006, 0.020))
	var bottom := -size.y * 0.5
	build_gpu_edge(model, bottom)
	build_gpu_bracket(model, -size.x * 0.5, bottom)
	build_gpu_power_socket(model, size.y * 0.5)


func prepare_fan_rotors() -> void:
	for node in slot_nodes[&"gpu"].model.find_children("GpuRotor*", "Node3D", true, false):
		gpu_rotors.append(node)
	for id: StringName in [&"cooler", &"fan"]:
		var model: Node3D = slot_nodes[id].model
		var blades := model.find_children("Fan swept blade*", "MeshInstance3D", true, false)
		if blades.is_empty():
			continue
		var rotor := Node3D.new()
		rotor.name = "CoolingRotor"
		model.add_child(rotor)
		rotor.global_transform = (blades[0] as MeshInstance3D).global_transform
		for node in blades + model.find_children("Fan hub*", "MeshInstance3D", true, false):
			node.reparent(rotor, true)
		cooling_rotors.append(rotor)


func build_gpu_rotor(model: Node3D, at: Vector3) -> void:
	var rotor := MeshInstance3D.new()
	rotor.name = "GpuRotor"
	rotor.mesh = preload("res://assets/closeup/gpu/impeller.res")
	model.add_child(rotor, true)
	rotor.position = at


func build_gpu_edge(model: Node3D, bottom: float) -> void:
	var edge := PackedVector2Array([
		Vector2(GPU_EDGE_START, bottom), Vector2(GPU_EDGE_KEY - 0.0016, bottom),
		Vector2(GPU_EDGE_KEY - 0.0016, bottom + 0.004), Vector2(GPU_EDGE_KEY + 0.0016, bottom + 0.004),
		Vector2(GPU_EDGE_KEY + 0.0016, bottom), Vector2(GPU_EDGE_END, bottom),
		Vector2(GPU_EDGE_END, bottom + 0.021), Vector2(GPU_EDGE_START, bottom + 0.021),
	])
	add_extruded_outline(model, edge, 0.0017, Color("273633"))
	for side in [-1.0, 1.0]:
		var z: float = side * 0.00094
		var y := bottom + 0.003
		var pad := Vector3(0.00065, 0.0051, 0.00016)
		add_contacts(model, Vector3(GPU_EDGE_START + 0.0011, y, z), Vector3(GPU_EDGE_KEY - 0.0022, y, z), pad, 12)
		add_contacts(model, Vector3(GPU_EDGE_KEY + 0.0022, y, z), Vector3(GPU_EDGE_END - 0.0011, y, z), pad, 48)


func build_gpu_bracket(model: Node3D, rear: float, bottom: float) -> void:
	var steel := Color("9ca8ac")
	for z in [-0.022, 0.022]:
		add_box(model, Vector3(rear + 0.002, -0.006, z), Vector3(0.004, 0.117, 0.004), steel)
	add_box(model, Vector3(rear + 0.005, bottom + 0.008, 0), Vector3(0.010, 0.004, 0.048), steel)
	add_box(model, Vector3(rear + 0.005, 0.051, 0), Vector3(0.010, 0.004, 0.048), steel)
	for index in 4:
		var y := -0.044 + index * 0.025
		add_box(model, Vector3(rear + 0.004, y - 0.009, 0), Vector3(0.005, 0.006, 0.043), steel)
		var width := 0.014 if index == 0 else 0.016
		add_box(model, Vector3(rear + 0.003, y, -0.008), Vector3(0.005, 0.010, 0.003), steel)
		add_box(model, Vector3(rear + 0.003, y, 0.008), Vector3(0.005, 0.010, 0.003), steel)
		add_box(model, Vector3(rear + 0.005, y, 0), Vector3(0.0015, 0.009, width), Color("232a30"))
		add_box(model, Vector3(rear + 0.0039, y - 0.001, 0), Vector3(0.0008, 0.0014, width - 0.003), Color("ab955e"))


func build_gpu_power_socket(model: Node3D, top: float) -> void:
	var socket := CableConnector.make_socket(&"gpu")
	model.add_child(socket)
	socket.position = Vector3(GPU_POWER_X, top - 0.0015, 0)


func build_pcie_slots(board: Node3D) -> void:
	var offset: Vector3 = parts[&"gpu"].mount - parts[&"board"].mount
	var start := offset.x + GPU_EDGE_START - 0.002
	var end := offset.x + GPU_EDGE_END + 0.003
	for side in [-1.0, 1.0]:
		add_box(board, Vector3((start + end) * 0.5, 0.0085, offset.z + side * 0.003), Vector3(end - start, 0.008, 0.003), Color("9cabb0"))
	add_box(board, Vector3(offset.x + GPU_EDGE_KEY, 0.0085, offset.z), Vector3(0.0023, 0.008, 0.008), Color("4e5b61"))
	var pcie1_latch := add_box(board, Vector3(end + 0.004, 0.009, offset.z), Vector3(0.009, 0.010, 0.011), Color("63747d"))
	pcie1_latch.name = "PCIe1StaticLatch"
	for side in [-1.0, 1.0]:
		add_contacts(board, Vector3(start + 0.003, 0.0083, offset.z + side * 0.0018), Vector3(end - 0.003, 0.0083, offset.z + side * 0.0018), Vector3(0.00045, 0.0005, 0.0005), 78)
	for slot in [Vector2(0.117, end - start), Vector2(0.138, 0.025)]:
		for side in [-1.0, 1.0]:
			add_box(board, Vector3(start + slot.y * 0.5, 0.0068, slot.x + side * 0.003), Vector3(slot.y, 0.006, 0.0026), Color("30373e"))
		add_box(board, Vector3(start + slot.y + 0.002, 0.0078, slot.x), Vector3(0.005, 0.007, 0.008), Color("3a454c"))
	board_print(board, "PCI_E1", Vector3(start + 0.021, 0.0038, offset.z + 0.009), 0.000079)
	board_print(board, "PCI_E2", Vector3(start + 0.019, 0.0038, 0.108), 0.000072)
	board_print(board, "PCI_E3", Vector3(start + 0.014, 0.0038, 0.129), 0.000065)

func add_extruded_outline(parent: Node3D, outline: PackedVector2Array, thickness: float, color: Color) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var triangles := Geometry2D.triangulate_polygon(outline)
	for offset in range(0, triangles.size(), 3):
		for side in [1.0, -1.0]:
			surface.set_normal(Vector3.BACK * side)
			var order := [2, 1, 0] if side > 0 else [0, 1, 2]
			for index in order:
				var point := outline[triangles[offset + index]]
				surface.add_vertex(Vector3(point.x, point.y, thickness * side * 0.5))
	var winding := -1.0 if Geometry2D.is_polygon_clockwise(outline) else 1.0
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		var edge := (b - a).normalized()
		var half := thickness * 0.5
		var face := [Vector3(a.x, a.y, half), Vector3(b.x, b.y, half), Vector3(b.x, b.y, -half), Vector3(a.x, a.y, -half)]
		surface.set_normal(Vector3(edge.y, -edge.x, 0) * winding)
		var order := [0, 1, 2, 0, 2, 3] if winding > 0 else [0, 2, 1, 0, 3, 2]
		for vertex in order:
			surface.add_vertex(face[vertex])
	var model := MeshInstance3D.new()
	model.mesh = surface.commit()
	model.material_override = make_material(color)
	parent.add_child(model)
	return model


func add_contacts(parent: Node3D, first: Vector3, last: Vector3, size: Vector3, count: int, close_detail: bool = false) -> void:
	var positions := PackedVector3Array()
	for index in count:
		positions.append(first.lerp(last, float(index) / (count - 1)))
	add_contact_instances(parent, positions, size, close_detail)


func add_contact_instances(parent: Node3D, positions: PackedVector3Array, size: Vector3, close_detail: bool = false) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	var material := make_material(Color("d3aa53"))
	material.metallic = 0.45
	material.roughness = 0.36
	shape.material = material
	var contacts := MultiMesh.new()
	contacts.transform_format = MultiMesh.TRANSFORM_3D
	contacts.mesh = shape
	contacts.instance_count = positions.size()
	for index in positions.size():
		contacts.set_instance_transform(index, Transform3D(Basis.IDENTITY, positions[index]))
	var model := MultiMeshInstance3D.new()
	model.multimesh = contacts
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(model)
	if close_detail:
		register_contact_detail(model)


func add_model_label(parent: Node3D, text: String, at: Vector3, pixel_size: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 32
	label.outline_size = 0
	label.pixel_size = pixel_size
	label.modulate = Color("c9cfd4")
	parent.add_child(label)
	label.position = at
	return label

func build_storage_slots(board: Node3D) -> void:
	var origin: Vector3 = parts[&"board"].mount
	var ram_length: float = parts[&"ram_a"].size.z
	var slot_z: float = parts[&"ram_a"].mount.z - origin.z
	var dimm_a: float = parts[&"ram_a"].mount.x - origin.x
	var dimm_b: float = parts[&"ram_b"].mount.x - origin.x
	var slot_locations := [dimm_a - 0.013, dimm_a, dimm_b - 0.013, dimm_b]
	var dimm_static_clips := Node3D.new()
	dimm_static_clips.name = "DimmStaticClips"
	board.add_child(dimm_static_clips)
	for index in slot_locations.size():
		var x: float = slot_locations[index]
		board_print(board, ["A1", "A2", "B1", "B2"][index], Vector3(x, 0.0038, slot_z + ram_length * 0.5 + 0.011), 0.000077)
		for side in [-1.0, 1.0]:
			var rail := Vector3(x + side * 0.0019, 0.0066, slot_z)
			add_contacts(board, rail - Vector3.BACK * ram_length * 0.48, rail + Vector3.BACK * ram_length * 0.48, Vector3(0.00042, 0.00045, 0.00040), 104)
		for rail in [-0.0026, 0.0026]:
			add_box(board, Vector3(x + rail, 0.0061, slot_z), Vector3(0.0015, 0.0052, ram_length + 0.004), Color("12191e"))
		add_box(board, Vector3(x, 0.0063, slot_z + DIMM_KEY_OFFSET), Vector3(0.004, 0.0045, 0.0015), Color("5d676c"))
		for end in [-1.0, 1.0]:
			var is_active_slot := x == dimm_a or x == dimm_b
			var clip_color := Color("77868b") if is_active_slot else Color("34414a")
			var clip_parent: Node3D = dimm_static_clips if is_active_slot else board
			add_box(clip_parent, Vector3(x, 0.0080, slot_z + end * (ram_length * 0.5 + 0.0025)), Vector3(0.008, 0.009, 0.005), clip_color)
	var ssd: Dictionary = parts[&"ssd"]
	var center: Vector3 = ssd.mount - origin
	var mouth := center.x - float(ssd.size.x) * 0.5
	add_box(board, Vector3(mouth - 0.002, center.y - 0.002, center.z), Vector3(0.007, 0.004, 0.025), Color("1c2329"))
	add_box(board, Vector3(mouth + 0.0006, center.y + 0.002, center.z), Vector3(0.003, 0.0018, 0.025), Color("3f454b"))
	var key_z := center.z - float(ssd.size.z) * 0.5 + M2_KEY_OFFSET_FROM_EDGE
	add_box(board, Vector3(mouth + 0.0014, center.y - 0.00065, key_z), Vector3(0.0027, 0.0012, 0.0013), Color("5d676c"))
	add_contacts(board, Vector3(mouth + 0.0017, center.y - 0.0007, center.z - 0.009), Vector3(mouth + 0.0017, center.y - 0.0007, center.z + 0.009), Vector3(0.0018, 0.00022, 0.00036), 28)
	board_print(board, "M.2_1", Vector3(center.x - 0.016, 0.0038, center.z - 0.016), 0.000100)
	for x in [center.x + 0.025, center.x + 0.040, center.x + 0.057]:
		board_disc(board, Vector3(x, 0.0036, center.z), 0.0020, 0.00025, Color("8e8060"), 0.53)
		board_disc(board, Vector3(x, 0.0038, center.z), 0.00085, 0.00019, Color("181d22"))
	board_print(board, "M.2_2 / M.2_3", Vector3(0.036, 0.00375, 0.120), 0.000071)


func add_fan(parent: Node3D, at: Vector3, radius: float) -> MeshInstance3D:
	var fan := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.009
	fan.mesh = mesh
	fan.material_override = make_material(Color("28343f"))
	parent.add_child(fan)
	fan.position = at
	for angle in [0.0, 60.0, 120.0]:
		var blade := add_box(fan, Vector3(0, 0.006, 0), Vector3(radius * 1.6, 0.003, radius * 0.22), Color("5e6f7d"))
		blade.rotation_degrees.y = angle
	return fan


func add_cable_segment(parent: Node3D, from: Vector3, to: Vector3, width := 0.008) -> void:
	var segment := add_box(parent, (from + to) / 2.0, Vector3(width, width, from.distance_to(to)), Color("d1a35b"))
	segment.look_at(to)


func add_solid(at: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	body.position = at
	add_box(body, Vector3.ZERO, size, color)


func add_box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.material_override = make_material(color)
	parent.add_child(box)
	box.position = at
	return box


func make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material


func add_target(at: Vector3, size: Vector3, kind: StringName, id: StringName = &"") -> Area3D:
	var target := Area3D.new()
	target.collision_mask = 0
	target.set_meta(&"kind", kind)
	target.set_meta(&"part_id", id)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	target.add_child(collision)
	add_child(target)
	target.position = at
	return target




func build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_canvas = layer
	var hud := Control.new()
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(guide_display)
	guide_display.build(hud, focus_work_order)
	count_label = guide_display.count
	status = guide_display.status
	prompt = guide_display.prompt
	crosshair = add_hud_label(hud, "+", 22)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.position -= crosshair.size / 2.0
	build_screw_inventory_hud(hud)
	var panel := PanelContainer.new()
	hud.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -420
	panel.offset_right = -24
	panel.offset_top = 94
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diagnostics = add_hud_label(panel, "", 15)
	diagnostics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	diagnostics.custom_minimum_size.x = 360
	panel.hide()
	build_comfort_controls(hud)
	catalog_browser = CatalogBrowser.new()
	catalog_browser.preview_builder = make_catalog_preview
	add_child(catalog_browser)
	catalog_browser.closed.connect(restore_after_catalog)


func build_screw_inventory_hud(hud: Control) -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 76)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.12, 0.15, 0.95)
	style.border_color = Color("4a616c")
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 7
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override(&"panel", style)
	hud.add_child(panel)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(rows)
	add_hud_label(rows, "物品栏 · 螺丝", 16)
	screw_inventory_label = add_hud_label(rows, "", 15)
	build_precision_bag_hud(hud)


func build_precision_bag_hud(hud: Control) -> void:
	precision_bag_panel = PanelContainer.new()
	precision_bag_panel.position = Vector2(18, 76)
	precision_bag_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.12, 0.15, 0.90)
	style.border_color = Color("527280")
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 7
	style.content_margin_bottom = 8
	precision_bag_panel.add_theme_stylebox_override(&"panel", style)
	hud.add_child(precision_bag_panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 5)
	precision_bag_panel.add_child(rows)
	add_hud_label(rows, "工具背包 · 螺丝与小件", 15)
	precision_bag_label = add_hud_label(rows, "", 14)
	precision_bag_actions = HBoxContainer.new()
	precision_bag_actions.add_theme_constant_override(&"separation", 6)
	rows.add_child(precision_bag_actions)
	var return_one := add_comfort_button(precision_bag_actions, "放回 1 件 (G)")
	return_one.custom_minimum_size = Vector2(0, 26)
	return_one.pressed.connect(func():
		if precision_desktop:
			precision_desktop.return_one_from_bag()
			update_precision_bag_hud()
	)
	var return_all := add_comfort_button(precision_bag_actions, "全部放回")
	return_all.custom_minimum_size = Vector2(0, 26)
	return_all.pressed.connect(func():
		if precision_desktop:
			precision_desktop.return_all_from_bag()
			update_precision_bag_hud()
	)
	precision_bag_panel.hide()


func update_precision_bag_hud() -> void:
	if not is_instance_valid(precision_bag_panel):
		return
	var lines := PackedStringArray()
	if precision_enabled and precision_xr == null and precision_desktop:
		lines = precision_desktop.bag_summary_lines()
	precision_bag_panel.visible = not lines.is_empty()
	if precision_bag_panel.visible:
		precision_bag_label.text = "\n".join(lines)


func update_screw_inventory_hud() -> void:
	screw_inventory_label.get_parent().get_parent().visible = not precision_enabled and not screw_inventory.is_empty()
	if screw_inventory.is_empty():
		screw_inventory_label.text = "空 · 左键拾取"
		return
	var lines := PackedStringArray()
	for type: String in screw_inventory:
		var indicator := "▸ " if type == selected_screw_type else "    "
		lines.append("%s%s  ×%d" % [indicator, screw_type_name(type), screw_inventory[type].size()])
	lines.append("F 切换种类 · G 放回一颗" if screw_inventory.size() > 1 else "G 放回一颗")
	screw_inventory_label.text = "\n".join(lines)

func add_hud_label(parent: Control, text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_outline_color", Color(0.08, 0.10, 0.12, 0.95))
	label.add_theme_constant_override(&"outline_size", 6)
	parent.add_child(label)
	return label




func build_comfort_controls(hud: Control) -> void:
	var toolbar := guide_display.view_tools
	var actions := guide_display.actions
	var view_labels := ["全景", "机箱", "主板"]
	for index in VIEW_NAMES.size():
		var button := add_comfort_button(toolbar, "%d  %s" % [index + 1, view_labels[index]])
		button.tooltip_text = VIEW_NAMES[index]
		button.pressed.connect(set_fixed_view.bind(index))
		button.toggle_mode = true
		view_buttons.append(button)
	rear_view_button = add_comfort_button(toolbar, "4  后部")
	rear_view_button.tooltip_text = "从机箱后侧操作电源和风扇螺丝"
	rear_view_button.pressed.connect(set_fixed_view.bind(3))
	rear_view_button.toggle_mode = true
	rear_view_button.visible = false
	mode_button = add_comfort_button(actions, "V  第一人称")
	mode_button.pressed.connect(toggle_camera_mode)
	precise_button = add_comfort_button(actions, "F3  精细装配")
	precise_button.toggle_mode = true
	precise_button.pressed.connect(func(): set_precision_mode(not precision_enabled))
	settings_button = add_comfort_button(actions, "F1  设置")
	settings_button.pressed.connect(toggle_comfort_settings)
	var browse_button := add_comfort_button(actions, "F2  硬件库")
	browse_button.pressed.connect(open_hardware_catalog)
	var overlay := ColorRect.new()
	overlay.color = Color(0.04, 0.07, 0.10, 0.76)
	hud.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_panel = overlay
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 430
	center.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = BenchDisplay.INK
	style.border_color = Color("536c7a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	panel.add_theme_stylebox_override(&"panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 12)
	panel.add_child(rows)
	add_hud_label(rows, "工作台设置", 23)
	controls_hint = BenchDisplay.label(rows, "", 15, BenchDisplay.MUTED)
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	first_setting = add_comfort_slider(rows, "第一人称移动速度", 0.45, SPEED, 0.05, movement_speed, " 米/秒", set_movement_speed)
	add_comfort_slider(rows, "鼠标灵敏度", 0.20, 1.25, 0.05, look_multiplier, " 倍", set_look_multiplier)
	var graphics := HBoxContainer.new()
	rows.add_child(graphics)
	var graphics_label := add_hud_label(graphics, "阴影质量", 16)
	graphics_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var shadows := OptionButton.new()
	graphics.add_child(shadows)
	shadows.custom_minimum_size = Vector2(116, 34)
	for text in ["关闭", "低", "高"]:
		shadows.add_item(text)
	shadows.select(shadow_quality)
	shadows.item_selected.connect(set_shadow_quality)
	var done := add_comfort_button(rows, "完成 · Esc")
	done.pressed.connect(toggle_comfort_settings)
	settings_panel.hide()


func add_comfort_button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	BenchDisplay.style_button(button)
	button.custom_minimum_size = Vector2(0, 32)
	parent.add_child(button)
	return button


func add_comfort_slider(parent: Control, title: String, minimum: float, maximum: float, step: float, initial: float, unit: String, changed: Callable) -> HSlider:
	var rows := VBoxContainer.new()
	parent.add_child(rows)
	var label := add_hud_label(rows, "%s  %.2f%s" % [title, initial, unit], 16)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = initial
	slider.tooltip_text = title
	slider.custom_minimum_size.y = 28
	rows.add_child(slider)
	slider.value_changed.connect(func(value: float) -> void:
		label.text = "%s  %.2f%s" % [title, value, unit]
		changed.call(value)
	)
	return slider


func load_comfort_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var config := ConfigFile.new()
	if config.load(COMFORT_CONFIG) == OK:
		fixed_view = bool(config.get_value("comfort", "fixed_view", fixed_view))
		movement_speed = clampf(float(config.get_value("comfort", "speed", movement_speed)), 0.45, SPEED)
		look_multiplier = clampf(float(config.get_value("comfort", "sensitivity", look_multiplier)), 0.20, 1.25)
		shadow_quality = clampi(int(config.get_value("comfort", "shadows", shadow_quality)), 0, 2)


func save_comfort_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var config := ConfigFile.new()
	config.set_value("comfort", "fixed_view", fixed_view)
	config.set_value("comfort", "speed", movement_speed)
	config.set_value("comfort", "sensitivity", look_multiplier)
	config.set_value("comfort", "shadows", shadow_quality)
	if config.save(COMFORT_CONFIG) != OK:
		status.text = "本次设置已应用，但保存失败。"


func set_movement_speed(speed: float) -> void:
	movement_speed = speed


func set_look_multiplier(multiplier: float) -> void:
	look_multiplier = multiplier


func set_shadow_quality(quality: int) -> void:
	shadow_quality = quality
	apply_shadow_quality()


func apply_shadow_quality() -> void:
	key_light.shadow_enabled = shadow_quality > 0
	key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if shadow_quality == 2 else DirectionalLight3D.SHADOW_ORTHOGONAL
	if shadow_quality > 0:
		RenderingServer.directional_shadow_atlas_set_size(4096 if shadow_quality == 2 else 2048, true)


func toggle_comfort_settings() -> void:
	settings_panel.visible = not settings_panel.visible
	for button in view_buttons:
		button.disabled = settings_panel.visible
	if rear_view_button:
		rear_view_button.disabled = settings_panel.visible
	mode_button.disabled = settings_panel.visible or precision_enabled
	precise_button.disabled = settings_panel.visible
	settings_button.disabled = settings_panel.visible
	if settings_panel.visible:
		cancel_reset_hold()
		first_setting.grab_focus()
		interact_pending = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		focused = null
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		update_prompt()
	else:
		get_viewport().gui_release_focus()
		apply_camera_mode()
		save_comfort_settings()


func toggle_camera_mode() -> void:
	if fixed_view:
		fixed_view = false
		apply_camera_mode()
		save_comfort_settings()
	else:
		set_fixed_view(view_index)


func set_fixed_view(index: int) -> void:
	fixed_focus = Vector3.INF
	if precision_enabled and precision_desktop and precision_xr == null:
		precision_desktop.set_view_preset(index)
		_sync_precision_view_buttons()
		return
	var changed_mode := not fixed_view
	fixed_view = true
	view_index = clampi(index, 0, VIEW_NAMES.size() - 1)
	apply_camera_mode()
	if changed_mode:
		save_comfort_settings()


func _sync_precision_view_buttons() -> void:
	if not precision_desktop:
		return
	var active_preset: int = precision_desktop.orbit.preset_index()
	for index in view_buttons.size():
		view_buttons[index].set_pressed_no_signal(active_preset == index)
	if rear_view_button:
		rear_view_button.set_pressed_no_signal(active_preset == 3)


func apply_camera_mode() -> void:
	interact_pending = false
	focused = null
	update_prompt()
	get_viewport().gui_release_focus()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var desktop_precision := precision_enabled and precision_desktop != null and precision_xr == null
	if fixed_view:
		if not desktop_precision:
			update_fixed_camera()
		fixed_camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		pointer_position = get_viewport().get_mouse_position()
	else:
		camera.make_current()
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if desktop_precision:
		_sync_precision_view_buttons()
	else:
		for index in view_buttons.size():
			view_buttons[index].set_pressed_no_signal(fixed_view and index == view_index)
	if rear_view_button:
		rear_view_button.visible = desktop_precision
	mode_button.text = "V  第一人称" if fixed_view else "V  固定视角"
	controls_hint.text = (PrecisionDesktop.CONTROLS if precision_enabled else (FIXED_HINT if fixed_view else FPS_HINT)) + "\nH 定位工单目标 · 长按 R 重新装机，松开取消"
	crosshair.visible = not fixed_view and not precision_enabled
	if held_model:
		held_model.visible = not fixed_view
	update_contact_detail()


func register_contact_detail(detail: GeometryInstance3D) -> void:
	contact_details.append(detail)
	detail.tree_exiting.connect(contact_details.erase.bind(detail))


func update_contact_detail() -> void:
	if precision_enabled and precision_desktop and precision_xr == null:
		var close: bool = precision_desktop.is_close_view()
		for detail in contact_details:
			detail.visible = close
		return
	if fixed_view and precision_xr == null:
		for detail in contact_details:
			detail.visible = view_index == 2 or fixed_focus.is_finite()
		return
	var eyes := get_viewport().get_camera_3d() if precision_xr else camera
	var scale := 1.0 if precision_xr else tan(deg_to_rad(eyes.fov) * 0.5) / tan(deg_to_rad(CAMERA_ZOOM_FOV[0]) * 0.5)
	for detail in contact_details:
		var distance := eyes.global_position.distance_to(detail.global_position) * scale
		detail.visible = distance < (0.92 if detail.visible else 0.82)


func update_fixed_camera() -> void:
	if precision_enabled and precision_desktop and precision_xr == null:
		return
	fixed_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	fixed_camera.near = 0.035
	var center: Vector3 = fixed_focus if fixed_focus.is_finite() else VIEW_CENTERS[view_index]
	fixed_camera.position = center + Vector3.UP * VIEW_HEIGHTS[view_index]
	fixed_camera.look_at(center, Vector3.FORWARD)
	var viewport_size := get_viewport().get_visible_rect().size
	var extent: Vector2 = Vector2(0.44, 0.32) if fixed_focus.is_finite() else VIEW_EXTENTS[view_index]
	fixed_camera.size = maxf(extent.y, extent.x * viewport_size.y / maxf(1.0, viewport_size.x))
	fixed_camera.v_offset = fixed_camera.size * 0.026 if view_index != 0 else 0.0


func make_catalog_preview(entry: Dictionary, parent: Node3D) -> Node3D:
	if not training_ready:
		return null
	match entry.id:
		"pcpp:LwNxFT": return make_part_model(parent, Vector3.ZERO, &"board")
		"amd_cpu:amd-ryzen-7-7700x", "pcpp:WfqPxr":
			return make_part_model(parent, Vector3.ZERO, &"cpu")
		"pcpp:34ytt6": return make_part_model(parent, Vector3.ZERO, &"ssd")
		"pcpp:3QDQzy": return make_part_model(parent, Vector3.ZERO, &"gpu")
		"pcpp:hMLFf7": return make_part_model(parent, Vector3.ZERO, &"ram_a")
	return null


func open_hardware_catalog() -> void:
	if catalog_browser.visible or settings_panel.visible:
		return
	cancel_reset_hold()
	catalog_mouse_mode = Input.mouse_mode
	interact_pending = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	catalog_browser.open()


func restore_after_catalog() -> void:
	Input.mouse_mode = catalog_mouse_mode


func _sync_manual_launcher() -> void:
	manual_panel.visible = precision_xr == null and not settings_panel.visible and not catalog_browser.visible and not service_panel.opened()


func make_service_station(parent: Node) -> FrontIOStation:
	var station := FrontIOStation.new()
	parent.add_child(station)
	station.setup(self, service_desk.front_io_task)
	station.feedback_presented.connect(service_desk.station_feedback)
	return station


func enter_service_wiring_xr() -> void:
	if not service_desk.wiring or service_wiring_xr:
		return
	front_io.hide()
	service_xr_station = make_service_station(self)


func leave_service_wiring_xr() -> void:
	if not service_wiring_xr:
		return
	service_xr_station.hide()
	service_xr_station.queue_free()
	service_xr_station = null
	front_io.show()
	if service_desk.wiring:
		service_desk.choose(&"back")


func open_service_desk() -> void:
	if not training_ready or not manual_panel.visible or manual_panel.opened():
		return
	service_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	service_panel.open()
	_on_manual_opened(true)
	_sync_manual_launcher()


func _service_panel_closed() -> void:
	Input.mouse_mode = service_mouse_mode
	_on_manual_opened(false)
	_sync_manual_launcher()


func _on_manual_opened(is_open: bool) -> void:
	if service_launcher != null:
		service_launcher.visible = not is_open
	if is_open:
		cancel_reset_hold()
		interact_pending = false
		focused = null
		if precision_enabled and not precision_xr:
			precision_desktop.release_pointer_buttons()


func _input(event: InputEvent) -> void:
	if training_ready:
		var key_down: bool = event is InputEventKey and event.pressed and not event.echo
		if service_panel.opened():
			if key_down and event.physical_keycode in [KEY_ESCAPE, KEY_F6]:
				service_panel.close()
				get_viewport().set_input_as_handled()
			return
		if key_down and event.physical_keycode == KEY_F6 and manual_panel.visible and not manual_panel.opened():
			open_service_desk()
			get_viewport().set_input_as_handled()
			return
	if training_ready and manual_panel.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_F5 or (manual_panel.opened() and event.physical_keycode == KEY_ESCAPE):
				manual_panel.toggle()
				get_viewport().set_input_as_handled()
				return
		if manual_panel.opened():
			return
	if event is InputEventKey and event.physical_keycode == KEY_R and training_ready and not precision_xr:
		if not event.pressed:
			cancel_reset_hold()
		elif not event.echo and reset_hold_elapsed < 0.0 and not settings_panel.visible and not catalog_browser.visible and (precision_enabled or fixed_view or first_person_captured()):
			reset_hold_elapsed = 0.0
			guide_display.show_reset_progress(0.0)
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if training_ready and not catalog_browser.visible and not settings_panel.visible and event.physical_keycode == KEY_H and not precision_xr:
		focus_work_order()
		get_viewport().set_input_as_handled()
		return
	if training_ready and not catalog_browser.visible and not settings_panel.visible and event.physical_keycode == KEY_F3:
		set_precision_mode(not precision_enabled)
		get_viewport().set_input_as_handled()
		return
	if precision_enabled and precision_xr != null:
		if event.physical_keycode == KEY_F4:
			precision_xr.recenter()
			get_viewport().set_input_as_handled()
		return
	if catalog_browser.visible:
		if event.physical_keycode in [KEY_F2, KEY_ESCAPE]:
			catalog_browser.close()
			get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_F2 and not settings_panel.visible:
		open_hardware_catalog()
		get_viewport().set_input_as_handled()
		return
	if not training_ready:
		return
	if event.physical_keycode == KEY_F1 or (event.physical_keycode == KEY_ESCAPE and settings_panel.visible):
		toggle_comfort_settings()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not training_ready or settings_panel.visible or catalog_browser.visible or manual_panel.opened() or service_panel.opened():
		return
	if precision_enabled:
		precision_input(event)
		return
	var captured := first_person_captured()
	if event is InputEventMouseMotion:
		if fixed_view:
			pointer_position = event.position
		elif captured:
			var zoom_scale := tan(deg_to_rad(camera.fov) * 0.5) / tan(deg_to_rad(CAMERA_ZOOM_FOV[0]) * 0.5)
			var sensitivity := MOUSE_SENSITIVITY * look_multiplier * zoom_scale
			player.rotate_y(-event.screen_relative.x * sensitivity)
			camera.rotation.x = clampf(camera.rotation.x - event.screen_relative.y * sensitivity, -1.52, 1.52)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if captured or fixed_view:
				click_position = event.position
				interact_pending = true
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and captured:
			change_zoom(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and captured:
			change_zoom(-1)
		elif event.button_index == MOUSE_BUTTON_RIGHT and (captured or fixed_view):
			interact_pending = false
			return_part()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3: set_fixed_view(event.physical_keycode - KEY_1)
			KEY_V: toggle_camera_mode()
			KEY_ESCAPE:
				interact_pending = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if fixed_view or captured:
			match event.physical_keycode:
				KEY_Q: rotate_part(-1)
				KEY_E: rotate_part(1)
				KEY_F: cycle_screw_type()
				KEY_G: return_inventory_screw()
				KEY_Z: change_zoom(-zoom_step)
				KEY_TAB: diagnostics.get_parent().visible = not diagnostics.get_parent().visible


func change_zoom(step: int) -> void:
	zoom_step = clampi(zoom_step + step, 0, CAMERA_ZOOM_FOV.size() - 1)
	camera.fov = CAMERA_ZOOM_FOV[zoom_step]
	update_contact_detail()


func first_person_captured() -> bool:
	return not fixed_view and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless")


func refresh_work_order() -> void:
	if training_ready:
		work_order = WorkOrder.snapshot(self)
		manual_visuals.refresh()
		front_io.refresh()
		if manual_training.active:
			manual_training.update_order(work_order)
			if front_io.is_active():
				work_order.target = front_io.focus_point()
				work_order.panel_action = false
		guide_display.update_order(work_order, status.text)


func focus_work_order() -> void:
	refresh_work_order()
	if work_order.is_empty() or work_order.get("training_complete", work_order.powered and work_order.ready) or precision_xr:
		return
	if work_order.get("panel_action", false):
		if not manual_panel.opened():
			manual_panel.toggle()
		return
	if front_io.is_active():
		precision_desktop.set_view_preset(0, true)
		precision_desktop.orbit.focus_point(front_io.focus_point(), 0.45)
		return
	if manual_training.active and manual_training.current_step() in [7, 19, 24]:
		observe_manual_step(manual_training.current_step())
		return
	var point: Vector3 = work_order.target
	if precision_enabled:
		precision_desktop.orbit.focus_point(point, 0.35)
	else:
		fixed_focus = point
		fixed_view = true
		apply_camera_mode()
		for button in view_buttons:
			button.set_pressed_no_signal(false)


func observe_manual_step(number: int) -> void:
	if not manual_training.active or manual_training.current_step() != number:
		return
	if number in [7, 19, 24]:
		if not precision_xr:
			precision_desktop.orbit.focus_point(manual_training.inspection_target(number), 0.35)
		manual_training.observe(number)
		refresh_work_order()
	elif not precision_xr:
		focus_work_order()


func cancel_reset_hold() -> void:
	if reset_hold_elapsed >= 0.0:
		reset_hold_elapsed = -1.0
		guide_display.show_reset_progress(-1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		cancel_reset_hold()


func _physics_process(delta: float) -> void:
	if reset_hold_elapsed >= 0.0:
		reset_hold_elapsed += delta
		if reset_hold_elapsed + 0.000001 >= RESET_HOLD_SECONDS:
			reset_build()
			return
		guide_display.show_reset_progress(reset_hold_elapsed / RESET_HOLD_SECONDS)
	if not training_ready or settings_panel.visible or catalog_browser.visible or manual_panel.opened() or service_panel.opened():
		return
	if powered:
		for rotor in gpu_rotors:
			rotor.rotate_object_local(Vector3.BACK, 13.0 * delta)
		for rotor in cooling_rotors:
			rotor.rotate_object_local(Vector3.UP, 18.0 * delta)
	guide_elapsed += delta
	if guide_elapsed >= 0.18:
		guide_elapsed = 0.0
		refresh_work_order()
		if precision_xr:
			update_contact_detail()
	if precision_xr == null:
		guide_display.project_target(get_viewport().get_camera_3d())
	if precision_enabled:
		if precision_xr:
			precision_xr.sample()
			if service_wiring_xr:
				if not precision_xr.is_workbench_menu_open():
					service_xr_station.tick_xr(precision)
					if not service_desk.wiring:
						leave_service_wiring_xr()
						precision_xr.open_service_desk()
				return
			if front_io.is_active():
				if not precision_xr.is_workbench_menu_open():
					front_io.tick_xr(precision)
				return
		else:
			precision_desktop.sample(delta)
			prompt.text = precision_desktop.readout()
			_sync_precision_view_buttons()
			update_precision_bag_hud()
		precision.update_hands(delta)
		return
	if first_person_captured():
		var movement := Vector3(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			0,
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		).limit_length()
		var direction := player.transform.basis * movement
		player.velocity = Vector3(direction.x * movement_speed, player.velocity.y - 9.8 * delta, direction.z * movement_speed)
		player.move_and_slide()
	if held_model and not fixed_view:
		held_model.global_basis = Basis(Vector3.UP, held_turn * PI / 2.0) * (slot_nodes[held_part].model as Node3D).global_basis
	if not fixed_view:
		detail_update_time += delta
		if detail_update_time >= 0.15:
			detail_update_time = 0.0
			update_contact_detail()
	if fixed_view:
		var usable_pointer := not get_viewport().gui_get_hovered_control() and get_viewport().get_visible_rect().has_point(pointer_position)
		var target := target_at(pointer_position) if usable_pointer else null
		if is_instance_valid(focused) != is_instance_valid(target):
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if target else Input.CURSOR_ARROW)
		focused = target
	else:
		focused = target_at(Vector2.ZERO) if first_person_captured() else null
	if interact_pending:
		interact_pending = false
		var clicked := target_at(click_position) if fixed_view else focused
		if clicked:
			interact(clicked)
	update_prompt()


func target_at(screen_point: Vector2) -> Area3D:
	var origin := camera.global_position
	var direction := -camera.global_transform.basis.z
	if fixed_view:
		origin = fixed_camera.project_ray_origin(screen_point)
		direction = fixed_camera.project_ray_normal(screen_point)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * REACH, 1 if fixed_view else 3)
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") as Area3D



func interact(target: Area3D) -> void:
	var id: StringName = target.get_meta(&"part_id")
	match target.get_meta(&"kind"):
		&"source": pick_part(id)
		&"slot": install_part(id)
		&"screw_pile": pick_screw_from_pile(String(id))
		&"board_screw": interact_with_screw(target as BoardScrew)
		&"screw_hole": seat_board_screw(int(String(id)))
		&"latch": toggle_latch()
		&"ssd_lock": fasten_ssd()
		&"wire_start": select_cable(id)
		&"connector":
			if connected.has(id) and selected_cable == &"":
				disconnect_cable(id)
			else:
				connect_cable(id)
		&"power": power_on()
		&"radiator": toggle_radiator()
		&"remove_gpu": remove_gpu()


func update_prompt() -> void:
	crosshair.modulate = Color("f5bc69") if focused else Color.WHITE
	if not focused:
		prompt.text = ""
		return
	var description := ""
	var id: StringName = focused.get_meta(&"part_id")
	match focused.get_meta(&"kind"):
		&"source":
			var record := catalog.definition(parts[id].definition)
			description = "拿起 %s" % record.model
		&"slot": description = "安装到 %s" % parts[id].socket
		&"screw_pile":
			description = "拾取一颗 %s · 剩余 %d 颗" % [screw_type_name(String(id)), focused.get_meta(&"remaining", 0)]
		&"board_screw":
			var screw := focused as BoardScrew
			description = "拧紧 %s（%02d）" % [screw_type_name(screw.definition_id), screw.serial]
		&"screw_hole":
			description = "孔位 %d · %s" % [int(String(id)) + 1, "放入螺丝" if selected_screw_type == BoardScrew.DEFINITION_ID else "需要主板螺丝 #6-32"]
		&"latch": description = "扣上 AM5 压杆" if cpu_latch_open else "抬起 AM5 压杆"
		&"ssd_lock": description = "锁紧 M.2 尾端"
		&"wire_start": description = "拿起 %s 线头" % CONNECTIONS[id][0]
		&"connector": description = ("拔出 %s" if connected.has(id) else "连接 %s") % CONNECTIONS[id][0]
		&"power": description = "关闭模拟整机" if powered else "启动模拟自检"
		&"radiator": description = "撤下前置 360 冷排样件" if radiator_installed else "放入前置 360 冷排样件"
		&"remove_gpu": description = "取出显卡"
	prompt.text = description


func pick_part(id: StringName) -> void:
	if powered or installed.has(id):
		return
	if not hands_empty():
		status.text = "先用右键放回零件或线头。"
		return
	held_part = id
	held_turn = parts[id].turn
	held_model = make_part_model(camera, Vector3(0.22, -0.16, -0.43), id)
	held_model.visible = not fixed_view
	update_contact_detail()
	rotate_part(0)


func rotate_part(step: int) -> void:
	if not held_model:
		return
	held_turn = posmod(held_turn + step, 4)
	held_model.global_basis = Basis(Vector3.UP, held_turn * PI / 2.0) * (slot_nodes[held_part].model as Node3D).global_basis
	refresh_parts()
	var socket: String = parts[held_part].socket
	var model: String = catalog.definition(parts[held_part].definition).model
	status.text = "%s · 对准 %s，左键安装。" % [model, socket] if held_turn == 0 else "%s · 目标 %s，按 Q/E 对齐方向。" % [model, socket]


func install_part(socket: StringName) -> void:
	if powered or installed.has(socket) or held_part == &"":
		return
	if held_part != socket:
		status.text = "插槽不匹配。%s应装到 %s。" % [parts[held_part].label, parts[held_part].socket]
		return
	if held_turn != 0:
		status.text = "方向未对齐，按 Q / E 转动零件。"
		return
	var issue := installation_issue(socket)
	if not issue.is_empty():
		status.text = issue
		return
	installed[socket] = true
	if not precision_enabled:
		classic_changes[socket] = true
	clear_held_part()
	refresh_parts()
	match socket:
		&"board": status.text = "主板已就位。拾取零件盘里的螺丝，瞄准空孔放入，再点击螺丝头拧紧。"
		&"cpu": status.text = "处理器已就位。扣上 AM5 压杆。"
		&"ssd": status.text = "M.2 已插入。点击盘尾锁点固定。"
		_ : status.text = "%s已安装。" % parts[socket].label


func set_precision_mode(enabled: bool, request_vr := false) -> void:
	if request_vr:
		headset_requested = true
	if enabled == precision_enabled:
		return
	cancel_reset_hold()
	if not precision:
		precision = PrecisionSession.new()
		add_child(precision)
		precision.setup(self)
		precision_desktop = PrecisionDesktop.new()
		add_child(precision_desktop)
	if enabled:
		precision_restore_fixed = fixed_view
	elif precision_xr:
		leave_service_wiring_xr()
		precision_xr.stop()
		precision_xr.queue_free()
		precision_xr = null
	precision_enabled = enabled
	if enabled:
		precision.apply_classic_changes(classic_changes)
		classic_changes.clear()
	precision.set_running(enabled)
	if enabled:
		if not hands_empty():
			return_part()
		fixed_view = true
		if headset_requested:
			var adapter := PrecisionXR.new()
			add_child(adapter)
			if adapter.start(precision, Vector3(-0.18, 0.0, 0.71)):
				precision_xr = adapter
			else:
				adapter.queue_free()
		if not precision_xr:
			precision_desktop.start(precision, self)
			apply_camera_mode()
		if precision_xr:
			precision.say("双手靠近零件，侧握键抓握，扳机捏取和压紧。")
		elif headset_requested:
			precision.say("未检测到 OpenXR 头显，已进入精细键鼠模式。")
		else:
			precision.say("右键拖动旋转视角，滚轮缩放。")
	else:
		if precision_desktop:
			precision_desktop.stop()
		fixed_view = precision_restore_fixed
		apply_camera_mode()
	hud_canvas.visible = precision_xr == null
	_sync_manual_launcher()
	guide_display.set_headset(precision_xr != null)
	update_precision_bag_hud()
	mode_button.disabled = enabled
	precise_button.set_pressed_no_signal(enabled)
	interact_pending = false
	focused = null
	refresh_parts()
	update_prompt()
	refresh_work_order()


func precision_input(event: InputEvent) -> void:
	if precision_xr:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and front_io.is_active() and front_io.click_at(event.position):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3, KEY_4:
				set_fixed_view(event.physical_keycode - KEY_1)
				get_viewport().set_input_as_handled()
				return
			KEY_TAB:
				precision.toggle_guides()
				get_viewport().set_input_as_handled()
				return
	if precision_desktop.handle_input(event):
		get_viewport().set_input_as_handled()


func precision_board_available() -> bool:
	return installed.has(&"board") and fastened_screw_count() == screw_targets.size()


func board_accepts_components() -> bool:
	return precision_board_available() or (precision_enabled and precision and precision.tray.is_on_bench())


func finish_precision_install(id: StringName) -> bool:
	if not precision_enabled or powered or installed.has(id):
		return false
	var issue := installation_issue(id)
	if not issue.is_empty():
		precision.say(issue)
		return false
	installed[id] = true
	refresh_parts()
	precision.say("%s已就位。" % parts[id].label)
	return true


func set_precision_latch(open: bool) -> void:
	if precision_enabled and not powered and board_accepts_components() and not installed.has(&"cooler"):
		cpu_latch_open = open
		latch_model.rotation.x = -1.08 if open else 0.0
		refresh_parts()


func installation_issue(socket: StringName) -> String:
	var manual_issue := manual_training.installation_issue(socket)
	if not manual_issue.is_empty():
		return manual_issue
	if socket == &"board" and not installed.has(&"standoff"):
		return "先把备用铜柱装到托盘上的空孔。"
	if socket in [&"cpu", &"ram_a", &"ram_b", &"ssd"] and not board_accepts_components():
		return "主板入箱后先拧紧全部主板螺丝。"
	if socket in [&"cooler", &"gpu"] and not precision_board_available():
		return "先装主板并拧紧全部主板螺丝。"
	if socket == &"cpu" and not cpu_latch_open:
		return "先抬起 AM5 插座边缘的银色压杆。"
	if socket == &"ram_b" and not installed.has(&"ram_a"):
		return "先将第一条内存插入 DIMMA2。"
	if socket == &"cooler" and (not installed.has(&"cpu") or cpu_latch_open):
		return "先安装处理器并扣上 AM5 压杆。"
	if socket == &"cooler" and (not ssd_fastened or not installed.has(&"ram_b") or (precision_enabled and not precision.controls.shield_replaced)):
		return "先装好两条内存和 M.2，保留工作台操作空间。"
	var definition_id: String = parts[socket].definition
	var issue := catalog.installation_issue(definition_id, BOARD_ID)
	if not issue.is_empty():
		return issue
	match socket:
		&"gpu": return clearance_issue("显卡长度", catalog.gpu_clearance(definition_id, radiator_installed))
		&"psu": return clearance_issue("双硬盘托条件下的电源深度", catalog.psu_clearance(definition_id))
		&"cooler": return clearance_issue("散热器高度", catalog.cooler_clearance(definition_id))
	return ""


func clearance_issue(label: String, result: Dictionary) -> String:
	if result.status == "unknown":
		return "%s资料不足，无法执行规格判定。" % label
	if result.status == "fail":
		return "%s超限 %.0f mm（%.0f / %.0f mm）。" % [label, -result.margin_mm, result.actual_mm, result.limit_mm]
	return ""


func screw_type_name(type: String) -> String:
	if type == BoardScrew.DEFINITION_ID:
		return "主板螺丝 #6-32"
	var record := catalog.definition(type)
	var sku: Variant = record.get("sku")
	return str(sku) if sku else str(record.get("model", type))


func pick_screw_from_pile(definition_id: String) -> void:
	for screw in screw_instances:
		if screw.definition_id == definition_id and screw.state == BoardScrew.State.TRAY:
			interact_with_screw(screw)
			return


func interact_with_screw(screw: BoardScrew) -> void:
	if powered or not hands_empty():
		return
	match screw.state:
		BoardScrew.State.TRAY:
			var stack: Array = screw_inventory.get_or_add(screw.definition_id, [])
			stack.append(screw)
			screw.store()
			if selected_screw_type.is_empty():
				selected_screw_type = screw.definition_id
			status.text = "已拾取 %s（%02d）。同种螺丝共 %d 颗。" % [screw_type_name(screw.definition_id), screw.serial, stack.size()]
		BoardScrew.State.SEATED:
			screw.tighten()
			var count := fastened_screw_count()
			status.text = "主板固定完成。抬起 AM5 压杆，继续安装 CPU。" if count == screw_targets.size() else "已拧紧主板螺丝 #%02d（%d / %d）。" % [screw.serial, count, screw_targets.size()]
	refresh_parts()


func cycle_screw_type() -> void:
	var types := screw_inventory.keys()
	if types.size() > 1:
		selected_screw_type = types[(types.find(selected_screw_type) + 1) % types.size()]
		refresh_parts()


func take_selected_screw() -> BoardScrew:
	var stack: Array = screw_inventory[selected_screw_type]
	var screw := stack.pop_back() as BoardScrew
	if stack.is_empty():
		screw_inventory.erase(selected_screw_type)
		selected_screw_type = "" if screw_inventory.is_empty() else screw_inventory.keys()[0]
	return screw


func return_inventory_screw() -> void:
	if powered or not hands_empty() or selected_screw_type.is_empty():
		return
	var screw := take_selected_screw()
	screw.reset_to_tray()
	refresh_parts()
	status.text = "%s（%02d）已放回同规格螺丝堆。" % [screw_type_name(screw.definition_id), screw.serial]


func seat_board_screw(index: int) -> void:
	if powered or not hands_empty() or selected_screw_type.is_empty() or not installed.has(&"board") or index < 0 or index >= screw_targets.size() or occupied_screw_holes.has(index):
		return
	if selected_screw_type != BoardScrew.DEFINITION_ID:
		status.text = "这个孔位需要主板螺丝 #6-32。按 F 切换物品栏中的种类。"
		return
	var screw := take_selected_screw()
	occupied_screw_holes[index] = screw
	screw.seat(screw_targets[index].position)
	refresh_parts()
	status.text = "螺丝 #%02d 已放入孔位 %d。再次对准这颗螺丝点击拧紧。" % [screw.serial, index + 1]

func fastened_screw_count() -> int:
	var count := 0
	for screw in screw_instances:
		if screw.state == BoardScrew.State.FASTENED:
			count += 1
	return count


func toggle_latch() -> void:
	if powered or not hands_empty() or fastened_screw_count() != screw_targets.size() or installed.has(&"cooler"):
		return
	cpu_latch_open = not cpu_latch_open
	latch_model.rotation.x = -1.08 if cpu_latch_open else 0.0
	status.text = "AM5 压杆已抬起。" if cpu_latch_open else "AM5 压杆已扣上。"
	refresh_parts()


func fasten_ssd() -> void:
	if not installed.has(&"ssd") or powered or not hands_empty() or ssd_fastened:
		return
	ssd_fastened = true
	if not precision_enabled:
		classic_changes[&"ssd_lock"] = true
	refresh_parts()
	status.text = "M.2 尾端已固定。"


func toggle_radiator() -> void:
	if powered or not hands_empty():
		status.text = "关机并腾出双手后操作前置冷排样件。"
		return
	if not radiator_installed and installed.has(&"gpu"):
		var issue := clearance_issue("加装前置冷排后的显卡长度", catalog.gpu_clearance(parts[&"gpu"].definition, true))
		if not issue.is_empty():
			status.text = "%s 先断开显卡供电并取出显卡。" % issue
			return
	radiator_installed = not radiator_installed
	radiator_model.visible = radiator_installed
	if radiator_installed:
		status.text = "已放入前置冷排净空样件。具体 AIO 孔位与软管空间待实测。"
	else:
		status.text = "已撤下前置冷排样件，恢复原显卡限长。"
	refresh_parts()


func remove_gpu() -> void:
	if powered or not installed.has(&"gpu") or not hands_empty():
		return
	if connected.has(&"gpu"):
		status.text = "先拔掉显卡 16 针供电。"
		return
	installed.erase(&"gpu")
	if not precision_enabled:
		classic_changes[&"gpu"] = false
	pick_part(&"gpu")
	status.text = "显卡已取出。右键放回防静电垫。"

func select_cable(id: StringName) -> void:
	if powered or held_part != &"" or connected.has(id):
		return
	var requirement: StringName = &"psu" if not CONNECTIONS[id][1].is_empty() else CONNECTIONS[id][3]
	if not installed.has(requirement):
		status.text = "先安装%s。" % parts[requirement].label
		return
	selected_cable = id
	refresh_parts()
	status.text = "手持%s线头。对准同名端口后点击。" % CONNECTIONS[id][0]


func connect_cable(id: StringName) -> bool:
	if powered or held_part != &"":
		return false
	if selected_cable != id:
		status.text = "先在已安装硬件一侧拿起%s线头。" % CONNECTIONS[id][0] if selected_cable == &"" else "端口不匹配。手持%s线头。" % CONNECTIONS[selected_cable][0]
		return false
	var wire: Array = CONNECTIONS[id]
	if not installed.has(wire[3]):
		status.text = "先安装%s。" % parts[wire[3]].label
		return false
	if not wire[1].is_empty() and not catalog.matches_power_cable(wire[1], parts[&"psu"].definition, wire[2]):
		status.text = "线材型号或插头规格不匹配。"
		return false
	connected[id] = true
	selected_cable = &""
	refresh_parts()
	status.text = "%s已接好。" % wire[0]
	return true


func disconnect_cable(id: StringName) -> bool:
	if powered or not hands_empty() or not connected.has(id):
		return false
	connected.erase(id)
	refresh_parts()
	status.text = "%s已断开。" % CONNECTIONS[id][0]
	return true


func clear_held_part() -> void:
	held_part = &""
	if held_model:
		held_model.hide()
		held_model.queue_free()
		held_model = null


func hands_empty() -> bool:
	return held_part == &"" and selected_cable == &""


func return_part() -> void:
	if hands_empty():
		return
	clear_held_part()
	selected_cable = &""
	refresh_parts()
	status.text = "已放回手中的零件或线头。"


func missing_for_post(include_manual := true) -> PackedStringArray:
	var missing := PackedStringArray()
	for id: StringName in parts:
		if not installed.has(id):
			missing.append(parts[id].label)
	if installed.has(&"board") and fastened_screw_count() < screw_targets.size():
		missing.append("主板紧固")
	if installed.has(&"ssd") and not ssd_fastened:
		missing.append("M.2 锁点")
	if cpu_latch_open:
		missing.append("扣合 AM5 压杆")
	if precision_enabled and precision:
		for id: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
			if installed.has(id) and not precision.tools.secured(id):
				missing.append("%s紧固" % parts[id].label)
		if ssd_fastened and not precision.controls.shield_replaced:
			missing.append("M.2 散热盖")
	for id: StringName in CONNECTIONS:
		if not connected.has(id):
			missing.append(CONNECTIONS[id][0])
	if include_manual:
		var manual_issue := manual_training.first_missing_before_post()
		if not manual_issue.is_empty():
			missing.append(manual_issue)
	return missing


func power_on() -> void:
	if manual_training.active and not powered and manual_training.procedures.delivery_shutdown():
		if manual_training.procedures.has_placement(54, &"psu_switch", &"switch_i"):
			status.text = manual_training.perform(54, &"power_button", &"restart_case")
		else:
			status.text = "交付复检已关机。固定侧板，接回交流线并拨到 I，再按电源键。"
		return
	if powered:
		powered = false
		power_light.material_override = make_material(Color("ae742d"))
		refresh_parts()
		status.text = "模拟整机已关机。"
		return
	var missing := missing_for_post()
	if not missing.is_empty():
		status.text = "模拟自检未通过。待完成：%s。" % "、".join(missing)
		return
	powered = true
	if not precision_enabled:
		classic_changes[&"post"] = true
	power_light.material_override = make_material(Color("45b88a"))
	refresh_parts()
	status.text = "模拟自检通过。可关机拆下显卡，验证前置冷排干涉。"


func reset_build() -> void:
	cancel_reset_hold()
	manual_training.reset()
	fixed_focus = Vector3.INF
	interact_pending = false
	clear_held_part()
	selected_cable = &""
	powered = false
	cpu_latch_open = false
	radiator_installed = false
	ssd_fastened = false
	installed.clear()
	classic_changes.clear()
	connected.clear()
	screw_inventory.clear()
	selected_screw_type = ""
	occupied_screw_holes.clear()
	for screw in screw_instances:
		screw.reset_to_tray()
	player.position = SPAWN
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	camera.rotation = Vector3(-0.73, 0, 0)
	zoom_step = 0
	change_zoom(0)
	latch_model.rotation.x = 0.0
	latch_model.position.y = 0.0
	if precision:
		precision.reset()
	if precision_desktop:
		precision_desktop.on_reset()
	radiator_model.hide()
	power_light.material_override = make_material(Color("ae742d"))
	refresh_parts()
	status.text = "按 H 定位，数字键切换视角。"
	refresh_work_order()


func refresh_screw_piles() -> void:
	var can_interact := not powered and hands_empty()
	var remaining: Dictionary[String, int] = {}
	for screw in screw_instances:
		screw.collision_layer = int(can_interact and screw.state == BoardScrew.State.SEATED)
		if screw.state == BoardScrew.State.TRAY:
			remaining[screw.definition_id] = remaining.get(screw.definition_id, 0) + 1
	for definition_id in screw_piles:
		var target := screw_piles[definition_id]
		var count: int = remaining.get(definition_id, 0)
		target.set_meta(&"remaining", count)
		target.collision_layer = int(can_interact and count > 0)


func refresh_parts() -> void:
	for id: StringName in parts:
		var source: Dictionary = source_nodes[id]
		var slot: Dictionary = slot_nodes[id]
		var is_installed := installed.has(id)
		var held_in_precision: bool = precision_enabled and precision and precision.part_id == id and precision.item != null
		var available := not is_installed and held_part != id
		source.model.visible = available and (not held_in_precision or id == &"board")
		source.target.collision_layer = int(available and not powered and hands_empty())
		slot.target.collision_layer = int(not powered and held_part == id and not is_installed)
		slot.model.visible = is_installed and not held_in_precision
		slot.outline.visible = not is_installed and (held_part == id or (id == &"standoff" and hands_empty()))
		var color := Color("40666b")
		if held_part == id:
			color = Color("69a989") if held_turn == 0 else Color("b88447")
		slot.outline.material_override.albedo_color = color
	refresh_screw_piles()
	for index in screw_targets.size():
		var hole := screw_targets[index]
		hole.visible = installed.has(&"board") and not occupied_screw_holes.has(index)
		var can_place := hole.visible and not powered and hands_empty() and not selected_screw_type.is_empty()
		hole.collision_layer = int(can_place)
		var ring := hole.get_child(1) as MeshInstance3D
		ring.material_override.albedo_color = Color("e0a754") if can_place and selected_screw_type == BoardScrew.DEFINITION_ID else Color("6b7d82")
	latch_target.visible = (installed.has(&"board") or (precision_enabled and precision and precision.tray.is_on_bench())) and not installed.has(&"cooler")
	latch_target.collision_layer = int(latch_target.visible and not powered and hands_empty() and fastened_screw_count() == screw_targets.size())
	var m2_shield: Node3D = slot_nodes[&"board"].model.get_node("PrimaryM2Shield")
	if not precision_enabled:
		m2_shield.visible = ssd_fastened
	ssd_lock.visible = installed.has(&"ssd")
	ssd_lock.collision_layer = int(ssd_lock.visible and not ssd_fastened and not powered and hands_empty())
	ssd_lock_model.rotation.y = 0.0 if ssd_fastened else PI / 2.0
	ssd_lock_model.material_override.albedo_color = Color("698579") if ssd_fastened else Color("e0a754")
	for id: StringName in CONNECTIONS:
		var wire: Array = CONNECTIONS[id]
		var ports: Dictionary = cable_ports[id]
		var requirement: StringName = &"psu" if not wire[1].is_empty() else wire[3]
		var in_hand: bool = precision_enabled and precision and precision.cable_id == id
		var classic_hand := not precision_enabled and selected_cable == id
		ports.start.visible = installed.has(requirement) and not connected.has(id) and not in_hand and not classic_hand
		ports.end.visible = installed.has(wire[3]) and (id == &"gpu" or installed.has(&"board"))
		ports.seated.visible = connected.has(id) and not in_hand
		ports.start.collision_layer = int(ports.start.visible and not powered and hands_empty())
		ports.end.collision_layer = int(ports.end.visible and not in_hand and not powered and held_part == &"" and (selected_cable != &"" or connected.has(id)))
		ports.carry.visible = classic_hand
		ports.carry.set_process(classic_hand)
		var loose_parent: Node3D = ports.carry if classic_hand else ports.start
		if ports.loose.get_parent() != loose_parent:
			ports.loose.reparent(loose_parent, false)
		var cable: Node3D = cable_meshes[id]
		cable.visible = installed.has(requirement) and not in_hand
		if classic_hand:
			ports.carry._process(0)
		elif cable.visible:
			var tip: Node3D = ports.seated if connected.has(id) else ports.loose
			CableConnector.route_lead(cable, id, ports.anchor, tip.global_transform)
	gpu_removal.visible = installed.has(&"gpu")
	gpu_removal.collision_layer = int(gpu_removal.visible and not powered and hands_empty())
	count_label.text = "零件  %02d/%02d     主板螺丝  %d/%d     接线  %d/%d" % [installed.size(), parts.size(), fastened_screw_count(), screw_targets.size(), connected.size(), CONNECTIONS.size()]
	if precision and precision.tray:
		precision.tray.tick()
	update_screw_inventory_hud()
	update_diagnostics()


func update_diagnostics() -> void:
	var fit := catalog.gpu_clearance(parts[&"gpu"].definition, radiator_installed)
	var radiator := "前置 360 冷排样件" if radiator_installed else "前置无冷排"
	var length_text := "资料不足"
	if fit.status != "unknown":
		var margin := "余 %.0f mm" % fit.margin_mm if fit.margin_mm >= 0 else "超 %.0f mm" % -fit.margin_mm
		length_text = "%.0f / %.0f mm · %s" % [fit.actual_mm, fit.limit_mm, margin]
	var missing := missing_for_post()
	diagnostics.text = "%s
RTX 4070 长度  %s
侧板线束净空  待实测

%s" % [radiator, length_text, "模拟自检通过" if powered else ("可尝试模拟开机" if missing.is_empty() else "待完成  " + "、".join(missing))]
