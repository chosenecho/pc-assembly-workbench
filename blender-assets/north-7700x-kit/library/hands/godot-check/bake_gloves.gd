extends SceneTree
## Run in the game project after exporting the skinned hands in Blender.
## Pass -- --operator-hands to bake the segmented C pair.
const SOURCE := "res://blender-assets/north-7700x-kit/library/hands/parts/"
const DEST := "res://assets/assembly_library/hands/"

static func apply_glove_colors(model: Node) -> void:
	# glTF COLOR_0 stores a linear multiplier for the base color.
	for body: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in body.mesh.get_surface_count():
			var material := body.mesh.surface_get_material(surface) as StandardMaterial3D
			if material and body.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR:
				material.vertex_color_use_as_albedo = true
				material.vertex_color_is_srgb = false
				material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED


func _initialize() -> void:
	var asset := "operator-hand" if "--operator-hands" in OS.get_cmdline_user_args() else "service-glove"
	bake_pair(asset)


func bake_pair(asset: String) -> void:
	for side in ["l", "r"]:
		var stem: String = asset + "-" + side
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(ProjectSettings.globalize_path(SOURCE + stem + ".glb"), state) != OK:
			quit(1)
			return
		var model := doc.generate_scene(state)
		if model == null:
			quit(1)
			return
		apply_glove_colors(model)
		var packed := PackedScene.new()
		var skeleton := model.find_children("*", "Skeleton3D", true, false)
		if skeleton.size() != 1 or skeleton[0].get_bone_count() != 16 or packed.pack(model) != OK:
			model.free()
			quit(1)
			return
		var err := ResourceSaver.save(packed, DEST + stem + ".scn", ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
		model.free()
		if err != OK:
			quit(1)
			return
		print("Baked ", DEST + stem + ".scn")
	quit(0)
