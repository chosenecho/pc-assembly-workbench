extends Node3D
## R4: Full 3D physical cable routing, back-side grommet looms, double-ended PSU modular
## plugs, direct 3D front-panel/front-fan connectors, and rear external I/O + PSU rocker.

signal modular_route_changed(cable_id: StringName, grommet_id: StringName)

const PCMachine := preload("res://core/pc_machine.gd")
const MachineSync := preload("res://workbench/machine_sync.gd")
const VerletCable := preload("res://workbench/verlet_cable.gd")

const EXTERNAL_CABLE_SPECS := {
	&"ac_cord": {"label": "交流电源线 (AC C13)", "max_length": 1.20, "radius": 0.0042, "wall_anchor": Vector3(0.02, 0.892, 0.34)},
	&"video_cable": {"label": "DisplayPort 显示线", "max_length": 1.30, "radius": 0.0034, "wall_anchor": Vector3(-0.36, 1.05, -0.42)},
	&"keyboard": {"label": "USB 键盘线", "max_length": 1.20, "radius": 0.0022, "wall_anchor": Vector3(-0.28, 0.892, 0.34)},
}
const BACK_CHANNEL_CLEARANCE_MM := 18.0

const MODULAR_CABLES := {
	&"board": {"label": "主板 24 针模组线", "grommet": &"Grommet_ATX24", "color": Color("2a3137"), "radius": 0.0052, "psu_offset": Vector3(0.0, 0.004, -0.025)},
	&"cpu_1": {"label": "CPU EPS 1 模组线", "grommet": &"Grommet_EPS", "color": Color("323b42"), "radius": 0.0038, "psu_offset": Vector3(0.0, 0.014, -0.004)},
	&"cpu_2": {"label": "CPU EPS 2 模组线", "grommet": &"Grommet_EPS", "color": Color("374048"), "radius": 0.0038, "psu_offset": Vector3(0.0, 0.014, 0.014)},
	&"gpu": {"label": "显卡 12VHPWR 模组线", "grommet": &"Grommet_PSU_GPU", "color": Color("3d454c"), "radius": 0.0045, "psu_offset": Vector3(0.0, -0.012, 0.002)},
}

const DIRECT_FRONT_IO := {
	&"power_sw": {"step": 45, "target": &"jfp1_power", "grommet": &"Grommet_FrontIO", "label": "前面板 POWER SW", "color": Color("eab55d"), "offset": Vector3(-0.026, 0.026, 0.014)},
	&"hd_audio": {"step": 46, "target": &"jaud1", "grommet": &"Grommet_FrontIO", "label": "前置音频 HD AUDIO", "color": Color("a3b99a"), "offset": Vector3(-0.072, 0.026, 0.014)},
	&"usb_a_lead": {"step": 47, "target": &"front_usb_a_header", "grommet": &"Grommet_Lower", "label": "前置 USB-A (19 针)", "color": Color("679bc4"), "offset": Vector3(-0.012, 0.028, 0.022)},
	&"usb_c_lead": {"step": 47, "target": &"front_usb_c_header", "grommet": &"Grommet_ATX24", "label": "前置 USB-C (Type-E)", "color": Color("c4a3b9"), "offset": Vector3(-0.010, 0.028, 0.012)},
	&"fan_front_top": {"step": 48, "target": &"sys_fan2", "grommet": &"Grommet_FrontFans", "label": "前上进风扇 PWM", "color": Color("e7ae6b"), "offset": Vector3(-0.020, 0.026, -0.016)},
	&"fan_front_bottom": {"step": 48, "target": &"sys_fan3", "grommet": &"Grommet_FrontFans", "label": "前下进风扇 PWM", "color": Color("80bfc1"), "offset": Vector3(-0.020, 0.026, 0.016)},
}

const GROMMET_LABELS := {
	&"Grommet_Upper": "右上穿线孔",
	&"Grommet_ATX24": "24-Pin 橡胶走线孔",
	&"Grommet_Lower": "下侧走线孔",
	&"Grommet_EPS": "顶部 EPS 走线孔",
	&"Grommet_FrontIO": "底边前面板走线孔",
	&"Grommet_PSU_GPU": "电源仓显卡走线孔",
	&"Grommet_FrontFans": "前框进风扇走线孔",
}

var _game: Node3D
var _backside_root: Node3D
var _front_io_root: Node3D
var _rear_ports_root: Node3D
var _ext_cables_root: Node3D

var routed_grommets: Dictionary[StringName, StringName] = {}
var psu_modular_plugged: Dictionary[StringName, bool] = {}

var _grommet_markers: Dictionary[StringName, Node3D] = {}
var _backside_looms: Dictionary[StringName, Node3D] = {}
var _psu_modular_plugs: Dictionary[StringName, Node3D] = {}
var _front_io_pigtails: Dictionary[StringName, Node3D] = {}

var psu_rocker_pivot: Node3D
var psu_rocker_led_mat: StandardMaterial3D
var psu_ac_port: Marker3D
var gpu_dp_port: Marker3D
var board_dp_port: Marker3D
var board_usb_port: Marker3D
var _ac_cord_visual: Node3D
var _dp_cable_visual: Node3D
var _kb_cable_visual: Node3D

# P4: 15-cable Verlet gravity solvers, rigid external plugs & tension telemetry
var verlet_cables: Dictionary[StringName, VerletCable] = {}
var cable_plug_bodies: Dictionary[StringName, RigidBody3D] = {}
var last_tension_force_n: float = 0.0
var last_taut_cables: Array[StringName] = []
var last_yanked_cables: Array[StringName] = []
var _verlet_redraw_accum: float = 0.0


func setup(game: Node3D) -> void:
	_game = game
	name = "PhysicalCables3D"
	_reset_state()
	_build_chassis_attachments()
	_build_external_cable_roots()
	_build_verlet_and_plug_bodies()
	refresh()


func reset() -> void:
	_reset_state()
	last_tension_force_n = 0.0
	last_taut_cables.clear()
	last_yanked_cables.clear()
	for pid: StringName in cable_plug_bodies:
		var pb: RigidBody3D = cable_plug_bodies[pid]
		if is_instance_valid(pb):
			pb.freeze = true
			pb.collision_layer = 0
			pb.collision_mask = 0
			pb.linear_velocity = Vector3.ZERO
			pb.angular_velocity = Vector3.ZERO
	refresh()


func _build_verlet_and_plug_bodies() -> void:
	verlet_cables.clear()
	cable_plug_bodies.clear()
	# 3 external cables
	for cid: StringName in EXTERNAL_CABLE_SPECS:
		var sp: Dictionary = EXTERNAL_CABLE_SPECS[cid]
		verlet_cables[cid] = VerletCable.new(cid, float(sp.max_length), float(sp.radius), 10)
		var pb := RigidBody3D.new()
		pb.name = "CablePlugBody_" + String(cid)
		pb.mass = 0.038 if cid == &"ac_cord" else 0.022
		pb.gravity_scale = 1.0
		pb.linear_damp = 1.5
		pb.angular_damp = 3.2
		pb.collision_layer = 0
		pb.collision_mask = 0
		pb.continuous_cd = true
		pb.freeze = true
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.024, 0.016, 0.024)
		cs.shape = box
		pb.add_child(cs)
		pb.position = sp.wall_anchor
		add_child(pb)
		cable_plug_bodies[cid] = pb
	# 4 PSU modular cables
	for cid: StringName in MODULAR_CABLES:
		verlet_cables[cid] = VerletCable.new(cid, 0.58, float(MODULAR_CABLES[cid].radius), 8)
	# 6 front-IO & front-fan leads
	for cid: StringName in DIRECT_FRONT_IO:
		verlet_cables[cid] = VerletCable.new(cid, 0.46, 0.0019, 8)
	# 2 internal fan leads (CPU cooler fan + rear exhaust fan) -> 15 Verlet cables total
	verlet_cables[&"cpu_fan"] = VerletCable.new(&"cpu_fan", 0.30, 0.0018, 8)
	verlet_cables[&"rear_fan"] = VerletCable.new(&"rear_fan", 0.32, 0.0018, 8)


func _external_anchor_pos(cid: StringName) -> Vector3:
	if cid == &"video_cable" and is_instance_valid(_game.guide_display) and is_instance_valid(_game.guide_display._monitor):
		return _game.guide_display._monitor.global_position + Vector3(0.0, -0.04, -0.04)
	return EXTERNAL_CABLE_SPECS[cid].wall_anchor


func _external_port_pos(cid: StringName, procs: RefCounted) -> Dictionary:
	if cid == &"ac_cord":
		var ok: bool = _game.installed.has(&"psu") and procs.has_placement(52, &"ac_cord", &"psu_ac") and is_instance_valid(psu_ac_port)
		return {"connected": ok, "pos": psu_ac_port.global_position if ok else Vector3.ZERO, "target": &"psu_ac"}
	if cid == &"video_cable":
		var tgt: StringName = procs.placed_target(52, &"video_cable")
		if tgt == &"gpu_dp" and _game.installed.has(&"gpu") and is_instance_valid(gpu_dp_port):
			return {"connected": true, "pos": gpu_dp_port.global_position, "target": tgt}
		if tgt == &"board_dp" and _game.installed.has(&"board") and is_instance_valid(board_dp_port):
			return {"connected": true, "pos": board_dp_port.global_position, "target": tgt}
		return {"connected": false, "pos": Vector3.ZERO, "target": &""}
	if cid == &"keyboard":
		var ok: bool = _game.installed.has(&"board") and procs.has_placement(52, &"keyboard", &"rear_usb") and is_instance_valid(board_usb_port)
		return {"connected": ok, "pos": board_usb_port.global_position if ok else Vector3.ZERO, "target": &"rear_usb"}
	return {"connected": false, "pos": Vector3.ZERO, "target": &""}


## Step Verlet gravity cable physics, apply elastic tension pullback on chassis_body, and force-unplug if overstretched!
func tick_cable_physics(delta: float, chassis_body: RigidBody3D) -> Dictionary:
	last_tension_force_n = 0.0
	last_taut_cables.clear()
	last_yanked_cables.clear()
	if not is_instance_valid(_game) or _game.manual_training == null:
		return {"tension_n": 0.0, "taut": [], "yanked": []}
	var procs: RefCounted = _game.manual_training.procedures
	var total_pull := Vector3.ZERO
	var any_yanked := false

	for cid: StringName in EXTERNAL_CABLE_SPECS:
		var info := _external_port_pos(cid, procs)
		if not bool(info.connected):
			continue
		var vc: VerletCable = verlet_cables.get(cid)
		if vc == null:
			continue
		var anchor := _external_anchor_pos(cid)
		var port_pos: Vector3 = info.pos
		var res := vc.step(anchor, port_pos, delta)
		if float(res.tension_n) > 0.0:
			last_tension_force_n += float(res.tension_n)
			last_taut_cables.append(cid)
			total_pull += res.pull_force as Vector3
		if bool(res.overstretched):
			_force_unplug_external(cid, info.target, port_pos, anchor, procs)
			last_yanked_cables.append(cid)
			any_yanked = true

	if not total_pull.is_zero_approx() and is_instance_valid(chassis_body) and not chassis_body.freeze:
		chassis_body.apply_central_force(total_pull.limit_length(160.0))

	if any_yanked:
		_game.refresh_parts()
		_game.refresh_work_order()
		refresh()
	else:
		_verlet_redraw_accum += delta
		if _verlet_redraw_accum >= 0.05 and _game.is_physics_processing():
			_verlet_redraw_accum = 0.0
			_redraw_verlet_external_visuals(procs)

	return {
		"tension_n": last_tension_force_n,
		"taut": last_taut_cables.duplicate(),
		"yanked": last_yanked_cables.duplicate(),
	}


func _force_unplug_external(cid: StringName, target: StringName, port_pos: Vector3, anchor_pos: Vector3, procs: RefCounted) -> void:
	procs.remove_placement(52, cid, target)
	if _game.machine != null and _game.machine.cables.has(cid):
		_game.machine.cables[cid].connected_socket = &""
	# Drop the rigid plug into live gravity toward its wall/monitor anchor
	var pb: RigidBody3D = cable_plug_bodies.get(cid)
	if is_instance_valid(pb):
		var yank_dir := (anchor_pos - port_pos).normalized()
		pb.collision_layer = 1 << 3 # LAYER_SMALL_PART
		pb.collision_mask = (1 << 0) | (1 << 1)
		pb.global_transform = Transform3D(Basis.IDENTITY, port_pos + yank_dir * 0.025)
		pb.reset_physics_interpolation()
		pb.freeze = not _game.is_physics_processing()
		pb.sleeping = false
		pb.linear_velocity = yank_dir * 0.65 + Vector3(0.0, -0.15, 0.0)
	if is_instance_valid(_game.feedback) and _game.feedback.has_method(&"click_clip"):
		_game.feedback.click_clip(port_pos, true, true)
	var label := str(EXTERNAL_CABLE_SPECS[cid].label)
	if cid == &"ac_cord" and _game.powered:
		_game.powered = false
		if _game.machine != null:
			_game.machine.powered = false
			_game.machine.record_handling_incident(cid, label, 2.2, 1.5, &"heavy", "带电强行扯脱交流电源线导致意外断电")
		if is_instance_valid(_game.status):
			_game.status.text = "警报：强行搬动机箱扯脱了交流电源线（AC C13），主机已瞬间断电！"
	elif cid == &"video_cable" and _game.powered:
		if is_instance_valid(_game.status):
			_game.status.text = "强行拉扯导致 DisplayPort 显示线脱扣，显示器已失去信号！"
	elif is_instance_valid(_game.status):
		_game.status.text = "线缆拉扯过长，%s 已强制脱扣！" % label


func _redraw_verlet_external_visuals(procs: RefCounted) -> void:
	var vis_map := {
		&"ac_cord": {"node": _ac_cord_visual, "color": Color("1c2024"), "cap": Color("1a1e22"), "cap_sz": Vector3(0.022, 0.016, 0.024)},
		&"video_cable": {"node": _dp_cable_visual, "color": Color("2d363e"), "cap": Color("252c32"), "cap_sz": Vector3(0.020, 0.012, 0.016)},
		&"keyboard": {"node": _kb_cable_visual, "color": Color("3c4852"), "cap": Color("2d3740"), "cap_sz": Vector3(0.016, 0.008, 0.013)},
	}
	for cid: StringName in EXTERNAL_CABLE_SPECS:
		var vm: Dictionary = vis_map[cid]
		var vis: Node3D = vm.node
		if not is_instance_valid(vis):
			continue
		var info := _external_port_pos(cid, procs)
		if not bool(info.connected):
			continue
		var vc: VerletCable = verlet_cables.get(cid)
		if vc == null or vc.points.size() < 2:
			continue
		for child in vis.get_children():
			child.free()
		_add_plug_cap(vis, info.pos, vm.cap_sz, vm.cap)
		var pts: Array = []
		for p: Vector3 in vc.points:
			pts.append(p)
		_add_polyline(vis, pts, float(EXTERNAL_CABLE_SPECS[cid].radius), vm.color)


## Evaluate back-channel cable crossing bulge against the 18 mm steel side-panel clearance.
func check_back_panel_clearance() -> Dictionary:
	var grommet_counts: Dictionary[StringName, int] = {}
	var offending: Array[StringName] = []
	var bulge_mm := 9.5 # Base loom channel thickness when neatly velcro-strapped

	for cid: StringName in MODULAR_CABLES:
		if not psu_modular_plugged.get(cid, true):
			continue
		var expected_g: StringName = MODULAR_CABLES[cid].grommet
		var actual_g: StringName = routed_grommets.get(cid, expected_g)
		grommet_counts[actual_g] = int(grommet_counts.get(actual_g, 0)) + 1
		if actual_g != expected_g:
			bulge_mm += 6.2
			offending.append(cid)

	# Extra crossing bulge if multiple thick modular cables bunch in one grommet
	for gid: StringName in grommet_counts:
		var cnt: int = int(grommet_counts[gid])
		var allowed := 2 if gid == &"Grommet_EPS" else 1
		if cnt > allowed:
			bulge_mm += float(cnt - allowed) * 5.5

	var can_close := bulge_mm <= BACK_CHANNEL_CLEARANCE_MM
	var msg := "背线平整（厚度 %.1f mm ≤ %.0f mm），背线侧板可顺利合拢。" % [bulge_mm, BACK_CHANNEL_CLEARANCE_MM]
	if not can_close:
		var names := PackedStringArray()
		for cid: StringName in offending:
			names.append(str(MODULAR_CABLES[cid].label))
		msg = "背线鼓包顶住侧板（厚度 %.1f mm > %.0f mm）！请将 %s 理回对应橡胶走线孔与魔术贴槽。" % [
			bulge_mm, BACK_CHANNEL_CLEARANCE_MM, "、".join(names) if not names.is_empty() else "交叉模组线"
		]
	return {
		"can_close": can_close,
		"bulge_mm": bulge_mm,
		"clearance_mm": BACK_CHANNEL_CLEARANCE_MM,
		"offending_cables": offending,
		"message": msg,
	}


func _reset_state() -> void:
	routed_grommets.clear()
	psu_modular_plugged.clear()
	for cid: StringName in MODULAR_CABLES:
		routed_grommets[cid] = MODULAR_CABLES[cid].grommet
		psu_modular_plugged[cid] = true
	for cid: StringName in DIRECT_FRONT_IO:
		routed_grommets[cid] = DIRECT_FRONT_IO[cid].grommet


func _build_chassis_attachments() -> void:
	var chassis: Node3D = _game.chassis_node
	if not is_instance_valid(chassis):
		return

	_grommet_markers.clear()
	var anchors := chassis.get_node_or_null(^"RoutingAnchors")
	if anchors != null:
		for child in anchors.get_children():
			_grommet_markers[StringName(child.name)] = child

	_backside_root = Node3D.new()
	_backside_root.name = "BacksideCableRouting"
	chassis.add_child(_backside_root)

	# Visual rubber grommet rings + velcro tie straps on the back cable channel
	var grommet_mat := StandardMaterial3D.new()
	grommet_mat.albedo_color = Color("1f2529")
	grommet_mat.roughness = 0.85
	var velcro_mat := StandardMaterial3D.new()
	velcro_mat.albedo_color = Color("3a474f")
	velcro_mat.roughness = 0.90

	for gid: StringName in _grommet_markers:
		var marker: Node3D = _grommet_markers[gid]
		var collar := MeshInstance3D.new()
		collar.name = "Collar_" + String(gid)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.011
		ring.outer_radius = 0.017
		ring.rings = 16
		ring.ring_segments = 8
		collar.mesh = ring
		collar.material_override = grommet_mat
		collar.position = marker.position
		collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_backside_root.add_child(collar)

	# Three Fractal North back-channel velcro straps along the main vertical spine
	if _grommet_markers.has(&"Grommet_ATX24"):
		var spine := _grommet_markers[&"Grommet_ATX24"].position
		for dz: float in [-0.075, 0.0, 0.085]:
			var strap := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.026, 0.004, 0.014)
			strap.mesh = bm
			strap.material_override = velcro_mat
			strap.position = Vector3(spine.x + 0.028, spine.y - 0.018, spine.z + dz)
			strap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_backside_root.add_child(strap)

	# PSU-side modular plug indicators (visible in FLAT_BACK / PSU modular bay)
	_psu_modular_plugs.clear()
	var psu_local := _chassis_local(_game.slot_nodes[&"psu"].model.global_position)
	for cid: StringName in MODULAR_CABLES:
		var spec: Dictionary = MODULAR_CABLES[cid]
		var plug := Node3D.new()
		plug.name = "PSUModularEnd_" + String(cid)
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.018, 0.014, 0.020 if cid == &"board" else 0.013)
		box.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("252c31")
		mat.roughness = 0.55
		box.material_override = mat
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plug.add_child(box)
		var base_pos := psu_local + Vector3(0.082, -0.020, 0.0) + (spec.psu_offset as Vector3)
		plug.set_meta(&"seated_pos", base_pos)
		plug.set_meta(&"unplugged_pos", base_pos + Vector3(0.026, 0.0, 0.0))
		plug.position = base_pos
		_backside_root.add_child(plug)
		_psu_modular_plugs[cid] = plug

	# Direct 3D front-panel & front-fan pigtail plugs emerging inside the case
	_front_io_root = Node3D.new()
	_front_io_root.name = "DirectFrontIOPigtails"
	chassis.add_child(_front_io_root)
	_front_io_pigtails.clear()
	for cid: StringName in DIRECT_FRONT_IO:
		var spec: Dictionary = DIRECT_FRONT_IO[cid]
		var marker: Node3D = _grommet_markers.get(spec.grommet)
		if marker == null:
			continue
		var pigtail := Node3D.new()
		pigtail.name = "Pigtail_" + String(cid)
		pigtail.position = marker.position + (spec.offset as Vector3)
		var housing := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.014, 0.010, 0.010)
		housing.mesh = hm
		var hmat := StandardMaterial3D.new()
		hmat.albedo_color = Color("22282d")
		hmat.roughness = 0.55
		housing.material_override = hmat
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pigtail.add_child(housing)
		var band := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(0.015, 0.0032, 0.011)
		band.mesh = bmesh
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = spec.color
		bmat.emission_enabled = true
		bmat.emission = spec.color
		bmat.emission_energy_multiplier = 0.35
		band.material_override = bmat
		band.position = Vector3(0.0, 0.003, 0.0)
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pigtail.add_child(band)
		_add_tube(pigtail, Vector3.ZERO, marker.position - pigtail.position, 0.0018, spec.color)
		_front_io_root.add_child(pigtail)
		_front_io_pigtails[cid] = pigtail

	# Rear external ports + physical 3D PSU rocker switch on chassis rear panel
	_rear_ports_root = Node3D.new()
	_rear_ports_root.name = "RearExternalPorts"
	chassis.add_child(_rear_ports_root)

	var psu_rear := _chassis_local(_game.slot_nodes[&"psu"].model.global_position) + Vector3(-0.078, 0.0, 0.0)
	psu_ac_port = Marker3D.new()
	psu_ac_port.name = "PSUACInlet"
	psu_ac_port.position = psu_rear + Vector3(-0.004, 0.004, -0.022)
	_rear_ports_root.add_child(psu_ac_port)
	var inlet_mesh := MeshInstance3D.new()
	var im := BoxMesh.new()
	im.size = Vector3(0.006, 0.018, 0.026)
	inlet_mesh.mesh = im
	var imat := StandardMaterial3D.new()
	imat.albedo_color = Color("14181b")
	inlet_mesh.material_override = imat
	inlet_mesh.position = psu_ac_port.position
	inlet_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rear_ports_root.add_child(inlet_mesh)

	# Physical PSU Rocker Switch (O / I)
	var rocker_housing := Node3D.new()
	rocker_housing.name = "PSURockerSwitch"
	rocker_housing.position = psu_rear + Vector3(-0.005, 0.004, 0.022)
	_rear_ports_root.add_child(rocker_housing)
	var bezel := MeshInstance3D.new()
	var bzm := BoxMesh.new()
	bzm.size = Vector3(0.006, 0.015, 0.022)
	bezel.mesh = bzm
	bezel.material_override = imat
	bezel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rocker_housing.add_child(bezel)

	psu_rocker_pivot = Node3D.new()
	psu_rocker_pivot.name = "RockerPivot"
	psu_rocker_pivot.position = Vector3(-0.003, 0.0, 0.0)
	rocker_housing.add_child(psu_rocker_pivot)
	var toggle := MeshInstance3D.new()
	var tgm := BoxMesh.new()
	tgm.size = Vector3(0.007, 0.011, 0.016)
	toggle.mesh = tgm
	psu_rocker_led_mat = StandardMaterial3D.new()
	psu_rocker_led_mat.albedo_color = Color("3a2626")
	psu_rocker_led_mat.roughness = 0.4
	toggle.material_override = psu_rocker_led_mat
	toggle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	psu_rocker_pivot.add_child(toggle)

	# GPU rear DisplayPort & Motherboard rear DP/USB ports
	var gpu_rear := _chassis_local(_game.slot_nodes[&"gpu"].model.global_position)
	gpu_dp_port = Marker3D.new()
	gpu_dp_port.name = "GPUDPRearPort"
	gpu_dp_port.position = Vector3(psu_rear.x - 0.004, gpu_rear.y - 0.010, gpu_rear.z + 0.016)
	_rear_ports_root.add_child(gpu_dp_port)

	var board_rear := _chassis_local(_game.slot_nodes[&"board"].model.global_position)
	board_dp_port = Marker3D.new()
	board_dp_port.name = "BoardDPRearPort"
	board_dp_port.position = Vector3(psu_rear.x - 0.004, board_rear.y + 0.022, board_rear.z - 0.072)
	_rear_ports_root.add_child(board_dp_port)

	board_usb_port = Marker3D.new()
	board_usb_port.name = "BoardUSBRearPort"
	board_usb_port.position = Vector3(psu_rear.x - 0.004, board_rear.y + 0.022, board_rear.z - 0.042)
	_rear_ports_root.add_child(board_usb_port)


func _build_external_cable_roots() -> void:
	_ext_cables_root = Node3D.new()
	_ext_cables_root.name = "ExternalDeskCables"
	add_child(_ext_cables_root)
	_ac_cord_visual = Node3D.new()
	_ac_cord_visual.name = "ACCordVisual"
	_ext_cables_root.add_child(_ac_cord_visual)
	_dp_cable_visual = Node3D.new()
	_dp_cable_visual.name = "DPCableVisual"
	_ext_cables_root.add_child(_dp_cable_visual)
	_kb_cable_visual = Node3D.new()
	_kb_cable_visual.name = "KeyboardCableVisual"
	_ext_cables_root.add_child(_kb_cable_visual)


func _chassis_local(world_pos: Vector3) -> Vector3:
	return _game.chassis_node.global_transform.affine_inverse() * world_pos


func refresh() -> void:
	if not is_instance_valid(_game) or not is_instance_valid(_backside_root):
		return
	var procs: RefCounted = _game.manual_training.procedures
	var psu_installed: bool = _game.installed.has(&"psu")
	var board_installed: bool = _game.installed.has(&"board")

	# 1) Back-side PSU modular plugs + back-side routed cable looms
	for cid: StringName in MODULAR_CABLES:
		var plug: Node3D = _psu_modular_plugs.get(cid)
		if is_instance_valid(plug):
			plug.visible = psu_installed
			var plugged: bool = psu_modular_plugged.get(cid, true)
			plug.position = plug.get_meta(&"seated_pos") if plugged else plug.get_meta(&"unplugged_pos")
		_rebuild_backside_loom(cid, psu_installed and psu_modular_plugged.get(cid, true))

	# 2) Direct 3D front-panel & front-fan pigtails (visible when board installed & not yet connected)
	for cid: StringName in DIRECT_FRONT_IO:
		var pigtail: Node3D = _front_io_pigtails.get(cid)
		if not is_instance_valid(pigtail):
			continue
		var spec: Dictionary = DIRECT_FRONT_IO[cid]
		var target: StringName = procs.placed_target(int(spec.step), cid)
		pigtail.visible = board_installed and target == &""
		_rebuild_backside_front_io_loom(cid, board_installed)

	# 3) Physical PSU rocker switch pose & indicator
	refresh_psu_rocker()

	# 4) 3D External Cables (AC C13 cord, DisplayPort cable, USB keyboard cable)
	_rebuild_external_cables(procs, psu_installed, board_installed)


## Menu actions must update this even while the chassis is stationary.
func refresh_psu_rocker() -> void:
	if not is_instance_valid(psu_rocker_pivot):
		return
	var switch_on: bool = _game.manual_training.procedures.has_placement(52, &"psu_switch", &"switch_i")
	psu_rocker_pivot.get_parent().visible = _game.installed.has(&"psu")
	psu_rocker_pivot.rotation.y = deg_to_rad(18.0 if switch_on else -18.0)
	if psu_rocker_led_mat != null:
		psu_rocker_led_mat.albedo_color = Color("c94438") if switch_on else Color("34393e")
		psu_rocker_led_mat.emission_enabled = switch_on
		psu_rocker_led_mat.emission = Color("e05644")
		psu_rocker_led_mat.emission_energy_multiplier = 0.45 if switch_on else 0.0


func _rebuild_backside_loom(cid: StringName, active: bool) -> void:
	if _backside_looms.has(cid) and is_instance_valid(_backside_looms[cid]):
		_backside_looms[cid].free()
		_backside_looms.erase(cid)
	if not active:
		return
	var spec: Dictionary = MODULAR_CABLES[cid]
	var gid: StringName = routed_grommets.get(cid, spec.grommet)
	var grommet: Node3D = _grommet_markers.get(gid)
	var plug: Node3D = _psu_modular_plugs.get(cid)
	if grommet == null or plug == null:
		return
	var loom := Node3D.new()
	loom.name = "BackLoom_" + String(cid)
	_backside_root.add_child(loom)
	_backside_looms[cid] = loom
	var p0: Vector3 = plug.position
	var p3: Vector3 = grommet.position + Vector3(0.0, -0.012, 0.0)
	var channel_y := minf(p0.y, p3.y) - 0.008
	var spine_x := _grommet_markers[&"Grommet_ATX24"].position.x + 0.026 if _grommet_markers.has(&"Grommet_ATX24") else p3.x
	var p1 := Vector3(spine_x, channel_y, p0.z)
	var p2 := Vector3(spine_x, channel_y, p3.z)
	_add_polyline(loom, [p0, p1, p2, p3, grommet.position], float(spec.radius), spec.color)


func _rebuild_backside_front_io_loom(cid: StringName, board_installed: bool) -> void:
	var key := StringName("fio_" + String(cid))
	if _backside_looms.has(key) and is_instance_valid(_backside_looms[key]):
		_backside_looms[key].free()
		_backside_looms.erase(key)
	if not board_installed:
		return
	var spec: Dictionary = DIRECT_FRONT_IO[cid]
	var gid: StringName = routed_grommets.get(cid, spec.grommet)
	var grommet: Node3D = _grommet_markers.get(gid)
	var front_anchor: Node3D = _grommet_markers.get(&"Grommet_FrontFans")
	if grommet == null or front_anchor == null:
		return
	var loom := Node3D.new()
	loom.name = "BackFrontIOLoom_" + String(cid)
	_backside_root.add_child(loom)
	_backside_looms[key] = loom
	var start := front_anchor.position + Vector3(0.0, -0.018, 0.0)
	var mid := Vector3(front_anchor.position.x - 0.04, start.y, grommet.position.z)
	_add_polyline(loom, [start, mid, grommet.position + Vector3(0.0, -0.012, 0.0), grommet.position], 0.0019, spec.color)


func _rebuild_external_cables(procs: RefCounted, psu_installed: bool, board_installed: bool) -> void:
	for node in [_ac_cord_visual, _dp_cable_visual, _kb_cable_visual]:
		if is_instance_valid(node):
			for child in node.get_children():
				child.free()

	# AC C13 Mains Cord
	var ac_plugged: bool = psu_installed and procs.has_placement(52, &"ac_cord", &"psu_ac")
	if ac_plugged and is_instance_valid(psu_ac_port):
		var wall := Vector3(0.02, 0.892, 0.34)
		var port := psu_ac_port.global_position
		var back: Vector3 = port + (_game.chassis_node.global_basis * Vector3(-0.048, 0.0, 0.0))
		var mid := Vector3(lerpf(wall.x, back.x, 0.5), maxf(0.896, minf(wall.y, back.y)), lerpf(wall.z, back.z, 0.5))
		_add_plug_cap(_ac_cord_visual, port, Vector3(0.022, 0.016, 0.024), Color("1a1e22"))
		_add_polyline(_ac_cord_visual, [wall, mid, back, port], 0.0042, Color("1c2024"))

	# DisplayPort Cable (GPU DP or mis-plugged Board DP)
	var dp_target: StringName = procs.placed_target(52, &"video_cable")
	var dp_port: Marker3D = null
	if dp_target == &"gpu_dp" and _game.installed.has(&"gpu"):
		dp_port = gpu_dp_port
	elif dp_target == &"board_dp" and board_installed:
		dp_port = board_dp_port
	if dp_port != null and is_instance_valid(dp_port):
		var mon_pos := Vector3(-0.36, 1.05, -0.42)
		if is_instance_valid(_game.guide_display) and is_instance_valid(_game.guide_display._monitor):
			mon_pos = _game.guide_display._monitor.global_position + Vector3(0.0, -0.04, -0.04)
		var port := dp_port.global_position
		var back: Vector3 = port + (_game.chassis_node.global_basis * Vector3(-0.052, 0.0, 0.0))
		var arch := Vector3(lerpf(mon_pos.x, back.x, 0.5), maxf(0.94, minf(mon_pos.y, back.y)), -0.34)
		_add_plug_cap(_dp_cable_visual, port, Vector3(0.020, 0.012, 0.016), Color("252c32"))
		_add_polyline(_dp_cable_visual, [mon_pos, arch, back, port], 0.0034, Color("2d363e"))

	# USB Keyboard Cable
	var kb_plugged: bool = board_installed and procs.has_placement(52, &"keyboard", &"rear_usb")
	if kb_plugged and is_instance_valid(board_usb_port):
		var desk_kb := Vector3(-0.28, 0.892, 0.34)
		var port := board_usb_port.global_position
		var back: Vector3 = port + (_game.chassis_node.global_basis * Vector3(-0.042, 0.0, 0.0))
		var mid := Vector3(lerpf(desk_kb.x, back.x, 0.55), 0.905, lerpf(desk_kb.z, back.z, 0.45))
		_add_plug_cap(_kb_cable_visual, port, Vector3(0.016, 0.008, 0.013), Color("2d3740"))
		_add_polyline(_kb_cable_visual, [desk_kb, mid, back, port], 0.0022, Color("3c4852"))


func _add_plug_cap(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	box.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.55
	box.material_override = mat
	box.position = at
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(box)


func _add_polyline(parent: Node3D, pts: Array, radius: float, color: Color) -> void:
	for i in range(1, pts.size()):
		_add_tube(parent, pts[i - 1], pts[i], radius, color)


func _add_tube(parent: Node3D, a: Vector3, b: Vector3, radius: float, color: Color) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 0.0005:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 8
	mesh.rings = 0
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.72
	node.material_override = mat
	node.transform = Transform3D(Basis(Quaternion(Vector3.UP, delta / length)), (a + b) * 0.5)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


# --- Player 3D Interaction Actions ---

func modular_grommet_marker(cable_id: StringName) -> Node3D:
	if not MODULAR_CABLES.has(cable_id):
		return null
	var id: StringName = routed_grommets.get(cable_id, MODULAR_CABLES[cable_id].grommet)
	return _grommet_markers.get(id)


func route_cable_grommet(cable_id: StringName, grommet_id: StringName) -> bool:
	if MachineSync.guard_live_power(_game, "调整背线孔走线"):
		return false
	if not _grommet_markers.has(grommet_id):
		return false
	if _game.machine != null and _game.machine.cables.has(cable_id):
		var c = _game.machine.cables[cable_id]
		if not c.allowed_grommets.is_empty() and grommet_id not in c.allowed_grommets:
			_game.status.text = "%s 不适合从 %s 穿出。" % [c.label, GROMMET_LABELS.get(grommet_id, String(grommet_id))]
			return false
	var previous: StringName = routed_grommets.get(cable_id, &"")
	routed_grommets[cable_id] = grommet_id
	_game.refresh_parts()
	_game.status.text = "已将 %s 改道至背线孔：%s。" % [
		MODULAR_CABLES.get(cable_id, DIRECT_FRONT_IO.get(cable_id, {"label": String(cable_id)})).label,
		GROMMET_LABELS.get(grommet_id, String(grommet_id)),
	]
	if MODULAR_CABLES.has(cable_id) and previous != grommet_id:
		modular_route_changed.emit(cable_id, grommet_id)
	return true


func cycle_cable_grommet(cable_id: StringName) -> bool:
	if _game.machine == null or not _game.machine.cables.has(cable_id):
		return false
	var allowed: Array = _game.machine.cables[cable_id].allowed_grommets
	if allowed.size() <= 1:
		var single: StringName = routed_grommets.get(cable_id, allowed[0] if not allowed.is_empty() else &"Grommet_ATX24")
		_game.status.text = "%s 已理顺穿过 %s。" % [_game.machine.cables[cable_id].label, GROMMET_LABELS.get(single, String(single))]
		return true
	var cur: StringName = routed_grommets.get(cable_id, allowed[0])
	var next_idx := (allowed.find(cur) + 1) % allowed.size()
	return route_cable_grommet(cable_id, allowed[next_idx])


func set_psu_modular_end(cable_id: StringName, plugged: bool) -> bool:
	if not MODULAR_CABLES.has(cable_id):
		return false
	if MachineSync.guard_live_power(_game, "拔插电源模组端线头"):
		return false
	if not _game.installed.has(&"psu"):
		_game.status.text = "请先安装电源再操作模组接口。"
		return false
	# Leave the PSU end in place if the device lead cannot return to its parked pose.
	if not plugged and _game.connected.has(cable_id) and not _game.disconnect_cable(cable_id):
		return false
	psu_modular_plugged[cable_id] = plugged
	_game.refresh_parts()
	var lbl: String = MODULAR_CABLES[cable_id].label
	_game.status.text = "%s 电源模组端已扣紧。" % lbl if plugged else "%s 电源模组端已拔出。" % lbl
	return true


func toggle_psu_modular_end(cable_id: StringName) -> bool:
	return set_psu_modular_end(cable_id, not psu_modular_plugged.get(cable_id, true))


func is_psu_modular_plugged(cable_id: StringName) -> bool:
	return psu_modular_plugged.get(cable_id, true)


func toggle_front_io_cable(source_id: StringName, target_override: StringName = &"") -> bool:
	if not DIRECT_FRONT_IO.has(source_id):
		return false
	if MachineSync.guard_live_power(_game, "拔插前面板/前风扇跳线"):
		return false
	if not _game.installed.has(&"board"):
		_game.status.text = "先将主板安装到机箱，再接入机箱跳线。"
		return false
	var spec: Dictionary = DIRECT_FRONT_IO[source_id]
	var step: int = int(spec.step)
	var procs: RefCounted = _game.manual_training.procedures
	var current: StringName = procs.placed_target(step, source_id)
	if current != &"" and target_override == &"":
		procs.remove_placement(step, source_id, current)
		_game.status.text = "已拔下 %s。" % spec.label
	else:
		var target: StringName = target_override if target_override != &"" else spec.target
		# For front fans, auto-pick the unoccupied SYS_FAN2 / SYS_FAN3 socket if default is taken.
		if target_override == &"" and source_id in [&"fan_front_top", &"fan_front_bottom"]:
			var other := &"fan_front_bottom" if source_id == &"fan_front_top" else &"fan_front_top"
			var other_used: StringName = procs.placed_target(48, other)
			if other_used == target:
				target = &"sys_fan3" if target == &"sys_fan2" else &"sys_fan2"
		if current != &"":
			procs.remove_placement(step, source_id, current)
		procs._record_placement(step, source_id, target)
		_game.status.text = "%s 已直接接入主板 %s。" % [spec.label, String(target).to_upper()]
	if is_instance_valid(_game.front_io):
		_game.front_io.refresh()
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func toggle_psu_rocker() -> bool:
	if not _game.installed.has(&"psu"):
		_game.status.text = "请先安装电源。"
		return false
	var procs: RefCounted = _game.manual_training.procedures
	var currently_on: bool = procs.has_placement(52, &"psu_switch", &"switch_i")
	if currently_on:
		procs.remove_placement(52, &"psu_switch", &"switch_i")
	else:
		procs._record_placement(52, &"psu_switch", &"switch_i")
	_game.confirm_psu_rocker_change(currently_on)
	_game.status.text = "电源总开关已拨至 O（已切断市电）。" if currently_on else "电源总开关已拨至 I（通电就绪）。"
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func toggle_ac_cord() -> bool:
	if not _game.installed.has(&"psu"):
		_game.status.text = "请先安装电源再连接交流电源线。"
		return false
	var procs: RefCounted = _game.manual_training.procedures
	var plugged: bool = procs.has_placement(52, &"ac_cord", &"psu_ac")
	if plugged:
		procs.remove_placement(52, &"ac_cord", &"psu_ac")
		if _game.powered:
			_game.turn_power_off()
		_game.status.text = "已拔下电源后部交流电源线（AC C13）。"
	else:
		procs._record_placement(52, &"ac_cord", &"psu_ac")
		_game.status.text = "交流电源线（AC C13）已插入电源后部入口。"
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func toggle_dp_cable(target: StringName = &"gpu_dp") -> bool:
	var procs: RefCounted = _game.manual_training.procedures
	var cur: StringName = procs.placed_target(52, &"video_cable")
	if cur != &"" and (target == cur or target == &""):
		procs.remove_placement(52, &"video_cable", cur)
		_game.status.text = "已拔下 DisplayPort 显示线。"
	else:
		if target == &"gpu_dp" and not _game.installed.has(&"gpu"):
			_game.status.text = "请先安装显卡，再插独显 DisplayPort 显示线。"
			return false
		if target == &"board_dp" and not _game.installed.has(&"board"):
			_game.status.text = "请先安装主板。"
			return false
		if cur != &"":
			procs.remove_placement(52, &"video_cable", cur)
		procs._record_placement(52, &"video_cable", target)
		if procs.placed_target(52, &"monitor") == &"":
			procs._record_placement(52, &"monitor", &"monitor_dp_input")
		_game.status.text = "DisplayPort 显示线已接入独显 DP 输出（显示器已切至 DP）。" if target == &"gpu_dp" else "DisplayPort 显示线已接入主板核显 DP 口（注意：独显平台应接显卡口）。"
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func toggle_keyboard_cable() -> bool:
	if not _game.installed.has(&"board"):
		_game.status.text = "请先安装主板再接后置 USB 键盘。"
		return false
	var procs: RefCounted = _game.manual_training.procedures
	if procs.has_placement(52, &"keyboard", &"rear_usb"):
		procs.remove_placement(52, &"keyboard", &"rear_usb")
		_game.status.text = "已拔下后置 USB 键盘。"
	else:
		procs._record_placement(52, &"keyboard", &"rear_usb")
		_game.status.text = "USB 键盘已接入主板后置 USB 口。"
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func toggle_monitor_input() -> bool:
	var procs: RefCounted = _game.manual_training.procedures
	var is_dp: bool = procs.has_placement(52, &"monitor", &"monitor_dp_input")
	procs.remove_placement(52, &"monitor", procs.placed_target(52, &"monitor"))
	if is_dp:
		procs._record_placement(52, &"monitor", &"monitor_hdmi_input")
		_game.status.text = "显示器输入已切换为 HDMI。"
	else:
		procs._record_placement(52, &"monitor", &"monitor_dp_input")
		_game.status.text = "显示器输入已切换为 DisplayPort。"
	_game.refresh_parts()
	_game.refresh_work_order()
	return true


func collect_desktop_hotspots(list: Array[Dictionary]) -> void:
	if not is_instance_valid(_game) or not is_instance_valid(_rear_ports_root):
		return
	var procs: RefCounted = _game.manual_training.procedures

	# Rear PSU rocker + AC inlet + GPU DP + Rear USB (low priority so internal screws win when closer)
	if _game.installed.has(&"psu") and is_instance_valid(psu_rocker_pivot):
		var switch_on: bool = procs.has_placement(52, &"psu_switch", &"switch_i")
		list.append({
			"kind": &"toggle_psu_rocker",
			"pos": psu_rocker_pivot.global_position,
			"normal": -_game.chassis_node.global_basis.x.normalized(),
			"hit_radius": 0.016,
			"min_px": 20.0,
			"max_px": 46.0,
			"priority": 2,
			"focus_dist": 0.30,
			"prompt": "[左键] 电源总开关拨至 O（关断）" if switch_on else "[左键] 电源总开关拨至 I（通电）",
		})
		var ac_on: bool = procs.has_placement(52, &"ac_cord", &"psu_ac")
		list.append({
			"kind": &"toggle_ac_cord",
			"pos": psu_ac_port.global_position,
			"normal": -_game.chassis_node.global_basis.x.normalized(),
			"hit_radius": 0.018,
			"min_px": 20.0,
			"max_px": 48.0,
			"priority": 2,
			"focus_dist": 0.32,
			"prompt": "[左键] 拔下交流电源线（AC C13）" if ac_on else "[左键] 插入交流电源线（AC C13）",
		})

	if _game.installed.has(&"gpu") and is_instance_valid(gpu_dp_port):
		var dp_on: bool = procs.has_placement(52, &"video_cable", &"gpu_dp")
		list.append({
			"kind": &"toggle_dp_cable",
			"target": &"gpu_dp",
			"pos": gpu_dp_port.global_position,
			"normal": -_game.chassis_node.global_basis.x.normalized(),
			"hit_radius": 0.016,
			"min_px": 20.0,
			"max_px": 46.0,
			"priority": 2,
			"focus_dist": 0.32,
			"prompt": "[左键] 拔下独显 DisplayPort 线" if dp_on else "[左键] 插入独显 DisplayPort 线",
		})

	if _game.installed.has(&"board") and is_instance_valid(board_usb_port):
		var kb_on: bool = procs.has_placement(52, &"keyboard", &"rear_usb")
		list.append({
			"kind": &"toggle_keyboard_cable",
			"pos": board_usb_port.global_position,
			"normal": -_game.chassis_node.global_basis.x.normalized(),
			"hit_radius": 0.015,
			"min_px": 18.0,
			"max_px": 42.0,
			"priority": 1,
			"focus_dist": 0.32,
			"prompt": "[左键] 拔下后置 USB 键盘" if kb_on else "[左键] 插入后置 USB 键盘",
		})

	# Direct 3D front-panel & front-fan pigtails when board is installed and not in magnified FrontIOStation
	if not _game.powered and _game.installed.has(&"board") and (not is_instance_valid(_game.front_io) or not _game.front_io.is_active()):
		for cid: StringName in DIRECT_FRONT_IO:
			var pigtail: Node3D = _front_io_pigtails.get(cid)
			if not is_instance_valid(pigtail) or not pigtail.visible:
				continue
			var spec: Dictionary = DIRECT_FRONT_IO[cid]
			list.append({
				"kind": &"toggle_direct_front_io",
				"cable_id": cid,
				"pos": pigtail.global_position,
				"normal": _game.chassis_node.global_basis.y.normalized(),
				"hit_radius": 0.012,
				"min_px": 18.0,
				"max_px": 40.0,
				"priority": 2,
				"focus_dist": 0.28,
				"prompt": "[左键] 直接插接 %s（或点主板针位）" % spec.label,
			})

	# Back-side cable routing & PSU modular plug sockets when viewing FLAT_BACK posture
	if not _game.powered and _game.chassis_posture == PCMachine.ChassisPosture.FLAT_BACK and _game.installed.has(&"psu"):
		for cid: StringName in MODULAR_CABLES:
			var plug: Node3D = _psu_modular_plugs.get(cid)
			if not is_instance_valid(plug) or not plug.visible:
				continue
			var plugged: bool = psu_modular_plugged.get(cid, true)
			list.append({
				"kind": &"toggle_psu_modular_end",
				"cable_id": cid,
				"pos": plug.global_position,
				"normal": -_game.chassis_node.global_basis.y.normalized(),
				"hit_radius": 0.016,
				"min_px": 22.0,
				"max_px": 50.0,
				"priority": 3,
				"focus_dist": 0.32,
				"prompt": "[左键] 拔出电源端 %s" % MODULAR_CABLES[cid].label if plugged else "[左键] 扣紧电源端 %s" % MODULAR_CABLES[cid].label,
			})
			var gid: StringName = routed_grommets.get(cid, MODULAR_CABLES[cid].grommet)
			var gnode := modular_grommet_marker(cid)
			if is_instance_valid(gnode):
				list.append({
					"kind": &"cycle_cable_grommet",
					"cable_id": cid,
					"pos": gnode.global_position,
					"normal": -_game.chassis_node.global_basis.y.normalized(),
					"hit_radius": 0.018,
					"min_px": 22.0,
					"max_px": 52.0,
					"priority": 2,
					"focus_dist": 0.34,
					"prompt": "[左键] 调整背线走线孔 · %s（当前：%s）" % [MODULAR_CABLES[cid].label, GROMMET_LABELS.get(gid, String(gid))],
				})
