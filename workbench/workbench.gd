extends Node3D

const HardwareRules := preload("res://catalog/hardware_rules.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const CatalogBrowser := preload("res://catalog/catalog_browser.gd")
const NorthChassis := preload("res://workbench/north_chassis.gd")
const PrecisionKit := preload("res://assembly/precision_kit.gd")
const CableConnector := preload("res://assembly/cables/cable_connector.gd")
const CableRouter := preload("res://assembly/cables/cable_router.gd")
const PrecisionSession := preload("res://assembly/precision_session.gd")
const PrecisionDesktop := preload("res://input/desktop/precision_desktop.gd")
const PrecisionXR := preload("res://input/xr/precision_xr.gd")
const WorkOrder := preload("res://workbench/work_order.gd")
const ManualTraining := preload("res://workbench/manual/manual_training.gd")
const DimmPractice := preload("res://workbench/manual/dimm_practice.gd")
const ScrewdriverPractice := preload("res://workbench/manual/screwdriver_practice.gd")
const ChassisPractice := preload("res://workbench/manual/chassis_practice.gd")
const BackCablePractice := preload("res://workbench/manual/back_cable_practice.gd")
const CpuAlignmentPractice := preload("res://workbench/manual/cpu_alignment_practice.gd")
const PracticeRoute := preload("res://workbench/manual/practice_route.gd")
const ManualPanel := preload("res://workbench/manual/manual_panel.gd")
const ProcedureVisuals := preload("res://workbench/manual/procedure_visuals.gd")
const FrontIOStation := preload("res://workbench/manual/front_io_station.gd")
const ServiceDesk := preload("res://workbench/service/service_desk.gd")
const ServicePanel := preload("res://workbench/service/service_panel.gd")
const BenchDisplay := preload("res://workbench/bench_display.gd")
const HardwareMonitor := preload("res://workbench/hardware_monitor.gd")
const WorkshopSurface := preload("res://workbench/workshop_surface.gd")
const PCMachine := preload("res://core/pc_machine.gd")
const MachineSync := preload("res://workbench/machine_sync.gd")
const PhysicalCables3D := preload("res://workbench/physical_cables_3d.gd")
const PhysicsWorld := preload("res://workbench/physics_world.gd")
const ModeController := preload("res://workbench/mode_controller.gd")
const North7700XManifest := preload("res://platform/north_7700x/platform_manifest.gd")
const WorkbenchLayout := preload("res://platform/north_7700x/workbench_layout.gd")
const BOARD_ID := "msi.mag.b650.tomahawk.wifi"
const GPU_EDGE_START := -0.136
const GPU_EDGE_KEY := -0.119
const GPU_EDGE_END := -0.047
const GPU_POWER_X := 0.103
const DIMM_KEY_OFFSET := 0.008
const M2_KEY_OFFSET_FROM_EDGE := 0.006
const PART_LAYOUT := {
	&"standoff": ["fractal.north.mainboard_standoff", "备用铜柱", "空铜柱孔", Vector3(-0.880, 0.891, 0.255), Vector3(0.387, 0.898, 0.103), 0, Color("cc9f54")],
	&"board": [BOARD_ID, "主板", "ATX 托盘", Vector3(-0.450, 0.897, -0.080), Vector3(0.275, 0.9031, -0.038), 2, Color("21403c")],
	&"cpu": ["amd.ryzen7.7700x", "处理器", "AM5 插槽", Vector3(-0.660, 0.891, 0.075), Vector3(0.2805, 0.91478, -0.103), 1, Color("c1c5c8")],
	&"ram_a": ["kingston.fury.kf560c36bbek2-32", "内存 A", "DIMMA2", Vector3(-0.625, 0.90, 0.235), Vector3(0.3453, 0.92635, -0.0966), 2, Color("38454e")],
	&"ram_b": ["kingston.fury.kf560c36bbek2-32", "内存 B", "DIMMB2", Vector3(-0.545, 0.90, 0.235), Vector3(0.3639, 0.92635, -0.0966), 2, Color("38454e")],
	&"ssd": ["samsung.990pro.2tb.bw", "M.2 固态硬盘", "M.2_1", Vector3(-0.485, 0.883, 0.235), Vector3(0.246, 0.9102, -0.032), 1, Color("31383e")],
	# The 160 mm cooler's base seats 0.25 mm above the CPU heat spreader.
	&"cooler": ["noctua.nh-d15s", "风冷散热器", "CPU 扣具", Vector3(-0.805, 0.952, -0.100), Vector3(0.2805, 0.99853, -0.103), 1, Color("a7aeb3")],
	&"gpu": ["msi.rtx4070.gaming.x.trio.12g", "显卡", "PCI_E1", Vector3(-0.270, 0.907, 0.235), Vector3(0.336, 0.98025, -0.013), 2, Color("414b53")],
	&"psu": ["msi.mpg.a850g.pcie5", "电源", "ATX 电源仓", Vector3(-0.805, 0.919, 0.105), Vector3.ZERO, 2, Color("333d46")],
	&"fan": ["arctic.p12.pwm.pst", "机箱风扇", "后置 120 mm 风扇位", Vector3(-0.155, 0.888, -0.065), Vector3(0.153, 1.012, -0.157), 1, Color("323d45")],
}
# For modular cables the last vector parks the free plug relative to the PSU's
# installed front-face center. Fan leads start at their bench-space positions.
# Board-side positions are mating planes in baked PCB-local coordinates.
const CONNECTIONS := {
	&"board": ["主板 24 针", "msi.mpg.a850g.cable.atx", "ATX 24-pin (20+4)", &"board", Vector3(0.110, 0.0183, -0.062), Vector3(0.027, 0.082, 0.016)],
	&"cpu_1": ["CPU EPS 1", "msi.mpg.a850g.cable.eps", "EPS 8-pin (4+4)", &"cpu", Vector3(-0.0737, 0.020, -0.146), Vector3(0.055, 0.082, 0.029)],
	&"cpu_2": ["CPU EPS 2", "msi.mpg.a850g.cable.eps", "EPS 8-pin (4+4)", &"cpu", Vector3(-0.0544, 0.020, -0.146), Vector3(0.083, 0.082, 0.029)],
	&"gpu": ["显卡 16 针", "msi.mpg.a850g.cable.16pin", "PCIe 16-pin", &"gpu", Vector3.ZERO, Vector3(0.042, 0.082, -0.017)],
	&"cpu_fan": ["CPU_FAN", "", "4-pin PWM", &"cooler", Vector3(0.0501, 0.0111, -0.1328), Vector3(0.294, 1.068, -0.105)],
	&"rear_fan": ["SYS_FAN1 · 后风扇", "", "4-pin PWM", &"fan", Vector3(0.0704, 0.0111, -0.1454), Vector3(0.149, 0.976, -0.104)],
}
const BOARD_SCREWS := [
	Vector2(0.164, -0.179), Vector2(0.317, -0.179), Vector2(0.387, -0.179),
	Vector2(0.164, -0.035), Vector2(0.317, -0.035), Vector2(0.387, -0.035),
	Vector2(0.164, 0.103), Vector2(0.317, 0.103), Vector2(0.387, 0.103),
]
const POWER_POSITION := Vector3(0.563, 0.958, 0.124)
const COMFORT_CONFIG := "user://comfort.cfg"
const RESET_HOLD_SECONDS := 1.2

var catalog := HardwareRules.new()
var machine := North7700XManifest.build_machine()
var parts := {}
var powered := false
var cpu_latch_open := false
var ssd_fastened := false
var cooler_fan_removed := true
var cooler_center_fan: Node3D
var gpu_covers_removed := false
var am5_cap_installed := true
var am5_cap_models: Array[Node3D] = []
var cooler_base_guard_removed := false
var cooler_base_guard_model: Node3D
var training_ready := false
var source_nodes := {}
var slot_nodes := {}
var cable_meshes := {}
var cable_ports := {}
var cable_router: CableRouter
var physical_cables: PhysicalCables3D
var _cable_paths: Dictionary[StringName, PackedVector3Array] = {}
var installed := {}
var connected := {}
var screw_instances: Array[BoardScrew] = []
var screw_piles: Dictionary[String, Node3D] = {}
var screw_targets: Array[Node3D] = []
var occupied_screw_holes: Dictionary[int, BoardScrew] = {}
var fixed_camera: Camera3D
var look_multiplier := 0.65
var shadow_quality := 1
var key_light: DirectionalLight3D
var settings_panel: Control
var settings_button: Button
var first_setting: HSlider
var view_buttons: Array[Button] = []
var contact_details: Array[GeometryInstance3D] = []
var power_light: MeshInstance3D
var feedback := preload("res://workbench/mechanical_feedback.gd").new()
var gpu_rotors: Array[Node3D] = []
# Each installed fan draws power from its own header.
var cooling_rotors: Dictionary[StringName, Node3D] = {}
var latch_model: MeshInstance3D
var latch_target: Node3D
var ssd_lock: Node3D
var ssd_lock_model: MeshInstance3D
var status: Label
var count_label: Label
var prompt: Label
var precision_bag_panel: PanelContainer
var precision_bag_label: Label
var precision_bag_actions: HBoxContainer
var catalog_browser: CatalogBrowser
var catalog_mouse_mode: Input.MouseMode
var precision: Node3D
var precision_desktop: Node3D
var precision_xr: Node3D
var hud_canvas: CanvasLayer
var guide_display := BenchDisplay.new()
var assessment := preload("res://workbench/assessment/assessment_session.gd").new(self)
var assessment_panel := preload("res://workbench/assessment/assessment_panel.gd").new()
var delivery_panels := preload("res://workbench/assessment/delivery_panels.gd").new()
var assessment_launcher: Button
var manual_training := ManualTraining.new(self)
var manual_panel := ManualPanel.new()
var dimm_practice := DimmPractice.new(self)
var screwdriver_practice := ScrewdriverPractice.new(self)
var chassis_practice := ChassisPractice.new(self)
var back_cable_practice := BackCablePractice.new(self)
var cpu_alignment_practice := CpuAlignmentPractice.new(self)
var practice_route := PracticeRoute.new(self)
var manual_visuals := ProcedureVisuals.new()
var front_io := FrontIOStation.new()
var service_desk := ServiceDesk.new()
var service_panel := ServicePanel.new()
var service_launcher: Button
var service_mouse_mode: Input.MouseMode
var service_xr_station: FrontIOStation
var service_wiring_xr: bool:
	get: return service_xr_station != null
var chassis_node: Node3D
var chassis_interior: Node3D
var chassis_base_transform := Transform3D.IDENTITY
var chassis_posture: int = PCMachine.ChassisPosture.FLAT_BOARD
var posture_buttons: Array[Button] = []
var posture_badge: Label
var tidy_button: Button
var physics_world: PhysicsWorld
var mode_controller: ModeController = ModeController.new(self)
var mode_badge: Label
var work_order: Dictionary = {}
var guide_elapsed := 0.0
var reset_hold_elapsed := -1.0


func is_assessment_active() -> bool:
	return assessment.active


func _ready() -> void:
	get_window().min_size = Vector2i(720, 405)
	RenderingServer.set_default_clear_color(Color("202a32"))
	load_comfort_settings()
	build_lighting()
	build_camera()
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
	add_child(feedback)
	build_workbench()
	add_child(delivery_panels)
	delivery_panels.setup(self)
	add_child(manual_panel)
	manual_panel.setup(manual_training)
	manual_panel.visibility_changed_for_game.connect(_on_manual_opened)
	manual_panel.live_step_requested.connect(observe_manual_step)
	manual_panel.dimm_practice_requested.connect(_toggle_desktop_practice.bind(dimm_practice, "内存"))
	manual_panel.screwdriver_practice_requested.connect(_toggle_desktop_practice.bind(screwdriver_practice, "电批"))
	manual_panel.chassis_practice_requested.connect(_toggle_desktop_practice.bind(chassis_practice, "机箱"))
	manual_panel.back_cable_practice_requested.connect(_toggle_desktop_practice.bind(back_cable_practice, "背线"))
	manual_panel.back_cable_check_requested.connect(_try_back_cable_panel)
	manual_panel.cpu_alignment_practice_requested.connect(_toggle_desktop_practice.bind(cpu_alignment_practice, "对位"))
	manual_panel.route_view_requested.connect(_toggle_practice_route_view)
	manual_panel.route_continue_requested.connect(_continue_practice_route)
	manual_panel.route_exit_requested.connect(_exit_practice_route)
	var exercises := desktop_practices()
	for index in exercises.size():
		exercises[index].connect(&"passed", practice_route.note_passed.bind(index))
	settings_panel.visibility_changed.connect(_sync_manual_launcher)
	catalog_browser.visibility_changed.connect(_sync_manual_launcher)
	add_child(manual_visuals)
	manual_visuals.setup(self, manual_training)
	add_child(front_io)
	front_io.setup(self, _front_io_task, manual_training.installed_front_io_harnesses)
	front_io.feedback_presented.connect(func(text: String) -> void: status.text = text)
	physical_cables = PhysicalCables3D.new()
	add_child(physical_cables)
	physical_cables.setup(self)
	physical_cables.modular_route_changed.connect(back_cable_practice.note_route_changed)
	add_child(service_panel)
	service_panel.setup(self)
	service_panel.closed.connect(_service_panel_closed)
	add_child(assessment_panel)
	assessment_panel.setup(self)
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
	assessment_launcher = Button.new()
	assessment_launcher.name = "AssessmentLauncher"
	assessment_launcher.text = "独立考核 F7"
	BenchDisplay.style_button(assessment_launcher)
	hud_canvas.add_child(assessment_launcher)
	assessment_launcher.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	assessment_launcher.offset_left = -447
	assessment_launcher.offset_right = -324
	assessment_launcher.offset_top = -170
	assessment_launcher.offset_bottom = -132
	assessment_launcher.focus_mode = Control.FOCUS_NONE
	assessment_launcher.pressed.connect(open_assessment)
	assessment_launcher.theme = (manual_panel.get_node("ManualLauncher") as Button).theme
	precision = PrecisionSession.new()
	add_child(precision)
	precision.setup(self)
	precision.dimm.key_rejected.connect(dimm_practice.note_key_rejection)
	precision.cpu_seated_on_release.connect(cpu_alignment_practice.note_seated_on_release)
	precision.tools.drive_limit_reached.connect(screwdriver_practice.note_drive_limit)
	cable_router = CableRouter.new(get_world_3d(), precision.collision)
	precision_desktop = PrecisionDesktop.new()
	add_child(precision_desktop)
	physics_world = PhysicsWorld.new()
	add_child(physics_world)
	physics_world.setup(self)
	physics_world.manual_chassis_pickup.connect(chassis_practice.note_manual_pickup)
	physics_world.manual_chassis_release.connect(chassis_practice.note_manual_release)
	physics_world.chassis_quick_flip_requested.connect(chassis_practice.cancel)
	training_ready = true
	reset_build()
	var engine_args := OS.get_cmdline_args()
	var xr_flag := engine_args.find("--xr-mode")
	var request_vr := OS.get_cmdline_user_args().has("--vr") or (xr_flag >= 0 and xr_flag + 1 < engine_args.size() and engine_args[xr_flag + 1] == "on")
	start_assembly_input(request_vr)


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


func build_camera() -> void:
	fixed_camera = Camera3D.new()
	fixed_camera.name = "WorkbenchCamera"
	add_child(fixed_camera)
	fixed_camera.make_current()


func build_workbench() -> void:
	add_box(self, Vector3(0, -0.08, 0), Vector3(5, 0.16, 5), Color("293138"))
	for x in [-2.5, 2.5]:
		add_box(self, Vector3(x, 1.25, 0), Vector3(0.1, 2.5, 5.1), Color("414950"))
	for z in [-2.5, 2.5]:
		add_box(self, Vector3(0, 1.25, z), Vector3(5, 2.5, 0.1), Color("37434a"))
	add_box(self, Vector3(-0.13, 0.825, 0), Vector3(1.86, 0.09, 0.77), Color("9f7959"))
	for x in [-0.94, 0.67]:
		for z in [-0.31, 0.31]:
			add_box(self, Vector3(x, 0.40, z), Vector3(0.065, 0.80, 0.065), Color("253039"))
	add_box(self, Vector3(-0.49, 0.873, 0.01), Vector3(0.956, 0.006, 0.66), Color("233840"))
	WorkshopSurface.dress(self)
	WorkbenchLayout.build_zone_dividers(self)
	build_case()
	chassis_interior = Node3D.new()
	chassis_interior.name = "ChassisInterior"
	add_child(chassis_interior)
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
		if id == &"board":
			tray_position.y = 0.87615 # The AM5 backplate rests on the mat at y = .876.
		elif id == &"psu":
			tray_position.y = 0.876 + tray_size.y * 0.5 # Feet rest on the component mat.
		var source := add_anchor(tray_position)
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
		var slot := add_case_anchor(slot_at)
		var outline := add_box(slot, Vector3.DOWN * 0.003, Vector3(pad_size.x, 0.003, pad_size.z), Color("40666b"))
		var corner_z := pad_size.z * 0.32 if id == &"cpu" else -pad_size.z * 0.32
		add_box(outline, Vector3(-pad_size.x * 0.39, 0.002, corner_z), Vector3(0.009, 0.003, 0.007), Color("f5bd69"))
		source_nodes[id] = {"target": source, "model": source_model}
		var slot_model := make_part_model(slot, part.mount - slot_at, id)
		if id == &"psu":
			slot_model.rotation.x = PI * 0.5
		elif id in [&"ram_a", &"ram_b"]:
			slot_model.rotation.y = PI # Match the module notch to the polarizing key.
		elif id == &"cooler":
			slot_model.rotation.y = PI * 0.5 # Point the central fan toward the rear exhaust.
		slot_nodes[id] = {"target": slot, "outline": outline, "model": slot_model}
	prepare_fan_rotors()
	_build_physical_guards()
	build_board_fasteners()
	var board: Node3D = slot_nodes[&"board"].model
	latch_model = board.get_node("AM5Lever")
	latch_target = add_case_anchor(latch_model.global_position)
	latch_model.reparent(latch_target, true)
	source_nodes[&"board"].model.get_node("AM5Lever").hide()
	ssd_lock_model = board.get_node("M2RotaryLatch")
	ssd_lock = add_case_anchor(ssd_lock_model.global_position)
	ssd_lock_model.reparent(ssd_lock, true)
	source_nodes[&"board"].model.get_node("M2RotaryLatch").hide()
	build_connections()
	var power := add_case_anchor(POWER_POSITION)
	var bezel := board_disc(power, Vector3(0.001, 0, 0), 0.009, 0.004, Color("302b28"))
	bezel.rotation.z = PI / 2.0
	power_light = board_disc(power, Vector3(0.003, 0, 0), 0.0057, 0.002, Color("ae742d"))
	power_light.rotation.z = PI / 2.0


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
		var hole := add_case_anchor(Vector3(point.x, board_surface, point.y))
		var rim := MeshInstance3D.new()
		rim.mesh = ring
		rim.material_override = make_material(Color("6b7d82"))
		rim.position.y = 0.00085
		hole.add_child(rim)
		screw_targets.append(hole)
	build_screw_pile(BoardScrew.DEFINITION_ID, screw_targets.size(), WorkbenchLayout.STAGING_ANCHORS[&"board_screws"])


func build_screw_pile(definition_id: String, count: int, center: Vector3) -> void:
	var thread: Dictionary = catalog.definition(definition_id).thread
	var target := add_anchor(center + Vector3.UP * 0.007)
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
	var bracket: Vector3 = gpu.mount + Vector3.LEFT * gpu.size.x * 0.5
	var origin := Vector3(0.34, 0.88, 0)
	var psu_size: Vector3 = parts[&"psu"].size
	parts[&"psu"].mount = origin + NorthChassis.psu_center(definition, psu_size)
	chassis_node = NorthChassis.build(definition, origin, BOARD_SCREWS, parts[&"board"].mount, parts[&"fan"].mount, bracket, psu_size)
	add_child(chassis_node)
	chassis_base_transform = chassis_node.transform


func chassis_posture_delta(posture: int = -1) -> Transform3D:
	var p: int = chassis_posture if posture < 0 else posture
	var definition := catalog.definition(HardwareRules.CASE_ID)
	return WorkbenchLayout.chassis_posture_delta(p, definition.dimensions_mm)


func set_chassis_posture(target_posture: int) -> Dictionary:
	MachineSync.sync_to_machine(self)
	if powered and target_posture != chassis_posture:
		MachineSync.guard_live_power(self, "翻转机箱")
		_sync_posture_buttons()
		return {"ok": false, "tripped": true, "reason": status.text}
	var res := machine.set_chassis_posture(target_posture)
	if not res.ok:
		if is_instance_valid(status):
			status.text = res.reason
		_sync_posture_buttons()
		return res
	chassis_posture = target_posture
	var slot_world_tfs := {}
	var slipped: Array[StringName] = []
	for part_id: StringName in res.get("slipped_parts", []):
		var pid: StringName = &"cooler" if part_id == &"cooler_tower" else part_id
		if slot_nodes.has(pid) and is_instance_valid(slot_nodes[pid].model):
			slot_world_tfs[pid] = slot_nodes[pid].model.global_transform
		slipped.append(pid)
	if is_instance_valid(physics_world):
		physics_world.request_chassis_posture(target_posture)
	else:
		var delta := chassis_posture_delta(target_posture)
		if is_instance_valid(chassis_node):
			chassis_node.transform = delta * chassis_base_transform
		if is_instance_valid(chassis_interior):
			chassis_interior.transform = delta
		if is_instance_valid(delivery_panels):
			delivery_panels.transform = delta
	var pulled_ext: Array = res.get("disconnected_external", [])
	_apply_slip_effects(slipped, res.get("detached_connections", {}), pulled_ext)
	if not slipped.is_empty():
		var names := PackedStringArray()
		for part_id in slipped:
			if parts.has(part_id):
				names.append(str(parts[part_id].label))
			else:
				names.append(str(part_id))
		if is_instance_valid(physics_world):
			physics_world.drop_slipped_parts(slipped, slot_world_tfs)
		refresh_parts()
		if is_instance_valid(status):
			status.text = "翻转机箱时未锁紧部件滑落掉出：%s" % "、".join(names)
	else:
		if is_instance_valid(physical_cables):
			physical_cables.refresh()
		var labels := ["主板面平放", "背线面平放", "竖立交付姿态"]
		if is_instance_valid(status):
			status.text = "机箱已切换至：%s" % labels[clampi(target_posture, 0, labels.size() - 1)]
	_sync_posture_buttons()
	return res


## Live Jolt determines which visible bodies fell; the core determines what disconnects.
func apply_physical_slip(slipped: Array[StringName]) -> void:
	MachineSync.sync_to_machine(self)
	var core_ids: Array[StringName] = []
	for pid in slipped:
		core_ids.append(&"cooler_tower" if pid == &"cooler" else pid)
		if pid == &"cooler" and machine.is_part_mounted(&"cooler_fan"):
			core_ids.append(&"cooler_fan")
	_apply_slip_effects(slipped, machine.detach_slipped_parts(core_ids), [])


func _apply_slip_effects(slipped: Array[StringName], detached: Dictionary, external: Array) -> void:
	for pid in slipped:
		installed.erase(pid)
	MachineSync.apply_cable_detach(self, detached, external)


func _sync_posture_buttons() -> void:
	for i in posture_buttons.size():
		if is_instance_valid(posture_buttons[i]):
			posture_buttons[i].set_pressed_no_signal(i == chassis_posture)
	if is_instance_valid(posture_badge):
		var names := ["主板面", "背线面", "竖立"]
		posture_badge.text = "机箱 · %s (Ctrl+左键/C手搬)" % names[clampi(chassis_posture, 0, names.size() - 1)]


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
			var main_exit := PrecisionKit.psu_socket(psu, PrecisionKit.PSU_PORTS[id]) + Vector3.RIGHT * 0.016
			anchor = main_exit
			if id == &"board":
				# Merge both modular motherboard branches just outside the connector face.
				anchor += Vector3(0.017, 0, 0.008)
			start += psu.global_position + Vector3.RIGHT * float(parts[&"psu"].size.x) * 0.5
			start.y += 0.045
			if id in [&"cpu_1", &"cpu_2"]:
				start.z -= 0.014
			var lead := Node3D.new()
			add_child(lead)
			var housing_names: Array = [PrecisionKit.PSU_PORTS[id]]
			if id == &"board":
				housing_names.append("MB 10-pin housing")
			for housing: String in housing_names:
				var socket := PrecisionKit.psu_socket(psu, housing)
				var exit := socket + Vector3.RIGHT * 0.016
				add_cable_segment(lead, socket, exit, 0.004)
				if id == &"board":
					add_cable_segment(lead, exit, anchor, 0.004)
			lead.name = "ModularLead_" + str(id)
			lead.set_meta(&"cable_wire", true)
			lead.reparent(psu, true)
		elif id == &"rear_fan":
			var fan: Node3D = slot_nodes[&"fan"].model
			# Keep the four molded leads attached to the fan. Their old fixed head
			# is replaced by the movable device end, including during extraction.
			for old in fan.find_children("4-pin PWM connector*", "MeshInstance3D", true, false):
				old.free()
			var ends := PackedVector3Array()
			var molded := fan.find_children("PWM fan lead*", "MeshInstance3D", true, false)
			var center := Vector3.ZERO
			for wire_tip: MeshInstance3D in molded:
				wire_tip.set_meta(&"cable_wire", true)
				var end := _fan_lead_end(wire_tip)
				ends.append(end)
				center += end
			anchor = center / ends.size() + Vector3.BACK * 0.005
			_add_fan_outlet(fan, ends, anchor, 0.00085)
			# Park the plug beside the cooler bracket so it can be lifted straight up.
			start += Vector3(0.008, 0.005, 0.075)
		else:
			var cooler: Node3D = slot_nodes[&"cooler"].model
			var ear_owner: Node3D = cooler_center_fan if is_instance_valid(cooler_center_fan) else cooler
			var ear := ear_owner.find_child("NF-A15 extended 150 mm mounting ear_003", true, false) as MeshInstance3D
			var bounds := (cooler.global_transform.affine_inverse() * ear.global_transform) * ear.get_aabb()
			var outlet := bounds.get_center()
			outlet.x = bounds.end.x
			anchor = cooler.to_global(outlet + Vector3.RIGHT * 0.012)
			_add_fan_outlet(ear_owner, PackedVector3Array([cooler.to_global(outlet)]), anchor, 0.0023)
			start = cooler.to_global(Vector3(0.035, 0.071, 0.091))
		var start_port := add_case_anchor(start)
		var end_port := add_case_anchor(at)
		start_port.basis = CableConnector.orientation(id)
		end_port.basis = start_port.basis
		var loose := CableConnector.make(id)
		var seated := CableConnector.make(id)
		start_port.add_child(loose)
		end_port.add_child(seated)
		var cable := CableConnector.new_lead(chassis_interior, id)
		cable_meshes[id] = cable
		cable_ports[id] = {"start": start_port, "end": end_port, "anchor": anchor, "loose": loose, "seated": seated}


func _fan_lead_end(wire: MeshInstance3D) -> Vector3:
	# The baked wires face local -Z at the free end.
	var cap := wire.get_aabb().position.z + 0.0006
	var ends := AABB()
	var first := true
	for point: Vector3 in wire.mesh.get_faces():
		if point.z <= cap:
			ends = AABB(point, Vector3.ZERO) if first else ends.expand(point)
			first = false
	return wire.to_global(ends.get_center())


func _add_fan_outlet(fan: Node3D, ends: PackedVector3Array, anchor: Vector3, diameter: float) -> void:
	var outlet := Node3D.new()
	outlet.name = "PWMOutlet"
	outlet.set_meta(&"cable_wire", true)
	add_child(outlet)
	for end: Vector3 in ends:
		add_cable_segment(outlet, end, anchor, diameter)
	outlet.reparent(fan, true)


func make_part_model(parent: Node3D, at: Vector3, id: StringName) -> Node3D:
	var part: Dictionary = parts[id]
	var s: Vector3 = part.size
	if id == &"board":
		var board := preload("res://assets/precision/b650_tomahawk.scn").instantiate() as Node3D
		parent.add_child(board)
		board.position = at
		build_debug_leds(board)
		for connector: StringName in CONNECTIONS:
			if connector == &"gpu":
				continue
			var socket := Marker3D.new()
			socket.name = "CableSocket_" + str(connector)
			board.add_child(socket)
			socket.transform = Transform3D(CableConnector.orientation(connector), CONNECTIONS[connector][4])
		return board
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

func build_debug_leds(board: Node3D) -> void:
	var bank := Node3D.new()
	bank.name = "EZDebugLED"
	board.add_child(bank)
	bank.position = Vector3(0.113, 0.0038, -0.134)
	var colors := {&"CPU": Color("ff483e"), &"DRAM": Color("ffbf31"), &"VGA": Color("ecf4ff"), &"BOOT": Color("48e789")}
	var row := 0
	for stage: StringName in colors:
		var at := Vector3(0, 0, row * 0.0050)
		add_box(bank, at, Vector3(0.0053, 0.0012, 0.0038), Color("3b3e3c"))
		var lens := add_box(bank, at + Vector3.UP * 0.0010, Vector3(0.0036, 0.0014, 0.0026), Color("757470"))
		lens.name = stage
		var material: StandardMaterial3D = lens.material_override
		material.emission = colors[stage]
		material.emission_energy_multiplier = 3.0
		board_print(bank, String(stage), at + Vector3(-0.008, 0.0006, 0), 0.000080)
		row += 1
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.omni_range = 0.055
	glow.light_energy = 0.42
	glow.shadow_enabled = false
	glow.visible = false
	bank.add_child(glow)


func update_debug_leds() -> void:
	var fault := post_fault()
	var bank: Node3D = slot_nodes[&"board"].model.get_node("EZDebugLED")
	var glow := bank.get_node_or_null("Glow") as OmniLight3D
	if glow != null:
		glow.visible = false
	for stage: StringName in [&"CPU", &"DRAM", &"VGA", &"BOOT"]:
		var lens := bank.get_node(NodePath(stage)) as MeshInstance3D
		var material: StandardMaterial3D = lens.material_override
		var lit := stage == fault
		material.emission_enabled = lit
		if lit and glow != null:
			glow.position = lens.position + Vector3.UP * 0.004
			glow.light_color = material.emission
			glow.visible = true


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
	var chipset := _board_carry_group(board, "ChipsetHeatsink")
	board_heatsink(chipset, Vector3(0.073, 0.009, 0.077), Vector2(0.069, 0.063), 0.010, "TOMAHAWK", 0.00014)
	var shield := Node3D.new()
	shield.name = "PrimaryM2Shield"
	board.add_child(shield)
	var drive: Vector3 = parts[&"ssd"].mount - parts[&"board"].mount
	board_heatsink(shield, Vector3(drive.x, drive.y + 0.0056, drive.z), Vector2(0.090, 0.026), 0.0046, "01", 0.00014)
	var secondary_shield := _board_carry_group(board, "SecondaryM2Shield")
	board_heatsink(secondary_shield, Vector3(0.045, 0.008, 0.136), Vector2(0.078, 0.022), 0.008, "02", 0.00013)


func _board_carry_group(parent: Node3D, group_name: String) -> Node3D:
	var piece := Node3D.new()
	piece.name = group_name
	piece.add_to_group("BoardCarryStructure")
	parent.add_child(piece)
	return piece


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
	var silk := Color("babbb1")
	var chip_positions := PackedVector3Array([Vector3(0.014, 0.0045, 0.095), Vector3(-0.094, 0.0045, 0.127), Vector3(0.021, 0.0045, 0.113)])
	for chip_index in chip_positions.size():
		var location := chip_positions[chip_index]
		add_box(board, location, Vector3(0.009, 0.0020, 0.008), Color("12171d"))
		board_disc(board, location + Vector3(-0.0031, 0.00104, -0.0027), 0.00045, 0.00010, Color("53585b"))
		# An L-shaped silkscreen corner identifies pin 1 beside the package.
		add_box(board, location + Vector3(-0.0053, -0.0009, -0.0039), Vector3(0.00032, 0.00012, 0.0034), silk)
		add_box(board, location + Vector3(-0.0044, -0.0009, -0.00545), Vector3(0.0018, 0.00012, 0.00032), silk)
		board_print(board, "U%d" % (14 + chip_index), location + Vector3(0.0074, -0.0008, 0), 0.000050)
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
			var resistor := index % 4 == 3
			var body_color := Color("353b40") if resistor else Color("927755")
			var body_height := 0.00046 if resistor else 0.00085
			add_box(board, Vector3(p.x, 0.00357 + body_height * 0.5, p.y), Vector3(0.0015, body_height, 0.0009), body_color)
			for side in [-1.0, 1.0]:
				var foot := add_box(board, Vector3(p.x + side * 0.00079, 0.00369, p.y), Vector3(0.00050, 0.00034, 0.00105), solder)
				foot.material_override.metallic = 0.48


func build_board_headers(board: Node3D, origin: Vector3) -> void:
	for id in [&"board", &"cpu_1", &"cpu_2", &"cpu_fan", &"rear_fan"]:
		var anchor: Vector3 = CONNECTIONS[id][4] - origin
		# Keep the housing, pin base and solder feet on the PCB. The node origin
		# is the actual mating plane, shared with the interaction and route.
		anchor.x = clampf(anchor.x, -0.1115, 0.115)
		anchor.z = clampf(anchor.z, -0.146, 0.146)
		if id == &"cpu_1" or id == &"cpu_2":
			# Clear the rear fan ring at EPS1 and the edge of the CPU tower at EPS2.
			anchor += Vector3(0.018, 0, -0.003)
		elif id == &"rear_fan":
			anchor.z += 0.020 # Clear the tower's left edge.
		var socket := CableConnector.make_socket(id)
		board.add_child(socket)
		socket.add_to_group("BoardCarryStructure")
		anchor.y = float(parts[&"board"].size.y) * 0.5 + (0.00795 if CableConnector.is_fan(id) else 0.01555)
		socket.transform = Transform3D(CableConnector.orientation(id), anchor)
	var sata := Color("252d34")
	for z in [0.070, 0.097]:
		var stack := _board_carry_group(board, "SATAStack")
		for y in [0.008, 0.015]:
			add_box(stack, Vector3(0.118, y, z), Vector3(0.009, 0.0065, 0.013), sata)
			add_box(stack, Vector3(0.1226, y, z), Vector3(0.00045, 0.0038, 0.010), Color("101519"))
			add_box(stack, Vector3(0.1229, y, z), Vector3(0.0004, 0.00065, 0.007), Color("68727b"))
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
	var housing := _board_carry_group(board, "RearIOHousing")
	var shield := add_box(housing, Vector3(-0.121, 0.021, -0.082), Vector3(0.0035, 0.034, 0.126), Color("2e363f"))
	shield.material_override.metallic = 0.40
	var rear := Node3D.new()
	housing.add_child(rear)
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
	# The PCB and its keyed fingers share z=0. The stack and backplate are
	# offset towards the fan side, with short spacers behind the laminate.
	var stack_offset := 0.012
	for piece: Node3D in cooler.get_children():
		if piece.name == &"CircuitBoard":
			continue
		if piece.name == &"StandOffs":
			var shorten := Basis.from_scale(Vector3(1, 1, 0.2053))
			piece.transform = Transform3D(shorten, Vector3.BACK * 0.00183) * piece.transform
		else:
			piece.position.z += stack_offset
	# The cold plate bridges the GPU package and the fins above it.
	add_box(model, Vector3(-0.061, 0.002, 0.0073), Vector3(0.047, 0.045, 0.013), Color("9e8770"))
	for x: float in [-0.103, 0.001, 0.105]:
		build_gpu_rotor(model, Vector3(x, 0.006, 0.020 + stack_offset))
	var bottom := -size.y * 0.5
	build_gpu_edge(model, bottom)
	var bracket := Node3D.new()
	bracket.name = "RearBracket"
	model.add_child(bracket)
	# The double-slot plate extends from the PCB towards the fan side.
	bracket.position.z = NorthChassis.GPU_BRACKET_CENTER_Z
	build_gpu_bracket(bracket, -size.x * 0.5, bottom)
	build_gpu_power_socket(model, size.y * 0.5)


func prepare_fan_rotors() -> void:
	for node in slot_nodes[&"gpu"].model.find_children("GpuRotor*", "Node3D", true, false):
		gpu_rotors.append(node)
		feedback.add_fan(node.name, node, Vector3.BACK, gpu_rotors.size() == 1)
	for entry: Array in [[&"fan_front_top", ^"FractalNorthChassis/FrontTopRotor"], [&"fan_front_bottom", ^"FractalNorthChassis/FrontBottomRotor"]]:
		var rotor := get_node(entry[1]) as Node3D
		cooling_rotors[entry[0]] = rotor
		feedback.add_fan(entry[0], rotor, Vector3.RIGHT)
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
		var header := &"cpu_fan" if id == &"cooler" else &"rear_fan"
		cooling_rotors[header] = rotor
		if id == &"cooler":
			_group_cooler_center_fan(model, rotor)
		feedback.add_fan(header, rotor, Vector3.UP)


const COOLER_FAN_MESH_PATTERNS := [
	"Fan swept blade*",
	"Fan hub*",
	"Fan circular housing*",
	"Through-hole fan mounting boss*",
	"Corner fan web*",
	"Motor suspension arm*",
	"NF-A15 extended 150 mm mounting ear*",
	"Chromed fan mounting clip*",
]


func _group_cooler_center_fan(cooler_model: Node3D, rotor: Node3D) -> void:
	cooler_center_fan = Node3D.new()
	cooler_center_fan.name = "CoolerCenterFan"
	add_child(cooler_center_fan)
	cooler_center_fan.global_transform = cooler_model.global_transform
	rotor.reparent(cooler_center_fan, true)
	for pattern in COOLER_FAN_MESH_PATTERNS:
		if pattern in ["Fan swept blade*", "Fan hub*"]:
			continue
		for node in cooler_model.find_children(pattern, "MeshInstance3D", true, false):
			node.reparent(cooler_center_fan, true)
	# Strip the NF-A15 fan meshes from the bench source NH-D15S so the tower starts bare,
	# matching the real Noctua box-out-of-box state alongside the independent NF-A15 fan.
	var source_cooler: Node3D = source_nodes[&"cooler"].model
	for pattern in COOLER_FAN_MESH_PATTERNS:
		for node in source_cooler.find_children(pattern, "MeshInstance3D", true, false):
			node.free()


func _build_physical_guards() -> void:
	am5_cap_models.clear()
	for board_root: Node3D in [source_nodes[&"board"].model, slot_nodes[&"board"].model]:
		var cap := Node3D.new()
		cap.name = "AM5SocketCap"
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.10, 0.12, 0.14, 0.86)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.35
		var plate := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.043, 0.0024, 0.043)
		plate.mesh = bm
		plate.material_override = mat
		plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.add_child(plate)
		var clip_tab := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.016, 0.0032, 0.006)
		clip_tab.mesh = tm
		clip_tab.material_override = mat
		clip_tab.position = Vector3(0.0, 0.0012, 0.022)
		clip_tab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.add_child(clip_tab)
		board_root.add_child(cap)
		cap.position = Vector3(0.0055, 0.0112, -0.065)
		am5_cap_models.append(cap)

	# Translucent amber peel-off protective guard on the NH-D15S nickel cold plate.
	var source_cooler: Node3D = source_nodes[&"cooler"].model
	var guard := Node3D.new()
	guard.name = "CoolerBaseGuard"
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.95, 0.72, 0.18, 0.72)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.roughness = 0.25
	var film := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.044, 0.0014, 0.042)
	film.mesh = fm
	film.material_override = gmat
	film.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	guard.add_child(film)
	var pull_tab := MeshInstance3D.new()
	var ptm := BoxMesh.new()
	ptm.size = Vector3(0.014, 0.0014, 0.018)
	pull_tab.mesh = ptm
	pull_tab.material_override = gmat
	pull_tab.position = Vector3(0.0, 0.0, 0.028)
	pull_tab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	guard.add_child(pull_tab)
	source_cooler.add_child(guard)
	guard.position = Vector3(0.0, -0.0785, 0.0)
	cooler_base_guard_model = guard


func set_gpu_covers_removed(removed: bool) -> bool:
	if MachineSync.guard_live_power(self, "拆装显卡槽挡板"):
		return false
	if not removed and installed.has(&"gpu"):
		status.text = "显卡已安装，无法装回 PCIe 槽位挡板。"
		return false
	gpu_covers_removed = removed
	refresh_parts()
	status.text = "已拆下双槽显卡位 PCIe 挡板，露出显卡接口开口。" if removed else "已装回双槽 PCIe 挡板。"
	return true


func peel_cooler_base_guard() -> bool:
	if MachineSync.guard_live_power(self, "撕除散热器底座保护膜"):
		return false
	if cooler_base_guard_removed:
		return true
	cooler_base_guard_removed = true
	refresh_parts()
	status.text = "已撕除 NH-D15S 铜底保护膜，可贴合 CPU 顶盖安装。"
	return true


func cooler_fan_park_pose() -> Transform3D:
	# Face down, the mounting clips project 17.7 mm from the model origin.
	var anchor: Vector3 = WorkbenchLayout.STAGING_ANCHORS[&"cooler_fan"]
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(anchor.x, 0.876 + 0.0177, anchor.z))


func cooler_fan_change_issue(removed: bool) -> String:
	if powered:
		return "先关机，再操作散热器中间风扇。"
	if not installed.has(&"cooler"):
		return "请先安装 NH-D15S 散热裸塔体并拧紧弹簧螺丝，再扣装 NF-A15 中置风扇。"
	if removed and connected.has(&"cpu_fan"):
		return "先拔下 CPU_FAN 线头，再取下散热器中间风扇。"
	return ""


func set_cooler_fan_removed(removed: bool) -> bool:
	var issue := cooler_fan_change_issue(removed)
	if not issue.is_empty():
		status.text = issue
		return false
	if cooler_fan_removed == removed:
		return true
	cooler_fan_removed = removed
	refresh_parts()
	status.text = "已取下散热器中间风扇，可伸入电动螺丝刀拧紧双塔中央两颗弹簧螺丝。" if removed else "散热器中间风扇已扣回双塔中央。"
	return true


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
	add_extruded_outline(model, edge, 0.0017, Color("273633")).name = "PCIeKeyedEdge"
	for side in [-1.0, 1.0]:
		var z: float = side * 0.00094
		var y := bottom + 0.003
		var pad := Vector3(0.00065, 0.0051, 0.00016)
		add_contacts(model, Vector3(GPU_EDGE_START + 0.0011, y, z), Vector3(GPU_EDGE_KEY - 0.0022, y, z), pad, 12)
		add_contacts(model, Vector3(GPU_EDGE_KEY + 0.0022, y, z), Vector3(GPU_EDGE_END - 0.0011, y, z), pad, 48)


func build_gpu_bracket(model: Node3D, rear: float, bottom: float) -> void:
	var steel := Color("9ca8ac")
	for z in [-0.017, 0.017]:
		add_box(model, Vector3(rear + 0.002, -0.006, z), Vector3(0.004, 0.117, 0.004), steel)
	add_box(model, Vector3(rear + 0.005, bottom + 0.008, 0), Vector3(0.010, 0.004, 0.038), steel)
	add_box(model, Vector3(rear + 0.005, 0.051, 0), Vector3(0.010, 0.004, 0.038), steel)
	# A folded slotted tab reaches out over the case's threaded ledge.
	var screw_x := rear + NorthChassis.GPU_SCREW_OFFSET.x
	for side: float in [-1.0, 1.0]:
		add_box(model, Vector3(screw_x, 0.051, side * 0.00325), Vector3(0.010, 0.004, 0.0025), steel)
	for index in 4:
		var y := -0.044 + index * 0.025
		add_box(model, Vector3(rear + 0.004, y - 0.009, 0), Vector3(0.005, 0.006, 0.038), steel)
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
	var primary := _board_carry_group(board, "PCIe1Slot")
	for side in [-1.0, 1.0]:
		add_box(primary, Vector3((start + end) * 0.5, 0.0085, offset.z + side * 0.003), Vector3(end - start, 0.008, 0.003), Color("9cabb0"))
	add_box(primary, Vector3(offset.x + GPU_EDGE_KEY, 0.0085, offset.z), Vector3(0.0023, 0.008, 0.008), Color("4e5b61"))
	var pcie1_latch := add_box(board, Vector3(end + 0.004, 0.009, offset.z), Vector3(0.009, 0.010, 0.011), Color("63747d"))
	pcie1_latch.name = "PCIe1StaticLatch"
	for side in [-1.0, 1.0]:
		add_contacts(board, Vector3(start + 0.003, 0.0083, offset.z + side * 0.0018), Vector3(end - 0.003, 0.0083, offset.z + side * 0.0018), Vector3(0.00045, 0.0005, 0.0005), 78)
	var other_slots := [Vector2(0.117, end - start), Vector2(0.138, 0.025)]
	for index in other_slots.size():
		var slot: Vector2 = other_slots[index]
		var housing := _board_carry_group(board, "PCIe%dSlot" % (index + 2))
		for side in [-1.0, 1.0]:
			add_box(housing, Vector3(start + slot.y * 0.5, 0.0068, slot.x + side * 0.003), Vector3(slot.y, 0.006, 0.0026), Color("30373e"))
		add_box(housing, Vector3(start + slot.y + 0.002, 0.0078, slot.x), Vector3(0.005, 0.007, 0.008), Color("3a454c"))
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
		var label: String = ["A1", "A2", "B1", "B2"][index]
		var housing := _board_carry_group(board, "DIMM" + label)
		board_print(board, label, Vector3(x, 0.0038, slot_z + ram_length * 0.5 + 0.011), 0.000077)
		for side in [-1.0, 1.0]:
			var rail := Vector3(x + side * 0.0019, 0.0066, slot_z)
			add_contacts(board, rail - Vector3.BACK * ram_length * 0.48, rail + Vector3.BACK * ram_length * 0.48, Vector3(0.00042, 0.00045, 0.00040), 104)
		for rail in [-0.0026, 0.0026]:
			add_box(housing, Vector3(x + rail, 0.0061, slot_z), Vector3(0.0015, 0.0052, ram_length + 0.004), Color("12191e"))
		add_box(housing, Vector3(x, 0.0063, slot_z + DIMM_KEY_OFFSET), Vector3(0.004, 0.0045, 0.0015), Color("5d676c"))
		for end in [-1.0, 1.0]:
			var is_active_slot := x == dimm_a or x == dimm_b
			var clip_color := Color("77868b") if is_active_slot else Color("34414a")
			var clip_parent: Node3D = dimm_static_clips if is_active_slot else housing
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


func add_cable_segment(parent: Node3D, from: Vector3, to: Vector3, width: float) -> void:
	var segment := add_box(parent, (from + to) / 2.0, Vector3(width, width, from.distance_to(to)), Color("394047"))
	segment.look_at(to)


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


func add_anchor(at: Vector3) -> Node3D:
	var anchor := Node3D.new()
	add_child(anchor)
	anchor.position = at
	return anchor


func add_case_anchor(at: Vector3) -> Node3D:
	var anchor := Node3D.new()
	if is_instance_valid(chassis_interior):
		chassis_interior.add_child(anchor)
	else:
		add_child(anchor)
	anchor.position = at
	return anchor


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
	build_precision_bag_hud(hud)
	build_comfort_controls(hud)
	catalog_browser = CatalogBrowser.new()
	catalog_browser.preview_builder = make_catalog_preview
	add_child(catalog_browser)
	catalog_browser.closed.connect(restore_after_catalog)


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
	if not precision_xr:
		lines = precision_desktop.bag_summary_lines()
	precision_bag_panel.visible = not lines.is_empty()
	if precision_bag_panel.visible:
		precision_bag_label.text = "\n".join(lines)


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
	var labels := ["全景", "机箱", "主板", "后部"]
	var tooltips := ["工作台全景", "机箱视角", "主板近景", "从机箱后侧操作电源和风扇螺丝"]
	for index in labels.size():
		var button := add_comfort_button(toolbar, "%d  %s" % [index + 1, labels[index]])
		button.tooltip_text = tooltips[index]
		button.pressed.connect(set_view_preset.bind(index))
		button.toggle_mode = true
		view_buttons.append(button)
	# P1: Quick-flip posture buttons removed; chassis orientation is controlled purely by manual PD carrying (Ctrl+LMB or C + R-rotate).
	posture_buttons.clear()
	posture_badge = add_hud_label(toolbar, "机箱 · 主板面 (Ctrl+左键/C手搬)", 13)
	posture_badge.add_theme_color_override(&"font_color", Color("a9c4cf"))
	_sync_posture_buttons()
	tidy_button = add_comfort_button(toolbar, "整理桌面")
	tidy_button.tooltip_text = "将桌面上散落的未装零件和工具整理回防静电垫"
	tidy_button.pressed.connect(func() -> void:
		if is_instance_valid(physics_world):
			physics_world.tidy_loose_parts()
	)
	mode_badge = add_hud_label(actions, "模式 · 自由装配", 14)
	mode_badge.add_theme_color_override(&"font_color", mode_controller.mode_color())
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
	var controls := BenchDisplay.label(rows, PrecisionDesktop.CONTROLS + "\nH 定位工单目标 · 长按 F9 重新装机，松开取消", 15, BenchDisplay.MUTED)
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	first_setting = add_comfort_slider(rows, "鼠标灵敏度", 0.20, 1.25, 0.05, look_multiplier, " 倍", set_look_multiplier)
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
		look_multiplier = clampf(float(config.get_value("comfort", "sensitivity", look_multiplier)), 0.20, 1.25)
		shadow_quality = clampi(int(config.get_value("comfort", "shadows", shadow_quality)), 0, 2)


func save_comfort_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var config := ConfigFile.new()
	config.set_value("comfort", "sensitivity", look_multiplier)
	config.set_value("comfort", "shadows", shadow_quality)
	if config.save(COMFORT_CONFIG) != OK:
		status.text = "本次设置已应用，但保存失败。"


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
	settings_button.disabled = settings_panel.visible
	if settings_panel.visible:
		cancel_reset_hold()
		precision_desktop.release_pointer_buttons()
		first_setting.grab_focus()
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	else:
		get_viewport().gui_release_focus()
		save_comfort_settings()


func set_view_preset(index: int) -> void:
	precision_desktop.set_view_preset(index)
	_sync_precision_view_buttons()


func _sync_precision_view_buttons() -> void:
	var active_preset: int = precision_desktop.orbit.preset_index()
	for index in view_buttons.size():
		view_buttons[index].set_pressed_no_signal(active_preset == index)


func register_contact_detail(detail: GeometryInstance3D) -> void:
	contact_details.append(detail)
	detail.tree_exiting.connect(contact_details.erase.bind(detail))


func update_contact_detail() -> void:
	if not precision_xr:
		var close: bool = precision_desktop.is_close_view()
		for detail in contact_details:
			detail.visible = close
		return
	var eyes := get_viewport().get_camera_3d()
	for detail in contact_details:
		var distance := eyes.global_position.distance_to(detail.global_position)
		detail.visible = distance < (0.92 if detail.visible else 0.82)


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
	precision_desktop.release_pointer_buttons()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	catalog_browser.open()


func restore_after_catalog() -> void:
	Input.mouse_mode = catalog_mouse_mode


func _front_io_task() -> Dictionary:
	return assessment.front_io_task() if is_assessment_active() else manual_training.front_io_task()


func _sync_manual_launcher() -> void:
	if training_ready and not in_desktop_practice_context():
		for practice: RefCounted in desktop_practices():
			if not practice_route.is_modal_pause(practice):
				practice.cancel()
		practice_route.refresh()
		_sync_practice_menu()
	var overlays := settings_panel.visible or catalog_browser.visible or service_panel.opened() or assessment_panel.opened()
	manual_panel.visible = precision_xr == null and not overlays and not is_assessment_active()
	if is_instance_valid(assessment_launcher):
		assessment_launcher.visible = precision_xr == null and not overlays and not manual_panel.opened()
		if is_assessment_active():
			assessment_launcher.offset_left = -165
			assessment_launcher.offset_right = -14
		else:
			assessment_launcher.offset_left = -447
			assessment_launcher.offset_right = -324
	if is_instance_valid(mode_badge) and mode_controller != null:
		mode_badge.text = "模式 · %s" % mode_controller.mode_label()
		mode_badge.add_theme_color_override(&"font_color", mode_controller.mode_color())
	if is_instance_valid(tidy_button):
		tidy_button.visible = not is_assessment_active()


func open_assessment() -> void:
	if not training_ready or precision_xr != null or settings_panel.visible or catalog_browser.visible or manual_panel.opened() or service_panel.opened():
		return
	if assessment_panel.opened():
		assessment_panel.close()
		return
	precision_desktop.release_pointer_buttons()
	assessment.open()
	assessment_panel.open()
	_sync_manual_launcher()


func assessment_action(action: StringName) -> bool:
	var was_active := assessment.active
	var leave_panel: bool = assessment.choose(action)
	if was_active != assessment.active:
		if not assessment.active:
			assessment.glass = false
			assessment.back = false
			if is_instance_valid(delivery_panels):
				delivery_panels.set_panels(false, false)
			precision.controls.cooler_mount._sync_visuals()
			precision.controls.m2_cover._sync()
		refresh_parts()
	refresh_work_order()
	if leave_panel:
		assessment_panel.close()
		if not precision_xr and front_io.is_active():
			precision_desktop.set_view_preset(0, true)
			precision_desktop.orbit.focus_point(front_io.focus_point(), 0.45)
	elif assessment_panel.opened():
		assessment_panel.refresh()
	_sync_manual_launcher()
	return leave_panel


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
	precision_desktop.release_pointer_buttons()
	service_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	service_panel.open()
	_on_manual_opened(true)
	_sync_manual_launcher()


func _service_panel_closed() -> void:
	Input.mouse_mode = service_mouse_mode
	_on_manual_opened(false)
	_sync_manual_launcher()


func in_desktop_practice_context() -> bool:
	return (
		training_ready and precision_xr == null
		and not is_assessment_active() and not assessment_panel.opened()
		and not manual_training.active and not manual_training.free_wiring_open and not front_io.is_active()
		and not service_panel.opened() and not service_desk.wiring
	)


func desktop_practices() -> Array[RefCounted]:
	return [cpu_alignment_practice, dimm_practice, screwdriver_practice, chassis_practice, back_cable_practice]


func desktop_practice_start_issue(requested: RefCounted) -> String:
	if not in_desktop_practice_context() or settings_panel.visible or catalog_browser.visible:
		return "请先返回桌面自由装配，再开始微练习。"
	if powered:
		return "请先关机；练习不会改动当前装配。"
	if not practice_route.permits(requested):
		return "五项路线正在进行，请从路线进入本项，或先退出路线。"
	for practice: RefCounted in desktop_practices():
		if practice != requested and practice.active:
			return "请先退出正在进行的微练习。"
	for index in 2:
		if precision.hand_busy(index) or precision.tools.occupied(index):
			return "请先放下手上的零件或工具，等当前动作结束。"
	if precision.item != null or precision_desktop.is_busy() or physics_world.chassis_grabbed:
		return "请先放下手上的零件或工具，等当前动作结束。"
	return ""


func _toggle_desktop_practice(practice: RefCounted, name_text: String) -> void:
	if practice_route.active:
		manual_panel.show_practice_issue("请从五项微练习路线继续，或先退出路线再单独练习。")
		return
	if practice.active:
		practice.cancel()
		manual_panel.close()
		status.text = "已退出%s微练习，当前装配保持不变。" % name_text
		refresh_work_order()
		return
	var issue: String = practice.start_issue()
	if not issue.is_empty():
		manual_panel.show_practice_issue(issue)
		return
	if practice.start():
		manual_panel.close()


func _sync_practice_menu() -> void:
	manual_panel.set_practices_active(dimm_practice.active, screwdriver_practice.active, chassis_practice.active, back_cable_practice.active, cpu_alignment_practice.active)
	manual_panel.set_route_launcher(practice_route.active, practice_route.current_index)
	if manual_panel.route_view_opened():
		manual_panel.present_route(practice_route.snapshot())


func _toggle_practice_route_view() -> void:
	manual_panel.show_route_view(not manual_panel.route_view_opened())
	_sync_practice_menu()


func _continue_practice_route() -> void:
	if practice_route.running():
		manual_panel.close()
		return
	if not practice_route.active and not practice_route.begin():
		_sync_practice_menu()
		return
	if practice_route.start_current():
		manual_panel.close()
	else:
		_sync_practice_menu()


func _exit_practice_route() -> void:
	if not practice_route.active:
		return
	practice_route.cancel()
	status.text = "已退出五项微练习路线。工作台保持现状，本轮进度已清除。"
	manual_panel.close()
	refresh_work_order()


func _try_back_cable_panel() -> void:
	if not back_cable_practice.active:
		return
	back_cable_practice.try_panel()
	manual_panel.close()
	refresh_work_order()


func _on_manual_opened(is_open: bool) -> void:
	if service_launcher != null:
		service_launcher.visible = not is_open
	if is_instance_valid(assessment_launcher):
		assessment_launcher.visible = not is_open and precision_xr == null and not settings_panel.visible and not catalog_browser.visible and not service_panel.opened() and not assessment_panel.opened()
	if is_open:
		cancel_reset_hold()
		if not precision_xr:
			precision_desktop.release_pointer_buttons()
		if manual_panel.opened() and (practice_route.active or practice_route.completed):
			manual_panel.show_route_view(true)
		_sync_practice_menu()


func _input(event: InputEvent) -> void:
	if not training_ready or not event is InputEventKey:
		return
	var key_down: bool = event.pressed and not event.echo
	if assessment_panel.opened():
		if key_down and event.physical_keycode in [KEY_ESCAPE, KEY_F7]:
			assessment_panel.close()
			get_viewport().set_input_as_handled()
		return
	if service_panel.opened():
		if key_down and event.physical_keycode in [KEY_ESCAPE, KEY_F6]:
			service_panel.close()
			get_viewport().set_input_as_handled()
		return
	if manual_panel.visible:
		if key_down and (event.physical_keycode == KEY_F5 or (manual_panel.opened() and event.physical_keycode == KEY_ESCAPE)):
			manual_panel.toggle()
			get_viewport().set_input_as_handled()
			return
		if manual_panel.opened():
			return
		if key_down and event.physical_keycode == KEY_F6:
			open_service_desk()
			get_viewport().set_input_as_handled()
			return
	if key_down and event.physical_keycode == KEY_F7 and not precision_xr and not settings_panel.visible and not catalog_browser.visible:
		open_assessment()
		get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_F9 and not precision_xr:
		if not event.pressed:
			cancel_reset_hold()
		elif key_down and reset_hold_elapsed < 0.0 and not settings_panel.visible and not catalog_browser.visible:
			reset_hold_elapsed = 0.0
			precision_desktop.release_pointer_buttons()
			guide_display.show_reset_progress(0.0)
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if not key_down:
		return
	if event.physical_keycode == KEY_H and not precision_xr and not catalog_browser.visible and not settings_panel.visible:
		focus_work_order()
		get_viewport().set_input_as_handled()
		return
	if precision_xr:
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
	if event.physical_keycode == KEY_F1 or (event.physical_keycode == KEY_ESCAPE and settings_panel.visible):
		toggle_comfort_settings()
		get_viewport().set_input_as_handled()


func hardware_readings() -> Dictionary:
	return HardwareMonitor.sample(self)


func refresh_work_order() -> void:
	if is_instance_valid(mode_badge) and mode_controller != null:
		mode_badge.text = "模式 · %s" % mode_controller.mode_label()
		mode_badge.add_theme_color_override(&"font_color", mode_controller.mode_color())
	if is_instance_valid(tidy_button):
		tidy_button.visible = not is_assessment_active()
	if training_ready:
		update_debug_leds()
		for practice: RefCounted in desktop_practices():
			if not practice_route.is_modal_pause(practice):
				practice.refresh()
		practice_route.refresh()
		_sync_practice_menu()
		work_order = WorkOrder.snapshot(self)
		manual_visuals.refresh()
		front_io.refresh()
		if manual_training.active:
			manual_training.update_order(work_order)
		for practice: RefCounted in desktop_practices():
			if not practice_route.is_modal_pause(practice):
				practice.update_order(work_order)
		if front_io.is_active():
			work_order.target = front_io.focus_point()
			work_order.panel_action = false
		guide_display.update_order(work_order, status.text, is_assessment_active())
		guide_display.update_monitor(manual_training.firmware_readout())


func focus_work_order() -> void:
	if is_assessment_active():
		if not precision_xr and display_has_signal():
			precision_desktop.orbit.focus_monitor(guide_display.monitor_center())
		return
	refresh_work_order()
	if work_order.is_empty() or precision_xr:
		return
	if not manual_training.active and display_has_signal():
		precision_desktop.orbit.focus_monitor(guide_display.monitor_center())
		return
	if work_order.get("training_complete", work_order.powered and work_order.ready):
		return
	if work_order.get("panel_action", false):
		if not manual_training.active and work_order.has("manual_page"):
			manual_panel.open_page(work_order.manual_page)
		elif not manual_panel.opened():
			manual_panel.toggle()
		return
	if front_io.is_active():
		precision_desktop.set_view_preset(0, true)
		precision_desktop.orbit.focus_point(front_io.focus_point(), 0.45)
		return
	if manual_training.active and manual_training.current_step() in [7, 19, 24]:
		observe_manual_step(manual_training.current_step())
		return
	# The cursor sets the held chassis target; moving the camera would move it too.
	if chassis_practice.active and physics_world.chassis_grabbed:
		return
	if back_cable_practice.active:
		back_cable_practice.focus_target(work_order.target, work_order.get("focus_dist", 0.35))
		return
	if cpu_alignment_practice.active:
		precision_desktop.orbit.set_free_pose(work_order.target, 0.0, 1.28, work_order.get("focus_dist", 0.30), false)
		return
	precision_desktop.orbit.focus_point(work_order.target, work_order.get("focus_dist", 0.35))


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
		if training_ready:
			precision.tools.suspend_driver()


func _physics_process(delta: float) -> void:
	if reset_hold_elapsed >= 0.0:
		reset_hold_elapsed += delta
		if reset_hold_elapsed + 0.000001 >= RESET_HOLD_SECONDS:
			reset_build()
			return
		guide_display.show_reset_progress(reset_hold_elapsed / RESET_HOLD_SECONDS)
	if not training_ready:
		return
	var speeds := HardwareMonitor.fan_speeds(self)
	for header: StringName in cooling_rotors:
		feedback.spin(header, speeds[header], delta)
	var gpu_rpm := 690.0 if powered and installed.has(&"gpu") and connected.has(&"gpu") else 0.0
	for rotor in gpu_rotors:
		feedback.spin(rotor.name, gpu_rpm, delta)
	if settings_panel.visible or catalog_browser.visible or manual_panel.opened() or service_panel.opened() or assessment_panel.opened():
		return
	guide_elapsed += delta
	if guide_elapsed >= 0.18:
		guide_elapsed = 0.0
		refresh_work_order()
		if precision_xr:
			update_contact_detail()
	if precision_xr == null:
		guide_display.project_target(get_viewport().get_camera_3d())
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
	if is_instance_valid(physics_world):
		physics_world.tick(delta)
		chassis_practice.sample(delta)


func start_assembly_input(request_vr: bool) -> void:
	if request_vr:
		var adapter := PrecisionXR.new()
		add_child(adapter)
		if adapter.start(precision, Vector3(-0.18, 0.0, 0.71)):
			precision_xr = adapter
		else:
			adapter.queue_free()
	if precision_xr:
		precision.say("双手靠近零件，侧握键抓握，扳机捏取和压紧。")
	else:
		precision_desktop.start(precision, self)
		_sync_precision_view_buttons()
		precision.say("未检测到 OpenXR 头显，已进入精细键鼠模式。" if request_vr else "右键拖动旋转视角，滚轮缩放。")
	hud_canvas.visible = not precision_xr
	_sync_manual_launcher()
	guide_display.set_headset(precision_xr != null)
	update_contact_detail()
	refresh_work_order()


func _unhandled_input(event: InputEvent) -> void:
	if not training_ready or precision_xr or settings_panel.visible or catalog_browser.visible or manual_panel.opened() or service_panel.opened() or assessment_panel.opened():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and front_io.is_active() and front_io.click_at(event.position):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3, KEY_4:
				set_view_preset(event.physical_keycode - KEY_1)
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
	return installed.has(&"board") or precision.tray.is_on_bench()


func finish_precision_install(id: StringName) -> bool:
	if powered or installed.has(id):
		return false
	var issue := installation_issue(id)
	if not issue.is_empty():
		precision.say(issue)
		return false
	var incoming: Node3D = slot_nodes[id].model
	precision.collision.sync(incoming)
	var routes := _cable_paths.duplicate()
	for cable_id: StringName in CONNECTIONS:
		var wire: Array = CONNECTIONS[cable_id]
		var source: StringName = &"psu" if not wire[1].is_empty() else wire[3]
		if not installed.has(source) and id != source:
			continue
		var path := _route_fixed_cable(cable_id, routes.get(cable_id, PackedVector3Array()))
		if path.is_empty():
			precision.collision.sync()
			precision.say("%s的安装位置挡住了%s，请调整线束。" % [parts[id].label, wire[0]])
			return false
		routes[cable_id] = path
	_cable_paths = routes
	installed[id] = true
	refresh_parts()
	precision.say("%s已就位。" % parts[id].label)
	return true


func set_precision_latch(open: bool) -> void:
	if not powered and board_accepts_components() and not installed.has(&"cooler"):
		cpu_latch_open = open
		latch_model.rotation.x = 1.08 if open else 0.0
		refresh_parts()


func installation_issue(socket: StringName) -> String:
	var manual_issue := manual_training.installation_issue(socket)
	if not manual_issue.is_empty():
		return manual_issue
	if socket == &"board" and not installed.has(&"standoff"):
		return "先把备用铜柱装到托盘上的空孔。"
	if socket in [&"cpu", &"ram_a", &"ram_b", &"ssd"] and not board_accepts_components():
		return "先将主板放在垫上或机箱铜柱上。"
	if socket in [&"cooler", &"gpu"] and not installed.has(&"board"):
		return "先将主板放到机箱铜柱上。"
	if socket == &"cpu" and not cpu_latch_open:
		return "先抬起 AM5 插座边缘的银色压杆。"
	if socket == &"cooler" and (not installed.has(&"cpu") or cpu_latch_open):
		return "先安装处理器并扣上 AM5 压杆。"
	var definition_id: String = parts[socket].definition
	var issue := catalog.installation_issue(definition_id, BOARD_ID)
	if not issue.is_empty():
		return issue
	match socket:
		&"gpu": return clearance_issue("显卡长度", catalog.gpu_clearance(definition_id, false))
		&"psu": return clearance_issue("双硬盘托条件下的电源深度", catalog.psu_clearance(definition_id))
		&"cooler": return clearance_issue("散热器高度", catalog.cooler_clearance(definition_id))
	return ""


func clearance_issue(label: String, result: Dictionary) -> String:
	if result.status == "unknown":
		return "%s资料不足，无法执行规格判定。" % label
	if result.status == "fail":
		return "%s超限 %.0f mm（%.0f / %.0f mm）。" % [label, -result.margin_mm, result.actual_mm, result.limit_mm]
	return ""


func fastened_screw_count() -> int:
	var count := 0
	for screw in screw_instances:
		if screw.state == BoardScrew.State.FASTENED:
			count += 1
	return count


func fasten_ssd() -> void:
	if not installed.has(&"ssd") or powered or ssd_fastened:
		return
	ssd_fastened = true
	refresh_parts()
	status.text = "M.2 尾端已固定。"


func connect_cable(id: StringName) -> bool:
	if powered or connected.has(id):
		return false
	var wire: Array = CONNECTIONS[id]
	if id != &"gpu" and not installed.has(&"board"):
		status.text = "先将主板安装到机箱。"
		return false
	if not installed.has(wire[3]):
		status.text = "先安装%s。" % parts[wire[3]].label
		return false
	if id == &"cpu_fan" and (cooler_fan_removed or precision.controls.cooler_fan_held()):
		status.text = "先将散热器中间风扇扣回双塔中央，再接 CPU_FAN。"
		return false
	if not wire[1].is_empty() and not installed.has(&"psu"):
		status.text = "先安装电源。"
		return false
	if not wire[1].is_empty() and is_instance_valid(physical_cables) and not physical_cables.is_psu_modular_plugged(id):
		status.text = "先在背线面把 %s 的电源模组端插紧。" % wire[0]
		return false
	if not wire[1].is_empty() and not catalog.matches_power_cable(wire[1], parts[&"psu"].definition, wire[2]):
		status.text = "线材型号或插头规格不匹配。"
		return false
	var ports: Dictionary = cable_ports[id]
	var seated: Node3D = ports.seated
	var moving: Node3D = precision.item if precision.cable_id == id else null
	# The fixed connector replaces the dragged one in this transaction.
	if moving != null:
		moving.hide()
	precision.collision.sync(seated)
	var previous: PackedVector3Array = precision.cable_path if moving != null else PackedVector3Array()
	var path := cable_router.route(cable_meshes[id], id, ports.anchor, seated.global_transform, seated, previous)
	if moving != null:
		moving.show()
	precision.collision.sync()
	if path.is_empty():
		status.text = "%s走线受阻，请调整线束。" % wire[0]
		return false
	connected[id] = true
	_cable_paths[id] = path
	refresh_parts()
	status.text = "%s已接好。" % wire[0]
	return true


func disconnect_cable(id: StringName) -> bool:
	if powered or not connected.has(id):
		return false
	var ports: Dictionary = cable_ports[id]
	var parked: Node3D = ports.loose
	precision.collision.sync(parked)
	var path := cable_router.route(cable_meshes[id], id, ports.anchor, parked.global_transform, parked)
	precision.collision.sync()
	if path.is_empty():
		status.text = "%s的停放位置受阻，请先清出空间。" % CONNECTIONS[id][0]
		return false
	connected.erase(id)
	_cable_paths[id] = path
	refresh_parts()
	status.text = "%s已断开。" % CONNECTIONS[id][0]
	return true


## Assembly checklist used by the work order and final inspection. Electrical
## startup is determined independently in power_on() and post_passed().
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
	for id: StringName in [&"ram_a", &"ram_b"]:
		if installed.has(id) and (precision.ram_clip_open(id, 0) or precision.ram_clip_open(id, 1)):
			missing.append("%s卡扣锁定" % parts[id].label)
	for id: StringName in [&"cooler", &"gpu", &"psu", &"fan"]:
		if installed.has(id) and not precision.tools.secured(id):
			missing.append("%s紧固" % parts[id].label)
	if installed.has(&"cooler") and cooler_fan_removed:
		missing.append("装回散热器中间风扇")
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


func power_switch_connected() -> bool:
	return manual_training.procedures.has_placement(45, &"power_sw", &"jfp1_power")


func mains_on() -> bool:
	var ports := manual_training.procedures
	return not machine.tripped and ports.has_placement(52, &"ac_cord", &"psu_ac") and ports.has_placement(52, &"psu_switch", &"switch_i")


## Confirm an actual switch transition and update the rocker without moving the case.
func confirm_psu_rocker_change(was_on: bool) -> void:
	var rocker_on := manual_training.procedures.has_placement(52, &"psu_switch", &"switch_i")
	if rocker_on == was_on or not installed.has(&"psu"):
		return
	if not rocker_on and powered:
		turn_power_off()
	MachineSync.sync_to_machine(self)
	machine.toggle_mechanism(&"psu_switch", rocker_on)
	if is_instance_valid(physical_cables):
		physical_cables.refresh_psu_rocker()


func dimm_recognized(id: StringName) -> bool:
	return installed.has(id) and not precision.ram_clip_open(id, 0) and not precision.ram_clip_open(id, 1)


func ssd_recognized() -> bool:
	return installed.has(&"ssd") and ssd_fastened


func post_fault() -> StringName:
	if not powered:
		return &""
	if not installed.has(&"cpu") or cpu_latch_open or not connected.has(&"cpu_1"):
		return &"CPU"
	if not installed.has(&"ram_a") and not installed.has(&"ram_b"):
		return &"DRAM"
	for slot: StringName in [&"ram_a", &"ram_b"]:
		if installed.has(slot) and not dimm_recognized(slot):
			return &"DRAM"
	if not installed.has(&"gpu") or precision.pcie_clip_open or not connected.has(&"gpu"):
		return &"VGA"
	if not ssd_recognized():
		return &"BOOT"
	return &""


func post_passed() -> bool:
	return powered and post_fault() == &""


func display_has_signal() -> bool:
	var ports := manual_training.procedures
	return powered and post_fault() in [&"", &"BOOT"] and ports.has_placement(52, &"video_cable", &"gpu_dp") and ports.has_placement(52, &"monitor", &"monitor_dp_input")


func turn_power_off() -> void:
	powered = false
	machine.powered = false
	power_light.material_override = make_material(Color("ae742d"))
	refresh_work_order()


func power_on() -> void:
	if not powered and machine.tripped:
		status.text = "电源保护已跳闸。排除问题后，将背面总开关从 O 拨到 I，再按机箱电源键。"
		return
	if manual_training.active and not powered and manual_training.procedures.delivery_shutdown():
		if manual_training.procedures.has_placement(54, &"psu_switch", &"switch_i"):
			status.text = manual_training.perform(54, &"power_button", &"restart_case")
		else:
			status.text = "交付复检已关机。固定侧板，接回交流线并拨到 I，再按电源键。"
		return
	if powered:
		turn_power_off()
		status.text = "模拟整机已关机。"
		return
	if not mains_on():
		status.text = "交流供电未接通。电源灯未亮，风扇没有转动。"
		return
	if not power_switch_connected() or not installed.has_all([&"psu", &"board"]) or not connected.has(&"board"):
		status.text = "按下机箱键。电源灯未亮，风扇没有转动。"
		return
	powered = true
	machine.powered = true
	precision.tools.suspend_driver()
	power_light.material_override = make_material(Color("45b88a"))
	var fault := post_fault()
	if fault != &"":
		status.text = "主板 %s 灯常亮。" % fault
	elif display_has_signal():
		status.text = "开机自检通过，显示器已列出本机配置。"
	else:
		status.text = "主板自检通过，显示器无信号。"
	refresh_work_order()


func reset_build() -> void:
	dimm_practice.cancel()
	screwdriver_practice.cancel()
	chassis_practice.cancel()
	back_cable_practice.cancel()
	cpu_alignment_practice.cancel()
	practice_route.cancel()
	cancel_reset_hold()
	feedback.reset()
	manual_training.reset()
	assessment.station = 0
	assessment.glass = false
	assessment.back = false
	assessment.report = {}
	assessment.feedback = ""
	if assessment.active:
		assessment.page = &"bench"
	machine.reset()
	chassis_posture = PCMachine.ChassisPosture.FLAT_BOARD
	if is_instance_valid(chassis_node):
		chassis_node.transform = chassis_base_transform
	if is_instance_valid(delivery_panels):
		delivery_panels.transform = Transform3D.IDENTITY
		delivery_panels.set_panels(false, false)
	_sync_posture_buttons()
	powered = false
	cpu_latch_open = false
	ssd_fastened = false
	cooler_fan_removed = true
	gpu_covers_removed = false
	am5_cap_installed = true
	cooler_base_guard_removed = false
	if is_instance_valid(cooler_center_fan):
		cooler_center_fan.global_transform = cooler_fan_park_pose()
	installed.clear()
	connected.clear()
	_cable_paths.clear()
	occupied_screw_holes.clear()
	for screw in screw_instances:
		screw.reset_to_tray()
	latch_model.rotation.x = 0.0
	latch_model.position.y = 0.0
	precision.reset()
	precision_desktop.on_reset()
	if is_instance_valid(physical_cables):
		physical_cables.reset()
	if is_instance_valid(physics_world):
		physics_world.reset_all()
	power_light.material_override = make_material(Color("ae742d"))
	refresh_parts()
	status.text = "按 H 定位，数字键切换视角。"
	refresh_work_order()


func fixed_cable_path(id: StringName) -> PackedVector3Array:
	return _cable_paths.get(id, PackedVector3Array())


func _route_fixed_cable(id: StringName, previous: PackedVector3Array) -> PackedVector3Array:
	var ports: Dictionary = cable_ports[id]
	var plug: Node3D = ports.seated if connected.has(id) else ports.loose
	return cable_router.route(cable_meshes[id], id, ports.anchor, plug.global_transform, plug, previous)


func refresh_parts() -> void:
	precision.tray.tick()
	for id: StringName in parts:
		var source: Dictionary = source_nodes[id]
		var slot: Dictionary = slot_nodes[id]
		var is_installed := installed.has(id)
		var held: bool = precision.part_id == id and precision.item != null
		source.model.visible = not is_installed and (not held or id == &"board")
		slot.model.visible = is_installed and not held
		slot.outline.visible = not is_assessment_active() and not is_installed and id == &"standoff"
	for index in screw_targets.size():
		screw_targets[index].visible = installed.has(&"board") and not occupied_screw_holes.has(index)
	latch_target.visible = true
	ssd_lock.visible = true
	ssd_lock_model.rotation.y = 0.0 if ssd_fastened else PI / 2.0
	# Auto-pop the AM5 socket protective cap once the CPU is seated and the load lever is closed.
	if am5_cap_installed and installed.has(&"cpu") and not cpu_latch_open:
		am5_cap_installed = false
	for cap in am5_cap_models:
		if is_instance_valid(cap):
			cap.visible = am5_cap_installed
	if is_instance_valid(cooler_base_guard_model):
		cooler_base_guard_model.visible = not cooler_base_guard_removed and not installed.has(&"cooler")
	if is_instance_valid(chassis_node):
		var blanks := chassis_node.get_node_or_null(^"GPUExpansionCovers") as Node3D
		if blanks != null:
			blanks.visible = not gpu_covers_removed and not installed.has(&"gpu")
	if is_instance_valid(cooler_center_fan) and not precision.controls.cooler_fan_held():
		cooler_center_fan.visible = true
		if installed.has(&"cooler") and not cooler_fan_removed:
			cooler_center_fan.global_transform = slot_nodes[&"cooler"].model.global_transform
		else:
			cooler_center_fan.global_transform = cooler_fan_park_pose()
	for id: StringName in CONNECTIONS:
		var wire: Array = CONNECTIONS[id]
		var ports: Dictionary = cable_ports[id]
		var requirement: StringName = &"psu" if not wire[1].is_empty() else wire[3]
		var in_hand: bool = precision.cable_id == id
		var fan_ready: bool = id != &"cpu_fan" or not cooler_fan_removed
		ports.start.visible = installed.has(requirement) and fan_ready and not connected.has(id) and not in_hand
		ports.end.visible = installed.has(wire[3]) and fan_ready and (id == &"gpu" or installed.has(&"board"))
		ports.seated.visible = connected.has(id) and not in_hand
		cable_meshes[id].visible = installed.has(requirement) and fan_ready and not in_hand
	precision.collision.sync()
	for id: StringName in CONNECTIONS:
		var cable: Node3D = cable_meshes[id]
		if not cable.visible:
			continue
		if chassis_posture != PCMachine.ChassisPosture.FLAT_BOARD and _cable_paths.has(id) and not _cable_paths[id].is_empty():
			continue
		var ports: Dictionary = cable_ports[id]
		var tip: Node3D = ports.seated if connected.has(id) else ports.loose
		var path := _route_fixed_cable(id, _cable_paths.get(id, PackedVector3Array()))
		if path.is_empty():
			cable.hide()
		else:
			_cable_paths[id] = path
			CableConnector.show_lead(cable, path, tip.global_transform)
	if is_instance_valid(physical_cables):
		physical_cables.refresh()
	count_label.text = "零件  %02d/%02d     主板螺丝  %d/%d     接线  %d/%d" % [installed.size(), parts.size(), fastened_screw_count(), screw_targets.size(), connected.size(), CONNECTIONS.size()]
	MachineSync.sync_to_machine(self)
