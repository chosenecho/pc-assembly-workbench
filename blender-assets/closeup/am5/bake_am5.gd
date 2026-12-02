extends SceneTree

## Run after build_am5.py with --headless --path . --script res://blender-assets/closeup/am5/bake_am5.gd
const DEST := "res://assets/closeup/am5/"
const KEYS := ["ryzen_7700x", "socket_body", "socket_contact", "retention_brackets", "vrm_banks", "socket_lever"]


func _initialize() -> void:
	var stage := OS.get_environment("TEMP")
	if stage.is_empty():
		stage = OS.get_environment("TMPDIR")
	if stage.is_empty():
		stage = "/tmp"
	stage = stage.path_join("BenchMacroAM5")
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DEST))
	if err != OK:
		push_error(error_string(err))
		quit(1)
		return
	for key: String in KEYS:
		if not bake(key, stage.path_join(key + ".glb")):
			quit(1)
			return
	quit(0)


func bake(key: String, glb: String) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(glb, state)
	if err != OK:
		push_error("%s: %s" % [glb, error_string(err)])
		return false
	var tree := doc.generate_scene(state)
	if tree == null:
		return false
	var instances := tree.find_children("*", "MeshInstance3D", true, false)
	if tree is MeshInstance3D:
		instances.append(tree)
	if instances.size() != 1:
		push_error("Expected one joined mesh for " + key)
		tree.free()
		return false
	var item: MeshInstance3D = instances[0]
	var mesh := item.mesh as ArrayMesh
	var identity := true
	var ancestor: Node3D = item
	while ancestor != null:
		identity = identity and ancestor.transform.is_equal_approx(Transform3D.IDENTITY)
		ancestor = ancestor.get_parent() as Node3D
	if not identity or mesh == null:
		push_error("Invalid mesh frame for " + key)
		tree.free()
		return false
	var output := DEST + key + ".res"
	err = ResourceSaver.save(mesh, output, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
	tree.free()
	if err != OK:
		push_error("%s: %s" % [output, error_string(err)])
		return false
	var loaded := ResourceLoader.load(output, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	if loaded == null or not ResourceLoader.get_dependencies(output).is_empty():
		push_error("Resource did not reload independently: " + output)
		return false
	var triangles := 0
	for i in loaded.get_surface_count():
		var count := loaded.surface_get_array_index_len(i)
		triangles += (count if count > 0 else loaded.surface_get_array_len(i)) / 3
	var bounds := loaded.get_aabb()
	print("%s  TRIANGLES %d  SURFACES %d  MIN_MM %s  MAX_MM %s" % [key, triangles, loaded.get_surface_count(), bounds.position * 1000, bounds.end * 1000])
	return triangles > 0 and bounds.has_volume()
