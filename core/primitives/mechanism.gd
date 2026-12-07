extends RefCounted
## Layer 2 Primitive 3: Physical latch, lever, rocker switch, or momentary button.

enum Kind { LATCH, LEVER, SWITCH, BUTTON }

var id: StringName
var label: String
var kind: Kind = Kind.LATCH
var part_id: StringName = &""
var initial_open: bool = false
var open: bool = false
var blocked_by_parts: Array[StringName] = []
var require_part_mounted_to_close: StringName = &""
var is_external: bool = false


static func create(config: Dictionary) -> RefCounted:
	var m := new()
	m.id = config.id
	m.label = str(config.get("label", String(m.id)))
	m.kind = int(config.get("kind", Kind.LATCH)) as Kind
	m.part_id = config.get("part_id", &"")
	m.initial_open = bool(config.get("initial_open", false))
	m.require_part_mounted_to_close = config.get("require_part_mounted_to_close", &"")
	m.is_external = bool(config.get("is_external", false))
	for item in config.get("blocked_by_parts", []):
		m.blocked_by_parts.append(StringName(item))
	m.reset()
	return m


func reset() -> void:
	open = initial_open
