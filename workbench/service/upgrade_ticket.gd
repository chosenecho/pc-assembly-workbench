extends RefCounted

const GPU_ID := "msi.rtx4070.gaming.x.trio.12g"

enum Stage { TRIAL, SIDE_REVIEW, HANDOFF, CLOSED }

var front_radiator: bool = false
var finished: bool:
	get: return _stage == Stage.CLOSED

var _catalog: RefCounted
var _trials: Dictionary = {}
var _stage := Stage.TRIAL


func _init(catalog: RefCounted) -> void:
	_catalog = catalog


func title() -> String:
	return "North 升级方案"


func description() -> String:
	if _stage in [Stage.HANDOFF, Stage.CLOSED]:
		var status := "已交付" if finished else "待交付"
		var margin := _mm(_trials[front_radiator].margin_mm)
		return "%s · 保留 RTX 4070，%s，纵向富余 %s。\n侧板 16 针供电线弯折空间待实物复查。" % [status, _layout(), margin]
	if _stage == Stage.SIDE_REVIEW:
		return "已选%s。合上玻璃侧板时，16 针供电线的弯折空间该如何登记？" % _layout()
	if _trials.is_empty():
		return "客户要保留这张 RTX 4070。当前无前置冷排，请试排两种布局。"
	return "%s · 已试 %d/2\n%s" % [_layout(), _trials.size(), _report(clearance())]


func choices() -> Array:
	var revise := {"id": &"revise", "label": "返回试排"}
	match _stage:
		Stage.CLOSED:
			return []
		Stage.HANDOFF:
			return [{"id": &"deliver", "label": "交付升级方案"}, revise]
		Stage.SIDE_REVIEW:
			return [
				{"id": &"record_pending", "label": "登记待实物复查"},
				{"id": &"claim_side_pass", "label": "按纵向余量登记通过"},
				revise,
			]
	var options := [
		{"id": &"try_front", "label": "试排前置 360 冷排"},
		{"id": &"try_open", "label": "试排无前置冷排"},
	]
	if not _trials.is_empty():
		options.append({"id": &"accept", "label": "选用当前布局"})
	return options


func act(id: StringName) -> String:
	if finished:
		return description()
	if _stage != Stage.TRIAL and id == &"revise":
		_stage = Stage.TRIAL
		return "已返回试排，两种布局可重新比较。"
	if _stage == Stage.SIDE_REVIEW:
		match id:
			&"record_pending":
				_stage = Stage.HANDOFF
				return "已记入实物复查项。请核对方案后交付。"
			&"claim_side_pass":
				return "纵向余量是显卡前端的空间。插头朝向玻璃侧板，弯线是否受压要用实物试合。"
		return "请先登记侧板的 16 针弯线检查。"
	if _stage == Stage.HANDOFF:
		if id != &"deliver":
			return "请交付当前方案，或返回试排。"
		if clearance() != _trials[front_radiator]:
			_stage = Stage.TRIAL
			return "目录尺寸有变，请重新试排当前布局。"
		_stage = Stage.CLOSED
		return description()
	match id:
		&"accept":
			return _accept_plan()
		&"try_open", &"try_front":
			front_radiator = id == &"try_front"
			var fit := clearance()
			_trials[front_radiator] = fit
			return "%s。%s" % [_layout(), _report(fit)]
	return "请选择工单上的操作。"


func hint() -> String:
	if finished:
		return "交付单已列出所选布局、纵向余量和侧板复查项。"
	if _stage == Stage.HANDOFF:
		return "核对保留的显卡、冷排位置和待复查项后，交付这份升级方案。"
	if _stage == Stage.SIDE_REVIEW:
		return "试排量的是显卡前端到机箱前框的距离。侧板压不压线，还要带上插头试合。"
	if not _trials.has(true):
		return "试放前置 360 冷排，读出这张卡的纵向余量。"
	if not _trials.has(false):
		return "撤下前置冷排，比较两次试排的限长。"
	return "选用有尺寸依据、显卡没有超长的布局。缺少尺寸时，先核对目录再试排。"


func _accept_plan() -> String:
	if _trials.size() < 2:
		return "先把两种布局各试一次，再选用方案。"
	var fit := clearance()
	if fit.status == "unknown":
		return _report(fit)
	if fit.status == "fail":
		return _report(fit) + "请换一种布局试排。"
	if fit != _trials[front_radiator]:
		return "目录尺寸有变，请重新试排当前布局。"
	_stage = Stage.SIDE_REVIEW
	return "已选%s。%s" % [_layout(), _report(fit)]


func clearance() -> Dictionary:
	if _catalog == null:
		return {"status": "unknown"}
	return _catalog.gpu_clearance(GPU_ID, front_radiator)


func _layout() -> String:
	return "前置 360 冷排" if front_radiator else "无前置冷排"


func _report(fit: Dictionary) -> String:
	if fit.status == "unknown":
		return "缺少显卡长度或机箱限长，纵向净空待核对。"
	var outcome := "富余" if fit.status == "pass" else "干涉"
	return "卡长 %s，限长 %s，纵向%s %s。" % [
		_mm(fit.actual_mm), _mm(fit.limit_mm), outcome, _mm(absf(fit.margin_mm)),
	]


func _mm(value: float) -> String:
	return String.num(value).trim_suffix(".0") + " mm"
