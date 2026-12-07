extends RefCounted
## Velocity-driven PD physics grab controller (Half-Life: Alyx style) for Godot 4.7 Jolt 90Hz.
## Keeps grabbed RigidBody3D nodes live (unfrozen) so heavy parts exhibit real inertia lag,
## shove loose objects aside on contact, and deflect cleanly against chassis walls instead of tunneling.

const ANTI_SNAG_DISTANCE := 0.18
const OBSTRUCTION_DISTANCE := 0.025
const DEFAULT_KP := 24.0
const DEFAULT_KW := 18.0


class GrabState:
	var id: StringName
	var body: RigidBody3D
	var target_tf: Transform3D = Transform3D.IDENTITY
	var prev_gravity_scale: float = 1.0
	var prev_linear_damp: float = 1.0
	var prev_angular_damp: float = 2.0
	var prev_can_sleep: bool = true
	var separation: float = 0.0
	var angular_error_rad: float = 0.0
	var obstructed: bool = false
	var anti_snag: bool = false
	var downward_force_n: float = 0.0
	var manual_press_n: float = 0.0


var _active: Dictionary[StringName, GrabState] = {}


static func weight_profile(mass_kg: float) -> Dictionary:
	# Heavier bodies track with slower peak velocity and softer acceleration so 2.1 kg PSU
	# and 7.7~13.5 kg chassis feel substantially weightier than 45 g CPU or 280 g driver.
	var m := maxf(mass_kg, 0.01)
	if m >= 5.0:
		# Full chassis (7.7 kg empty -> ~13.6 kg fully loaded)
		var load_ratio := clampf((m - 7.7) / 6.5, 0.0, 1.0)
		return {
			"kp": lerpf(13.5, 9.5, load_ratio),
			"kw": lerpf(10.5, 7.2, load_ratio),
			"v_max": lerpf(1.35, 0.88, load_ratio),
			"w_max": lerpf(4.8, 3.0, load_ratio),
			"lin_rate": lerpf(18.0, 11.5, load_ratio),
			"ang_rate": lerpf(16.0, 10.0, load_ratio),
		}
	if m >= 0.8:
		# Heavy components: board (0.95), cooler (1.15), GPU (1.45), PSU (2.10)
		var t := clampf((m - 0.8) / 1.4, 0.0, 1.0)
		return {
			"kp": lerpf(21.0, 15.5, t),
			"kw": lerpf(16.5, 11.5, t),
			"v_max": lerpf(2.35, 1.55, t),
			"w_max": lerpf(9.5, 6.2, t),
			"lin_rate": lerpf(28.0, 18.0, t),
			"ang_rate": lerpf(24.0, 15.5, t),
		}
	# Light parts & hand tools: CPU, RAM, SSD, fans, driver, screws
	var lt := clampf(m / 0.8, 0.0, 1.0)
	return {
		"kp": lerpf(30.0, 22.0, lt),
		"kw": lerpf(22.0, 17.0, lt),
		"v_max": lerpf(3.40, 2.50, lt),
		"w_max": lerpf(15.0, 10.5, lt),
		"lin_rate": lerpf(38.0, 30.0, lt),
		"ang_rate": lerpf(32.0, 25.0, lt),
	}


func is_grabbed(id: StringName) -> bool:
	return _active.has(id)


func active_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: StringName in _active:
		out.append(k)
	return out


func get_state(id: StringName) -> GrabState:
	return _active.get(id, null)


func begin_grab(id: StringName, body: RigidBody3D, initial_target: Transform3D, live_physics: bool) -> GrabState:
	if not is_instance_valid(body):
		return null
	if _active.has(id):
		var existing: GrabState = _active[id]
		existing.target_tf = initial_target
		return existing
	var st := GrabState.new()
	st.id = id
	st.body = body
	st.target_tf = initial_target
	st.prev_gravity_scale = body.gravity_scale
	st.prev_linear_damp = body.linear_damp
	st.prev_angular_damp = body.angular_damp
	st.prev_can_sleep = body.can_sleep
	_active[id] = st
	if live_physics:
		body.freeze = false
		body.can_sleep = false
		body.sleeping = false
		body.gravity_scale = 0.0
		body.linear_damp = 0.5
		body.angular_damp = 0.8
	else:
		body.freeze = true
		body.global_transform = initial_target
	return st


func set_target(id: StringName, target_tf: Transform3D, manual_press_n := 0.0) -> void:
	var st: GrabState = _active.get(id, null)
	if st == null:
		return
	st.target_tf = Transform3D(target_tf.basis.orthonormalized(), target_tf.origin)
	st.manual_press_n = maxf(0.0, manual_press_n)


func release_grab(id: StringName, release_vel := Vector3.ZERO, live_physics := true) -> void:
	var st: GrabState = _active.get(id, null)
	if st == null:
		return
	_active.erase(id)
	var body := st.body
	if not is_instance_valid(body):
		return
	body.gravity_scale = st.prev_gravity_scale
	body.linear_damp = st.prev_linear_damp
	body.angular_damp = st.prev_angular_damp
	body.can_sleep = st.prev_can_sleep
	if live_physics:
		body.freeze = false
		body.sleeping = false
		if not release_vel.is_zero_approx():
			body.linear_velocity = release_vel.limit_length(1.8)
		else:
			body.linear_velocity = body.linear_velocity.limit_length(1.6)
		body.angular_velocity = body.angular_velocity.limit_length(4.5)
	else:
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.freeze = true


func release_all(live_physics := true) -> void:
	var ids := active_ids()
	for id: StringName in ids:
		release_grab(id, Vector3.ZERO, live_physics)


func step_all(delta: float, live_physics: bool) -> void:
	if delta <= 0.0:
		return
	var stale: Array[StringName] = []
	for id: StringName in _active:
		var st: GrabState = _active[id]
		if not is_instance_valid(st.body):
			stale.append(id)
			continue
		_step_state(st, delta, live_physics)
	for id: StringName in stale:
		_active.erase(id)


func _step_state(st: GrabState, delta: float, live_physics: bool) -> void:
	var body := st.body
	if not live_physics:
		body.freeze = true
		body.global_transform = st.target_tf
		st.separation = 0.0
		st.angular_error_rad = 0.0
		st.obstructed = false
		st.anti_snag = false
		st.downward_force_n = st.manual_press_n
		return

	if body.freeze:
		body.freeze = false
	body.sleeping = false
	body.gravity_scale = 0.0

	var prof := weight_profile(body.mass)
	var kp: float = prof.kp
	var kw: float = prof.kw
	var v_max: float = prof.v_max
	var w_max: float = prof.w_max
	var lin_blend := clampf(1.0 - exp(-float(prof.lin_rate) * delta), 0.0, 1.0)
	var ang_blend := clampf(1.0 - exp(-float(prof.ang_rate) * delta), 0.0, 1.0)

	var pos_err := st.target_tf.origin - body.global_position
	var sep := pos_err.length()
	st.separation = sep
	st.obstructed = sep > OBSTRUCTION_DISTANCE
	st.anti_snag = sep > ANTI_SNAG_DISTANCE

	# Softly attenuate pull when wedged behind an obstacle so it deflects instead of tunneling
	var pull_scale := 1.0
	if st.anti_snag:
		pull_scale = clampf(ANTI_SNAG_DISTANCE / maxf(sep, 0.001), 0.20, 0.65)
	var desired_v := (pos_err * kp * pull_scale).limit_length(v_max)
	body.linear_velocity = body.linear_velocity.lerp(desired_v, lin_blend)

	# Shortest-arc quaternion angular velocity PD control
	var q_cur := body.global_basis.orthonormalized().get_rotation_quaternion()
	var q_tgt := st.target_tf.basis.orthonormalized().get_rotation_quaternion()
	var q_err := (q_tgt * q_cur.inverse()).normalized()
	if q_err.w < 0.0:
		q_err = -q_err
	var angle := 2.0 * acos(clampf(q_err.w, -1.0, 1.0))
	st.angular_error_rad = angle
	var axis := Vector3(q_err.x, q_err.y, q_err.z)
	if axis.length_squared() > 1e-8 and angle > 1e-4:
		var desired_w := (axis.normalized() * (angle * kw * pull_scale)).limit_length(w_max)
		body.angular_velocity = body.angular_velocity.lerp(desired_w, ang_blend)
	else:
		body.angular_velocity = body.angular_velocity.lerp(Vector3.ZERO, ang_blend)

	# Equivalent downward pressing force (used by P3 slot seating resistance)
	var down_deficit := maxf(0.0, body.global_position.y - st.target_tf.origin.y)
	st.downward_force_n = st.manual_press_n + down_deficit * body.mass * kp * 4.0 + (down_deficit * 650.0)
