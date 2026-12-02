extends SceneTree

const SOURCE := "res://blender-assets/closeup/storage/"
const OUTPUT := "res://assets/closeup/storage/"


func _initialize() -> void:
	var err := DirAccess.make_dir_recursive_absolute(OUTPUT)
	assert(err == OK, error_string(err))
	for model: String in ["fury_ddr5", "990_pro"]:
		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
		err = gltf.append_from_file(SOURCE + model + ".glb", state)
		assert(err == OK, error_string(err))
		var node := gltf.generate_scene(state)
		var scene := PackedScene.new()
		err = scene.pack(node)
		assert(err == OK, error_string(err))
		var path := OUTPUT + model + ".scn"
		err = ResourceSaver.save(scene, path, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
		assert(err == OK, error_string(err))
		node.free()
		assert(ResourceLoader.get_dependencies(path).is_empty(), "External dependencies in " + model)
		print("Baked and checked ", path)
	quit()
