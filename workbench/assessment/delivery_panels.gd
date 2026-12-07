extends Node3D

var glass_panel := Node3D.new()
var cable_panel := Node3D.new()

func setup(game: Node3D) -> void:
	name = "DeliveryPanels"
	var definition: Dictionary = game.catalog.definition(game.catalog.CASE_ID)
	var body: Dictionary = definition.geometry.body_excluding_feet_protrusions_and_screws_mm
	var envelope: Dictionary = definition.dimensions_mm
	var depth := float(body.length) * 0.001 - 0.015
	var height := float(body.height) * 0.001 - 0.006
	var x := 0.34 + (float(envelope.length) - float(body.length)) * 0.0005 - 0.005
	var z := (float(body.height) - float(envelope.height)) * 0.0005
	add_child(glass_panel)
	add_child(cable_panel)
	glass_panel.name = "GlassSidePanel"
	cable_panel.name = "CableSidePanel"
	glass_panel.position = Vector3(x, 0.88 + float(envelope.width) * 0.001, z)
	cable_panel.position = Vector3(x, 0.879, z)
	var glass: MeshInstance3D = game.add_box(glass_panel, Vector3.ZERO, Vector3(depth, 0.003, height), Color("4f6769"))
	var tint := glass.material_override as StandardMaterial3D
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.albedo_color = Color(0.25, 0.34, 0.35, 0.40)
	tint.roughness = 0.15
	for sign_value: float in [-1.0, 1.0]:
		game.add_box(glass_panel, Vector3(sign_value * (depth - 0.010) / 2, 0, 0), Vector3(0.010, 0.004, height), Color("333c40"))
		game.add_box(glass_panel, Vector3(0, 0, sign_value * (height - 0.008) / 2), Vector3(depth, 0.004, 0.008), Color("333c40"))
	game.add_box(cable_panel, Vector3.ZERO, Vector3(depth, 0.002, height), Color("363d41"))
	set_panels(false, false)

func set_panels(glass: bool, back: bool) -> void:
	glass_panel.visible = glass
	cable_panel.visible = back
