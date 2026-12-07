extends RefCounted
## The customer's repair machine keeps its progress independently of the assembly bench.
signal changed

const RepairTicket := preload("res://workbench/service/repair_ticket.gd")

var current: RepairTicket
var feedback := ""
var wiring: bool:
	get: return current != null and current.active

var _repair: RepairTicket
var _saved_feedback := ""
var _hints := {}
var _wrong_pins := 0
var _last_review := ""

func title() -> String:
	return "客户委托" if current == null else current.title()

func description() -> String:
	if current == null:
		return "选择维修工单，检查送修的样机。回到工作台后，本次游戏里可以继续维修。"
	var text := current.description()
	if current.finished:
		text += "\n本次：" + _review()
		if not _last_review.is_empty():
			text += "\n上次：" + _last_review
	return text

func choices() -> Array:
	if current == null:
		var label := "维修 · 按下开机键没有反应"
		if _repair != null:
			label += "（已交付）" if _repair.finished else "（继续）"
		return [{"id": &"repair", "label": label}, {"id": &"leave", "label": "返回装机工作台"}]
	var options := current.choices()
	if current.finished:
		options.append({"id": &"replay", "label": "再做一次"})
	else:
		options.append({"id": &"hint", "label": "查看线索"})
	options.append({"id": &"list", "label": "返回委托列表"})
	return options

func choose(id: StringName) -> void:
	if current == null:
		if id != &"repair":
			return
		if _repair == null:
			_repair = RepairTicket.new()
		current = _repair
		feedback = _saved_feedback
	elif id == &"list":
		open_hub()
		return
	elif id == &"replay" and current.finished:
		_last_review = _review()
		_repair = RepairTicket.new()
		current = _repair
		_hints.clear()
		_wrong_pins = 0
		feedback = ""
	elif id == &"hint" and not current.finished:
		feedback = current.hint()
		_hints[feedback] = true
	else:
		feedback = current.act(id)
	changed.emit()

func open_hub() -> void:
	if current != null:
		_saved_feedback = feedback
	current = null
	feedback = ""
	changed.emit()

func _review() -> String:
	var clues := _hints.size()
	var summary := "独立完成，未查看线索" if clues == 0 else "查看了 %d 条线索" % clues
	return summary + " · 错接 %d 次" % _wrong_pins

func front_io_task() -> Dictionary:
	if not wiring:
		return {}
	return current.front_io_task(_submit_front_io.bind(current))

func _submit_front_io(source: StringName, target: StringName, ticket: RepairTicket) -> String:
	if current != ticket or not wiring:
		return "请在工单的前面板接线台上操作。"
	var result := ticket.connect_front_io(source, target)
	if ticket.active:
		_wrong_pins += 1
	return result

func station_feedback(text: String) -> void:
	feedback = text
	changed.emit()
