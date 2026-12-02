extends RefCounted
## Rigid contact frames and joint flexion calibrated against the skinned service glove.
## All values describe the left glove. Reflection is applied at the wrist and the
## digit bases when sampling for the right hand. Finger order is index through thumb.
## curl = local joint angles, spread/roll = rotation of each proximal joint in the palm.
## Wrist offsets are measured in mm from the object contact, Euler angles in degrees.

const EDGE_WRAP := {
	"curl": [Vector3(17.9, 49.84, 30.85), Vector3(24.18, 53.66, 33.62), Vector3(22.43, 51.75, 32.4), Vector3(10.03, 46.29, 29.03), Vector3(-3.88, 1.71, 16.02)],
	"spread": [-2.13, 1.23, -2.41, -11.7, 25.1], "roll": [0.84, 5.78, -2.62, -4.26, 6.24],
	"wrist": Vector3(-6.79, 21.24, 105.74), "rotation": Vector3(-0.76, -1.6, -0.59),
}
# A resting fan has only 25 mm of sidewall above the table. Opening the proximal
# joints while curling the two distal joints keeps all five pads within this rim.
const SHALLOW_WRAP := {
	"curl": [Vector3(1.17, 53.18, 33.49), Vector3(-9.02, 75.79, 47.64), Vector3(-2.57, 65.86, 40.58), Vector3(-0.74, 43.85, 31.78), Vector3(0.26, 1.21, 22.3)],
	"spread": [10, 8.1, 2.15, -0.75, 28.08], "roll": [-7.07, 3.62, 9.53, 7.62, 6.34],
	"wrist": Vector3(-7.68, 36.14, 109.7), "rotation": Vector3(-6.83, -4.33, -0.11),
}
const TRAY_CRADLE := {
	"curl": [Vector3(42.69, 34.1, 21.86), Vector3(44.83, 38.35, 24.45), Vector3(35.18, 47.08, 29.11), Vector3(22.63, 43.86, 27.5), Vector3(2.58, 0.91, 5.04)],
	"spread": [0.34, -3.7, -7, 5.61, 24.49], "roll": [-1.34, -2.17, -0.98, 9.61, 3.37],
	"wrist": Vector3(0.06, 25.45, 95.21), "rotation": Vector3(-1.49, 2.35, 0.97),
}
# A 24 mm diameter driver passes across the proximal fingers along local X.
const DRIVER_HANDLE := {
	"curl": [Vector3(55.32, 77.59, 47.88), Vector3(64.58, 83.93, 53.39), Vector3(59.66, 79.91, 49.8), Vector3(43.77, 65.41, 42.62), Vector3(-6.14, 14.02, 38.71)],
	"spread": [-8.67, -9.06, 1.94, 3.49, 24.99], "roll": [0.09, 0.88, -3.6, 3.56, 5.86],
	"wrist": Vector3(-6.25, 45.69, 62.51), "rotation": Vector3(-17.31, 1.62, -2.24),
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
	"curl": [Vector3(39, 71.07, 44.04), Vector3(52.88, 72.84, 45.02), Vector3(60.15, 76.12, 47.16), Vector3(61.01, 79.5, 49.06), Vector3(18.49, 18.83, 7.34)],
	"spread": [-3.76, -2.69, 1.42, 0, 13.24], "roll": [7.44, -7.29, -3.38, 0, -2.18],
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
	"curl": [Vector3(19.33, 62.77, 38.64), Vector3(58.54, 77.44, 47.74), Vector3(62.93, 76.98, 48.27), Vector3(62.22, 79.42, 49.73), Vector3(12.75, 11.74, 14.51)],
	"spread": [13.86, 0, 0, 0, 16.3], "roll": [-1.25, -3.98, 0, 0, -9.98],
	"wrist": Vector3(38.58, 70.69, 74.2), "rotation": Vector3(-10.27, 44.75, -10.16),
}
const CPU := {
	"curl": [Vector3(17.98, 61.16, 37.77), Vector3(56.54, 75.9, 47.09), Vector3(64.43, 76.25, 47.88), Vector3(62.48, 79.15, 49.53), Vector3(8.41, 14.54, 31.46)],
	"spread": [14.71, -5.28, 0, 0, -0.27], "roll": [2.6, -3.07, 0, 0, -8.16],
	"wrist": Vector3(32.92, 71.79, 75.94), "rotation": Vector3(-10.27, 46.42, -11.31),
}

# Plug axes are the physical housing axes. The thumb presses +Z on the three
# power plugs; the PWM pinch opposes the two X sidewalls. Index, middle and ring
# share the ATX rear face. Narrow power plugs admit only the first two pads.
const PLUG_ATX := {
	"curl": [Vector3(19.13, 54.26, 34.31), Vector3(40.1, 78.31, 49.39), Vector3(63.5, 69.68, 36.27), Vector3(56.32, 77.94, 50.01), Vector3(-7.17, 46.84, -7.07)],
	"spread": [7.95, 30.29, 33.98, 27.95, 39.44], "roll": [10.6, 12.52, 14.75, 10.23, 8.54],
	"wrist": Vector3(-74.35, 33.72, 57.72), "rotation": Vector3(8.6, -63.29, -57.83),
}
const PLUG_EPS := {
	"curl": [Vector3(26.01, 52.06, 32.35), Vector3(51.28, 58.47, 35.99), Vector3(43.51, 70.47, 46.18), Vector3(51.75, 71.92, 46.44), Vector3(8.77, -1.08, -2.02)],
	"spread": [11.27, 13.23, 1.56, 6.79, 33.13], "roll": [7.95, 13.61, -6.65, 0.47, -12.08],
	"wrist": Vector3(-63.91, 39.44, 80.17), "rotation": Vector3(6.07, -59.12, -74.11),
}
const PLUG_GPU := {
	"curl": [Vector3(20.74, 49.57, 30.89), Vector3(47.26, 54.1, 33.57), Vector3(50.08, 70.48, 46.57), Vector3(57.32, 73.09, 46.85), Vector3(14.94, 3.12, -0.45)],
	"spread": [6.5, 15.72, 8.74, 2.8, 32.52], "roll": [-3.75, 7.91, 1.25, -0.01, -18.43],
	"wrist": Vector3(-51.78, 49.48, 85.69), "rotation": Vector3(-6.03, -55.36, -75.44),
}
const PLUG_PWM := {
	"curl": [Vector3(18.89, 65.33, 41.95), Vector3(26, 40, 18), Vector3(42, 56, 28), Vector3(55, 66, 36), Vector3(12.2, 10.2, -6.47)],
	"spread": [5.09, 12.01, 13.2, -2.36, 42.74], "roll": [-8.64, 1.5, -12.52, -4.52, 10.61],
	"wrist": Vector3(13.29, 62.01, 92.16), "rotation": Vector3(-14.73, -11.91, -81.69),
}

static func sample(style: StringName, thickness: float) -> Dictionary:
	match style:
		&"plug_atx": return PLUG_ATX
		&"plug_eps": return PLUG_EPS
		&"plug_gpu": return PLUG_GPU
		&"plug_pwm": return PLUG_PWM
		&"edge_wrap": return EDGE_WRAP
		&"shallow_wrap": return SHALLOW_WRAP
		&"tray_cradle": return TRAY_CRADLE
		&"driver_handle": return DRIVER_HANDLE
		&"paste_syringe": return PASTE_SYRINGE
		&"board_pinch": return _between(PCB, DIMM, clampf(inverse_lerp(0.0016, 0.009, thickness), 0, 1))
		&"precision_pinch": return _between(SSD, CPU, clampf(inverse_lerp(0.022, 0.040, thickness), 0, 1))
	return {}

static func _between(a: Dictionary, b: Dictionary, weight: float) -> Dictionary:
	var pose := {"curl": [], "spread": [], "roll": [], "wrist": (a.wrist as Vector3).lerp(b.wrist, weight), "rotation": (a.rotation as Vector3).lerp(b.rotation, weight)}
	for i in a.curl.size():
		pose.curl.append((a.curl[i] as Vector3).lerp(b.curl[i], weight))
		pose.spread.append(lerpf(a.spread[i], b.spread[i], weight))
		pose.roll.append(lerpf(a.roll[i], b.roll[i], weight))
	return pose
