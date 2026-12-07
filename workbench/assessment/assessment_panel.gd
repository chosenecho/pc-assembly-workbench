extends CanvasLayer

const HUD := preload("res://workbench/bench_display.gd")
var _game: Node3D
var _sheet: PanelContainer
var _title: Label
var _description: Label
var _entries: VBoxContainer
var _scroll: ScrollContainer
var _feedback: Label
var _mouse_mode: Input.MouseMode

func setup(game: Node3D) -> void:
	_game = game
	name = "AssessmentPanel"
	layer = 10
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.041, 0.05, 0.80)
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
	var close_button := Button.new()
	close_button.text = "返回工作台  F7"
	HUD.style_button(close_button)
	head.add_child(close_button)
	close_button.pressed.connect(close)
	_title = HUD.label(content, "", 22)
	_title.name = "AssessmentTitle"
	_description = HUD.label(content, "", 15)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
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
	if not opened():
		_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_game.precision_desktop.release_pointer_buttons()
		_game.cancel_reset_hold()
	show()
	refresh()

func close() -> void:
	if opened():
		hide()
		Input.mouse_mode = _mouse_mode
		_game._sync_manual_launcher()

func refresh() -> void:
	var exam = _game.assessment
	_title.text = exam.title()
	_description.text = exam.description()
	_feedback.text = exam.feedback
	_feedback.visible = not _feedback.text.is_empty()
	for child in _entries.get_children():
		_entries.remove_child(child)
		child.queue_free()
	for choice: Array in exam.choices():
		var button := Button.new()
		button.name = "Assessment_" + str(choice[0])
		button.text = choice[1]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 34
		HUD.style_button(button)
		_entries.add_child(button)
		button.pressed.connect(_game.assessment_action.bind(choice[0]))
		if exam.page == &"report" and str(choice[0]).begins_with("row_"):
			var row: Dictionary = exam.report.rows[int(str(choice[0]).trim_prefix("row_"))]
			if not row.reasons.is_empty():
				var details := HUD.label(_entries, "　" + "　".join(row.reasons), 14, HUD.MUTED)
				details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll.scroll_vertical = 0
