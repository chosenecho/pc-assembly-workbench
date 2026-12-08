extends Node3D
## P0 Unified Jolt 3D RigidBody Physics World for the workbench, chassis assembly,
## loose PC components, and hand tools.
## Uses dedicated Physics Layers 0..6 (completely isolated from PrecisionCollision's Layer 1 << 23)
## with calibrated PhysicsMaterials, multi-box compound colliders (no dynamic ConcavePolygonShapes),
## physics interpolation reset hygiene, and room-bounds anti-tunneling protection.

signal manual_chassis_pickup
signal manual_chassis_release
signal chassis_quick_flip_requested

const PCMachine := preload("res://core/pc_machine.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const PhysicsGrabber := preload("res://workbench/physics_grabber.gd")
const ChassisPhysics := preload("res://workbench/chassis_physics.gd")
const SlotConstraints := preload("res://workbench/slot_constraints.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")

# Collision Layer Matrix (Bits 0..6; Bit 23 reserved exclusively for PrecisionCollision)
const LAYER_ENV_STATIC := 1 << 0       # 1  - ESD mat, bench slab, service bed, floor
const LAYER_CHASSIS := 1 << 1          # 2  - Fractal North hollow shell & side panels
const LAYER_LARGE_PART := 1 << 2       # 4  - Board, PSU, GPU, Cooler, Fans
const LAYER_SMALL_PART := 1 << 3       # 8  - CPU, RAM, SSD, M.2 cover, brackets
const LAYER_FASTENER := 1 << 4         # 16 - Standoffs, screws, PCIe slot covers
const LAYER_TOOL := 1 << 5             # 32 - Electric screwdriver, thermal paste syringe
const LAYER_PHYSICAL_HAND := 1 << 6    # 64 - Physical hand capsules (P1+)

const MASK_ALL_DYNAMIC := LAYER_CHASSIS | LAYER_LARGE_PART | LAYER_SMALL_PART | LAYER_FASTENER | LAYER_TOOL
const MASK_ENV_STATIC := MASK_ALL_DYNAMIC | LAYER_PHYSICAL_HAND
const MASK_CHASSIS := LAYER_ENV_STATIC | LAYER_LARGE_PART | LAYER_SMALL_PART | LAYER_FASTENER | LAYER_TOOL | LAYER_PHYSICAL_HAND
const MASK_LARGE_PART := LAYER_ENV_STATIC | LAYER_CHASSIS | LAYER_LARGE_PART | LAYER_SMALL_PART | LAYER_FASTENER | LAYER_TOOL | LAYER_PHYSICAL_HAND
const MASK_SMALL_PART := LAYER_ENV_STATIC | LAYER_CHASSIS | LAYER_LARGE_PART | LAYER_SMALL_PART | LAYER_TOOL
const MASK_FASTENER := LAYER_ENV_STATIC | LAYER_CHASSIS | LAYER_LARGE_PART | LAYER_TOOL
const MASK_TOOL := LAYER_ENV_STATIC | LAYER_CHASSIS | LAYER_LARGE_PART | LAYER_SMALL_PART | LAYER_FASTENER | LAYER_TOOL

# Legacy alias retained for callers expecting a single constant
const PHYSICS_LAYER := LAYER_ENV_STATIC

const CHASSIS_MASS := 7.7
const PART_MASSES := {
	&"psu": 2.10,
	&"gpu": 1.45,
	&"cooler": 1.15,
	&"board": 0.95,
	&"cooler_fan": 0.20,
	&"fan": 0.16,
	&"ram_a": 0.055,
	&"ram_b": 0.055,
	&"cpu": 0.045,
	&"ssd": 0.018,
	&"standoff": 0.012,
	&"driver": 0.28,
	&"paste": 0.045,
}
const MATERIAL_SPECS := {
	&"esd_mat": {"friction": 0.88, "bounce": 0.03},
	&"wood_bench": {"friction": 0.72, "bounce": 0.05},
	&"floor": {"friction": 0.76, "bounce": 0.06},
	&"painted_steel": {"friction": 0.48, "bounce": 0.08},
	&"pcb_fr4": {"friction": 0.55, "bounce": 0.06},
	&"tempered_glass": {"friction": 0.30, "bounce": 0.05},
	&"aluminum_fin": {"friction": 0.52, "bounce": 0.07},
	&"abs_plastic": {"friction": 0.62, "bounce": 0.08},
	&"stainless_steel": {"friction": 0.65, "bounce": 0.12},
}

const ROOM_MIN_Y := -0.20
const ROOM_MAX_XZ := 2.65
const FLIP_DURATION := 0.36
const FLIP_LIFT_Y := 0.14
const FLIP_DROP_GAP := 0.022
const IMPACT_SPEED_MIN := 0.32
const IMPACT_TIER_LIGHT := 0.45
const IMPACT_TIER_HEAVY := 1.60
const IMPACT_COOLDOWN_MS := 140

var _game: Node3D
var materials: Dictionary[StringName, PhysicsMaterial] = {}
var _env_bodies: Dictionary[StringName, StaticBody3D] = {}
var grabber := PhysicsGrabber.new()
var chassis_physics := ChassisPhysics.new()
var slot_constraints := SlotConstraints.new()
var chassis_body: RigidBody3D
var pcie_cover_collider: CollisionShape3D
var panel_bodies: Dictionary[StringName, RigidBody3D] = {}
var small_part_bodies: Dictionary[StringName, RigidBody3D] = {}
var small_part_home_tfs: Dictionary[StringName, Transform3D] = {}
var screw_bodies: Dictionary[int, RigidBody3D] = {}
var _loose_screw_indices: Dictionary[int, bool] = {}
var _loose_small_parts: Dictionary[StringName, bool] = {}
var magnetic_tray_area: Area3D
var magnetic_tray_bounds := AABB()
var chassis_home_tf := Transform3D.IDENTITY
var chassis_home_inv := Transform3D.IDENTITY
var chassis_grabbed := false
var _chassis_grab_target := Transform3D.IDENTITY

var part_bodies: Dictionary[StringName, RigidBody3D] = {}
var part_home_tfs: Dictionary[StringName, Transform3D] = {}
var loose_fastener_bodies: Dictionary[StringName, RigidBody3D] = {}
var magnetic_bit_area: Area3D
var magnetic_attached_id: StringName = &""
var magnetic_attached_body: RigidBody3D = null
var _magnetic_cooldown_ms := 0
var _last_impact_ms: Dictionary[StringName, int] = {}
var out_of_bounds_recoveries := 0
var _session_pd_id: StringName = &""

var _chassis_flip_active := false
var _chassis_flip_elapsed := 0.0
var _chassis_flip_start := Transform3D.IDENTITY
var _chassis_flip_end := Transform3D.IDENTITY
var _last_chassis_delta := Transform3D.IDENTITY
var _pending_physics_unlock := false
var _psu_chassis_guide_exception := false


func setup(game: Node3D) -> void:
	_game = game
	name = "PhysicsWorld"
	_build_material_library()
	_build_environment_colliders()
	_build_chassis_body()
	_build_side_panel_bodies()
	_build_part_and_tool_bodies()
	_build_fastener_and_small_part_bodies()
	_build_magnetic_tray_area()
	_build_magnetic_bit_area()
	chassis_physics.setup(_game, self)
	reset_all()


func _build_material_library() -> void:
	materials.clear()
	for key: StringName in MATERIAL_SPECS:
		var spec: Dictionary = MATERIAL_SPECS[key]
		var mat := PhysicsMaterial.new()
		mat.friction = float(spec.friction)
		mat.bounce = float(spec.bounce)
		materials[key] = mat


func layer_for(id: StringName) -> int:
	if id == &"chassis":
		return LAYER_CHASSIS
	if id in [&"psu", &"gpu", &"cooler", &"board", &"cooler_fan", &"fan"]:
		return LAYER_LARGE_PART
	if id in [&"cpu", &"ram_a", &"ram_b", &"ssd"]:
		return LAYER_SMALL_PART
	if id == &"standoff":
		return LAYER_FASTENER
	if id in [&"driver", &"paste"]:
		return LAYER_TOOL
	return LAYER_SMALL_PART


func mask_for(id: StringName) -> int:
	match layer_for(id):
		LAYER_CHASSIS:
			return MASK_CHASSIS
		LAYER_LARGE_PART:
			return MASK_LARGE_PART
		LAYER_SMALL_PART:
			return MASK_SMALL_PART
		LAYER_FASTENER:
			return MASK_FASTENER
		LAYER_TOOL:
			return MASK_TOOL
	return MASK_SMALL_PART


func material_kind_for(id: StringName) -> StringName:
	match id:
		&"chassis", &"psu", &"driver":
			return &"painted_steel"
		&"board", &"gpu", &"ram_a", &"ram_b", &"ssd":
			return &"pcb_fr4"
		&"cooler", &"cpu":
			return &"aluminum_fin"
		&"cooler_fan", &"fan", &"paste":
			return &"abs_plastic"
		&"standoff":
			return &"stainless_steel"
	return &"pcb_fr4"


func _make_env_static(node_name: String, mat_kind: StringName) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = LAYER_ENV_STATIC
	body.collision_mask = MASK_ENV_STATIC
	body.physics_material_override = materials[mat_kind]
	add_child(body)
	return body


func _build_environment_colliders() -> void:
	_env_bodies.clear()
	# Thick 0.20 m solid slabs prevent high-speed tunneling while preserving exact top heights.
	# 1. ESD Anti-Static Mat (high grip 0.88 friction, exact top y = 0.876)
	var esd := _make_env_static("EsdMatStatic", &"esd_mat")
	_add_body_box(esd, Vector3(-0.49, 0.776, 0.01), Vector3(0.96, 0.20, 0.70))
	_env_bodies[&"esd_mat"] = esd

	# 2. Chassis Service Bed & Main Workbench Slab (wood_bench 0.72 friction)
	var bench := _make_env_static("WorkbenchSurfaceStatic", &"wood_bench")
	_add_body_box(bench, Vector3(0.41, 0.774, 0.0), Vector3(0.86, 0.20, 0.88))
	_add_body_box(bench, Vector3(-0.08, 0.770, 0.0), Vector3(2.04, 0.20, 0.96))
	_env_bodies[&"bench"] = bench

	# 3. Workshop Room Floor (exact top y = 0.0, supports floor drops for stoop-and-pickup)
	var floor_body := _make_env_static("WorkshopFloorStatic", &"floor")
	_add_body_box(floor_body, Vector3(0.0, -0.10, 0.0), Vector3(6.0, 0.20, 6.0))
	_env_bodies[&"floor"] = floor_body


func _build_chassis_body() -> void:
	var geom := _game.chassis_node.get_node_or_null(^"Geometry") as MeshInstance3D
	var bounds := AABB(Vector3(0.11, 0.88, -0.23), Vector3(0.45, 0.215, 0.46))
	if geom != null:
		bounds = geom.global_transform * geom.get_aabb()
	chassis_home_tf = Transform3D(Basis.IDENTITY, bounds.get_center())
	chassis_home_inv = chassis_home_tf.affine_inverse()

	chassis_body = RigidBody3D.new()
	chassis_body.name = "FractalNorthChassisBody"
	chassis_body.mass = CHASSIS_MASS
	chassis_body.gravity_scale = 1.0
	chassis_body.linear_damp = 1.4
	chassis_body.angular_damp = 2.6
	chassis_body.collision_layer = LAYER_CHASSIS
	chassis_body.collision_mask = MASK_CHASSIS
	chassis_body.contact_monitor = true
	chassis_body.max_contacts_reported = 6
	chassis_body.can_sleep = true
	chassis_body.continuous_cd = true
	chassis_body.physics_material_override = materials[&"painted_steel"]

	# Hollow 5-wall compound shell + 4 corner rubber feet on +Z base so UPRIGHT rests on 4 feet,
	# while the +Y open glass side accepts dropped tools & hardware cleanly.
	var s := bounds.size.max(Vector3(0.10, 0.10, 0.10))
	var hs := s * 0.5
	var back_t := 0.024
	var wall_t := 0.020
	var front_t := 0.034
	var foot_h := 0.012
	# Back motherboard-tray wall (bottom face when FLAT_BOARD)
	_add_body_box(chassis_body, Vector3(0.0, -hs.y + back_t * 0.5, 0.0), Vector3(s.x, back_t, s.z))
	# Top panel wall (-Z)
	_add_body_box(chassis_body, Vector3(0.0, 0.0, -hs.z + wall_t * 0.5), Vector3(s.x, s.y, wall_t))
	# Bottom floor wall (+Z, inset slightly above feet)
	_add_body_box(chassis_body, Vector3(0.0, 0.0, hs.z - foot_h - wall_t * 0.5), Vector3(s.x, s.y, wall_t))
	# 4 corner feet on +Z exterior
	var fx := hs.x - 0.045
	var fy := hs.y - 0.030
	var fz := hs.z - foot_h * 0.5
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_add_body_box(chassis_body, Vector3(sx * fx, sy * fy, fz), Vector3(0.048, 0.036, foot_h))
	# Rear I/O panel wall (-X)
	_add_body_box(chassis_body, Vector3(-hs.x + wall_t * 0.5, 0.0, 0.0), Vector3(wall_t, s.y, s.z))
	# Front walnut-slat bezel wall (+X)
	_add_body_box(chassis_body, Vector3(hs.x - front_t * 0.5, 0.0, 0.0), Vector3(front_t, s.y, s.z))
	# P2 Refined internal structure: PSU shroud deck + vertical partition + dual PSU slide rails + toggleable PCIe cover
	var shroud_z := hs.z - foot_h - wall_t - 0.095
	_add_body_box(chassis_body, Vector3(-hs.x * 0.12, 0.0, shroud_z), Vector3(s.x * 0.72, s.y * 0.84, 0.008))
	_add_body_box(chassis_body, Vector3(hs.x * 0.24, 0.0, hs.z - foot_h - wall_t - 0.048), Vector3(0.008, s.y * 0.84, 0.092))
	_add_body_box(chassis_body, Vector3(-hs.x * 0.22, -hs.y + back_t + 0.012, hs.z - foot_h - wall_t - 0.006), Vector3(s.x * 0.48, 0.014, 0.012))
	_add_body_box(chassis_body, Vector3(-hs.x * 0.22, hs.y * 0.36, hs.z - foot_h - wall_t - 0.006), Vector3(s.x * 0.48, 0.014, 0.012))
	pcie_cover_collider = _add_body_box(chassis_body, Vector3(-hs.x + wall_t + 0.004, 0.015, 0.048), Vector3(0.006, 0.115, 0.042))
	pcie_cover_collider.name = "PCIeSlotCoverCollider"

	chassis_body.global_transform = chassis_home_tf
	chassis_body.reset_physics_interpolation()
	chassis_body.body_entered.connect(_on_body_impact.bind(&"chassis", chassis_body))
	add_child(chassis_body)


func _build_side_panel_bodies() -> void:
	panel_bodies.clear()
	var specs := {
		&"glass_panel": {"mass": ChassisPhysics.GLASS_PANEL_MASS, "mat": &"tempered_glass", "size": Vector3(0.415, 0.006, 0.425)},
		&"cable_panel": {"mass": ChassisPhysics.CABLE_PANEL_MASS, "mat": &"painted_steel", "size": Vector3(0.415, 0.005, 0.425)},
	}
	for pid: StringName in specs:
		var sp: Dictionary = specs[pid]
		var b := RigidBody3D.new()
		b.name = "SidePanelBody_" + String(pid)
		b.mass = float(sp.mass)
		b.gravity_scale = 1.0
		b.linear_damp = 0.8
		b.angular_damp = 1.6
		b.collision_layer = 0
		b.collision_mask = 0
		b.contact_monitor = true
		b.max_contacts_reported = 4
		b.continuous_cd = true
		b.freeze = true
		b.physics_material_override = materials[sp.mat]
		_add_body_box(b, Vector3.ZERO, sp.size)
		b.global_transform = chassis_home_tf.translated(Vector3(0.0, 0.11 if pid == &"glass_panel" else -0.11, 0.0))
		b.body_entered.connect(_on_body_impact.bind(pid, b))
		add_child(b)
		panel_bodies[pid] = b


func drop_side_panel(pid: StringName, world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	var b: RigidBody3D = panel_bodies.get(pid)
	if not is_instance_valid(b):
		return false
	b.collision_layer = LAYER_CHASSIS
	b.collision_mask = MASK_CHASSIS
	b.global_transform = world_tf
	b.reset_physics_interpolation()
	b.linear_velocity = release_vel.limit_length(1.6)
	b.angular_velocity = Vector3.ZERO
	b.freeze = not _game.is_physics_processing()
	b.sleeping = false
	chassis_physics.recompute_mass_and_com(true)
	return true


func reattach_side_panel(pid: StringName) -> void:
	var b: RigidBody3D = panel_bodies.get(pid)
	if not is_instance_valid(b):
		return
	b.freeze = true
	b.collision_layer = 0
	b.collision_mask = 0
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	chassis_physics.recompute_mass_and_com(true)


func _add_body_box(parent: CollisionObject3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size.max(Vector3(0.004, 0.004, 0.004))
	cs.shape = box
	cs.position = center
	parent.add_child(cs)
	return cs


func _build_part_and_tool_bodies() -> void:
	part_bodies.clear()
	part_home_tfs.clear()

	# 1. All 10 catalog hardware parts (wrapping source_nodes[id].target)
	for id: StringName in _game.parts:
		var target_node: Node3D = _game.source_nodes[id].target
		var model_node: Node3D = _game.source_nodes[id].model
		var home_tf := target_node.global_transform
		var local_aabb := _compute_local_aabb(target_node, model_node, _game.parts[id].size as Vector3)
		var body := _create_prop_body(id, float(PART_MASSES.get(id, 0.15)), home_tf, local_aabb)
		part_bodies[id] = body
		part_home_tfs[id] = home_tf

	# 2. Independent NF-A15 center fan
	if is_instance_valid(_game.cooler_center_fan):
		var fan_home: Transform3D = _game.cooler_fan_park_pose()
		var fan_aabb := AABB(Vector3(-0.070, -0.075, -0.0177), Vector3(0.140, 0.150, 0.035))
		var body := _create_prop_body(&"cooler_fan", float(PART_MASSES[&"cooler_fan"]), fan_home, fan_aabb)
		part_bodies[&"cooler_fan"] = body
		part_home_tfs[&"cooler_fan"] = fan_home

	# 3. Electric screwdriver (2-box compound: handle + narrow bit shaft)
	if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.tools):
		var drv_home: Transform3D = _game.precision.tools.driver_rest
		var drv_aabb := AABB(Vector3(-0.012, -0.012, -0.104), Vector3(0.024, 0.024, 0.158))
		var body := _create_prop_body(&"driver", float(PART_MASSES[&"driver"]), drv_home, drv_aabb)
		part_bodies[&"driver"] = body
		part_home_tfs[&"driver"] = drv_home

	# 4. Thermal paste syringe
	if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.controls) and is_instance_valid(_game.precision.controls.paste_tool):
		var paste_home: Transform3D = _game.precision.controls.paste_tool.global_transform
		var paste_aabb := AABB(Vector3(-0.008, -0.008, -0.045), Vector3(0.016, 0.016, 0.090))
		var body := _create_prop_body(&"paste", float(PART_MASSES[&"paste"]), paste_home, paste_aabb)
		part_bodies[&"paste"] = body
		part_home_tfs[&"paste"] = paste_home


func _create_prop_body(id: StringName, mass_kg: float, home_tf: Transform3D, local_aabb: AABB) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "PropBody_" + String(id)
	body.mass = mass_kg
	body.gravity_scale = 1.0
	var is_fastener := layer_for(id) == LAYER_FASTENER
	body.linear_damp = 1.1 if not is_fastener else 1.6
	body.angular_damp = 4.5 if is_fastener else 2.2
	body.collision_layer = layer_for(id)
	body.collision_mask = mask_for(id)
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.can_sleep = true
	body.continuous_cd = true
	body.physics_material_override = materials[material_kind_for(id)]

	_attach_compound_shapes(body, id, local_aabb)

	body.global_transform = home_tf
	body.reset_physics_interpolation()
	body.freeze = true
	body.body_entered.connect(_on_body_impact.bind(id, body))
	add_child(body)
	return body


func _attach_compound_shapes(body: RigidBody3D, id: StringName, local_aabb: AABB) -> void:
	var s := local_aabb.size.max(Vector3(0.006, 0.005, 0.006))
	var p := local_aabb.position
	var c := local_aabb.get_center()

	match id:
		&"board":
			# 3-box compound: flat PCB slab + Left VRM/Rear I/O housing + Top VRM heatsink
			var pcb_h := clampf(s.y * 0.28, 0.008, 0.014)
			_add_body_box(body, Vector3(c.x, p.y + pcb_h * 0.5, c.z), Vector3(s.x, pcb_h, s.z))
			var vrm_h := maxf(0.012, s.y - pcb_h)
			var left_w := clampf(s.x * 0.22, 0.036, 0.056)
			_add_body_box(body, Vector3(p.x + left_w * 0.5, p.y + pcb_h + vrm_h * 0.5, c.z - s.z * 0.10), Vector3(left_w, vrm_h, s.z * 0.62))
			var top_d := clampf(s.z * 0.16, 0.026, 0.044)
			_add_body_box(body, Vector3(c.x - s.x * 0.10, p.y + pcb_h + vrm_h * 0.45, p.z + top_d * 0.5), Vector3(s.x * 0.48, vrm_h * 0.90, top_d))
		&"cooler":
			# 3-box compound: copper baseplate + twin fin stacks preserving center fan channel
			var base_h := clampf(s.y * 0.24, 0.026, 0.042)
			_add_body_box(body, Vector3(c.x, p.y + base_h * 0.5, c.z), Vector3(s.x * 0.60, base_h, s.z * 0.65))
			var tower_h := maxf(0.040, s.y - base_h)
			var tower_d := clampf(s.z * 0.34, 0.032, 0.056)
			_add_body_box(body, Vector3(c.x, p.y + base_h + tower_h * 0.5, p.z + tower_d * 0.5), Vector3(s.x, tower_h, tower_d))
			_add_body_box(body, Vector3(c.x, p.y + base_h + tower_h * 0.5, p.z + s.z - tower_d * 0.5), Vector3(s.x, tower_h, tower_d))
		&"gpu":
			# 2-box compound: main triple-fan shroud body + rear I/O bracket lip
			var bracket_w := 0.014
			var main_w := maxf(0.06, s.x - bracket_w)
			_add_body_box(body, Vector3(p.x + bracket_w + main_w * 0.5, c.y, c.z), Vector3(main_w, s.y, s.z))
			_add_body_box(body, Vector3(p.x + bracket_w * 0.5, c.y, c.z), Vector3(bracket_w, s.y * 0.92, s.z * 0.96))
		&"driver":
			# 2-box compound: cylindrical handle body + slender metallic bit shaft (-Z)
			_add_body_box(body, Vector3(0.0, 0.0, 0.008), Vector3(0.024, 0.024, 0.096))
			_add_body_box(body, Vector3(0.0, 0.0, -0.072), Vector3(0.008, 0.008, 0.064))
		_:
			_add_body_box(body, c, s)


func _compute_local_aabb(target: Node3D, model: Node3D, fallback_size: Vector3) -> AABB:
	var inv := target.global_transform.affine_inverse()
	var meshes: Array[MeshInstance3D] = []
	_collect_visual_meshes(model, meshes)
	if meshes.is_empty():
		return AABB(-fallback_size * 0.5, fallback_size)
	var first := true
	var merged := AABB()
	for m in meshes:
		var xform := inv * m.global_transform
		var box := xform * m.get_aabb()
		if first:
			merged = box
			first = false
		else:
			merged = merged.merge(box)
	# Clamp bottom so the body collider sits flush on the ESD mat (y = 0.876) at home pose.
	var world_bottom := target.global_position.y + merged.position.y
	if world_bottom < 0.876:
		var trim := 0.876 - world_bottom
		merged.position.y += trim
		merged.size.y = maxf(0.005, merged.size.y - trim)
	return merged


func _collect_visual_meshes(node: Node3D, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh != null and node.visible:
		out.append(node)
	for child in node.get_children():
		if child is Node3D:
			_collect_visual_meshes(child, out)


func _build_fastener_and_small_part_bodies() -> void:
	screw_bodies.clear()
	small_part_bodies.clear()
	small_part_home_tfs.clear()
	_loose_screw_indices.clear()
	_loose_small_parts.clear()

	# 1. All 9 BoardScrew instances as real RigidBody3D metallic fasteners (LAYER_FASTENER)
	for i in _game.screw_instances.size():
		var screw: BoardScrew = _game.screw_instances[i]
		if not is_instance_valid(screw):
			continue
		var fid := StringName("board_screw_%02d" % (i + 1))
		var b := RigidBody3D.new()
		b.name = "ScrewBody_%02d" % (i + 1)
		b.mass = 0.0022
		b.gravity_scale = 1.0
		b.linear_damp = 1.6
		b.angular_damp = 4.8
		b.collision_layer = 0
		b.collision_mask = 0
		b.contact_monitor = true
		b.max_contacts_reported = 3
		b.continuous_cd = true
		b.freeze = true
		b.physics_material_override = materials[&"stainless_steel"]
		_add_body_box(b, Vector3.ZERO, Vector3(0.0068, 0.0072, 0.0068))
		b.global_transform = screw.global_transform
		b.body_entered.connect(_on_body_impact.bind(fid, b))
		add_child(b)
		screw_bodies[i] = b
		register_loose_fastener(fid, b)

	# 2. Small rigid hardware pieces: M.2 heatsink cover, AM5 socket cap, 2x PCIe slot covers, cooler mount kit pieces
	var tray_base := Vector3(-0.78, 0.888, 0.20)
	if _game.screw_piles.has(BoardScrew.DEFINITION_ID) and is_instance_valid(_game.screw_piles[BoardScrew.DEFINITION_ID]):
		tray_base = _game.screw_piles[BoardScrew.DEFINITION_ID].global_position + Vector3(0.0, 0.012, 0.0)
	var small_specs := {
		&"m2_cover": {"mass": 0.032, "size": Vector3(0.088, 0.008, 0.026), "mat": &"aluminum_fin", "layer": LAYER_SMALL_PART, "mask": MASK_SMALL_PART, "home": Transform3D(Basis.IDENTITY, tray_base + Vector3(0.08, 0.0, 0.0))},
		&"am5_cap": {"mass": 0.008, "size": Vector3(0.044, 0.006, 0.044), "mat": &"abs_plastic", "layer": LAYER_SMALL_PART, "mask": MASK_SMALL_PART, "home": Transform3D(Basis.IDENTITY, tray_base + Vector3(0.0, 0.0, -0.08))},
		&"pcie_cover_1": {"mass": 0.015, "size": Vector3(0.118, 0.004, 0.019), "mat": &"painted_steel", "layer": LAYER_FASTENER, "mask": MASK_FASTENER, "home": Transform3D(Basis.IDENTITY, tray_base + Vector3(-0.08, 0.0, -0.05))},
		&"pcie_cover_2": {"mass": 0.015, "size": Vector3(0.118, 0.004, 0.019), "mat": &"painted_steel", "layer": LAYER_FASTENER, "mask": MASK_FASTENER, "home": Transform3D(Basis.IDENTITY, tray_base + Vector3(-0.08, 0.0, -0.08))},
	}
	if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.controls) and is_instance_valid(_game.precision.controls.cooler_mount):
		var cm: Node3D = _game.precision.controls.cooler_mount
		for idx in cm._pieces.size():
			var kid := StringName("cooler_kit_%d" % idx)
			small_specs[kid] = {
				"mass": 0.009,
				"size": Vector3(0.016, 0.012, 0.016),
				"mat": &"stainless_steel",
				"layer": LAYER_FASTENER,
				"mask": MASK_FASTENER,
				"home": Transform3D(Basis.IDENTITY, tray_base + Vector3(0.02 * float(idx % 4), 0.0, 0.04 + 0.02 * float(idx / 4))),
			}

	for sid: StringName in small_specs:
		var sp: Dictionary = small_specs[sid]
		var sb := RigidBody3D.new()
		sb.name = "SmallPartBody_" + String(sid)
		sb.mass = float(sp.mass)
		sb.gravity_scale = 1.0
		sb.linear_damp = 1.5
		sb.angular_damp = 4.2 if int(sp.layer) == LAYER_FASTENER else 2.6
		sb.collision_layer = 0
		sb.collision_mask = 0
		sb.contact_monitor = true
		sb.max_contacts_reported = 3
		sb.continuous_cd = true
		sb.freeze = true
		sb.physics_material_override = materials[sp.mat]
		_add_body_box(sb, Vector3.ZERO, sp.size)
		sb.global_transform = sp.home
		sb.body_entered.connect(_on_body_impact.bind(sid, sb))
		add_child(sb)
		small_part_bodies[sid] = sb
		small_part_home_tfs[sid] = sp.home
		if int(sp.layer) == LAYER_FASTENER:
			register_loose_fastener(sid, sb)


func _build_magnetic_tray_area() -> void:
	var tray_center := Vector3(-0.78, 0.884, 0.20)
	if _game.screw_piles.has(BoardScrew.DEFINITION_ID) and is_instance_valid(_game.screw_piles[BoardScrew.DEFINITION_ID]):
		tray_center = _game.screw_piles[BoardScrew.DEFINITION_ID].global_position + Vector3(0.0, 0.004, 0.0)
	var tray_size := Vector3(0.094, 0.032, 0.078)
	magnetic_tray_bounds = AABB(tray_center - tray_size * 0.5, tray_size)
	magnetic_tray_area = Area3D.new()
	magnetic_tray_area.name = "MagneticPartsTrayArea"
	magnetic_tray_area.collision_layer = 0
	magnetic_tray_area.collision_mask = LAYER_FASTENER
	magnetic_tray_area.monitoring = true
	magnetic_tray_area.monitorable = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = tray_size
	cs.shape = box
	magnetic_tray_area.add_child(cs)
	magnetic_tray_area.position = tray_center
	add_child(magnetic_tray_area)


## Release a specific motherboard screw into live RigidBody3D physics (e.g., dropped inside chassis or onto bench).
func drop_board_screw(screw_index: int, world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	if not screw_bodies.has(screw_index) or screw_index < 0 or screw_index >= _game.screw_instances.size():
		return false
	var b: RigidBody3D = screw_bodies[screw_index]
	var screw: BoardScrew = _game.screw_instances[screw_index]
	if not is_instance_valid(b) or not is_instance_valid(screw):
		return false
	_loose_screw_indices[screw_index] = true
	b.collision_layer = LAYER_FASTENER
	b.collision_mask = MASK_FASTENER
	b.global_transform = world_tf
	b.reset_physics_interpolation()
	b.linear_velocity = release_vel.limit_length(1.6)
	b.angular_velocity = Vector3.ZERO
	b.freeze = not _game.is_physics_processing()
	b.sleeping = false
	screw.show()
	screw.global_transform = world_tf
	return true


func park_board_screw(screw_index: int) -> void:
	_loose_screw_indices.erase(screw_index)
	var fid := StringName("board_screw_%02d" % (screw_index + 1))
	if magnetic_attached_id == fid:
		release_magnetic_fastener(Vector3.ZERO, false)
	var b: RigidBody3D = screw_bodies.get(screw_index)
	if is_instance_valid(b):
		b.freeze = true
		b.collision_layer = 0
		b.collision_mask = 0
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
	if screw_index >= 0 and screw_index < _game.screw_instances.size():
		var screw: BoardScrew = _game.screw_instances[screw_index]
		if is_instance_valid(screw) and screw.state == BoardScrew.State.TRAY:
			screw.reset_to_tray()
			if is_instance_valid(b):
				b.global_transform = screw.global_transform


func drop_small_part(id: StringName, world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	var b: RigidBody3D = small_part_bodies.get(id)
	if not is_instance_valid(b):
		return false
	_loose_small_parts[id] = true
	var is_fast := loose_fastener_bodies.has(id)
	b.collision_layer = LAYER_FASTENER if is_fast else LAYER_SMALL_PART
	b.collision_mask = MASK_FASTENER if is_fast else MASK_SMALL_PART
	b.global_transform = world_tf
	b.reset_physics_interpolation()
	b.linear_velocity = release_vel.limit_length(1.6)
	b.angular_velocity = Vector3.ZERO
	b.freeze = not _game.is_physics_processing()
	b.sleeping = false
	return true


func park_small_part(id: StringName) -> void:
	_loose_small_parts.erase(id)
	if magnetic_attached_id == id:
		release_magnetic_fastener(Vector3.ZERO, false)
	var b: RigidBody3D = small_part_bodies.get(id)
	if is_instance_valid(b):
		b.freeze = true
		b.collision_layer = 0
		b.collision_mask = 0
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.global_transform = small_part_home_tfs.get(id, Transform3D.IDENTITY)
		b.reset_physics_interpolation()


func is_inside_magnetic_tray(world_pos: Vector3) -> bool:
	return magnetic_tray_bounds.has_point(world_pos)


func _tick_magnetic_tray_and_fasteners(delta: float) -> void:
	var live := _game.is_physics_processing()
	# Sync dropped board screws & apply magnetic tray stabilization
	var loose_indices: Array = _loose_screw_indices.keys()
	for idx_var in loose_indices:
		var idx: int = int(idx_var)
		var b: RigidBody3D = screw_bodies.get(idx)
		var fid := StringName("board_screw_%02d" % (idx + 1))
		if not is_instance_valid(b):
			_loose_screw_indices.erase(idx)
			continue
		if magnetic_attached_id == fid:
			if idx >= 0 and idx < _game.screw_instances.size() and is_instance_valid(_game.screw_instances[idx]):
				_game.screw_instances[idx].global_transform = b.global_transform
			continue
		if _is_out_of_room(b.global_position):
			out_of_bounds_recoveries += 1
			park_board_screw(idx)
			continue
		if live and is_inside_magnetic_tray(b.global_position):
			# Magnetic parts tray damps velocity rapidly and pulls fastener down gently so screws never scatter!
			var damp := clampf(1.0 - 16.0 * delta, 0.0, 1.0)
			b.linear_velocity *= damp
			b.angular_velocity *= damp
			if b.global_position.y > magnetic_tray_bounds.position.y + 0.006:
				b.linear_velocity.y = minf(b.linear_velocity.y, -0.08)
		if idx >= 0 and idx < _game.screw_instances.size() and is_instance_valid(_game.screw_instances[idx]):
			_game.screw_instances[idx].global_transform = b.global_transform

	# Sync dropped small parts (M.2 cover, AM5 cap, PCIe covers, cooler kit pieces)
	var loose_small: Array = _loose_small_parts.keys()
	for sid_var in loose_small:
		var sid: StringName = StringName(sid_var)
		var sb: RigidBody3D = small_part_bodies.get(sid)
		if not is_instance_valid(sb):
			_loose_small_parts.erase(sid)
			continue
		if magnetic_attached_id == sid:
			continue
		if _is_out_of_room(sb.global_position):
			out_of_bounds_recoveries += 1
			park_small_part(sid)
			continue
		if live and loose_fastener_bodies.has(sid) and is_inside_magnetic_tray(sb.global_position):
			var damp := clampf(1.0 - 16.0 * delta, 0.0, 1.0)
			sb.linear_velocity *= damp
			sb.angular_velocity *= damp


func _build_magnetic_bit_area() -> void:
	magnetic_bit_area = Area3D.new()
	magnetic_bit_area.name = "MagneticDriverBitArea"
	magnetic_bit_area.collision_layer = 0
	magnetic_bit_area.collision_mask = LAYER_FASTENER
	magnetic_bit_area.monitoring = true
	magnetic_bit_area.monitorable = false
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.008
	cs.shape = sph
	magnetic_bit_area.add_child(cs)
	add_child(magnetic_bit_area)


func reset_all() -> void:
	_set_psu_chassis_guide_exception(false)
	grabber.release_all(false)
	_session_pd_id = &""
	release_magnetic_fastener(Vector3.ZERO, false)
	_chassis_flip_active = false
	chassis_grabbed = false
	_chassis_grab_target = chassis_home_tf
	_last_chassis_delta = Transform3D.IDENTITY
	if is_instance_valid(chassis_body):
		chassis_body.freeze = true
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.global_transform = chassis_home_tf
		chassis_body.reset_physics_interpolation()
	sync_chassis_composite(true)

	for id: StringName in part_bodies:
		_park_body_at_home(id)
	for pid: StringName in panel_bodies:
		reattach_side_panel(pid)
	for idx: int in screw_bodies:
		park_board_screw(idx)
	for sid: StringName in small_part_bodies:
		park_small_part(sid)
	chassis_physics.reset()
	_pending_physics_unlock = true


func tidy_loose_parts(allow_in_assessment := false) -> bool:
	if not is_instance_valid(_game):
		return false
	if not allow_in_assessment and _game.is_assessment_active():
		if is_instance_valid(_game.status):
			_game.status.text = "独立考核模式不支持一键整理桌面，请手动拾取散落零件。"
		return false
	for id: StringName in part_bodies:
		if id in _game.parts and _game.installed.has(id):
			continue
		if id == &"cooler_fan" and _game.installed.has(&"cooler") and not _game.cooler_fan_removed:
			continue
		if id == &"driver" and (_game.precision.tools.driver_hand >= 0 or _game.precision.tools.driver_holstered):
			continue
		if id == &"paste" and _game.precision.controls.paste_in_hand():
			continue
		_park_body_at_home(id)
	for idx: int in _loose_screw_indices.keys():
		park_board_screw(idx)
	for sid: StringName in _loose_small_parts.keys():
		park_small_part(sid)
	_game.refresh_parts()
	if is_instance_valid(_game.status):
		_game.status.text = "桌面上散落的零件与工具已整理回防静电垫。"
	return true


func _park_body_at_home(id: StringName) -> void:
	var body: RigidBody3D = part_bodies.get(id)
	if not is_instance_valid(body):
		return
	var home_tf: Transform3D = part_home_tfs.get(id, Transform3D.IDENTITY)
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.collision_layer = layer_for(id)
	body.collision_mask = mask_for(id)
	body.global_transform = home_tf
	body.reset_physics_interpolation()
	_sync_visual_from_body(id, body, true)
	if _game.is_physics_processing():
		body.freeze = false
		body.sleeping = true


func chassis_touches_workbench() -> bool:
	return is_instance_valid(chassis_body) and chassis_body.get_colliding_bodies().has(_env_bodies[&"bench"])


func chassis_quick_flip_active() -> bool:
	return _chassis_flip_active


func request_chassis_posture(target_posture: int, instant := false) -> void:
	if not is_instance_valid(chassis_body):
		return
	chassis_quick_flip_requested.emit()
	var target_delta: Transform3D = _game.chassis_posture_delta(target_posture)
	var target_tf := target_delta * chassis_home_tf
	if instant or not _game.is_physics_processing():
		_chassis_flip_active = false
		chassis_body.freeze = true
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.global_transform = target_tf
		chassis_body.reset_physics_interpolation()
		sync_chassis_composite(true)
		if _game.is_physics_processing():
			chassis_body.freeze = false
			chassis_body.sleeping = true
		return
	# Live gameplay: smoothly lift + rotate the 7.7 kg chassis, then drop under real gravity!
	_chassis_flip_start = chassis_body.global_transform
	_chassis_flip_end = target_tf
	_chassis_flip_elapsed = 0.0
	_chassis_flip_active = true
	chassis_body.freeze = true
	chassis_body.linear_velocity = Vector3.ZERO
	chassis_body.angular_velocity = Vector3.ZERO


func begin_chassis_drag() -> bool:
	if not is_instance_valid(chassis_body) or _game.powered:
		return false
	_chassis_flip_active = false
	chassis_grabbed = true
	_chassis_grab_target = chassis_body.global_transform
	grabber.begin_grab(&"chassis", chassis_body, _chassis_grab_target, _game.is_physics_processing())
	manual_chassis_pickup.emit()
	return true


func move_chassis_drag(world_origin: Vector3, yaw_rad := 0.0, snap_immediate := false) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	var rot := _chassis_grab_target.basis
	if absf(yaw_rad) > 0.0001:
		rot = Basis(Vector3.UP, yaw_rad) * rot
	_chassis_grab_target = Transform3D(rot.orthonormalized(), world_origin)
	grabber.set_target(&"chassis", _chassis_grab_target)
	if snap_immediate or not _game.is_physics_processing():
		chassis_body.global_transform = _chassis_grab_target
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.reset_physics_interpolation()
		sync_chassis_composite(true)


func set_chassis_drag_pose(target_tf: Transform3D, snap_immediate := false) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	_chassis_grab_target = Transform3D(target_tf.basis.orthonormalized(), target_tf.origin)
	grabber.set_target(&"chassis", _chassis_grab_target)
	if snap_immediate or not _game.is_physics_processing():
		chassis_body.global_transform = _chassis_grab_target
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.reset_physics_interpolation()
		sync_chassis_composite(true)


func rotate_chassis_drag(delta_basis: Basis) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	_chassis_grab_target.basis = (delta_basis * _chassis_grab_target.basis).orthonormalized()
	grabber.set_target(&"chassis", _chassis_grab_target)
	if not _game.is_physics_processing():
		chassis_body.global_transform = _chassis_grab_target
		sync_chassis_composite(true)


func get_chassis_drag_target() -> Transform3D:
	return _chassis_grab_target


func release_chassis_drag(release_vel := Vector3.ZERO) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	chassis_grabbed = false
	grabber.release_grab(&"chassis", release_vel, _game.is_physics_processing())
	sync_chassis_composite(true)
	manual_chassis_release.emit()


func begin_pd_grab(id: StringName, target_tf: Transform3D) -> bool:
	var body: RigidBody3D = chassis_body if id == &"chassis" else part_bodies.get(id, loose_fastener_bodies.get(id, null))
	if not is_instance_valid(body):
		return false
	if id == &"chassis":
		chassis_grabbed = true
		_chassis_grab_target = target_tf
	else:
		body.collision_layer = layer_for(id)
		body.collision_mask = mask_for(id)
	grabber.begin_grab(id, body, target_tf, _game.is_physics_processing())
	return true


func set_pd_grab_target(id: StringName, target_tf: Transform3D, manual_press_n := 0.0) -> void:
	if id == &"chassis":
		_chassis_grab_target = Transform3D(target_tf.basis.orthonormalized(), target_tf.origin)
	grabber.set_target(id, target_tf, manual_press_n)


func release_pd_grab(id: StringName, release_vel := Vector3.ZERO) -> void:
	if id == &"chassis":
		chassis_grabbed = false
	grabber.release_grab(id, release_vel, _game.is_physics_processing())


func raycast_chassis_hit(ray_origin: Vector3, ray_dir: Vector3, max_dist := 4.0) -> Dictionary:
	if not is_instance_valid(chassis_body):
		return {}
	var space := get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir.normalized() * max_dist, LAYER_CHASSIS)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.get("collider") == chassis_body:
			return hit
	# Fallback AABB hit when physics_process is disabled in headless tests
	var geom := _game.chassis_node.get_node_or_null(^"Geometry") as MeshInstance3D
	if geom != null:
		var world_aabb := geom.global_transform * geom.get_aabb()
		var hit_pos = world_aabb.intersects_ray(ray_origin, ray_dir.normalized())
		if hit_pos is Vector3:
			return {"position": hit_pos, "collider": chassis_body}
	return {}


func register_loose_fastener(id: StringName, body: RigidBody3D) -> void:
	if is_instance_valid(body):
		loose_fastener_bodies[id] = body


func unregister_loose_fastener(id: StringName) -> void:
	if magnetic_attached_id == id:
		release_magnetic_fastener(Vector3.ZERO, false)
	loose_fastener_bodies.erase(id)


func try_magnetic_pickup_near(tip_pos: Vector3, radius := 0.012) -> StringName:
	if magnetic_attached_id != &"":
		return magnetic_attached_id
	if Time.get_ticks_msec() < _magnetic_cooldown_ms:
		return &""
	var best_id: StringName = &""
	var best_body: RigidBody3D = null
	var best_dist := radius
	# Check loose fasteners (standoff + P3 rigid screws/fasteners)
	var candidates: Dictionary = loose_fastener_bodies.duplicate()
	if part_bodies.has(&"standoff") and not _game.installed.has(&"standoff") and not _is_body_held_or_mounted(&"standoff"):
		candidates[&"standoff"] = part_bodies[&"standoff"]
	for fid: StringName in candidates:
		var fb: RigidBody3D = candidates[fid]
		if not is_instance_valid(fb) or fb.collision_layer == 0:
			continue
		var d := fb.global_position.distance_to(tip_pos)
		if d < best_dist:
			best_dist = d
			best_id = fid
			best_body = fb
	if best_body == null:
		return &""
	magnetic_attached_id = best_id
	magnetic_attached_body = best_body
	best_body.freeze = true
	best_body.collision_layer = 0
	best_body.collision_mask = 0
	best_body.linear_velocity = Vector3.ZERO
	best_body.angular_velocity = Vector3.ZERO
	if is_instance_valid(_game.feedback) and _game.feedback.has_method(&"play_click"):
		_game.feedback.play_click(1.32, 0.24)
	return best_id


func release_magnetic_fastener(release_vel := Vector3.ZERO, cooldown := true) -> void:
	if magnetic_attached_id == &"":
		return
	var fid := magnetic_attached_id
	var fb := magnetic_attached_body
	magnetic_attached_id = &""
	magnetic_attached_body = null
	if cooldown:
		_magnetic_cooldown_ms = Time.get_ticks_msec() + 350
	if is_instance_valid(fb):
		fb.collision_layer = LAYER_FASTENER
		fb.collision_mask = MASK_FASTENER
		fb.freeze = not _game.is_physics_processing()
		fb.sleeping = false
		fb.linear_velocity = release_vel.limit_length(1.2)
		fb.angular_velocity = Vector3.ZERO
		if part_bodies.has(fid):
			_sync_visual_from_body(fid, fb, true)


func _tick_magnetic_bit() -> void:
	if not is_instance_valid(magnetic_bit_area) or not is_instance_valid(_game.precision) or not is_instance_valid(_game.precision.tools):
		return
	var tools: Node3D = _game.precision.tools
	if not is_instance_valid(tools.driver):
		return
	var tip_tf: Transform3D = tools.driver.global_transform.translated_local(Fasteners.DRIVER_TIP_OFFSET)
	magnetic_bit_area.global_transform = tip_tf
	var driver_held: bool = tools.driver_hand >= 0
	if not driver_held:
		if magnetic_attached_id != &"":
			release_magnetic_fastener(Vector3.ZERO, false)
		return
	if magnetic_attached_id != &"" and is_instance_valid(magnetic_attached_body):
		magnetic_attached_body.global_transform = tip_tf
		if part_bodies.has(magnetic_attached_id):
			_sync_visual_from_body(magnetic_attached_id, magnetic_attached_body, false)
	elif not tools.held_screws.has(tools.driver_hand):
		try_magnetic_pickup_near(tip_tf.origin, 0.014)


## Drop a held hardware part into real gravity at its exact current visual model world transform.
func drop_part(id: StringName, model_world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	if id == &"psu":
		_set_psu_chassis_guide_exception(false)
	var body: RigidBody3D = part_bodies.get(id)
	if not is_instance_valid(body) or not _game.source_nodes.has(id):
		return false
	var model_local: Transform3D = _game.source_nodes[id].model.transform
	var target_world_tf := model_world_tf * model_local.affine_inverse()
	# Keep drop center cleanly above the table surface if released directly over the desk.
	if absf(target_world_tf.origin.x) < 1.05 and absf(target_world_tf.origin.z) < 0.50:
		target_world_tf.origin.y = maxf(target_world_tf.origin.y, 0.895)
	body.collision_layer = layer_for(id)
	body.collision_mask = mask_for(id)
	body.global_transform = target_world_tf
	body.reset_physics_interpolation()
	body.linear_velocity = release_vel.limit_length(1.6)
	body.angular_velocity = Vector3.ZERO
	body.freeze = not _game.is_physics_processing()
	body.sleeping = false
	_sync_visual_from_body(id, body, true)
	return true


## Drop the electric screwdriver into real gravity at its current world transform.
func drop_driver(world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	var body: RigidBody3D = part_bodies.get(&"driver")
	if not is_instance_valid(body):
		return false
	var tf := world_tf
	if absf(tf.origin.x) < 1.05 and absf(tf.origin.z) < 0.50:
		tf.origin.y = maxf(tf.origin.y, 0.905)
	body.collision_layer = layer_for(&"driver")
	body.collision_mask = mask_for(&"driver")
	body.global_transform = tf
	body.reset_physics_interpolation()
	body.linear_velocity = release_vel.limit_length(1.4)
	body.angular_velocity = Vector3.ZERO
	body.freeze = not _game.is_physics_processing()
	body.sleeping = false
	_sync_visual_from_body(&"driver", body, true)
	return true


## Drop unfastened parts out of a flipped chassis under real gravity.
func drop_slipped_parts(slipped_ids: Array, slot_world_tfs: Dictionary) -> void:
	for raw_id in slipped_ids:
		var pid: StringName = StringName(raw_id)
		if not part_bodies.has(pid):
			continue
		if _game.is_physics_processing() and slot_world_tfs.has(pid):
			var start_tf: Transform3D = slot_world_tfs[pid]
			start_tf.origin += Vector3(-0.04, 0.02, 0.04)
			drop_part(pid, start_tf, Vector3(-0.18, -0.35, 0.14))
		else:
			_park_body_at_home(pid)


func set_part_kinematic(id: StringName, kinematic: bool, disable_collision := false) -> void:
	var body: RigidBody3D = part_bodies.get(id)
	if not is_instance_valid(body):
		return
	body.freeze = kinematic
	if disable_collision:
		body.collision_layer = 0
		body.collision_mask = 0
	else:
		body.collision_layer = layer_for(id)
		body.collision_mask = mask_for(id)
	if not kinematic:
		body.sleeping = false


func _is_out_of_room(pos: Vector3) -> bool:
	return pos.y < ROOM_MIN_Y or absf(pos.x) > ROOM_MAX_XZ or absf(pos.z) > ROOM_MAX_XZ


func _set_psu_chassis_guide_exception(enabled: bool) -> void:
	if enabled == _psu_chassis_guide_exception:
		return
	var psu: RigidBody3D = part_bodies.get(&"psu")
	if not is_instance_valid(psu) or not is_instance_valid(chassis_body):
		return
	# The precise sweep already handles real contact through the rear opening.
	# The coarser PD proxy must not also push the guide's receiver away. Keep
	# all other physics pairs and the authoritative part sweep unchanged.
	if enabled:
		psu.add_collision_exception_with(chassis_body)
	else:
		psu.remove_collision_exception_with(chassis_body)
	_psu_chassis_guide_exception = enabled


func tick(delta: float) -> void:
	if not is_instance_valid(_game) or not is_instance_valid(chassis_body):
		return
	if _pending_physics_unlock and _game.is_physics_processing():
		_pending_physics_unlock = false
		chassis_body.freeze = false
		chassis_body.sleeping = true
		for id: StringName in part_bodies:
			var b: RigidBody3D = part_bodies[id]
			if not _is_body_held_or_mounted(id):
				b.freeze = false
				b.sleeping = true

	# 1. Step smooth physical chassis flip -> release into real gravity at the end of the arc
	if _chassis_flip_active:
		_chassis_flip_elapsed += delta
		var t := clampf(_chassis_flip_elapsed / FLIP_DURATION, 0.0, 1.0)
		var smooth := smoothstep(0.0, 1.0, t)
		var lift := sin(smooth * PI) * FLIP_LIFT_Y + (1.0 - smooth) * FLIP_DROP_GAP
		var target_with_drop := _chassis_flip_end.translated(Vector3.UP * FLIP_DROP_GAP)
		var posed := _chassis_flip_start.interpolate_with(target_with_drop, smooth)
		posed.origin.y += lift
		chassis_body.global_transform = posed
		if t >= 1.0:
			_chassis_flip_active = false
			chassis_body.global_transform = target_with_drop
			chassis_body.freeze = false
			chassis_body.sleeping = false
			chassis_body.linear_velocity = Vector3(0.0, -0.15, 0.0)
			chassis_body.angular_velocity = Vector3.ZERO

	# 1b. Sync active PrecisionSession held part into live PD physics so carried parts genuinely push loose props!
	var held_pid: StringName = _game.precision.part_id if is_instance_valid(_game.precision) else &""
	_set_psu_chassis_guide_exception(
		held_pid == &"psu" and _game.is_physics_processing() and not _game.powered
		and not chassis_grabbed and _game.precision_xr == null
		and _game.precision_desktop.is_guiding_psu_into_chassis()
	)
	if _game.is_physics_processing() and held_pid != &"" and part_bodies.has(held_pid) and is_instance_valid(_game.precision.item) and _game.source_nodes.has(held_pid):
		var model_local: Transform3D = _game.source_nodes[held_pid].model.transform
		var body_goal: Transform3D = _game.precision.item.global_transform * model_local.affine_inverse()
		if _session_pd_id != held_pid:
			if _session_pd_id != &"":
				grabber.release_grab(_session_pd_id, Vector3.ZERO, false)
			_session_pd_id = held_pid
			var pb: RigidBody3D = part_bodies[held_pid]
			pb.collision_layer = layer_for(held_pid)
			pb.collision_mask = mask_for(held_pid)
			pb.global_transform = body_goal
			pb.reset_physics_interpolation()
			grabber.begin_grab(held_pid, pb, body_goal, true)
		else:
			var press_n: float = _game.precision_desktop.grab_press_force_n if is_instance_valid(_game.precision_desktop) else 0.0
			grabber.set_target(held_pid, body_goal, press_n)
	elif _session_pd_id != &"":
		grabber.release_grab(_session_pd_id, Vector3.ZERO, false)
		_session_pd_id = &""

	# 1c. Step all active PD velocity-driven grabs (chassis, carried parts, direct PD grabs)
	grabber.step_all(delta, _game.is_physics_processing())

	# 1d. Update magnetic screwdriver tip area, magnetic parts tray & dropped fasteners/small parts
	_tick_magnetic_bit()
	_tick_magnetic_tray_and_fasteners(delta)

	# 1e. P2: Dynamic chassis mass/CoM, PCIe slot cover collider sync, real-time posture inference & continuous gravity/shock slip
	if is_instance_valid(pcie_cover_collider):
		pcie_cover_collider.disabled = _game.gpu_covers_removed or _game.installed.has(&"gpu")
	chassis_physics.tick(delta, _game.is_physics_processing())

	# 1f. P4: Verlet cable gravity sag, external cord elastic pullback & over-stretch unplug
	if _game.is_physics_processing() and is_instance_valid(_game.physical_cables) and _game.physical_cables.has_method(&"tick_cable_physics"):
		_game.physical_cables.tick_cable_physics(delta, chassis_body)

	# Room-bounds anti-tunneling protection for chassis (active in all modes including assessment)
	if not chassis_grabbed and _is_out_of_room(chassis_body.global_position):
		out_of_bounds_recoveries += 1
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.global_transform = chassis_home_tf
		chassis_body.reset_physics_interpolation()
		chassis_body.sleeping = true

	# 2. Sync unified chassis visual + all mounted interior components rigidly with chassis_body
	sync_chassis_composite(false)

	# 3. Sync every loose RigidBody3D part & tool to its visual node (floor stays pickable; only out-of-room recovers)
	for id: StringName in part_bodies:
		var body: RigidBody3D = part_bodies[id]
		if not is_instance_valid(body):
			continue
		if magnetic_attached_id == id:
			continue
		if grabber.is_grabbed(id):
			if id != _session_pd_id:
				_sync_visual_from_body(id, body, false)
			continue
		if _is_body_held_or_mounted(id):
			if not body.freeze:
				body.freeze = true
			if id in _game.parts and _game.installed.has(id):
				body.collision_layer = 0
				body.collision_mask = 0
			continue
		if body.collision_layer == 0:
			body.collision_layer = layer_for(id)
			body.collision_mask = mask_for(id)
		if body.freeze and _game.is_physics_processing():
			body.freeze = false
		if _is_out_of_room(body.global_position):
			out_of_bounds_recoveries += 1
			_park_body_at_home(id)
			continue
		_sync_visual_from_body(id, body, false)


func sync_chassis_composite(force := false) -> void:
	if not is_instance_valid(chassis_body) or not is_instance_valid(_game):
		return
	var delta_tf := chassis_body.global_transform * chassis_home_inv
	if not force and delta_tf.is_equal_approx(_last_chassis_delta):
		return
	_last_chassis_delta = delta_tf
	if is_instance_valid(_game.chassis_node):
		_game.chassis_node.transform = delta_tf * _game.chassis_base_transform
	if is_instance_valid(_game.chassis_interior):
		_game.chassis_interior.transform = delta_tf
	if is_instance_valid(_game.delivery_panels):
		_game.delivery_panels.transform = delta_tf
	# Keep mounted center NF-A15 fan locked to the cooler tower inside the chassis
	if is_instance_valid(_game.cooler_center_fan) and _game.installed.has(&"cooler") and not _game.cooler_fan_removed:
		if not is_instance_valid(_game.precision) or not _game.precision.controls.cooler_fan_held():
			_game.cooler_center_fan.global_transform = _game.slot_nodes[&"cooler"].model.global_transform
	# Keep seated/fastened motherboard screws riding with their screw holes
	for hole_idx: int in _game.occupied_screw_holes:
		var screw: BoardScrew = _game.occupied_screw_holes[hole_idx]
		if not is_instance_valid(screw):
			continue
		var hole: Node3D = _game.screw_targets[hole_idx]
		if is_instance_valid(hole):
			var lift := 0.0 if screw.state == BoardScrew.State.FASTENED else BoardScrew.SEATED_LIFT.y
			screw.global_transform = Transform3D(hole.global_basis, hole.to_global(Vector3.UP * lift))
	# Refresh external cables & collision layer whenever the chassis shifts
	if is_instance_valid(_game.physical_cables):
		_game.physical_cables.refresh()
	if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.collision):
		_game.precision.collision.sync()


func _is_body_held_or_mounted(id: StringName) -> bool:
	if not is_instance_valid(_game) or not is_instance_valid(_game.precision):
		return true
	if id == &"driver":
		return _game.precision.tools.driver_hand >= 0 or _game.precision.tools.driver_holstered
	if id == &"paste":
		return _game.precision.controls.paste_in_hand()
	if id == &"cooler_fan":
		return (_game.installed.has(&"cooler") and not _game.cooler_fan_removed) or _game.precision.controls.cooler_fan_held()
	if _game.installed.has(id):
		return true
	if _game.precision.part_id == id:
		return true
	if id in [&"ram_a", &"ram_b"] and _game.precision.dimm.desktop_active():
		return true
	return false


func _sync_visual_from_body(id: StringName, body: RigidBody3D, reset_interp := false) -> void:
	var visual_node: Node3D = null
	if id == &"driver":
		if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.tools):
			visual_node = _game.precision.tools.driver
	elif id == &"paste":
		if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.controls):
			visual_node = _game.precision.controls.paste_tool
	elif id == &"cooler_fan":
		if is_instance_valid(_game.cooler_center_fan):
			visual_node = _game.cooler_center_fan
	elif _game.source_nodes.has(id):
		visual_node = _game.source_nodes[id].target
	if is_instance_valid(visual_node):
		visual_node.global_transform = body.global_transform
		if reset_interp:
			visual_node.reset_physics_interpolation()


func _part_display_label(id: StringName) -> String:
	if id == &"chassis":
		return "Fractal North 机箱"
	if id == &"glass_panel":
		return "钢化玻璃侧板"
	if id == &"cable_panel":
		return "背线钢侧板"
	if _game != null and _game.parts.has(id):
		return str(_game.parts[id].label)
	return String(id)


## P4: Graded impulse telemetry (J = m * dv): Light (<0.45) / Moderate (0.45..1.6) / Heavy (>1.6 m/s).
## Never bricks or locks the build; heavy impacts log into PCMachine.handling_incidents for assessment feedback.
func report_impact_event(id: StringName, body: RigidBody3D, speed: float) -> Dictionary:
	var mass_kg := body.mass if is_instance_valid(body) else 0.15
	var impulse := mass_kg * speed
	var severity: StringName = &"light"
	if speed >= IMPACT_TIER_HEAVY:
		severity = &"heavy"
	elif speed >= IMPACT_TIER_LIGHT:
		severity = &"moderate"

	var mat_kind := &"tempered_glass" if id == &"glass_panel" else material_kind_for(id)
	var pos := body.global_position if is_instance_valid(body) else Vector3.ZERO
	if is_instance_valid(_game.feedback):
		if _game.feedback.has_method(&"play_impact"):
			_game.feedback.play_impact(pos, mat_kind, speed, mass_kg)
		elif _game.feedback.has_method(&"play_click"):
			_game.feedback.play_click(0.85, clampf(speed * 0.4, 0.12, 0.85))

	if is_instance_valid(_game.precision_desktop) and _game.precision_desktop.orbit != null:
		if severity == &"heavy":
			_game.precision_desktop.orbit.add_shake(clampf(0.32 + mass_kg * 0.08, 0.35, 0.85))
		elif severity == &"moderate" and mass_kg >= 0.45:
			_game.precision_desktop.orbit.add_shake(clampf(0.12 + mass_kg * 0.03, 0.12, 0.30))

	var label := _part_display_label(id)
	if severity == &"heavy":
		if _game.machine != null:
			_game.machine.record_handling_incident(id, label, speed, impulse, &"heavy")
		if is_instance_valid(_game.status):
			_game.status.text = "注意：%s 重摔冲击（%.2f m/s），已记入规范搬运记录（不影响继续装机）。" % [label, speed]
	elif severity == &"moderate" and mass_kg >= 0.45 and is_instance_valid(_game.status):
		_game.status.text = "%s 落地冲击较大（%.2f m/s），建议轻拿轻放。" % [label, speed]

	return {
		"id": id,
		"speed": speed,
		"mass": mass_kg,
		"impulse": impulse,
		"severity": severity,
		"material": mat_kind,
	}


func _on_body_impact(_other: Node, id: StringName, body: RigidBody3D) -> void:
	if not is_instance_valid(_game) or not _game.is_physics_processing():
		return
	var speed := body.linear_velocity.length()
	if speed < IMPACT_SPEED_MIN:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_impact_ms.get(id, 0)) < IMPACT_COOLDOWN_MS:
		return
	_last_impact_ms[id] = now
	report_impact_event(id, body, speed)
