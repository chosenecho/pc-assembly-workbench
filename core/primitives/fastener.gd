extends RefCounted
## Layer 2 Primitive 2: Unified screw, captive spring screw, or standoff.

enum Kind { SCREW, CAPTIVE_SCREW, STANDOFF }
enum Location { TRAY, SEATED, HELD }

var id: StringName
var label: String
var kind: Kind = Kind.SCREW
var part_id: StringName = &""
var travel: float = 0.0024
var pitch: float = 0.0008
var depth: float = 0.0
var initial_depth: float = 0.0
var initial_location: Location = Location.TRAY
var location: Location = Location.TRAY
var alternate_pair_id: StringName = &""
var alternate_lead: float = 0.0
var occluded_by_parts: Array[StringName] = []
var required_mounted_parts: Array[StringName] = []


static func create(config: Dictionary) -> RefCounted:
	var f := new()
	f.id = config.id
	f.label = str(config.get("label", String(f.id)))
	f.kind = int(config.get("kind", Kind.SCREW)) as Kind
	f.part_id = config.get("part_id", &"")
	f.travel = float(config.get("travel", 0.0024))
	f.pitch = float(config.get("pitch", 0.0008))
	f.initial_depth = clampf(float(config.get("initial_depth", 0.0)), 0.0, f.travel)
	var default_loc := Location.SEATED if f.kind == Kind.CAPTIVE_SCREW or f.initial_depth > 0.0 else Location.TRAY
	f.initial_location = int(config.get("initial_location", default_loc)) as Location
	f.alternate_pair_id = config.get("alternate_pair_id", &"")
	f.alternate_lead = float(config.get("alternate_lead", 0.0))
	for item in config.get("occluded_by_parts", []):
		f.occluded_by_parts.append(StringName(item))
	for item in config.get("required_mounted_parts", []):
		f.required_mounted_parts.append(StringName(item))
	f.reset()
	return f


func reset() -> void:
	location = initial_location
	depth = initial_depth


func is_seated() -> bool:
	return location == Location.SEATED


func is_tight() -> bool:
	return is_seated() and depth >= travel - 0.000001


func is_loose() -> bool:
	return not is_seated() or depth <= 0.000001


func ratio() -> float:
	return clampf(depth / maxf(0.00001, travel), 0.0, 1.0)
