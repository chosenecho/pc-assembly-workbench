extends Node3D
## Player-facing work order. The same snapshot drives the bench screen and the desktop overlay.

const MONITOR := preload("res://assets/assembly_library/hands/post-monitor-24.scn")
const STAND := preload("res://assets/assembly_library/hands/post-monitor-stand.scn")

const INK := Color("112027")
const SURFACE := Color("192d34")
const LINE := Color("385158")
const PAPER := Color("edf1e9")
const MUTED := Color("a5bcb9")
const AMBER := Color("ffbe65")
const MINT := Color("a3e4c6")

class ChipMark extends Control:
	func _draw() -> void:
		var gold := Color("ffbe65")
		draw_rect(Rect2(5, 5, 21, 21), gold, false, 2, true)
		draw_rect(Rect2(10, 10, 11, 11), gold, false, 1.5, true)
		for i in [10, 16, 22]:
			draw_line(Vector2(i, 1), Vector2(i, 5), gold, 2)
			draw_line(Vector2(i, 26), Vector2(i, 30), gold, 2)
			draw_line(Vector2(1, i), Vector2(5, i), gold, 2)
			draw_line(Vector2(26, i), Vector2(30, i), gold, 2)

class Reticle extends Control:
	func _draw() -> void:
		var shade := Color("19201e")
		var gold := Color("ffd08a")
		for i in 4:
			var a := PI * (0.125 + i * 0.5)
			draw_arc(Vector2.ZERO, 9.0, a, a + PI * 0.25, 7, shade, 4.2, true)
			draw_arc(Vector2.ZERO, 9.0, a, a + PI * 0.25, 7, gold, 1.8, true)
		var tip := PackedVector2Array([Vector2(-4, -20), Vector2(4, -20), Vector2(0, -14)])
		draw_colored_polygon(tip, gold)

var view_tools: HBoxContainer
var actions: HBoxContainer
var count: Label
var status: Label
var prompt: Label
var locate: Button
var _step: Label
var _title: Label
var _detail: Label
var _reset_panel: Panel
var _reset_progress: ProgressBar
var _strips := HBoxContainer.new()
var _reticle := Reticle.new()
var _order: Dictionary = {}
var _vr_board: Node3D
var _monitor: Node3D
var _vr_marker: Node3D
var _vr_step: Label3D
var _vr_title: Label3D
var _vr_detail: Label3D
var _vr_feedback: Label3D
var _vr_help: Label3D
var _screen_heading: Label3D
var _screen_readout: Label3D
var _vr := false
var _assessment := false

static func box(fill: Color, edge := Color.TRANSPARENT, radius := 0, inset := Vector2.ZERO) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(0 if edge.a == 0.0 else 1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = inset.x
	style.content_margin_right = inset.x
	style.content_margin_top = inset.y
	style.content_margin_bottom = inset.y
	return style

static func label(parent: Control, text: String, pixels: int, color := PAPER) -> Label:
	var item := Label.new()
	item.text = text
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_theme_color_override(&"font_color", color)
	item.add_theme_font_size_override(&"font_size", pixels)
	parent.add_child(item)
	return item

static func style_button(button: Button) -> void:
	button.add_theme_font_size_override(&"font_size", 14)
	button.add_theme_color_override(&"font_color", PAPER)
	button.add_theme_color_override(&"font_hover_color", Color.WHITE)
	button.add_theme_color_override(&"font_pressed_color", INK)
	button.add_theme_color_override(&"font_hover_pressed_color", INK)
	button.add_theme_color_override(&"font_disabled_color", Color("728586"))
	button.add_theme_stylebox_override(&"normal", box(SURFACE, LINE, 4, Vector2(10, 4)))
	button.add_theme_stylebox_override(&"hover", box(Color("31484e"), MUTED, 4, Vector2(10, 4)))
	var selected := box(MINT, Color.TRANSPARENT, 4, Vector2(10, 4))
	button.add_theme_stylebox_override(&"pressed", selected)
	button.add_theme_stylebox_override(&"hover_pressed", selected)
	button.add_theme_stylebox_override(&"disabled", box(INK, LINE, 4, Vector2(10, 4)))
	var focus := box(Color.TRANSPARENT, AMBER, 4)
	focus.draw_center = false
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override(&"focus", focus)

func build(hud: Control, on_locate: Callable) -> void:
	name = "AssemblyGuidance"
	_reticle.name = "WorldTarget"
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_reticle)
	_reticle.hide()
	var header := Panel.new()
	header.name = "BenchHeader"
	hud.add_child(header)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_bottom = 64
	var top_style := box(INK)
	top_style.border_color = LINE
	top_style.border_width_bottom = 1
	header.add_theme_stylebox_override(&"panel", top_style)
	var brand := ChipMark.new()
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(brand)
	brand.position = Vector2(20, 16)
	label(header, "装机工作台", 23).position = Vector2(66, 5)
	label(header, "FRACTAL NORTH  /  AM5", 12, MUTED).position = Vector2(67, 37)
	view_tools = _toolbar(header, Control.PRESET_CENTER_LEFT, 242)
	actions = _toolbar(header, Control.PRESET_CENTER_RIGHT, -20)
	actions.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	var footer := Panel.new()
	footer.name = "WorkOrder"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -120
	var bottom_style := box(INK)
	bottom_style.border_color = LINE
	bottom_style.border_width_top = 1
	footer.add_theme_stylebox_override(&"panel", bottom_style)

	_step = label(footer, "装配工单", 14, AMBER)
	_step.position = Vector2(22, 13)
	_strips.position = Vector2(22, 45)
	_strips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strips.add_theme_constant_override(&"separation", 3)
	footer.add_child(_strips)
	locate = Button.new()
	locate.text = "定位目标   H"
	locate.tooltip_text = "将视角移到当前工序的操作位置"
	style_button(locate)
	footer.add_child(locate)
	locate.position = Vector2(22, 67)
	locate.pressed.connect(on_locate)

	var start := 180.0
	_divider(footer, 0.0, start - 12.0)
	_title = label(footer, "", 23)
	_title.position = Vector2(start + 10, 9)
	_detail = label(footer, "", 16, MUTED)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.anchor_right = 0.62
	_detail.offset_left = start + 10
	_detail.offset_right = -14
	_detail.offset_top = 47
	_detail.offset_bottom = 114
	_divider(footer, 0.62, 0)
	count = label(footer, "", 14, MINT)
	prompt = label(footer, "", 15)
	status = label(footer, "", 14, MUTED)
	for entry in [[count, 10, 34], [prompt, 34, 75], [status, 77, 118]]:
		var row: Label = entry[0]
		row.anchor_left = 0.62
		row.anchor_right = 1.0
		row.offset_left = 18
		row.offset_right = -16
		row.offset_top = entry[1]
		row.offset_bottom = entry[2]
		row.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.max_lines_visible = 2
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	_reset_panel = Panel.new()
	_reset_panel.name = "ResetConfirmation"
	footer.add_child(_reset_panel)
	_reset_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_reset_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reset_panel.anchor_right = 0.62
	_reset_panel.add_theme_stylebox_override(&"panel", box(INK))
	label(_reset_panel, "重新装机", 23).position = Vector2(22, 11)
	label(_reset_panel, "继续按住 F9 将清空当前工单，松开即可取消。", 16, PAPER).position = Vector2(22, 48)
	_reset_progress = ProgressBar.new()
	_reset_panel.add_child(_reset_progress)
	_reset_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reset_progress.anchor_right = 1.0
	_reset_progress.offset_left = 22
	_reset_progress.offset_right = -22
	_reset_progress.offset_top = 86
	_reset_progress.offset_bottom = 94
	_reset_progress.max_value = 1.0
	_reset_progress.step = 0.0
	_reset_progress.show_percentage = false
	_reset_progress.add_theme_stylebox_override(&"background", box(LINE, Color.TRANSPARENT, 4))
	_reset_progress.add_theme_stylebox_override(&"fill", box(AMBER, Color.TRANSPARENT, 4))
	_reset_panel.hide()

func show_reset_progress(fraction: float) -> void:
	_reset_panel.visible = fraction >= 0.0
	_reset_progress.value = maxf(0.0, fraction)

func _toolbar(parent: Control, preset: Control.LayoutPreset, x: float) -> HBoxContainer:
	var bar := HBoxContainer.new()
	parent.add_child(bar)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(preset)
	bar.offset_left = x
	bar.offset_right = x
	bar.offset_top = -16
	bar.offset_bottom = 16
	bar.add_theme_constant_override(&"separation", 5)
	return bar

func _divider(parent: Control, anchor: float, x: float) -> void:
	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = LINE
	parent.add_child(line)
	line.anchor_left = anchor
	line.anchor_right = anchor
	line.offset_left = x
	line.offset_right = x + 1
	line.offset_top = 16
	line.offset_bottom = 104

func update_order(order: Dictionary, message: String, assessment := false) -> void:
	_assessment = assessment
	locate.visible = not assessment
	_strips.visible = not assessment
	count.visible = not assessment
	status.visible = not assessment
	_order = order
	if assessment:
		_step.text = "独立考核"
		_title.text = "平台 1 · 整机交付"
		_detail.text = "F7 接线、操作外设或提交整机。"
		_reticle.hide()
		_vr_marker.hide()
		return
	if order.is_empty():
		return
	var stages: Array = order.steps
	var flags: Array = order.done
	var current: int = order.current
	var complete: bool = order.get("training_complete", order.powered and order.ready)
	locate.text = "打开手册   H" if order.get("panel_action", false) else "定位目标   H"
	_step.text = "装配完成  %d/%d" % [flags.count(true), stages.size()] if complete else "装配工单  /  %02d" % mini(current + 1, stages.size())
	_step.add_theme_color_override(&"font_color", MINT if complete else AMBER)
	while _strips.get_child_count() < flags.size():
		var strip := ColorRect.new()
		strip.custom_minimum_size = Vector2(12, 4)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_strips.add_child(strip)
	for i in _strips.get_child_count():
		_strips.get_child(i).visible = i < flags.size()
	for i in flags.size():
		var strip := _strips.get_child(i) as ColorRect
		strip.color = MINT if flags[i] else (AMBER if i == current else LINE)
	_title.text = order.title
	_detail.text = order.detail
	var review_monitor: bool = order.get("review_monitor", false) and not order.has("training_complete")
	if review_monitor:
		locate.text = "查看配置   H"
	locate.disabled = complete and not review_monitor
	if _vr:
		_vr_step.text = "%s    %d / %d" % ["已完成工序", flags.count(true), flags.size()]
		_vr_title.text = order.title
		_vr_detail.text = order.detail
		# Two physical lines are reserved for the latest contact or POST diagnostic.
		_vr_feedback.text = message if message.length() <= 54 else message.left(53) + "…"
		_vr_marker.visible = not complete and not order.get("panel_action", false)
		_vr_marker.global_position = order.target

func project_target(camera: Camera3D) -> void:
	if _assessment or _vr or _order.is_empty() or _order.get("training_complete", _order.powered and _order.ready) or _order.get("panel_action", false) or not is_instance_valid(camera):
		_reticle.hide()
		return
	var point: Vector3 = _order.target
	if camera.is_position_behind(point):
		_reticle.hide()
		return
	var screen := camera.unproject_position(point)
	var canvas := camera.get_viewport().get_visible_rect()
	_reticle.visible = screen.x >= 12 and screen.x <= canvas.size.x - 12 and screen.y >= 85 and screen.y < canvas.size.y - 129
	_reticle.position = screen

func set_headset(enabled: bool) -> void:
	_vr = enabled
	if not _vr_board:
		_build_vr_display()
	_vr_marker.visible = enabled and not _assessment and not _order.get("training_complete", _order.get("powered", false) and _order.get("ready", false)) and not _order.get("panel_action", false)
	update_monitor("无信号")
	if enabled:
		_reticle.hide()

func monitor_center() -> Vector3:
	return _monitor.to_global(Vector3(0, 0.04, 0.031))

func update_monitor(readout: String) -> void:
	if _screen_readout == null:
		return
	# The headset uses the same screen for guidance until it has a video signal.
	var show_firmware := _assessment or not _vr or readout != "无信号"
	for guidance in [_vr_step, _vr_title, _vr_detail, _vr_feedback, _vr_help]:
		guidance.visible = not show_firmware
	_screen_heading.visible = show_firmware
	_screen_readout.visible = show_firmware
	_screen_heading.text = "DisplayPort" if readout == "无信号" else "UEFI  /  硬件监测"
	_screen_readout.text = readout

func _build_vr_display() -> void:
	_vr_board = Node3D.new()
	_vr_board.name = "HeadsetWorkOrder"
	add_child(_vr_board)
	_vr_board.position = Vector3(-0.22, 0.87, -0.47)
	# The shelf meets the rear bench edge and keeps the stand out of the tool tray.
	var shelf := BoxMesh.new()
	shelf.size = Vector3(0.38, 0.022, 0.23)
	_solid(_vr_board, shelf, SURFACE).position = Vector3(0, -0.011, -0.010)
	var stand := STAND.instantiate() as Node3D
	_vr_board.add_child(stand)
	_monitor = MONITOR.instantiate() as Node3D
	_vr_board.add_child(_monitor)
	_monitor.global_position = (stand.find_child("*Stand_display_origin", true, false) as Node3D).global_position
	_monitor.rotation.x = deg_to_rad(-12)
	var screen := _monitor.find_child("*Screen_surface", true, false) as MeshInstance3D
	var background := StandardMaterial3D.new()
	background.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	background.albedo_color = INK
	screen.material_override = background
	_vr_step = _world_text(0.150, 34, AMBER)
	_vr_title = _world_text(0.124, 56, PAPER)
	_vr_detail = _world_text(0.081, 42, PAPER)
	_vr_feedback = _world_text(-0.026, 34, MUTED)
	_vr_help = _world_text(-0.096, 32, MINT)
	_vr_help.text = "侧握键抓握　·　扳机捏取 / 压入\n长按 X / A 或 Menu 打开装机手册"
	_screen_heading = _world_text(0.137, 44, MINT)
	_screen_readout = _world_text(0.095, 37, PAPER)
	_vr_marker = Node3D.new()
	_vr_marker.name = "AssemblyTarget"
	add_child(_vr_marker)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.009
	ring.outer_radius = 0.011
	ring.rings = 24
	ring.ring_segments = 6
	_solid(_vr_marker, ring, AMBER).position.y = 0.004
	var tip := CylinderMesh.new()
	tip.top_radius = 0.005
	tip.bottom_radius = 0
	tip.height = 0.010
	tip.radial_segments = 6
	_solid(_vr_marker, tip, AMBER).position.y = 0.021

func _world_text(y: float, pixels: int, color: Color) -> Label3D:
	var item := Label3D.new()
	item.position = Vector3(-0.247, y, 0.031)
	item.pixel_size = 0.000385
	item.font_size = pixels
	item.width = 1280
	item.modulate = color
	item.outline_size = 0
	item.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item.line_spacing = 0
	_monitor.add_child(item)
	return item

func _solid(parent: Node3D, mesh: Mesh, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
