extends SceneTree

const SOURCE := "res://blender-assets/closeup/gpu/graphics_card.glb"
const DEST := "res://assets/closeup/gpu/"

func _initialize() -> void:
	var err := DirAccess.make_dir_recursive_absolute(DEST)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if err == OK:
		err = document.append_from_file(SOURCE, state)
	if err != OK:
		printerr(error_string(err))
		quit(1)
		return
	var model := document.generate_scene(state)
	var rotor := model.find_child("Rotor", true, false) as MeshInstance3D
	if not rotor or not model.find_child("IntakeShroud", true, false):
		printerr("Incomplete GPU bake input")
		model.free()
		quit(1)
		return
	var flags := ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES
	err = ResourceSaver.save(rotor.mesh, DEST + "impeller.res", flags)
	rotor.free()
	var packed := PackedScene.new()
	if err == OK:
		err = packed.pack(model)
	if err == OK:
		err = ResourceSaver.save(packed, DEST + "cooler.scn", flags)
	model.free()
	print("GPU asset bake: ", error_string(err))
	quit(0 if err == OK else 1)
