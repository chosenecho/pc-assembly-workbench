extends Area3D

enum State { TRAY, STORED, SEATED, FASTENED }

const DEFINITION_ID := "fractal.north.mainboard_screw"
const HEAD_RADIUS := 0.0032
const SHANK_LENGTH := 0.0055
const PICK_SIZE := Vector3(0.022, 0.018, 0.022)
const SEATED_LIFT := Vector3.UP * 0.003

var serial: int
var definition_id: String
var state := State.TRAY
var tray_position: Vector3
var session_parent: Node3D
var tighten_animation: Tween


func setup(number: int, home: Vector3, threads_per_inch: float, screw_definition: String = DEFINITION_ID) -> void:
	serial = number
	definition_id = screw_definition
	name = "BoardScrew_%02d" % number
	tray_position = home
	session_parent = get_parent() as Node3D
	collision_mask = 0
	set_meta(&"kind", &"board_screw")
	set_meta(&"part_id", &"")
	set_meta(&"definition_id", definition_id)
	var collider := CollisionShape3D.new()
	var hitbox := BoxShape3D.new()
	hitbox.size = PICK_SIZE
	collider.shape = hitbox
	add_child(collider)
	build_mesh(0.0254 / threads_per_inch)
	reset_to_tray()


func reset_to_tray() -> void:
	if tighten_animation:
		tighten_animation.kill()
		tighten_animation = null
	move_to(session_parent, tray_position, Vector3(PI / 2.0, serial * 1.39, 0))
	state = State.TRAY
	show()


func store() -> void:
	state = State.STORED
	collision_layer = 0
	hide()


func seat(at: Vector3) -> void:
	move_to(session_parent, at + SEATED_LIFT, Vector3.ZERO)
	state = State.SEATED
	show()


func tighten() -> void:
	state = State.FASTENED
	tighten_animation = create_tween().set_parallel(true)
	tighten_animation.tween_property(self, "position", position - SEATED_LIFT, 0.27)
	tighten_animation.tween_property(self, "rotation:y", TAU * 1.25, 0.27)


func move_to(parent: Node3D, at: Vector3, angles: Vector3) -> void:
	if get_parent() != parent:
		reparent(parent, false)
	position = at
	rotation = angles


func build_mesh(pitch: float) -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("99a5af")
	steel.metallic = 0.45
	steel.roughness = 0.38
	add_cylinder(HEAD_RADIUS, HEAD_RADIUS * 0.88, 0.00165, 0.000825, steel)
	add_cylinder(0.00135, 0.00118, SHANK_LENGTH, -SHANK_LENGTH * 0.5, steel)
	var groove := StandardMaterial3D.new()
	groove.albedo_color = Color("2c333a")
	for angle in [0.0, PI / 2.0]:
		var slot := BoxMesh.new()
		slot.size = Vector3(0.0028, 0.00008, 0.00052)
		var recess := add_mesh(slot, groove)
		recess.position.y = 0.00166
		recess.rotation.y = angle
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spans := ceili((SHANK_LENGTH - 0.0008) / pitch * 18.0)
	for index in spans:
		var lower := thread_section(index / 18.0, pitch)
		var upper := thread_section((index + 1) / 18.0, pitch)
		for face in 2:
			for point in [lower[face], upper[face], lower[face + 1], lower[face + 1], upper[face], upper[face + 1]]:
				surface.add_vertex(point)
	surface.generate_normals()
	add_mesh(surface.commit(), steel)


func thread_section(turn: float, pitch: float) -> PackedVector3Array:
	var angle := turn * TAU
	var direction := Vector3(cos(angle), 0, sin(angle))
	var y := -0.00036 - turn * pitch
	return PackedVector3Array([
		direction * 0.00129 + Vector3.UP * (y + 0.00018),
		direction * 0.00175 + Vector3.UP * y,
		direction * 0.00124 + Vector3.UP * (y - 0.00018),
	])


func add_cylinder(top: float, bottom: float, height: float, y: float, material: Material) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = top
	cylinder.bottom_radius = bottom
	cylinder.height = height
	cylinder.radial_segments = 24
	add_mesh(cylinder, material).position.y = y


func add_mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	add_child(piece)
	return piece
