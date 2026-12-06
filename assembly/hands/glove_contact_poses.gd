extends RefCounted
## Rigid contact frames and joint flexion for the skinned operator hand.
## All values describe the left glove. Reflection is applied at the wrist and the
## digit bases when sampling for the right hand. Finger order is index through thumb.
## curl = local joint angles, spread/roll = rotation of each proximal joint in the palm.
## Wrist offsets are measured in mm from the object contact, Euler angles in degrees.

const EDGE_WRAP := {
	"curl": [Vector3(18.38, 49.85, 30.95), Vector3(25.68, 54.22, 33.45), Vector3(23.38, 52.37, 32.38), Vector3(11.66, 46.27, 28.8), Vector3(-3.47, 1.44, 15.33)],
	"spread": [-1.94, 0.29, -1.95, -12.01, 25.83], "roll": [0.54, 5.2, -2.67, -5.37, 5.72],
	"wrist": Vector3(-6.75, 22.86, 106.07), "rotation": Vector3(-1.4, -2.13, -1.2),
}
# A resting fan has only 25 mm of sidewall above the table. Opening the proximal
# joints while curling the two distal joints keeps all five pads within this rim.
const SHALLOW_WRAP := {
	"curl": [Vector3(1.73, 57.71, 35.81), Vector3(0.81, 73.51, 47), Vector3(1.86, 67.58, 42.21), Vector3(1.61, 50.47, 32.98), Vector3(2.47, 1.98, 21.81)],
	"spread": [9.18, 7.61, 0.62, 1.46, 26.43], "roll": [-6.38, 3.82, 10.05, 9.78, 4.97],
	"wrist": Vector3(-11.65, 40.57, 105.89), "rotation": Vector3(-7.91, -5.86, 0.5),
}
const TRAY_CRADLE := {
	"curl": [Vector3(41.92, 35.51, 22.02), Vector3(44.9, 40.13, 24.74), Vector3(37.23, 45.16, 27.94), Vector3(24.96, 41.96, 26.08), Vector3(1.99, 0.37, 8.72)],
	"spread": [-0.07, -4.91, -7.14, 6.12, 25.17], "roll": [-0.89, -1.67, -0.4, 9.97, 3.68],
	"wrist": Vector3(0.88, 26.59, 96.08), "rotation": Vector3(-1.98, 2.25, -0.55),
}
# Four distal pads lie on the load plane. The opposing thumb passes its edge
# and lands on the adjacent wall of the 150 mm enclosure.
const PSU_CRADLE := {
	"curl": [Vector3(-4.12, -7.86, -4.64), Vector3(-5.86, -7.93, 1.29), Vector3(-5.62, -7.97, 0.64), Vector3(-3.41, -5.86, 0.52), Vector3(2.91, 2.85, 8.14)],
	"spread": [8.38, 2.48, -2.76, -10.11, 8.82], "roll": [0.82, -1.29, 2.19, -3.26, -0.31],
	"wrist": Vector3(-8.49, 21.59, 85.71), "rotation": Vector3(-8.05, 3.28, -0.28),
}
# A 24 mm diameter driver passes across the proximal fingers along local X.
const DRIVER_HANDLE := {
	"curl": [Vector3(56.23, 78.21, 44.91), Vector3(60.4, 86.06, 52.31), Vector3(59.47, 79.87, 49.12), Vector3(45.7, 67.91, 43.27), Vector3(-5.29, 14.53, 46.19)],
	"spread": [-7.89, -8.69, 2.32, 4.43, 24.44], "roll": [-0.34, 0.89, -3.6, 3.97, 6.8],
	"wrist": Vector3(-8.21, 45.50, 61.95), "rotation": Vector3(-16.27, 0.56, -0.94),
}
# Index and middle straddle the 11 mm barrel; thumb pulp rests on the rear plunger.
const PASTE_SYRINGE := {
	"curl": [Vector3(30.6, 67, 37), Vector3(29.6, 74.6, 34.1), Vector3(50, 69, 30), Vector3(53, 74, 33), Vector3(32.4, 30.2, 12.1)],
	"spread": [6.1, -0.5, 0, 0, 27.2], "roll": [3.4, 2.8, 0, 0, -6.2],
	"wrist": Vector3(-11.78, 84.33, 63.8), "rotation": Vector3(-16.71, 1.41, -9.49),
}
# PCB and DIMM widths span 1.6–9 mm. Index and thumb oppose across local Y with
# the remaining digits tucked back from the cut edge (+Z points toward the wrist).
const PCB := {
	"curl": [Vector3(39, 71.07, 44.04), Vector3(52.88, 72.84, 45.02), Vector3(60.15, 76.12, 47.16), Vector3(61.01, 79.5, 49.06), Vector3(18.49, 18.83, 11.34)],
	"spread": [-3.76, -2.69, 1.42, 0, 15.24], "roll": [7.44, -7.29, -3.38, 0, 0.82],
	"wrist": Vector3(39.64, 11.88, 91.83), "rotation": Vector3(21.71, -4.3, -86.72),
}
const DIMM := {
	"curl": [Vector3(38.65, 71.11, 44.19), Vector3(54.01, 73.27, 45.22), Vector3(57.36, 75.26, 46.69), Vector3(60.6, 78.1, 48.18), Vector3(13.47, 17.64, 7.3)],
	"spread": [13.74, -1.68, -0.93, 0, 2.02], "roll": [8.41, 1.99, -7.61, 0, -8.66],
	"wrist": Vector3(44.52, -0.45, 92.54), "rotation": Vector3(29.82, -2.31, -89.48),
}
# Pick up flat chips by their opposite sidewalls along X; the wrist stays above
# the work surface so neither fingertip needs to reach under the package.
const SSD := {
	"curl": [Vector3(20.54, 63.88, 40.33), Vector3(58.54, 77.44, 47.74), Vector3(62.93, 76.98, 48.27), Vector3(62.22, 79.42, 49.73), Vector3(13.24, 12.28, 14.8)],
	"spread": [-5.35, 0, 0, 0, 3.8], "roll": [9.41, -3.98, 0, 0, -3.84],
	"wrist": Vector3(36.46, 71.68, 77.19), "rotation": Vector3(-8.8, 50.04, -14.39),
}
const CPU := {
	"curl": [Vector3(17.44, 61.65, 40.85), Vector3(56.54, 75.9, 47.09), Vector3(64.43, 76.25, 47.88), Vector3(62.48, 79.15, 49.53), Vector3(8.02, 13.28, 29.09)],
	"spread": [-5.33, -5.28, 0, 0, -7.91], "roll": [6.15, -3.07, 0, 0, -4.22],
	"wrist": Vector3(30.97, 72.47, 78.21), "rotation": Vector3(-9.33, 49.31, -14.92),
}

# Plug axes are the physical housing axes. The thumb presses +Z on the three
# power plugs; the PWM pinch opposes the two X sidewalls. Index, middle and ring
# share the ATX rear face. Narrow power plugs admit only the first two pads.
const PLUG_ATX := {
	"curl": [Vector3(19.45, 54.99, 34.85), Vector3(41.11, 77.44, 49.69), Vector3(63.5, 69.38, 36.11), Vector3(56.32, 77.94, 50.01), Vector3(-6.29, 46.87, -6.93)],
	"spread": [8.32, 29.59, 33.99, 27.95, 37.95], "roll": [10.64, 13.69, 14.86, 10.23, 7.56],
	"wrist": Vector3(-74.85, 34.23, 57.8), "rotation": Vector3(8.75, -63.73, -57.91),
}
const PLUG_EPS := {
	"curl": [Vector3(26.59, 52.54, 33.07), Vector3(51.21, 58.98, 36.02), Vector3(43.51, 70.47, 46.18), Vector3(51.75, 71.92, 46.44), Vector3(9.17, -0.9, -1.94)],
	"spread": [10.45, 12.74, 1.56, 6.79, 32.77], "roll": [6.69, 13.55, -6.65, 0.47, -11.55],
	"wrist": Vector3(-63.63, 39.31, 80.13), "rotation": Vector3(5.41, -59.54, -74.4),
}
const PLUG_GPU := {
	"curl": [Vector3(21.74, 49.59, 30.46), Vector3(47.55, 54.92, 33.32), Vector3(50.08, 70.48, 46.57), Vector3(57.32, 73.09, 46.85), Vector3(15.18, 3.15, -0.49)],
	"spread": [6.53, 15.14, 8.74, 2.8, 32.57], "roll": [-3.95, 8.63, 1.25, -0.01, -18.59],
	"wrist": Vector3(-52.4, 49.6, 86.28), "rotation": Vector3(-6.3, -56.03, -75.84),
}
const PLUG_PWM := {
	"curl": [Vector3(19.98, 66.22, 41.19), Vector3(26, 40, 18), Vector3(42, 56, 28), Vector3(55, 66, 36), Vector3(11.31, 8.98, -7.45)],
	"spread": [4.55, 12.01, 13.2, -2.36, 45.37], "roll": [-9.4, 1.5, -12.52, -4.52, 10.49],
	"wrist": Vector3(13.25, 60.95, 90.94), "rotation": Vector3(-16.34, -12.11, -82.87),
}

# ED-02 wrist and local control rotations from the fitted right glove in pose_hand.py.
# Blender +Y maps to Godot -Z. Mirroring in the tool's local X plane fits the left glove.
const ELECTRIC_WRIST_POSITION := Vector3(-0.05051189, -0.03015065, 0.06474029)
const ELECTRIC_WRIST_ROTATION := Quaternion(0.48507196, -0.41957602, -0.04531939, 0.76590294)
const ELECTRIC_WRIST_SCALE := 0.85429627
const ELECTRIC_GRIP := [
	Quaternion(-0.3923371, 0.1738962, -0.0142344, 0.9031220),
	Quaternion(-0.4119081, 0, 0, 0.9112254),
	Quaternion(-0.0706566, 0, 0, 0.9975007),
	Quaternion(-0.4669878, -0.0000556, 0.0614836, 0.8821237),
	Quaternion(-0.4714662, 0, 0, 0.8818842),
	Quaternion(-0.2855926, 0, 0, 0.9583511),
	Quaternion(-0.4645689, -0.0050916, 0.0020229, 0.8855200),
	Quaternion(-0.6102593, 0, 0, 0.7922018),
	Quaternion(-0.3575840, 0, 0, 0.9338811),
	Quaternion(-0.5161305, -0.0772573, -0.1793017, 0.8339614),
	Quaternion(-0.6355812, 0, 0, 0.7720340),
	Quaternion(-0.3925419, 0, 0, 0.9197341),
	Quaternion(-0.2990461, 0.2891992, 0.1462477, 0.8975226),
	Quaternion(-0.1520701, -0.0861343, -0.0133044, 0.9845195),
	Quaternion(-0.1359501, -0.0863403, -0.0118941, 0.9868747),
]
const ELECTRIC_PADDLE := [
	Quaternion(-0.4068426, 0.1632260, 0.0159803, 0.8986552),
	Quaternion(-0.4150513, 0, 0, 0.9097980),
	Quaternion(-0.0692795, 0, 0, 0.9975973),
]
const ELECTRIC_ROCKER := [
	Quaternion(-0.2621335, 0.2270888, 0.1460148, 0.9264969),
	Quaternion(-0.1168577, -0.2092708, -0.2608797, 0.9351427),
	Quaternion(-0.0494230, 0.0128677, -0.0238388, 0.9984105),
]


static func electric_driver_wrist(left: bool) -> Transform3D:
	var wrist := ELECTRIC_WRIST_POSITION
	if left:
		wrist.x = -wrist.x
	var rotation := _mirror_electric_rotation(ELECTRIC_WRIST_ROTATION.normalized(), left)
	return Transform3D(Basis(rotation).scaled(Vector3.ONE * ELECTRIC_WRIST_SCALE), wrist)


static func electric_driver_joint(joint: int, left: bool, press: float, thumb_reach: float) -> Quaternion:
	var rotation: Quaternion = ELECTRIC_GRIP[joint].normalized()
	if joint < ELECTRIC_PADDLE.size():
		rotation = rotation.slerp(ELECTRIC_PADDLE[joint].normalized(), press)
	elif joint >= 12 and thumb_reach > 0.0:
		rotation = rotation.slerp(ELECTRIC_ROCKER[joint - 12].normalized(), thumb_reach)
	return _mirror_electric_rotation(rotation, left)


static func _mirror_electric_rotation(rotation: Quaternion, left: bool) -> Quaternion:
	return Quaternion(rotation.x, -rotation.y, -rotation.z, rotation.w) if left else rotation


static func sample(style: StringName, thickness: float, driver_wrap := 1.0) -> Dictionary:
	match style:
		&"plug_atx": return PLUG_ATX
		&"plug_eps": return PLUG_EPS
		&"plug_gpu": return PLUG_GPU
		&"plug_pwm": return PLUG_PWM
		&"psu_cradle": return PSU_CRADLE
		&"edge_wrap": return EDGE_WRAP
		&"shallow_wrap": return SHALLOW_WRAP
		&"tray_cradle": return TRAY_CRADLE
		&"driver_handle":
			if driver_wrap >= 1.0:
				return DRIVER_HANDLE
			return _driver_regrip(driver_wrap)
		&"cpu_pinch":
			var fit := sample(&"precision_pinch", thickness)
			# Keep the relaxed middle finger clear of the mat behind the pinch.
			fit.curl[1] = Vector3(42, 74, 40)
			fit.curl[2] = Vector3(50, 65, 35)
			fit.curl[3] = Vector3(59, 72, 43)
			return fit
		&"paste_syringe": return PASTE_SYRINGE
		&"board_pinch": return _between(PCB, DIMM, clampf(inverse_lerp(0.0016, 0.009, thickness), 0, 1))
		&"precision_pinch": return _between(SSD, CPU, clampf(inverse_lerp(0.022, 0.040, thickness), 0, 1))
	return {}

## The pinch opens during the wrist turn, then the palm settles and the
## middle, ring and little fingers close in order. The index guides at the collar.
static func _driver_regrip(progress: float) -> Dictionary:
	var pinch := sample(&"precision_pinch", 0.024)
	# Unload the proximal thumb shell while the distal pad cups the collar.
	pinch.spread[4] -= 2.0
	pinch.curl[4] += Vector3(0, 0, -3)
	var turn := smoothstep(0.06, 0.68, progress)
	var fit := _between(pinch, DRIVER_HANDLE, turn)
	var turn_clearance := smoothstep(0.0, 0.25, progress) * (1.0 - smoothstep(0.45, 0.70, progress))
	var reach_around := smoothstep(0.42, 0.55, progress) * (1.0 - smoothstep(0.55, 0.68, progress))
	fit.wrist.y += 31.0 * turn_clearance - 9.0 * reach_around
	fit.wrist.z -= 25.0 * turn_clearance + 10.0 * reach_around
	var closed := [smoothstep(0.64, 0.82, progress), smoothstep(0.74, 0.91, progress),
		smoothstep(0.84, 0.97, progress), smoothstep(0.89, 1.0, progress), smoothstep(0.80, 0.99, progress)]
	for digit in closed.size():
		var opening := Vector3(0, 0, -24) if digit == 4 else Vector3(0, -24, 0)
		fit.curl[digit] += opening * turn * (1.0 - closed[digit])
	return fit


## Set the pinch aperture at a supported CPU without moving the wrist.
static func release_cpu(closed: Dictionary, progress: float) -> Dictionary:
	return _between(closed, open_pinch(closed), clampf(progress, 0.0, 1.0))


## Release the flat edge, swing the thumb around it, then close on the thin end.
static func dimm_regrip(flat_width: float, edge_width: float, progress: float) -> Dictionary:
	var flat := sample(&"precision_pinch", flat_width)
	var thin := sample(&"board_pinch", edge_width)
	var fit := _between(flat, thin, progress)
	var open := smoothstep(0.0, 0.35, progress) * (1.0 - smoothstep(0.6, 1.0, progress))
	return _between(fit, open_pinch(fit), open)


## Open the opposing pads outward while the wrist stays at the contact frame.
## Keep the free fingers cupped so opening at the table clears the mat.
static func open_pinch(closed: Dictionary) -> Dictionary:
	var open := closed.duplicate(true)
	open.curl[0] += Vector3(-14, 4, 0)
	open.spread[0] += 12.0
	open.curl[1] += Vector3(-9, 3, 0)
	open.curl[2] += Vector3(-10, 0, 0)
	open.curl[3] += Vector3(-11, 0, 0)
	open.curl[4] += Vector3(-7, 0, 0)
	open.spread[4] -= 10.0
	open.roll[4] += 7.0
	return open


static func _between(a: Dictionary, b: Dictionary, weight: float) -> Dictionary:
	var pose := {"curl": [], "spread": [], "roll": [], "wrist": (a.wrist as Vector3).lerp(b.wrist, weight), "rotation": (a.rotation as Vector3).lerp(b.rotation, weight)}
	for i in a.curl.size():
		pose.curl.append((a.curl[i] as Vector3).lerp(b.curl[i], weight))
		pose.spread.append(lerpf(a.spread[i], b.spread[i], weight))
		pose.roll.append(lerpf(a.roll[i], b.roll[i], weight))
	return pose
