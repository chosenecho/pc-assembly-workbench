extends RefCounted
## Catalog previews use meters and a centered origin. X is width, Y is vertical,
## and Z is depth. GPU and DIMM X follows the long edge. Boards lie in X/Z.

const BLACK := Color("171c24")
const DARK := Color("282e38")
const GRAY := Color("505965")
const SILVER := Color("a7b2be")
const LIGHT := Color("d7e0e7")
const PCB := Color("234d45")
const GREEN := Color("38755d")
const GOLD := Color("caa551")
const COPPER := Color("bc784e")
const BLUE := Color("5085ac")
const RUBBER := Color("353942")
const GLASS := Color("324e60")
const LABEL := Color("dae0dc")


static func build(entry: Dictionary) -> Node3D:
	var category: String = str(entry.get("category", "")).strip_edges().to_lower().replace("_", "-")
	var form: String = (str(entry.get("variant", "")) + " " + str(entry.get("name", ""))).to_lower()
	var raw_features: Variant = entry.get("features", {})
	var features: Dictionary = raw_features if raw_features is Dictionary else {}
	var size: Vector3 = _dimensions(entry.get("size_mm", []))
	var mesh := PartMesh.new(size)
	match category:
		"video-card", "gpu", "oem-gpu-option":
			_gpu(mesh, form, features)
		"motherboard":
			_board(mesh, form, features)
		"cpu":
			_cpu(mesh, form)
		"memory", "memory-ddr4", "memory-ddr5":
			_memory(mesh, form)
		"internal-hard-drive", "hdd", "ssd-sata", "ssd-nvme", "external-hard-drive":
			_storage(mesh, category, form)
		"cpu-cooler", "cpu-cooler-air", "cpu-cooler-liquid":
			_cooler(mesh, category, form)
		"case-fan":
			_fan_frame(mesh, Vector3.ZERO, Vector3.ONE, form.contains("rgb"))
		"case":
			_case(mesh, form, features)
		"case-accessory":
			_case_accessory(mesh, form)
		"power-supply", "psu":
			_psu(mesh, form)
		"fan-controller":
			_controller(mesh)
		"wired-network-card", "wireless-network-card", "sound-card", "network-adapter":
			_expansion(mesh, category, form)
		"optical-drive":
			_optical(mesh, form)
		"thermal-paste":
			_paste(mesh)
		"ups":
			_ups(mesh)
		"headphones":
			_headphones(mesh, form)
		"keyboard":
			_keyboard(mesh, form)
		"monitor":
			_monitor(mesh, form)
		"mouse", "accessory-mouse":
			_mouse(mesh)
		"speakers":
			_speaker(mesh)
		"webcam":
			_webcam(mesh)
		_:
			mesh.box(Vector3.ZERO, Vector3.ONE, DARK)
	return mesh.finish()


static func _dimensions(raw: Variant) -> Vector3:
	var valid_array: bool = raw is Array or raw is PackedFloat32Array or raw is PackedFloat64Array or raw is PackedInt32Array or raw is PackedInt64Array
	var result := Vector3(0.1, 0.02, 0.1)
	if valid_array and raw.size() == 3:
		for axis in 3:
			var value: Variant = raw[axis]
			if (value is int or value is float) and is_finite(float(value)) and float(value) > 0.0:
				result[axis] = float(value) * 0.001
	return result


static func _gpu(m: PartMesh, form: String, features: Dictionary) -> void:
	var count: int = clampi(roundi(m.size.x / 0.105), 1, 3)
	var fans: Variant = features.get("fan_count", features.get("Fan Count"))
	if fans is int or fans is float or (fans is String and fans.is_valid_int()):
		count = clampi(int(fans), 0, 4)
	if form.contains("passive") or form.contains("fanless"):
		count = 0
	var blower: bool = form.contains("blower") or form.contains("turbo")
	if blower and count > 0:
		count = 1
	m.box(Vector3(0.015, 0.03, -0.31), Vector3(0.92, 0.8, 0.10), PCB)
	m.box(Vector3(0.025, 0.035, -0.41), Vector3(0.92, 0.79, 0.10), GRAY)
	m.box(Vector3(-0.472, 0.0, 0.0), Vector3(0.050, 1.0, 0.91), SILVER)
	m.box(Vector3(0.03, 0.05, 0.08), Vector3(0.94, 0.83, 0.73), DARK)
	for i in 17:
		var x: float = -0.384 + float(i) * 0.051
		m.box(Vector3(x, 0.463, 0.04), Vector3(0.019, 0.059, 0.55), SILVER)
		m.box(Vector3(x, -0.381, 0.04), Vector3(0.019, 0.036, 0.53), GRAY)
	for i in 3:
		m.box(Vector3(-0.494, 0.25 - float(i) * 0.19, -0.22), Vector3(0.010, 0.105, 0.28), BLACK)
		m.box(Vector3(-0.497, 0.25 - float(i) * 0.19, -0.22), Vector3(0.006, 0.021, 0.18), BLUE)
	for i in 5:
		m.box(Vector3(-0.496, 0.32 - float(i) * 0.12, 0.20), Vector3(0.008, 0.051, 0.18), BLACK)
	for i in 14:
		if i != 3:
			m.box(Vector3(-0.32 + float(i) * 0.030, -0.458, -0.31), Vector3(0.021, 0.084, 0.108), GOLD)
	if count == 0:
		for i in 13:
			m.box(Vector3(-0.34 + float(i) * 0.062, 0.055, 0.44), Vector3(0.022, 0.66, 0.12), SILVER)
	else:
		var width: float = 0.88 / float(count)
		for i in count:
			var x: float = 0.03 + width * (float(i) + 0.5) - 0.44
			if blower:
				x = 0.25
			_fan(m, 2, Vector3(x, 0.05, 0.462), Vector2(width * 0.90 if not blower else 0.35, 0.65), 0.036, BLUE, 9)
		m.box(Vector3(0.11, 0.405, 0.455), Vector3(0.65, 0.048, 0.045), GRAY)
	for i in 4:
		m.box(Vector3(-0.29 + float(i) * 0.19, 0.12, -0.467), Vector3(0.11, 0.035, 0.02), DARK)


static func _board(m: PartMesh, form: String, features: Dictionary) -> void:
	m.box(Vector3(0.0, -0.467, 0.0), Vector3(1.0, 0.066, 1.0), PCB)
	var socket_x: float = -0.09
	_port(m, Vector3(socket_x, -0.33, -0.16), Vector3(0.27, 0.23, 0.25), Vector3(0.20, 0.045, 0.19), Vector3.UP)
	m.box(Vector3(socket_x, -0.204, -0.16), Vector3(0.18, 0.028, 0.16), GOLD)
	for row in 5:
		for col in 6:
			m.box(Vector3(socket_x - 0.07 + float(col) * 0.028, -0.185, -0.225 + float(row) * 0.030), Vector3(0.008, 0.012, 0.011), DARK)
	m.box(Vector3(socket_x + 0.143, -0.23, -0.133), Vector3(0.015, 0.05, 0.25), SILVER)
	var compact: bool = form.contains("itx")
	var dimms := clampi(int(features.get("memory_slots", 2 if compact else 4)), 1, 16)
	for i in dimms:
		var paired := dimms > 4
		var on_left := paired and i < dimms / 2.0
		var bank_slots := ceili(dimms / 2.0) if paired else dimms
		var bank_index := i if not paired or on_left else i - floori(dimms / 2.0)
		var pitch := minf(0.057, 0.20 / float(bank_slots))
		var x := (-0.307 if on_left else 0.17) + float(bank_index) * pitch
		var width := pitch * 0.77
		_port(m, Vector3(x, -0.30, -0.17), Vector3(width, 0.25, 0.52), Vector3(width * 0.34, 0.035, 0.44), Vector3.UP, GRAY if i % 2 == 0 else DARK)
		m.box(Vector3(x, -0.17, 0.092), Vector3(width, 0.055, 0.042), SILVER)
		m.box(Vector3(x, -0.17, -0.433), Vector3(width, 0.055, 0.042), SILVER)
	var slots: int = 1 if compact else 3
	for i in slots:
		var z: float = 0.16 + float(i) * 0.108
		var length: float = 0.49 if i != 1 else 0.18
		_port(m, Vector3(-0.35 + length * 0.5, -0.315, z), Vector3(length, 0.22, 0.05), Vector3(length * 0.90, 0.025, 0.015), Vector3.UP)
	for i in 4:
		var z: float = -0.413 + float(i) * 0.105
		var height: float = 0.94 if i == 0 else 0.71
		_port(m, Vector3(-0.43, -0.434 + height * 0.5, z), Vector3(0.14, height, 0.091), Vector3(0.015, height * 0.47, 0.050), Vector3.LEFT, SILVER)
	m.box(Vector3(0.31, -0.31, 0.28), Vector3(0.20, 0.25, 0.21), GRAY)
	for i in 8:
		m.box(Vector3(0.23 + float(i) * 0.023, -0.15, 0.28), Vector3(0.009, 0.073, 0.19), SILVER)
	for i in 7:
		var x: float = -0.26 + float(i) * 0.057
		m.box(Vector3(x, -0.29, -0.412), Vector3(0.049, 0.28, 0.12), GRAY)
		m.ring(1, Vector3(x, -0.365, -0.323), m.circle(1, 0.031, 0.031), 0.13, SILVER, 0.0, 10)
	for side_x in [-0.45, 0.45]:
		for side_z in [-0.45, 0.45]:
			m.ring(1, Vector3(float(side_x), -0.43, float(side_z)), m.circle(1, 0.038, 0.038), 0.027, GOLD, 0.54, 10)
	m.ring(1, Vector3(-0.21, -0.388, 0.077), m.circle(1, 0.10, 0.10), 0.097, SILVER)
	for i in 6:
		m.box(Vector3(0.44, -0.37, -0.26 + float(i) * 0.058), Vector3(0.075, 0.14, 0.035), BLACK)
		m.box(Vector3(-0.057 + float(i) * 0.074, -0.429, 0.436 - float(i % 2) * 0.027), Vector3(0.056, 0.01, 0.012), GREEN)


static func _cpu(m: PartMesh, form: String) -> void:
	m.box(Vector3(0.0, -0.12, 0.0), Vector3(1.0, 0.48, 1.0), PCB)
	var stepped: bool = form.contains("am5") or form.contains("ryzen 7") and form.contains("7000")
	m.box(Vector3(0.0, 0.29, 0.0), Vector3(0.80 if not stepped else 0.60, 0.42, 0.80), SILVER)
	if stepped:
		for side in [-1, 1]:
			for i in 3:
				m.box(Vector3(float(side) * 0.351, 0.29, -0.27 + float(i) * 0.27), Vector3(0.105, 0.42, 0.132), SILVER)
	for i in 3:
		m.box(Vector3(-0.09, 0.5 - 0.003, -0.084 + float(i) * 0.065), Vector3(0.31 - float(i) * 0.06, 0.006, 0.019), GRAY)
	var pins: bool = form.contains("am4") or form.contains("pga")
	m.box(Vector3(0.0, -0.403, 0.0), Vector3(0.28, 0.075, 0.30), DARK)
	for row in 12:
		for col in 12:
			if (row < 4 or row > 7 or col < 4 or col > 7) and (row != 0 or col != 0):
				m.box(Vector3(-0.414 + float(col) * 0.075, -0.43 if pins else -0.375, -0.414 + float(row) * 0.075), Vector3(0.023, 0.14 if pins else 0.038, 0.023), GOLD)
	m.box(Vector3(-0.45, 0.12, -0.45), Vector3(0.048, 0.016, 0.048), GOLD)


static func _memory(m: PartMesh, form: String) -> void:
	var bare: bool = form.contains("so-dimm") or form.contains("sodimm") or form.contains("rdimm") or form.contains("value")
	m.box(Vector3(0.0, -0.014, 0.0), Vector3(1.0, 0.84, 0.47 if bare else 0.38), PCB)
	for side in [-1, 1]:
		var sign_z: float = float(side)
		for i in 8:
			m.box(Vector3(-0.40 + float(i) * 0.112, 0.014, sign_z * 0.30), Vector3(0.083, 0.38, 0.19), BLACK)
		for i in 37:
			if i != 21 and i != 22:
				m.box(Vector3(-0.465 + float(i) * 0.0258, -0.450, sign_z * 0.15), Vector3(0.016, 0.10, 0.10), GOLD)
		if not bare:
			m.box(Vector3(0.0, 0.125, sign_z * 0.435), Vector3(0.98, 0.68, 0.13), DARK)
			m.box(Vector3(-0.085, 0.15, sign_z * 0.499), Vector3(0.46, 0.15, 0.002), GRAY)
	if not bare:
		m.box(Vector3(0.0, 0.472, 0.0), Vector3(0.86, 0.056, 0.82), LIGHT if form.contains("rgb") else GRAY)
	else:
		m.box(Vector3(0.0, 0.45, 0.0), Vector3(0.91, 0.10, 0.47), PCB)
		m.box(Vector3(-0.22, 0.289, 0.25), Vector3(0.25, 0.105, 0.037), LABEL)


static func _storage(m: PartMesh, category: String, form: String) -> void:
	var external: bool = category == "external-hard-drive"
	var nvme: bool = not external and (category == "ssd-nvme" or form.contains("m.2") or form.contains("m2 ") or (form.contains("nvme") and m.size.y < 0.012))
	if nvme:
		_m2(m, (form.contains("with heatsink") or form.contains("w/heatsink") or form.contains("with heat sink")) and not form.contains("without"))
		return
	var solid: bool = category == "ssd-sata" or form.contains("ssd") or form.contains("solid state")
	m.chamfer(Vector3.ZERO, Vector3(1.0, 0.94, 0.976), 0.047, DARK if solid or external else SILVER)
	m.box(Vector3(0.0, 0.412, 0.01), Vector3(0.93, 0.152, 0.92), GRAY if solid or external else LIGHT)
	if external:
		_port(m, Vector3(0.0, -0.08, 0.478), Vector3(0.26, 0.42, 0.044), Vector3(0.15, 0.21, 0.006), Vector3.BACK, SILVER)
		m.box(Vector3(0.26, 0.13, 0.49), Vector3(0.075, 0.045, 0.020), BLUE)
	else:
		m.box(Vector3(-0.08, -0.22, 0.473), Vector3(0.73, 0.43, 0.046), BLACK)
		for i in 15:
			if i != 9 and i != 10:
				m.box(Vector3(-0.38 + float(i) * 0.043, -0.22, 0.494), Vector3(0.022, 0.100, 0.012), GOLD)
		if not solid:
			m.ring(1, Vector3(0.0, 0.477, -0.03), m.circle(1, 0.64, 0.65), 0.045, SILVER, 0.87, 24)
			m.box(Vector3(0.0, -0.47, -0.12), Vector3(0.82, 0.060, 0.61), PCB)
			m.ring(1, Vector3(0.04, -0.474, 0.19), m.circle(1, 0.39, 0.42), 0.052, GRAY)
			m.box(Vector3(0.11, -0.493, -0.18), Vector3(0.22, 0.014, 0.15), BLACK)
	for side_x in [-0.38, 0.38]:
		for side_z in [-0.37, 0.37]:
			m.ring(1, Vector3(float(side_x), 0.49, float(side_z)), m.circle(1, 0.076, 0.076), 0.020, DARK, 0.4, 8)
	m.box(Vector3(-0.13, 0.49, -0.17), Vector3(0.39, 0.02, 0.24), LABEL if not solid else SILVER)
	for i in 6:
		m.box(Vector3(-0.28 + float(i) * 0.027, 0.5 - 0.002, -0.13), Vector3(0.008, 0.004, 0.067), GRAY)


static func _m2(m: PartMesh, heatsink: bool) -> void:
	var along_x := m.size.x >= m.size.z
	if heatsink:
		m.chamfer(Vector3(0.0, 0.16, 0.0), Vector3(0.85, 0.55, 1.0) if along_x else Vector3(1.0, 0.55, 0.85), 0.09, DARK)
		for i in 8:
			var offset := -0.33 + float(i) * 0.094
			m.box(Vector3(0.0, 0.462, offset) if along_x else Vector3(offset, 0.462, 0.0), Vector3(0.75, 0.076, 0.032) if along_x else Vector3(0.032, 0.076, 0.75), GRAY)
	m.box(Vector3(0.0, -0.185, 0.0), Vector3(1.0, 0.43, 1.0), GREEN)
	for side in [-1, 1]:
		var y: float = 0.24 if side == 1 else -0.415
		for i in 3:
			var center := Vector3(-0.23 + float(i) * 0.23, y, 0.0)
			var bounds := Vector3(0.17, 0.52 if side == 1 else 0.17, 0.69)
			m.box(center if along_x else Vector3(center.z, center.y, center.x), bounds if along_x else Vector3(bounds.z, bounds.y, bounds.x), BLACK)
	for i in 15:
		if i != 3:
			var center := Vector3(-0.46, 0.033, -0.41 + float(i) * 0.058)
			m.box(center if along_x else Vector3(center.z, center.y, center.x), Vector3(0.079, 0.035, 0.037) if along_x else Vector3(0.037, 0.035, 0.079), GOLD)
	var mount := Vector3(0.43, 0.04, 0.0) if along_x else Vector3(0.0, 0.04, 0.43)
	m.ring(1, mount, m.circle(1, 0.085 if along_x else 0.30, 0.30 if along_x else 0.085), 0.045, GOLD, 0.60, 12)

static func _cooler(m: PartMesh, category: String, form: String) -> void:
	var liquid: bool = category == "cpu-cooler-liquid" or form.contains("aio") or form.contains("liquid") or form.contains("water")
	if liquid:
		_radiator(m, form)
		return
	var low: bool = form.contains("low-profile") or form.contains("low profile") or m.size.y * 1.65 < minf(m.size.x, m.size.z)
	m.box(Vector3(0.0, -0.44, 0.0), Vector3(0.48, 0.12, 0.51), COPPER)
	m.box(Vector3(0.0, -0.29, 0.0), Vector3(0.33, 0.22, 0.41), SILVER)
	for i in 8:
		var x: float = -0.35 + float(i) * 0.10
		m.box(Vector3(x, -0.325, 0.0), Vector3(0.038, 0.09, 0.68), COPPER)
		m.box(Vector3(x, -0.20, -0.32), Vector3(0.038, 0.22, 0.038), COPPER)
		m.box(Vector3(x, -0.20, 0.32), Vector3(0.038, 0.22, 0.038), COPPER)
	for i in 13:
		m.box(Vector3(0.0, -0.24 + float(i) * (0.040 if low else 0.060), -0.04), Vector3(0.96, 0.017, 0.89 if low else 0.68), SILVER)
	if low:
		_fan_frame(m, Vector3(0.0, 0.369, 0.0), Vector3(1.0, 0.262, 1.0), form.contains("rgb"), 1)
	else:
		_fan_frame(m, Vector3(0.0, 0.114, 0.394), Vector3(1.0, 0.77, 0.212), form.contains("rgb"), 2)
		m.box(Vector3(0.0, 0.487, -0.04), Vector3(1.0, 0.026, 0.72), DARK)


static func _radiator(m: PartMesh, form: String) -> void:
	var axis: int = m.thin_axis()
	var plane: Vector2 = m.plane_size(axis)
	var along_u: bool = plane.x >= plane.y
	var count: int = clampi(roundi(maxf(plane.x, plane.y) / minf(plane.x, plane.y)), 1, 3)
	var slot: float = 0.87 / float(count)
	m.box(Vector3.ZERO, m.orient(axis, 1.0, 1.0, 0.84), DARK)
	for i in 20:
		var offset: float = -0.448 + float(i) * 0.047
		var dimensions := Vector2(0.018, 0.82) if along_u else Vector2(0.82, 0.018)
		var center := Vector2(offset, 0.0) if along_u else Vector2(0.0, offset)
		m.box(m.orient(axis, center.x, center.y, 0.438), m.orient(axis, dimensions.x, dimensions.y, 0.038), GRAY)
	for i in count:
		var offset: float = -0.435 + (float(i) + 0.5) * slot
		var center := Vector2(offset, 0.0) if along_u else Vector2(0.0, offset)
		var diameter := Vector2(slot * 0.94, 0.83) if along_u else Vector2(0.83, slot * 0.94)
		_fan(m, axis, m.orient(axis, center.x, center.y, 0.467), diameter, 0.065, BLUE if form.contains("rgb") else GRAY, 9)
	for side in [-1, 1]:
		var center := Vector2(0.462, float(side) * 0.22) if along_u else Vector2(float(side) * 0.22, 0.462)
		m.ring(axis, m.orient(axis, center.x, center.y, -0.445), m.circle(axis, 0.078, 0.078), 0.11, SILVER, 0.43, 10)


static func _fan_frame(m: PartMesh, center: Vector3, dimensions: Vector3, lit: bool, axis: int = -1) -> void:
	var direction: int = m.thin_axis() if axis < 0 else axis
	var extent: Vector2 = m.unorient(direction, dimensions)
	var depth: float = dimensions[direction]
	var inner := Vector2(extent.x * 0.87, extent.y * 0.87)
	var frame_color: Color = BLUE if lit else DARK
	m.ring(direction, center, inner * 1.04, depth, frame_color, 0.89, 28)
	for i in [-1, 1]:
		var side: float = float(i)
		m.box(center + m.orient(direction, extent.x * 0.457 * side, 0.0, 0.0), m.orient(direction, extent.x * 0.086, extent.y, depth), DARK)
		m.box(center + m.orient(direction, 0.0, extent.y * 0.457 * side, 0.0), m.orient(direction, extent.x * 0.84, extent.y * 0.086, depth), DARK)
		for j in [-1, 1]:
			var corner: Vector3 = center + m.orient(direction, extent.x * 0.41 * side, extent.y * 0.41 * float(j), 0.0)
			m.ring(direction, corner, Vector2(extent.x * 0.14, extent.y * 0.14), depth, GRAY, 0.43, 12)
		m.box(center + m.orient(direction, 0.0, extent.y * 0.245 * side, -depth * 0.32), m.orient(direction, extent.x * 0.046, extent.y * 0.46, depth * 0.18), DARK)
	_fan(m, direction, center, inner * 0.80, depth * 0.61, LIGHT if lit else GRAY, 9, true)


static func _fan(m: PartMesh, axis: int, center: Vector3, limits: Vector2, depth: float, accent: Color, blades: int, open: bool = false) -> void:
	var diameter: Vector2 = m.circle(axis, limits.x, limits.y)
	if not open:
		m.ring(axis, center + m.orient(axis, 0.0, 0.0, -depth * 0.37), diameter, depth * 0.50, BLACK, 0.0, 24)
		m.ring(axis, center, diameter, depth, GRAY, 0.87, 24)
	var front: Vector3 = center + m.orient(axis, 0.0, 0.0, depth * 0.20)
	m.impeller(axis, front, diameter * 0.84, depth * 0.26, accent, blades)
	m.ring(axis, center, diameter * 0.27, depth, DARK, 0.0, 16)
	m.ring(axis, center + m.orient(axis, 0.0, 0.0, depth * 0.43), diameter * 0.18, depth * 0.14, SILVER, 0.0, 12)


static func _case(m: PartMesh, form: String, features: Dictionary) -> void:
	var appearance := form + " " + str(features.get("color", "")).to_lower()
	var model := str(features.get("mpn", "")).to_lower()
	var pale := appearance.contains("white") or appearance.contains("snow")
	var shell := LIGHT if pale else Color("2d343d")
	var trim := SILVER if pale else GRAY
	# Normalized preview geometry. The catalog and sample data establish layout
	# and supported mounts. The positions below are illustrative.
	if (form + " ").contains(" terra ") or model.begins_with("fd-c-ter"):
		if appearance.contains("jade") or appearance.contains("green"):
			shell = Color("456959")
			trim = Color("688c78")
		elif appearance.contains("silver"):
			shell = SILVER
			trim = LIGHT
		_case_terra(m, shell, trim)
	elif (form + " ").contains(" ridge ") or model.begins_with("fd-c-rid"):
		_case_slim_tower(m, shell, trim, false)
	elif (form + " ").contains(" mood ") or model.begins_with("fd-c-mod"):
		_case_slim_tower(m, shell, trim, true)
	elif form.contains("rackmount") or form.contains("test bench") or form.contains("desktop") or form.contains("slim") or form.contains("htpc"):
		_case_horizontal(m, form, shell, trim)
	else:
		_case_tower(m, form, str(features.get("side_panel", "")).to_lower(), shell, trim, pale)


static func _case_tower(m: PartMesh, form: String, side_panel: String, shell: Color, trim: Color, pale: bool) -> void:
	var north := (form + " ").contains(" north ")
	var north_xl := north and form.contains("north xl")
	var meshify := form.contains("meshify")
	var a3 := form.contains("a3-matx")
	var dual := form.contains("o11 dynamic")
	var small := form.contains("mini itx")
	var compact := small or form.begins_with("microatx") or a3
	var bottom_cooling := a3 or dual or form.contains("lancool 216")
	var shrouded := not (a3 or dual or small)
	var slots := 7
	if small:
		slots = 3
	elif compact:
		slots = 4
	elif form.contains("lancool iii"):
		slots = 8

	_case_posts(m, shell)
	# Leave the positive-X side open for the preview camera to see the tray.
	m.box(Vector3(-0.481, 0.023, 0.0), Vector3(0.038, 0.87, 0.90), shell)
	var top := Rect2(-0.5, -0.5, 1.0, 1.0)
	var roof_opening := Rect2(-0.36, -0.39, 0.72, 0.66)
	_case_panel(m, 1, 0.476, top, roof_opening, 0.048, shell)
	var top_fans := 2 if (north and not north_xl) or (small and not a3) else 3
	_case_cooling(m, 1, Vector3(0.0, 0.462, -0.06), roof_opening.size, top_fans, false, trim)
	if bottom_cooling:
		var floor_opening := Rect2(-0.36, -0.20 if shrouded else -0.39, 0.72, 0.56 if shrouded else 0.78)
		_case_panel(m, 1, -0.427, top, floor_opening, 0.036, shell)
		_case_cooling(m, 1, m.orient(1, floor_opening.get_center().x, floor_opening.get_center().y, -0.420), floor_opening.size, 3 if dual else 2, false, trim)
	else:
		m.box(Vector3(0.0, -0.427, 0.0), Vector3(1.0, 0.036, 1.0), shell)

	var tray_x := -0.055 if dual else -0.294
	_case_tray(m, tray_x, -0.263 if shrouded else -0.391, 0.112 if dual else 0.332, trim)
	_case_tower_rear(m, tray_x, slots, shrouded or dual, not dual, trim, shell)
	if shrouded:
		_case_shroud(m, shell, trim)
	elif not dual:
		_case_psu_bracket(m, 2, Vector3(-0.06, 0.19, 0.317), Vector2(0.69, 0.34), trim)
	if dual or a3:
		var side_mount := Vector3(tray_x, 0.036, 0.304) if dual else Vector3(0.424, -0.161, 0.13)
		_case_cooling(m, 0, side_mount, Vector2(0.29, 0.78) if dual else Vector2(0.55, 0.31), 3, not dual, trim)

	var front := Rect2(-0.46, -0.42, 0.92, 0.87)
	var intake := Rect2(-0.39, -0.375, 0.78, 0.77)
	_case_panel(m, 2, 0.480, front, intake, 0.040, shell)
	if north:
		_case_cooling(m, 2, Vector3(0.0, 0.008, 0.413), Vector2(0.77, 0.73), 3, false, trim)
		if north_xl and (side_panel.contains("mesh") or form.contains("black mesh")):
			_case_grille(m, 0, 0.473, Rect2(-0.43, 0.331, 0.86, 0.127), 21, false, shell, trim.darkened(0.15))
		var wood := Color("ad835e") if pale else Color("815a3c")
		for i in 13:
			var x := -0.362 + float(i) * 0.0603
			var stave := wood.lightened(float(i % 4) * 0.035)
			m.box(Vector3(x, 0.010, 0.486), Vector3(0.035, 0.774, 0.026), stave)
			m.box(Vector3(x - 0.009, 0.014, 0.4995), Vector3(0.006, 0.745, 0.001), stave.lightened(0.12))
	elif meshify:
		_case_cooling(m, 2, Vector3(0.0, 0.008, 0.406), Vector2(0.77, 0.73), 3, false, trim)
		_case_meshify_front(m, shell, trim)
	elif dual or a3:
		# These chassis put their documented radiator mounts on other faces.
		m.box(Vector3(0.0, 0.010, 0.478), Vector3(0.78, 0.77, 0.018), GLASS if dual else shell)
		m.box(Vector3(0.0, -0.352, 0.489), Vector3(0.75, 0.027, 0.006), trim)
	else:
		_case_cooling(m, 2, Vector3(0.0, 0.008, 0.411), Vector2(0.77, 0.72), 2 if compact else 3, false, trim)
		_case_grille(m, 2, 0.478, intake, 18, true, shell, trim.darkened(0.23))
	_case_tower_controls(m, trim)


static func _case_posts(m: PartMesh, shell: Color) -> void:
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			m.box(Vector3(side * 0.474, 0.027, end * 0.461), Vector3(0.052, 0.879, 0.078), shell)
			m.box(Vector3(side * 0.343, -0.472, end * 0.331), Vector3(0.223, 0.056, 0.17), RUBBER)


static func _case_tray(m: PartMesh, x: float, bottom: float, front: float, trim: Color) -> void:
	var steel := trim.darkened(0.28)
	var height := 0.415 - bottom
	_case_panel(m, 0, x, Rect2(-0.438, bottom, 0.498, height), Rect2(-0.349, 0.035, 0.311, 0.295), 0.030, steel)
	for i in 3:
		var band := Rect2(0.06, bottom + height * float(i) / 3.0, front - 0.06, height / 3.0)
		var hole := band.grow_individual(-0.015, -0.035, -0.013, -0.035)
		if band.size.x > 0.14:
			hole.size.x = 0.10
		_case_panel(m, 0, x, band, hole, 0.030, steel)
		_case_panel(m, 0, x + 0.017, hole.grow(0.012), hole.grow(-0.004), 0.010, RUBBER)
		if band.size.x > 0.14:
			var loop := Rect2(front - 0.066, band.get_center().y - 0.029, 0.049, 0.058)
			_case_panel(m, 0, x + 0.031, loop, loop.grow(-0.010), 0.028, trim)
	for z in [-0.392, -0.192, 0.009]:
		for y in [bottom + 0.048, 0.369]:
			m.ring(0, Vector3(x + 0.030, y, z), m.circle(0, 0.026, 0.029), 0.039, GOLD, 0.48, 8)
	for z in [-0.392, 0.009]:
		m.ring(0, Vector3(x + 0.030, bottom + height * 0.44, z), m.circle(0, 0.026, 0.029), 0.039, GOLD, 0.48, 8)


static func _case_tower_rear(m: PartMesh, tray: float, slots: int, has_psu: bool, rear_fan: bool, trim: Color, shell: Color) -> void:
	var upper := Rect2(-0.455, 0.147, 0.91, 0.311)
	var io := Rect2(tray - 0.024, 0.178, 0.205, 0.24)
	var exhaust := Rect2(0.001, 0.177, 0.422, 0.245)
	if rear_fan:
		_case_panel(m, 2, -0.479, Rect2(-0.455, 0.147, 0.445, 0.311), io, 0.037, shell)
		_case_panel(m, 2, -0.479, Rect2(-0.010, 0.147, 0.465, 0.311), exhaust, 0.037, shell)
		_case_cooling(m, 2, Vector3(0.212, 0.2995, -0.480), exhaust.size, 1, false, trim)
	else:
		_case_panel(m, 2, -0.479, upper, io, 0.037, shell)
	_case_panel(m, 2, -0.483, io.grow(0.011), io, 0.021, trim)
	var bay := Rect2(-0.455, -0.277, 0.91, 0.424)
	var expansion := Rect2(tray - 0.027, -0.267, 0.425, 0.401)
	_case_panel(m, 2, -0.479, bay, expansion, 0.037, shell)
	_case_grille(m, 2, -0.484, expansion, slots - 1, true, trim, trim.darkened(0.23))
	var lower := Rect2(-0.455, -0.448, 0.91, 0.171)
	if has_psu:
		var psu := Rect2(-0.413, -0.425, 0.28 if not rear_fan else 0.72, 0.123)
		_case_panel(m, 2, -0.479, lower, psu, 0.037, shell)
		_case_psu_bracket(m, 2, Vector3(psu.get_center().x, psu.get_center().y, -0.482), psu.size, trim)
	else:
		_case_grille(m, 2, -0.479, lower, 12, false, shell, trim)


static func _case_shroud(m: PartMesh, shell: Color, trim: Color) -> void:
	var cover := Rect2(-0.412, -0.449, 0.837, 0.744)
	var cable := Rect2(-0.267, 0.14, 0.27, 0.105)
	_case_panel(m, 1, -0.276, cover, cable, 0.026, shell.lightened(0.065))
	_case_panel(m, 1, -0.260, cable.grow(0.012), cable.grow(-0.006), 0.012, RUBBER)
	m.box(Vector3(0.415, -0.354, -0.079), Vector3(0.020, 0.131, 0.74), shell)
	m.box(Vector3(0.424, -0.293, -0.077), Vector3(0.012, 0.018, 0.734), trim)
	m.box(Vector3(0.011, -0.401, -0.321), Vector3(0.70, 0.032, 0.221), RUBBER)
	for x in [-0.245, 0.245]:
		m.box(Vector3(x, -0.401, 0.125), Vector3(0.027, 0.032, 0.276), trim)


static func _case_tower_controls(m: PartMesh, trim: Color) -> void:
	for i in 2:
		_port(m, Vector3(-0.241 + float(i) * 0.159, 0.482, 0.350), Vector3(0.111, 0.036, 0.044), Vector3(0.077, 0.008, 0.024), Vector3.UP, trim)
	_port(m, Vector3(0.061, 0.482, 0.350), Vector3(0.076, 0.036, 0.035), Vector3(0.051, 0.008, 0.013), Vector3.UP, trim)
	m.ring(1, Vector3(0.272, 0.495, 0.35), m.circle(1, 0.105, 0.071), 0.010, trim.lightened(0.23), 0.49, 12)


static func _case_meshify_front(m: PartMesh, shell: Color, trim: Color) -> void:
	var rows: Array[Vector3] = [
		Vector3(-0.39, 0.39, 0.470), Vector3(0.02, 0.39, 0.483), Vector3(0.39, 0.39, 0.477),
		Vector3(-0.39, 0.097, 0.465), Vector3(-0.15, 0.154, 0.499), Vector3(0.39, 0.186, 0.470),
		Vector3(-0.39, -0.172, 0.462), Vector3(0.16, -0.105, 0.488), Vector3(0.39, -0.135, 0.462),
		Vector3(-0.39, -0.37, 0.473), Vector3(-0.03, -0.37, 0.495), Vector3(0.39, -0.37, 0.476),
	]
	for row in 3:
		for col in 2:
			var i := row * 3 + col
			_case_meshify_triangle(m, rows[i], rows[i + 3], rows[i + 1], shell, trim)
			_case_meshify_triangle(m, rows[i + 1], rows[i + 3], rows[i + 4], shell, trim)


static func _case_meshify_triangle(m: PartMesh, a: Vector3, b: Vector3, c: Vector3, shell: Color, trim: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	var center := (a + b + c) / 3.0
	var corners: Array[Vector3] = [a, b, c]
	for i in 3:
		var start := corners[i]
		var end := corners[(i + 1) % 3]
		m._face([start, end, end.lerp(center, 0.12), start.lerp(center, 0.12)], normal, trim.darkened(0.16))
	for i in 6:
		var t := 0.14 + 0.12 * float(i)
		m._face([a.lerp(b, t), a.lerp(c, t), a.lerp(c, t + 0.034), a.lerp(b, t + 0.034)], normal, shell.lightened(0.09))


static func _case_terra(m: PartMesh, shell: Color, trim: Color) -> void:
	_case_posts(m, shell)
	_case_grille(m, 1, 0.480, Rect2(-0.5, -0.5, 1.0, 1.0), 15, false, shell, trim)
	_case_grille(m, 0, -0.481, Rect2(-0.454, -0.424, 0.908, 0.88), 21, false, shell, trim)
	# A shallow vented lip leaves the open side looking into the sandwich layout.
	_case_grille(m, 0, 0.481, Rect2(-0.454, 0.332, 0.908, 0.125), 21, false, shell, trim)
	m.box(Vector3(0.0, -0.427, 0.0), Vector3(1.0, 0.036, 1.0), shell)
	m.box(Vector3(0.0, 0.023, 0.474), Vector3(0.985, 0.867, 0.042), shell)
	m.box(Vector3(0.0, -0.344, 0.491), Vector3(0.985, 0.172, 0.018), Color("856249"))
	_port(m, Vector3(-0.267, -0.34, 0.491), Vector3(0.145, 0.049, 0.018), Vector3(0.102, 0.025, 0.005), Vector3.BACK, SILVER)
	_port(m, Vector3(-0.06, -0.34, 0.491), Vector3(0.104, 0.041, 0.018), Vector3(0.072, 0.014, 0.005), Vector3.BACK, SILVER)
	m.ring(2, Vector3(0.268, -0.34, 0.495), m.circle(2, 0.077, 0.067), 0.010, LIGHT, 0.52, 12)

	_case_tray(m, 0.0, -0.353, 0.113, trim)
	for y in [-0.372, 0.414]:
		m.box(Vector3(0.0, y, 0.0), Vector3(0.24, 0.028, 0.866), trim)
		for i in 7:
			var z := -0.28 + float(i) * 0.088
			m.box(Vector3(0.097, y + 0.016, z), Vector3(0.035, 0.008, 0.016), SILVER)
	_case_psu_bracket(m, 0, Vector3(0.105, -0.109, 0.281), Vector2(0.261, 0.58), trim)
	_case_cooling(m, 0, Vector3(-0.236, 0.075, 0.236), Vector2(0.32, 0.62), 1, false, trim)
	var io := Rect2(0.098, -0.264, 0.321, 0.566)
	_case_panel(m, 2, -0.479, Rect2(0.0, -0.446, 0.457, 0.904), io, 0.038, shell)
	_case_panel(m, 2, -0.482, io.grow(0.014), io, 0.021, trim)
	var expansion := Rect2(-0.383, -0.34, 0.276, 0.673)
	_case_panel(m, 2, -0.479, Rect2(-0.457, -0.446, 0.457, 0.904), expansion, 0.038, shell)
	_case_grille(m, 2, -0.483, expansion, 1, false, trim, trim)
	m.box(Vector3(-0.065, -0.228, -0.256), Vector3(0.042, 0.038, 0.321), trim)


static func _case_slim_tower(m: PartMesh, shell: Color, trim: Color, fabric: bool) -> void:
	_case_posts(m, shell)
	_case_grille(m, 1, 0.480, Rect2(-0.5, -0.5, 1.0, 1.0), 13, false, shell, trim)
	m.box(Vector3(0.0, -0.426, 0.0), Vector3(1.0, 0.036, 1.0), shell)
	_case_tray(m, -0.068, -0.370, 0.11, trim)
	_case_psu_bracket(m, 0, Vector3(0.08, -0.198, 0.268), Vector2(0.26, 0.40), trim)
	_case_grille(m, 0, -0.475, Rect2(-0.455, -0.425, 0.91, 0.88), 16, true, shell, trim.darkened(0.20))
	var io := Rect2(-0.367, -0.342, 0.300, 0.356)
	_case_panel(m, 2, -0.479, Rect2(-0.454, -0.437, 0.455, 0.886), io, 0.038, shell)
	_case_panel(m, 2, -0.482, io.grow(0.014), io, 0.021, trim)
	var expansion := Rect2(0.10, -0.132, 0.275, 0.458)
	_case_panel(m, 2, -0.479, Rect2(0.001, -0.437, 0.453, 0.886), expansion, 0.038, shell)
	_case_grille(m, 2, -0.483, expansion, 2, false, trim, trim)
	if fabric:
		_case_grille(m, 2, 0.476, Rect2(-0.482, -0.432, 0.964, 0.89), 32, true, shell, RUBBER)
		_case_cooling(m, 2, Vector3(0.0, 0.060, 0.41), Vector2(0.80, 0.71), 2, false, trim)
	else:
		m.box(Vector3(0.0, 0.018, 0.472), Vector3(0.954, 0.891, 0.056), RUBBER)
		_case_grille(m, 2, 0.495, Rect2(-0.414, -0.369, 0.828, 0.79), 24, true, shell, trim.darkened(0.16))
		_case_cooling(m, 0, Vector3(-0.391, 0.206, -0.03), Vector2(0.82, 0.41), 2, true, trim)


static func _case_horizontal(m: PartMesh, form: String, shell: Color, trim: Color) -> void:
	var rack := form.contains("rackmount")
	var bench := form.contains("test bench")
	var width := 0.886 if rack else 1.0
	m.box(Vector3(0.0, -0.421, 0.0), Vector3(width, 0.080, 1.0), shell)
	for side in [-1.0, 1.0]:
		m.box(Vector3(side * (width * 0.5 - 0.023), -0.029 if bench else 0.019, 0.0), Vector3(0.046, 0.71 if bench else 0.962, 1.0), shell)
		m.box(Vector3(side * 0.305, -0.466, -0.306), Vector3(0.166, 0.068, 0.14), RUBBER)
		m.box(Vector3(side * 0.305, -0.466, 0.306), Vector3(0.166, 0.068, 0.14), RUBBER)
	var tray := Rect2(-0.382, -0.414, 0.55, 0.578)
	_case_panel(m, 1, -0.213, tray, Rect2(-0.254, -0.318, 0.279, 0.265), 0.075, trim.darkened(0.19))
	for x in [-0.34, 0.12]:
		for z in [-0.373, 0.101]:
			m.ring(1, Vector3(x, -0.160, z), m.circle(1, 0.031, 0.036), 0.060, GOLD, 0.42, 8)
	_case_psu_bracket(m, 2, Vector3(0.257, -0.148, -0.443), Vector2(0.249, 0.39), trim)
	_case_grille(m, 2, -0.481, Rect2(-width * 0.5, -0.411, width, 0.81), 4, false, shell, trim)
	if bench:
		m.box(Vector3(0.0, -0.13, 0.468), Vector3(0.97, 0.21, 0.064), shell)
		return
	_case_grille(m, 2, 0.480, Rect2(-width * 0.5, -0.437, width, 0.898), 13, false, shell, trim.darkened(0.18))
	for i in (4 if rack else 1):
		var x := -0.30 + float(i) * 0.148
		m.box(Vector3(x, 0.019, 0.407), Vector3(0.125, 0.63, 0.145), DARK)
		m.box(Vector3(x, -0.153, 0.499), Vector3(0.073, 0.095, 0.002), trim)
	if rack:
		for side in [-1.0, 1.0]:
			var ear := Rect2(-0.50 if side < 0.0 else 0.43, -0.43, 0.07, 0.89)
			for i in 2:
				var segment := Rect2(ear.position.x, ear.position.y + float(i) * ear.size.y * 0.5, ear.size.x, ear.size.y * 0.5)
				_case_panel(m, 2, 0.450, segment, Rect2(segment.get_center() - Vector2(0.016, 0.088), Vector2(0.032, 0.176)), 0.035, trim)


static func _case_psu_bracket(m: PartMesh, axis: int, center: Vector3, span: Vector2, color: Color) -> void:
	var frame := Rect2(m.unorient(axis, center) - span * 0.5, span)
	_case_panel(m, axis, center[axis], frame, frame.grow_individual(-0.028, -0.018, -0.028, -0.018), 0.032, color)


static func _case_cooling(m: PartMesh, axis: int, center: Vector3, span: Vector2, count: int, along_u: bool, trim: Color) -> void:
	var half_pitch := (span.x if along_u else span.y) / (2.0 * float(count))
	var cell := Vector2(half_pitch * 2.0, span.y) if along_u else Vector2(span.x, half_pitch * 2.0)
	for i in count:
		var offset := (2.0 * float(i) + 1.0 - float(count)) * half_pitch
		var mount := center + m.orient(axis, offset if along_u else 0.0, 0.0 if along_u else offset, 0.0)
		var outer := Rect2(m.unorient(axis, mount) - cell * 0.5, cell)
		var cut := m.circle(axis, cell.x * 0.89, cell.y * 0.87)
		_case_panel(m, axis, center[axis], outer, Rect2(m.unorient(axis, mount) - cut * 0.5, cut), 0.027, trim.darkened(0.23))
		m.ring(axis, mount, cut, 0.027, trim, 0.91, 16)
		for u in [-0.44, 0.44]:
			for v in [-0.44, 0.44]:
				var bolt := mount + m.orient(axis, cell.x * u, cell.y * v, -0.015 if axis == 2 and center.z < 0.0 else 0.015)
				var bolt_size := m.circle(axis, cell.x * 0.060, cell.y * 0.096)
				m.box(bolt, m.orient(axis, bolt_size.x, bolt_size.y, 0.008), SILVER)


static func _case_grille(m: PartMesh, axis: int, level: float, bounds: Rect2, rails: int, horizontal: bool, rim: Color, bars: Color) -> void:
	var hole := bounds.grow_individual(-0.025, -0.024, -0.025, -0.024)
	_case_panel(m, axis, level, bounds, hole, 0.034, rim)
	for i in rails:
		var fraction := (float(i) + 1.0) / (float(rails) + 1.0)
		if horizontal:
			var strip := Rect2(hole.position.x, hole.position.y + hole.size.y * fraction - 0.004, hole.size.x, 0.008)
			_case_panel_strip(m, axis, level, strip, 0.020, bars)
		else:
			var strip := Rect2(hole.position.x + hole.size.x * fraction - 0.006, hole.position.y, 0.012, hole.size.y)
			_case_panel_strip(m, axis, level, strip, 0.020, bars)


static func _case_panel(m: PartMesh, axis: int, level: float, panel: Rect2, opening: Rect2, depth: float, color: Color) -> void:
	# Frame a real opening with four pieces, keeping the mesh in one batch.
	_case_panel_strip(m, axis, level, Rect2(panel.position, Vector2(panel.size.x, opening.position.y - panel.position.y)), depth, color)
	_case_panel_strip(m, axis, level, Rect2(panel.position.x, opening.end.y, panel.size.x, panel.end.y - opening.end.y), depth, color)
	_case_panel_strip(m, axis, level, Rect2(panel.position.x, opening.position.y, opening.position.x - panel.position.x, opening.size.y), depth, color)
	_case_panel_strip(m, axis, level, Rect2(opening.end.x, opening.position.y, panel.end.x - opening.end.x, opening.size.y), depth, color)


static func _case_panel_strip(m: PartMesh, axis: int, level: float, strip: Rect2, depth: float, color: Color) -> void:
	if strip.size.x > 0.0001 and strip.size.y > 0.0001:
		var center := strip.get_center()
		m.box(m.orient(axis, center.x, center.y, level), m.orient(axis, strip.size.x, strip.size.y, depth), color)


static func _case_accessory(m: PartMesh, form: String) -> void:
	if form.contains("filter") or form.contains("mesh"):
		var axis: int = m.thin_axis()
		for i in 13:
			var offset: float = -0.475 + float(i) * 0.475 / 6.0
			m.box(m.orient(axis, offset, 0.0, 0.0), m.orient(axis, 0.05, 1.0, 1.0), DARK)
			m.box(m.orient(axis, 0.0, offset, 0.0), m.orient(axis, 1.0, 0.05, 1.0), GRAY)
		return
	m.box(Vector3(0.0, -0.44, 0.0), Vector3(1.0, 0.12, 1.0), DARK)
	for side in [-1, 1]:
		m.box(Vector3(float(side) * 0.445, 0.035, 0.0), Vector3(0.11, 0.93, 1.0), GRAY)
		for i in 3:
			m.ring(0, Vector3(float(side) * 0.49, 0.0, -0.28 + float(i) * 0.28), m.circle(0, 0.35, 0.095), 0.020, SILVER, 0.47, 10)
	m.box(Vector3(0.0, -0.11, -0.45), Vector3(0.80, 0.53, 0.10), DARK)


static func _psu(m: PartMesh, form: String) -> void:
	m.chamfer(Vector3.ZERO, Vector3(0.994, 0.928, 0.992), 0.025, DARK)
	var grills: Vector2 = m.circle(1, 0.78, 0.80)
	_fan(m, 1, Vector3(0.0, 0.469, 0.0), grills, 0.035, GRAY, 9)
	for i in 4:
		m.ring(1, Vector3(0.0, 0.49, 0.0), grills * (0.43 + float(i) * 0.17), 0.020, SILVER, 0.925, 24)
	for side in [-1, 1]:
		var x: float = float(side) * 0.43
		for z in [-0.43, 0.43]:
			m.ring(1, Vector3(x, 0.49, float(z)), m.circle(1, 0.057, 0.062), 0.020, SILVER, 0.43, 10)
	_port(m, Vector3(0.27, -0.09, -0.487), Vector3(0.27, 0.37, 0.026), Vector3(0.199, 0.24, 0.006), Vector3.FORWARD, SILVER)
	m.box(Vector3(0.28, 0.20, -0.492), Vector3(0.145, 0.20, 0.016), BLACK)
	for row in 5:
		for col in 8:
			m.box(Vector3(-0.413 + float(col) * 0.068, -0.32 + float(row) * 0.15, -0.499), Vector3(0.043, 0.083, 0.002), BLACK)
	if form.contains("non-modular") or form.contains("non modular"):
		m.ring(2, Vector3(-0.22, -0.14, 0.485), m.circle(2, 0.19, 0.33), 0.030, BLACK)
	else:
		for row in 2:
			for col in 4:
				_port(m, Vector3(-0.34 + float(col) * 0.22, -0.19 + float(row) * 0.39, 0.487), Vector3(0.17, 0.28, 0.026), Vector3(0.115, 0.18, 0.006), Vector3.BACK)
	m.box(Vector3(0.499, 0.0, 0.0), Vector3(0.002, 0.55, 0.58), GRAY)
	m.box(Vector3(0.5 - 0.0004, 0.14, 0.0), Vector3(0.0008, 0.077, 0.44), GOLD)


static func _controller(m: PartMesh) -> void:
	m.box(Vector3(0.0, -0.27, 0.0), Vector3(1.0, 0.46, 0.91), DARK)
	m.box(Vector3(0.0, 0.02, 0.453), Vector3(1.0, 0.96, 0.056), GRAY)
	for i in 4:
		m.ring(2, Vector3(-0.31 + float(i) * 0.21, -0.081, 0.477), m.circle(2, 0.13, 0.61), 0.046, BLACK)
		m.box(Vector3(-0.31 + float(i) * 0.21, 0.28, 0.498), Vector3(0.052, 0.048, 0.004), BLUE)
		_port(m, Vector3(-0.31 + float(i) * 0.21, -0.22, -0.477), Vector3(0.16, 0.38, 0.046), Vector3(0.118, 0.22, 0.008), Vector3.FORWARD)


static func _expansion(m: PartMesh, category: String, form: String) -> void:
	var sound: bool = category == "sound-card"
	var wireless: bool = category == "wireless-network-card" or form.contains("wireless") or form.contains("wi-fi") or form.contains("wifi")
	var dongle: bool = (form.contains("usb") or (category == "network-adapter" and m.size.x < 0.06)) and not sound
	if dongle:
		var axis := 0 if m.size.x >= m.size.z else 2
		m.chamfer(m.orient(axis, 0.0, 0.0, 0.14), m.orient(axis, 1.0, 1.0, 0.72), 0.08, DARK)
		_port(m, m.orient(axis, 0.0, 0.0, -0.36), m.orient(axis, 0.75, 0.58, 0.28), m.orient(axis, 0.57, 0.37, 0.012), Vector3.LEFT if axis == 0 else Vector3.FORWARD, SILVER)
		m.box(m.orient(axis, 0.0, 0.498, 0.30), m.orient(axis, 0.09, 0.004, 0.09), BLUE)
		return
	m.box(Vector3(0.045, -0.04, 0.0), Vector3(0.91, 0.76, 0.17), PCB)
	m.box(Vector3(-0.468, 0.0, 0.0), Vector3(0.043, 1.0, 0.90), SILVER)
	m.box(Vector3(0.015, 0.018, 0.30), Vector3(0.31, 0.48, 0.40), DARK)
	for i in 5:
		m.box(Vector3(-0.102 + float(i) * 0.055, 0.016, 0.494), Vector3(0.016, 0.48, 0.012), GRAY)
	for i in 13:
		if i != 4:
			m.box(Vector3(-0.31 + float(i) * 0.029, -0.458, 0.0), Vector3(0.018, 0.084, 0.18), GOLD)
	if sound or wireless:
		var jacks: Array[Color] = [GOLD, GOLD]
		if sound:
			jacks = [Color("77aa81"), BLUE, Color("b27e83"), GOLD]
		for i in jacks.size():
			var y: float = (float(i) - float(jacks.size() - 1) * 0.5) * 0.19
			m.ring(0, Vector3(-0.493, y, 0.02), m.circle(0, 0.16, 0.55), 0.014, jacks[i], 0.57, 12)
			m.ring(0, Vector3(-0.488, y, 0.02), m.circle(0, 0.141, 0.49), 0.020, BLACK)
	else:
		for i in 2:
			_port(m, Vector3(-0.43, -0.16 + float(i) * 0.32, 0.02), Vector3(0.14, 0.25, 0.68), Vector3(0.013, 0.17, 0.50), Vector3.LEFT, SILVER)


static func _optical(m: PartMesh, form: String) -> void:
	m.box(Vector3(0.0, 0.0, -0.04), Vector3(1.0, 1.0, 0.92), SILVER)
	m.box(Vector3(0.0, 0.0, 0.449), Vector3(1.0, 0.91, 0.084), DARK)
	var slim: bool = form.contains("slim") or m.size.y < 0.018
	m.box(Vector3(0.0, 0.11, 0.494), Vector3(0.88, 0.08 if slim else 0.49, 0.012), BLACK if slim else GRAY)
	m.box(Vector3(0.24, -0.24, 0.497), Vector3(0.10, 0.11, 0.006), SILVER)
	m.box(Vector3(-0.28, -0.23, 0.499), Vector3(0.051, 0.035, 0.002), BLUE)
	_port(m, Vector3(0.24, -0.16, -0.486), Vector3(0.34, 0.40, 0.028), Vector3(0.24, 0.20, 0.008), Vector3.FORWARD)


static func _paste(m: PartMesh) -> void:
	var axis: int = m.long_axis()
	var diameter: Vector2 = m.circle(axis, 0.67, 0.67)
	m.ring(axis, m.orient(axis, 0.0, 0.0, 0.028), diameter, 0.59, SILVER)
	m.ring(axis, m.orient(axis, 0.0, 0.0, 0.04), diameter * 1.023, 0.30, DARK)
	m.ring(axis, m.orient(axis, 0.0, 0.0, 0.366), diameter * 0.41, 0.14, GRAY)
	m.ring(axis, m.orient(axis, 0.0, 0.0, 0.465), diameter * 0.33, 0.07, BLACK)
	m.ring(axis, m.orient(axis, 0.0, 0.0, -0.397), diameter * 0.38, 0.28, LIGHT)
	m.box(m.orient(axis, 0.0, 0.0, -0.475), m.orient(axis, 1.0, 0.65, 0.05), SILVER)
	m.box(m.orient(axis, 0.0, 0.0, -0.263), m.orient(axis, 1.0, 0.62, 0.06), DARK)


static func _ups(m: PartMesh) -> void:
	m.chamfer(Vector3.ZERO, Vector3(0.992, 1.0, 0.96), 0.054, DARK)
	m.box(Vector3(0.0, 0.03, 0.474), Vector3(0.83, 0.85, 0.039), BLACK)
	m.box(Vector3(0.0, 0.23, 0.498), Vector3(0.52, 0.20, 0.004), GLASS)
	m.box(Vector3(-0.038, 0.23, 0.499), Vector3(0.19, 0.022, 0.002), BLUE)
	m.ring(2, Vector3(0.0, -0.019, 0.493), m.circle(2, 0.19, 0.18), 0.014, GRAY, 0.47, 14)
	for row in 3:
		for col in 2:
			var x: float = -0.24 + float(col) * 0.48
			var y: float = -0.20 + float(row) * 0.24
			m.ring(2, Vector3(x, y, -0.486), m.circle(2, 0.36, 0.205), 0.028, GRAY)
			for slot in [-1, 1]:
				m.box(Vector3(x + float(slot) * 0.058, y + 0.013, -0.499), Vector3(0.027, 0.072, 0.002), BLACK)
			m.box(Vector3(x, y - 0.053, -0.499), Vector3(0.034, 0.024, 0.002), BLACK)
	for i in 12:
		m.box(Vector3(0.499, 0.17, -0.37 + float(i) * 0.066), Vector3(0.002, 0.23, 0.025), BLACK)

static func _headphones(m: PartMesh, form: String) -> void:
	if form.contains("in ear") or form.contains("in-ear") or form.contains("earbud"):
		for side in [-1.0, 1.0]:
			var x: float = side * 0.26
			m.ring(2, Vector3(x, 0.11, 0.06), Vector2(0.48, 0.72), 0.44, DARK, 0.0, 20)
			m.ring(2, Vector3(x, 0.11, -0.29), Vector2(0.31, 0.48), 0.38, RUBBER, 0.46, 16)
			m.ring(2, Vector3(x, 0.11, 0.32), Vector2(0.30, 0.46), 0.12, GRAY, 0.0, 16)
			m.box(Vector3(x + side * 0.07, -0.32, 0.08), Vector3(0.14, 0.36, 0.20), DARK)
		return
	var previous := Vector3(-0.435, -0.16, 0.0)
	for i in range(1, 19):
		var angle: float = PI - PI * float(i) / 18.0
		var point := Vector3(cos(angle) * 0.435, -0.16 + sin(angle) * 0.625, 0.0)
		m.bar(previous, point, 0.069, 0.63, GRAY)
		if i >= 4 and i <= 15:
			m.bar(previous * Vector3(0.97, 0.95, 1.0), point * Vector3(0.97, 0.95, 1.0), 0.09, 0.55, RUBBER)
		previous = point
	for side in [-1, 1]:
		var s: float = float(side)
		m.ring(0, Vector3(s * 0.405, -0.21, 0.0), Vector2(0.96, 0.58), 0.19, DARK, 0.0, 24)
		m.ring(0, Vector3(s * 0.291, -0.21, 0.0), Vector2(0.91, 0.55), 0.11, RUBBER, 0.60, 24)
		m.ring(0, Vector3(s * 0.487, -0.21, 0.0), Vector2(0.52, 0.29), 0.026, GRAY, 0.0, 20)
		m.ring(0, Vector3(s * 0.491, -0.21, 0.0), Vector2(0.28, 0.16), 0.018, BLUE, 0.81, 16)


static func _keyboard(m: PartMesh, form: String) -> void:
	m.chamfer(Vector3(0.0, -0.18, 0.0), Vector3(1.0, 0.64, 1.0), 0.027, DARK)
	m.box(Vector3(0.0, 0.148, 0.0), Vector3(0.96, 0.06, 0.92), GRAY)
	var compact: bool = form.contains("tkl") or form.contains("compact") or form.contains("60%") or form.contains("65%") or m.size.x < 0.38
	var rows: int = 5 if form.contains("60%") or form.contains("65%") else 6
	var cols: int = 15 if compact else 19
	var pitch: float = 0.93 / float(cols)
	for row in rows:
		var z: float = -0.36 + float(row) * 0.73 / float(rows - 1)
		for col in cols:
			if row == rows - 1 and col >= 4 and col <= 8:
				continue
			var x: float = -0.465 + (float(col) + 0.5) * pitch
			if row != 0 and row != rows - 1 and col < 13:
				x += float(row % 3 - 1) * pitch * 0.11
			var key: Color = RUBBER if col < 15 else DARK
			if col == 0 and row == 0:
				key = BLUE
			_key(m, x, z, pitch * 0.87, key)
	_key(m, -0.465 + 6.5 * pitch, 0.37, pitch * 4.87, DARK)
	_port(m, Vector3(0.20, -0.08, -0.49), Vector3(0.088, 0.22, 0.02), Vector3(0.047, 0.11, 0.005), Vector3.FORWARD)


static func _key(m: PartMesh, x: float, z: float, width: float, color: Color) -> void:
	m.box(Vector3(x, 0.296, z), Vector3(width, 0.247, 0.113), color)
	m.box(Vector3(x, 0.441, z), Vector3(width * 0.87, 0.112, 0.095), color.lightened(0.13))
	m.box(Vector3(x - width * 0.20, 0.4998, z - 0.02), Vector3(width * 0.26, 0.0004, 0.014), SILVER)


static func _monitor(m: PartMesh, form: String) -> void:
	var curved: bool = form.contains("curved")
	var panel_color: Color = Color("416278")
	var panel := Vector3(0.0, 0.14, -0.23)
	if curved:
		for i in 9:
			var x: float = (float(i) - 4.0) / 9.0
			var bend: float = x * x * 0.67
			m.box(panel + Vector3(x, 0.0, bend), Vector3(1.0 / 9.0, 0.72, 0.15), BLACK)
			m.box(panel + Vector3(x, 0.0, bend + 0.078), Vector3(0.102, 0.662, 0.016), panel_color)
	else:
		m.chamfer(panel, Vector3(1.0, 0.72, 0.17), 0.012, BLACK)
		m.box(panel + Vector3(0.0, 0.011, 0.089), Vector3(0.966, 0.660, 0.014), panel_color)
		m.box(panel + Vector3(0.0, 0.295, 0.097), Vector3(0.966, 0.062, 0.002), GLASS)
	m.box(panel + Vector3(0.39, -0.339, 0.095), Vector3(0.035, 0.012, 0.006), BLUE)
	m.box(Vector3(0.0, 0.095, -0.368), Vector3(0.44, 0.40, 0.22), DARK)
	m.box(Vector3(0.0, -0.245, -0.308), Vector3(0.12, 0.44, 0.18), GRAY)
	m.chamfer(Vector3(0.0, -0.465, 0.0), Vector3(0.53, 0.070, 1.0), 0.128, DARK)
	for i in 3:
		_port(m, Vector3(-0.14 + float(i) * 0.14, -0.018, -0.486), Vector3(0.091, 0.074, 0.028), Vector3(0.061, 0.037, 0.005), Vector3.FORWARD, GRAY)


static func _mouse(m: PartMesh) -> void:
	m.chamfer(Vector3(0.0, -0.258, 0.0), Vector3(0.994, 0.47, 1.0), 0.18, DARK)
	m.chamfer(Vector3(0.0, -0.027, 0.04), Vector3(0.99, 0.54, 0.90), 0.19, GRAY)
	m.chamfer(Vector3(0.0, 0.253, 0.169), Vector3(0.77, 0.494, 0.58), 0.18, DARK)
	m.chamfer(Vector3(0.0, 0.185, 0.12), Vector3(0.91, 0.34, 0.66), 0.16, DARK)
	for side in [-1, 1]:
		m.chamfer(Vector3(float(side) * 0.246, 0.129, -0.242), Vector3(0.455, 0.27, 0.486), 0.09, BLACK)
	m.box(Vector3(0.0, 0.264, -0.216), Vector3(0.077, 0.024, 0.25), RUBBER)
	m.ring(0, Vector3(0.0, 0.278, -0.243), m.circle(0, 0.29, 0.13), 0.12, GRAY, 0.0, 16)
	for i in 2:
		m.box(Vector3(-0.499, 0.035, -0.14 + float(i) * 0.135), Vector3(0.002, 0.13, 0.095), BLACK)
	m.ring(1, Vector3(0.04, -0.496, 0.045), m.circle(1, 0.20, 0.15), 0.008, BLACK, 0.51, 14)
	m.ring(1, Vector3(0.04, -0.497, 0.045), m.circle(1, 0.065, 0.05), 0.006, BLUE)
	for end in [-1, 1]:
		m.box(Vector3(0.0, -0.496, float(end) * 0.31), Vector3(0.59, 0.008, 0.09), RUBBER)


static func _speaker(m: PartMesh) -> void:
	m.chamfer(Vector3.ZERO, Vector3(1.0, 1.0, 0.978), 0.066, DARK)
	m.box(Vector3(0.0, 0.015, 0.482), Vector3(0.89, 0.92, 0.024), BLACK)
	for i in 2:
		var y: float = 0.26 - float(i) * 0.40
		var cone: Vector2 = m.circle(2, 0.59 if i == 0 else 0.85, 0.27 if i == 0 else 0.47)
		m.ring(2, Vector3(0.0, y, 0.487), cone, 0.026, GRAY, 0.86, 24)
		m.ring(2, Vector3(0.0, y, 0.491), cone * 0.82, 0.018, DARK, 0.0, 24)
		m.ring(2, Vector3(0.0, y, 0.497), cone * 0.37, 0.006, SILVER, 0.0, 16)
	_port(m, Vector3(0.0, -0.21, -0.49), Vector3(0.45, 0.22, 0.020), Vector3(0.22, 0.097, 0.005), Vector3.FORWARD, GRAY)
	m.ring(2, Vector3(0.30, -0.43, 0.498), m.circle(2, 0.09, 0.058), 0.004, BLUE)


static func _webcam(m: PartMesh) -> void:
	m.chamfer(Vector3(0.0, 0.18, 0.065), Vector3(1.0, 0.64, 0.78), 0.135, DARK)
	m.chamfer(Vector3(0.0, 0.18, 0.426), Vector3(0.93, 0.52, 0.12), 0.104, GRAY)
	var lens: Vector2 = m.circle(2, 0.33, 0.47)
	m.ring(2, Vector3(0.0, 0.18, 0.485), lens, 0.030, BLACK, 0.76, 28)
	m.ring(2, Vector3(0.0, 0.18, 0.488), lens * 0.68, 0.024, GLASS, 0.0, 24)
	m.ring(2, Vector3(-0.025, 0.21, 0.498), lens * 0.28, 0.004, BLUE, 0.0, 12)
	for side in [-1, 1]:
		for i in 4:
			m.ring(2, Vector3(float(side) * (0.25 + float(i) * 0.038), 0.18, 0.487), m.circle(2, 0.025, 0.055), 0.005, BLACK, 0.0, 8)
	m.box(Vector3(0.0, -0.247, -0.035), Vector3(0.45, 0.26, 0.52), DARK)
	m.chamfer(Vector3(0.0, -0.425, -0.185), Vector3(0.55, 0.15, 0.63), 0.08, RUBBER)


static func _port(m: PartMesh, center: Vector3, bounds: Vector3, opening: Vector3, direction: Vector3, housing: Color = SILVER) -> void:
	var normal_axis: Vector3 = direction.abs()
	var face: Vector3 = center + direction * (normal_axis.dot(bounds) * 0.5)
	var inner_depth: float = normal_axis.dot(opening)
	m.box(center - direction * inner_depth * 0.18, bounds - normal_axis * inner_depth * 0.36, housing)
	m.box(face - direction * inner_depth * 0.45, opening, BLACK)


class PartMesh:
	var size: Vector3
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func _init(dimensions: Vector3) -> void:
		size = dimensions

	func finish() -> Node3D:
		# Tighten the geometry to the declared size even for open or round forms.
		var bounds := AABB(vertices[0], Vector3.ZERO)
		for point in vertices:
			bounds = bounds.expand(point)
		var adjustment: Vector3 = size / bounds.size
		var center: Vector3 = bounds.get_center()
		for i in vertices.size():
			vertices[i] = (vertices[i] - center) * adjustment
			normals[i] = (normals[i] / adjustment).normalized()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var finish_material := StandardMaterial3D.new()
		finish_material.vertex_color_use_as_albedo = true
		finish_material.roughness = 0.72
		mesh.surface_set_material(0, finish_material)
		var visual := MeshInstance3D.new()
		visual.name = "Geometry"
		visual.mesh = mesh
		var root := Node3D.new()
		root.name = "CatalogPart"
		root.add_child(visual)
		return root

	func thin_axis() -> int:
		return size.min_axis_index()

	func long_axis() -> int:
		return size.max_axis_index()

	func orient(axis: int, u: float, v: float, depth: float) -> Vector3:
		match axis:
			0:
				return Vector3(depth, v, u)
			1:
				return Vector3(u, depth, v)
			_:
				return Vector3(u, v, depth)

	func unorient(axis: int, value: Vector3) -> Vector2:
		match axis:
			0:
				return Vector2(value.z, value.y)
			1:
				return Vector2(value.x, value.z)
			_:
				return Vector2(value.x, value.y)

	func plane_size(axis: int) -> Vector2:
		return unorient(axis, size)

	func circle(axis: int, limit_u: float, limit_v: float) -> Vector2:
		var plane: Vector2 = plane_size(axis)
		return Vector2.ONE * minf(plane.x * limit_u, plane.y * limit_v) / plane

	func box(center: Vector3, dimensions: Vector3, color: Color) -> void:
		var lo: Vector3 = center - dimensions * 0.5
		var hi: Vector3 = center + dimensions * 0.5
		var a := Vector3(lo.x, lo.y, lo.z)
		var b := Vector3(hi.x, lo.y, lo.z)
		var c := Vector3(hi.x, lo.y, hi.z)
		var d := Vector3(lo.x, lo.y, hi.z)
		var e := Vector3(lo.x, hi.y, lo.z)
		var f := Vector3(hi.x, hi.y, lo.z)
		var g := Vector3(hi.x, hi.y, hi.z)
		var h := Vector3(lo.x, hi.y, hi.z)
		_face([a, b, c, d], Vector3.DOWN, color)
		_face([e, f, g, h], Vector3.UP, color)
		_face([a, b, f, e], Vector3.FORWARD, color)
		_face([b, c, g, f], Vector3.RIGHT, color)
		_face([c, d, h, g], Vector3.BACK, color)
		_face([d, a, e, h], Vector3.LEFT, color)

	func chamfer(center: Vector3, dimensions: Vector3, corner: float, color: Color) -> void:
		var u: float = dimensions.x * 0.5
		var v: float = dimensions.z * 0.5
		var cut: float = minf(minf(u, v) * 0.78, corner)
		var corners: Array[Vector2] = [
			Vector2(-u + cut, -v), Vector2(u - cut, -v), Vector2(u, -v + cut), Vector2(u, v - cut),
			Vector2(u - cut, v), Vector2(-u + cut, v), Vector2(-u, v - cut), Vector2(-u, -v + cut),
		]
		_prism(1, center, corners, dimensions.y, color)

	func bar(from: Vector3, to: Vector3, width: float, depth: float, color: Color) -> void:
		var a := Vector2(from.x, from.y)
		var b := Vector2(to.x, to.y)
		var offset: Vector2 = (b - a).orthogonal().normalized() * width * 0.5
		_prism(2, Vector3.ZERO, [a + offset, b + offset, b - offset, a - offset], depth, color)

	func impeller(axis: int, center: Vector3, diameter: Vector2, depth: float, color: Color, count: int) -> void:
		var radius: Vector2 = diameter * 0.5
		for i in count:
			var angle: float = TAU * float(i) / float(count)
			var outline: Array[Vector2] = [
				Vector2.from_angle(angle) * radius * 0.24,
				Vector2.from_angle(angle + 0.10) * radius * 0.72,
				Vector2.from_angle(angle + 0.27) * radius,
				Vector2.from_angle(angle + 0.59) * radius * 0.89,
				Vector2.from_angle(angle + 0.31) * radius * 0.24,
			]
			_prism(axis, center, outline, depth, color)

	func ring(axis: int, center: Vector3, diameter: Vector2, depth: float, color: Color, hole: float = 0.0, sides: int = 20) -> void:
		var outline: Array[Vector2] = []
		for i in sides:
			outline.append(Vector2.from_angle(TAU * float(i) / float(sides)) * diameter * 0.5)
		if hole <= 0.0:
			_prism(axis, center, outline, depth, color)
			return
		var base: Vector3 = center - orient(axis, 0.0, 0.0, depth * 0.5)
		var top: Vector3 = center + orient(axis, 0.0, 0.0, depth * 0.5)
		var top_normal: Vector3 = orient(axis, 0.0, 0.0, 1.0)
		for i in sides:
			var j: int = (i + 1) % sides
			var a: Vector3 = orient(axis, outline[i].x, outline[i].y, 0.0)
			var b: Vector3 = orient(axis, outline[j].x, outline[j].y, 0.0)
			var outward: Vector3 = _side_normal(axis, a, b, true)
			_face([top + a, top + b, top + b * hole, top + a * hole], top_normal, color)
			_face([base + a, base + b, base + b * hole, base + a * hole], -top_normal, color)
			_face([base + a, base + b, top + b, top + a], outward, color)
			_face([base + a * hole, base + b * hole, top + b * hole, top + a * hole], -outward, color)

	func _prism(axis: int, center: Vector3, outline: Array[Vector2], depth: float, color: Color) -> void:
		var base: Vector3 = center - orient(axis, 0.0, 0.0, depth * 0.5)
		var top: Vector3 = center + orient(axis, 0.0, 0.0, depth * 0.5)
		var top_normal: Vector3 = orient(axis, 0.0, 0.0, 1.0)
		var upper: Array[Vector3] = []
		var lower: Array[Vector3] = []
		var counterclockwise: bool = outline[0].direction_to(outline[1]).cross(outline[1].direction_to(outline[2])) > 0.0
		for i in outline.size():
			var j: int = (i + 1) % outline.size()
			var a: Vector3 = orient(axis, outline[i].x, outline[i].y, 0.0)
			var b: Vector3 = orient(axis, outline[j].x, outline[j].y, 0.0)
			upper.append(top + a)
			lower.append(base + a)
			_face([base + a, base + b, top + b, top + a], _side_normal(axis, a, b, counterclockwise), color)
		_face(upper, top_normal, color)
		_face(lower, -top_normal, color)

	func _side_normal(axis: int, a: Vector3, b: Vector3, counterclockwise: bool) -> Vector3:
		var edge: Vector2 = unorient(axis, b - a)
		var outward := Vector2(edge.y, -edge.x) if counterclockwise else Vector2(-edge.y, edge.x)
		return orient(axis, outward.x, outward.y, 0.0)

	func _face(points: Array[Vector3], outward: Vector3, color: Color) -> void:
		var start: int = vertices.size()
		var normal: Vector3 = (outward / size).normalized()
		for point in points:
			vertices.append(point * size)
			normals.append(normal)
			colors.append(color)
		# Godot uses clockwise front faces.
		var reverse: bool = (points[1] - points[0]).cross(points[2] - points[0]).dot(outward) > 0.0
		for i in range(1, points.size() - 1):
			indices.append(start)
			indices.append(start + i + 1 if reverse else start + i)
			indices.append(start + i if reverse else start + i + 1)
