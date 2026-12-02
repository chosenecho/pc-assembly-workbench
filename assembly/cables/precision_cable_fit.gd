extends RefCounted
## Classifies the held plug in socket space. The session owns the entry latch
## between frames and commits the connection when the result is SEATED.
const Profiles := preload("res://assembly/precision_profiles.gd")
const PALM_DOWN := Basis(Vector3.RIGHT, -PI * 0.5)
const ENTRY_HEIGHTS := Vector2(0.006, 0.024)
const SEAT_HEIGHTS := Vector2(-0.004, 0.001)

enum Stage { DISTANT, CORRECT_POSE, APPROACH, LIFT, INSERT, PRESS, SEATED }

var entered := false
var lateral := Vector3.ZERO
var off_center := false
var tilted := false


static func aligned(palm: Basis) -> bool:
	return Profiles.rotation_error(palm, PALM_DOWN) <= deg_to_rad(12)


static func can_unplug(id: StringName, delta: Vector3, palm: Basis, pressed: bool) -> bool:
	var unlocked := pressed or id in [&"cpu_fan", &"rear_fan"]
	return unlocked and aligned(palm) and delta.slide(Vector3.UP).length() < 0.004 and delta.y >= 0.011


func insertion_stage(delta: Vector3, palm: Basis, pressed: bool, previously_entered: bool) -> Stage:
	entered = false
	if delta.length() > 0.05:
		return Stage.DISTANT
	lateral = delta.slide(Vector3.UP)
	off_center = lateral.length() > 0.0025
	tilted = not aligned(palm)
	if off_center or tilted:
		return Stage.CORRECT_POSE
	entered = previously_entered or (delta.y >= ENTRY_HEIGHTS.x and delta.y <= ENTRY_HEIGHTS.y)
	var at_seat := delta.y >= SEAT_HEIGHTS.x and delta.y <= SEAT_HEIGHTS.y
	if entered and pressed and at_seat:
		return Stage.SEATED
	if delta.y < SEAT_HEIGHTS.x or (not entered and delta.y < ENTRY_HEIGHTS.x):
		return Stage.LIFT
	if entered:
		return Stage.PRESS if at_seat else Stage.INSERT
	return Stage.APPROACH
