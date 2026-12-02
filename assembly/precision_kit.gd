extends RefCounted

const COOLER := preload("res://assets/precision/noctua_nh_d15s.scn")
const PSU := preload("res://assets/precision/msi_mpg_a850g_pcie5.scn")
const FAN := preload("res://assets/precision/arctic_p12_pwm_pst.scn")
const PartMesh := preload("res://catalog/catalog_part_model.gd").PartMesh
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
	if id == &"psu":
		# Both baked sheet-metal backings cover the terminals. Recess the panels
		# into the enclosure, keeping the bezels, contacts and outer flanges fixed.
		(instance.get_node("IEC and switch steel panel") as Node3D).position.z -= 0.0032
		(instance.get_node("Modular connector face") as Node3D).position.z += 0.0036
		add_psu_plate(model, size)
	return true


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
