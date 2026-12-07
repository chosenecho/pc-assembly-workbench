extends Node3D
## The headset reader shares training steps and customer orders with the desktop.
const Handbook := preload("res://workbench/manual/assembly_manual.gd")
const MINT := Color("a3e4c6")
const PAPER := Color("edf1e9")
const MUTED := Color("b3c9c6")
const AMBER := Color("ffcd86")
const FREE_PAGES := [45, 52, 53, 48]
const NAV := "短按菜单键切换  ·  扳机 / 选择键确认  ·  长按菜单键收起"

var _game: Node3D
var _training: RefCounted
var _desk: RefCounted
var _desk_choices: Array = []
var _exam: RefCounted
var _exam_choices: Array = []
var _number := 0
var _index := 0
var _source := {}
var _options := {}

@onready var _card: Node3D = $Manual
@onready var _section := _row(0.243, 33, MINT)
@onready var _title := _row(0.207, 48, PAPER)
@onready var _detail := _row(0.144, 34, PAPER)
@onready var _context := _row(0.034, 32, MUTED)
@onready var _choice := _row(-0.020, 40, AMBER)
@onready var _feedback := _row(-0.104, 32, MINT)
@onready var _controls := _row(-0.209, 34, MUTED)


func _row(y: float, pixels: int, color: Color) -> Label3D:
	var row := Label3D.new()
	row.position = Vector3(-0.436, y, 0.002)
	row.no_depth_test = true
	row.render_priority = 119
	row.pixel_size = 0.0005
	row.width = 1744.0
	row.font = $Alignment/Title.font
	row.font_size = pixels
	row.outline_size = 0
	row.modulate = color
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_card.add_child(row)
	return row


func manual_open() -> bool:
	return _card.visible


func open_alignment(game: Node3D = null) -> void:
	if game != null:
		_game = game
	var destination := "进入独立考核" if (_game != null and _game.is_assessment_active()) else ("返回客户委托" if _desk != null else "进入手册和短工单")
	$Alignment/Controls.text = "长按菜单键%s\n再短按菜单键返回工作台" % destination
	_card.hide()
	$Alignment.show()
	show()


func open_reader(game: Node3D) -> void:
	if game.is_assessment_active():
		open_assessment(game)
	elif _desk != null:
		open_service_desk(game)
	else:
		open_manual(game)


func open_assessment(game: Node3D) -> void:
	_game = game
	if _desk != null:
		_desk.changed.disconnect(_on_desk_changed)
		_desk = null
		_desk_choices = []
	_exam = game.assessment
	_exam.open()
	_index = 0
	_show_card()
	_render_assessment()


func open_service_desk(game: Node3D) -> void:
	_game = game
	_exam = null
	_exam_choices = []
	_desk = game.service_desk
	if not _desk.changed.is_connected(_on_desk_changed):
		_desk.changed.connect(_on_desk_changed)
	_show_card()
	_on_desk_changed()


func open_manual(game: Node3D) -> void:
	_game = game
	_exam = null
	_exam_choices = []
	_training = game.manual_training
	if _desk != null:
		_desk.changed.disconnect(_on_desk_changed)
		_desk = null
		_desk_choices = []
	_show_card()
	_load_current()


func _show_card() -> void:
	$Alignment.hide()
	_card.show()
	show()


func _on_desk_changed() -> void:
	_index = 0
	_desk_choices = _desk.choices()
	if visible and _card.visible:
		_render_service()


func _render_service() -> void:
	_section.text = "短工单"
	_title.text = _desk.title()
	_detail.text = _desk.description().replace("\n", "　")
	_feedback.text = _desk.feedback
	_controls.text = NAV
	if _desk_choices.is_empty():
		_context.text = ""
		_choice.text = "返回委托列表"
		return
	var choice: Dictionary = _desk_choices[_index]
	_context.text = "操作 %d/%d" % [_index + 1, _desk_choices.size()]
	if choice.id == &"wire":
		_context.text += "  ·  接线时长按菜单键可返回工单"
	_choice.text = choice.label


func _confirm_service() -> int:
	if _desk_choices.is_empty():
		_desk.open_hub()
		return 0
	var id: StringName = _desk_choices[_index].id
	if id == &"leave":
		open_manual(_game)
		return 0
	_desk.choose(id)
	if id == &"wire" and _desk.wiring:
		_game.enter_service_wiring_xr()
		hide()
		return -1
	return 0


func _render_assessment() -> void:
	_exam_choices = _exam.choices().duplicate()
	if not _exam.active and _exam.page == &"brief":
		_exam_choices.append([&"leave_exam", "返回手册目录"])
	_index = clampi(_index, 0, maxi(_exam_choices.size() - 1, 0))
	_section.text = "独立考核"
	_title.text = _exam.title()
	_detail.font_size = 28 if _exam.page == &"monitor" else 34
	_detail.text = _exam.description()
	_feedback.text = _exam.feedback
	_controls.text = NAV
	if _exam_choices.is_empty():
		_context.text = ""
		_choice.text = ""
		return
	_context.text = "操作 %d/%d" % [_index + 1, _exam_choices.size()]
	if _exam.page == &"wiring":
		_context.text += "  ·  接线时长按菜单键可返回考核"
	_choice.text = str(_exam_choices[_index][1])


func _confirm_assessment() -> int:
	if _exam_choices.is_empty():
		return 0
	var action: StringName = _exam_choices[_index][0]
	if action == &"leave_exam":
		open_manual(_game)
		return 0
	var leave_menu: bool = _game.assessment_action(action)
	if leave_menu:
		if not _exam.active:
			_exam = null
			_exam_choices = []
		hide()
		return -1
	_index = 0
	_render_assessment()
	return 0


func _load_current() -> void:
	_load_page(int(_training.current_step()) if _training != null and _training.active else 0)


func _load_page(number: int) -> void:
	_number = number
	_options = {}
	_source = {}
	_index = 0
	_feedback.text = ""
	if _number > 0 and _number <= Handbook.STEPS.size() and _training.can_act(_number):
		_options = _training.options(_number)
	_render()


func _render() -> void:
	_context.text = ""
	_controls.text = NAV
	_detail.font_size = 34
	if _number == 0 and _index == 2 + FREE_PAGES.size():
		_section.text = "实训考核"
		_title.text = "独立考核"
		_detail.text = "从空工作台独立装好这台整机，合盖后交卷，按实机状态分项评分。"
		_choice.text = "进入独立考核"
		return
	if _number == 0 and _index >= 2 and _index < 2 + FREE_PAGES.size():
		var free_step: int = FREE_PAGES[_index - 2]
		_section.text = "自由装配"
		_title.text = Handbook.STEPS[free_step - 1].title
		match free_step:
			45: _detail.text = "选择 POWER SW 线头和 JFP1 针位，也可拔开已接好的线头。"
			52: _detail.text = "选择外设或交流电源线及对应端口，再操作电源拨钮。"
			53: _detail.text = "查看本机识别到的硬件、温度和风扇转速。"
			48: _detail.text = "断电后可将前风扇接入 SYS_FAN，也可拔出接头。"
		_choice.text = "打开第 %d 步" % free_step
		return
	if _index == _manual_choice_count() and _number > 0 and not _training.active:
		_section.text = "自由装配"
		_title.text = "返回手册目录"
		_detail.text = "当前接线和供电状态已保留。"
		_choice.text = "返回目录"
		return
	if _index == _manual_choice_count():
		_section.text = "装机手册"
		_title.text = "客户委托"
		_detail.text = "到委托台领取维修工单，或继续上次的故障排查。"
		_choice.text = "打开短工单"
		return
	if _number == 0:
		_section.text = "装机手册"
		_title.text = "跟随手册装机"
		_detail.text = "从工作台准备开始，依次完成实物安装、接线、开机检查和交付复验。"
		_choice.text = "开始训练 / 恢复进度" if _training != null else "工作台准备中"
		return
	if _number > Handbook.STEPS.size():
		_section.text = "装机手册  /  %d 步已完成" % Handbook.STEPS.size()
		_title.text = "整机已交付"
		_detail.text = "装配、开机检查和交付复验已完成。"
		_choice.text = "返回工作台"
		return
	var step: Dictionary = Handbook.STEPS[_number - 1]
	_section.text = "装机手册  /  第 %02d 步，共 %d 步" % [_number, Handbook.STEPS.size()]
	_title.text = step.title
	_detail.text = step.detail
	if not _training.active and _number == 52:
		_detail.text = _training.supply_readout()
	if _number == 53:
		_detail.font_size = 28
		_detail.text = _training.firmware_readout()
	if _source.is_empty() and _index == _choice_count(step):
		_context.text = "保留装配进度"
		_choice.text = "暂停训练，返回工作台" if _training.active else "返回工作台"
		_controls.text = NAV
		return
	if not _options.is_empty():
		var selecting_source := _source.is_empty()
		var choices: Array = _options.get("sources" if selecting_source else "targets", [])
		_context.text = "选择操作对象" if selecting_source else "已选对象  ·  %s" % _source.label
		if _index < choices.size():
			var field := "对象" if selecting_source else "目标"
			_choice.text = "%s %d/%d   %s" % [field, _index + 1, choices.size(), choices[_index].label]
		else:
			_choice.text = "返回重新选择对象"
		_controls.text = NAV
		return
	if not step.objects.is_empty():
		var object: Dictionary = Handbook.OBJECTS[step.objects[_index]]
		_context.text = "对象 %d/%d   %s" % [_index + 1, step.objects.size(), object.label]
		_choice.text = object.location
	if step.kind == "guide":
		_controls.text = "短按菜单键看其他对象  ·  扳机前往工作台，指向标记确认"
	else:
		_controls.text = "短按菜单键看其他对象  ·  扳机返回工作台操作"


func _choice_count(step: Dictionary) -> int:
	if _options.is_empty():
		return step.objects.size()
	return _options.sources.size() if _source.is_empty() else _options.targets.size()


func _manual_choice_count() -> int:
	if _number <= 0 or _number > Handbook.STEPS.size():
		return 1
	# The original final choice pauses training or returns to the source list.
	return _choice_count(Handbook.STEPS[_number - 1]) + 1


func next_choice() -> void:
	if _exam != null:
		_index = (_index + 1) % maxi(_exam_choices.size(), 1)
		_render_assessment()
		return
	if _desk != null:
		_index = (_index + 1) % maxi(_desk_choices.size(), 1)
		_render_service()
		return
	if _training != null and _training.active and _number != int(_training.current_step()):
		_load_current()
		return
	var count := 3 + FREE_PAGES.size() if _number == 0 and _training != null else _manual_choice_count() + 1
	_index = (_index + 1) % count
	_feedback.text = ""
	_render()


## Positive values request a world-space inspection. A negative value returns
## immediately to normal assembly. Zero keeps the current card open.
func confirm() -> int:
	if _exam != null:
		return _confirm_assessment()
	if _desk != null:
		return _confirm_service()
	if _number == 0 and _index == 2 + FREE_PAGES.size():
		open_assessment(_game)
		return 0
	if _number == 0 and _index >= 2 and _index < 2 + FREE_PAGES.size():
		_load_page(FREE_PAGES[_index - 2])
		return 0
	if _index == _manual_choice_count():
		if _number > 0 and not _training.active:
			_load_current()
		else:
			open_service_desk(_game)
		return 0
	if _training == null:
		return 0
	if _number == 0:
		_training.start_training()
		_load_current()
		if not _training.active:
			_feedback.text = _game.status.text
		return 0
	if _training.active and _number != int(_training.current_step()):
		_load_current()
		return 0
	if _number > Handbook.STEPS.size():
		hide()
		return -1
	var step: Dictionary = Handbook.STEPS[_number - 1]
	if _source.is_empty() and _index == _choice_count(step):
		if _training.active:
			_training.pause_training()
		hide()
		return -1
	if not _training.can_act(_number):
		hide()
		return _number if step.kind == "guide" else -1
	if _source.is_empty():
		if not _options.sources.is_empty():
			_source = _options.sources[_index]
			_index = 0
			_feedback.text = ""
			_render()
		return 0
	if _index == _options.targets.size():
		_source = {}
		_index = 0
		_feedback.text = ""
		_render()
		return 0
	var result := str(_training.perform(_number, _source.id, _options.targets[_index].id))
	if _training.active and _number != int(_training.current_step()):
		_load_current()
	elif _options != _training.options(_number):
		_load_page(_number)
	_feedback.text = result
	return 0
