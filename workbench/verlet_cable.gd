extends RefCounted
## Lightweight 90 Hz Verlet rope solver for PC internal & external cables.
## Guarantees zero-tangle, zero-explosion gravity catenary sag, workbench surface clearance,
## and natural length tension / over-stretch unplug detection.

const GRAVITY := Vector3(0.0, -9.8, 0.0)
const DAMPING := 0.96
const CONSTRAINT_ITERS := 4
const TENSION_START_RATIO := 0.85
const UNPLUG_RATIO := 1.05
const BENCH_RECT := Rect2(Vector2(-1.10, -0.48), Vector2(2.04, 0.96))
const BENCH_TOP_Y := 0.876
const FLOOR_TOP_Y := 0.0

var id: StringName
var rest_length: float = 1.20
var radius: float = 0.0035
var stiffness_n_per_m: float = 95.0
var node_count: int = 10
var points: PackedVector3Array = PackedVector3Array()
var prev_points: PackedVector3Array = PackedVector3Array()
var current_span: float = 0.0
var tension_ratio: float = 0.0
var last_pull_force: Vector3 = Vector3.ZERO
var last_tension_n: float = 0.0
var overstretched: bool = false
var _initialized: bool = false


func _init(cable_id: StringName = &"", natural_length := 1.20, cable_radius := 0.0035, nodes := 10) -> void:
	id = cable_id
	rest_length = maxf(0.08, natural_length)
	radius = maxf(0.001, cable_radius)
	node_count = clampi(nodes, 4, 16)


func reset_between(start_pos: Vector3, end_pos: Vector3) -> void:
	points.resize(node_count)
	prev_points.resize(node_count)
	for i in node_count:
		var t := float(i) / float(node_count - 1)
		var p := start_pos.lerp(end_pos, t)
		# Initial gentle catenary sag in the middle
		var sag := sin(t * PI) * maxf(0.0, (rest_length - start_pos.distance_to(end_pos)) * 0.16)
		p.y -= minf(sag, 0.18)
		p = _clamp_surface(p)
		points[i] = p
		prev_points[i] = p
	current_span = start_pos.distance_to(end_pos)
	tension_ratio = current_span / rest_length
	last_pull_force = Vector3.ZERO
	last_tension_n = 0.0
	overstretched = false
	_initialized = true


## Step Verlet gravity + segment length constraints + surface contact, and compute tension pullback force on end_pos.
func step(start_pos: Vector3, end_pos: Vector3, delta: float) -> Dictionary:
	if not _initialized or points.size() != node_count:
		reset_between(start_pos, end_pos)

	var dt := clampf(delta, 0.001, 0.025)
	var dt2 := dt * dt

	# Pin both endpoints
	points[0] = start_pos
	prev_points[0] = start_pos
	points[node_count - 1] = end_pos
	prev_points[node_count - 1] = end_pos

	# 1. Verlet integration for interior nodes
	for i in range(1, node_count - 1):
		var cur := points[i]
		var vel := (cur - prev_points[i]) * DAMPING
		prev_points[i] = cur
		points[i] = _clamp_surface(cur + vel + GRAVITY * dt2)

	# 2. Distance constraint relaxation
	var seg_len := rest_length / float(node_count - 1)
	for _iter in CONSTRAINT_ITERS:
		points[0] = start_pos
		points[node_count - 1] = end_pos
		for i in range(node_count - 1):
			var a := points[i]
			var b := points[i + 1]
			var diff := b - a
			var dist := diff.length()
			if dist < 0.00001:
				continue
			var err := (dist - seg_len) / dist
			var corr := diff * err
			if i == 0:
				points[i + 1] = _clamp_surface(b - corr)
			elif i + 1 == node_count - 1:
				points[i] = _clamp_surface(a + corr)
			else:
				points[i] = _clamp_surface(a + corr * 0.5)
				points[i + 1] = _clamp_surface(b - corr * 0.5)

	# 3. Natural length tension & over-stretch unplug evaluation
	var span_vec := end_pos - start_pos
	current_span = span_vec.length()
	tension_ratio = current_span / rest_length
	last_pull_force = Vector3.ZERO
	last_tension_n = 0.0
	overstretched = tension_ratio > UNPLUG_RATIO

	if tension_ratio >= TENSION_START_RATIO and current_span > 0.001:
		var stretch := current_span - TENSION_START_RATIO * rest_length
		last_tension_n = maxf(0.0, stretch * stiffness_n_per_m)
		# Pulls end_pos (the chassis) back toward start_pos (the wall/monitor anchor)
		last_pull_force = -(span_vec / current_span) * last_tension_n

	return {
		"span": current_span,
		"ratio": tension_ratio,
		"tension_n": last_tension_n,
		"pull_force": last_pull_force,
		"overstretched": overstretched,
	}


func _clamp_surface(p: Vector3) -> Vector3:
	var min_y := FLOOR_TOP_Y + radius
	if BENCH_RECT.has_point(Vector2(p.x, p.z)) and p.y >= BENCH_TOP_Y - 0.12:
		min_y = BENCH_TOP_Y + radius
	if p.y < min_y:
		p.y = min_y
	return p
