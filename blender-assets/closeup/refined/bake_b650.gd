extends SceneTree

## After running export_b650.py in Blender, run this script with Godot --headless --path . --script.
const STAGING := "res://.godot/b650-bake/"
const DESTINATION := "res://assets/precision/b650_tomahawk.scn"
const DETAIL_DISTANCES := {&"SocketContacts": 0.68, &"BoardTraces": 0.85, &"MicroComponents": 1.15, &"Silkscreen": 1.25}


func _initialize() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STAGING + "mesh.json"))
	var data := FileAccess.open(STAGING + "mesh.bin", FileAccess.READ)
	if info.is_empty() or data == null:
		printerr("Missing B650 geometry. Run export_b650.py in the refined Blender file first.")
		quit(1)
		return
	var board := Node3D.new()
	board.name = "B650Tomahawk"
	var material := make_palette(info.materials)
	var lod_count := 0
	var triangle_count := 0
	for group: Dictionary in info.groups:
		var n := int(group.vertices)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = data.get_buffer(n * 12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = data.get_buffer(n * 12).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = data.get_buffer(n * 8).to_vector2_array()
		arrays[Mesh.ARRAY_INDEX] = data.get_buffer(int(group.indices) * 4).to_int32_array()
		var builder := ImporterMesh.new()
		builder.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material, group.name)
		# Preserve legible legends and machined holes at their original close-up resolution.
		# Additional index buffers share the vertices and are selected by screen-space error.
		if int(group.indices) > 600:
			builder.generate_lods(25.0, 60.0, [])
		lod_count += builder.get_surface_lod_count(0)
		triangle_count += int(group.indices) / 3
		var part := MeshInstance3D.new()
		var path := NodePath(group.name)
		part.name = path.get_name(path.get_name_count() - 1)
		part.mesh = builder.get_mesh()
		part.mesh.resource_name = group.name
		part.position = Vector3(group.pivot[0], group.pivot[1], group.pivot[2])
		if path.get_name_count() == 2:
			var housing := board.get_node(NodePath(path.get_name(0))) as MeshInstance3D
			part.position -= housing.position
			housing.add_child(part)
		else:
			board.add_child(part)
		part.owner = board
		if DETAIL_DISTANCES.has(part.name):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.visibility_range_end = DETAIL_DISTANCES[part.name]
			part.visibility_range_end_margin = 0.04
	var scene := PackedScene.new()
	var error := scene.pack(board)
	if error == OK:
		error = ResourceSaver.save(scene, DESTINATION, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
	board.free()
	if error != OK:
		printerr("B650 bake: ", error_string(error))
		quit(1)
		return
	# Reload the actual bundled scene, including its texture payload and moving subassemblies.
	var disk_scene := ResourceLoader.load(DESTINATION, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var baked := disk_scene.instantiate() as Node3D
	var pcb := baked.get_node("PCB") as MeshInstance3D
	var bounds := pcb.get_aabb()
	var baked_material := pcb.mesh.surface_get_material(0) as StandardMaterial3D
	var texture := baked_material.albedo_texture as PortableCompressedTexture2D
	var meshes := baked.find_children("*", "MeshInstance3D", true, false)
	var valid := bounds.size.distance_to(Vector3(0.24384, 0.00160, 0.30480)) < 0.00001
	valid = valid and absf(bounds.end.y - 0.0035) < 0.000001 and meshes.size() == info.groups.size()
	valid = valid and texture != null and texture.get_size().x == info.materials.size()
	valid = valid and baked.has_node("PrimaryM2Shield/CoverScrew2") and baked.has_node("DimmB2North")
	print("B650 baked scene: ", meshes.size(), " meshes, ", triangle_count, " triangles, ", lod_count, " LOD index buffers, PCB ", bounds, ", palette ", texture.get_size(), ", verified ", valid)
	baked.free()
	quit(0 if valid else 1)


func make_palette(entries: Array) -> StandardMaterial3D:
	var albedo := Image.create_empty(entries.size(), 1, false, Image.FORMAT_RGB8)
	var metallic_roughness := Image.create_empty(entries.size(), 1, false, Image.FORMAT_RGB8)
	for i in entries.size():
		var entry: Array = entries[i]
		albedo.set_pixel(i, 0, Color(entry[0], entry[1], entry[2]).linear_to_srgb())
		metallic_roughness.set_pixel(i, 0, Color(1, entry[3], entry[4]))
	var material := StandardMaterial3D.new()
	material.resource_name = "B650 solder mask, printing, polymers and metals"
	material.albedo_texture = embedded_texture(albedo)
	material.roughness_texture = embedded_texture(metallic_roughness)
	material.metallic_texture = material.roughness_texture
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	material.metallic = 1.0
	material.roughness = 1.0
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.texture_repeat = false
	return material


func embedded_texture(image: Image) -> PortableCompressedTexture2D:
	var texture := PortableCompressedTexture2D.new()
	texture.keep_compressed_buffer = true
	texture.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	return texture
