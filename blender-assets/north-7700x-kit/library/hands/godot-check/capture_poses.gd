extends "res://assembly/hands/glove_visual_regression.gd"
## Run against the game project. Writes the evaluated game mesh for each gesture to user://glove-review.
func capture(model: Node3D, side: int, pose: String) -> void:
	var folder := ProjectSettings.globalize_path("user://glove-review")
	DirAccess.make_dir_recursive_absolute(folder)
	var surfaces := []
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var skin := node.skin
		for i in node.mesh.get_surface_count():
			var arrays := node.mesh.surface_get_arrays(i)
			var verts := current_surface(node, arrays)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var material := node.get_active_material(i) as StandardMaterial3D
			var color := Color.WHITE if not material else material.albedo_color.srgb_to_linear()
			var positions := PackedFloat32Array()
			var colors := PackedFloat32Array()
			for k in verts.size():
				var p := verts[k]
				p = model.global_transform.affine_inverse() * node.global_transform * p
				positions.append_array(PackedFloat32Array([p.x, -p.z, p.y]))
				var tint := color
				if material and material.vertex_color_use_as_albedo and arrays[Mesh.ARRAY_COLOR] != null:
					tint *= arrays[Mesh.ARRAY_COLOR][k]
				colors.append_array(PackedFloat32Array([tint.r, tint.g, tint.b, 1.0]))
			var surface := {"name": str(node.name), "p": Marshalls.raw_to_base64(positions.to_byte_array()), "i": Marshalls.raw_to_base64(indices.to_byte_array()), "c": Marshalls.raw_to_base64(colors.to_byte_array())}
			if skin and material.albedo_texture:
				var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
				surface.uv = Marshalls.raw_to_base64(uvs.to_byte_array())
				surface.tex = "%d-textile.png" % side
				if pose == "open":
					material.albedo_texture.get_image().save_png(folder.path_join(surface.tex))
			surfaces.append(surface)
	var file := FileAccess.open(folder.path_join("%d-%s.json" % [side, pose]), FileAccess.WRITE)
	file.store_string(JSON.stringify(surfaces))
	print("capture ", file.get_path_absolute())
