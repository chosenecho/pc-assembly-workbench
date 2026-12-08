extends CanvasLayer

const HUD := preload("res://workbench/bench_display.gd")
var _game: Node3D
var _sheet: PanelContainer
var _close_button: Button
var _title: Label
var _description: Label
var _entries: VBoxContainer
var _scroll: ScrollContainer
var _feedback: Label
var _mouse_mode: Input.MouseMode
var _return_focus: Control

func setup(game: Node3D) -> void:
	_game = game
	name = "AssessmentPanel"
	layer = 10
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.041, 0.05, 0.80)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet = PanelContainer.new()
	shade.add_child(_sheet)
	_sheet.add_theme_stylebox_override(&"panel", HUD.box(HUD.INK, HUD.LINE, 8, Vector2(18, 14)))
	_sheet.theme = (game.manual_panel.get_node("ManualLauncher") as Button).theme
	var content := VBoxContainer.new()
	_sheet.add_child(content)
	content.add_theme_constant_override(&"separation", 8)
	var head := HBoxContainer.new()
	content.add_child(head)
	HUD.label(head, "实训工位  /  平台一", 14, HUD.MINT).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_button = Button.new()
	_close_button.name = "AssessmentClose"
	_close_button.text = "返回工作台  F7"
	HUD.style_button(_close_button)
	head.add_child(_close_button)
	_close_button.pressed.connect(close)
	_title = HUD.label(content, "", 22)
	_title.name = "AssessmentTitle"
	_description = HUD.label(content, "", 15)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.focus_mode = Control.FOCUS_NONE
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_scroll)
	_entries = VBoxContainer.new()
	_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_entries)
	_feedback = HUD.label(content, "", 14, HUD.AMBER)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	get_viewport().size_changed.connect(_fit)
	_fit()

func _fit() -> void:
	var size := get_viewport().get_visible_rect().size
	var extent := Vector2(minf(690, size.x - 26), minf(570, size.y - 24))
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_sheet.offset_left = -extent.x / 2
	_sheet.offset_right = extent.x / 2
	_sheet.offset_top = -extent.y / 2
	_sheet.offset_bottom = extent.y / 2

func opened() -> bool:
	return visible and is_instance_valid(_sheet)

func open() -> void:
	if opened() or not is_instance_valid(_sheet):
		return
	# GUI keys are routed before the workbench's unhandled input gate.
	_return_focus = get_viewport().gui_get_focus_owner()
	_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_game.precision_desktop.release_pointer_buttons()
	_game.cancel_reset_hold()
	show()
	refresh()

func close() -> void:
	if not opened():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focus) and _sheet.is_ancestor_of(focus):
		focus.release_focus()
	hide()
	Input.mouse_mode = _mouse_mode
	_game._sync_manual_launcher()
	var previous := _return_focus
	_return_focus = null
	if is_instance_valid(previous) and not previous.is_queued_for_deletion() and previous.is_visible_in_tree() \
			and previous.get_viewport() == get_viewport() and previous.focus_mode != Control.FOCUS_NONE \
			and (not previous is BaseButton or not previous.disabled):
		previous.grab_focus()

func refresh() -> void:
	var previous := get_viewport().gui_get_focus_owner()
	var previous_choice: StringName = previous.name if is_instance_valid(previous) and previous.get_parent() == _entries else &""
	var exam = _game.assessment
	_title.text = exam.title()
	_description.text = exam.description()
	_feedback.text = exam.feedback
	_feedback.visible = not _feedback.text.is_empty()
	for child in _entries.get_children():
		_entries.remove_child(child)
		child.queue_free()
	var ring: Array[Button] = [_close_button]
	var safe_focus := _close_button
	var retained: Button
	for choice: Array in exam.choices():
		var button := Button.new()
		button.name = "Assessment_" + str(choice[0])
		button.text = choice[1]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 34
		HUD.style_button(button)
		_entries.add_child(button)
		button.pressed.connect(_game.assessment_action.bind(choice[0]))
		ring.append(button)
		if button.name == previous_choice:
			retained = button
		if choice[0] == &"cancel":
			safe_focus = button
		if exam.page == &"report" and str(choice[0]).begins_with("row_"):
			var row: Dictionary = exam.report.rows[int(str(choice[0]).trim_prefix("row_"))]
			if not row.reasons.is_empty():
				var details := HUD.label(_entries, "　" + "　".join(row.reasons), 14, HUD.MUTED)
				details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll.scroll_vertical = 0
	_link_focus_ring(ring)
	if opened() and previous != _close_button:
		var focus := retained if retained != null else safe_focus
		focus.grab_focus()

func _link_focus_ring(ring: Array[Button]) -> void:
	for i in ring.size():
		var button := ring[i]
		var next := button.get_path_to(ring[(i + 1) % ring.size()])
		var prev := button.get_path_to(ring[posmod(i - 1, ring.size())])
		button.focus_next = next
		button.focus_previous = prev
		button.focus_neighbor_bottom = next
		button.focus_neighbor_top = prev
		button.focus_neighbor_right = next
		button.focus_neighbor_left = prev
