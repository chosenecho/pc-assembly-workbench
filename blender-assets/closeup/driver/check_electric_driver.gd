extends SceneTree
## Exercise the baked ED-02 and service gloves through their runtime entry points.
const DriverVisual := preload("res://assembly/mounts/electric_driver_visual.gd")
const GloveVisual := preload("res://assembly/hands/glove_visual.gd")
const ContactPoses := preload("res://assembly/hands/glove_contact_poses.gd")
const TIP := Vector3(0, 0, -0.105)
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var driver := DriverVisual.new()
	root.add_child(driver)
	driver.setup()
	driver.set_process(false)
	driver.transform = Transform3D(Basis.from_euler(Vector3(0.46, -1.02, 0.08)), Vector3(0.4, 0.9, 0.2))
	var tip := driver.find_child("TIP_PH2", true, false) as Node3D
	var pad := driver.find_child("Index_Pad", true, false) as Node3D
	var spindle := driver.find_child("Spindle", true, false) as Node3D
	var lamp := driver.find_child("Worklight", true, false) as SpotLight3D
	var pad_rest := driver.to_local(pad.global_position)
	_check(driver.to_local(tip.global_position).distance_to(TIP) < 0.000001, "rest tip coordinate")
	_check(not lamp.visible and is_zero_approx(lamp.light_energy), "worklight off at rest")
	_check(ResourceLoader.get_dependencies("res://assets/precision/electric_ph2_driver.scn").is_empty(), "materials and meshes are bundled")
	var housing := driver.find_child("Teal*", true, false) as MeshInstance3D
	var housing_mat := housing.mesh.surface_get_material(0) as StandardMaterial3D
	_check(housing_mat.normal_enabled and housing_mat.normal_texture != null and _has_grain(housing_mat.normal_texture.get_image()), "housing retains baked grain")
	_check(is_equal_approx(housing_mat.roughness, 0.33) and housing_mat.clearcoat_enabled and is_equal_approx(housing_mat.clearcoat, 0.13), "housing retains the nylon PBR factors")
	var shank := driver.find_child("Bit*", true, false) as MeshInstance3D
	var shank_mat := shank.mesh.surface_get_material(0) as StandardMaterial3D
	_check(shank_mat.anisotropy_enabled and is_equal_approx(shank_mat.anisotropy, 0.44), "shank retains its anisotropy factor")
	var position_before := driver.rocker_position()
	driver.direction_changed()
	driver.update_visual(1.0, 0.7, 0.65, true, true, 0.5)
	_check(is_equal_approx(driver.to_local(pad.global_position).y - pad_rest.y, -0.0012), "paddle stroke")
	_check(lamp.visible and is_equal_approx(lamp.light_energy, 0.7 * 0.42), "worklight intensity")
	for i in range(1, 4):
		var lens := driver.find_child("Worklight_Lens_%d" % i, true, false) as MeshInstance3D
		var material := lens.get_surface_override_material(0) as StandardMaterial3D
		_check(material.emission_enabled and is_equal_approx(material.emission_energy_multiplier, 0.7 * 3.1), "lens %d emission" % i)
	var axis_before := spindle.global_basis
	driver._process(0.063)
	_check(spindle.global_basis.is_equal_approx(axis_before), "startup recoil leaves spindle rotation unchanged")
	_check(driver.to_local(tip.global_position).distance_to(TIP) < 0.000001, "recoil leaves tip at 105 mm")
	_check(driver.rocker_position().distance_to(position_before) > 0.00005, "direction switch moves the contact marker")
	var motor := driver.get_node("Motor") as AudioStreamPlayer3D
	_check(motor.playing and is_equal_approx(motor.pitch_scale, lerpf(0.58, 1.19, 0.5)), "motor loop follows the speed")
	var click := driver.get_node("ToolClick") as AudioStreamPlayer3D
	driver.stop_feedback(true)
	var tightening := click.stream
	driver.stop_feedback(false)
	_check(click.stream != tightening, "tightening and loosening use different samples")
	driver.update_visual(0.0, 0.0, -0.42, true, false, 0.0)
	driver._process(0.20)
	_check(not motor.playing and not lamp.visible, "motor and worklight release")

	var hover_contacts: Array[Dictionary] = []
	var press_contacts: Array[Dictionary] = []
	for side in 2:
		var glove := GloveVisual.new()
		root.add_child(glove)
		glove.setup(side)
		var hand := {"pose": driver.global_transform, "active": true, "press": false, "grip": true, "pinch": false, "grip_style": &"driver_handle", "driver_wrap": 0.0}
		var original := hand.duplicate()
		_check(driver.fit_hand(hand, side, 0.0, 0.0) == original, "side %d retains existing pickup at wrap 0" % side)
		glove.display(hand, true, 1.0)
		hand.driver_wrap = 1.0
		glove.display(driver.fit_hand(hand, side, 1.0, 0.0), true, 1.0)
		var wrist_before := glove.get_node("ServiceGlove") as Node3D
		var expected := driver.global_transform * ContactPoses.electric_driver_wrist(side == 0)
		_check(wrist_before.global_transform.is_equal_approx(expected), "side %d wrist agrees with fit" % side)
		hover_contacts.append(_index_contact(glove, driver, pad))
		var index_before := glove._joints[0].quaternion
		var middle_before := glove._joints[3].quaternion
		var thumb_before := glove._joints[12].quaternion
		driver.update_visual(1.0, 0.0, 0.0, false, false, 0.0)
		glove.display(driver.fit_hand(hand, side, 1.0, 1.0), true, 1.0)
		press_contacts.append(_index_contact(glove, driver, pad))
		_check(not glove._joints[0].quaternion.is_equal_approx(index_before), "side %d index presses" % side)
		_check(glove._joints[3].quaternion.is_equal_approx(middle_before), "side %d middle finger stays planted" % side)
		driver.direction_changed()
		driver.update_visual(0.0, 0.0, 0.0, true, false, 0.0)
		driver._process(0.063)
		glove.display(driver.fit_hand(hand, side, 1.0, 0.0), true, 1.0)
		_check(not glove._joints[12].quaternion.is_equal_approx(thumb_before), "side %d thumb moves to the selector" % side)
		driver._process(0.10)
		glove.display(driver.fit_hand(hand, side, 1.0, 0.0), true, 1.0)
		_check(glove._joints[12].quaternion.is_equal_approx(thumb_before), "side %d thumb settles on the grip" % side)
		hand.driver_wrap = 0.0
		_check(driver.fit_hand(hand, side, 0.0, 0.0) == original, "side %d returns to existing put-down pose" % side)
	_diagnose_clearance(hover_contacts, press_contacts)
	quit(0 if _failures == 0 else 1)


func _diagnose_clearance(hover: Array[Dictionary], press: Array[Dictionary]) -> void:
	for side in 2:
		_check(absf(hover[side].gap - 0.002) < 0.0006, "side %d hovers approximately 2 mm above the paddle" % side)
		_check(absf(press[side].gap) < 0.0004, "side %d reaches the depressed paddle" % side)
		_check(hover[side].normal.dot(press[side].normal) > 0.9, "side %d maintains index pad orientation through the press" % side)
	for contacts in [hover, press]:
		var right: Vector3 = contacts[1].normal
		var left: Vector3 = contacts[0].normal
		_check(left.dot(Vector3(-right.x, right.y, right.z)) > 0.999, "left and right index normals mirror")
		_check(left.dot(Vector3.DOWN) > 0.85 and right.dot(Vector3.DOWN) > 0.85, "index pads face the paddle on both hands")
	print("Index gaps (L/R, mm): hover ", hover[0].gap * 1000.0, " / ", hover[1].gap * 1000.0,
		", pressed ", press[0].gap * 1000.0, " / ", press[1].gap * 1000.0)
	print("Index normals (L/R): hover ", hover[0].normal, " / ", hover[1].normal,
		", pressed ", press[0].normal, " / ", press[1].normal)
	print("ED-02 verification failures: ", _failures)


func _index_contact(glove: Node3D, driver: Node3D, pad: Node3D) -> Dictionary:
	var skeleton := glove.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var index_dip := skeleton.find_bone("Index_DIP")
	var paddle_top := driver.to_local(pad.global_position)
	var clearance := INF
	var pad_normal := Vector3.ZERO
	for mesh in glove.find_children("*", "MeshInstance3D", true, false):
		var skinned := mesh as MeshInstance3D
		var skin := skinned.skin
		if skin == null:
			continue
		var bone_transforms: Array[Transform3D] = []
		var bone_ids: Array[int] = []
		for bind in skin.get_bind_count():
			var bone := skin.get_bind_bone(bind)
			if not skin.get_bind_name(bind).is_empty():
				bone = skeleton.find_bone(skin.get_bind_name(bind))
			bone_ids.append(bone)
			bone_transforms.append(driver.global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind))
		for surface in skinned.mesh.get_surface_count():
			var arrays := skinned.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := bones.size() / vertices.size()
			for i in vertices.size():
				var offset := i * stride
				if bone_ids[bones[offset]] != index_dip:
					continue
				var posed := Vector3.ZERO
				for j in stride:
					if weights[offset + j] > 0.0:
						posed += (bone_transforms[bones[offset + j]] * vertices[i]) * weights[offset + j]
				var gap := posed.y - paddle_top.y
				if gap < clearance and absf(posed.x - paddle_top.x) < 0.00527 and absf(posed.z - paddle_top.z) < 0.00467:
					clearance = gap
					pad_normal = Vector3.ZERO
					for j in stride:
						if weights[offset + j] > 0.0:
							var bone_basis := bone_transforms[bones[offset + j]].basis
							pad_normal += (bone_basis * normals[i]) * weights[offset + j]
	return {"gap": clearance, "normal": pad_normal.normalized()}


func _has_grain(texture: Image) -> bool:
	var variation := 0.0
	for y in range(0, texture.get_height(), 9):
		for x in range(0, texture.get_width(), 9):
			var color := texture.get_pixel(x, y)
			# Empty pixels outside UV islands must not count as surface detail.
			if absf(color.r - 0.5) < 0.1 and absf(color.g - 0.5) < 0.1:
				variation = maxf(variation, maxf(absf(color.r - 0.5), absf(color.g - 0.5)))
	return variation > 0.006


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("ED-02 check failed: ", label)
