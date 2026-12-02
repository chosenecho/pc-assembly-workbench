extends RefCounted
## Runtime mount for the keyed device ends in the metre-scale cable library.
## Local X spans the pin row, -Y inserts, +Y is the wire exit and +Z is the latch.
## The origin is the middle of the housing, used by selection, the glove and seating.

const ATX := preload("res://assets/assembly_library/cables/cable-atx-24-modular.scn")
const EPS := preload("res://assets/assembly_library/cables/cable-eps-4-plus-4.scn")
const GPU := preload("res://assets/assembly_library/cables/cable-gpu-12-plus-4.scn")
const PWM := preload("res://assets/assembly_library/cables/cable-pwm-extension.scn")
const ATX_HEADER := preload("res://assets/assembly_library/cables/socket-atx-24.scn")
const EPS_HEADER := preload("res://assets/assembly_library/cables/socket-eps-8.scn")
const GPU_HEADER := preload("res://assets/assembly_library/cables/socket-gpu-12-plus-4.scn")
const PWM_HEADER := preload("res://assets/assembly_library/cables/socket-pwm-4.scn")

# Distances along the insertion axis from the authored MATE plane (metres).
const ATX_SPEC := {"scene": ATX, "mate": "MATE_ATX24", "grip": 0.007, "rear": 0.014, "width": 0.05073, "style": &"plug_atx"}
const EPS_SPEC := {"scene": EPS, "mate": "MATE_CPU", "grip": 0.007, "rear": 0.0151, "width": 0.01763, "style": &"plug_eps"}
const GPU_SPEC := {"scene": GPU, "mate": "MATE_GPU16", "grip": 0.008, "rear": 0.0164, "width": 0.0193, "style": &"plug_gpu"}
const PWM_SPEC := {"scene": PWM, "mate": "MATE_PWM_BOARD", "grip": 0.0042, "rear": 0.0084, "width": 0.01035, "style": &"plug_pwm"}
const SPECS := {&"board": ATX_SPEC, &"cpu_1": EPS_SPEC, &"cpu_2": EPS_SPEC, &"gpu": GPU_SPEC, &"cpu_fan": PWM_SPEC, &"rear_fan": PWM_SPEC}

## In classic mode the camera is the hand frame. Project the carrying spot in
## viewport coordinates so changing between perspective and overhead views also
## keeps a millimetre-scale head in frame without scaling its mesh.
class ClassicCarry extends Node3D:
	var cable_id: StringName
	var fixed_anchor: Vector3
	var lead: Node3D

	func _process(_delta: float) -> void:
		var view := get_viewport().get_camera_3d()
		if not view or not is_visible_in_tree():
			return
		var screen := get_viewport().get_visible_rect().size * Vector2(0.70, 0.72)
		global_transform = Transform3D(view.global_basis * Basis(Vector3.RIGHT, deg_to_rad(-52)), view.project_position(screen, 0.24))
		const Connector := preload("res://assembly/cables/cable_connector.gd")
		Connector.route_lead(lead, cable_id, fixed_anchor, global_transform)

static func _extract(scene: PackedScene, mate: String) -> Node3D:
	var harness := scene.instantiate()
	var end := harness.find_child(mate, true, false) as Node3D
	end.get_parent().remove_child(end)
	harness.free()
	return end

static func make(id: StringName) -> Node3D:
	var spec: Dictionary = SPECS[id]
	var plug := Node3D.new()
	plug.name = "Connector"
	var end := _extract(spec.scene, spec.mate)
	end.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.DOWN * float(spec.grip))
	plug.add_child(end)
	return plug

static func orientation(id: StringName) -> Basis:
	if id == &"board":
		return Basis(Vector3.UP, PI / 2.0)
	if id == &"cpu_1" or id == &"cpu_2":
		return Basis(Vector3.UP, PI) # Face the release levers away from the CPU tower.
	return Basis.IDENTITY

static func make_socket(id: StringName) -> Node3D:
	var scene := ATX_HEADER if id == &"board" else EPS_HEADER
	var mate := "MATE_ATX24_001" if id == &"board" else "MATE_EPS8"
	if id == &"gpu":
		scene = GPU_HEADER
		mate = "MATE_GPU16*"
	elif is_fan(id):
		scene = PWM_HEADER
		mate = "MATE_PWM4"
	var root := Node3D.new()
	root.name = "CableSocket_" + str(id)
	var socket := _extract(scene, mate)
	# Both library faces are authored looking out of the interface. Reverse socket
	# depth while retaining the asymmetric pin and guide positions on its face.
	socket.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.UP), Vector3.ZERO)
	root.add_child(socket)
	return root

static func is_fan(id: StringName) -> bool:
	return id == &"cpu_fan" or id == &"rear_fan"

static func seated_offset(id: StringName) -> float:
	# On the PWM header, the male pins enter the wells until the nylon base stops
	# the housing. Mini-Fit and GPU tongues sit below their socket lip.
	var insertion := 0.0042 if is_fan(id) else (0.005 if id == &"gpu" else 0.003)
	return float(SPECS[id].grip) - insertion

static func new_lead(parent: Node3D, id: StringName) -> Node3D:
	var lead := Node3D.new()
	parent.add_child(lead)
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.00115 if is_fan(id) else 0.0028
	cylinder.bottom_radius = cylinder.top_radius
	cylinder.radial_segments = 10
	cylinder.rings = 0
	cylinder.height = 1.0
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("394047")
	for i in 4:
		var segment := MeshInstance3D.new()
		segment.mesh = cylinder
		segment.material_override = material
		lead.add_child(segment)
	var breakout := MultiMeshInstance3D.new()
	breakout.name = "WireTails"
	breakout.multimesh = _tails(id)
	breakout.material_override = material
	lead.add_child(breakout)
	return lead

static func _tails(id: StringName) -> MultiMesh:
	# A short straight exit at each real terminal, then a fan-in to the loom.
	# Instances are authored in grip space once. Only their parent frame follows the hand.
	var spec: Dictionary = SPECS[id]
	var columns := 12 if id == &"board" else (6 if id == &"gpu" else 4)
	var rows := 1 if is_fan(id) else 2
	var pitch := 0.00254 if is_fan(id) else (0.003 if id == &"gpu" else 0.0042)
	var rear := float(spec.rear) - float(spec.grip)
	var exits: Array[Vector3] = []
	for row in rows:
		for col in columns:
			var exit := Vector3((col - (columns - 1) * 0.5) * pitch, rear, (row - (rows - 1) * 0.5) * pitch)
			if id == &"cpu_1" or id == &"cpu_2":
				exit.x += -0.00025 if col < 2 else 0.00025
				if col < 2:
					exit.y -= 0.0011
			exits.append(exit)
	if id == &"gpu":
		for pin in 4:
			exits.append(Vector3((pin - 1.5) * 0.00145, 0.0001, 0.00412))
	var wire := CylinderMesh.new()
	wire.top_radius = 0.00048 if is_fan(id) else 0.00082
	wire.bottom_radius = wire.top_radius
	wire.height = 1.0
	wire.radial_segments = 8
	wire.rings = 0
	var bundle := MultiMesh.new()
	bundle.transform_format = MultiMesh.TRANSFORM_3D
	bundle.mesh = wire
	bundle.instance_count = exits.size() * 2
	for index in exits.size():
		var exit := exits[index] - Vector3.UP * 0.0003
		var stem := exit + Vector3.UP * (0.002 if is_fan(id) else 0.003)
		var join := Vector3(exit.x * 0.06, rear + (0.010 if is_fan(id) else 0.019), exit.z * 0.15)
		bundle.set_instance_transform(index * 2, _span(exit, stem))
		bundle.set_instance_transform(index * 2 + 1, _span(stem, join))
	return bundle

static func _span(a: Vector3, b: Vector3) -> Transform3D:
	var delta := b - a
	var basis := Basis(Quaternion(Vector3.UP, delta.normalized()))
	return Transform3D(basis.scaled_local(Vector3(1, delta.length(), 1)), (a + b) * 0.5)

static func route_lead(lead: Node3D, id: StringName, anchor: Vector3, plug: Transform3D) -> void:
	var spec: Dictionary = SPECS[id]
	var turn := plug * (Vector3.UP * (float(spec.rear) - float(spec.grip) + (0.010 if is_fan(id) else 0.019)))
	(lead.get_node("WireTails") as MultiMeshInstance3D).global_transform = plug
	# Carry slack above the work, with a tangent along the terminal breakout.
	var rise := clampf(anchor.distance_to(turn) * 0.19, 0.006, 0.047)
	var apex := maxf(anchor.y, turn.y) + rise
	var p1 := Vector3(anchor.x, apex, anchor.z)
	var p2 := turn + plug.basis.y * rise
	var previous := anchor
	for i in 4:
		var point := anchor.bezier_interpolate(p1, p2, turn, float(i + 1) * 0.25)
		var segment := lead.get_child(i) as MeshInstance3D
		var span := point - previous
		var length := span.length()
		segment.visible = length > 0.0001
		if segment.visible:
			segment.global_transform = _span(previous, point)
		previous = point
