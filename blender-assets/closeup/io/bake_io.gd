extends SceneTree
## Bake the Blender GLB into a single self-contained native mesh library.
## Run after build_io.py with Godot --headless --script through the Godot bridge.

const OUTPUT := "res://assets/closeup/io/IOMacro.res"

func _initialize() -> void:
	var path := OS.get_temp_dir().path_join("IOMacro_work/IOMacro.glb")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var parse_error := document.append_from_file(path, state)
	if parse_error != OK:
		push_error("Could not load modelling intermediate %s (%s)" % [path, error_string(parse_error)])
		quit(1)
		return
	var tree := document.generate_scene(state)
	var library := MeshLibrary.new()
	for node: Node in tree.find_children("IOMacro_*", "MeshInstance3D", true, false):
		var item := node as MeshInstance3D
		var id := library.get_last_unused_item_id()
		library.create_item(id)
		library.set_item_name(id, String(item.name).trim_prefix("IOMacro_"))
		library.set_item_mesh(id, item.mesh)
	if library.get_item_list().size() != 17:
		push_error("Expected seventeen I/O display meshes, found %d" % library.get_item_list().size())
		tree.free()
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUTPUT.get_base_dir())
	var result := ResourceSaver.save(library, OUTPUT, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
	tree.free()
	if result != OK or not ResourceLoader.get_dependencies(OUTPUT).is_empty():
		push_error("Bundling I/O meshes failed")
		quit(1)
		return
	var ready := ResourceLoader.load(OUTPUT, "MeshLibrary", ResourceLoader.CACHE_MODE_IGNORE) as MeshLibrary
	var total_triangles := 0
	for id in ready.get_item_list():
		var item := ready.get_item_mesh(id) as ArrayMesh
		for surface in item.get_surface_count():
			total_triangles += item.surface_get_array_index_len(surface) / 3
	print("Baked %d I/O meshes, %d triangles, zero external dependencies" % [ready.get_item_list().size(), total_triangles])
	quit()
