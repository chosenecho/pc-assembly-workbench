extends RefCounted
## Each customer machine is independent of the player's assembly bench.
signal changed

const RepairTicket := preload("res://workbench/service/repair_ticket.gd")
const UpgradeTicket := preload("res://workbench/service/upgrade_ticket.gd")
const NAMES := {&"repair": "维修 · 按下开机键没有反应", &"upgrade": "升级 · 保留现有长显卡"}

var catalog: RefCounted
var kind: StringName = &""
var current: RefCounted
var feedback := ""
var wiring: bool:
	get: return kind == &"repair" and current.active

var _tickets := {}
var _notes := {}
var _hints := {}
var _wrong_pins := 0
var _last_review := {}

func _init(hardware: RefCounted) -> void:
	catalog = hardware

func title() -> String:
	return "客户委托" if current == null else current.title()

func description() -> String:
	if current == null:
		return "选一张委托，检查客户的机器。返回列表后，本次游戏会保留两张工单的进度。"
	var text: String = current.description()
	if current.finished:
		text += "\n本次：" + _review()
		if _last_review.has(kind):
			text += "\n上次：" + str(_last_review[kind])
	return text

func choices() -> Array:
	var options: Array = []
	if current == null:
		for id: StringName in NAMES:
			var label: String = NAMES[id]
			if _tickets.has(id):
				label += "（已交付）" if _tickets[id].finished else "（继续）"
			options.append({"id": id, "label": label})
		options.append({"id": &"leave", "label": "返回装机工作台"})
		return options
	options = current.choices().duplicate()
	if current.finished:
		options.append({"id": &"replay", "label": "再做一次"})
	else:
		options.append({"id": &"hint", "label": "查看线索"})
	options.append({"id": &"list", "label": "返回委托列表"})
	return options

func choose(id: StringName) -> void:
	if current == null:
		if not NAMES.has(id):
			return
		kind = id
		if not _tickets.has(id):
			_start_ticket()
		current = _tickets[id]
		feedback = _notes[id]
	elif id == &"list":
		open_hub()
		return
	elif id == &"replay" and current.finished:
		_last_review[kind] = _review()
		_start_ticket()
		current = _tickets[kind]
		feedback = ""
	elif id == &"hint" and not current.finished:
		var clue: String = current.hint()
		_hints[kind][clue] = true
		feedback = clue
	else:
		feedback = current.act(id)
	changed.emit()

func open_hub() -> void:
	if current != null:
		_notes[kind] = feedback
	kind = &""
	current = null
	feedback = ""
	changed.emit()

func _start_ticket() -> void:
	if kind == &"repair":
		_tickets[kind] = RepairTicket.new()
		_wrong_pins = 0
	else:
		_tickets[kind] = UpgradeTicket.new(catalog)
	_hints[kind] = {}
	_notes[kind] = ""

func _review() -> String:
	var clues: int = _hints[kind].size()
	var summary := "独立完成，未查看线索" if clues == 0 else "查看了 %d 条线索" % clues
	if kind == &"repair":
		summary += " · 错接 %d 次" % _wrong_pins
	return summary

func front_io_task() -> Dictionary:
	if not wiring:
		return {}
	return current.front_io_task(_submit_front_io.bind(current))

func _submit_front_io(source: StringName, target: StringName, ticket: RefCounted) -> String:
	if current != ticket or not wiring:
		return "请在工单的前面板接线台上操作。"
	var result: String = ticket.connect_front_io(source, target)
	if ticket.active:
		_wrong_pins += 1
	return result

func station_feedback(text: String) -> void:
	feedback = text
	changed.emit()
