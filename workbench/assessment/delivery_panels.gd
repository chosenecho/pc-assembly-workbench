extends Node3D
## High-resolution tempered glass and steel cable-side panels for the Fractal North.
## Shared across assessment, free assembly, and 3-posture chassis rotation.

const GlassPanel := preload("res://assets/assembly_library/caseparts/north-glass-side-panel.scn")
const SteelPanel := preload("res://assets/assembly_library/caseparts/north-steel-side-panel.scn")

const CASE_ORIGIN := Vector3(0.34, 0.88, 0.0)
const CASE_BASIS := Basis(Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT)
const GLASS_HEIGHT := 0.432
const GLASS_DEPTH := 0.0103
const STEEL_DEPTH := 0.006

var glass_panel := Node3D.new()
var cable_panel := Node3D.new()


func setup(game: Node3D) -> void:
	name = "DeliveryPanels"
	var definition: Dictionary = game.catalog.definition(game.catalog.CASE_ID)
	var body: Dictionary = definition.geometry.body_excluding_feet_protrusions_and_screws_mm
	var outer: Dictionary = definition.dimensions_mm
	var x := (float(outer.length) - float(body.length)) * 0.0005
	var z := (float(body.height) - float(outer.height)) * 0.0005 + GLASS_HEIGHT * 0.5

	add_child(glass_panel)
	add_child(cable_panel)
	glass_panel.name = "GlassSidePanel"
	cable_panel.name = "CableSidePanel"

	var glass_mesh := GlassPanel.instantiate() as Node3D
	glass_mesh.name = "HighResGlass"
	glass_panel.add_child(glass_mesh)
	glass_panel.transform = Transform3D(CASE_BASIS, CASE_ORIGIN + Vector3(x, float(outer.width) * 0.001 - GLASS_DEPTH * 0.5, z))

	var steel_mesh := SteelPanel.instantiate() as Node3D
	steel_mesh.name = "HighResSteel"
	cable_panel.add_child(steel_mesh)
	# Opposite side (y = 0) mirrors around Z so the exterior finish faces outward (-Y).
	var steel_basis := CASE_BASIS * Basis(Vector3.UP, PI)
	cable_panel.transform = Transform3D(steel_basis, CASE_ORIGIN + Vector3(x, STEEL_DEPTH * 0.5, z))

	set_panels(false, false)


func set_panels(glass: bool, back: bool) -> void:
	glass_panel.visible = glass
	cable_panel.visible = back
