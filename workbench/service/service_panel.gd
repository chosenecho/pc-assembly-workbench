extends CanvasLayer
## Desktop service window. Ticket state and all placement decisions belong to the desk.

signal closed

const HUD := preload("res://workbench/bench_display.gd")
const ScaleDiagram := preload("res://workbench/service/clearance_scale.gd")
const CONTACTS := {
	&"power_sw": "POWER SW 线头",
	&"jfp1_led": "PLED · 2 / 4",
	&"jfp1_power": "PWR SW · 6 / 8",
	&"jfp1_reset": "RESET · 5 / 7",
}

class RepairMachine extends Control:
	var powered := false

	func set_power(value: bool) -> void:
		powered = value
		accessibility_name = "风扇运转，电源灯亮，显示器进入 UEFI" if powered else "风扇停转，电源灯灭，显示器无信号"
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var accent := HUD.MINT if powered else HUD.MUTED
		draw_rect(Rect2(Vector2.ZERO, size), HUD.SURFACE)
		var half := size.x * 0.52
		var case_x := maxf(11, (half - 150) / 2)
		var tower := Rect2(case_x, 12, 54, 88)
		draw_rect(tower, HUD.INK)
		draw_rect(tower, HUD.LINE, false, 2)
		draw_circle(Vector2(case_x + 44, 19), 2.4, HUD.MINT if powered else HUD.LINE)
		for y: float in [41, 77]:
			var center := Vector2(case_x + 27, y)
			draw_arc(center, 15, 0, TAU, 36, accent, 1.2, true)
			draw_circle(center, 3.0, accent)
			for blade in 5:
				var angle := TAU * blade / 5 + (0.6 if powered else 0.0)
				var fin := PackedVector2Array([center + Vector2.from_angle(angle) * 3,
					center + Vector2.from_angle(angle + 0.22) * 12,
					center + Vector2.from_angle(angle + 0.82) * 11])
				draw_colored_polygon(fin, accent)
		draw_string(font, Vector2(tower.end.x + 9, 49), "电源灯亮" if powered else "电源灯灭", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, accent)
		draw_string(font, Vector2(tower.end.x + 9, 76), "风扇运转" if powered else "风扇停转", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HUD.PAPER)
		var screen_width := minf(168, size.x - half - 20)
		var center_x := half + (size.x - half) * 0.5
		var screen := Rect2(center_x - screen_width * 0.5, 18, screen_width, 68)
		draw_rect(screen, HUD.INK)
		draw_rect(screen, accent, false, 1.5)
		if powered:
			draw_string(font, screen.position + Vector2(10, 25), "UEFI", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HUD.MINT)
			for row in 3:
				var start := screen.position + Vector2(11, 36 + 7 * row)
				draw_line(start, start + Vector2(screen_width * (0.35 + 0.13 * row), 0), HUD.LINE, 2)
		else:
			draw_string(font, screen.position + Vector2(0, 39), "无信号", HORIZONTAL_ALIGNMENT_CENTER, screen_width, 15, HUD.MUTED)
		draw_line(Vector2(center_x, 87), Vector2(center_x, 99), HUD.MUTED, 2)
		draw_line(Vector2(center_x - 20, 100), Vector2(center_x + 20, 100), HUD.MUTED, 2)


var _game: Node
var _desk: RefCounted
var _return_focus: Control
var _overlay: ColorRect
var _sheet: PanelContainer
var _title: Label
var _description: Label
var _brief_caption: Label
var _brief: ScrollContainer
var _visual_caption: Label
var _scale: ScaleDiagram
var _machine: RepairMachine
var _actions_caption: Label
var _actions_scroll: ScrollContainer
var _choices: VBoxContainer
var _choice_buttons := {}
var _contacts: VBoxContainer
var _contact_buttons: Array[Button] = []
var _feedback_box: PanelContainer
var _feedback: Label
var _close_button: Button
var _wiring_frame: Control
var _view: SubViewportContainer
var _viewport: SubViewport
var _camera: Camera3D
var _station: Node3D


func setup(game: Node) -> void:
	if _desk != null and _desk.changed.is_connected(_refresh):
		_desk.changed.disconnect(_refresh)
	_game = game
	_desk = game.service_desk
	_desk.changed.connect(_refresh)
	if opened():
		_refresh()


func _ready() -> void:
	layer = 9
	hide()
	_overlay = ColorRect.new()
	_overlay.name = "ServiceOverlay"
	_overlay.color = Color(0.015, 0.041, 0.05, 0.77)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet = PanelContainer.new()
	_sheet.name = "ServiceSheet"
	_overlay.add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_sheet.add_theme_stylebox_override(&"panel", HUD.box(HUD.INK, HUD.LINE, 8, Vector2(16, 12)))
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "PingFang SC", "Noto Sans CJK SC", "WenQuanYi Micro Hei"])
	_sheet.theme = Theme.new()
	_sheet.theme.default_font = font
	_sheet.theme.default_font_size = 16
	var content := _column(_sheet, 9)
	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 12)
	content.add_child(header)
	var mark := HUD.ChipMark.new()
	mark.custom_minimum_size = Vector2(32, 32)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(mark)
	var heading := _column(header, 0)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD.label(heading, "装机工作台  /  客户服务", 13, HUD.AMBER)
	_title = HUD.label(heading, "", 24)
	_title.name = "TicketTitle"
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_close_button = _button(header, "关闭  Esc", close)
	_close_button.name = "CloseService"
	_close_button.custom_minimum_size.x = 94
	_close_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var rule := ColorRect.new()
	rule.color = HUD.LINE
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(rule)
	var body := HBoxContainer.new()
	body.add_theme_constant_override(&"separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(body)
	var page := _column(body, 6)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_stretch_ratio = 1.66
	_brief_caption = HUD.label(page, "委托说明", 14, HUD.MUTED)
	_brief = _scroll(page)
	_brief.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brief.tooltip_text = "滚轮或 Page Up / Page Down 翻阅委托说明"
	var copy := _column(_brief, 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_description = HUD.label(copy, "", 16)
	_description.name = "TicketDescription"
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_visual_caption = HUD.label(page, "", 14, HUD.MINT)
	_scale = ScaleDiagram.new()
	_scale.name = "ClearanceScale"
	page.add_child(_scale)
	_machine = RepairMachine.new()
	_machine.name = "RepairMachine"
	_machine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_machine.custom_minimum_size.y = 110
	page.add_child(_machine)
	_build_wiring_view(page)
	var actions := _column(body, 6)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions_caption = HUD.label(actions, "", 14, HUD.MUTED)
	_actions_scroll = _scroll(actions)
	_actions_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_actions_scroll.follow_focus = true
	var rail := _column(_actions_scroll, 6)
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_contacts = _column(rail, 5)
	for id: StringName in CONTACTS:
		var contact := _button(_contacts, "%d    %s" % [_contact_buttons.size() + 1, CONTACTS[id]], _select_contact.bind(id))
		contact.set_meta(&"contact_id", id)
		_contact_buttons.append(contact)
	_choices = _column(rail, 5)
	_choices.name = "ServiceChoices"
	_feedback_box = PanelContainer.new()
	var paper := HUD.box(HUD.SURFACE, Color.TRANSPARENT, 4, Vector2(12, 6))
	paper.border_width_left = 3
	paper.border_color = HUD.MINT
	_feedback_box.add_theme_stylebox_override(&"panel", paper)
	content.add_child(_feedback_box)
	var note := _column(_feedback_box, 1)
	HUD.label(note, "最近反馈", 13, HUD.MINT)
	_feedback = HUD.label(note, "", 15)
	_feedback.name = "TicketFeedback"
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	get_viewport().size_changed.connect(_fit)


func opened() -> bool:
	return _sheet != null and visible


func open() -> void:
	if opened() or _desk == null or _sheet == null:
		return
	_return_focus = get_viewport().gui_get_focus_owner()
	show()
	_refresh()


func close() -> void:
	if not opened():
		return
	hide()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	closed.emit()
	if is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree() and _return_focus.focus_mode != Control.FOCUS_NONE:
		_return_focus.grab_focus()
	_return_focus = null


func _refresh() -> void:
	if _station != null and not _desk.wiring:
		_station.refresh()
	if not opened():
		return
	var wiring: bool = _desk.wiring
	var upgrade: bool = _desk.kind == &"upgrade"
	var actions: Array = _desk.choices()
	var previous := get_viewport().gui_get_focus_owner()
	var new_description: String = _desk.description()
	if _description.text != new_description:
		_brief.scroll_vertical = 0
	_description.text = new_description
	_brief.visible = not wiring
	_title.text = _desk.title()
	_feedback.text = _desk.feedback
	_feedback_box.visible = not _feedback.text.is_empty()
	_actions_caption.text = "可选工单" if _desk.kind == &"" else ("接线触点  /  快捷键 1–4" if wiring else "工单操作")
	_visual_caption.visible = _desk.current != null
	_visual_caption.text = "接线台  ·  点选线头，再选针位" if wiring else ("显卡纵向净空" if upgrade else "送修机通电状态")
	_machine.visible = _desk.kind == &"repair" and not wiring
	if _machine.visible:
		_machine.set_power(_desk.current.powered)
	_scale.visible = upgrade
	if upgrade:
		_scale.set_sample(_desk.current.clearance(), _desk.current.front_radiator)
	_wiring_frame.visible = wiring
	_contacts.visible = wiring
	_set_station(wiring)
	_sync_choices(actions)
	_fit()
	var ring: Array[Control] = []
	if wiring:
		ring.append_array(_contact_buttons)
	for action: Dictionary in actions:
		ring.append(_choice_buttons[action.id])
	ring.append(_close_button)
	for index in ring.size():
		var control := ring[index]
		var next := control.get_path_to(ring[(index + 1) % ring.size()])
		var prev := control.get_path_to(ring[posmod(index - 1, ring.size())])
		control.focus_next = next
		control.focus_previous = prev
		control.focus_neighbor_bottom = next
		control.focus_neighbor_top = prev
		control.focus_neighbor_right = next
		control.focus_neighbor_left = prev
	if previous not in ring:
		ring[0].grab_focus()


func _sync_choices(actions: Array) -> void:
	var active := {}
	for index in actions.size():
		var choice: Dictionary = actions[index]
		var id := StringName(choice.id)
		active[id] = true
		var button: Button = _choice_buttons.get(id)
		if button == null:
			button = _button(_choices, "", _choose.bind(id))
			button.name = "Choice_" + str(id)
			button.set_meta(&"choice_id", id)
			if id in [&"hint", &"list", &"leave"]:
				button.add_theme_stylebox_override(&"normal", HUD.box(HUD.INK, HUD.LINE, 4, Vector2(10, 4)))
			_choice_buttons[id] = button
		button.text = choice.label
		button.show()
		_choices.move_child(button, index)
	for id: StringName in _choice_buttons:
		if not active.has(id):
			_choice_buttons[id].hide()


func _choose(id: StringName) -> void:
	if not opened():
		return
	if id == &"leave":
		close()
	else:
		_desk.choose(id)


func _fit() -> void:
	if not opened():
		return
	var available := get_viewport().get_visible_rect().size
	var compact := available.y < 480 or available.x < 790
	var inset := 7.0 if compact else 20.0
	var maximum := Vector2(960, 440) if _desk.current != null else Vector2(805, 273)
	if _wiring_frame.visible:
		maximum = Vector2(1024, 574)
	var frame := (available - Vector2.ONE * 2.0 * inset).min(maximum)
	_sheet.offset_left = -frame.x * 0.5
	_sheet.offset_right = frame.x * 0.5
	_sheet.offset_top = -frame.y * 0.5
	_sheet.offset_bottom = frame.y * 0.5
	_title.add_theme_font_size_override(&"font_size", 21 if compact else 25)
	_brief_caption.visible = not _wiring_frame.visible and (not compact or _desk.current == null)


func _build_wiring_view(parent: Control) -> void:
	_wiring_frame = Control.new()
	_wiring_frame.name = "WiringFrame"
	_wiring_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_wiring_frame)
	_view = SubViewportContainer.new()
	_view.name = "WiringView"
	_view.stretch = true
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wiring_frame.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport = SubViewport.new()
	_viewport.name = "WiringViewport"
	_viewport.world_3d = World3D.new()
	_viewport.gui_disable_input = true
	_view.add_child(_viewport)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# A single GUI recipient maps local points into the texture. The desktop and
	# the embedded viewport must not both dispatch a click to the same contact.
	var surface := Control.new()
	surface.name = "WiringInput"
	surface.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_wiring_frame.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.gui_input.connect(_on_wiring_input.bind(surface))
	_viewport.size_changed.connect(_frame_station)


func _set_station(enabled: bool) -> void:
	if enabled:
		if _station == null:
			var environment := Environment.new()
			environment.background_mode = Environment.BG_COLOR
			environment.background_color = HUD.SURFACE
			environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			environment.ambient_light_color = Color("f1f4ee")
			environment.ambient_light_energy = 0.72
			_viewport.world_3d.environment = environment
			var key := DirectionalLight3D.new()
			key.rotation_degrees = Vector3(-51, -27, 0)
			key.light_energy = 1.15
			_viewport.add_child(key)
			_camera = Camera3D.new()
			_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
			_camera.keep_aspect = Camera3D.KEEP_HEIGHT
			_camera.near = 0.008
			_camera.far = 4.0
			_viewport.add_child(_camera)
			_camera.current = true
			_station = _game.make_service_station(_viewport)
		_station.refresh()
		_frame_station()
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if enabled else SubViewport.UPDATE_DISABLED


func _frame_station() -> void:
	if _station == null or _viewport.size.x < 2:
		return
	var target: Vector3 = _station.focus_point()
	_camera.global_position = target + Vector3(0, 0.48, 0.14)
	_camera.look_at(target, Vector3.UP)
	_camera.size = maxf(0.246, 0.404 * float(_viewport.size.y) / _viewport.size.x)


func _on_wiring_input(event: InputEvent, surface: Control) -> void:
	if not opened() or not _desk.wiring or not event is InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		surface.accept_event()
		var pixel: Vector2 = event.position * Vector2(_viewport.size) / surface.size
		_station.click_at(pixel)


func _select_contact(id: StringName) -> void:
	if opened() and _desk.wiring:
		_station.select_contact(id)


func _input(event: InputEvent) -> void:
	if not opened() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
	elif _desk.wiring and event.keycode >= KEY_1 and event.keycode <= KEY_4:
		get_viewport().set_input_as_handled()
		_select_contact(CONTACTS.keys()[event.keycode - KEY_1])
	elif _brief.is_visible_in_tree() and _brief.get_v_scroll_bar().is_visible_in_tree() and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		get_viewport().set_input_as_handled()
		var direction := 1 if event.keycode == KEY_PAGEDOWN else -1
		_brief.scroll_vertical += direction * maxi(16, int(_brief.size.y) - 16)


func _column(parent: Node, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", gap)
	parent.add_child(column)
	return column


func _scroll(parent: Node) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_NONE
	parent.add_child(scroll)
	return scroll


func _button(parent: Node, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 35
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	HUD.style_button(button)
	button.add_theme_font_size_override(&"font_size", 15)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
