extends CanvasLayer

const PartModel := preload("res://catalog/catalog_part_model.gd")
const INDEX_PATH := "res://hardware-catalog/model-index.json"
const PAGE_SIZE := 48
const CATEGORIES := {
	"case": "机箱", "case-accessory": "机箱配件", "case-fan": "机箱风扇",
	"case_fan": "机箱风扇", "cpu": "处理器", "cpu-cooler": "散热器",
	"cpu_cooler_air": "散热器", "cpu_cooler_liquid": "散热器",
	"external-hard-drive": "移动硬盘", "fan-controller": "风扇控制器",
	"headphones": "耳机", "internal-hard-drive": "硬盘与 SSD",
	"ssd_nvme": "硬盘与 SSD", "ssd_sata": "硬盘与 SSD", "hdd": "硬盘与 SSD",
	"keyboard": "键盘", "memory": "内存", "memory_ddr4": "内存", "memory_ddr5": "内存",
	"monitor": "显示器", "motherboard": "主板", "mouse": "鼠标", "accessory_mouse": "鼠标",
	"optical-drive": "光驱", "optical_drive": "光驱", "power-supply": "电源", "psu": "电源",
	"sound-card": "声卡", "sound_card": "声卡", "speakers": "音箱",
	"thermal-paste": "导热硅脂", "ups": "UPS", "video-card": "显卡", "gpu": "显卡",
	"oem_gpu_option": "显卡", "webcam": "摄像头", "wired-network-card": "网卡",
	"wireless-network-card": "网卡", "network_adapter": "网卡",
}
const SOURCES := {
	"pcpp": "零售目录", "docyx": "配件目录", "gpu_family_register": "型号资料",
	"amd_cpu": "AMD 官方规格", "amd_gpu": "AMD 官方规格", "intel_ark_mirror": "Intel 规格镜像",
	"gpu_specs": "显卡规格参考", "nvidia_cited": "NVIDIA 资料",
	"manufacturer_supplement": "厂商补录", "fit_details": "装配规格",
	"oem_gpu_details": "地区与 OEM 资料", "workstation_details": "工作站资料",
	"vendor_detail_register": "厂商实物样本",
}

signal closed

var preview_builder: Callable
var entries: Array = []
var search_texts := PackedStringArray()
var filtered := PackedInt32Array()
var page := 0
var index_loaded := false
var loader: Thread
var search: LineEdit
var category: OptionButton
var quality: OptionButton
var item_list: ItemList
var result_label: Label
var page_label: Label
var previous: Button
var next: Button
var heading: Label
var origin: Label
var dimensions: Label
var source_button: Button
var image_button: Button
var debounce: Timer
var stage: SubViewport
var orbit: Node3D
var turntable: Node3D
var preview_camera: Camera3D
var model: Node3D
var floor_mesh: MeshInstance3D
var source_url := ""
var image_url := ""
var dragging := false
var yaw := 0.75
var pitch := -0.46
var distance := 1.72


func _ready() -> void:
	layer = 8
	build_interface()
	hide()
	set_process(false)


func open() -> void:
	show()
	stage.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	search.grab_focus()
	if index_loaded or loader != null:
		return
	result_label.text = "正在读取硬件目录…"
	loader = Thread.new()
	var error := loader.start(read_index)
	if error != OK:
		loader = null
		result_label.text = "硬件目录读取任务启动失败"
		return
	set_process(true)


func close() -> void:
	dragging = false
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hide()
	closed.emit()


func _exit_tree() -> void:
	if loader != null and loader.is_started():
		loader.wait_to_finish()


func _process(_delta: float) -> void:
	if loader.is_alive():
		return
	var result: Dictionary = loader.wait_to_finish()
	loader = null
	set_process(false)
	if result.has("error"):
		result_label.text = result.error
		return
	entries = result.entries
	search_texts = result.search_texts
	var labels: Array = result.categories.keys()
	labels.sort()
	for label in labels:
		category.add_item(label)
	index_loaded = true
	apply_filters()


func read_index() -> Dictionary:
	var file := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if file == null:
		return {"error": "未找到建模目录。请运行 export_model_catalog.py 生成。"}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {"error": "建模目录格式有误，请重新导出。"}
	var index: Variant = parser.data
	if not index is Dictionary or index.get("version") != 1 or not index.get("entries") is Array:
		return {"error": "建模目录版本不匹配。"}
	var records: Array = index.entries
	var terms := PackedStringArray()
	var labels := {}
	terms.resize(records.size())
	for i in records.size():
		var entry: Dictionary = records[i]
		var label := category_name(entry.category)
		labels[label] = true
		var features: Dictionary = entry.features
		var product_path := str(entry.url).replace("-", " ") if entry.url is String else ""
		terms[i] = ("%s %s %s %s %s %s %s %s %s" % [entry.name, entry.vendor, entry.id, entry.category, entry.variant, label, features.get("mpn", ""), features.get("product_detail", ""), product_path]).to_lower()
	return {"entries": records, "search_texts": terms, "categories": labels}


func category_name(key: String) -> String:
	return CATEGORIES.get(key, key)


func build_interface() -> void:
	var overlay := PanelContainer.new()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.theme = library_theme()
	overlay.add_theme_stylebox_override("panel", surface("10181e", "10181e", 0, 20))
	var layout := VBoxContainer.new()
	overlay.add_child(layout)
	layout.add_theme_constant_override("separation", 12)
	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := label(header, "硬件模型库", 25)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button(header, "返回工作台 · Esc", close)
	var browser := HBoxContainer.new()
	layout.add_child(browser)
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browser.add_theme_constant_override("separation", 12)
	build_sidebar(browser)
	build_preview(browser)


func build_sidebar(parent: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 300
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 0.43
	parent.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_theme_constant_override("separation", 7)
	search = LineEdit.new()
	search.placeholder_text = "搜索型号、厂商或编号"
	search.clear_button_enabled = true
	column.add_child(search)
	var filters := HBoxContainer.new()
	column.add_child(filters)
	category = OptionButton.new()
	category.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	category.add_item("全部类别")
	filters.add_child(category)
	quality = OptionButton.new()
	quality.add_item("全部尺寸")
	quality.add_item("含已知尺寸")
	quality.add_item("三轴已知")
	filters.add_child(quality)
	result_label = label(column, "", 13, Color("a3b2ba"))
	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.allow_reselect = true
	column.add_child(item_list)
	item_list.item_selected.connect(select_row)
	var pager := HBoxContainer.new()
	column.add_child(pager)
	previous = button(pager, "‹ 上一页", change_page.bind(-1))
	page_label = label(pager, "", 14, Color("a3b2ba"))
	page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next = button(pager, "下一页 ›", change_page.bind(1))
	debounce = Timer.new()
	debounce.one_shot = true
	debounce.wait_time = 0.18
	add_child(debounce)
	debounce.timeout.connect(apply_filters)
	search.text_changed.connect(func(_text: String) -> void: debounce.start())
	search.text_submitted.connect(func(_text: String) -> void: apply_filters())
	category.item_selected.connect(func(_index: int) -> void: apply_filters())
	quality.item_selected.connect(func(_index: int) -> void: apply_filters())


func build_preview(parent: HBoxContainer) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	parent.add_child(column)
	var preview_panel := PanelContainer.new()
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.add_theme_stylebox_override("panel", surface("111b23", "344752", 7, 1))
	column.add_child(preview_panel)
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	holder.focus_mode = Control.FOCUS_ALL
	holder.tooltip_text = "拖动旋转、滚轮缩放。聚焦后也可用方向键和加减键。"
	preview_panel.add_child(holder)
	holder.gui_input.connect(preview_input)
	stage = SubViewport.new()
	stage.own_world_3d = true
	stage.gui_disable_input = true
	stage.msaa_3d = Viewport.MSAA_2X
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	holder.add_child(stage)
	build_stage()
	var actions := HBoxContainer.new()
	column.add_child(actions)
	var hint := label(actions, "拖动旋转 · 滚轮缩放", 13, Color("a3b2ba"))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button(actions, "复位视角", reset_view)
	var details := PanelContainer.new()
	column.add_child(details)
	var info := VBoxContainer.new()
	details.add_child(info)
	heading = label(info, "选择硬件查看模型", 21)
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	origin = label(info, "", 14, Color("a3b2ba"))
	origin.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	dimensions = label(info, "", 14, Color("ecd09d"))
	dimensions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var links := HBoxContainer.new()
	info.add_child(links)
	source_button = button(links, "查看规格来源", func() -> void: open_link(source_url))
	image_button = button(links, "查看参考图片", func() -> void: open_link(image_url))
	source_button.disabled = true
	image_button.disabled = true


func apply_filters() -> void:
	if not index_loaded:
		return
	debounce.stop()
	var tokens := search.text.strip_edges().to_lower().split(" ", false)
	var label_filter := category.get_item_text(category.selected) if category.selected > 0 else ""
	filtered.clear()
	for index in entries.size():
		var entry: Dictionary = entries[index]
		if not label_filter.is_empty() and category_name(entry.category) != label_filter:
			continue
		if quality.selected > 0 and entry.estimated.size() > (2 if quality.selected == 1 else 0):
			continue
		var matches := true
		for token in tokens:
			if not search_texts[index].contains(token):
				matches = false
				break
		if matches:
			filtered.append(index)
	page = 0
	show_page()


func change_page(step: int) -> void:
	page = clampi(page + step, 0, page_count() - 1)
	show_page()


func page_count() -> int:
	return maxi(1, ceili(float(filtered.size()) / PAGE_SIZE))


func show_page() -> void:
	item_list.clear()
	var first := page * PAGE_SIZE
	for i in range(first, mini(first + PAGE_SIZE, filtered.size())):
		var entry: Dictionary = entries[filtered[i]]
		var display_name := entry_title(entry)
		var row := item_list.add_item(display_name)
		item_list.set_item_tooltip(row, "%s\n%s" % [display_name, entry.id])
	result_label.text = "%s 条结果 · 目录 %s 条" % [filtered.size(), entries.size()]
	page_label.text = "%s / %s" % [page + 1, page_count()]
	previous.disabled = page == 0
	next.disabled = page + 1 >= page_count()
	if item_list.item_count > 0:
		item_list.select(0)
		item_list.ensure_current_is_visible()
		select_row(0)
	else:
		clear_preview()
		heading.text = "没有匹配的硬件"
		origin.text = ""
		dimensions.text = ""
		source_button.disabled = true
		image_button.disabled = true


func entry_title(entry: Dictionary) -> String:
	var detail: String = entry.features.get("product_detail", "")
	return entry.name if detail.is_empty() else "%s · %s" % [entry.name, detail]


func select_row(row: int) -> void:
	var entry: Dictionary = entries[filtered[page * PAGE_SIZE + row]]
	heading.text = entry_title(entry)
	heading.tooltip_text = heading.text
	var series := str(entry.variant)
	var source_type: String = str(entry.id).get_slice(":", 0)
	var summary := PackedStringArray([category_name(entry.category)])
	if not series.is_empty():
		summary.append(series)
	if entry.vendor is String and not entry.vendor.is_empty():
		summary.append(entry.vendor)
	summary.append(SOURCES.get(source_type, str(entry.source)))
	summary.append("工作台精细模型" if show_model(entry) else "参数化模型")
	origin.text = "  /  ".join(summary)
	origin.tooltip_text = origin.text
	var sizes: Array = entry.size_mm
	var axes := PackedStringArray(["X", "Y", "Z"])
	var values := PackedStringArray()
	for i in axes.size():
		var axis := axes[i]
		var estimate := " 估" if axis in entry.estimated else ""
		values.append("%s %.2f%s" % [axis, sizes[i], estimate])
	dimensions.text = "目录尺寸  " + "  ·  ".join(values) + " mm"
	dimensions.tooltip_text = "X 横向 · Y 竖向 · Z 深度。标记为「估」的轴使用模板尺寸。"
	source_url = str(entry.url)
	image_url = str(entry.image)
	source_button.disabled = not is_web_url(source_url)
	image_button.disabled = not is_web_url(image_url)


func is_web_url(url: String) -> bool:
	return url.begins_with("https://") or url.begins_with("http://")


func open_link(url: String) -> void:
	if is_web_url(url):
		OS.shell_open(url)


func build_stage() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("15232c")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("b6cdd9")
	environment.ambient_light_energy = 0.75
	world.environment = environment
	stage.add_child(world)
	stage_light(Vector3(-55, -35, 0), Color("fff2dc"), 1.15)
	stage_light(Vector3(-27, 145, 0), Color("94ceff"), 0.83)
	turntable = Node3D.new()
	stage.add_child(turntable)
	floor_mesh = MeshInstance3D.new()
	var ground := PlaneMesh.new()
	ground.size = Vector2(40, 40)
	floor_mesh.mesh = ground
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color("172630")
	ground_material.roughness = 1.0
	floor_mesh.material_override = ground_material
	stage.add_child(floor_mesh)
	var grid := MeshInstance3D.new()
	var lines := ImmediateMesh.new()
	var line_material := StandardMaterial3D.new()
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.albedo_color = Color("29404c")
	lines.surface_begin(Mesh.PRIMITIVE_LINES, line_material)
	for i in range(-10, 11):
		var step := float(i) * 0.15
		lines.surface_add_vertex(Vector3(-1.5, 0.001, step))
		lines.surface_add_vertex(Vector3(1.5, 0.001, step))
		lines.surface_add_vertex(Vector3(step, 0.001, -1.5))
		lines.surface_add_vertex(Vector3(step, 0.001, 1.5))
	lines.surface_end()
	grid.mesh = lines
	floor_mesh.add_child(grid)
	orbit = Node3D.new()
	stage.add_child(orbit)
	preview_camera = Camera3D.new()
	preview_camera.fov = 38.0
	preview_camera.near = 0.02
	orbit.add_child(preview_camera)
	preview_camera.make_current()
	reset_view()


func stage_light(angles: Vector3, color: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = color
	light.light_energy = energy
	stage.add_child(light)


func clear_preview() -> void:
	if model != null:
		turntable.remove_child(model)
		model.queue_free()
		model = null


func show_model(entry: Dictionary) -> bool:
	clear_preview()
	model = preview_builder.call(entry, turntable) if preview_builder.is_valid() else null
	var detailed := model != null
	if not detailed:
		model = PartModel.build(entry)
		turntable.add_child(model)
	var bounds := mesh_bounds(model)
	var extent := maxf(bounds.size.length(), 0.001)
	turntable.scale = Vector3.ONE / extent
	model.position = -bounds.get_center()
	floor_mesh.position.y = -bounds.size.y / (2.0 * extent) - 0.024
	reset_view()
	return detailed


func mesh_bounds(node: Node3D, parent_transform := Transform3D.IDENTITY) -> AABB:
	var relative := parent_transform * node.transform
	var merged := AABB()
	if node is MeshInstance3D and node.mesh != null:
		merged = relative * node.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var child_bounds := mesh_bounds(child, relative)
			if child_bounds.has_surface():
				merged = merged.merge(child_bounds) if merged.has_surface() else child_bounds
	return merged


func preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT: dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP: distance = maxf(0.9, distance * 0.9)
			MOUSE_BUTTON_WHEEL_DOWN: distance = minf(4.8, distance * 1.11)
	elif event is InputEventMouseMotion:
		dragging = dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if dragging:
			yaw -= event.relative.x * 0.011
			pitch -= event.relative.y * 0.011
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT: yaw += 0.11
			KEY_RIGHT: yaw -= 0.11
			KEY_UP: pitch -= 0.11
			KEY_DOWN: pitch += 0.11
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: distance = maxf(0.9, distance * 0.9)
			KEY_MINUS, KEY_KP_SUBTRACT: distance = minf(4.8, distance * 1.11)
			_: return
		get_viewport().set_input_as_handled()
	pitch = clampf(pitch, -1.48, 1.48)
	update_orbit()


func reset_view() -> void:
	yaw = 0.75
	pitch = -0.46
	distance = 1.72
	update_orbit()


func update_orbit() -> void:
	orbit.rotation = Vector3(pitch, yaw, 0.0)
	preview_camera.position.z = distance


func label(parent: Control, text: String, font_size: int, color := Color("e6edf0")) -> Label:
	var value := Label.new()
	value.text = text
	value.add_theme_font_size_override("font_size", font_size)
	value.add_theme_color_override("font_color", color)
	parent.add_child(value)
	return value


func button(parent: Control, text: String, action: Callable) -> Button:
	var value := Button.new()
	value.text = text
	value.pressed.connect(action)
	parent.add_child(value)
	return value


func surface(background: String, border: String, radius: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(background)
	style.border_color = Color(border)
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style


func library_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15
	theme.set_stylebox("panel", "PanelContainer", surface("19252d", "344752", 7, 12))
	theme.set_stylebox("panel", "ItemList", surface("111a21", "32444e", 5, 6))
	theme.set_stylebox("selected", "ItemList", surface("364447", "bd9d65", 4, 3))
	theme.set_stylebox("selected_focus", "ItemList", surface("435051", "d3b176", 4, 3))
	theme.set_constant("v_separation", "ItemList", 6)
	theme.set_stylebox("normal", "LineEdit", surface("111a21", "435866", 4, 7))
	theme.set_stylebox("focus", "LineEdit", surface("111a21", "d3b176", 4, 7))
	for type in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", type, surface("283841", "52646d", 5, 6))
		theme.set_stylebox("hover", type, surface("334750", "d3b176", 5, 6))
		var focus := surface("283841", "efd09a", 5, 6)
		focus.draw_center = false
		focus.set_border_width_all(2)
		theme.set_stylebox("focus", type, focus)
		theme.set_stylebox("pressed", type, surface("3c4b4d", "d3b176", 5, 6))
		theme.set_stylebox("disabled", type, surface("17222a", "2d3b45", 5, 6))
	return theme
