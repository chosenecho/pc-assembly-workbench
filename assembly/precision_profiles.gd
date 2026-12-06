extends RefCounted
## Positions are in meters in the existing workbench model. Tolerances and travels are
## interaction calibration values. They do not represent manufacturer force or torque data.

static func part(id: StringName, size: Vector3) -> Dictionary:
	var h := size * 0.5
	var pads: Array[Vector3] = []
	var policy := {"axis": Vector3.UP, "travel": 0.007, "clearance": 0.0025, "degrees": 4.0, "dual": false, "press": true, "radius": 0.016}
	match id:
		&"cpu":
			pads = [Vector3(-h.x, 0, 0), Vector3(h.x, 0, 0)]
			policy.merge({"travel": 0.003, "clearance": 0.0015, "degrees": 3.0, "press": false, "radius": 0.008}, true)
		&"ram_a", &"ram_b":
			pads = [Vector3(0, 0.004, -h.z + 0.007), Vector3(0, 0.004, h.z - 0.007)]
			policy.merge({"travel": 0.007, "clearance": 0.0014, "degrees": 3.0, "dual": true, "radius": 0.013}, true)
		&"ssd":
			pads = [Vector3(h.x - 0.010, 0, -h.z), Vector3(h.x - 0.010, 0, h.z)]
			policy.merge({"axis": Vector3.RIGHT, "travel": 0.004, "clearance": 0.0016, "degrees": 5.0, "radius": 0.009}, true)
		&"board":
			pads = [Vector3(-h.x + 0.005, 0, 0.060), Vector3(h.x - 0.005, 0, 0.070), Vector3(0, 0, h.z - 0.007)]
			policy.merge({"travel": 0.0025, "clearance": 0.0025, "degrees": 2.5, "dual": true, "press": false, "radius": 0.023}, true)
		&"gpu":
			# Hook the ends of the shroud, clear of the PCIe fingers and power inlet.
			pads = [Vector3(-0.120, -h.y + 0.017, h.z - 0.010), Vector3(0.120, -h.y + 0.017, h.z - 0.010), Vector3(0, h.y, h.z - 0.010)]
			policy.merge({"travel": 0.009, "clearance": 0.0020, "degrees": 3.0, "dual": true, "radius": 0.024}, true)
		&"cooler":
			# Both fin stacks begin 29 mm above the base; support their outer lower lips.
			pads = [Vector3(0, -h.y + 0.029, -h.z), Vector3(0, -h.y + 0.029, h.z)]
			policy.merge({"travel": 0.009, "clearance": 0.0020, "degrees": 3.0, "dual": true, "press": false, "radius": 0.023}, true)
		&"psu":
			# 0/1 are the steel carrier ears. 2/3 are the lower enclosure corners.
			var rear := -h.x - 0.002
			var lower := -h.y + 0.028
			pads = [Vector3(rear, 0.019, -h.z + 0.021), Vector3(rear, 0.019, h.z - 0.021),
				Vector3(h.x, lower, -h.z + 0.021), Vector3(rear, lower, -h.z + 0.021)]
			policy.merge({"axis": Vector3.LEFT, "travel": 0.018, "clearance": 0.004, "degrees": 4.5, "dual": true, "press": false, "radius": 0.027}, true)
		&"fan":
			pads = [Vector3(h.x, 0, -h.z), Vector3(h.x, 0, h.z)]
			# Slide below the open-side rail and beside the cooler to reach the rear holes.
			policy.merge({"axis": Vector3.BACK, "travel": 0.005, "clearance": 0.003, "press": false, "radius": 0.015}, true)
		&"standoff":
			pads = [Vector3.ZERO]
			policy.merge({"travel": 0.003, "clearance": 0.0014, "degrees": 6.0, "radius": 0.008, "press": false}, true)
	policy["pads"] = pads
	return policy


## The frame is centered on the contacting pads. +Y points out of the palm,
## +Z runs from the fingers toward the wrist. Each direction is in part space.
static func grip_frame(id: StringName, pad: int) -> Basis:
	var side := -1.0 if pad % 2 == 0 else 1.0
	var dorsal := Vector3.UP
	var wrist := Vector3.BACK
	match id:
		&"psu":
			if pad >= 2:
				dorsal = Vector3.LEFT * side
				wrist = Vector3.FORWARD
			else:
				dorsal = Vector3.LEFT
				wrist = (Vector3.UP * side + Vector3.BACK * 0.14 * side).normalized()
		&"cooler":
			dorsal = Vector3.BACK * side
			wrist = Vector3.UP
		&"gpu":
			dorsal = Vector3.BACK
			wrist = Vector3.DOWN if pad == 2 else Vector3.UP
		&"board":
			wrist = Vector3.BACK if pad == 2 else Vector3.RIGHT * side
		&"ram_a", &"ram_b":
			dorsal = Vector3.RIGHT
			wrist = Vector3.BACK * side
		&"fan":
			dorsal = Vector3.RIGHT
			wrist = Vector3.FORWARD * side
		&"ssd":
			wrist = Vector3.RIGHT
		&"cpu":
			wrist = Vector3.BACK
	var frame := Basis(dorsal.cross(wrist), dorsal, wrist)
	if id == &"board":
		# The wrists and unused fingers rise away from the PCB while the two
		# active finger pads oppose across its cut edge.
		return frame * Basis(Vector3.RIGHT, deg_to_rad(-28))
	return frame


static func closest_pad(pose: Transform3D, pads: Array, point: Vector3, radius: float, exclude := -1) -> int:
	var distance := radius
	var choice := -1
	for index in pads.size():
		if index == exclude:
			continue
		var error: float = point.distance_to(pose * pads[index])
		if error < distance:
			distance = error
			choice = index
	return choice


static func rotation_error(a: Basis, b: Basis) -> float:
	return a.get_rotation_quaternion().angle_to(b.get_rotation_quaternion())


static func screw_turn(previous_tip: Vector3, next_tip: Vector3, axis: Vector3) -> float:
	var old_radial := previous_tip.slide(axis)
	var new_radial := next_tip.slide(axis)
	if old_radial.length_squared() < 0.001 or new_radial.length_squared() < 0.001:
		return 0.0
	return atan2(axis.dot(old_radial.cross(new_radial)), old_radial.dot(new_radial))
