extends RefCounted

const PATH := "res://catalog/hardware-samples.json"
const CASE_ID := "fractal.north.tgd.black"

var definitions: Dictionary = {}
var error_text := ""


func load_catalog() -> bool:
	definitions.clear()
	error_text = ""
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(PATH)) != OK or not parser.data is Dictionary:
		error_text = "硬件目录读取失败：%s" % parser.get_error_message()
		return false
	var records: Variant = parser.data.get("hardware")
	if not records is Array or records.is_empty():
		error_text = "硬件目录没有可加载的定义。"
		return false
	for record in records:
		if not record is Dictionary or not record.get("id") is String or definitions.has(record.id):
			error_text = "硬件目录中存在无效或重复的零件 ID。"
			definitions.clear()
			return false
		definitions[record.id] = record
	return true


func definition(id: String) -> Dictionary:
	return definitions.get(id, {})


func port(id: String, port_id: String) -> Dictionary:
	for entry in definition(id).get("ports", []):
		if entry.id == port_id:
			return entry
	return {}


func gpu_clearance(gpu_id: String, front_360: bool) -> Dictionary:
	var rule_id := "gpu_length_front_360" if front_360 else "gpu_length_baseline"
	var length_mm: float = definition(gpu_id).get("dimensions_mm", {}).get("length", -1.0)
	for constraint in definition(CASE_ID).get("constraints", []):
		if constraint.id == rule_id:
			return compare_length(length_mm, constraint.get("limit_mm", -1.0))
	return {"status": "unknown"}


func psu_clearance(psu_id: String) -> Dictionary:
	var depth: float = definition(psu_id).get("dimensions_mm", {}).get("depth", -1.0)
	for constraint in definition(CASE_ID).get("constraints", []):
		if constraint.id == "psu_depth_two_trays":
			return compare_length(depth, constraint.get("limit_mm", -1.0))
	return {"status": "unknown"}


func cooler_clearance(cooler_id: String) -> Dictionary:
	var height: float = definition(cooler_id).get("dimensions_mm", {}).get("height", -1.0)
	var limit: float = definition(CASE_ID).get("geometry", {}).get("cpu_cooler_height_limit_mm", -1.0)
	return compare_length(height, limit)


func compare_length(actual: float, limit: float) -> Dictionary:
	if actual < 0.0 or limit < 0.0:
		return {"status": "unknown"}
	return {"status": "pass" if actual <= limit else "fail", "actual_mm": actual, "limit_mm": limit, "margin_mm": limit - actual}


func matches_power_cable(cable_id: String, psu_id: String, connector: String) -> bool:
	var cable := definition(cable_id)
	if not psu_id in cable.get("declared_for", []):
		return false
	for end in cable.get("connector_ends", []):
		if end.id != "psu_end" and end.get("connector") == connector:
			return true
	return false


func installation_issue(part_id: String, board_id: String) -> String:
	var part := definition(part_id)
	var board := definition(board_id)
	match part.category:
		"motherboard":
			if not part.form_factor in definition(CASE_ID).mounting.motherboard_form_factors:
				return "机箱托盘不支持此主板板型。"
		"cpu":
			if part.socket != board.socket or not board.chipset in part.supported_chipsets:
				return "CPU 插座或芯片组规格不匹配。"
		"memory_kit":
			if part.technology != board.memory.technology or part.form_factor != board.memory.module_type:
				return "内存代际或模组类型不匹配。"
			if board.memory.non_ecc and part.system_ecc:
				return "此主板需要非系统级 ECC 模组。"
		"nvme_ssd":
			var slot := port(board_id, "M.2_1")
			if not part.form_factor.get_slice(" ", 1) in slot.get("sizes", []) or part.bus.family != slot.get("protocol"):
				return "M.2_1 的盘长或总线规格不匹配。"
		"air_cooler":
			if not board.socket in part.supported_sockets:
				return "散热器扣具与 CPU 插座不匹配。"
		"graphics_card":
			if port(part_id, "pcie_edge").get("connector") != port(board_id, "PCI_E1").get("connector"):
				return "显卡与主 PCIe 插槽机械规格不匹配。"
		"power_supply":
			if definition(CASE_ID).mounting.psu_form_factor != part.form_factor:
				return "机箱电源仓与电源板型不匹配。"
	return ""
