extends SceneTree
## Run against the game project to export the evaluated hands to user://glove-review.

const Glove := preload("res://assembly/hands/glove_visual.gd")
const POSES := {
	"open": [false, false, false],
	"press": [false, false, true],
	"pinch": [true, false, false],
	"grip": [false, true, false],
	"drive": [false, true, true],
	"pinch_press": [true, false, true],
	"brace": [false, true, true],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for side in 2:
		var visual := Glove.new()
		root.add_child(visual)
		visual.setup(side)
		var model := visual.get_node("ServiceGlove") as Node3D
		var hand := {"active": true, "pose": Transform3D.IDENTITY}
		for pose: String in POSES:
			var buttons: Array = POSES[pose]
			hand.pinch = buttons[0]
			hand.grip = buttons[1]
			hand.press = buttons[2]
			hand.brace = pose == "brace"
			visual.display(hand, true, 0.2)
			capture(model, side, pose)
		visual.free()
	quit()


## Evaluate weighted vertices in the same bind space as the renderer.
static func current_surface(node: MeshInstance3D, arrays: Array) -> PackedVector3Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	if not node.skin:
		return vertices
	var skeleton := node.get_node(node.skeleton) as Skeleton3D
	var transforms: Array[Transform3D] = []
	for index in node.skin.get_bind_count():
		var bone := node.skin.get_bind_bone(index)
		if bone < 0:
			bone = skeleton.find_bone(node.skin.get_bind_name(index))
		transforms.append(skeleton.get_bone_global_pose(bone) * node.skin.get_bind_pose(index))
	for index in vertices.size():
		var position := Vector3.ZERO
		for influence in 4:
			var offset := 4 * index + influence
			var weight: float = arrays[Mesh.ARRAY_WEIGHTS][offset]
			if weight > 0:
				position += (transforms[arrays[Mesh.ARRAY_BONES][offset]] * vertices[index]) * weight
		vertices[index] = position
	return vertices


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
