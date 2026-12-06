extends RefCounted

const COOLER := preload("res://assets/precision/noctua_nh_d15s.scn")
const PSU := preload("res://assets/precision/msi_mpg_a850g_pcie5.scn")
const FAN := preload("res://assets/precision/arctic_p12_pwm_pst.scn")
const PartMesh := preload("res://catalog/catalog_part_model.gd").PartMesh
const Collision := preload("res://assembly/precision_collision.gd")
const PSU_PLATE_THICKNESS := 0.002
# ATX12V rear pattern, in the PSU's local height/width plane (metres).
const PSU_SCREW_YZ := [Vector2(0.037, -0.069), Vector2(-0.027, -0.069), Vector2(0.037, 0.069), Vector2(-0.037, 0.045)]
const PSU_PORTS := {&"board": "MB 18-pin housing", &"cpu_1": "CPU PCIe 8-pin A housing", &"cpu_2": "CPU PCIe 8-pin B housing", &"gpu": "PCIe Gen 5 16-pin housing"}


## The baked scenes use meters, with Y = 0 at the base and X/Z centered.
## Place each model in the same center-origin frame as the workbench part.
static func populate(model: Node3D, id: StringName, size: Vector3) -> bool:
	var scene: PackedScene
	var orientation := Basis.IDENTITY
	var half_height := size.y * 0.5
	match id:
		&"standoff":
			scene = preload("res://assets/assembly_library/mounts/unc_6_32_standoff_65.scn")
			# The baked origin is the stud tip. Seat the hex shoulder on the tray rim.
			half_height = 0.0025
		&"cooler":
			scene = COOLER
		&"psu":
			scene = PSU
			# In the part frame IEC is -X, modular is +X and intake is +Y.
			# The workbench rolls the seated unit with the case; the tray unit lies flat.
			orientation = Basis(Vector3.UP, -PI * 0.5)
		&"fan":
			scene = FAN
			# Open intake faces inward (+X); the support arms face the rear exhaust (-X).
			orientation = Basis(Vector3.BACK, -PI * 0.5)
			half_height = size.x * 0.5
		_:
			return false
	var instance := scene.instantiate() as Node3D
	instance.name = "PrecisionKitModel"
	instance.transform = Transform3D(orientation, orientation * (Vector3.DOWN * half_height))
	model.add_child(instance)
	if id == &"cooler":
		# Turn the SecuFirm crossbar to meet the two studs on this AM5 kit.
		var crossbar_orientation := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
		for name in ["SecuFirm bridge", "SecuFirm spring screw", "SecuFirm spring screw_001"]:
			var piece := instance.get_node(name) as Node3D
			piece.transform = crossbar_orientation * piece.transform
	if id == &"psu":
		# Both baked sheet-metal backings cover the terminals. Recess the panels
		# into the enclosure, keeping the bezels, contacts and outer flanges fixed.
		(instance.get_node("IEC and switch steel panel") as Node3D).position.z -= 0.0032
		(instance.get_node("Modular connector face") as Node3D).position.z += 0.0036
		add_psu_plate(model, size)
		var rating := MeshInstance3D.new()
		rating.mesh = preload("res://assets/precision/a850g_side_label.res")
		rating.name = "RatingLabel"
		rating.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rating.rotation.y = PI
		rating.position.z = -size.z * 0.5 - 0.0002
		model.add_child(rating)
	return true


static func cooler_volumes(model: Node3D, collision: Collision) -> Array[Collision.Volume]:
	# Use the baked pieces' bounds to retain the steps under each tower and
	# cover the fan ears and mounting bridge below the fins.
	var kit := model.get_node("PrecisionKitModel") as Node3D
	var volumes: Array[Collision.Volume] = []
	for piece: MeshInstance3D in kit.get_children():
		var pose := kit.transform * piece.transform
		match String(piece.name).get_slice("_", 0):
			"Noctua cooler marking", "Corner fan web", "Motor suspension arm":
				continue
			var name when name.begins_with("Nickel-plated heatpipe"):
				var faces := collision.pose_mesh_faces(pose, piece.mesh.get_faces())
				_add_heatpipe_volumes(volumes, faces, pose * piece.get_aabb())
			_:
				volumes.append(collision.box(pose * piece.get_aabb()))
	return volumes


static func _add_heatpipe_volumes(volumes: Array[Collision.Volume], faces: PackedVector3Array, bounds: AABB) -> void:
	# Split the pipe at the edges of the contact base so the rising ends leave
	# room for the AM5 lever and the motherboard heatsinks.
	var radius := bounds.get_center().length() + bounds.size.length() * 0.5
	for interval: Vector2 in [Vector2(-INF, -0.020), Vector2(-0.020, 0.020), Vector2(0.020, INF)]:
		var points := PackedVector3Array()
		for index in range(0, faces.size(), 3):
			var a := faces[index]
			var b := faces[index + 1]
			var c := faces[index + 2]
			if maxf(a.z, maxf(b.z, c.z)) < interval.x or minf(a.z, minf(b.z, c.z)) > interval.y:
				continue
			points.append(a)
			points.append(b)
			points.append(c)
		var shape := ConvexPolygonShape3D.new()
		shape.points = points
		volumes.append(Collision.Volume.new(shape, Transform3D.IDENTITY, radius))


static func psu_socket(model: Node3D, housing_name: String) -> Vector3:
	var housing := model.get_node("PrecisionKitModel").get_node(NodePath(housing_name)) as MeshInstance3D
	var bounds := housing.get_aabb()
	var world_bounds := housing.global_transform * bounds
	return Vector3(world_bounds.end.x, world_bounds.get_center().y, world_bounds.get_center().z)


static func add_psu_plate(model: Node3D, size: Vector3) -> void:
	# Split the detachable rear carrier into strips around the screw openings.
	var plate := PartMesh.new(Vector3.ONE)
	var steel := Color("454c50")
	var edges := [-0.082, -0.062, 0.062, 0.082]
	var levels := [-0.043, -0.033, 0.033, 0.043]
	var hole_radius := 0.003
	for yz: Vector2 in PSU_SCREW_YZ:
		for side: float in [-1.0, 1.0]:
			edges.append(yz.y + side * hole_radius)
			levels.append(yz.x + side * hole_radius)
	edges.sort()
	levels.sort()
	for row in range(1, levels.size()):
		for col in range(1, edges.size()):
			var y: float = (levels[row - 1] + levels[row]) * 0.5
			var z: float = (edges[col - 1] + edges[col]) * 0.5
			var height: float = levels[row] - levels[row - 1]
			var width: float = edges[col] - edges[col - 1]
			if height < 0.00001 or width < 0.00001 or (absf(y) < 0.033 and absf(z) < 0.062):
				continue
			var cut := false
			for yz: Vector2 in PSU_SCREW_YZ:
				if absf(y - yz.x) < hole_radius and absf(z - yz.y) < hole_radius:
					cut = true
					break
			if not cut:
				plate.box(Vector3(0, y, z), Vector3(PSU_PLATE_THICKNESS, height, width), steel)
	# Integral grip ears leave the power rocker and inlet opening exposed.
	for side: float in [-1.0, 1.0]:
		plate.box(Vector3(0, 0.019, 0.056 * side), Vector3(PSU_PLATE_THICKNESS, 0.016, 0.012), steel)
	for yz: Vector2 in PSU_SCREW_YZ:
		plate.ring(0, Vector3(0, yz.x, yz.y), Vector2.ONE * hole_radius * 2, PSU_PLATE_THICKNESS, steel, 0.60, 18)
	plate.size = Vector3(PSU_PLATE_THICKNESS, 0.086, 0.164)
	var carrier := plate.finish()
	carrier.name = "RearCarrier"
	carrier.position.x = -(size.x + PSU_PLATE_THICKNESS) * 0.5
	model.add_child(carrier)
