extends SceneTree
## Pack the Blender glTF export with its meshes and PBR materials.
const SOURCE := "res://blender-assets/closeup/driver/electric_ph2_driver.glb"
const DEST := "res://assets/precision/electric_ph2_driver.scn"
const REQUIRED := [&"Power_Paddle", &"Direction_Rocker", &"Spindle", &"TIP_PH2", &"Grip_Center",
	&"Index_Pad", &"Thumb_Rocker", &"Directional_Lightpipe", &"Worklight_Lens_1", &"Worklight_Lens_2", &"Worklight_Lens_3"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _bake() else 1)


func _bake() -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	var error := document.append_from_file(SOURCE, state)
	if error != OK:
		printerr("ED-02 glTF import failed: ", error_string(error))
		return false
	_apply_surface_factors(state)
	var model := document.generate_scene(state) as Node3D
	if model == null:
		printerr("ED-02 glTF did not contain a 3D scene")
		return false
	root.add_child(model, false, Node.INTERNAL_MODE_BACK)
	for node_name in REQUIRED:
		if model.find_child(node_name, true, false) == null:
			printerr("ED-02 is missing ", node_name)
			model.free()
			return false
	var tip := model.find_child("TIP_PH2", true, false) as Node3D
	var tip_position := model.to_local(tip.global_position)
	if tip_position.distance_to(Vector3(0, 0, -0.105)) > 0.00001:
		printerr("ED-02 tip offset is ", tip_position)
		model.free()
		return false
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var mesh_count := meshes.size()
	if mesh_count != 57 or not model.find_children("*", "Skeleton3D", true, false).is_empty() or not model.find_children("*", "Light3D", true, false).is_empty():
		printerr("ED-02 does not match the product collection. Meshes: ", mesh_count)
		model.free()
		return false
	var textured_meshes := 0
	for mesh: MeshInstance3D in meshes:
		var material := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		if material != null and material.normal_enabled and material.normal_texture != null:
			textured_meshes += 1
	if textured_meshes != 35:
		printerr("ED-02 expected 35 meshes with baked grain, got ", textured_meshes)
		model.free()
		return false
	root.remove_child(model)
	var scene := PackedScene.new()
	error = scene.pack(model)
	if error == OK:
		error = ResourceSaver.save(scene, DEST, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
	model.free()
	if error != OK or not ResourceLoader.get_dependencies(DEST).is_empty():
		printerr("ED-02 scene bake failed: ", error_string(error))
		return false
	print("Baked ED-02 with ", mesh_count, " meshes, ", textured_meshes, " normal maps and its tip at ", tip_position)
	return true


func _apply_surface_factors(state: GLTFState) -> void:
	# Transfer the scalar Blender extensions to the imported Godot materials.
	var source: Array = state.json.get("materials", [])
	var materials := state.get_materials()
	for i in materials.size():
		var material := materials[i] as StandardMaterial3D
		if material == null:
			continue
		var extensions: Dictionary = source[i].get("extensions", {})
		var coat: Dictionary = extensions.get("KHR_materials_clearcoat", {})
		if not coat.is_empty():
			material.clearcoat_enabled = true
			material.clearcoat = coat.get("clearcoatFactor", 0.0)
			material.clearcoat_roughness = coat.get("clearcoatRoughnessFactor", 0.0)
		var brushed: Dictionary = extensions.get("KHR_materials_anisotropy", {})
		if not brushed.is_empty():
			material.anisotropy_enabled = true
			material.anisotropy = brushed.get("anisotropyStrength", 0.0)
