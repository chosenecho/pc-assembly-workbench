extends RefCounted
## Clean 4-zone relative-anchor workbench layout for Platform 1.
## Left ESD mat spans x in [-0.968, -0.012], z in [-0.320, +0.340], top surface y = 0.876.
## Back row holds low-profile tools & trays so forearms approaching from +Z never snag.

const PCMachine := preload("res://core/pc_machine.gd")

const MAT_Y := 0.876
const BENCH_Y := 0.870
const ZONE_E_CHASSIS := Vector3(0.340, 0.880, 0.000)

# Ergonomic non-overlapping 4-zone staging anchors (all strictly inside the ESD mat!)
const STAGING_ANCHORS := {
	# Zone A: Motherboard Pre-assembly Core (center, generous open perimeter)
	&"board": Vector3(-0.450, MAT_Y, -0.080),
	# Zone B: Large Components (left column + independent NF-A15 fan + near-case fan & front GPU)
	&"cooler": Vector3(-0.805, MAT_Y, -0.100),
	&"cooler_fan": Vector3(-0.155, MAT_Y, 0.080),
	&"psu": Vector3(-0.805, MAT_Y, 0.105),
	&"fan": Vector3(-0.155, MAT_Y, -0.065),
	&"gpu": Vector3(-0.270, MAT_Y, 0.235),
	# Zone C: Small Parts (front-left clean row, clear of forearms)
	&"standoff": Vector3(-0.880, MAT_Y, 0.255),
	&"cpu": Vector3(-0.660, MAT_Y, 0.075),
	&"ram_a": Vector3(-0.625, MAT_Y, 0.235),
	&"ram_b": Vector3(-0.545, MAT_Y, 0.235),
	&"ssd": Vector3(-0.485, MAT_Y, 0.235),
	# Zone D: Back-row Tools & Magnetic Fastener Trays (strictly inside mat, never blocks wrists)
	&"board_screws": Vector3(-0.900, MAT_Y + 0.004, -0.265),
	&"driver_home": Vector3(-0.745, MAT_Y + 0.0102, -0.265),
	&"paste_home": Vector3(-0.595, MAT_Y + 0.016, -0.265),
	&"m2_cover_tray": Vector3(-0.460, MAT_Y + 0.003, -0.265),
	&"cooler_kit_tray": Vector3(-0.155, MAT_Y + 0.002, -0.245),
}

const DRIVER_REST_AREA := Rect2(Vector2(-0.855, -0.305), Vector2(0.240, 0.075))


static func chassis_posture_delta(posture: int, envelope_mm: Dictionary) -> Transform3D:
	var width := float(envelope_mm.width) * 0.001
	var upright_h := float(envelope_mm.height) * 0.001
	var ox := ZONE_E_CHASSIS.x
	var oy := ZONE_E_CHASSIS.y
	var oz := ZONE_E_CHASSIS.z
	match posture:
		PCMachine.ChassisPosture.FLAT_BACK:
			# Rotate 180 deg around X so glass side rests at y=oy and cable back faces +Y.
			var basis := Basis(Vector3.RIGHT, PI)
			return Transform3D(basis, Vector3(0.0, 2.0 * oy + width, 2.0 * oz))
		PCMachine.ChassisPosture.UPRIGHT:
			# Rotate +90 deg around X so rubber feet rest flush on the service bed (y=0.874) and glass faces +Z.
			var basis := Basis(Vector3.RIGHT, PI * 0.5)
			var pivot := Vector3(ox, oy + width * 0.5, oz + upright_h * 0.5)
			var target := Vector3(ox, 0.874, oz)
			return Transform3D(basis, target - basis * pivot)
		_:
			return Transform3D.IDENTITY


static func chassis_posture_transform(posture: int, envelope_mm: Dictionary, _body_mm: Dictionary = {}) -> Transform3D:
	return chassis_posture_delta(posture, envelope_mm) * Transform3D(Basis.IDENTITY, ZONE_E_CHASSIS)


static func build_zone_dividers(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "WorkbenchZoneGuides"
	parent.add_child(root)
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color("52787d")
	line_mat.roughness = 0.85
	var zones := [
		["A · 主板预装区", Vector3(-0.450, MAT_Y + 0.0005, -0.080), Vector2(0.295, 0.340)],
		["B · 大件待装区", Vector3(-0.805, MAT_Y + 0.0005, 0.005), Vector2(0.210, 0.395)],
		["C · 小件与内存区", Vector3(-0.565, MAT_Y + 0.0005, 0.235), Vector2(0.245, 0.165)],
		["D · 工具与托盘条", Vector3(-0.495, MAT_Y + 0.0005, -0.265), Vector2(0.920, 0.095)],
	]
	for entry in zones:
		var title: String = entry[0]
		var center: Vector3 = entry[1]
		var size: Vector2 = entry[2]
		_add_border(root, center, size, line_mat)
		var label := Label3D.new()
		label.text = title
		label.font_size = 24
		label.pixel_size = 0.00040
		label.modulate = Color("8fb5b9")
		label.outline_size = 0
		label.rotation.x = -PI * 0.5
		label.position = center + Vector3(-size.x * 0.5 + 0.010, 0.0008, -size.y * 0.5 + 0.012)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		root.add_child(label)
	return root


static func _add_border(parent: Node3D, center: Vector3, size: Vector2, mat: Material) -> void:
	var t := 0.0018
	var h := 0.0004
	for side: float in [-1.0, 1.0]:
		var horiz := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(size.x, h, t)
		horiz.mesh = hm
		horiz.material_override = mat
		horiz.position = center + Vector3(0.0, 0.0, side * size.y * 0.5)
		horiz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(horiz)
		var vert := MeshInstance3D.new()
		var vm := BoxMesh.new()
		vm.size = Vector3(t, h, size.y)
		vert.mesh = vm
		vert.material_override = mat
		vert.position = center + Vector3(side * size.x * 0.5, 0.0, 0.0)
		vert.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(vert)
