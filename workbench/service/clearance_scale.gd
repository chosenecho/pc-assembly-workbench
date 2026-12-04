extends Control
## A shared millimetre axis keeps GPU and chassis lengths comparable across trials.

const HUD := preload("res://workbench/bench_display.gd")
const COLLISION := Color("ffab92")

var _fit := {}
var _front := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, 130)


func set_sample(fit: Dictionary, front: bool) -> void:
	_fit = fit
	_front = front
	accessibility_name = "%s，%s" % [_layout(), _result()]
	if _known():
		accessibility_name += "，显卡 %s 毫米，机箱限长 %s 毫米" % [_mm(_fit.actual_mm), _mm(_fit.limit_mm)]
	queue_redraw()


func _layout() -> String:
	return "前置 360 冷排" if _front else "无前置冷排"


func _known() -> bool:
	return _fit.get("status") in ["pass", "fail"] and _fit.has_all(["actual_mm", "limit_mm", "margin_mm"])


func _result() -> String:
	if not _known():
		return "净空未知"
	var margin: float = _fit.margin_mm
	return ("超限 %s mm" if margin < 0.0 else "富余 %s mm") % _mm(absf(margin))


func _mm(length: float) -> String:
	return String.num(length, 1).trim_suffix(".0")


func _draw() -> void:
	var font := get_theme_default_font()
	var inset := 11.0
	var result_color := HUD.MUTED if not _known() else (COLLISION if _fit.status == "fail" else HUD.MINT)
	draw_rect(Rect2(Vector2.ZERO, size), HUD.SURFACE)
	draw_string(font, Vector2(inset, 23), _layout(), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, HUD.PAPER)
	draw_string(font, Vector2(inset, 23), _result(), HORIZONTAL_ALIGNMENT_RIGHT, size.x - inset * 2, 15, result_color)
	var x0 := 54.0
	var width := maxf(size.x - x0 - 83.0, 20.0)
	var top := 47.0
	var bottom := 81.0
	draw_string(font, Vector2(inset, top + 5), "显卡", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HUD.PAPER)
	draw_string(font, Vector2(inset, bottom + 5), "限长", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HUD.PAPER)
	if not _known():
		for y: float in [top, bottom]:
			draw_dashed_line(Vector2(x0, y), Vector2(x0 + width, y), HUD.LINE, 2, 5)
		draw_string(font, Vector2(inset, 116), "缺少尺寸资料，余量待核对", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HUD.MUTED)
		return
	var actual: float = _fit.actual_mm
	var limit: float = _fit.limit_mm
	var axis := ceilf(maxf(400.0, maxf(actual, limit)) / 100.0) * 100.0
	var gpu_end := x0 + width * actual / axis
	var case_end := x0 + width * limit / axis
	for index in 5:
		var x := x0 + width * index / 4.0
		draw_line(Vector2(x, top - 9), Vector2(x, bottom + 18), HUD.LINE, 1)
		var tick := _mm(axis * index / 4.0)
		var tick_width := font.get_string_size(tick, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, Vector2(x - tick_width / 2, 117), tick, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HUD.MUTED)
	draw_rect(Rect2(x0, top - 5, gpu_end - x0, 10), HUD.AMBER)
	draw_rect(Rect2(x0, bottom - 5, case_end - x0, 10), HUD.MINT)
	if gpu_end > case_end:
		draw_rect(Rect2(case_end, top - 5, gpu_end - case_end, 10), COLLISION)
		var x := case_end + 3.0
		while x + 3.0 < gpu_end:
			draw_line(Vector2(x, top + 5), Vector2(x + 3.0, top - 5), HUD.INK, 1)
			x += 5.0
	draw_dashed_line(Vector2(case_end, top - 11), Vector2(case_end, bottom - 5), HUD.PAPER, 1, 3)
	for entry in [[top, actual], [bottom, limit]]:
		draw_string(font, Vector2(inset, float(entry[0]) + 5), _mm(entry[1]) + " mm", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 2 * inset, 14, HUD.PAPER)
