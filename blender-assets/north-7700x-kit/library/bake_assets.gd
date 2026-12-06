extends SceneTree

## Run from the project root with Godot --headless --path . --script res://blender-assets/north-7700x-kit/library/bake_assets.gd
const KIT := "res://blender-assets/north-7700x-kit/"
const DEST := "res://assets/assembly_library/"
const CATALOG := DEST + "catalog.json"
const GloveBake := preload("res://blender-assets/north-7700x-kit/library/hands/godot-check/bake_gloves.gd")
const BASE_CATEGORIES := {"hardware": "主机硬件", "screws": "螺丝", "mounts": "铜柱与减振", "fans": "风扇"}
const NEW_CATEGORIES := {"mounting": "主板与散热扣具", "caseparts": "机箱与扩展", "cables": "线缆与接口", "toolsbench": "工具与耗材", "hands": "双手与开机外设", "service": "维护与接线配件"}
const HARDWARE_NAMES := ["Fractal North 开放机箱", "MSI B650 TOMAHAWK WIFI 主板", "AMD Ryzen 7 7700X 处理器", "Kingston FURY Beast DDR5 内存", "Samsung 990 PRO 2 TB 固态硬盘", "MSI RTX 4070 GAMING X TRIO 显卡", "Noctua NH-D15S 风冷塔", "MSI MPG A850G PCIE5 电源", "ARCTIC P12 PWM PST 风扇", "North 螺丝与铜柱组", "ATX / EPS / PCIe 插头样件"]
const HARDWARE_USES := ["侧板拆下后的主机装配基座", "安装处理器、内存、固态硬盘和扩展卡", "对准 AM5 插座入槽", "对准 DDR5 槽缺口装入", "斜插 M.2 插槽并固定尾端", "装入 PCIe x16 槽并固定挡片", "安装双塔风冷散热器", "固定电源并连接模组线", "安装 120 mm 机箱风扇", "核对机箱紧固件外形", "辨认电源插头壳体和键位"]
const MAIN_IDS := ["fractal_north_open", "msi_b650_tomahawk_wifi", "amd_ryzen_7_7700x", "kingston_fury_beast_ddr5", "samsung_990_pro_2tb", "msi_rtx_4070_gaming_x_trio", "noctua_nh_d15s", "msi_mpg_a850g_pcie5", "arctic_p12_pwm_pst", "chassis_fasteners", "psu_connector_samples"]

var entries: Array[Dictionary] = []
var old := {}
var ids := {}
var issues: Array[String] = []
var rebuilt := 0


func _initialize() -> void:
	call_deferred(&"build")


func read_data(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		issues.append("Invalid manifest: " + path)
		return {}
	return data


func build() -> void:
	if FileAccess.file_exists(CATALOG):
		for row in read_data(CATALOG).get("assets", []):
			old[row.scene] = row
	var core := read_data(KIT + "parts_manifest.json")
	for asset in core.get("components", []):
		var index := MAIN_IDS.find(asset.id)
		var title: String = asset.part if index < 0 else HARDWARE_NAMES[index]
		var use_text: String = asset.part if index < 0 else HARDWARE_USES[index]
		add_asset(asset.id, title, "hardware", KIT + asset.glb, KIT + "north_7700x_kit.blend", use_text, "按项目硬件样本与既有模型制作，包围尺寸见索引。")
	var accessory := KIT + "accessories/"
	for asset in read_data(accessory + "accessories_manifest.json").get("components", []):
		var info := accessory_info(asset)
		add_asset(asset.id, info[0], asset.group, accessory + asset.file, accessory + "north_accessories.blend", info[1], "沿用原配件库的标称规格，具体型号装配公差需核对。")
	for group: String in NEW_CATEGORIES:
		var directory := KIT + "library/" + group + "/"
		if not FileAccess.file_exists(directory + "manifest.json"):
			issues.append("Missing group: " + group)
			continue
		var blends := Array(DirAccess.get_files_at(directory)).filter(func(f): return f.ends_with(".blend"))
		var default_blend := "post-bench.blend" if group == "hands" else ""
		if blends.size() == 1:
			default_blend = blends[0]
		var rows: Array = read_data(directory + "manifest.json").get("assets", [])
		if rows.is_empty():
			issues.append("Empty group: " + group)
		for asset in rows:
			var source: String = asset.get("blend", default_blend)
			if source.is_empty():
				issues.append("Missing Blender source for " + str(asset.id))
				continue
			add_asset(asset.id, asset.name, group, directory + asset.file, directory + source, asset.use, asset.basis)
	if not issues.is_empty():
		for issue in issues:
			printerr(issue)
		print("Staged %d assets; catalog kept until every group is ready." % entries.size())
		quit(1)
		return
	var tmp := CATALOG + ".pending"
	var out := FileAccess.open(tmp, FileAccess.WRITE)
	if out == null:
		printerr("Cannot write catalog: ", FileAccess.get_open_error())
		quit(1)
		return
	out.store_string(JSON.stringify({"units": "meter", "dimension_axes": "Godot XYZ in mm, +Y up", "assets": entries}, "\t", false) + "\n")
	out.close()
	var err := DirAccess.rename_absolute(tmp, CATALOG)
	print("Validated %d packed assets, rebuilt %d. Catalog write: %s" % [entries.size(), rebuilt, error_string(err)])
	quit(0 if err == OK else 1)


func accessory_info(asset: Dictionary) -> Array[String]:
	var size: String = asset.designation
	if asset.group == "fans":
		var types := {"Standard": "标准", "High pressure": "高静压", "Slim": "薄型", "ARGB": "ARGB"}
		return ["%s 风扇 · %s" % [size, types.get(asset.variant, asset.variant)], "核对风扇框架、扇叶和固定孔布局"]
	if asset.group == "mounts":
		var names := {"unc_6_32_standoff_65": "#6-32 铜柱 6.5 mm", "m3_standoff_65": "M3 铜柱 6.5 mm", "washer_m3_nylon": "M3 尼龙垫圈", "fan_pull_through_isolator": "风扇橡胶减振钉"}
		return [names.get(asset.id, size), "在机箱、主板或风扇之间支撑、隔离或减振"]
	var shapes := {"Pan": "盘头螺丝", "Hex flange": "六角法兰头螺丝", "Thumb": "手拧螺丝", "Countersunk": "沉头螺丝", "Socket cap": "内六角螺丝"}
	var kind: String = shapes.get(asset.get("head", ""), "螺丝")
	if asset.id.begins_with("fan_"):
		kind = "自攻风扇螺丝"
	return [size + " " + kind, "按螺纹、长度和头型选择紧固件"]


func add_asset(id: String, title: String, group: String, glb: String, blend: String, use_text: String, basis: String) -> void:
	if ids.has(id) or not FileAccess.file_exists(glb) or not FileAccess.file_exists(blend):
		issues.append("Duplicate ID or missing source: " + id + " " + glb)
		return
	ids[id] = true
	var directory := DEST + group + "/"
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		issues.append("Cannot create: " + directory)
		return
	var output := directory + id + ".scn"
	var digest := FileAccess.get_md5(glb)
	var cached: Dictionary = old.get(output, {})
	if digest != cached.get("glb_md5", "") or not FileAccess.file_exists(output):
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		var err := document.append_from_file(glb, state)
		if err != OK:
			issues.append("GLB parse: " + glb + " " + error_string(err))
			return
		var root := document.generate_scene(state)
		if root == null:
			issues.append("Empty GLB: " + id)
			return
		if id.begins_with("service-glove-"):
			GloveBake.apply_glove_colors(root)
		var packed := PackedScene.new()
		err = packed.pack(root)
		if err == OK:
			err = ResourceSaver.save(packed, output, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
		root.free()
		if err != OK:
			issues.append("Save: " + id + " " + error_string(err))
			return
		rebuilt += 1
	var ready := ResourceLoader.load(output, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if ready == null:
		issues.append("Reload failed: " + output)
		return
	var dependencies := ResourceLoader.get_dependencies(output)
	if not dependencies.is_empty():
		issues.append("Unexpected external scene dependencies for " + id + ": " + str(dependencies))
		return
	var instance := ready.instantiate()
	var stats := {"aabb": AABB(), "meshes": 0, "triangles": 0}
	measure(instance, Transform3D.IDENTITY, stats)
	instance.free()
	var size: Vector3 = stats.aabb.size * 1000.0
	if stats.triangles <= 0 or not size.is_finite() or minf(size.x, minf(size.y, size.z)) <= 0:
		issues.append("Invalid geometry: " + id)
		return
	var dims := [snappedf(size.x, 0.001), snappedf(size.y, 0.001), snappedf(size.z, 0.001)]
	var manifest := KIT + "library/" + group + "/manifest.json"
	if group == "hardware":
		manifest = KIT + "parts_manifest.json"
	elif not NEW_CATEGORIES.has(group):
		manifest = KIT + "accessories/accessories_manifest.json"
	entries.append({"manifest": manifest, "id": id, "name": title, "category": NEW_CATEGORIES.get(group, BASE_CATEGORIES.get(group, group)), "group": group, "use": use_text, "basis": basis, "scene": output, "godot_size_mm": dims, "triangles": stats.triangles, "meshes": stats.meshes, "glb": glb, "blend": blend, "glb_md5": digest})


func measure(node: Node, parent: Transform3D, stats: Dictionary) -> void:
	var local := parent
	if node is Node3D:
		local *= node.transform
	if node is MeshInstance3D and node.mesh != null:
		var mesh: Mesh = node.mesh
		var bounds := transformed_bounds(mesh, local)
		stats.aabb = bounds if stats.meshes == 0 else stats.aabb.merge(bounds)
		stats.meshes += 1
		for i in mesh.get_surface_count():
			if mesh is ArrayMesh and mesh.surface_get_primitive_type(i) == Mesh.PRIMITIVE_TRIANGLES:
				var count: int = mesh.surface_get_array_index_len(i)
				stats.triangles += (count if count > 0 else mesh.surface_get_array_len(i)) / 3
	for child in node.get_children():
		measure(child, local, stats)


func transformed_bounds(mesh: Mesh, pose: Transform3D) -> AABB:
	# Transforming an entire AABB inflates oblique pieces such as wires and fan blades.
	var bounds := AABB()
	var first := true
	for i in mesh.get_surface_count():
		var vertices: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		for vertex: Vector3 in vertices:
			var point := pose * vertex
			if first:
				bounds = AABB(point, Vector3.ZERO)
				first = false
			else:
				bounds = bounds.expand(point)
	return bounds
