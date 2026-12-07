extends RefCounted
## Layer 2 Primitive 4: Physical 3D cable harness (single-ended fixed or double-ended modular).

enum Category { PSU_MODULAR, INTERNAL_FAN, FRONT_IO, EXTERNAL }

var id: StringName
var label: String
var tag: String = ""
var category: Category = Category.PSU_MODULAR
var double_ended: bool = false
var source_part_id: StringName = &""
var source_socket_ids: Array[StringName] = []
var source_connected_socket: StringName = &""
var device_part_id: StringName = &""
var compatible_sockets: Array[StringName] = []
var expected_sockets: Array[StringName] = []
var default_grommet: StringName = &""
var allowed_grommets: Array[StringName] = []
var routed_grommet: StringName = &""
var connected_socket: StringName = &""


static func create(config: Dictionary) -> RefCounted:
	var c := new()
	c.id = config.id
	c.label = str(config.get("label", String(c.id)))
	c.tag = str(config.get("tag", c.label))
	c.category = int(config.get("category", Category.PSU_MODULAR)) as Category
	c.double_ended = bool(config.get("double_ended", false))
	c.source_part_id = config.get("source_part_id", &"")
	c.device_part_id = config.get("device_part_id", &"")
	c.default_grommet = config.get("default_grommet", &"")
	for key in ["source_socket_ids", "compatible_sockets", "expected_sockets", "allowed_grommets"]:
		var target: Array[StringName] = c.get(key)
		for item in config.get(key, []):
			target.append(StringName(item))
	if c.allowed_grommets.is_empty() and c.default_grommet != &"":
		c.allowed_grommets.append(c.default_grommet)
	c.reset()
	return c


func reset() -> void:
	source_connected_socket = &"" if double_ended else (source_socket_ids[0] if not source_socket_ids.is_empty() else &"fixed")
	routed_grommet = &""
	connected_socket = &""


func is_source_connected() -> bool:
	return not double_ended or source_connected_socket != &""


func is_device_connected() -> bool:
	return connected_socket != &""


func is_fully_connected() -> bool:
	return is_source_connected() and is_device_connected()


func is_correctly_connected() -> bool:
	return is_fully_connected() and connected_socket in expected_sockets
