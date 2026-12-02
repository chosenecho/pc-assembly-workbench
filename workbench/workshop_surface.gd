extends RefCounted

## Physical finishes for the existing workbench. All dimensions are in metres.
## The print atlas is a native Godot texture with mipmaps and no import-time dependencies.
const SCREEN: Texture2D = preload("res://assets/workshop/service_screen.res")
const PartMesh := preload("res://catalog/catalog_part_model.gd").PartMesh
const TABLE_CENTER := Vector3(-0.13, 0.825, 0.0)
const MAT_CENTER := Vector3(-0.49, 0.873, 0.01)
const CASE_BED_SIZE := Vector3(0.620, 0.004, 0.600)
const ATLAS_SIZE := Vector2(3192, 1320)
const COMPONENT_PRINT := Rect2(0, 0, 1912, 1320)
const CASE_PRINT := Rect2(1952, 0, 1240, 1200)

# Mesh-local coordinates map the two prints independently of the BoxMesh UV atlas.
const MAT_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform sampler2D screen : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 print_origin;
uniform vec2 print_size;
uniform vec3 mat_size;
uniform vec4 edge_color : source_color;
varying vec3 vertex_local;
varying float top_face;
void vertex() {
	vertex_local = VERTEX;
	top_face = NORMAL.y;
}
void fragment() {
	vec2 uv = clamp(vertex_local.xz / mat_size.xz + 0.5, vec2(0.0), vec2(1.0));
	vec3 ink = texture(screen, print_origin + uv * print_size).rgb;
	float ply = smoothstep(mat_size.y * 0.12, mat_size.y * 0.32, vertex_local.y);
	ALBEDO = mix(edge_color.rgb * (0.76 + 0.30 * ply), ink, step(0.8, top_face));
	ROUGHNESS = 0.9;
	SPECULAR = 0.22;
}
"""

# The right-hand margin of the print atlas holds one length of timber grain.
# Keep the gradients continuous across repeated staves for oblique/headset views.
const TIMBER_SHADER := """
shader_type spatial;
uniform sampler2D screen : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 steel : source_color;
uniform vec4 bead : source_color;
varying vec3 p;
varying vec3 n;
void vertex() {
	p = VERTEX;
	n = NORMAL;
}
float stave_seed(float x) {
	return fract(sin(x * 37.09 + 4.8) * 753.32);
}
vec3 grain(vec2 face) {
	float band = floor(face.y);
	float seed = stave_seed(band);
	vec2 uv = vec2(fract(face.x + seed * 0.86), fract(face.y));
	vec2 tile_size = vec2(1226.0, 98.0) / vec2(3192.0, 1320.0);
	vec2 tile_origin = vec2(1959.0, 1211.0) / vec2(3192.0, 1320.0);
	vec3 timber = textureGrad(screen, tile_origin + uv * tile_size, dFdx(face) * tile_size, dFdy(face) * tile_size).rgb;
	float radius = min(uv.y, 1.0 - uv.y);
	float joint = 1.0 - smoothstep(0.002, 0.016 + fwidth(face.y) * 0.45, radius);
	return timber * (0.91 + seed * 0.16 - 0.12 * joint);
}
void fragment() {
	bool top = n.y > 0.8;
	vec2 face = vec2((p.x + 0.93) / 1.12, (p.z + 0.385) / 0.072);
	if (!top) {
		face = abs(n.x) > 0.8 ? vec2((p.z + 0.385) / 0.80, p.y / 0.062 + 4.0) : vec2((p.x + 0.93) / 1.12, p.y / 0.062 + 6.0);
	}
	vec3 timber = grain(face);
	if (top) {
		// The visible edge of the clear coat catches light within the last 2 mm.
		float inset = min(0.93 - abs(p.x), 0.385 - abs(p.z));
		timber *= 1.0 + 0.055 * (1.0 - smoothstep(0.0005, 0.0022, inset));
	} else if (p.y < 0.006 || n.y < -0.8) {
		// Powder-coated underskirt and the recessed bead below the 39 mm wood edge.
		float edge = 1.0 - smoothstep(0.0007, 0.0021 + fwidth(p.y) * 0.35, abs(p.y - 0.001));
		timber = mix(steel.rgb, bead.rgb, 0.58 * edge);
	} else {
		timber *= 0.91;
	}
	ALBEDO = timber;
	ROUGHNESS = (top || p.y > 0.006) ? 0.70 : 0.82;
	SPECULAR = 0.28;
}
"""

const FLOOR_SHADER := """
shader_type spatial;
uniform vec4 slab : source_color;
uniform vec4 joint_ink : source_color;
varying vec3 p;
void vertex() { p = VERTEX; }
void fragment() {
	vec2 uv = (p.xz + vec2(0.17, 0.10)) / 0.70;
	vec2 pos = fract(uv);
	vec2 dist = min(pos, 1.0 - pos) * 0.70;
	float d = min(dist.x, dist.y);
	float aa = max(0.0003, fwidth(d));
	float joint = 1.0 - smoothstep(0.0009, 0.0017 + aa * 0.65, d);
	float tile = fract(sin(dot(floor(uv), vec2(19.14, 41.83))) * 814.38);
	float figure = 0.022 * sin(p.x * 5.6 + sin(p.z * 8.8)) + 0.012 * sin(p.x * 15.0 - p.z * 7.7);
	ALBEDO = mix(slab.rgb * (0.90 + 0.11 * tile + figure), joint_ink.rgb, joint * 0.78);
	ROUGHNESS = 0.94;
	SPECULAR = 0.14;
}
"""

const WALL_SHADER := """
shader_type spatial;
uniform vec4 upper : source_color;
uniform vec4 lower : source_color;
uniform vec4 trim : source_color;
varying float h;
void vertex() { h = VERTEX.y + 1.25; }
void fragment() {
	float aa = max(0.0008, fwidth(h));
	vec3 paint = mix(lower.rgb, upper.rgb, smoothstep(0.995 - aa, 0.995 + aa, h));
	float stripe = (1.0 - smoothstep(0.003, 0.004 + aa, abs(h - 1.010))) * 0.75;
	paint = mix(paint, trim.rgb, stripe);
	paint *= 0.73 + 0.27 * smoothstep(0.075, 0.086, h);
	ALBEDO = paint;
	ROUGHNESS = 0.92;
}
"""

const PEGBOARD_SHADER := """
shader_type spatial;
uniform vec4 enamel : source_color;
uniform vec4 inside : source_color;
varying vec3 p;
varying float front;
void vertex() { p = VERTEX; front = NORMAL.z; }
void fragment() {
	vec2 pitch = (p.xy + vec2(0.006, 0.002)) / 0.032;
	float r = length(fract(pitch + 0.5) - 0.5) * 0.032;
	float aa = clamp(fwidth(r), 0.00025, 0.003);
	float holes = (1.0 - smoothstep(0.0020 - aa * 0.5, 0.0027 + aa * 0.5, r)) * step(0.8, front);
	ALBEDO = mix(enamel.rgb, inside.rgb, holes * 0.88);
	ROUGHNESS = 0.78;
}
"""


static func dress(game: Node3D) -> void:
	if game.has_node(^"WorkshopSurface"):
		return
	var workshop := Node3D.new()
	workshop.name = "WorkshopSurface"
	game.add_child(workshop)

	var component_mat := _box_at(game, MAT_CENTER)
	if component_mat:
		var size := (component_mat.mesh as BoxMesh).size
		component_mat.material_override = _print(size, COMPONENT_PRINT)
	var tabletop := _box_at(game, TABLE_CENTER)
	if tabletop:
		var finish := _material(TIMBER_SHADER)
		finish.set_shader_parameter(&"screen", SCREEN)
		finish.set_shader_parameter(&"steel", Color("343f42"))
		finish.set_shader_parameter(&"bead", Color("75807a"))
		tabletop.material_override = finish

	# A 4 mm support sits between the tabletop (0.870) and case sole (0.880).
	var bed := PartMesh.new(Vector3.ONE)
	bed.chamfer(Vector3.ZERO, CASE_BED_SIZE, 0.009, Color.WHITE)
	var bed_mesh := _install_batch(workshop, "ChassisServiceBed", bed)
	bed_mesh.position = Vector3(0.355, 0.872, 0.0)
	bed_mesh.material_override = _print(CASE_BED_SIZE, CASE_PRINT)
	_bench_frame(workshop)
	_room(game, workshop)


# The bench constructor places loose MeshInstances directly under the root and
# places solid surfaces inside StaticBodies. Resolve by their known physical anchors.
static func _box_at(game: Node3D, at: Vector3) -> MeshInstance3D:
	for node in game.get_children():
		if not node is Node3D or not (node as Node3D).position.is_equal_approx(at):
			continue
		if node is MeshInstance3D and node.mesh is BoxMesh:
			return node
		if node is StaticBody3D:
			for child in node.get_children():
				if child is MeshInstance3D and child.mesh is BoxMesh:
					return child
	return null


static func _material(source: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = source
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


static func _print(size: Vector3, area: Rect2) -> ShaderMaterial:
	var finish := _material(MAT_SHADER)
	finish.set_shader_parameter(&"screen", SCREEN)
	# Half a texel keeps sampling within the print at the cut edge of the rubber.
	finish.set_shader_parameter(&"print_origin", (area.position + Vector2(0.5, 0.5)) / ATLAS_SIZE)
	finish.set_shader_parameter(&"print_size", (area.size - Vector2.ONE) / ATLAS_SIZE)
	finish.set_shader_parameter(&"mat_size", size)
	finish.set_shader_parameter(&"edge_color", Color("1b2e32"))
	return finish


static func _box(parent: Node3D, label: String, at: Vector3, size: Vector3, finish: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.position = at
	instance.mesh = mesh
	instance.material_override = finish
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


# Reuse the catalog's vertex-color batcher; restore its center in bench space.
static func _install_batch(parent: Node3D, label: String, geometry: PartMesh) -> MeshInstance3D:
	var bounds := AABB(geometry.vertices[0], Vector3.ZERO)
	for point in geometry.vertices:
		bounds = bounds.expand(point)
	geometry.size = bounds.size
	var built := geometry.finish()
	var instance := built.get_node(^"Geometry") as MeshInstance3D
	built.remove_child(instance)
	built.free()
	instance.name = label
	instance.position = bounds.get_center()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _bench_frame(workshop: Node3D) -> void:
	var frame := PartMesh.new(Vector3.ONE)
	var charcoal := Color("263438")
	var enamel := Color("394749")
	var flange := Color("596260")
	# Folded steel apron, footrest and four adjustable feet inside the existing leg footprint.
	for side_z: float in [-0.31, 0.31]:
		frame.box(Vector3(-0.135, 0.754, side_z), Vector3(1.61, 0.052, 0.038), enamel)
	for side_x: float in [-0.94, 0.67]:
		frame.box(Vector3(side_x, 0.755, 0.0), Vector3(0.041, 0.051, 0.620), enamel)
		for side_z: float in [-0.31, 0.31]:
			frame.box(Vector3(side_x, 0.019, side_z), Vector3(0.080, 0.026, 0.080), charcoal)
			frame.box(Vector3(side_x, 0.005, side_z), Vector3(0.085, 0.009, 0.085), Color("202a2c"))
	frame.box(Vector3(-0.135, 0.243, -0.31), Vector3(1.61, 0.046, 0.038), enamel)
	# A shallow under-bench drawer leaves the near edge clear for the user's hands.
	frame.box(Vector3(-0.568, 0.702, 0.063), Vector3(0.524, 0.095, 0.495), charcoal)
	frame.box(Vector3(-0.568, 0.699, 0.314), Vector3(0.512, 0.076, 0.012), enamel)
	frame.box(Vector3(-0.568, 0.709, 0.325), Vector3(0.189, 0.011, 0.011), flange)
	for side_x: float in [-0.649, -0.487]:
		frame.box(Vector3(side_x, 0.707, 0.321), Vector3(0.015, 0.018, 0.010), flange)
	# Four compressed rubber pads carry the case's flat steel side at y = 0.880.
	for x: float in [0.174, 0.514]:
		for z: float in [-0.166, 0.139]:
			frame.chamfer(Vector3(x, 0.877, z), Vector3(0.050, 0.006, 0.036), 0.004, charcoal)
	_install_batch(workshop, "BenchFittings", frame)

	# A low-profile 10 mm ESD ground snap lies in its silk-screened ring, clear of the brass standoff.
	var snap := PartMesh.new(Vector3.ONE)
	snap.ring(1, Vector3(0, 0.00065, 0), Vector2(0.015, 0.015), 0.0013, charcoal, 0.0, 22)
	snap.ring(1, Vector3(0, 0.00165, 0), Vector2(0.011, 0.011), 0.0014, Color("a8aca0"), 0.0, 22)
	snap.ring(1, Vector3(0, 0.0027, 0), Vector2(0.008, 0.008), 0.0010, Color("bab59a"), 0.45, 22)
	var ground := _install_batch(workshop, "MatGroundSnap", snap)
	ground.position += MAT_CENTER + Vector3(-0.478 + 0.036, 0.003, -0.330 + 0.607)


static func _room(game: Node3D, workshop: Node3D) -> void:
	var floor_mesh := _box_at(game, Vector3(0.0, -0.08, 0.0))
	if floor_mesh:
		var floor_finish := _material(FLOOR_SHADER)
		floor_finish.set_shader_parameter(&"slab", Color("3c4a50"))
		floor_finish.set_shader_parameter(&"joint_ink", Color("273238"))
		floor_mesh.material_override = floor_finish
	var paint := _material(WALL_SHADER)
	paint.set_shader_parameter(&"lower", Color("34484c"))
	paint.set_shader_parameter(&"upper", Color("667576"))
	paint.set_shader_parameter(&"trim", Color("9a9d89"))
	for at: Vector3 in [Vector3(-2.5, 1.25, 0), Vector3(2.5, 1.25, 0), Vector3(0, 1.25, -2.5), Vector3(0, 1.25, 2.5)]:
		var wall := _box_at(game, at)
		if wall:
			wall.material_override = paint

	# Shallow storage is mounted against the far wall. It has no physics or input nodes.
	var rack := PartMesh.new(Vector3.ONE)
	var housing := Color("2b3b40")
	var door := Color("42585a")
	var hardware := Color("767e76")
	rack.box(Vector3(-0.54, 1.525, -2.414), Vector3(1.18, 0.696, 0.063), housing)
	rack.box(Vector3(-0.54, 1.170, -2.373), Vector3(1.20, 0.029, 0.138), door)
	rack.box(Vector3(-0.54, 1.184, -2.312), Vector3(1.19, 0.015, 0.012), housing)
	for x: float in [-0.911, -0.815, -0.719, -0.303, -0.207]:
		rack.box(Vector3(x, 1.469, -2.358), Vector3(0.008, 0.010, 0.043), hardware)
		rack.box(Vector3(x, 1.480, -2.338), Vector3(0.008, 0.030, 0.007), hardware)
	rack.box(Vector3(0.615, 1.523, -2.356), Vector3(0.996, 0.698, 0.180), housing)
	for x: float in [0.372, 0.858]:
		rack.box(Vector3(x, 1.524, -2.257), Vector3(0.474, 0.669, 0.022), door)
		rack.box(Vector3(x, 1.255, -2.239), Vector3(0.153, 0.015, 0.018), hardware)
	rack.box(Vector3(-0.535, 1.911, -2.371), Vector3(1.196, 0.057, 0.146), housing)
	_install_batch(workshop, "WallCabinetAndRail", rack)
	var perforation := _material(PEGBOARD_SHADER)
	perforation.set_shader_parameter(&"enamel", Color("486064"))
	perforation.set_shader_parameter(&"inside", Color("1d2c31"))
	_box(workshop, "PerforatedToolBoard", Vector3(-0.54, 1.527, -2.380), Vector3(1.157, 0.671, 0.012), perforation)
	var diffuser := StandardMaterial3D.new()
	diffuser.albedo_color = Color("e3dbc4")
	diffuser.emission_enabled = true
	diffuser.emission = Color("ceb78b")
	diffuser.emission_energy_multiplier = 0.38
	_box(workshop, "StripLightDiffuser", Vector3(-0.535, 1.894, -2.299), Vector3(1.124, 0.016, 0.007), diffuser)
