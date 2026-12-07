extends RefCounted
## Layer 2 Primitive 5: Thermal paste dots, peelable thermal liner, or removable protective guard/cap.

enum Kind { PASTE_DOTS, PEEL_LINER, PROTECTIVE_GUARD }

var id: StringName
var label: String
var kind: Kind = Kind.PEEL_LINER
var owner_part_id: StringName = &""
var target_count: int = 1
var filled_sites: Dictionary[int, bool] = {}


static func create(config: Dictionary) -> RefCounted:
	var s := new()
	s.id = config.id
	s.label = str(config.get("label", String(s.id)))
	s.kind = int(config.get("kind", Kind.PEEL_LINER)) as Kind
	s.owner_part_id = config.get("owner_part_id", &"")
	s.target_count = maxi(1, int(config.get("target_count", 1)))
	s.reset()
	return s


func reset() -> void:
	filled_sites.clear()


func count() -> int:
	return filled_sites.size()


func is_complete() -> bool:
	return filled_sites.size() >= target_count


func apply_site(index := 0) -> bool:
	if index < 0 or index >= target_count or filled_sites.has(index):
		return false
	filled_sites[index] = true
	return true


func complete_all() -> void:
	for i in target_count:
		filled_sites[i] = true
