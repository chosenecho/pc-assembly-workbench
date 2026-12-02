extends Node3D
## Directions use the laid-down chassis as their reference: +X front panel,
## +Y open side, +Z case feet. Both eyes see the same world-space arrow.

const MOVE_COLOR := Color("ffd08a")
const TURN_COLOR := Color("9fdbff")
const READY_COLOR := Color("a3e4c6")
const ARC_RADIUS := 0.015
const ARC_SWEEP := PI * 0.58

const CableFit := preload("res://assembly/cables/precision_cable_fit.gd")

var caption := Label3D.new()
var arrow := Node3D.new()
var arc := Node3D.new()
var _arrow_material := StandardMaterial3D.new()


func _ready() -> void:
	name = "CableAlignmentGuide"
	add_child(arrow)
	add_child(arc)
	add_child(caption)
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	caption.no_depth_test = true
	caption.render_priority = 8
	caption.font_size = 40
	caption.outline_size = 10
	caption.outline_modulate = Color("14212a")
	caption.modulate = Color("fff9ed")
	_setup_material(_arrow_material, MOVE_COLOR)
	# The arrow is 20 mm long, with local +Y pointing at its tip.
	_segment(arrow, Vector3.DOWN * 0.020, Vector3.DOWN * 0.005, 0.0011, 0.0011, _arrow_material)
	_segment(arrow, Vector3.DOWN * 0.006, Vector3.ZERO, 0.0030, 0.0, _arrow_material)
	var turn_material := StandardMaterial3D.new()
	_setup_material(turn_material, TURN_COLOR)
	# This arc rotates from +X toward +Y around local +Z.
	var previous := Vector3.RIGHT * ARC_RADIUS
	for index in range(1, 10):
		var angle := ARC_SWEEP * float(index) / 9.0
		var point := Vector3(cos(angle), sin(angle), 0) * ARC_RADIUS
		_segment(arc, previous, point, 0.0010, 0.0010, turn_material)
		previous = point
	var tangent := Vector3(-sin(ARC_SWEEP), cos(ARC_SWEEP), 0)
	_segment(arc, previous - tangent * 0.0007, previous + tangent * 0.0048, 0.0030, 0.0, turn_material)
	hide()


func _setup_material(material: StandardMaterial3D, color: Color) -> void:
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.render_priority = 6


func _segment(parent: Node3D, start: Vector3, end: Vector3, base: float, tip: float, material: StandardMaterial3D) -> void:
	var tube := CylinderMesh.new()
	tube.radial_segments = 8
	tube.rings = 0
	tube.bottom_radius = base
	tube.top_radius = tip
	tube.height = start.distance_to(end)
	var segment := MeshInstance3D.new()
	segment.mesh = tube
	segment.material_override = material
	segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(segment)
	segment.transform = Transform3D(Basis(Quaternion(Vector3.UP, start.direction_to(end))), (start + end) * 0.5)


func correct_pose(socket: Vector3, plug: Transform3D, lateral: Vector3, off_center: bool, tilted: bool, show_cues: bool) -> String:
	var lines := PackedStringArray()
	arrow.visible = off_center
	arc.visible = tilted
	var lift := Vector3.UP * (maxf(0.0, plug.origin.y - socket.y) + 0.012)
	if off_center:
		var toward := -lateral.normalized()
		_show_arrow(socket + lift, toward, MOVE_COLOR, clampf(lateral.length(), 0.016, 0.044))
		lines.append("向%s平移 %.1f mm" % [_chassis_side(toward), lateral.length() * 1000.0])
	if tilted:
		# The visible plug is seated at identity. Its inverse is the complete
		# shortest correction in world space, including mixed pitch, roll and yaw.
		var turn := plug.basis.inverse().get_rotation_quaternion().normalized()
		if turn.w < 0.0:
			turn = -turn
		var axis := turn.get_axis().normalized()
		var radial := Vector3.UP.slide(axis)
		if radial.length_squared() < 0.05:
			radial = Vector3.RIGHT.slide(axis)
		radial = radial.normalized()
		arc.global_transform = Transform3D(Basis(radial, axis.cross(radial), axis), plug.origin + Vector3.UP * 0.022)
		lines.append("%s %.0f°" % [_turn_instruction(axis), rad_to_deg(turn.get_angle())])
	return _place_caption(socket + lift, lines, show_cues)


func axial(socket: Vector3, height: float, action: CableFit.Stage, show_cues: bool, headset: bool, installing: bool) -> String:
	arc.hide()
	var direction := Vector3.DOWN
	var instruction := "沿轴靠近插座入口"
	match action:
		CableFit.Stage.LIFT:
			direction = Vector3.UP
			instruction = "沿轴抬起，回到插座上方"
		CableFit.Stage.INSERT:
			instruction = "沿轴压入 · 压紧扳机" if headset else ("正在沿轴压入" if installing else "沿轴压入 · 左键安装")
		CableFit.Stage.PRESS:
			instruction = "保持对正，压紧扳机" if headset else "正在压紧插头"
	var camera := get_viewport().get_camera_3d()
	var side := camera.global_basis.x if camera else Vector3.RIGHT
	var tip := socket + side * 0.016 + Vector3.UP * 0.002
	if direction == Vector3.UP:
		tip += Vector3.UP * 0.020
	_show_arrow(tip, direction, READY_COLOR, 0.020)
	return _place_caption(socket + Vector3.UP * maxf(0.016, height), PackedStringArray([instruction]), show_cues)


func _show_arrow(tip: Vector3, direction: Vector3, color: Color, length: float) -> void:
	arrow.show()
	_arrow_material.albedo_color = color
	var orientation := Basis(Quaternion(Vector3.UP, direction))
	arrow.global_transform = Transform3D(orientation.scaled_local(Vector3(1, length / 0.020, 1)), tip)


func _place_caption(anchor: Vector3, lines: PackedStringArray, show_cues: bool) -> String:
	var camera := get_viewport().get_camera_3d()
	var above := camera.global_basis.y if camera else Vector3.UP
	var distance := camera.global_position.distance_to(anchor) if camera else 0.5
	# Keep the lettering legible from a desktop overview while allowing it to
	# shrink physically as the player moves their head closer to the socket.
	caption.pixel_size = clampf(distance * 0.00040, 0.00011, 0.00070)
	caption.global_position = anchor + above * (0.022 + caption.pixel_size * caption.font_size * lines.size())
	var text := "\n".join(lines)
	if caption.text != text:
		caption.text = text
	visible = show_cues
	return " · ".join(lines)


func _chassis_side(direction: Vector3) -> String:
	var x_side := "机箱前板" if direction.x > 0 else "机箱后板"
	var z_side := "机箱底脚" if direction.z > 0 else "机箱顶板"
	if absf(direction.x) < 0.38:
		return z_side
	if absf(direction.z) < 0.38:
		return x_side
	return x_side + "与" + z_side + "之间"


func _turn_instruction(axis: Vector3) -> String:
	# Name a fixed viewing side for the clockwise sense. The arc shows the
	# exact oblique plane even when the wrist is wrong on several axes.
	var component := axis.abs().max_axis_index()
	var side: String = ["前板", "开口", "底脚"][component]
	var sense := "逆时针" if axis[component] > 0 else "顺时针"
	return "从机箱%s看，%s转" % [side, sense]
