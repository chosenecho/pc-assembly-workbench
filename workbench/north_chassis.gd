extends RefCounted
## Open service view of the North on its right side. Local +X faces the front,
## +Y faces the open glass side, and -Z faces the top of the upright case.

const PartMesh := preload("res://catalog/catalog_part_model.gd").PartMesh
# Rear opening datum on the laid-down case. The seated intake clears the filter.
const PSU_BAY_Y := 0.101
const PSU_FILTER_GAP := 0.002
const SLOT_PITCH := 0.02032
const GPU_BRACKET_CENTER_Z := 0.017
const GPU_SCREW_OFFSET := Vector3(-0.005, 0.0547, GPU_BRACKET_CENTER_Z)
const STEEL := Color("30383d")
const EDGE := Color("465159")
const TRAY := Color("38444a")
const DARK := Color("181e23")
const RUBBER := Color("22292c")
const METAL := Color("7b8790")
const BRASS := Color("a98148")
const WOOD := [Color("805436"), Color("926543"), Color("855739"), Color("976a46"), Color("895f40")]
const SLAT_COUNT := 15
const SLAT_MARGIN := 0.016
# The alpha channel tags the wood cut on the batched, opaque case surface.
const CHASSIS_SHADER := """
shader_type spatial;
uniform vec2 first_slat_mm;
uniform float pitch_mm;
varying vec3 timber_mm;
void vertex() {
	float board = floor(COLOR.a * 32.0 + 0.5) - 1.0;
	timber_mm = VERTEX * 1000.0;
	timber_mm.xy -= first_slat_mm + vec2(0.0, board * pitch_mm);
}
float hash2(vec2 p) {
	vec3 h = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(mix(hash2(i), hash2(i + vec2(1,0)), t.x),
	           mix(hash2(i + vec2(0,1)), hash2(i + vec2(1,1)), t.x), t.y);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.72;
	if (COLOR.a < 0.55) {
		float seed = floor(COLOR.a * 32.0 + 0.5) * 7.31;
		vec3 p = timber_mm;
		float drift = 2.8 * noise2(vec2(p.z * 0.013, seed)) + 0.85 * sin(p.z * 0.043 + seed);
		// Slice through off-centre growth rings. The same field wraps the sides and end grain.
		vec2 section = vec2(p.y + 3.1 * sin(seed) + drift, p.x * 0.8 + 8.0 + 3.0 * cos(seed));
		float radius = length(section) + 0.65 * noise2(vec2(p.y * 0.17, p.z * 0.009 + seed));
		float phase = radius * 1.64 + seed;
		float ring = pow(0.5 + 0.5 * cos(phase * 6.28318), 3.0);
		float ring_detail = 1.0 - smoothstep(0.16, 0.62, fwidth(phase));
		float across = p.y + drift + p.x * 0.61;
		float fibres = noise2(vec2(across * 3.0 + seed, p.z * 0.19));
		float tone = noise2(vec2(across * 0.33 + seed, p.z * 0.027));
		float pore_detail = 1.0 - smoothstep(0.08, 0.42, fwidth(across));
		ALBEDO *= 0.80 + 0.42 * tone - 0.30 * (ring - 0.31) * ring_detail
		        - 0.22 * (0.5 - fibres) * pore_detail;
		ROUGHNESS = 0.52 + 0.11 * ring * ring_detail;
		SPECULAR = 0.34;
	} else if (COLOR.a < 0.85) {
		METALLIC = 0.70;
		ROUGHNESS = 0.38;
	}
}
"""


static func psu_center(definition: Dictionary, size: Vector3) -> Vector3:
	var envelope: Dictionary = definition.dimensions_mm
	var body: Dictionary = definition.geometry.body_excluding_feet_protrusions_and_screws_mm
	var rear := (float(envelope.length) * 0.5 - float(body.length)) * 0.001
	var bottom := (float(body.height) - float(envelope.height) * 0.5) * 0.001
	return Vector3(rear + size.x * 0.5, PSU_BAY_Y, bottom - PSU_FILTER_GAP - size.y * 0.5)


static func build(definition: Dictionary, origin: Vector3, board_screws: Array, board_mount: Vector3, rear_fan: Vector3, gpu_bracket: Vector3, psu_size: Vector3) -> Node3D:
	var envelope: Dictionary = definition.dimensions_mm
	var length := float(envelope.length) * 0.001
	var width := float(envelope.width) * 0.001
	var upright := float(envelope.height) * 0.001
	var body: Dictionary = definition.geometry.body_excluding_feet_protrusions_and_screws_mm
	var rear := length * 0.5 - float(body.length) * 0.001
	var front := length * 0.5
	var top := -upright * 0.5
	var bottom := top + float(body.height) * 0.001
	var mesh := PartMesh.new(Vector3.ONE)
	var psu := psu_center(definition, psu_size)
	var shroud_z := psu.z - psu_size.y * 0.5 - 0.003
	_shell(mesh, rear, front, top, bottom, width, upright * 0.5, psu, psu_size, shroud_z)
	_tray(mesh, board_screws, origin, rear, front, top, shroud_z)
	var bracket := gpu_bracket - origin
	var covers := PartMesh.new(Vector3.ONE)
	_rear_panel(mesh, covers, rear, top, bottom, width, board_mount - origin, rear_fan - origin, bracket, int(definition.mounting.expansion_slots), psu, psu_size)
	var front_rotors := _front_panel(mesh, front, top, bottom, width)
	_top_panel(mesh, rear, front, top, width)
	var bounds := AABB(mesh.vertices[0], Vector3.ZERO)
	for point in mesh.vertices:
		bounds = bounds.expand(point)
	mesh.size = bounds.size
	var chassis := mesh.finish()
	var shader := Shader.new()
	shader.code = CHASSIS_SHADER
	var finish := ShaderMaterial.new()
	finish.shader = shader
	var center := bounds.get_center()
	finish.set_shader_parameter(&"first_slat_mm", Vector2(front - 0.0055 - center.x, SLAT_MARGIN - center.y) * 1000.0)
	finish.set_shader_parameter(&"pitch_mm", (width - SLAT_MARGIN * 2.0) * 1000.0 / (SLAT_COUNT - 1))
	var visual := chassis.get_node(^"Geometry") as MeshInstance3D
	visual.mesh.surface_set_material(0, finish)
	chassis.name = "FractalNorthChassis"
	chassis.position = origin + bounds.get_center()
	for rotor in front_rotors:
		chassis.add_child(rotor)
		rotor.position -= center
	var cover_bounds := AABB(covers.vertices[0], Vector3.ZERO)
	for point in covers.vertices:
		cover_bounds = cover_bounds.expand(point)
	covers.size = cover_bounds.size
	var blanks := covers.finish()
	blanks.name = "GPUExpansionCovers"
	blanks.position = cover_bounds.get_center() - center
	chassis.add_child(blanks)
	_add_routing_anchors(chassis, center, top, front, shroud_z)
	return chassis


static func _add_routing_anchors(chassis: Node3D, center: Vector3, top: float, front: float, shroud_z: float) -> void:
	var anchors := Node3D.new()
	anchors.name = "RoutingAnchors"
	chassis.add_child(anchors)
	var points := {
		"Grommet_Upper": Vector3(0.067, 0.013, -0.119),
		"Grommet_ATX24": Vector3(0.067, 0.013, -0.039),
		"Grommet_Lower": Vector3(0.067, 0.013, 0.054),
		"Grommet_EPS": Vector3(-0.130, 0.013, top + 0.026),
		"Grommet_FrontIO": Vector3(-0.045, 0.013, shroud_z - 0.010),
		"Grommet_PSU_GPU": Vector3(0.065, 0.038, shroud_z),
		"Grommet_FrontFans": Vector3(front - 0.058, 0.022, -0.037),
	}
	for key: String in points:
		var marker := Marker3D.new()
		marker.name = key
		marker.position = (points[key] as Vector3) - center
		anchors.add_child(marker)


static func _shell(m: PartMesh, rear: float, front: float, top: float, bottom: float, width: float, foot_end: float, psu: Vector3, psu_size: Vector3, shroud_z: float) -> void:
	var length := front - rear
	var midpoint := (rear + front) * 0.5
	var lip := width - 0.012
	var panel_z := (top + bottom) * 0.5
	# Back cable-management perimeter rim (the detachable steel side panel closes this face).
	_frame(m, 1, Vector3(midpoint, 0.003, panel_z), Vector2(length - 0.014, bottom - top), Vector2(length - 0.046, bottom - top - 0.032), 0.005, DARK)
	# Complete bottom floor steel sheet flush with the PSU intake filter (strictly below the PSU runners).
	var bottom_outer := Rect2(Vector2(rear + 0.006, 0.006), Vector2(front - rear - 0.018, width - 0.014))
	var psu_filter_hole := Rect2(Vector2(psu.x - 0.068, psu.y - 0.068), Vector2(0.136, 0.136))
	_sheet_with_holes(m, 2, bottom + 0.0015, 0.003, bottom_outer, [psu_filter_hole], STEEL)
	for z: float in [top + 0.008, bottom - 0.008]:
		m.box(Vector3(midpoint, 0.011, z), Vector3(length, 0.022, 0.014), STEEL)
		m.box(Vector3(midpoint, lip, z), Vector3(length, 0.014, 0.014), STEEL)
		# The inward shelf and its downturned edge catch light from the open side.
		var inward := 1.0 if z < panel_z else -1.0
		m.box(Vector3(midpoint, lip - 0.006, z + inward * 0.009), Vector3(length - 0.024, 0.002, 0.010), EDGE)
		m.box(Vector3(midpoint, lip - 0.009, z + inward * 0.013), Vector3(length - 0.024, 0.004, 0.002), STEEL)
		for x: float in [rear + 0.010, front - 0.010]:
			# The lower rear opening spans the bay. Its perimeter replaces this post.
			if x > rear + 0.011 or z < 0.0:
				m.box(Vector3(x, width * 0.5, z), Vector3(0.014, width - 0.015, 0.014), EDGE)
			m.box(Vector3(x, lip + 0.007, z), Vector3(0.017, 0.010, 0.016), DARK)
	for z: float in [top + 0.018, bottom - 0.018]:
		m.ring(0, Vector3(rear - 0.009, lip - 0.005, z), Vector2(0.009, 0.009), 0.009, EDGE, 0.0, 16)
		m.ring(0, Vector3(rear - 0.004, lip - 0.005, z), Vector2(0.006, 0.006), 0.009, METAL, 0.0, 12)
	for x: float in [rear + 0.044, front - 0.051]:
		for y: float in [0.039, width - 0.041]:
			m.ring(2, Vector3(x, y, bottom + 0.006), Vector2(0.047, 0.042), 0.014, STEEL, 0.0, 18)
			m.ring(2, Vector3(x, y, (bottom + 0.013 + foot_end) * 0.5), Vector2(0.040, 0.035), foot_end - bottom - 0.013, RUBBER, 0.0, 18)
	# Full-length PSU shroud deck (from rear wall to front fan clearance) with cable pass-through slot.
	var shroud_end_x := front - 0.052
	var shroud_outer := Rect2(Vector2(rear + 0.008, 0.015), Vector2(shroud_end_x - (rear + 0.008), width - 0.029))
	var shroud_cable_slot := Rect2(Vector2(0.035, 0.022), Vector2(0.060, 0.032))
	_sheet_with_holes(m, 2, shroud_z, 0.0025, shroud_outer, [shroud_cable_slot], STEEL)
	# Front PSU shroud end-cap closing the chamber cleanly before the front 140mm fans.
	var cap_z := (shroud_z + bottom - 0.004) * 0.5
	var cap_h := (bottom - 0.004) - shroud_z
	m.box(Vector3(shroud_end_x, (0.015 + width - 0.014) * 0.5, cap_z), Vector3(0.0025, width - 0.029, cap_h), STEEL)
	for side: float in [-1.0, 1.0]:
		var runner_y := psu.y + side * (psu_size.z * 0.5 - 0.003)
		m.box(Vector3(psu.x, runner_y, bottom - PSU_FILTER_GAP * 0.5), Vector3(psu_size.x, 0.005, PSU_FILTER_GAP), RUBBER)
	for y: float in [0.020, 0.044]:
		m.box(Vector3(0.073, y, 0.161), Vector3(0.093, 0.005, 0.066), STEEL)
		for z: float in [0.129, 0.193]:
			m.box(Vector3(0.073, y + 0.005, z), Vector3(0.094, 0.012, 0.004), EDGE)
	var filter_center := Vector3(psu.x, psu.y, bottom + 0.0005)
	_frame(m, 2, filter_center, Vector2(0.147, 0.147), Vector2(0.136, 0.136), 0.001, EDGE)
	for i in 23:
		m.box(filter_center + Vector3.RIGHT * (i - 11) * 0.006, Vector3(0.0012, 0.136, 0.001), EDGE)


static func _rounded_loop(center: Vector3, size: Vector2, radius: float) -> Array[Vector3]:
	var loop: Array[Vector3] = []
	var half := size * 0.5 - Vector2.ONE * radius
	for corner in 4:
		var a := corner * PI * 0.5
		var middle := a + PI * 0.25
		var origin := center + Vector3(signf(cos(middle)) * half.x, 0, signf(sin(middle)) * half.y)
		for i in 4:
			var angle := a + i * PI / 6.0
			loop.append(origin + Vector3(cos(angle), 0, sin(angle)) * radius)
	return loop


static func _profile_band(m: PartMesh, outer: Array[Vector3], inner: Array[Vector3], color: Color) -> void:
	for i in outer.size():
		var next := (i + 1) % outer.size()
		var normal := (inner[i] - outer[i]).cross(outer[next] - outer[i]).normalized()
		m._face([outer[i], outer[next], inner[next], inner[i]], normal, color)


static func _tray(m: PartMesh, board_screws: Array, origin: Vector3, rear: float, front: float, top: float, shroud_z: float) -> void:
	# Complete steel motherboard tray extending cleanly from rear wall to front fan frame,
	# with real cutouts for CPU backplate, 3 rubber grommets, upper EPS and bottom front-I/O.
	var y := 0.013
	var cutout := Vector3(-0.097, y, -0.108)
	var tray_outer := Rect2(Vector2(rear + 0.010, top + 0.014), Vector2((front - 0.026) - (rear + 0.010), shroud_z - (top + 0.014)))
	var tray_holes: Array[Rect2] = [
		Rect2(Vector2(cutout.x - 0.047, cutout.z - 0.0415), Vector2(0.094, 0.083)),
		Rect2(Vector2(-0.156, top + 0.017), Vector2(0.052, 0.018)),
		Rect2(Vector2(-0.120, shroud_z - 0.017), Vector2(0.150, 0.014)),
	]
	for gz: float in [-0.119, -0.039, 0.054]:
		tray_holes.append(Rect2(Vector2(0.067 - 0.014, gz - 0.024), Vector2(0.028, 0.048)))
	_sheet_with_holes(m, 1, y, 0.004, tray_outer, tray_holes, TRAY)
	_frame(m, 1, cutout + Vector3.UP * 0.0025, Vector2(0.103, 0.092), Vector2(0.094, 0.083), 0.002, EDGE)
	for rib_z: float in [0.028, 0.073]:
		var rib := Vector3(-0.076, y + 0.002, rib_z)
		var base := _rounded_loop(rib, Vector2(0.173, 0.010), 0.0045)
		var crown := _rounded_loop(rib + Vector3.UP * 0.0025, Vector2(0.168, 0.005), 0.002)
		_profile_band(m, base, crown, TRAY)
		m._face(crown, Vector3.UP, TRAY)
	for z: float in [-0.119, -0.039, 0.054]:
		var grommet := Vector3(0.067, y + 0.001, z)
		var flange := _rounded_loop(grommet, Vector2(0.043, 0.061), 0.007)
		var lip := _rounded_loop(grommet + Vector3.UP * 0.0035, Vector2(0.038, 0.056), 0.006)
		var throat := _rounded_loop(grommet, Vector2(0.027, 0.048), 0.004)
		_profile_band(m, flange, lip, RUBBER)
		_profile_band(m, lip, throat, RUBBER)
		for side: float in [-1.0, 1.0]:
			for i in 4:
				m.chamfer(grommet + Vector3(side * 0.0077, 0, -0.017 + i * 0.0113), Vector3(0.013, 0.0015, 0.010), 0.0017, DARK)
	for i in board_screws.size():
		var screw: Vector2 = board_screws[i]
		var anchor := Vector3(screw.x - origin.x, 0.0165, screw.y - origin.z)
		m.ring(1, anchor, Vector2(0.012, 0.012), 0.004, EDGE, 0.30, 12)
		if i < board_screws.size() - 1:
			# The eight factory standoffs match the installed 6.5 mm spare at the ninth hole.
			m.ring(1, anchor + Vector3.UP * 0.00525, Vector2(0.00577, 0.00577), 0.0065, BRASS, 0.47, 6)


static func _rear_panel(m: PartMesh, covers: PartMesh, rear: float, top: float, bottom: float, case_width: float, board: Vector3, fan: Vector3, bracket: Vector3, slot_count: int, psu: Vector3, psu_size: Vector3) -> void:
	var fan_at := Vector3(rear + 0.005, fan.y, fan.z)
	_frame(m, 0, fan_at, Vector2(0.132, 0.120), Vector2(0.113, 0.113), 0.006, STEEL)
	_grille(m, 0, fan_at - Vector3.RIGHT * 0.003, 0.106)
	# The ATX I/O aperture follows the board shield; the expansion rack has its own datum.
	var io_center := board + Vector3(-0.1225, 0.020, -0.06375)
	var aperture := Vector2(0.15875, 0.04445)
	_frame(m, 0, io_center, aperture + Vector2(0.008, 0.006), aperture, 0.001, EDGE)
	# The first two bays span the graphics card's double-slot I/O bracket.
	var first_z := bracket.z + GPU_BRACKET_CENTER_Z - SLOT_PITCH * 0.5
	var rack_at := Vector3(rear + 0.005, bracket.y - 0.006, first_z + (slot_count - 1) * SLOT_PITCH * 0.5)
	var rack_width := float(slot_count) * SLOT_PITCH
	# Finish the last rail flush with the PSU bay's carrier opening.
	var rack_end := psu.z - psu_size.y * 0.5 - 0.004
	var rack_start := rack_at.z - rack_width * 0.5 - 0.002
	var frame_at := Vector3(rack_at.x, rack_at.y, (rack_start + rack_end) * 0.5)
	var width := rack_end - rack_start
	_frame(m, 0, frame_at, Vector2(width, 0.126), Vector2(width - 0.004, 0.120), 0.002, EDGE)
	var screw := bracket + GPU_SCREW_OFFSET
	# Support the folded mounting tab at its underside. The panel and card
	# have concentric holes on the vertical driver axis.
	var ledge_y := bracket.y + 0.048
	var ledge_length := screw.x - 0.004 - rack_at.x
	m.box(Vector3(rack_at.x + ledge_length * 0.5, ledge_y, screw.z), Vector3(ledge_length, 0.002, 0.008), EDGE)
	m.ring(1, Vector3(screw.x, ledge_y, screw.z), Vector2.ONE * 0.009, 0.002, EDGE, 0.40, 16)
	for slot in slot_count:
		var z := first_z + slot * SLOT_PITCH
		var panel := covers if slot < 2 else m
		var x := bracket.x + 0.002 if slot < 2 else rack_at.x
		_frame(panel, 0, Vector3(x, rack_at.y, z), Vector2(0.0185, 0.117), Vector2(0.011, 0.101), 0.0012, STEEL)
		for vent in 8:
			panel.box(Vector3(x, rack_at.y - 0.044 + vent * 0.0125, z), Vector3(0.0012, 0.005, 0.011), STEEL)
		panel.ring(0, Vector3(x, rack_at.y + 0.054, z), Vector2(0.005, 0.005), 0.002, METAL, 0.42, 10)
	var opening := Vector2(psu_size.y, psu_size.z) + Vector2(0.003, 0.004)
	_frame(m, 0, Vector3(rear + 0.001, psu.y, psu.z), opening + Vector2(0.006, 0.023), opening, 0.002, EDGE)
	# Solid rear wall steel sheet filling every void around fan, ATX I/O, PCIe slots, and PSU bay.
	var rear_outer := Rect2(Vector2(top + 0.008, 0.006), Vector2((bottom - 0.008) - (top + 0.008), case_width - 0.014))
	var rear_holes: Array[Rect2] = [
		Rect2(Vector2(fan_at.z - 0.057, fan_at.y - 0.057), Vector2(0.114, 0.114)),
		Rect2(Vector2(io_center.z - aperture.x * 0.5, io_center.y - aperture.y * 0.5), aperture),
		Rect2(Vector2(frame_at.z - (width - 0.004) * 0.5, frame_at.y - 0.060), Vector2(width - 0.004, 0.120)),
		Rect2(Vector2(psu.z - (opening.x + 0.004) * 0.5, psu.y - (opening.y + 0.004) * 0.5), opening + Vector2(0.004, 0.004)),
	]
	_sheet_with_holes(m, 0, rear + 0.002, 0.0025, rear_outer, rear_holes, STEEL)


static func _front_panel(m: PartMesh, front: float, top: float, bottom: float, width: float) -> Array[Node3D]:
	var rotors: Array[Node3D] = []
	var z_center := (top + bottom) * 0.5
	var y_center := width * 0.5
	var trim_at := Vector3(front - 0.012, y_center, z_center)
	_frame(m, 0, trim_at, Vector2(bottom - top - 0.015, width - 0.008), Vector2(bottom - top - 0.040, width - 0.028), 0.012, DARK)
	for z: float in [-0.107, 0.033]:
		var fan_at := Vector3(front - 0.039, y_center, z)
		_frame(m, 0, fan_at, Vector2(0.138, 0.138), Vector2(0.126, 0.126), 0.022, STEEL)
		m.ring(0, fan_at, Vector2(0.132, 0.132), 0.017, EDGE, 0.91, 28)
		m.ring(0, fan_at, Vector2(0.040, 0.040), 0.020, DARK, 0.0, 20)
		var impeller := PartMesh.new(Vector3.ONE)
		impeller.impeller(0, Vector3.ZERO, Vector2(0.120, 0.120), 0.004, Color("576268"), 7)
		var bounds := AABB(impeller.vertices[0], Vector3.ZERO)
		for point in impeller.vertices:
			bounds = bounds.expand(point)
		impeller.size = bounds.size
		var rotor := impeller.finish()
		rotor.name = "FrontTopRotor" if rotors.is_empty() else "FrontBottomRotor"
		rotor.position = fan_at
		(rotor.get_node(^"Geometry") as MeshInstance3D).position = bounds.get_center()
		rotors.append(rotor)
		for side: float in [-1.0, 1.0]:
			for end: float in [-1.0, 1.0]:
				m.ring(0, fan_at + Vector3(-0.012, side * 0.062, end * 0.062), Vector2(0.005, 0.005), 0.002, METAL, 0.46, 10)
	var filter_height := bottom - top - 0.041
	for i in 83:
		var z := z_center + (float(i) / 82.0 - 0.5) * filter_height
		m.box(Vector3(front - 0.017, y_center, z), Vector3(0.00046, width - 0.027, 0.00058), STEEL)
	for i in 39:
		var y := 0.019 + i * (width - 0.038) / 38.0
		m.box(Vector3(front - 0.01746, y, z_center), Vector3(0.00046, 0.00055, filter_height), DARK)
	for i in SLAT_COUNT:
		var y := SLAT_MARGIN + i * (width - SLAT_MARGIN * 2.0) / (SLAT_COUNT - 1)
		var wood: Color = WOOD[(i * 3 + floori(i / 4.0)) % WOOD.size()]
		wood.a = (i + 1) / 32.0
		_slat(m, Vector3(front - 0.0055, y, z_center), bottom - top - 0.025, wood)
	return rotors


static func _slat(m: PartMesh, center: Vector3, length: float, wood: Color) -> void:
	# A 1.15 mm roundover along each edge and a 0.55 mm bevel across each sawn end.
	var half := length * 0.5
	var previous: Array[Vector3] = []
	for station: float in [-half, -half + 0.00055, half - 0.00055, half]:
		var at_end := absf(station) == half
		var radius := 0.00060 if at_end else 0.00115
		var loop: Array[Vector3] = []
		for corner in 4:
			var corner_center := Vector2(0.00405 if corner == 0 or corner == 3 else -0.00405, 0.00225 if corner < 2 else -0.00225)
			for segment in 4:
				var angle := (corner + segment / 3.0) * PI * 0.5
				var xy := corner_center + Vector2.from_angle(angle) * radius
				loop.append(center + Vector3(xy.x, xy.y, station))
		if at_end:
			m._face(loop, Vector3.BACK if station > 0.0 else Vector3.FORWARD, wood)
		if not previous.is_empty():
			for i in loop.size():
				var j := (i + 1) % loop.size()
				var normal := (previous[j] - previous[i]).cross(loop[i] - previous[i]).normalized()
				m._face([previous[i], previous[j], loop[j], loop[i]], normal, wood)
		previous = loop


static func _top_panel(m: PartMesh, rear: float, front: float, top: float, width: float) -> void:
	var y_center := width * 0.5
	var grille := Vector3((rear + front) * 0.5 - 0.026, y_center, top + 0.005)
	var io := Vector3(front - 0.038, y_center, top + 0.0035)
	var plate_width := width - 0.023
	# Solid top steel deck seamlessly closing gaps around the mesh grille and front I/O strip.
	var top_outer := Rect2(Vector2(rear + 0.006, 0.006), Vector2(front - rear - 0.018, width - 0.014))
	var top_holes: Array[Rect2] = [
		Rect2(Vector2(grille.x - 0.140, y_center - (width - 0.049) * 0.5), Vector2(0.280, width - 0.049)),
		Rect2(Vector2(io.x - 0.0265, y_center - plate_width * 0.5), Vector2(0.053, plate_width)),
	]
	_sheet_with_holes(m, 2, top + 0.004, 0.003, top_outer, top_holes, STEEL)
	_frame(m, 2, grille, Vector2(0.307, width - 0.022), Vector2(0.280, width - 0.049), 0.008, STEEL)
	for i in 34:
		m.box(grille + Vector3(-0.136 + i * 0.00825, 0.0, 0.002), Vector3(0.002, width - 0.049, 0.003), EDGE)
	for y: float in [0.044, width - 0.044]:
		m.box(Vector3(grille.x, y, grille.z + 0.007), Vector3(0.277, 0.008, 0.004), STEEL)
		for x: float in [-0.119, -0.104, -0.008, 0.008, 0.104, 0.119]:
			m.ring(2, Vector3(grille.x + x, y, grille.z + 0.009), Vector2(0.005, 0.005), 0.002, METAL, 0.52, 10)
	var pitch := plate_width / 6.0
	m.box(io + Vector3.BACK * 0.006, Vector3(0.053, plate_width, 0.003), STEEL)
	_frame(m, 2, io + Vector3.BACK * 0.0025, Vector2(0.053, plate_width), Vector2(0.051, plate_width - 0.002), 0.005, STEEL)
	var apertures := [Vector2(0.0050, 0.0130), Vector2(0.0050, 0.0130), Vector2(0.0030, 0.0087), Vector2.ONE * 0.0036, Vector2.ONE * 0.0036, Vector2.ONE * 0.0174]
	for i in apertures.size():
		var jack := io + Vector3.UP * (i - 2.5) * pitch
		var aperture: Vector2 = apertures[i]
		var radius := 0.00045 if i < 2 else aperture.x * 0.5
		_io_recess(m, jack, Vector2(0.053, pitch), aperture, radius, 0.00065 if i < 3 else 0.0012, METAL if i < 3 else BRASS)
		if i < 3:
			var tongue_x := 0.0012 if i < 2 else 0.0
			var tongue := jack + Vector3(tongue_x, 0.0, 0.0018)
			m.box(tongue, Vector3(0.0010, aperture.y - 0.0018, 0.0030), Color("223441") if i < 2 else DARK)
			for pin in 4 if i < 2 else 8:
				var offset := (pin - 1.5) * 0.0022 if i < 2 else (pin - 3.5) * 0.00077
				m.box(tongue + Vector3(-0.00018, offset, -0.00148), Vector3(0.00044, 0.00035, 0.00016), BRASS)
		elif i == 5:
			m.ring(2, jack + Vector3.BACK * 0.0013, Vector2.ONE * 0.0161, 0.0028, Color("a47c47bf"), 0.0, 40)
			var face := jack + Vector3.FORWARD * 0.00018
			# Etched power mark on the brass button.
			for k in 20:
				var a := Vector2.from_angle(deg_to_rad(35.0 + 290.0 * k / 20.0))
				var b := Vector2.from_angle(deg_to_rad(35.0 + 290.0 * (k + 1) / 20.0))
				var glyph: Array[Vector3] = []
				for p: Vector2 in [a * 0.00242, a * 0.00288, b * 0.00288, b * 0.00242]:
					glyph.append(face + Vector3(p.x, p.y, 0.0))
				m._face(glyph, Vector3.FORWARD, DARK)
			m.box(face + Vector3.RIGHT * 0.0024, Vector3(0.0028, 0.00050, 0.00010), DARK)


# The four corners of the sheet transition to the mouth of each socket. Its metal
# lip, dark inside walls and recessed floor all share the original chassis surface.
static func _io_recess(m: PartMesh, center: Vector3, cell: Vector2, aperture: Vector2, radius: float, lip: float, metal: Color) -> void:
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	var sheet: Array[Vector3] = []
	var floor_points: Array[Vector3] = []
	var depth := Vector3.BACK * 0.0040
	metal.a = 0.75
	const SAMPLES := 6
	for quadrant in 4:
		var side := Vector2(1.0 if quadrant == 0 or quadrant == 3 else -1.0, 1.0 if quadrant < 2 else -1.0)
		var pivot := side * (aperture * 0.5 - Vector2.ONE * radius)
		var corner := side * cell * 0.5
		for index in SAMPLES:
			var dir := Vector2.from_angle((quadrant + (index + 0.5) / SAMPLES) * PI * 0.5)
			var hole := pivot + dir * radius
			var rim := hole + dir * lip
			inner.append(center + Vector3(hole.x, hole.y, -0.00032))
			outer.append(center + Vector3(rim.x, rim.y, 0.0))
			sheet.append(center + Vector3(corner.x, corner.y, 0.0))
			floor_points.append(inner.back() + depth)
	for i in inner.size():
		var j := (i + 1) % inner.size()
		if sheet[i] == sheet[j]:
			m._face([sheet[i], outer[j], outer[i]], Vector3.FORWARD, STEEL)
		else:
			m._face([sheet[i], sheet[j], outer[j], outer[i]], Vector3.FORWARD, STEEL)
		var bevel_normal := (inner[i] - outer[i]).cross(outer[j] - outer[i]).normalized()
		m._face([outer[i], outer[j], inner[j], inner[i]], bevel_normal, metal)
		var edge := inner[j] - inner[i]
		m._face([inner[i], inner[j], floor_points[j], floor_points[i]], Vector3(-edge.y, edge.x, 0), DARK)
	m._face(floor_points, Vector3.FORWARD, Color("0e1417"))


static func _sheet_with_holes(m: PartMesh, axis: int, plane: float, thickness: float, outer: Rect2, holes: Array[Rect2], color: Color) -> void:
	var us := _unique_cuts(outer.position.x, outer.end.x, holes, true)
	var vs := _unique_cuts(outer.position.y, outer.end.y, holes, false)
	for i in us.size() - 1:
		var u0 := us[i]
		var u1 := us[i + 1]
		if u1 - u0 < 0.0005:
			continue
		for j in vs.size() - 1:
			var v0 := vs[j]
			var v1 := vs[j + 1]
			if v1 - v0 < 0.0005:
				continue
			var mid := Vector2((u0 + u1) * 0.5, (v0 + v1) * 0.5)
			var in_hole := false
			for hole in holes:
				if hole.has_point(mid):
					in_hole = true
					break
			if not in_hole:
				m.box(m.orient(axis, mid.x, mid.y, plane), m.orient(axis, u1 - u0, v1 - v0, thickness).abs(), color)


static func _unique_cuts(lo: float, hi: float, holes: Array[Rect2], use_x: bool) -> Array[float]:
	var raw: Array[float] = [lo, hi]
	for hole in holes:
		var a := hole.position.x if use_x else hole.position.y
		var b := hole.end.x if use_x else hole.end.y
		if a > lo and a < hi:
			raw.append(a)
		if b > lo and b < hi:
			raw.append(b)
	raw.sort()
	var cuts: Array[float] = []
	for value in raw:
		if cuts.is_empty() or value - cuts.back() > 0.0003:
			cuts.append(value)
	return cuts


static func _frame(m: PartMesh, axis: int, center: Vector3, outer: Vector2, opening: Vector2, thickness: float, color: Color) -> void:
	var rim := (outer - opening) * 0.5
	for side: float in [-1.0, 1.0]:
		var x := side * (opening.x + rim.x) * 0.5
		var y := side * (opening.y + rim.y) * 0.5
		m.box(center + m.orient(axis, x, 0.0, 0.0), m.orient(axis, rim.x, outer.y, thickness), color)
		m.box(center + m.orient(axis, 0.0, y, 0.0), m.orient(axis, opening.x, rim.y, thickness), color)


static func _grille(m: PartMesh, axis: int, center: Vector3, diameter: float) -> void:
	for fraction: float in [0.24, 0.43, 0.62, 0.81, 1.0]:
		var size := diameter * fraction
		m.ring(axis, center, Vector2(size, size), 0.0014, EDGE, 1.0 - 0.0032 / size, 28)
	for i in 2:
		var crossbar := Vector2(diameter, 0.002) if i == 0 else Vector2(0.002, diameter)
		m.box(center, m.orient(axis, crossbar.x, crossbar.y, 0.002), EDGE)
