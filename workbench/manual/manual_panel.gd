extends CanvasLayer
## In-game reference and ordered training. Scene input and F5 belong to the workbench.

signal visibility_changed_for_game(is_open: bool)
signal live_step_requested(number: int)
signal dimm_practice_requested
signal screwdriver_practice_requested
signal chassis_practice_requested
signal back_cable_practice_requested
signal back_cable_check_requested
signal cpu_alignment_practice_requested
signal route_view_requested
signal route_continue_requested
signal route_exit_requested

const Manual := preload("res://workbench/manual/assembly_manual.gd")
const HUD := preload("res://workbench/bench_display.gd")
const KIND_LABEL := {"action": "手册操作", "live": "工作台实操", "guide": "位置辨认"}
const ERROR_COLOR := Color("ffbaa8")
const DESKTOP_RESET_HINT := "桌面模式下，返回工作台后长按 F9 可重新装机。"

var _training: RefCounted
var _page := 1
var _current := 0
var _active := false
var _paused_here := false
var _clock := 0.0
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _options := {}

var _launcher: Button
var _overlay: ColorRect
var _sheet: PanelContainer
var _heading: Label
var _manual_content: VBoxContainer
var _route_view: VBoxContainer
var _route_open: Button
var _route_continue: Button
var _route_exit: Button
var _route_overview: Label
var _route_steps: Label
var _route_prep: Label
var _route_issue: Label
var _route_warning: Label
var _practice_button: Button
var _screwdriver_practice_button: Button
var _chassis_practice_button: Button
var _back_cable_practice_button: Button
var _back_cable_check_button: Button
var _cpu_alignment_practice_button: Button
var _practice_issue: Label
var _close_button: Button
var _summary: Label
var _bar: ProgressBar
var _rail: VBoxContainer
var _list: ItemList
var _jump_menu: OptionButton
var _scroll: ScrollContainer
var _marker: Label
var _title: Label
var _detail: Label
var _firmware_box: PanelContainer
var _firmware_values: Label
var _object_list: VBoxContainer
var _form: VBoxContainer
var _fields: BoxContainer
var _source: OptionButton
var _target: OptionButton
var _primary: Button
var _disconnect_supply: Button
var _pause: Button
var _feedback: Label
var _previous: Button
var _next: Button
var _jump: Button


func setup(training: RefCounted) -> void:
	_training = training
	if _launcher != null:
		_launcher.disabled = _training == null
		if opened():
			_refresh(true)


func _ready() -> void:
	layer = 7
	_launcher = _button(self, "装机手册 F5", toggle)
	_launcher.name = "ManualLauncher"
	_launcher.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_launcher.offset_left = -165
	_launcher.offset_right = -20
	# Leave room below the launcher for the work order.
	_launcher.offset_top = -170
	_launcher.offset_bottom = -132
	_launcher.focus_mode = Control.FOCUS_NONE
	_launcher.tooltip_text = "打开装机手册，查看步骤或开始训练"
	_launcher.disabled = _training == null
	_overlay = ColorRect.new()
	_overlay.name = "ManualOverlay"
	_overlay.color = Color(0.02, 0.06, 0.08, 0.76)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_layout()
	_overlay.hide()
	get_viewport().size_changed.connect(_fit)
	_fit()
	set_process(false)


func opened() -> bool:
	return _overlay != null and _overlay.visible


func open_page(number: int) -> void:
	if not opened():
		toggle()
	if opened():
		show_route_view(false)
		_select_index(clampi(number, 1, Manual.STEPS.size()) - 1)


func toggle() -> void:
	if opened():
		close()
	elif _training != null and _overlay != null and visible:
		_training.close_free_wiring()
		_practice_issue.hide()
		_previous_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_launcher.hide()
		_overlay.show()
		_refresh(true)
		_scroll.scroll_vertical = 0
		_focus_index()
		set_process(true)
		visibility_changed_for_game.emit(true)


func close() -> void:
	if not opened():
		return
	for menu in [_jump_menu, _source, _target]:
		menu.get_popup().hide()
	get_viewport().gui_release_focus()
	_overlay.hide()
	show_route_view(false)
	_launcher.show()
	set_process(false)
	Input.mouse_mode = _previous_mouse_mode
	visibility_changed_for_game.emit(false)


func set_practices_active(dimm_active: bool, screwdriver_active: bool, chassis_active: bool, back_cable_active: bool, cpu_alignment_active: bool) -> void:
	if _practice_button != null:
		_practice_button.text = "退出内存微练习" if dimm_active else "微练习 · 内存防呆"
	if _screwdriver_practice_button != null:
		_screwdriver_practice_button.text = "退出电批微练习" if screwdriver_active else "微练习 · 电动螺丝刀"
	if _chassis_practice_button != null:
		_chassis_practice_button.text = "退出机箱微练习" if chassis_active else "微练习 · 机箱翻面"
	if _back_cable_practice_button != null:
		_back_cable_practice_button.text = "退出背线微练习" if back_cable_active else "微练习 · 背线整理"
		_back_cable_check_button.visible = back_cable_active
	if _cpu_alignment_practice_button != null:
		_cpu_alignment_practice_button.text = "退出对位微练习" if cpu_alignment_active else "微练习 · CPU 对位"


func route_view_opened() -> bool:
	return opened() and _route_view.visible


func show_route_view(show_view: bool) -> void:
	if _route_view == null:
		return
	_route_view.visible = show_view
	_manual_content.visible = not show_view
	_heading.text = "五项微练习路线" if show_view else "装机手册"
	_summary.visible = not show_view
	_route_open.text = "装机手册" if show_view else "五项微练习路线"
	_close_button.text = "返回工作台" if show_view else "关闭"
	_update_focus_order()


func set_route_launcher(active: bool, completed_count: int) -> void:
	_launcher.text = "路线 %d / 5  F5" % completed_count if active else "装机手册 F5"


func present_route(state: Dictionary) -> void:
	_route_overview.text = "已完成 %d / 5。使用当前工作台，不会重置或预装配件。" % int(state.completed_count)
	_route_steps.text = state.steps
	_route_prep.text = state.prep
	_route_prep.visible = not _route_prep.text.is_empty()
	_route_issue.text = state.issue
	_route_issue.visible = not _route_issue.text.is_empty()
	_route_warning.text = state.exit_warning
	_route_warning.visible = not _route_warning.text.is_empty()
	_route_continue.visible = not state.completed
	_route_continue.disabled = not _route_issue.text.is_empty()
	_route_continue.text = "返回当前练习" if state.running else ("进入当前练习" if state.active else "开始路线")
	_route_exit.visible = state.active
	_update_focus_order()


func _build_route_view(parent: Control) -> void:
	_route_view = _column(parent, 8)
	_route_view.name = "PracticeRoutePanel"
	_route_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_route_view.add_child(scroll)
	var content := _column(scroll, 8)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_overview = _wrapped_label(content, 16, HUD.MINT)
	_route_steps = _wrapped_label(content, 18, HUD.PAPER)
	_route_prep = _wrapped_label(content, 16, HUD.PAPER)
	_route_issue = _wrapped_label(content, 16, ERROR_COLOR)
	_route_warning = _wrapped_label(content, 14, HUD.MUTED)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 8)
	_route_view.add_child(actions)
	_route_continue = _button(actions, "开始路线", func(): route_continue_requested.emit())
	_route_continue.name = "PracticeRouteContinueButton"
	_route_exit = _button(actions, "退出路线", func(): route_exit_requested.emit())
	_route_exit.name = "PracticeRouteExitButton"
	_route_view.hide()


func show_practice_issue(issue: String) -> void:
	_practice_issue.text = issue
	_practice_issue.show()


func _process(delta: float) -> void:
	_clock += delta
	if _clock < 0.3 or _training == null:
		return
	_clock = 0.0
	var active := bool(_training.active)
	var current := int(_training.current_step()) if active else 0
	if active != _active or current != _current:
		_refresh(_page == _current or _current > Manual.STEPS.size() or active != _active)
	elif _active and _page == _current and Manual.STEPS[_page - 1].kind == "action" and _fields.visible != bool(_training.can_act(_page)):
		_refresh(false)
	elif _fields.visible and _options != _training.options(_page):
		_refresh(false)
	elif _firmware_box.visible:
		_firmware_values.text = _training.firmware_readout()


func _build_layout() -> void:
	_sheet = PanelContainer.new()
	_sheet.name = "ManualSheet"
	_overlay.add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_sheet.add_theme_stylebox_override(&"panel", HUD.box(HUD.INK, HUD.LINE, 8, Vector2(16, 12)))
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "PingFang SC", "Noto Sans CJK SC", "WenQuanYi Micro Hei"])
	theme.default_font = font
	theme.default_font_size = 16
	_sheet.theme = theme
	_launcher.theme = theme
	var column := _column(_sheet, 8)
	var header := HBoxContainer.new()
	column.add_child(header)
	_heading = HUD.label(header, "装机手册", 27)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary = HUD.label(header, "", 15, HUD.MINT)
	_back_cable_check_button = _button(header, "试合侧板（间隙检查）", func(): back_cable_check_requested.emit())
	_back_cable_check_button.name = "BackCableTryPanelButton"
	_back_cable_check_button.tooltip_text = "只检查走线是否超出背线间隙，不实际装侧板。"
	_back_cable_check_button.hide()
	_route_open = _button(header, "五项微练习路线", func(): route_view_requested.emit())
	_route_open.name = "PracticeRouteOpenButton"
	_close_button = _button(header, "关闭", close)
	_close_button.name = "CloseManual"
	_build_route_view(column)
	_manual_content = _column(column, 8)
	_manual_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column = _manual_content
	var practices := HFlowContainer.new()
	practices.add_theme_constant_override(&"h_separation", 8)
	practices.add_theme_constant_override(&"v_separation", 5)
	column.add_child(practices)
	_practice_button = _button(practices, "微练习 · 内存防呆", func(): dimm_practice_requested.emit())
	_practice_button.name = "DimmPracticeButton"
	_practice_button.tooltip_text = "在当前工作台上练习内存 A 的旋转、防呆和装入，不重置装配。"
	_screwdriver_practice_button = _button(practices, "微练习 · 电动螺丝刀", func(): screwdriver_practice_requested.emit())
	_screwdriver_practice_button.name = "ScrewdriverPracticeButton"
	_screwdriver_practice_button.tooltip_text = "用 ED-02 旋松并拧回 M.2 盖螺钉，不拆盖、不重置装配。"
	_chassis_practice_button = _button(practices, "微练习 · 机箱翻面", func(): chassis_practice_requested.emit())
	_chassis_practice_button.name = "ChassisPracticeButton"
	_chassis_practice_button.tooltip_text = "从主板面朝上开始，搬起空机箱、翻面并放稳。"
	_back_cable_practice_button = _button(practices, "微练习 · 背线整理", func(): back_cable_practice_requested.emit())
	_back_cable_practice_button.name = "BackCablePracticeButton"
	_back_cable_practice_button.tooltip_text = "体验背线鼓包，再把线理回各自走线孔复查间隙。"
	_cpu_alignment_practice_button = _button(practices, "微练习 · CPU 对位", func(): cpu_alignment_practice_requested.emit())
	_cpu_alignment_practice_button.name = "CpuAlignmentPracticeButton"
	_cpu_alignment_practice_button.tooltip_text = "自行平移、转正并降低处理器，落座后锁上 AM5 压杆。"
	_practice_issue = _wrapped_label(column, 15, ERROR_COLOR)
	_practice_issue.hide()
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.max_value = Manual.STEPS.size()
	_bar.custom_minimum_size.y = 3
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_theme_stylebox_override(&"background", HUD.box(HUD.LINE))
	_bar.add_theme_stylebox_override(&"fill", HUD.box(HUD.MINT))
	column.add_child(_bar)
	_jump_menu = _option(column, "StepMenu")
	_jump_menu.item_selected.connect(_select_index)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 16)
	column.add_child(body)
	_rail = _column(body, 8)
	HUD.label(_rail, "步骤目录", 16, HUD.MUTED)
	_list = ItemList.new()
	_list.name = "StepIndex"
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.add_theme_stylebox_override(&"panel", HUD.box(HUD.INK, HUD.LINE, 4, Vector2(6, 6)))
	_list.add_theme_stylebox_override(&"selected", HUD.box(HUD.SURFACE, HUD.MINT, 3))
	_list.add_theme_stylebox_override(&"selected_focus", HUD.box(HUD.SURFACE, HUD.MINT, 3))
	_list.add_theme_constant_override(&"v_separation", 8)
	_list.add_theme_font_size_override(&"font_size", 15)
	_list.item_selected.connect(_select_index)
	_rail.add_child(_list)
	for step: Dictionary in Manual.STEPS:
		_list.add_item(str(step.title))
		_jump_menu.add_item(str(step.title))
	_scroll = ScrollContainer.new()
	_scroll.name = "StepContent"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	body.add_child(_scroll)
	var page := _column(_scroll, 10)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_marker = HUD.label(page, "", 15, HUD.AMBER)
	_title = _wrapped_label(page, 24, HUD.PAPER)
	_detail = _wrapped_label(page, 17, HUD.PAPER)
	_detail.add_theme_constant_override(&"line_spacing", 3)
	_firmware_box = PanelContainer.new()
	_firmware_box.name = "FirmwareReadout"
	_firmware_box.add_theme_stylebox_override(&"panel", HUD.box(HUD.SURFACE, HUD.LINE, 4, Vector2(12, 8)))
	page.add_child(_firmware_box)
	var readout := _column(_firmware_box, 4)
	HUD.label(readout, "UEFI 硬件监测 · 待机读数", 16, HUD.MINT)
	_firmware_values = _wrapped_label(readout, 16, HUD.PAPER)
	_form = _column(page, 8)
	_fields = BoxContainer.new()
	_fields.add_theme_constant_override(&"separation", 10)
	_form.add_child(_fields)
	_source = _field(_fields, "操作对象", "Source")
	_target = _field(_fields, "目标位置", "Target")
	_source.item_selected.connect(_choice_changed)
	_target.item_selected.connect(_choice_changed)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 8)
	_form.add_child(actions)
	_primary = _button(actions, "", _activate)
	_primary.name = "StepAction"
	_primary.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_primary.add_theme_stylebox_override(&"normal", HUD.box(HUD.MINT, Color.TRANSPARENT, 4, Vector2(16, 6)))
	_primary.add_theme_stylebox_override(&"hover", HUD.box(Color("c1f4d9"), Color.TRANSPARENT, 4, Vector2(16, 6)))
	_primary.add_theme_color_override(&"font_color", HUD.INK)
	_primary.add_theme_color_override(&"font_hover_color", HUD.INK)
	_disconnect_supply = _button(actions, "拨至 O · 断电", _disconnect_power)
	_disconnect_supply.name = "DisconnectSupply"
	_pause = _button(actions, "暂停训练", _pause_training)
	_pause.name = "PauseTraining"
	_pause.tooltip_text = "保留已完成的操作，返回工作台自由装配"
	_feedback = _wrapped_label(_form, 15, HUD.MINT)
	_object_list = _column(page, 0)
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override(&"separation", 8)
	column.add_child(navigation)
	_previous = _button(navigation, "上一步", _move.bind(-1))
	_next = _button(navigation, "下一步", _move.bind(1))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.add_child(spacer)
	_jump = _button(navigation, "回到当前步骤", _go_current)


func _fit() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var inset := 8.0 if viewport_size.x < 780 or viewport_size.y < 480 else 20.0
	var frame := (viewport_size - Vector2.ONE * inset * 2.0).min(Vector2(1090, 718))
	_sheet.offset_left = -frame.x * 0.5
	_sheet.offset_top = -frame.y * 0.5
	_sheet.offset_right = frame.x * 0.5
	_sheet.offset_bottom = frame.y * 0.5
	_rail.visible = frame.x >= 760
	_rail.custom_minimum_size.x = clampf(frame.x * 0.28, 210, 290)
	_jump_menu.visible = not _rail.visible
	_fields.vertical = frame.x < 510
	if opened():
		_update_focus_order()


func _refresh(follow_current: bool) -> void:
	_active = bool(_training.active)
	if _active:
		_paused_here = false
	_current = int(_training.current_step()) if _active else 0
	var completed := 0
	for index in Manual.STEPS.size():
		var number := index + 1
		var done := _active and bool(_training.step_done(number))
		if done:
			completed += 1
		var status := "已完成 · " if done else ("当前 · " if number == _current else "")
		var text := "%02d  %s%s" % [number, status, Manual.STEPS[index].title]
		_list.set_item_text(index, text)
		_list.set_item_tooltip(index, text)
		_list.set_item_custom_fg_color(index, HUD.MINT if done else (HUD.AMBER if number == _current else HUD.PAPER))
		_jump_menu.set_item_text(index, text)
	_summary.text = "训练已暂停" if _paused_here else "浏览手册"
	if _active:
		_summary.text = "已完成 %d / %d" % [completed, Manual.STEPS.size()]
	if _current > Manual.STEPS.size():
		_summary.text = "训练完成 · %d / %d" % [completed, Manual.STEPS.size()]
	_bar.value = completed
	if follow_current and _active:
		_page = clampi(_current, 1, Manual.STEPS.size())
	_show_page()


func _select_index(index: int) -> void:
	if _page != index + 1:
		_page = index + 1
		_show_page()


func _move(direction: int) -> void:
	_select_index(clampi(_page + direction, 1, Manual.STEPS.size()) - 1)


func _go_current() -> void:
	_select_index(clampi(_current, 1, Manual.STEPS.size()) - 1)
	_focus_index()


func _focus_index() -> void:
	if _rail.visible:
		_list.grab_focus()
	else:
		_jump_menu.grab_focus()


func _show_page() -> void:
	var index := _page - 1
	var step: Dictionary = Manual.STEPS[index]
	var done := _active and bool(_training.step_done(_page))
	var state := ""
	if _active:
		state = "  ·  已完成" if done else ("  ·  当前步骤" if _page == _current else "  ·  待进行")
	var current := _active and _page == _current and not done
	var action_ready: bool = (current and step.kind == "action" and _training.can_act(_page)) or (not _active and _page in [48, 52])
	var kind_label: String = KIND_LABEL[step.kind]
	if current and step.kind == "action" and not action_ready:
		kind_label = KIND_LABEL["live"]
	_marker.text = "第 %02d 步  /  %02d    ·    %s%s" % [_page, Manual.STEPS.size(), kind_label, state]
	_title.text = str(step.title)
	_detail.text = str(step.detail)
	if not _active and _page == 52:
		_detail.text += "\n\n" + _training.supply_readout()
	_firmware_box.visible = _page == 53
	if _firmware_box.visible:
		_firmware_values.text = _training.firmware_readout()
	if _page == 54:
		_detail.text += "\n\n本步模拟系统安装、驱动部署、接口和负载检测。关机与按下机箱电源键会同步改变工作台主机的电源状态。"
	_list.select(index)
	_list.ensure_current_is_visible()
	_jump_menu.select(index)
	_previous.disabled = _page == 1
	_next.disabled = _page == Manual.STEPS.size()
	_jump.visible = _active and _current <= Manual.STEPS.size() and _page != _current
	_update_objects(step.objects)
	_feedback.hide()
	_fields.visible = action_ready
	_primary.visible = not _active or current
	_pause.visible = _active
	_disconnect_supply.visible = not _active and _page == 52 and _training.procedures.has_placement(52, &"psu_switch", &"switch_i")
	_primary.disabled = false
	_options = {}
	if not _active and _page == 45:
		_primary.text = "拔开 POWER SW" if _training.procedures.complete(45) else "进入 3D 接线台"
		var issue: String = _training.free_wiring_issue()
		_primary.disabled = not issue.is_empty()
		if _primary.disabled:
			_show_feedback(issue, ERROR_COLOR)
	elif not _active and _page not in [48, 52]:
		_primary.text = "继续训练" if _paused_here else "开始训练"
		_primary.disabled = not _training.can_start()
		if _primary.disabled:
			_show_feedback(_training.guided_start_issue(), ERROR_COLOR)
	elif _fields.visible:
		_primary.text = "执行操作"
		_options = _training.options(_page)
		_fill_choices(_source, _options.sources, "请选择操作对象")
		_fill_choices(_target, _options.targets, "请选择目标位置")
		_choice_changed(-1)
	elif current:
		_primary.text = "定位并观察" if step.kind == "guide" else "前往工作台"
	elif _current > Manual.STEPS.size() and _page == Manual.STEPS.size():
		_show_feedback("全部步骤已完成。" + DESKTOP_RESET_HINT, HUD.MINT)
	_form.visible = _primary.visible or _pause.visible or _feedback.visible
	_scroll.scroll_vertical = 0
	_update_focus_order()


func _update_objects(ids: Array) -> void:
	for child in _object_list.get_children():
		_object_list.remove_child(child)
		child.queue_free()
	if ids.is_empty():
		return
	HUD.label(_object_list, "对象与位置", 16, HUD.AMBER)
	for id: StringName in ids:
		var object: Dictionary = Manual.OBJECTS[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 12)
		_object_list.add_child(HSeparator.new())
		_object_list.add_child(row)
		var name_label := _wrapped_label(row, 16, HUD.PAPER)
		name_label.text = str(object.label)
		name_label.size_flags_stretch_ratio = 0.4
		var location := _wrapped_label(row, 15, HUD.MUTED)
		location.text = str(object.location)
		location.size_flags_stretch_ratio = 0.6


func _fill_choices(menu: OptionButton, values: Array, placeholder: String) -> void:
	menu.clear()
	menu.add_item(placeholder)
	menu.set_item_disabled(0, true)
	for value: Dictionary in values:
		var index := menu.item_count
		menu.add_item(str(value.label))
		menu.set_item_metadata(index, StringName(value.id))
	menu.select(0)


func _choice_changed(_index: int) -> void:
	_primary.disabled = not _training.can_act(_page) or _source.selected <= 0 or _target.selected <= 0
	_update_focus_order()


func _pause_training() -> void:
	if _training.active:
		_training.pause_training()
		_paused_here = true
	close()


func _disconnect_power() -> void:
	var result: String = _training.perform(52, &"psu_switch", &"switch_o")
	_refresh(false)
	_source.grab_focus()
	_show_feedback(result, HUD.MINT)


func _activate() -> void:
	if not _active and _page == 45:
		if _training.procedures.complete(45):
			var result: String = _training.perform(45, &"power_sw", &"unplug_power_sw")
			_refresh(false)
			_show_feedback(result, ERROR_COLOR if _training.procedures.complete(45) else HUD.MINT)
		else:
			var issue: String = _training.open_free_wiring()
			if issue.is_empty():
				close()
			else:
				_show_feedback(issue, ERROR_COLOR)
		return
	if not _active and _page not in [48, 52]:
		if _primary.disabled:
			return
		_training.start_training()
		_refresh(true)
		_focus_index()
		return
	if _active and _page != int(_training.current_step()):
		_refresh(true)
		return
	if Manual.STEPS[_page - 1].kind != "action" or not _training.can_act(_page):
		var number := _page
		close()
		live_step_requested.emit(number)
		return
	if _primary.disabled:
		return
	var source: StringName = _source.get_selected_metadata()
	var target: StringName = _target.get_selected_metadata()
	var number := _page
	var result := str(_training.perform(number, source, target))
	var advanced: bool = _active and (_training.step_done(number) or int(_training.current_step()) != number)
	var changed: bool = advanced or _options != _training.options(number)
	if changed:
		_refresh(true)
		if _fields.visible:
			_source.grab_focus()
		elif _primary.visible:
			_primary.grab_focus()
		else:
			_focus_index()
		if _page != number:
			result = "第 %02d 步已完成。%s" % [number, result]
	_form.show()
	if _current > Manual.STEPS.size():
		result += " " + DESKTOP_RESET_HINT
	_show_feedback(result, HUD.MINT if changed else ERROR_COLOR)


func _show_feedback(text: String, color: Color) -> void:
	_feedback.text = text
	_feedback.add_theme_color_override(&"font_color", color)
	_feedback.visible = not text.is_empty()


func _update_focus_order() -> void:
	if _jump == null:
		return
	var controls: Array[Control] = []
	for control in [_close_button, _route_open, _back_cable_check_button, _route_continue, _route_exit, _practice_button, _screwdriver_practice_button, _chassis_practice_button, _back_cable_practice_button, _cpu_alignment_practice_button, _list, _jump_menu, _source, _target, _primary, _disconnect_supply, _pause, _previous, _next, _jump]:
		if control.is_visible_in_tree() and (not control is BaseButton or not control.disabled):
			controls.append(control)
	for i in controls.size():
		var control := controls[i]
		control.focus_next = control.get_path_to(controls[(i + 1) % controls.size()])
		control.focus_previous = control.get_path_to(controls[(i - 1 + controls.size()) % controls.size()])


func _column(parent: Node, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", gap)
	parent.add_child(column)
	return column


func _wrapped_label(parent: Control, pixels: int, color: Color) -> Label:
	var label := HUD.label(parent, "", pixels, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _button(parent: Node, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 36
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	HUD.style_button(button)
	button.add_theme_font_size_override(&"font_size", 16)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _option(parent: Control, node_name: String) -> OptionButton:
	var menu := OptionButton.new()
	menu.name = node_name
	menu.fit_to_longest_item = false
	menu.clip_text = true
	menu.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	menu.custom_minimum_size.y = 36
	menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	HUD.style_button(menu)
	menu.add_theme_font_size_override(&"font_size", 16)
	parent.add_child(menu)
	return menu


func _field(parent: Control, caption: String, node_name: String) -> OptionButton:
	var field := _column(parent, 4)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HUD.label(field, caption, 15, HUD.MUTED)
	return _option(field, node_name)
