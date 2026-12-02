extends PanelContainer

const CATALOG_PATH := "res://assets/assembly_library/catalog.json"
const DEFAULT_YAW := -0.78
const DEFAULT_PITCH := 0.49
const FIT_MARGIN := 1.13

@onready var category: OptionButton = %Category
@onready var search: LineEdit = %Search
@onready var matches: ItemList = %Matches
@onready var result_count: Label = %ResultCount
@onready var asset_name: Label = %AssetName
@onready var dimensions: Label = %Dimensions
@onready var usage: Label = %Usage
@onready var fit: Button = %Fit
@onready var stage: SubViewportContainer = %Stage
@onready var preview: SubViewport = %Preview
@onready var camera: Camera3D = %Camera
@onready var model: Node3D = %Model

var assets: Array[Dictionary] = []
var selected_id := ""
var frame_points := PackedVector3Array()
var yaw := DEFAULT_YAW
var pitch := DEFAULT_PITCH
var zoom := 1.0


func _ready() -> void:
	get_window().title = "装机素材浏览器"
	category.add_item("全部分类")
	category.item_selected.connect(func(_index: int) -> void: _filter_assets())
	search.text_changed.connect(func(_text: String) -> void: _filter_assets())
	matches.item_selected.connect(_select_asset)
	stage.gui_input.connect(_on_stage_input)
	preview.size_changed.connect(_update_camera)
	fit.pressed.connect(_reset_view)
	_load_catalog()


func _load_catalog() -> void:
	var file := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if file == null:
		_show_empty("素材目录暂未就绪")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		_show_empty("素材目录格式有误")
		return
	var rows: Variant = json.data.get("assets")
	if not rows is Array:
		_show_empty("素材目录缺少 assets 列表")
		return
	var categories: Array[String] = []
	for row: Variant in rows:
		if not row is Dictionary or not row.has_all(["id", "name", "category", "scene"]):
			continue
		assets.append(row)
		var group := str(row.category)
		if not categories.has(group):
			categories.append(group)
	for group in categories:
		category.add_item(group)
	_filter_assets()


func _filter_assets() -> void:
	var query := search.text.strip_edges()
	var group := category.get_item_text(category.selected)
	var selected_row := 0
	matches.clear()
	for asset in assets:
		if category.selected > 0 and str(asset.category) != group:
			continue
		var display_name := str(asset.name)
		if not query.is_empty() and display_name.findn(query) < 0:
			continue
		var index := matches.add_item(display_name)
		matches.set_item_metadata(index, asset)
		if str(asset.id) == selected_id:
			selected_row = index
	result_count.text = "%d / %d 件素材" % [matches.item_count, assets.size()]
	if matches.item_count == 0:
		_show_empty("目录中暂无素材" if assets.is_empty() else "没有匹配的素材")
		return
	matches.select(selected_row)
	matches.ensure_current_is_visible()
	_select_asset(selected_row)


func _show_empty(message: String) -> void:
	_clear_model()
	asset_name.text = message
	asset_name.tooltip_text = ""
	dimensions.text = ""
	dimensions.tooltip_text = ""
	usage.text = ""


func _clear_model() -> void:
	for child in model.get_children():
		child.free()
	frame_points.clear()
	model.transform = Transform3D.IDENTITY
	selected_id = ""
	fit.disabled = true


func _select_asset(index: int) -> void:
	var asset: Dictionary = matches.get_item_metadata(index)
	if str(asset.id) == selected_id and model.get_child_count() > 0:
		return
	_clear_model()
	asset_name.text = str(asset.name)
	asset_name.tooltip_text = asset_name.text
	usage.text = str(asset.get("use", ""))
	var mm: Variant = asset.get("godot_size_mm", [])
	dimensions.text = ""
	if mm is Array and mm.size() == 3:
		dimensions.text = "尺寸（X × Y × Z）  %s × %s × %s mm" % mm
	dimensions.tooltip_text = str(asset.get("basis", ""))
	var path := str(asset.scene)
	var packed: PackedScene
	if ResourceLoader.exists(path, "PackedScene"):
		packed = ResourceLoader.load(path, "PackedScene") as PackedScene
	if packed == null:
		usage.text = "模型加载失败：%s" % path
		return
	model.add_child(packed.instantiate())
	if not _measure_model():
		_clear_model()
		usage.text = "模型中没有可预览的网格"
		return
	selected_id = str(asset.id)
	fit.disabled = false
	_reset_view()


func _measure_model() -> bool:
	var bounds := AABB()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var box := mesh.get_aabb()
		var world := mesh.global_transform
		for corner in 8:
			var point := world * box.get_endpoint(corner)
			bounds = AABB(point, Vector3.ZERO) if frame_points.is_empty() else bounds.expand(point)
			frame_points.append(point)
	var longest := bounds.size[bounds.size.max_axis_index()]
	if longest <= 0.0:
		return false
	# Normalize the display instance so screws and cases share the same clip planes.
	var scale_factor := 2.0 / longest
	model.scale = Vector3.ONE * scale_factor
	model.position = -bounds.get_center() * scale_factor
	var normalization := model.transform
	for i in frame_points.size():
		frame_points[i] = normalization * frame_points[i]
	return true


func _reset_view() -> void:
	yaw = DEFAULT_YAW
	pitch = DEFAULT_PITCH
	zoom = 1.0
	_update_camera()


func _update_camera() -> void:
	if frame_points.is_empty():
		return
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.look_at_from_position(direction * 5.0, Vector3.ZERO, Vector3.UP)
	var right := camera.basis.x
	var up := camera.basis.y
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for point in frame_points:
		var projected := Vector2(right.dot(point), up.dot(point))
		lo = lo.min(projected)
		hi = hi.max(projected)
	var center := (hi + lo) * 0.5
	camera.position += right * center.x + up * center.y
	var aspect := float(preview.size.x) / maxf(preview.size.y, 1.0)
	var span := hi - lo
	camera.size = maxf(span.y, span.x / maxf(aspect, 0.01)) * FIT_MARGIN * zoom


func _on_stage_input(event: InputEvent) -> void:
	if fit.disabled:
		return
	if event is InputEventMouseMotion:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			return
		yaw -= event.relative.x * 0.009
		pitch += event.relative.y * 0.009
	elif event is InputEventMouseButton and event.pressed:
		stage.grab_focus()
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: zoom /= 1.15
			MOUSE_BUTTON_WHEEL_DOWN: zoom *= 1.15
			_: return
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT: yaw -= 0.10
			KEY_RIGHT: yaw += 0.10
			KEY_UP: pitch += 0.10
			KEY_DOWN: pitch -= 0.10
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: zoom /= 1.15
			KEY_MINUS, KEY_KP_SUBTRACT: zoom *= 1.15
			KEY_HOME: _reset_view()
			_: return
	else:
		return
	pitch = clampf(pitch, -1.5, 1.5)
	zoom = clampf(zoom, 0.18, 3.0)
	_update_camera()
	stage.accept_event()
