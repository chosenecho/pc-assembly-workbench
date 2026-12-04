extends RefCounted
## JFP1 power-switch connection shared by the handbook and the repair ticket.

const POWER_SOURCE := &"power_sw"
const POWER_TARGET := &"jfp1_power"
const POWER_OTHER_TARGETS := {
	&"jfp1_reset": "JFP1 复位开关针位",
	&"jfp1_led": "JFP1 电源指示灯针位",
}
const POWER_LOCATION := "主板底边 JFP1 · 核对 1 脚和缺针"
const POWER_CONNECTED := "POWER SW 已接到 JFP1 的开机开关两针。瞬时开关可双向接入。"


static func wrong_power_pin(target: StringName) -> String:
	return "选中的是%s。请把 POWER SW 接到本板 JFP1 的 PWR SW（第 6、8 针）。" % POWER_OTHER_TARGETS[target]
