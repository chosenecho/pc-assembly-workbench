extends RefCounted
## One assembled service machine, independent of the player's own build.

const FrontIOWiring := preload("res://workbench/front_io_wiring.gd")
const LABELS := {
	&"press": "按机箱电源键", &"inspect_power": "检查外部供电", &"inspect_harness": "查看前面板线束",
	&"switch_off": "把电源拨到 O 档", &"unplug": "拔下交流线", &"wire": "进入前面板接线台",
	&"back": "返回维修工单", &"plug_in": "插回交流线", &"switch_on": "把电源拨到 I 档", &"deliver": "交还样机",
}

var active := false
var finished := false
var powered := false
var _reproduced := false
var _supply_inspected := false
var _harness_inspected := false
var _cord_in := true
var _switch_on := true
var _power_button_connected := false


func title() -> String:
	return "维修工单 · 按电源键无反应"


func description() -> String:
	if finished:
		return "已交付。POWER SW 接回 JFP1 后，用机箱电源键复验，自检通过。"
	var lines := PackedStringArray(["送修时按机箱电源键没有反应。"])
	lines.append("风扇运转，显示器显示自检通过。" if powered else "风扇停转，显示器无信号。")
	if _supply_inspected:
		lines.append(_supply_report())
	if _harness_inspected:
		lines.append(_harness_report())
	return "\n".join(lines)


func _supply_report() -> String:
	return "交流线%s，电源开关在 %s 档。" % ["已插牢" if _cord_in else "已拔下", "I" if _switch_on else "O"]


func _harness_report() -> String:
	return "POWER SW 已接到 JFP1。" if _power_button_connected else "POWER SW 线头悬空，JFP1 的开机针位空着。"


func _action_ids() -> Array:
	if finished:
		return []
	if powered:
		return [&"deliver"]
	if active:
		return [&"back"]
	if not _reproduced:
		return [&"press"]
	if not _supply_inspected or not _harness_inspected:
		var inspections := []
		if not _supply_inspected:
			inspections.append(&"inspect_power")
		if not _harness_inspected:
			inspections.append(&"inspect_harness")
		inspections.append(&"press")
		return inspections
	if _power_button_connected:
		if not _cord_in:
			return [&"plug_in", &"press"]
		if not _switch_on:
			return [&"switch_on", &"press"]
		return [&"press"]
	if _switch_on:
		return [&"switch_off", &"press"]
	if _cord_in:
		return [&"unplug", &"press"]
	return [&"wire", &"press"]


func choices() -> Array:
	var result := []
	for id: StringName in _action_ids():
		result.append({"id": id, "label": LABELS[id]})
	return result


func act(id: StringName) -> String:
	if id not in _action_ids():
		if id == &"wire" and not _power_button_connected and (_switch_on or _cord_in):
			return "接线前须断电。先拨到 O 档，再拔下交流线。"
		return hint()
	match id:
		&"press":
			if not _cord_in:
				return "交流线已拔下，按键后风扇仍然停转。"
			if not _switch_on:
				return "电源开关在 O 档，按键后显示器仍然无信号。"
			if _power_button_connected:
				powered = true
				return "按下机箱电源键，风扇开始转动。屏幕亮起，模拟自检通过。"
			_reproduced = true
			return "按下电源键，风扇没有转动，显示器仍然无信号。"
		&"inspect_power":
			_supply_inspected = true
			return _supply_report() + "插座指示灯亮着。"
		&"inspect_harness":
			_harness_inspected = true
			return _harness_report()
		&"switch_off":
			_switch_on = false
			return _supply_report()
		&"unplug":
			_cord_in = false
			return _supply_report()
		&"plug_in":
			_cord_in = true
			return _supply_report()
		&"switch_on":
			_switch_on = true
			return _supply_report() + "样机已待机，可以按机箱电源键复验。"
		&"deliver":
			finished = true
			return description()
		&"wire":
			active = true
			return hint()
		&"back":
			active = false
			return "回到工单。" + _supply_report()
	return hint()


func hint() -> String:
	if finished:
		return "维修工单已交付。"
	if powered:
		return "风扇和屏幕均已响应，可以交还样机。"
	if active:
		return "拿起 POWER SW 线头，对照主板丝印选择开机开关的两针。"
	if not _reproduced:
		return "按机箱电源键，观察风扇和显示器。"
	if not _supply_inspected:
		return "看插座、交流线和电源背面的拨动开关。"
	if not _harness_inspected:
		return "沿机箱按钮的细线找到主板底边的线头。"
	if _power_button_connected:
		if not _cord_in:
			return "插回电源背面的交流线。"
		if not _switch_on:
			return "把电源拨回 I 档，恢复待机供电。"
		return "再按一次机箱电源键，观察风扇和屏幕。"
	return "接线前须断电。先拨到 O 档，再拔下交流线。" if _switch_on or _cord_in else "进入前面板接线台。"


func front_io_task(submit: Callable) -> Dictionary:
	if not active:
		return {}
	return {
		"location": FrontIOWiring.POWER_LOCATION,
		"sources": [FrontIOWiring.POWER_SOURCE],
		"targets": [FrontIOWiring.POWER_TARGET] + FrontIOWiring.POWER_OTHER_TARGETS.keys(),
		"placements": {},
		"submit": submit,
	}


func connect_front_io(source: StringName, target: StringName) -> String:
	if not active:
		return "请在工单的前面板接线台上操作。"
	if source != FrontIOWiring.POWER_SOURCE:
		return "未找到选中的物件或位置。请从本工位重新选择。"
	if target in FrontIOWiring.POWER_OTHER_TARGETS:
		return FrontIOWiring.wrong_power_pin(target)
	if target != FrontIOWiring.POWER_TARGET:
		return "未找到选中的物件或位置。请从本工位重新选择。"
	_power_button_connected = true
	active = false
	return FrontIOWiring.POWER_CONNECTED
