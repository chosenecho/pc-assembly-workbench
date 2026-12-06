extends Node3D
## Visual-only hardware for the handbook. The service chassis already includes
## the steel backing on the underside, so only its removed panel needs a model.
const GlassPanel := preload("res://assets/assembly_library/caseparts/north-glass-side-panel.scn")
const SteelPanel := preload("res://assets/assembly_library/caseparts/north-steel-side-panel.scn")
const HardwareRules := preload("res://catalog/hardware_rules.gd")

# Match build_case(): the North rests on its cable side, with the front at +X.
# Both library panels have their origin at the midpoint of the bottom edge.
const CASE_ORIGIN := Vector3(0.34, 0.88, 0)
const CASE_BASIS := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
const GLASS_HEIGHT := 0.432
const GLASS_DEPTH := 0.0103 # Includes the spring clips on the inside face.
const RACK_ORIGIN := Vector3(0.348, 0.891, -0.269)
const RACK_ANGLE := 70.0
const SLOT_SPACING := 0.034
const FOAM := Color("51736e")
const FRAME := Color("354247")

var _training: RefCounted
var _gpu_covers: Node3D
var _gpu_covers_in_case: Transform3D
var _gpu_covers_in_tray: Transform3D
var _glass: Node3D
var _steel: Node3D
var _closed: Transform3D
var _rack: Node3D


func setup(game: Node3D, training: RefCounted) -> void:
	_training = training
	_gpu_covers = game.get_node("FractalNorthChassis/GPUExpansionCovers")
	_gpu_covers_in_case = _gpu_covers.global_transform
	_gpu_covers_in_tray = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(-0.889, 0.878, -0.271))
	name = "HandbookSidePanels"
	if not get_parent():
		game.add_child(self)
	refresh()


func refresh() -> void:
	visible = _training != null and _training.active
	var covers_parked: bool = not visible or _training.game.installed.has(&"gpu") or _training.procedures.has_placement(36, &"slot_covers", &"screw_tray")
	_gpu_covers.global_transform = _gpu_covers_in_tray if covers_parked else _gpu_covers_in_case
	if not visible:
		return
	if not _glass:
		_build(get_parent())
	var placements: RefCounted = _training.procedures
	var glass_parked: bool = placements.has_placement(5, &"glass_panel", &"padded_rack") and not placements.has_placement(49, &"glass_panel", &"glass_track")
	var pose := _rack.transform if glass_parked else _closed
	if _glass.transform != pose:
		_glass.transform = pose
	_steel.visible = placements.has_placement(5, &"cable_panel", &"panel_rack") and not placements.has_placement(49, &"cable_panel", &"back_track")


func _build(game: Node3D) -> void:
	var definition: Dictionary = game.catalog.definition(HardwareRules.CASE_ID)
	var outer: Dictionary = definition.dimensions_mm
	var body: Dictionary = definition.geometry.body_excluding_feet_protrusions_and_screws_mm
	var pivot := Vector3(
		(float(outer.length) - float(body.length)) * 0.0005,
		float(outer.width) * 0.001 - GLASS_DEPTH * 0.5,
		(float(body.height) - float(outer.height)) * 0.0005 + GLASS_HEIGHT * 0.5
	)
	_closed = Transform3D(CASE_BASIS, CASE_ORIGIN + pivot)
	_glass = GlassPanel.instantiate()
	_glass.name = "GlassSidePanel"
	add_child(_glass)

	_rack = Node3D.new()
	_rack.name = "PaddedPanelRack"
	_rack.transform = Transform3D(CASE_BASIS.rotated(Vector3.RIGHT, deg_to_rad(RACK_ANGLE)), RACK_ORIGIN)
	add_child(_rack)
	# Keep the two bottom edges level as the second slot moves behind the first.
	var rear_slot := Vector3(SLOT_SPACING, SLOT_SPACING / tan(deg_to_rad(RACK_ANGLE)), 0)
	_steel = SteelPanel.instantiate()
	_steel.name = "CableSidePanel"
	_steel.position = rear_slot
	_rack.add_child(_steel)
	for x: float in [-0.153, 0.153]:
		game.add_box(self, Vector3(RACK_ORIGIN.x + x, 0.875, -0.320), Vector3(0.038, 0.010, 0.126), FRAME)
	for slot: Vector3 in [Vector3.ZERO, rear_slot]:
		# The padded shoe carries the lower edge. Two narrow uprights support
		# the face while leaving the panel outline visible from the bench camera.
		game.add_box(_rack, slot + Vector3(0, -0.008, 0), Vector3(0.025, 0.006, 0.374), FRAME)
		game.add_box(_rack, slot + Vector3(0, -0.0025, 0), Vector3(0.026, 0.005, 0.380), FOAM)
		game.add_box(_rack, slot + Vector3(-0.010, 0.005, 0), Vector3(0.006, 0.014, 0.380), FOAM)
		for along: float in [-0.153, 0.153]:
			game.add_box(_rack, slot + Vector3(0.013, 0.098, along), Vector3(0.009, 0.211, 0.019), FRAME)
			game.add_box(_rack, slot + Vector3(0.007, 0.100, along), Vector3(0.006, 0.203, 0.024), FOAM)
