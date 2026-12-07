extends RefCounted
## P2 Chassis Physics Subsystem:
## 1) Dynamic total mass & custom center-of-mass recomputation from all mounted hardware & panels
## 2) Real-time chassis posture inference from RigidBody3D world orientation (no quick-flip needed)
## 3) Continuous per-tick gravity-tilt & shock-impact slip detection for unfastened parts

const PCMachine := preload("res://core/pc_machine.gd")

const EMPTY_CHASSIS_MASS := 7.70
const GLASS_PANEL_MASS := 1.65
const CABLE_PANEL_MASS := 1.30
const SHOCK_DETACH_ACCEL := 18.0 # m/s^2 (~1.84 G hard slam shakes loose unfastened heavy parts)
const GRAVITY_ACCEL := 9.8

# Per-part unfastened static friction coefficient & light mechanical detent force (Newtons)
const UNFASTENED_RETENTION := {
	&"board": {"mu": 0.55, "detent_n": 1.2, "normal_axis": Vector3.UP, "shock_sensitive": true, "rail_bay": false},
	&"cooler": {"mu": 0.48, "detent_n": 1.6, "normal_axis": Vector3.UP, "shock_sensitive": true, "rail_bay": false},
	&"gpu": {"mu": 0.46, "detent_n": 2.4, "normal_axis": Vector3.UP, "shock_sensitive": true, "rail_bay": false},
	&"psu": {"mu": 0.45, "detent_n": 1.5, "normal_axis": Vector3.LEFT, "shock_sensitive": true, "rail_bay": true},
	&"fan": {"mu": 0.52, "detent_n": 0.35, "normal_axis": Vector3.LEFT, "shock_sensitive": false, "rail_bay": true},
	&"cpu": {"mu": 0.62, "detent_n": 0.15, "normal_axis": Vector3.UP, "shock_sensitive": false, "rail_bay": false},
	&"ram_a": {"mu": 0.60, "detent_n": 0.25, "normal_axis": Vector3.UP, "shock_sensitive": false, "rail_bay": false},
	&"ram_b": {"mu": 0.60, "detent_n": 0.25, "normal_axis": Vector3.UP, "shock_sensitive": false, "rail_bay": false},
	&"ssd": {"mu": 0.55, "detent_n": 0.10, "normal_axis": Vector3.UP, "shock_sensitive": false, "rail_bay": false},
}

var _game: Node3D
var _world: Node3D
var total_mass_kg: float = EMPTY_CHASSIS_MASS
var center_of_mass_local: Vector3 = Vector3.ZERO
var last_shock_accel: float = 0.0
var last_tilt_deg: float = 0.0
var detected_posture: int = PCMachine.ChassisPosture.FLAT_BOARD
var _prev_lin_vel: Vector3 = Vector3.ZERO
var _has_prev_vel: bool = false
var _last_mass_signature: String = ""


func setup(game: Node3D, physics_world: Node3D) -> void:
	_game = game
	_world = physics_world
	reset()


func reset() -> void:
	_prev_lin_vel = Vector3.ZERO
	_has_prev_vel = false
	last_shock_accel = 0.0
	last_tilt_deg = 0.0
	detected_posture = PCMachine.ChassisPosture.FLAT_BOARD
	_last_mass_signature = ""
	recompute_mass_and_com(true)


## Compute current chassis posture directly from live RigidBody3D basis.
static func infer_posture(world_basis: Basis) -> int:
	var board_up := world_basis.y.normalized()
	var feet_dir := world_basis.z.normalized()
	if board_up.y >= 0.62:
		return PCMachine.ChassisPosture.FLAT_BOARD
	if board_up.y <= -0.62:
		return PCMachine.ChassisPosture.FLAT_BACK
	if feet_dir.y <= -0.52:
		return PCMachine.ChassisPosture.UPRIGHT
	return PCMachine.ChassisPosture.UPRIGHT if absf(board_up.y) < 0.50 else (
		PCMachine.ChassisPosture.FLAT_BOARD if board_up.y > 0.0 else PCMachine.ChassisPosture.FLAT_BACK
	)


## Recompute composite mass M_total and local center of mass c_com from all mounted components & side panels.
func recompute_mass_and_com(force := false) -> Dictionary:
	if not is_instance_valid(_game) or not is_instance_valid(_world) or not is_instance_valid(_world.chassis_body):
		return {"mass": EMPTY_CHASSIS_MASS, "com": Vector3.ZERO}
	var chassis_body: RigidBody3D = _world.chassis_body
	var sig_parts: PackedStringArray = []
	for pid: StringName in _game.installed:
		sig_parts.append(String(pid))
	var has_cooler_fan: bool = _game.installed.has(&"cooler") and not _game.cooler_fan_removed
	var has_glass: bool = is_instance_valid(_game.delivery_panels) and _game.delivery_panels.glass_panel.visible
	var has_steel: bool = is_instance_valid(_game.delivery_panels) and _game.delivery_panels.cable_panel.visible
	sig_parts.sort()
	var sig := "%s|cf:%d|g:%d|s:%d" % [",".join(sig_parts), int(has_cooler_fan), int(has_glass), int(has_steel)]
	if not force and sig == _last_mass_signature:
		return {"mass": total_mass_kg, "com": center_of_mass_local}
	_last_mass_signature = sig

	var m_sum := EMPTY_CHASSIS_MASS
	var weighted_pos := Vector3.ZERO # Empty case geometric center is (0, 0, 0) in chassis_body local space
	var inv_case := chassis_body.global_transform.affine_inverse()

	for pid: StringName in _game.installed:
		if not _game.slot_nodes.has(pid):
			continue
		var pm := float(_world.PART_MASSES.get(pid, 0.15))
		var slot_model: Node3D = _game.slot_nodes[pid].model
		if is_instance_valid(slot_model):
			var local_p := inv_case * slot_model.global_position
			m_sum += pm
			weighted_pos += local_p * pm

	if has_cooler_fan and is_instance_valid(_game.cooler_center_fan):
		var fm := float(_world.PART_MASSES.get(&"cooler_fan", 0.20))
		m_sum += fm
		weighted_pos += (inv_case * _game.cooler_center_fan.global_position) * fm

	if has_glass:
		m_sum += GLASS_PANEL_MASS
		weighted_pos += Vector3(0.0, 0.105, 0.0) * GLASS_PANEL_MASS
	if has_steel:
		m_sum += CABLE_PANEL_MASS
		weighted_pos += Vector3(0.0, -0.105, 0.0) * CABLE_PANEL_MASS

	total_mass_kg = m_sum
	center_of_mass_local = weighted_pos / maxf(m_sum, 0.01)
	chassis_body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	chassis_body.mass = total_mass_kg
	chassis_body.center_of_mass = center_of_mass_local
	return {"mass": total_mass_kg, "com": center_of_mass_local}


func _mount_fastened_count(pid: StringName) -> int:
	if not is_instance_valid(_game) or not is_instance_valid(_game.precision) or not is_instance_valid(_game.precision.tools):
		return 0
	var list: Array = _game.precision.tools.mount_fasteners.get(pid, [])
	var n := 0
	for entry in list:
		if entry != null and entry.complete():
			n += 1
	return n


func _is_part_secured_live(pid: StringName) -> bool:
	if not is_instance_valid(_game):
		return true
	match pid:
		&"board":
			return _game.fastened_screw_count() >= 4
		&"psu":
			return _mount_fastened_count(&"psu") >= 2
		&"gpu":
			var sc := _mount_fastened_count(&"gpu")
			var clip_closed: bool = is_instance_valid(_game.precision) and not _game.precision.pcie_clip_open
			return sc >= 1 and clip_closed
		&"cooler":
			return _mount_fastened_count(&"cooler") >= 2
		&"fan":
			return _mount_fastened_count(&"fan") >= 2
		&"cpu":
			return not _game.cpu_latch_open
		&"ram_a", &"ram_b":
			if not is_instance_valid(_game.precision):
				return true
			return not _game.precision.ram_clip_open(pid, 0) and not _game.precision.ram_clip_open(pid, 1)
		&"ssd":
			return _game.ssd_fastened
		_:
			return true


## Evaluate continuous tilt/friction and shock-impact slip for all currently installed unfastened parts.
func check_continuous_slips(chassis_basis: Basis, shock_accel: float) -> Array[StringName]:
	var slipped: Array[StringName] = []
	if not is_instance_valid(_game) or _game.installed.is_empty():
		return slipped

	var g_dir := Vector3.DOWN
	var board_up := chassis_basis.y.normalized()
	last_tilt_deg = rad_to_deg(acos(clampf(board_up.dot(Vector3.UP), -1.0, 1.0)))

	for pid: StringName in UNFASTENED_RETENTION:
		if not _game.installed.has(pid):
			continue
		if _is_part_secured_live(pid):
			continue
		var spec: Dictionary = UNFASTENED_RETENTION[pid]
		var slot_normal := (chassis_basis * (spec.normal_axis as Vector3)).normalized()
		var mass_kg := float(_world.PART_MASSES.get(pid, 0.25))

		# Component of gravity pulling OUT of the mount (positive when exit faces downward!)
		var g_pull_out := g_dir.dot(slot_normal)
		var inverted_fall := false
		var tilt_slide := false
		if bool(spec.get("rail_bay", false)):
			# Enclosed rail bay (PSU shroud / rear fan): supported by bay walls when level;
			# slides out only when the rear exit tilts downward enough to overcome rail friction!
			var exit_pull_n := maxf(0.0, g_pull_out) * mass_kg * GRAVITY_ACCEL
			var rail_normal_n := g_dir.slide(slot_normal).length() * mass_kg * GRAVITY_ACCEL
			tilt_slide = exit_pull_n > float(spec.mu) * rail_normal_n + float(spec.detent_n)
		else:
			var normal_support := maxf(0.0, -g_pull_out) * mass_kg * GRAVITY_ACCEL
			var tangential_g := g_dir.slide(slot_normal).length() * mass_kg * GRAVITY_ACCEL
			var hold_limit := float(spec.mu) * normal_support + float(spec.detent_n)
			inverted_fall = g_pull_out > 0.08
			tilt_slide = tangential_g > hold_limit
		var shock_pop := bool(spec.shock_sensitive) and shock_accel >= SHOCK_DETACH_ACCEL

		if inverted_fall or tilt_slide or shock_pop:
			slipped.append(pid)

	# Cascade: if motherboard slips, unfastened/dependent non-preinstalled parts on it detach too
	if &"board" in slipped:
		for child_id: StringName in [&"gpu", &"cooler"]:
			if _game.installed.has(child_id) and not (child_id in slipped):
				slipped.append(child_id)
	return slipped


func tick(delta: float, live_physics: bool) -> Array[StringName]:
	recompute_mass_and_com(false)
	if not is_instance_valid(_game) or not is_instance_valid(_world) or not is_instance_valid(_world.chassis_body):
		return []
	var body: RigidBody3D = _world.chassis_body

	# Sync inferred posture back to workbench/PCMachine when user manually flips chassis
	var inferred := infer_posture(body.global_basis)
	if inferred != detected_posture:
		detected_posture = inferred
		if live_physics and not _world._chassis_flip_active and _game.chassis_posture != inferred:
			_game.chassis_posture = inferred
			if _game.machine != null:
				_game.machine.posture = inferred
			_game._sync_posture_buttons()

	# Compute shock acceleration from frame-to-frame velocity delta
	var cur_vel := body.linear_velocity
	var shock := 0.0
	if live_physics and _has_prev_vel and delta > 0.0001:
		shock = (cur_vel - _prev_lin_vel).length() / delta
	_prev_lin_vel = cur_vel
	_has_prev_vel = true
	last_shock_accel = shock

	if not live_physics or _world._chassis_flip_active:
		return []

	var slipped := check_continuous_slips(body.global_basis, shock)
	if not slipped.is_empty():
		_detach_slipped_parts(slipped, body, shock >= SHOCK_DETACH_ACCEL)
	return slipped


func _detach_slipped_parts(slipped: Array[StringName], chassis_body: RigidBody3D, from_shock: bool) -> void:
	var slot_tfs: Dictionary = {}
	var names := PackedStringArray()
	for pid: StringName in slipped:
		if _game.slot_nodes.has(pid) and is_instance_valid(_game.slot_nodes[pid].model):
			slot_tfs[pid] = _game.slot_nodes[pid].model.global_transform
		_game.installed.erase(pid)
		if _game.machine != null and _game.machine.parts.has(pid):
			_game.machine.parts[pid].state = _game.machine.parts[pid].State.TRAY
		names.append(str(_game.parts[pid].label) if _game.parts.has(pid) else String(pid))

	# Release each slipped part with inherited chassis velocity + tangential slide velocity
	var base_vel := chassis_body.linear_velocity
	for pid: StringName in slipped:
		if not _world.part_bodies.has(pid) or not slot_tfs.has(pid):
			continue
		var start_tf: Transform3D = slot_tfs[pid]
		var spec: Dictionary = UNFASTENED_RETENTION.get(pid, {"normal_axis": Vector3.UP})
		var normal := (chassis_body.global_basis * (spec.normal_axis as Vector3)).normalized()
		var slide_dir := Vector3.DOWN.slide(normal)
		if slide_dir.length_squared() > 0.01:
			slide_dir = slide_dir.normalized()
		else:
			slide_dir = normal
		start_tf.origin += normal * 0.018 + slide_dir * 0.012
		var eject_vel := base_vel + slide_dir * 0.42 + normal * (0.25 if from_shock else 0.12)
		_world.drop_part(pid, start_tf, eject_vel)

	_game.refresh_parts()
	recompute_mass_and_com(true)
	if is_instance_valid(_game.status):
		var cause := "强冲击震松" if from_shock else "倾斜重力滑落"
		_game.status.text = "未紧固部件因%s掉出机箱：%s" % [cause, "、".join(names)]
