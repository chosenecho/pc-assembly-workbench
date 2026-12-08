extends RefCounted
## Layer 1: Single source of truth for the physical PC build, electrical chain,
## POST diagnostics, thermal/fan simulation, hardcore physical safety events,
## and result-based assessment scoring.

const MountablePart := preload("res://core/primitives/mountable_part.gd")
const FastenerPrimitive := preload("res://core/primitives/fastener.gd")
const MechanismPrimitive := preload("res://core/primitives/mechanism.gd")
const CableHarnessPrimitive := preload("res://core/primitives/cable_harness.gd")
const SurfaceStatePrimitive := preload("res://core/primitives/surface_state.gd")

signal state_changed()
signal posture_changed(posture: int)
signal live_fault_tripped(reason: String)
signal parts_slipped(slipped_ids: Array[StringName], reason: String)

enum ChassisPosture { FLAT_BOARD, FLAT_BACK, UPRIGHT }

const CPU_HOT_C := 80
const SSD_HOT_C := 70
const POSTURE_LABELS := {
	ChassisPosture.FLAT_BOARD: "平放 · 主板面",
	ChassisPosture.FLAT_BACK: "平放 · 背线面",
	ChassisPosture.UPRIGHT: "竖立 · 交付态",
}

var parts: Dictionary[StringName, MountablePart] = {}
var fasteners: Dictionary[StringName, FastenerPrimitive] = {}
var mechanisms: Dictionary[StringName, MechanismPrimitive] = {}
var cables: Dictionary[StringName, CableHarnessPrimitive] = {}
var surfaces: Dictionary[StringName, SurfaceStatePrimitive] = {}

var posture: ChassisPosture = ChassisPosture.FLAT_BOARD
var powered: bool = false
var tripped: bool = false
var last_event: String = ""
var handling_incidents: Array[Dictionary] = []


func register_part(config: Dictionary) -> MountablePart:
	var p := MountablePart.create(config)
	parts[p.id] = p
	return p


func register_fastener(config: Dictionary) -> FastenerPrimitive:
	var f := FastenerPrimitive.create(config)
	fasteners[f.id] = f
	return f


func register_mechanism(config: Dictionary) -> MechanismPrimitive:
	var m := MechanismPrimitive.create(config)
	mechanisms[m.id] = m
	return m


func register_cable(config: Dictionary) -> CableHarnessPrimitive:
	var c := CableHarnessPrimitive.create(config)
	cables[c.id] = c
	return c


func register_surface(config: Dictionary) -> SurfaceStatePrimitive:
	var s := SurfaceStatePrimitive.create(config)
	surfaces[s.id] = s
	return s


func reset() -> void:
	posture = ChassisPosture.FLAT_BOARD
	powered = false
	tripped = false
	last_event = ""
	handling_incidents.clear()
	for p in parts.values():
		p.reset()
	for f in fasteners.values():
		f.reset()
	for m in mechanisms.values():
		m.reset()
	for c in cables.values():
		c.reset()
	for s in surfaces.values():
		s.reset()
	state_changed.emit()


func record_handling_incident(part_id: StringName, label: String, speed: float, impulse: float, severity: StringName, note := "") -> Dictionary:
	var penalty := 0
	if severity == &"heavy":
		penalty = 2 if part_id in [&"board", &"glass_panel", &"gpu", &"cpu"] else 1
	var entry := {
		"part_id": part_id,
		"label": label,
		"speed": speed,
		"impulse": impulse,
		"severity": severity,
		"penalty": penalty,
		"note": note if not note.is_empty() else ("%s重摔冲击 (%.2f m/s, J=%.2f N·s)" % [label, speed, impulse]),
		"time_ms": Time.get_ticks_msec(),
	}
	handling_incidents.append(entry)
	return entry


func handling_deduction() -> int:
	var total := 0
	for inc: Dictionary in handling_incidents:
		total += int(inc.get("penalty", 0))
	return mini(total, 5)


func is_part_mounted(id: StringName) -> bool:
	return parts.has(id) and parts[id].is_mounted()


func is_mechanism_open(id: StringName) -> bool:
	return mechanisms.has(id) and mechanisms[id].open


func is_fastener_tight(id: StringName) -> bool:
	return fasteners.has(id) and fasteners[id].is_tight()


func is_fastener_loose(id: StringName) -> bool:
	return not fasteners.has(id) or fasteners[id].is_loose()


func fastened_count(part_id: StringName) -> int:
	if not parts.has(part_id):
		return 0
	var count := 0
	for fid in parts[part_id].fastener_ids:
		if is_fastener_tight(fid):
			count += 1
	return count


func is_part_secured(part_id: StringName) -> bool:
	if not is_part_mounted(part_id):
		return false
	var p := parts[part_id]
	if p.fastener_ids.is_empty():
		return true
	for fid in p.fastener_ids:
		if not is_fastener_tight(fid):
			return false
	return true


func are_part_fasteners_clear(part_id: StringName) -> bool:
	if not parts.has(part_id):
		return true
	for fid in parts[part_id].fastener_ids:
		if not is_fastener_loose(fid):
			return false
	return true


func _trigger_live_trip(action_desc: String) -> Dictionary:
	powered = false
	tripped = true
	if mechanisms.has(&"psu_switch"):
		mechanisms[&"psu_switch"].open = false
	var msg := "带电%s触发电源短路/过流保护跳闸，整机已强制断电！请确认断电后再操作。" % action_desc
	last_event = msg
	live_fault_tripped.emit(msg)
	state_changed.emit()
	return {"ok": false, "tripped": true, "reason": msg}


func _is_internal_part(part_id: StringName) -> bool:
	return part_id not in [&"glass_panel", &"cable_panel"]


# =============================================================================
# Part Installation / Removal Solvers
# =============================================================================

func can_install_part(part_id: StringName) -> Dictionary:
	if not parts.has(part_id):
		return {"ok": false, "reason": "未知部件：%s" % part_id}
	var p := parts[part_id]
	if p.is_mounted():
		return {"ok": false, "reason": "%s已在安装位。" % p.label}
	if not p.is_oriented():
		return {"ok": false, "reason": "%s防呆缺口方向相反，请先旋转对齐后再插入。" % p.label}
	if p.parent_part_id != &"" and not p.can_preinstall_on_mat and not is_part_mounted(p.parent_part_id):
		return {"ok": false, "reason": "请先安装%s。" % parts[p.parent_part_id].label}
	for req_id in p.required_mounted_parts:
		if not is_part_mounted(req_id):
			return {"ok": false, "reason": "请先安装%s。" % parts[req_id].label}
	for blk_id in p.blocked_by_mounted:
		if is_part_mounted(blk_id):
			return {"ok": false, "reason": "%s挡住了安装空间，请先将其拆下。" % parts[blk_id].label}
	for mid in p.required_mechanisms_open:
		if not is_mechanism_open(mid):
			return {"ok": false, "reason": "请先打开%s。" % mechanisms[mid].label}
	for fid in p.required_fasteners_for_install:
		if not is_fastener_tight(fid):
			return {"ok": false, "reason": "请先拧紧%s。" % fasteners[fid].label}
	return {"ok": true, "reason": ""}


func install_part(part_id: StringName) -> Dictionary:
	if powered and _is_internal_part(part_id):
		return _trigger_live_trip("安装%s" % parts[part_id].label)
	var check := can_install_part(part_id)
	if not check.ok:
		return {"ok": false, "tripped": false, "reason": check.reason}
	var p := parts[part_id]
	p.state = MountablePart.State.MOUNTED
	for mid in p.auto_close_mechanisms_on_install:
		if mechanisms.has(mid):
			mechanisms[mid].open = false
	for fid in p.fastener_ids:
		var f := fasteners[fid]
		if f.kind == FastenerPrimitive.Kind.CAPTIVE_SCREW:
			f.location = FastenerPrimitive.Location.SEATED
			f.depth = 0.0
	last_event = "%s已就位。" % p.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func can_remove_part(part_id: StringName) -> Dictionary:
	if not parts.has(part_id):
		return {"ok": false, "reason": "未知部件：%s" % part_id}
	var p := parts[part_id]
	if not p.is_mounted():
		return {"ok": false, "reason": "%s尚未安装。" % p.label}
	# Check child parts blocking removal (except board-preinstalled parts which move with board)
	for other in parts.values():
		if not other.is_mounted():
			continue
		if other.parent_part_id == part_id and not other.can_preinstall_on_mat:
			return {"ok": false, "reason": "请先取下%s。" % other.label}
		if part_id in other.required_mounted_parts and other.parent_part_id != part_id:
			return {"ok": false, "reason": "请先取下依赖此部件的%s。" % other.label}
	# Check cables connected to this part
	for c in cables.values():
		if c.is_device_connected() and _socket_owner(c.connected_socket) == part_id:
			return {"ok": false, "reason": "请先拔下%s的%s线头。" % [p.label, c.label]}
		if c.double_ended and c.is_source_connected() and c.source_part_id == part_id and c.is_device_connected():
			return {"ok": false, "reason": "请先拔下%s连向硬件的%s。" % [p.label, c.label]}
		if not c.double_ended and c.source_part_id == part_id and c.is_device_connected():
			return {"ok": false, "reason": "请先拔下%s自带的%s。" % [p.label, c.label]}
	# Check fasteners securing this part
	if not are_part_fasteners_clear(part_id):
		return {"ok": false, "reason": "请先用电动螺丝刀反转退松%s的固定螺丝。" % p.label}
	# Check mechanisms required to release
	for mid in p.required_mechanisms_for_remove:
		if not is_mechanism_open(mid):
			return {"ok": false, "reason": "请先打开%s，再取下%s。" % [mechanisms[mid].label, p.label]}
	return {"ok": true, "reason": ""}


func remove_part(part_id: StringName) -> Dictionary:
	if powered and _is_internal_part(part_id):
		return _trigger_live_trip("拆卸%s" % parts[part_id].label)
	var check := can_remove_part(part_id)
	if not check.ok:
		return {"ok": false, "tripped": false, "reason": check.reason}
	var p := parts[part_id]
	p.state = MountablePart.State.TRAY
	for fid in p.fastener_ids:
		var f := fasteners[fid]
		f.depth = 0.0
		if f.kind != FastenerPrimitive.Kind.CAPTIVE_SCREW:
			f.location = FastenerPrimitive.Location.TRAY
	last_event = "%s已取下放回工作台。" % p.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


# =============================================================================
# Fastener Operations
# =============================================================================

func seat_fastener(fastener_id: StringName) -> Dictionary:
	if not fasteners.has(fastener_id):
		return {"ok": false, "tripped": false, "reason": "未知紧固件。"}
	var f := fasteners[fastener_id]
	if powered:
		return _trigger_live_trip("放置%s" % f.label)
	if f.is_seated():
		return {"ok": false, "tripped": false, "reason": "%s已在孔位中。" % f.label}
	if f.part_id != &"" and not is_part_mounted(f.part_id):
		return {"ok": false, "tripped": false, "reason": "请先放置%s。" % parts[f.part_id].label}
	for req_id in f.required_mounted_parts:
		if not is_part_mounted(req_id):
			return {"ok": false, "tripped": false, "reason": "请先放好%s。" % parts[req_id].label}
	for occ_id in f.occluded_by_parts:
		if is_part_mounted(occ_id):
			return {"ok": false, "tripped": false, "reason": "%s挡住了螺孔，请先移开。" % parts[occ_id].label}
	f.location = FastenerPrimitive.Location.SEATED
	f.depth = 0.0
	last_event = "%s已放入孔位。" % f.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func unseat_fastener(fastener_id: StringName) -> Dictionary:
	if not fasteners.has(fastener_id):
		return {"ok": false, "tripped": false, "reason": "未知紧固件。"}
	var f := fasteners[fastener_id]
	if powered:
		return _trigger_live_trip("取下%s" % f.label)
	if f.kind == FastenerPrimitive.Kind.CAPTIVE_SCREW:
		return {"ok": false, "tripped": false, "reason": "%s为防脱落螺钉，只需退松即可。" % f.label}
	if not f.is_seated():
		return {"ok": false, "tripped": false, "reason": "%s不在孔位上。" % f.label}
	if not f.is_loose():
		return {"ok": false, "tripped": false, "reason": "请先用电动螺丝刀将%s完全退松。" % f.label}
	f.location = FastenerPrimitive.Location.TRAY
	f.depth = 0.0
	last_event = "%s已收入分格盘。" % f.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func can_drive_fastener(fastener_id: StringName, tightening: bool) -> Dictionary:
	if not fasteners.has(fastener_id):
		return {"ok": false, "reason": "未知紧固件。"}
	var f := fasteners[fastener_id]
	if f.part_id != &"" and not is_part_mounted(f.part_id):
		return {"ok": false, "reason": "对应部件尚未就位。"}
	if not f.is_seated():
		return {"ok": false, "reason": "请先徒手将%s放入螺孔。" % f.label}
	for occ_id in f.occluded_by_parts:
		if is_part_mounted(occ_id):
			return {"ok": false, "reason": "%s挡住了螺丝刀轴向空间，请先取下%s。" % [parts[occ_id].label, parts[occ_id].label]}
	if tightening and f.is_tight():
		return {"ok": false, "reason": "%s已拧紧到位。" % f.label}
	if not tightening and f.is_loose():
		return {"ok": false, "reason": "%s已退松到位。" % f.label}
	return {"ok": true, "reason": ""}


func drive_fastener(fastener_id: StringName, delta_depth: float) -> Dictionary:
	if not fasteners.has(fastener_id):
		return {"ok": false, "tripped": false, "stop_reason": &"invalid", "reason": "未知紧固件。"}
	var f := fasteners[fastener_id]
	if powered:
		return _trigger_live_trip("拧动%s" % f.label)
	var tightening := delta_depth > 0.0
	var check := can_drive_fastener(fastener_id, tightening)
	if not check.ok:
		return {"ok": false, "tripped": false, "stop_reason": &"blocked", "reason": check.reason}
	var limit := f.travel
	if tightening and f.alternate_pair_id != &"" and f.alternate_lead > 0.0 and fasteners.has(f.alternate_pair_id):
		var other := fasteners[f.alternate_pair_id]
		limit = minf(f.travel, other.depth + f.alternate_lead)
	var target := clampf(f.depth + delta_depth, 0.0, limit)
	var stop_reason: StringName = &""
	if is_equal_approx(target, f.depth):
		if tightening and limit < f.travel:
			stop_reason = &"alternate"
			return {"ok": false, "tripped": false, "stop_reason": stop_reason, "reason": "请先交替拧紧另一侧弹簧螺丝，避免受力不均。"}
		stop_reason = &"tight" if tightening else &"loose"
		return {"ok": false, "tripped": false, "stop_reason": stop_reason, "reason": check.reason}
	f.depth = target
	if f.is_tight():
		stop_reason = &"tight"
		last_event = "%s已拧紧到位。" % f.label
	elif f.is_loose():
		stop_reason = &"loose"
		last_event = "%s已完全退松。" % f.label
	elif tightening and limit < f.travel and absf(f.depth - limit) < 0.00001:
		stop_reason = &"alternate"
		last_event = "%s到达交替紧固上限，请换另一侧。" % f.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "stop_reason": stop_reason, "reason": last_event}


# =============================================================================
# Mechanisms (Latches / Levers / PSU Rocker Switch / Power Button)
# =============================================================================

func toggle_mechanism(mech_id: StringName, target_open: bool) -> Dictionary:
	if not mechanisms.has(mech_id):
		return {"ok": false, "tripped": false, "reason": "未知机构。"}
	var m := mechanisms[mech_id]
	if m.id == &"case_power_button":
		return press_case_power()
	if m.id == &"psu_switch":
		if not is_part_mounted(&"psu"):
			return {"ok": false, "tripped": false, "reason": "请先安装电源。"}
		m.open = target_open
		if target_open:
			tripped = false
		else:
			powered = false
		last_event = "电源总开关已拨至 %s 档。" % ("I" if m.open else "O")
		state_changed.emit()
		return {"ok": true, "tripped": false, "reason": last_event}
	if powered and not m.is_external:
		return _trigger_live_trip("操作%s" % m.label)
	for blk_id in m.blocked_by_parts:
		if is_part_mounted(blk_id):
			return {"ok": false, "tripped": false, "reason": "%s挡住了%s。" % [parts[blk_id].label, m.label]}
	if not target_open and m.require_part_mounted_to_close != &"" and not is_part_mounted(m.require_part_mounted_to_close):
		return {"ok": false, "tripped": false, "reason": "请先放入%s再扣紧%s。" % [parts[m.require_part_mounted_to_close].label, m.label]}
	m.open = target_open
	var auto_events: Array[String] = []
	# Real-world AM5 detail: closing the load lever with CPU seated pops off the plastic socket protector cap.
	if m.id == &"am5_lever" and not m.open and is_part_mounted(&"cpu") and surfaces.has(&"am5_socket_cap") and not surfaces[&"am5_socket_cap"].is_complete():
		surfaces[&"am5_socket_cap"].complete_all()
		auto_events.append("AM5 塑料保护盖已随压杆扣紧自动弹出。")
	last_event = "%s已%s。" % [m.label, "打开" if m.open else "扣紧"]
	if not auto_events.is_empty():
		last_event += " " + " ".join(auto_events)
	state_changed.emit()
	return {"ok": true, "tripped": false, "auto_events": auto_events, "reason": last_event}


# =============================================================================
# Cables (Double-Ended Modular PSU, Back-Side Grommets, Front I/O, External)
# =============================================================================

func connect_cable_source(cable_id: StringName, source_socket_id: StringName) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "tripped": false, "reason": "未知线缆。"}
	var c := cables[cable_id]
	if not c.double_ended:
		return {"ok": false, "tripped": false, "reason": "%s为固定出线，无需接电源端。" % c.label}
	if powered:
		return _trigger_live_trip("插接%s电源端" % c.label)
	if source_socket_id not in c.source_socket_ids:
		return {"ok": false, "tripped": false, "reason": "%s与该电源模组口针脚定义不匹配。" % c.label}
	for other in cables.values():
		if other != c and other.double_ended and other.source_connected_socket == source_socket_id:
			return {"ok": false, "tripped": false, "reason": "该电源模组口已被%s占用。" % other.label}
	c.source_connected_socket = source_socket_id
	last_event = "%s已接入电源模组口。" % c.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func disconnect_cable_source(cable_id: StringName) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "tripped": false, "reason": "未知线缆。"}
	var c := cables[cable_id]
	if not c.double_ended or not c.is_source_connected():
		return {"ok": false, "tripped": false, "reason": "%s电源端未连接。" % c.label}
	if powered:
		return _trigger_live_trip("拔出%s电源端" % c.label)
	c.source_connected_socket = &""
	c.routed_grommet = &""
	c.connected_socket = &""
	last_event = "%s电源端已拔下。" % c.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func route_cable_grommet(cable_id: StringName, grommet_id: StringName) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "tripped": false, "reason": "未知线缆。"}
	var c := cables[cable_id]
	if c.double_ended and not c.is_source_connected():
		return {"ok": false, "tripped": false, "reason": "请先将%s电源端插好。" % c.label}
	if not c.allowed_grommets.is_empty() and grommet_id not in c.allowed_grommets:
		return {"ok": false, "tripped": false, "reason": "%s不适合从该穿线孔走线。" % c.label}
	c.routed_grommet = grommet_id
	last_event = "%s已穿过背线孔就位。" % c.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func connect_cable_device(cable_id: StringName, socket_id: StringName) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "tripped": false, "reason": "未知线缆。"}
	var c := cables[cable_id]
	if powered and c.category != CableHarnessPrimitive.Category.EXTERNAL:
		return _trigger_live_trip("插接%s" % c.label)
	if c.double_ended and not c.is_source_connected():
		return {"ok": false, "tripped": false, "reason": "请先将%s电源端插入电源模组面。" % c.label}
	if c.source_part_id != &"" and c.source_part_id != &"case" and c.source_part_id != &"external" and not is_part_mounted(c.source_part_id):
		return {"ok": false, "tripped": false, "reason": "请先安装%s。" % parts[c.source_part_id].label}
	var owner := _socket_owner(socket_id)
	if owner != &"" and not is_part_mounted(owner):
		return {"ok": false, "tripped": false, "reason": "请先将%s装入机箱。" % parts[owner].label}
	if socket_id not in c.compatible_sockets:
		return {"ok": false, "tripped": false, "reason": "%s插头防呆键位与该接口不匹配。" % c.label}
	for other in cables.values():
		if other != c and other.connected_socket == socket_id:
			return {"ok": false, "tripped": false, "reason": "该接口已被%s占用。" % other.label}
	# Smart grommet assignment when connecting directly without manual back-side pass-through.
	if c.routed_grommet == &"" and c.default_grommet != &"":
		c.routed_grommet = c.default_grommet
	c.connected_socket = socket_id
	last_event = "%s已插入接口。" % c.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func disconnect_cable_device(cable_id: StringName) -> Dictionary:
	if not cables.has(cable_id):
		return {"ok": false, "tripped": false, "reason": "未知线缆。"}
	var c := cables[cable_id]
	if not c.is_device_connected():
		return {"ok": false, "tripped": false, "reason": "%s尚未插入接口。" % c.label}
	if powered and c.category != CableHarnessPrimitive.Category.EXTERNAL:
		return _trigger_live_trip("拔出%s" % c.label)
	c.connected_socket = &""
	if cable_id == &"ac_cord" and powered:
		powered = false
	last_event = "%s已拔出。" % c.label
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


func _socket_owner(socket_id: StringName) -> StringName:
	match socket_id:
		&"gpu_16pin", &"gpu_dp":
			return &"gpu"
		&"psu_ac":
			return &"psu"
		&"atx_24pin", &"cpu_eps1", &"cpu_eps2", &"cpu_fan1", &"sys_fan1", &"sys_fan2", &"sys_fan3", \
		&"jfp1_power", &"jfp1_reset", &"jfp1_led", &"jaud1", &"front_usb_a_header", &"front_usb_c_header", \
		&"board_dp", &"rear_usb":
			return &"board"
	return &""


# =============================================================================
# Surfaces (Thermal Paste / Peelable Liners / Protective Guards)
# =============================================================================

func apply_surface(surface_id: StringName, site_index := 0) -> Dictionary:
	if not surfaces.has(surface_id):
		return {"ok": false, "tripped": false, "reason": "未知表面状态。"}
	var s := surfaces[surface_id]
	if powered:
		return _trigger_live_trip("操作%s" % s.label)
	if surface_id == &"cpu_paste":
		if not is_part_mounted(&"cpu") or is_mechanism_open(&"am5_lever"):
			return {"ok": false, "tripped": false, "reason": "请先装好处理器并扣紧 AM5 压杆，再点涂硅脂。"}
		if is_part_mounted(&"cooler_tower"):
			return {"ok": false, "tripped": false, "reason": "散热塔体已盖住处理器顶盖。"}
	elif surface_id == &"m2_liner":
		if is_part_mounted(&"m2_cover"):
			return {"ok": false, "tripped": false, "reason": "请先取下 M.2 散热盖翻面放到托位，再揭除蓝色离型膜。"}
	elif surface_id == &"cooler_base_guard":
		if is_part_mounted(&"cooler_tower"):
			return {"ok": false, "tripped": false, "reason": "请先取下散热塔体，再揭除底座保护膜/护盖。"}
	if not s.apply_site(site_index):
		return {"ok": false, "tripped": false, "reason": "%s已完成。" % s.label}
	last_event = "%s已处理（%d/%d）。" % [s.label, s.count(), s.target_count]
	state_changed.emit()
	return {"ok": true, "tripped": false, "reason": last_event}


# =============================================================================
# 3-Posture Chassis Flip + Hardcore Gravity Slip Check
# =============================================================================

func set_chassis_posture(target: ChassisPosture) -> Dictionary:
	if posture == target:
		return {"ok": true, "posture": posture, "slipped_parts": [], "disconnected_external": [], "message": "机箱已处于%s。" % POSTURE_LABELS[posture]}
	if powered:
		return _trigger_live_trip("翻转机箱")
	posture = target
	var disconnected_external: Array[StringName] = []
	# Flipping away from UPRIGHT while external cords are plugged pulls them loose safely.
	if target != ChassisPosture.UPRIGHT:
		for cid in cables:
			var c := cables[cid]
			if c.category == CableHarnessPrimitive.Category.EXTERNAL and c.is_device_connected():
				c.connected_socket = &""
				disconnected_external.append(cid)
	var slipped: Array[StringName] = []
	var detached := {}
	if target != ChassisPosture.FLAT_BOARD:
		slipped = _gravity_slip_candidates()
		detached = detach_slipped_parts(slipped)
	var notes := PackedStringArray(["机箱已切换至%s。" % POSTURE_LABELS[posture]])
	if not disconnected_external.is_empty():
		notes.append("外部线缆因翻动机箱自动脱开。")
	var slip_msg := ""
	if not slipped.is_empty():
		var names := PackedStringArray()
		for pid in slipped:
			names.append(parts[pid].label)
		slip_msg = "以下未紧固部件在翻动机箱时滑落回待装区：%s。" % "、".join(names)
		notes.append(slip_msg)
		parts_slipped.emit(slipped, slip_msg)
	last_event = " ".join(notes)
	posture_changed.emit(posture)
	state_changed.emit()
	return {
		"ok": true,
		"posture": posture,
		"slipped_parts": slipped,
		"disconnected_external": disconnected_external,
		"detached_connections": detached,
		"message": last_event,
	}


func _gravity_slip_candidates() -> Array[StringName]:
	var slipped: Array[StringName] = []
	# Evaluate children before parents so unfastened tower/GPU fall first if unfastened.
	for p in parts.values():
		if not p.is_mounted():
			continue
		if p.id in [&"glass_panel", &"cable_panel"]:
			continue
		if p.can_preinstall_on_mat and not is_part_mounted(&"board"):
			continue
		var unsafe := false
		if p.min_fasteners_for_flip > 0 and fastened_count(p.id) < p.min_fasteners_for_flip:
			unsafe = true
		for mid in p.flip_lock_mechanisms_closed:
			if is_mechanism_open(mid):
				unsafe = true
		if unsafe:
			slipped.append(p.id)
	if slipped.is_empty():
		return slipped
	# Cascade: if a parent slips, mounted non-preinstalled children slip with it.
	var changed := true
	while changed:
		changed = false
		for p in parts.values():
			if not p.is_mounted() or p.id in slipped:
				continue
			if p.parent_part_id in slipped and not p.can_preinstall_on_mat:
				slipped.append(p.id)
				changed = true
	return slipped


## Both discrete flips and measured physics slips commit the same connection losses.
## Return each detached end so the bench can apply it before mirroring state back.
func detach_slipped_parts(slipped: Array[StringName]) -> Dictionary:
	for pid in slipped:
		var p := parts[pid]
		p.state = MountablePart.State.TRAY
		for fid in p.fastener_ids:
			var f := fasteners[fid]
			f.depth = 0.0
			if f.kind != FastenerPrimitive.Kind.CAPTIVE_SCREW:
				f.location = FastenerPrimitive.Location.TRAY
	var detached_devices: Array[StringName] = []
	var detached_sources: Array[StringName] = []
	for cid in cables:
		var c := cables[cid]
		var source_slipped := c.source_part_id in slipped
		if c.double_ended and source_slipped:
			c.source_connected_socket = &""
			detached_sources.append(cid)
		if c.is_device_connected() and (source_slipped or _socket_owner(c.connected_socket) in slipped):
			c.connected_socket = &""
			detached_devices.append(cid)
	var psu_slipped := &"psu" in slipped
	var cuts_power := psu_slipped or &"board" in slipped
	if cuts_power:
		powered = false
	if psu_slipped and mechanisms.has(&"psu_switch"):
		mechanisms[&"psu_switch"].open = false
	return {"devices": detached_devices, "sources": detached_sources, "cuts_power": cuts_power, "psu_slipped": psu_slipped}


# =============================================================================
# Power Chain, EZ Debug LED POST, Thermal / Fan Telemetry & Scorecard
# =============================================================================

func ac_mains_on() -> bool:
	return (
		is_part_mounted(&"psu")
		and cables.has(&"ac_cord") and cables[&"ac_cord"].is_correctly_connected()
		and is_mechanism_open(&"psu_switch")
		and not tripped
	)


func power_switch_wired() -> bool:
	return cables.has(&"power_sw") and cables[&"power_sw"].is_correctly_connected()


func press_case_power() -> Dictionary:
	if powered:
		powered = false
		last_event = "已按下机箱电源键关机。"
		state_changed.emit()
		return {"ok": true, "powered": false, "reason": last_event}
	if not ac_mains_on():
		last_event = "机箱电源键无反应（请检查电源装入、交流电源线及电源背面 O/I 开关）。"
		return {"ok": false, "powered": false, "reason": last_event}
	if not power_switch_wired():
		last_event = "机箱电源键无反应（JFP1 的 POWER SW 开机开关针位未接通）。"
		return {"ok": false, "powered": false, "reason": last_event}
	if not is_part_mounted(&"board") or not cables[&"board"].is_correctly_connected():
		last_event = "机箱电源键无反应（主板 24-pin 主供电未接通）。"
		return {"ok": false, "powered": false, "reason": last_event}
	powered = true
	var fault := post_fault()
	if fault != &"":
		last_event = "整机已通电，主板 EZ Debug %s 灯常亮。" % fault
	elif display_has_signal():
		last_event = "开机自检通过，显示器已输出 UEFI 画面。"
	else:
		last_event = "开机自检通过，但显示器无信号（请检查显卡 DP 线连接）。"
	state_changed.emit()
	return {"ok": true, "powered": true, "reason": last_event}


func dimm_recognized(id: StringName) -> bool:
	if not is_part_mounted(id):
		return false
	var prefix := "dimm_a2" if id == &"ram_a" else "dimm_b2"
	return not is_mechanism_open(StringName(prefix + "_north")) and not is_mechanism_open(StringName(prefix + "_south"))


func ssd_recognized() -> bool:
	return is_part_mounted(&"ssd") and not is_mechanism_open(&"m2_latch")


func post_fault() -> StringName:
	if not powered:
		return &""
	if not is_part_mounted(&"cpu") or is_mechanism_open(&"am5_lever") or not cables[&"cpu_1"].is_correctly_connected():
		return &"CPU"
	var populated := false
	for id: StringName in [&"ram_a", &"ram_b"]:
		if is_part_mounted(id):
			populated = true
			if not dimm_recognized(id):
				return &"DRAM"
	if not populated:
		return &"DRAM"
	if not is_part_mounted(&"gpu") or is_mechanism_open(&"pcie_clip") or not cables[&"gpu"].is_correctly_connected():
		return &"VGA"
	if not ssd_recognized():
		return &"BOOT"
	return &""


func post_passed() -> bool:
	return powered and post_fault() == &""


func display_has_signal() -> bool:
	if not powered:
		return false
	if post_fault() in [&"CPU", &"DRAM", &"VGA"]:
		return false
	return cables.has(&"dp_cable") and cables[&"dp_cable"].is_correctly_connected()


func hardware_readings() -> Dictionary:
	var rpm := {&"cpu_fan": 0, &"rear_fan": 0, &"fan_front_top": 0, &"fan_front_bottom": 0}
	var paste_done := surfaces.has(&"cpu_paste") and surfaces[&"cpu_paste"].is_complete()
	var paste_count := surfaces[&"cpu_paste"].count() if surfaces.has(&"cpu_paste") else 0
	var guard_removed := not surfaces.has(&"cooler_base_guard") or surfaces[&"cooler_base_guard"].is_complete()
	if powered and is_part_mounted(&"board"):
		if is_part_mounted(&"cooler_fan") and cables[&"cpu_fan"].is_correctly_connected():
			rpm[&"cpu_fan"] = 820 if (paste_done and guard_removed) else 1500
		if is_part_mounted(&"fan") and cables[&"rear_fan"].is_correctly_connected():
			rpm[&"rear_fan"] = 760
		for fid: StringName in [&"fan_front_top", &"fan_front_bottom"]:
			if cables.has(fid) and cables[fid].is_correctly_connected():
				rpm[fid] = 680
	var cpu := "AMD Ryzen 7 7700X" if (is_part_mounted(&"cpu") and not is_mechanism_open(&"am5_lever")) else ""
	var slots := PackedStringArray()
	var memory_gb := 0
	for id: StringName in [&"ram_a", &"ram_b"]:
		if dimm_recognized(id):
			memory_gb += 16
			slots.append("DIMMA2" if id == &"ram_a" else "DIMMB2")
	var ssd := "Samsung 990 PRO 2 TB" if ssd_recognized() else ""
	var cpu_c := 0
	var ssd_c := 0
	if powered and not cpu.is_empty():
		cpu_c = 40
		if not paste_done:
			cpu_c += 48 - paste_count
		if not guard_removed:
			cpu_c += 38
		if rpm[&"cpu_fan"] == 0:
			cpu_c += 51 if not is_part_mounted(&"cooler_fan") else 43
		if not is_part_mounted(&"cooler_tower"):
			cpu_c = 95
		cpu_c = mini(cpu_c, 95)
	if powered and not ssd.is_empty():
		ssd_c = 37
		if not is_part_secured(&"m2_cover"):
			ssd_c = 74
		elif not surfaces[&"m2_liner"].is_complete():
			ssd_c = 81
	var front_headers := {
		&"fan_front_top": cables[&"fan_front_top"].connected_socket if cables.has(&"fan_front_top") else &"",
		&"fan_front_bottom": cables[&"fan_front_bottom"].connected_socket if cables.has(&"fan_front_bottom") else &"",
	}
	return {
		"cpu": cpu, "memory_gb": memory_gb, "memory_slots": slots, "ssd": ssd,
		"cpu_c": cpu_c, "ssd_c": ssd_c, "cpu_hot": cpu_c >= CPU_HOT_C, "ssd_hot": ssd_c >= SSD_HOT_C,
		"fan_rpm": rpm, "front_headers": front_headers,
	}


func evaluate_score() -> Dictionary:
	var report := {"total": 0, "maximum": 100, "rows": []}
	var values := hardware_readings()

	var row := _row(report, &"post", "点亮")
	var fault := post_fault()
	_award(row, 10, post_passed(), "主板自检灯 %s 常亮" % fault if fault != &"" else "主板未完成通电自检")
	_award(row, 5, display_has_signal(), "显示器无信号")

	row = _row(report, &"inventory", "识别")
	_award(row, 4, not str(values.cpu).is_empty(), "未识别处理器")
	_award(row, 4, dimm_recognized(&"ram_a"), "DIMMA2 未识别 16 GB 内存")
	_award(row, 4, dimm_recognized(&"ram_b"), "DIMMB2 未识别 16 GB 内存")
	_award(row, 3, not str(values.ssd).is_empty(), "M.2_1 未识别 SSD")

	row = _row(report, &"fasteners", "紧固")
	_award(row, 1, is_part_mounted(&"standoff") and is_part_secured(&"standoff"), "备用铜柱未装紧")
	var board_screws := fastened_count(&"board") if is_part_mounted(&"board") else 0
	row.max += 9
	row.earned += board_screws
	if board_screws < 9:
		row.reasons.append("主板螺丝已紧固 %d/9（−%d）" % [board_screws, 9 - board_screws])
	var mount_ready := is_part_secured(&"bridge_north") and is_part_secured(&"bridge_south")
	_award(row, 2, mount_ready, "散热器安装桥扣具未固定")
	for pid: StringName in [&"cooler_tower", &"psu", &"gpu", &"fan"]:
		_award(row, 2, is_part_secured(pid), "%s固定螺丝未紧固" % parts[pid].label)

	row = _row(report, &"latches", "卡扣")
	_award(row, 2, is_part_mounted(&"cpu") and not is_mechanism_open(&"am5_lever"), "AM5 压杆未锁住处理器")
	_award(row, 2, dimm_recognized(&"ram_a"), "DIMMA2 插槽未夹紧内存")
	_award(row, 2, dimm_recognized(&"ram_b"), "DIMMB2 插槽未夹紧内存")
	_award(row, 2, is_part_mounted(&"gpu") and not is_mechanism_open(&"pcie_clip"), "PCIe 卡扣未锁住显卡")
	_award(row, 1, ssd_recognized(), "M.2 尾端锁扣未固定硬盘")
	_award(row, 1, is_part_mounted(&"ssd") and is_part_secured(&"m2_cover"), "M.2 散热盖未固定")

	row = _row(report, &"wiring", "接线")
	for cid: StringName in [&"board", &"cpu_1", &"cpu_2", &"gpu", &"cpu_fan", &"rear_fan"]:
		_award(row, 2, cables[cid].is_correctly_connected(), "%s未接通" % cables[cid].label)
	for cid: StringName in [&"power_sw", &"hd_audio", &"usb_a_lead", &"usb_c_lead", &"fan_front_top", &"fan_front_bottom", &"usb_keyboard", &"dp_cable"]:
		_award(row, 1, cables[cid].is_correctly_connected(), "%s未正确连接" % cables[cid].label)

	row = _row(report, &"thermal", "散热")
	_award(row, 2, surfaces[&"cpu_paste"].is_complete(), "CPU 顶盖硅脂未涂妥")
	_award(row, 1, surfaces[&"cooler_base_guard"].is_complete(), "散热塔底保护膜/护盖未揭除")
	_award(row, 2, surfaces[&"m2_liner"].is_complete(), "M.2 导热垫保护膜未撕")
	_award(row, 2, is_part_mounted(&"cooler_fan"), "双塔中央风扇未扣装")
	_award(row, 2, values.cpu_c > 0 and not values.cpu_hot, "CPU 温度 %d °C，偏高" % values.cpu_c if values.cpu_c > 0 else "CPU 尚无温度读数")
	_award(row, 2, values.ssd_c > 0 and not values.ssd_hot, "SSD 温度 %d °C，偏高" % values.ssd_c if values.ssd_c > 0 else "SSD 尚无温度读数")
	for fan_id: StringName in [&"cpu_fan", &"rear_fan", &"fan_front_top", &"fan_front_bottom"]:
		_award(row, 1, int(values.fan_rpm.get(fan_id, 0)) > 0, "%s测速为 0 RPM" % cables[fan_id].label)

	row = _row(report, &"panels", "合盖")
	_award(row, 3, is_part_mounted(&"glass_panel"), "玻璃侧板未装回")
	_award(row, 2, is_part_mounted(&"cable_panel"), "理线侧板未装回")

	for item: Dictionary in report.rows:
		report.total += item.earned
	return report


static func _row(report: Dictionary, id: StringName, label: String) -> Dictionary:
	var row := {"id": id, "label": label, "max": 0, "earned": 0, "reasons": PackedStringArray()}
	report.rows.append(row)
	return row


static func _award(row: Dictionary, points: int, passed: bool, issue: String) -> void:
	row.max += points
	if passed:
		row.earned += points
	else:
		row.reasons.append("%s（−%d）" % [issue, points])
