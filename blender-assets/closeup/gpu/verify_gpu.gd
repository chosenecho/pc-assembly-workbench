extends "res://tests/integration/workbench_regression.gd"

## Reuse the workbench's complete click-through assembly and POST sequence.
func verify(condition: bool, message: String) -> void:
	super.verify(condition, message)
	var on_check := message == "Fully assembled PC passes simulated POST"
	if not on_check and message != "Power switch shuts down":
		return
	var rotors: Array = game.gpu_rotors
	super.verify(rotors.size() == 3, "Three installed GPU fan pivots discovered")
	var previous: Array[Transform3D] = []
	for rotor: MeshInstance3D in rotors:
		previous.append(rotor.transform)
		super.verify(rotor.mesh.get_surface_count() >= 2, "Baked impeller material surfaces")
	var shroud: Node3D = game.slot_nodes[&"gpu"].model.find_child("IntakeShroud", true, false)
	var fixed_shroud := shroud.transform
	game._physics_process(0.1)
	var angles := PackedFloat32Array()
	for i in rotors.size():
		var after: Transform3D = rotors[i].transform
		var angle := previous[i].basis.get_rotation_quaternion().angle_to(after.basis.get_rotation_quaternion())
		angles.append(angle)
		super.verify(is_equal_approx(angle, 1.3 if on_check else 0.0), "GPU rotor angle follows POST power")
		super.verify(after.origin.is_equal_approx(previous[i].origin), "GPU rotor pivot remains fixed")
	super.verify(fixed_shroud.is_equal_approx(shroud.transform), "GPU housing is stationary")
	print("GPU in workbench: powered=", game.powered, " angular displacement(rad/0.1s)=", angles)
