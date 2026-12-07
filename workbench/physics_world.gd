extends Node3D
## Unified Godot 3D RigidBody physics world for the workbench, chassis assembly,
## loose PC components, and hand tools.
## Uses standard Physics Layer 1 (completely isolated from PrecisionCollision's Layer 1 << 23)
## so real gravity, tabletop collisions, weighted chassis drops, and loose-part falls work
## seamlessly alongside precision millimeter assembly collision.

const PCMachine := preload("res://core/pc_machine.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")

const PHYSICS_LAYER := 1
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
const FLIP_DURATION := 0.36
const FLIP_LIFT_Y := 0.14
const FLIP_DROP_GAP := 0.022
const IMPACT_SPEED_MIN := 0.32
const IMPACT_COOLDOWN_MS := 140

var _game: Node3D
var _env_body: StaticBody3D
var chassis_body: RigidBody3D
var chassis_home_tf := Transform3D.IDENTITY
var chassis_home_inv := Transform3D.IDENTITY
var chassis_grabbed := false

var part_bodies: Dictionary[StringName, RigidBody3D] = {}
var part_home_tfs: Dictionary[StringName, Transform3D] = {}
var _last_impact_ms: Dictionary[StringName, int] = {}

var _chassis_flip_active := false
var _chassis_flip_elapsed := 0.0
var _chassis_flip_start := Transform3D.IDENTITY
var _chassis_flip_end := Transform3D.IDENTITY
var _last_chassis_delta := Transform3D.IDENTITY
var _pending_physics_unlock := false


func setup(game: Node3D) -> void:
	_game = game
	name = "PhysicsWorld"
	_build_environment_colliders()
	_build_chassis_body()
	_build_part_and_tool_bodies()
	reset_all()


func _build_environment_colliders() -> void:
	_env_body = StaticBody3D.new()
	_env_body.name = "WorkbenchEnvironmentStatic"
	_env_body.collision_layer = PHYSICS_LAYER
	_env_body.collision_mask = PHYSICS_LAYER
	var mat := PhysicsMaterial.new()
	mat.friction = 0.84
	mat.bounce = 0.05
	_env_body.physics_material_override = mat
	add_child(_env_body)

	# Thick 0.20 m solid colliders prevent any high-speed RigidBody3D tunneling while keeping exact top surfaces!
	# 1. ESD Anti-Static Mat zone (exact top surface y = 0.876)
	_add_static_box(_env_body, Vector3(-0.49, 0.776, 0.01), Vector3(0.96, 0.20, 0.70))
	# 2. Chassis Service Bed & Right Workbench Surface (exact top surface y = 0.874)
	_add_static_box(_env_body, Vector3(0.41, 0.774, 0.0), Vector3(0.86, 0.20, 0.88))
	# 3. Main Workbench Table Slab underneath (exact top surface y = 0.870)
	_add_static_box(_env_body, Vector3(-0.08, 0.770, 0.0), Vector3(2.04, 0.20, 0.96))
	# 4. Workshop Room Floor (exact top surface y = 0.0)
	_add_static_box(_env_body, Vector3(0.0, -0.10, 0.0), Vector3(6.0, 0.20, 6.0))


func _add_static_box(parent: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	parent.add_child(cs)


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
	chassis_body.linear_damp = 1.6
	chassis_body.angular_damp = 2.8
	chassis_body.collision_layer = PHYSICS_LAYER
	chassis_body.collision_mask = PHYSICS_LAYER
	chassis_body.contact_monitor = true
	chassis_body.max_contacts_reported = 4
	chassis_body.can_sleep = true
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.80
	pmat.bounce = 0.04
	chassis_body.physics_material_override = pmat

	# True hollow 5-wall compound collider so the +Y open glass-side interior accepts dropped tools & parts!
	var s := bounds.size.max(Vector3(0.10, 0.10, 0.10))
	var hs := s * 0.5
	var back_t := 0.024
	var wall_t := 0.020
	var front_t := 0.034
	# Back motherboard-tray wall (bottom face when FLAT_BOARD)
	_add_body_box(chassis_body, Vector3(0.0, -hs.y + back_t * 0.5, 0.0), Vector3(s.x, back_t, s.z))
	# Top panel wall (-Z)
	_add_body_box(chassis_body, Vector3(0.0, 0.0, -hs.z + wall_t * 0.5), Vector3(s.x, s.y, wall_t))
	# Bottom floor + feet wall (+Z)
	_add_body_box(chassis_body, Vector3(0.0, 0.0, hs.z - wall_t * 0.5), Vector3(s.x, s.y, wall_t))
	# Rear I/O panel wall (-X)
	_add_body_box(chassis_body, Vector3(-hs.x + wall_t * 0.5, 0.0, 0.0), Vector3(wall_t, s.y, s.z))
	# Front walnut-slat bezel wall (+X)
	_add_body_box(chassis_body, Vector3(hs.x - front_t * 0.5, 0.0, 0.0), Vector3(front_t, s.y, s.z))
	chassis_body.global_transform = chassis_home_tf
	chassis_body.body_entered.connect(_on_body_impact.bind(&"chassis", chassis_body))
	add_child(chassis_body)


func _add_body_box(parent: CollisionObject3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	parent.add_child(cs)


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

	# 3. Electric screwdriver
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
	body.linear_damp = 1.2
	body.angular_damp = 2.4
	body.collision_layer = PHYSICS_LAYER
	body.collision_mask = PHYSICS_LAYER
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.can_sleep = true
	body.continuous_cd = true
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.78
	pmat.bounce = 0.06
	body.physics_material_override = pmat

	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = local_aabb.size.max(Vector3(0.008, 0.005, 0.008))
	cs.shape = box
	cs.position = local_aabb.get_center()
	body.add_child(cs)
	body.global_transform = home_tf
	body.freeze = true
	body.body_entered.connect(_on_body_impact.bind(id, body))
	add_child(body)
	return body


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


func reset_all() -> void:
	_chassis_flip_active = false
	chassis_grabbed = false
	_last_chassis_delta = Transform3D.IDENTITY
	if is_instance_valid(chassis_body):
		chassis_body.freeze = true
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.global_transform = chassis_home_tf
	sync_chassis_composite(true)

	for id: StringName in part_bodies:
		_park_body_at_home(id)
	_pending_physics_unlock = true


func tidy_loose_parts() -> void:
	if not is_instance_valid(_game):
		return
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
	_game.refresh_parts()
	if is_instance_valid(_game.status):
		_game.status.text = "桌面上散落的零件与工具已整理回防静电垫。"


func _park_body_at_home(id: StringName) -> void:
	var body: RigidBody3D = part_bodies.get(id)
	if not is_instance_valid(body):
		return
	var home_tf: Transform3D = part_home_tfs.get(id, Transform3D.IDENTITY)
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.collision_layer = PHYSICS_LAYER
	body.collision_mask = PHYSICS_LAYER
	body.global_transform = home_tf
	_sync_visual_from_body(id, body)
	if _game.is_physics_processing():
		body.freeze = false
		body.sleeping = true


func request_chassis_posture(target_posture: int, instant := false) -> void:
	if not is_instance_valid(chassis_body):
		return
	var target_delta: Transform3D = _game.chassis_posture_delta(target_posture)
	var target_tf := target_delta * chassis_home_tf
	if instant or not _game.is_physics_processing():
		_chassis_flip_active = false
		chassis_body.freeze = true
		chassis_body.linear_velocity = Vector3.ZERO
		chassis_body.angular_velocity = Vector3.ZERO
		chassis_body.global_transform = target_tf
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
	chassis_body.freeze = true
	chassis_body.linear_velocity = Vector3.ZERO
	chassis_body.angular_velocity = Vector3.ZERO
	return true


func move_chassis_drag(world_origin: Vector3, yaw_rad := 0.0) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	var cur := chassis_body.global_transform
	var rot := cur.basis
	if absf(yaw_rad) > 0.0001:
		rot = Basis(Vector3.UP, yaw_rad) * rot
	chassis_body.global_transform = Transform3D(rot.orthonormalized(), world_origin)
	sync_chassis_composite(true)


func release_chassis_drag(release_vel := Vector3.ZERO) -> void:
	if not chassis_grabbed or not is_instance_valid(chassis_body):
		return
	chassis_grabbed = false
	if _game.is_physics_processing():
		chassis_body.freeze = false
		chassis_body.sleeping = false
		chassis_body.linear_velocity = release_vel.limit_length(1.2)
	sync_chassis_composite(true)


## Drop a held hardware part into real gravity at its exact current visual model world transform.
func drop_part(id: StringName, model_world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	var body: RigidBody3D = part_bodies.get(id)
	if not is_instance_valid(body) or not _game.source_nodes.has(id):
		return false
	var model_local: Transform3D = _game.source_nodes[id].model.transform
	var target_world_tf := model_world_tf * model_local.affine_inverse()
	# Keep drop center cleanly above the table surface so it never spawns penetrating the mat.
	target_world_tf.origin.y = maxf(target_world_tf.origin.y, 0.895)
	body.collision_layer = PHYSICS_LAYER
	body.collision_mask = PHYSICS_LAYER
	body.global_transform = target_world_tf
	body.linear_velocity = release_vel.limit_length(1.6)
	body.angular_velocity = Vector3.ZERO
	body.freeze = not _game.is_physics_processing()
	body.sleeping = false
	_sync_visual_from_body(id, body)
	return true


## Drop the electric screwdriver into real gravity at its current world transform.
func drop_driver(world_tf: Transform3D, release_vel := Vector3.ZERO) -> bool:
	var body: RigidBody3D = part_bodies.get(&"driver")
	if not is_instance_valid(body):
		return false
	var tf := world_tf
	tf.origin.y = maxf(tf.origin.y, 0.905)
	body.collision_layer = PHYSICS_LAYER
	body.collision_mask = PHYSICS_LAYER
	body.global_transform = tf
	body.linear_velocity = release_vel.limit_length(1.4)
	body.angular_velocity = Vector3.ZERO
	body.freeze = not _game.is_physics_processing()
	body.sleeping = false
	_sync_visual_from_body(&"driver", body)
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
		body.collision_layer = PHYSICS_LAYER
		body.collision_mask = PHYSICS_LAYER
	if not kinematic:
		body.sleeping = false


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

	# 2. Sync unified chassis visual + all mounted interior components rigidly with chassis_body
	sync_chassis_composite(false)

	# 3. Sync every loose RigidBody3D part & tool to its visual node (with room-bounds safety)
	for id: StringName in part_bodies:
		var body: RigidBody3D = part_bodies[id]
		if not is_instance_valid(body):
			continue
		if _is_body_held_or_mounted(id):
			if not body.freeze:
				body.freeze = true
			if id in _game.parts and _game.installed.has(id):
				body.collision_layer = 0
				body.collision_mask = 0
			continue
		if body.collision_layer == 0:
			body.collision_layer = PHYSICS_LAYER
			body.collision_mask = PHYSICS_LAYER
		if body.freeze and _game.is_physics_processing():
			body.freeze = false
		# Safety recovery if knocked far out of workshop room bounds
		var p := body.global_position
		if p.y < -0.45 or absf(p.x) > 2.4 or absf(p.z) > 2.4:
			_park_body_at_home(id)
			continue
		_sync_visual_from_body(id, body)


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


func _sync_visual_from_body(id: StringName, body: RigidBody3D) -> void:
	if id == &"driver":
		if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.tools):
			_game.precision.tools.driver.global_transform = body.global_transform
		return
	if id == &"paste":
		if is_instance_valid(_game.precision) and is_instance_valid(_game.precision.controls):
			_game.precision.controls.paste_tool.global_transform = body.global_transform
		return
	if id == &"cooler_fan":
		if is_instance_valid(_game.cooler_center_fan):
			_game.cooler_center_fan.global_transform = body.global_transform
		return
	if _game.source_nodes.has(id):
		var target_node: Node3D = _game.source_nodes[id].target
		if is_instance_valid(target_node):
			target_node.global_transform = body.global_transform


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
	if is_instance_valid(_game.feedback) and _game.feedback.has_method(&"play_click"):
		var strength := clampf((speed - IMPACT_SPEED_MIN) * 0.45, 0.12, 0.75)
		var pitch := 0.55 if id == &"chassis" else (0.72 if body.mass >= 0.9 else 1.05)
		_game.feedback.play_click(pitch, strength)
