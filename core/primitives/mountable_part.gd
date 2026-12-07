extends RefCounted
## Layer 2 Primitive 1: Any installable hardware body or sub-part
## (motherboard, CPU, RAM, SSD, M.2 cover, cooler tower, cooler fan,
## mounting kit pieces, GPU, PSU, case fan, slot covers, side panels).

enum State { TRAY, HELD, MOUNTED }

var id: StringName
var label: String
var definition_id: String = ""
var socket_id: StringName = &""
var parent_part_id: StringName = &""
var can_preinstall_on_mat: bool = false
var required_mounted_parts: Array[StringName] = []
var blocked_by_mounted: Array[StringName] = []
var required_mechanisms_open: Array[StringName] = []
var required_mechanisms_for_remove: Array[StringName] = []
var required_fasteners_for_install: Array[StringName] = []
var fastener_ids: Array[StringName] = []
var min_fasteners_for_flip: int = 0
var flip_lock_mechanisms_closed: Array[StringName] = []
var orientation_steps: int = 1
var current_orientation: int = 0
var initial_state: State = State.TRAY
var state: State = State.TRAY
var auto_close_mechanisms_on_install: Array[StringName] = []


static func create(config: Dictionary) -> RefCounted:
	var p := new()
	p.id = config.id
	p.label = str(config.get("label", String(p.id)))
	p.definition_id = str(config.get("definition_id", ""))
	p.socket_id = config.get("socket_id", &"")
	p.parent_part_id = config.get("parent_part_id", &"")
	p.can_preinstall_on_mat = bool(config.get("can_preinstall_on_mat", false))
	for key in [
		"required_mounted_parts",
		"blocked_by_mounted",
		"required_mechanisms_open",
		"required_mechanisms_for_remove",
		"required_fasteners_for_install",
		"fastener_ids",
		"flip_lock_mechanisms_closed",
		"auto_close_mechanisms_on_install",
	]:
		var target: Array[StringName] = p.get(key)
		for item in config.get(key, []):
			target.append(StringName(item))
	p.min_fasteners_for_flip = int(config.get("min_fasteners_for_flip", 0))
	p.orientation_steps = maxi(1, int(config.get("orientation_steps", 1)))
	p.initial_state = int(config.get("initial_state", State.TRAY)) as State
	p.reset()
	return p


func reset() -> void:
	state = initial_state
	current_orientation = 0


func is_mounted() -> bool:
	return state == State.MOUNTED


func is_oriented() -> bool:
	return (current_orientation % orientation_steps) == 0


func rotate_step(delta_steps := 1) -> void:
	if orientation_steps > 1:
		current_orientation = posmod(current_orientation + delta_steps, orientation_steps)
