extends RefCounted
## Bidirectional runtime bridge between the 3D Workbench scene and the pure-logic PCMachine core.
## Synchronizes all parts, fasteners, mechanisms, cables, surface states, and enforces
## hardcore reversible physics (live-power PSU overcurrent trip + chassis-flip gravity slip).

const PCMachine := preload("res://core/pc_machine.gd")
const MountablePart := preload("res://core/primitives/mountable_part.gd")
const FastenerPrimitive := preload("res://core/primitives/fastener.gd")
const BoardScrew := preload("res://assembly/mounts/board_screw.gd")
const M2Cover := preload("res://assembly/mounts/precision_m2_cover.gd")
const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")

# Machine cable ID -> [procedure step, workbench connector ID].
const PROCEDURAL_CABLES := {
	&"power_sw": [45, &"power_sw"],
	&"hd_audio": [46, &"hd_audio"],
	&"usb_a_lead": [47, &"usb_a_lead"],
	&"usb_c_lead": [47, &"usb_c_lead"],
	&"fan_front_top": [48, &"fan_front_top"],
	&"fan_front_bottom": [48, &"fan_front_bottom"],
	&"ac_cord": [52, &"ac_cord"],
	&"dp_cable": [52, &"video_cable"],
	&"usb_keyboard": [52, &"keyboard"],
}


## Mirror the live 3D Workbench state into game.machine so PCMachine stays the single source of truth
## for POST/EZ Debug LED, thermal telemetry, scorecard, gravity-slip checks, and manual/service modes.
static func sync_to_machine(game: Node3D) -> void:
	if not is_instance_valid(game) or game.machine == null:
		return
	var m = game.machine
	var precision: Node3D = game.precision
	var has_precision := is_instance_valid(precision)

	# 1. Core mountable parts
	var part_map := {
		&"standoff": game.installed.has(&"standoff"),
		&"board": game.installed.has(&"board"),
		&"cpu": game.installed.has(&"cpu"),
		&"ram_a": game.installed.has(&"ram_a"),
		&"ram_b": game.installed.has(&"ram_b"),
		&"ssd": game.installed.has(&"ssd"),
		&"cooler_tower": game.installed.has(&"cooler"),
		&"cooler_fan": game.installed.has(&"cooler") and not game.cooler_fan_removed,
		&"gpu": game.installed.has(&"gpu"),
		&"psu": game.installed.has(&"psu"),
		&"fan": game.installed.has(&"fan"),
		&"gpu_cover_0": not game.gpu_covers_removed and not game.installed.has(&"gpu"),
		&"gpu_cover_1": not game.gpu_covers_removed and not game.installed.has(&"gpu"),
	}
	if is_instance_valid(game.delivery_panels):
		part_map[&"glass_panel"] = game.delivery_panels.glass_panel.visible
		part_map[&"cable_panel"] = game.delivery_panels.cable_panel.visible
	for pid: StringName in part_map:
		if m.parts.has(pid):
			m.parts[pid].state = MountablePart.State.MOUNTED if part_map[pid] else MountablePart.State.TRAY

	# 2. M.2 cover & Noctua AM5 cooler mount kit sub-parts
	if has_precision and is_instance_valid(precision.controls):
		var m2: Node3D = precision.controls.m2_cover
		if is_instance_valid(m2) and m.parts.has(&"m2_cover"):
			var cover_on: bool = m2._location == M2Cover.Location.FACTORY or m2._location == M2Cover.Location.REFITTED
			m.parts[&"m2_cover"].state = MountablePart.State.MOUNTED if cover_on else MountablePart.State.TRAY
			if m.surfaces.has(&"m2_liner"):
				var s_m2 = m.surfaces[&"m2_liner"]
				s_m2.reset()
				if bool(m2.liner_peeled):
					s_m2.complete_all()
			for i in mini(2, m2.screws.size()):
				var fid := StringName("m2_cover_screw_%d" % i)
				if m.fasteners.has(fid):
					var f = m.fasteners[fid]
					var sc = m2.screws[i]
					var ratio := clampf(float(sc.depth) / maxf(0.0001, float(sc.travel)), 0.0, 1.0)
					f.depth = f.travel * ratio
					f.location = FastenerPrimitive.Location.SEATED if cover_on else FastenerPrimitive.Location.TRAY
		var cm: Node3D = precision.controls.cooler_mount
		if is_instance_valid(cm):
			for i in mini(2, cm._stock_rails.size()):
				var pid := StringName("stock_rail_%d" % i)
				if m.parts.has(pid):
					m.parts[pid].state = MountablePart.State.MOUNTED if cm._stock_rails[i].state == CoolerMount.State.ON_BOARD else MountablePart.State.TRAY
			for i in mini(4, cm._stock_screws.size()):
				var fid := StringName("stock_screw_%d" % i)
				if m.fasteners.has(fid):
					var sc = cm._stock_screws[i]
					var on_board: bool = sc.state == CoolerMount.State.ON_BOARD or sc.state == CoolerMount.State.LOOSE or sc.state == CoolerMount.State.FIXED
					m.fasteners[fid].location = FastenerPrimitive.Location.SEATED if on_board else FastenerPrimitive.Location.TRAY
					m.fasteners[fid].depth = m.fasteners[fid].travel if sc.state == CoolerMount.State.ON_BOARD else 0.0
			for i in mini(4, cm._spacers.size()):
				var pid := StringName("spacer_%d" % i)
				if m.parts.has(pid):
					m.parts[pid].state = MountablePart.State.MOUNTED if cm._spacers[i].state == CoolerMount.State.ON_BOARD else MountablePart.State.TRAY
			for i in mini(2, cm._bridges.size()):
				var pid := &"bridge_north" if i == 0 else &"bridge_south"
				if m.parts.has(pid):
					m.parts[pid].state = MountablePart.State.MOUNTED if cm._bridges[i].state == CoolerMount.State.ON_BOARD else MountablePart.State.TRAY
			for i in mini(4, cm._kit_screws.size()):
				var fid := StringName("kit_screw_%d" % i)
				if m.fasteners.has(fid):
					var sc = cm._kit_screws[i]
					var on_board: bool = sc.state == CoolerMount.State.ON_BOARD or sc.state == CoolerMount.State.FIXED
					m.fasteners[fid].location = FastenerPrimitive.Location.SEATED if on_board else FastenerPrimitive.Location.TRAY
					m.fasteners[fid].depth = m.fasteners[fid].travel if sc.state == CoolerMount.State.FIXED else 0.0
		if m.surfaces.has(&"cpu_paste"):
			var s_paste = m.surfaces[&"cpu_paste"]
			s_paste.reset()
			for site_idx: int in precision.controls.filled_sites:
				s_paste.apply_site(site_idx)

	# 3. Surface states: AM5 socket cap & cooler base protective guard (complete == removed/peeled)
	if m.surfaces.has(&"am5_socket_cap"):
		var s_cap = m.surfaces[&"am5_socket_cap"]
		s_cap.reset()
		if not bool(game.am5_cap_installed):
			s_cap.complete_all()
	if m.surfaces.has(&"cooler_base_guard"):
		var s_guard = m.surfaces[&"cooler_base_guard"]
		s_guard.reset()
		if bool(game.cooler_base_guard_removed):
			s_guard.complete_all()

	# 4. Standoff thread, motherboard screws (9) and mount fasteners (cooler/gpu/psu/fan)
	if m.fasteners.has(&"standoff_thread"):
		var sf = m.fasteners[&"standoff_thread"]
		var has_standoff: bool = game.installed.has(&"standoff")
		sf.location = FastenerPrimitive.Location.SEATED if has_standoff else FastenerPrimitive.Location.TRAY
		sf.depth = sf.travel if has_standoff else 0.0
	for i in game.screw_targets.size():
		var fid := StringName("board_screw_%d" % i)
		if not m.fasteners.has(fid):
			continue
		var f = m.fasteners[fid]
		if game.occupied_screw_holes.has(i):
			var screw: BoardScrew = game.occupied_screw_holes[i]
			f.location = FastenerPrimitive.Location.SEATED
			f.depth = f.travel if screw.state == BoardScrew.State.FASTENED else 0.0
		else:
			f.location = FastenerPrimitive.Location.TRAY
			f.depth = 0.0
	if has_precision and is_instance_valid(precision.tools):
		var mount_map := {
			&"cooler": "cooler_spring_",
			&"gpu": "gpu_screw_",
			&"psu": "psu_screw_",
			&"fan": "fan_screw_",
		}
		for part_key: StringName in mount_map:
			var prefix: String = mount_map[part_key]
			var entries: Array = precision.tools.mount_fasteners.get(part_key, [])
			var mounted: bool = game.installed.has(part_key)
			for idx in entries.size():
				var fid := StringName("%s%d" % [prefix, idx])
				if not m.fasteners.has(fid):
					continue
				var entry = entries[idx]
				var mf = m.fasteners[fid]
				mf.location = FastenerPrimitive.Location.SEATED if mounted else FastenerPrimitive.Location.TRAY
				mf.depth = mf.travel * clampf(float(entry.depth) / maxf(0.0001, float(entry.travel)), 0.0, 1.0) if mounted else 0.0

	# 5. Mechanisms (AM5 lever, DIMM clips, M.2 rotary latch, PCIe clip, PSU rocker)
	if m.mechanisms.has(&"am5_lever"):
		m.mechanisms[&"am5_lever"].open = bool(game.cpu_latch_open)
	if m.mechanisms.has(&"m2_latch"):
		m.mechanisms[&"m2_latch"].open = not bool(game.ssd_fastened)
	if has_precision:
		if m.mechanisms.has(&"pcie_clip"):
			m.mechanisms[&"pcie_clip"].open = bool(precision.pcie_clip_open)
		if m.mechanisms.has(&"dimm_a2_north"):
			m.mechanisms[&"dimm_a2_north"].open = precision.ram_clip_open(&"ram_a", 0)
		if m.mechanisms.has(&"dimm_a2_south"):
			m.mechanisms[&"dimm_a2_south"].open = precision.ram_clip_open(&"ram_a", 1)
		if m.mechanisms.has(&"dimm_b2_north"):
			m.mechanisms[&"dimm_b2_north"].open = precision.ram_clip_open(&"ram_b", 0)
		if m.mechanisms.has(&"dimm_b2_south"):
			m.mechanisms[&"dimm_b2_south"].open = precision.ram_clip_open(&"ram_b", 1)

	# 6. Cables (6 internal + 6 front-IO/front-fan + 3 external + grommets + modular PSU ends)
	var cable_sockets := {
		&"board": &"atx_24pin",
		&"cpu_1": &"cpu_eps1",
		&"cpu_2": &"cpu_eps2",
		&"gpu": &"gpu_16pin",
		&"cpu_fan": &"cpu_fan1",
		&"rear_fan": &"sys_fan1",
	}
	var phys = game.get("physical_cables")
	for cid: StringName in cable_sockets:
		if not m.cables.has(cid):
			continue
		var c = m.cables[cid]
		if c.double_ended:
			var psu_ok: bool = not is_instance_valid(phys) or phys.is_psu_modular_plugged(cid)
			c.source_connected_socket = c.source_socket_ids[0] if (psu_ok and not c.source_socket_ids.is_empty()) else &""
		if is_instance_valid(phys) and phys.routed_grommets.has(cid):
			c.routed_grommet = phys.routed_grommets[cid]
		c.connected_socket = cable_sockets[cid] if game.connected.has(cid) else &""

	if game.manual_training != null and game.manual_training.procedures != null:
		var procs = game.manual_training.procedures
		for cid: StringName in PROCEDURAL_CABLES:
			if not m.cables.has(cid):
				continue
			var c = m.cables[cid]
			var row: Array = PROCEDURAL_CABLES[cid]
			c.connected_socket = procs.placed_target(int(row[0]), row[1])
			if is_instance_valid(phys) and phys.routed_grommets.has(row[1]):
				c.routed_grommet = phys.routed_grommets[row[1]]
		if m.mechanisms.has(&"psu_switch"):
			m.mechanisms[&"psu_switch"].open = procs.has_placement(52, &"psu_switch", &"switch_i")

	m.powered = bool(game.powered)
	m.posture = game.chassis_posture


## Apply the core's unplug effects, not a second gameplay route/parking command.
static func apply_cable_detach(game: Node3D, detached: Dictionary, external: Array) -> void:
	var procs = game.manual_training.procedures
	var device_ids: Array = detached.get("devices", []) + external
	for cid: StringName in device_ids:
		if game.connected.erase(cid):
			game._cable_paths.erase(cid)
		if PROCEDURAL_CABLES.has(cid):
			var row: Array = PROCEDURAL_CABLES[cid]
			var target: StringName = procs.placed_target(row[0], row[1])
			if target != &"":
				procs.remove_placement(row[0], row[1], target)
	if is_instance_valid(game.physical_cables):
		for cid: StringName in detached.get("sources", []):
			game.physical_cables.psu_modular_plugged[cid] = false
	if detached.get("psu_slipped", false):
		_reset_psu_rocker_placement(procs)
	if detached.get("cuts_power", false) and game.powered:
		game.turn_power_off()


static func _reset_psu_rocker_placement(procs: RefCounted) -> void:
	procs.remove_placement(52, &"psu_switch", &"switch_i")
	if procs.delivery_shutdown():
		procs.remove_placement(54, &"psu_switch", &"switch_i")


## Hardcore live-power guard: touching internal hardware/fasteners/cables while powered ON
## immediately trips the PSU overcurrent protection (alarm + instant power off, no permanent damage).
static func guard_live_power(game: Node3D, action_label: String) -> bool:
	if not is_instance_valid(game) or not game.powered:
		return false
	sync_to_machine(game)
	game.powered = false
	_reset_psu_rocker_placement(game.manual_training.procedures)
	game.machine._trigger_live_trip(action_label)
	if is_instance_valid(game.power_light):
		game.power_light.material_override = game.make_material(Color("ae742d"))
	if is_instance_valid(game.feedback) and game.feedback.has_method(&"play_click"):
		game.feedback.play_click(0.95, 0.55)
	if is_instance_valid(game.status):
		game.status.text = "⚠ 带电操作触发电源保护跳闸！已立即自动断电（%s），请断电后操作。" % action_label
	game.refresh_parts()
	return true
