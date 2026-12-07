extends RefCounted
## Equilibrium readings for this platform at idle in firmware. Temperatures and
## fan speeds are simulated, while device identity and wiring come from the bench.

const FRONT_FANS := [&"fan_front_top", &"fan_front_bottom"]
const CPU_HOT_C := 80
const SSD_HOT_C := 70


static func fan_speeds(game: Node3D) -> Dictionary:
	var rpm := {&"cpu_fan": 0, &"rear_fan": 0, &"fan_front_top": 0, &"fan_front_bottom": 0}
	if not game.powered or not game.installed.has(&"board"):
		return rpm
	if game.installed.has(&"cooler") and not game.cooler_fan_removed and game.connected.has(&"cpu_fan"):
		rpm[&"cpu_fan"] = 820 if game.precision.controls.paste_applied else 1500
	if game.installed.has(&"fan") and game.connected.has(&"rear_fan"):
		rpm[&"rear_fan"] = 760
	for fan: StringName in FRONT_FANS:
		if game.manual_training.procedures.placed_target(48, fan) in [&"sys_fan2", &"sys_fan3"]:
			rpm[fan] = 680
	return rpm


static func sample(game: Node3D) -> Dictionary:
	var rpm := fan_speeds(game)
	var slots := PackedStringArray()
	var memory_gb := 0
	for id: StringName in [&"ram_a", &"ram_b"]:
		if game.dimm_recognized(id):
			var module: Dictionary = game.catalog.definition(game.parts[id].definition)
			memory_gb += int(module.kit.module_capacity_gb)
			slots.append(game.parts[id].socket)
	var cpu := ""
	if game.installed.has(&"cpu") and not game.cpu_latch_open:
		cpu = game.catalog.definition(game.parts[&"cpu"].definition).model
	var ssd := ""
	if game.ssd_recognized():
		ssd = game.catalog.definition(game.parts[&"ssd"].definition).model
	var cpu_c := 0
	var ssd_c := 0
	var controls: Node3D = game.precision.controls
	if game.powered and not cpu.is_empty():
		cpu_c = 40
		if not controls.paste_applied:
			cpu_c += 48 - controls.filled_sites.size()
		if game.get("cooler_base_guard_removed") == false and game.installed.has(&"cooler"):
			cpu_c += 28
		if rpm[&"cpu_fan"] == 0:
			cpu_c += 51 if game.cooler_fan_removed else 43
		if not game.installed.has(&"cooler"):
			cpu_c = 95
		cpu_c = mini(cpu_c, 95)
	if game.powered and not ssd.is_empty():
		ssd_c = 37
		if not controls.shield_replaced:
			ssd_c = 74
		elif not controls.m2_cover.liner_peeled:
			ssd_c = 81
	var headers := {}
	for fan: StringName in FRONT_FANS:
		headers[fan] = game.manual_training.procedures.placed_target(48, fan)
	return {
		"cpu": cpu, "memory_gb": memory_gb, "memory_slots": slots, "ssd": ssd,
		"cpu_c": cpu_c, "ssd_c": ssd_c, "cpu_hot": cpu_c >= CPU_HOT_C, "ssd_hot": ssd_c >= SSD_HOT_C,
		"fan_rpm": rpm, "front_headers": headers,
	}


static func _device(model: String, degrees: int, hot: bool) -> String:
	if model.is_empty():
		return "未识别"
	return "%s · %d °C%s" % [model, degrees, " 高温" if hot else ""]


static func readout(values: Dictionary) -> String:
	var rpm: Dictionary = values.fan_rpm
	var lines := PackedStringArray([
		"CPU · " + _device(values.cpu, values.cpu_c, values.cpu_hot),
		"内存 %d GB · %s" % [values.memory_gb, " + ".join(values.memory_slots)],
		"M.2_1 · " + _device(values.ssd, values.ssd_c, values.ssd_hot),
		"CPU_FAN1  %d RPM     SYS_FAN1 后置  %d RPM" % [rpm[&"cpu_fan"], rpm[&"rear_fan"]],
	])
	var front := PackedStringArray()
	for fan: StringName in FRONT_FANS:
		var header := String(values.front_headers[fan]).to_upper()
		front.append("%s%s  %d RPM" % ["前上" if fan == &"fan_front_top" else "前下", " " + header if not header.is_empty() else "", rpm[fan]])
	lines.append("     ".join(front))
	return "\n".join(lines)
