extends SceneTree

const PartModel := preload("res://catalog/catalog_part_model.gd")
const PAGE_SIZE := preload("res://catalog/catalog_browser.gd").PAGE_SIZE

var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr(message)


func send_key(game: Node3D, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)


func run() -> void:
	var game := (load("res://workbench/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(game)
	var browser: CanvasLayer = game.catalog_browser
	check(not browser.visible and not browser.index_loaded, "Workbench leaves the catalog closed and unloaded")
	var before: Dictionary = game.installed.duplicate()
	send_key(game, KEY_F2)
	check(browser.visible, "F2 opens the catalog")
	var deadline := Time.get_ticks_msec() + 15000
	while not browser.index_loaded and Time.get_ticks_msec() < deadline:
		await process_frame
	if not browser.index_loaded:
		printerr(browser.result_label.text)
		quit(1)
		return
	var ids := {}
	var categories := {}
	var exemplars := {}
	var full := "--variants" not in OS.get_cmdline_user_args()
	var tested := 0
	for entry: Dictionary in browser.entries:
		var group := str(entry.category)
		categories[group] = true
		check(not ids.has(entry.id), "Duplicate ID %s" % entry.id)
		ids[entry.id] = true
		var size: Array = entry.size_mm
		check(size.size() == 3, "Missing model dimensions for %s" % entry.id)
		check(float(size.min()) > 0.0 and is_finite(float(size.max())), "Invalid dimensions for %s" % entry.id)
		check(entry.estimated.size() <= 3, "Invalid estimated axes for %s" % entry.id)
		var signature := "%s/%s" % [group, entry.variant]
		if full or not exemplars.has(signature):
			exemplars[signature] = true
			var model := PartModel.build(entry)
			var bounds: AABB = browser.mesh_bounds(model)
			check(bounds.has_volume() and bounds.size.is_finite(), "No usable mesh for %s" % entry.id)
			if group == "case":
				var expected := Vector3(float(size[0]), float(size[1]), float(size[2])) * 0.001
				check(bounds.size.is_equal_approx(expected), "Chassis out of catalog envelope: %s" % entry.id)
				check(bounds.get_center().length() < 0.00001, "Chassis is off-center: %s" % entry.id)
			model.free()
			tested += 1
	check(browser.entries.size() >= 62924 and categories.size() >= 24, "Both complete catalog tables are present")
	check(browser.item_list.item_count == PAGE_SIZE, "The list allocates only one page")
	var original_result_count: int = browser.filtered.size()
	browser.change_page(1)
	check(browser.page == 1 and browser.filtered.size() == original_result_count, "Paging keeps the same query")
	browser.search.text = "PCPP:LwNxFT"
	browser.apply_filters()
	check(browser.item_list.item_count == 1 and browser.heading.text.contains("TOMAHAWK"), "Search by catalog ID finds the correct board")
	check(browser.origin.text.contains("工作台精细模型"), "The board preview uses the workbench model")
	browser.search.text = "RTX 4070 GAMING X TRIO"
	browser.apply_filters()
	var matching_ids := PackedStringArray()
	for index: int in browser.filtered:
		matching_ids.append(browser.entries[index].id)
	check("pcpp:3QDQzy" in matching_ids, "GPU searches match the chipset and retail model together")
	var key := InputEventKey.new()
	key.keycode = KEY_LEFT
	key.pressed = true
	var original_yaw: float = browser.yaw
	browser.preview_input(key)
	check(browser.yaw != original_yaw, "Keyboard rotates the preview")
	var selected_category := -1
	for i in browser.category.item_count:
		if browser.category.get_item_text(i) == "显卡":
			selected_category = i
	check(selected_category > 0, "Graphics cards have a category filter")
	if selected_category > 0:
		browser.category.select(selected_category)
		browser.search.clear()
		browser.quality.select(2)
		browser.apply_filters()
		check(not browser.filtered.is_empty(), "Manufacturer GPU measurements participate in the three-axis filter")
		for index: int in browser.filtered:
			var entry: Dictionary = browser.entries[index]
			check(browser.category_name(entry.category) == "显卡" and entry.estimated.is_empty(), "Both filters apply")
	browser.search.text = "__no_such_hardware__"
	browser.apply_filters()
	check(browser.model == null and browser.item_list.item_count == 0, "An empty query result clears its preview")
	send_key(game, KEY_ESCAPE)
	check(not browser.visible and game.installed == before, "Escape returns to the same workbench assembly")
	send_key(game, KEY_F2)
	check(browser.visible and browser.index_loaded, "Reopening keeps the index in memory")
	send_key(game, KEY_F2)
	print("Model catalog: %d entries, %d categories, %d meshes checked, %d failures" % [ids.size(), categories.size(), tested, failures])
	quit(0 if failures == 0 else 1)
