extends SceneTree
## Run in the game project after generating parts/service-glove-{l,r}.glb in Blender.
const SOURCE := "res://blender-assets/north-7700x-kit/library/hands/parts/"
const DEST := "res://assets/assembly_library/hands/"

func _initialize() -> void:
	for side in ["l", "r"]:
		var stem: String = "service-glove-" + side
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(ProjectSettings.globalize_path(SOURCE + stem + ".glb"), state) != OK:
			quit(1)
			return
		var model := doc.generate_scene(state)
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
