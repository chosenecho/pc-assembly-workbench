extends RefCounted
## Sequence the existing exercises on the same bench. Only a pass emitted by
## the exercise started by this route advances it. No fixture or result writes.

const IDS: Array[StringName] = [&"cpu", &"dimm", &"screwdriver", &"chassis", &"back_cable"]
const LABELS := ["CPU 对位", "内存防呆", "电动螺丝刀", "空机箱翻面", "背线整理"]
const PREP := ("准备背线练习（无需装主板或显卡）：\n"
	+ "1. 翻回主板面朝上，放稳机箱，装入电源。\n"
	+ "2. 按 4 看机箱后部，依次拧紧电源第 2、4、1 颗固定螺丝。第 3 颗先留；按 X 放下电批。\n"
	+ "3. 搬起机箱，翻至背线面朝上；降低后放稳。按 4 拧紧现在易接近的第 3 颗，再按 X 放下电批。\n"
	+ "4. 保持交流线拔下、背线侧板打开，检查 24 针和 12VHPWR 的电源端已扣紧，两条线都在原孔。")
const EXIT_WARNING := "退出会清除本轮进度，但保留工作台现状。已落座的 CPU 无法在同一工作台重做对位。"

var active := false
var completed := false
var current_index := 0
var _game: Node3D
var _owned: RefCounted
var _checking: RefCounted


func _init(game: Node3D) -> void:
	_game = game


func current_id() -> StringName:
	return IDS[current_index] if current_index < IDS.size() else &""


func running() -> bool:
	return active and _owned != null and _owned.active


func permits(practice: RefCounted) -> bool:
	return not active or practice == _owned or practice == _checking


func is_modal_pause(practice: RefCounted) -> bool:
	# F6/F7 menus block bench input. A brief visit must not discard an
	# in-flight exercise, e.g. a seated CPU awaiting its final lever lock.
	return running() and practice == _owned and (
		not _game.is_assessment_active() and not _game.manual_training.active
		and not _game.service_desk.wiring and not _game.manual_training.free_wiring_open
		and (_game.assessment_panel.opened() or _game.service_panel.opened())
	)


func _exercise(index: int) -> RefCounted:
	return _game.desktop_practices()[index]


func start_issue() -> String:
	if completed:
		return "本轮路线已经完成。"
	# Lessons 1-4 are compatible on a fresh bench. Lesson 5 deliberately
	# has different hardware prerequisites, to be prepared after the flip.
	for index in IDS.size() - 1:
		var issue: String = _exercise(index).start_issue()
		if not issue.is_empty():
			return "%s：%s" % [LABELS[index], issue]
	return ""


func begin() -> bool:
	if active or completed or not start_issue().is_empty():
		return false
	active = true
	current_index = 0
	return true


func current_issue() -> String:
	if completed:
		return ""
	if not active:
		return start_issue()
	if running():
		return ""
	var practice := _exercise(current_index)
	_checking = practice
	var issue: String = practice.start_issue()
	_checking = null
	return issue


func start_current() -> bool:
	if not active or current_index >= IDS.size() or running() or not current_issue().is_empty():
		return false
	_owned = _exercise(current_index)
	if _owned.start():
		return true
	_owned = null
	return false


func refresh() -> void:
	if _owned != null and not _owned.active:
		_owned = null


func cancel() -> void:
	if _owned != null:
		_owned.cancel()
	_owned = null
	_checking = null
	active = false
	completed = false
	current_index = 0


func note_passed(index: int) -> void:
	if not active or index != current_index or _owned == null or _owned != _exercise(index) or not _owned.completed:
		return
	_owned = null
	current_index += 1
	if current_index == IDS.size():
		completed = true
		active = false
		_game.status.text = "五项微练习都已完成。工作台保留当前装配，按 F5 查看进度。"
	else:
		_game.status.text += " 按 F5 继续路线。"


func snapshot() -> Dictionary:
	var lines := PackedStringArray()
	for index in IDS.size():
		var state := "完成" if index < current_index else ("当前" if active and index == current_index else "待练")
		lines.append("%d. %s   %s" % [index + 1, LABELS[index], state])
	var prep := ""
	if active and current_id() == &"back_cable" and not running():
		prep = PREP
	return {
		"active": active,
		"completed": completed,
		"running": running(),
		"completed_count": current_index,
		"current_id": current_id(),
		"steps": "\n".join(lines),
		"issue": current_issue(),
		"prep": prep,
		"exit_warning": EXIT_WARNING if active else "",
	}
