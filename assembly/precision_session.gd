extends Node3D

signal feedback(hand_index: int, strength: float)

const Profiles := preload("res://assembly/precision_profiles.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const BoardTray := preload("res://assembly/mounts/precision_board_tray.gd")
const BenchControls := preload("res://assembly/precision_bench_controls.gd")
const GloveVisual := preload("res://assembly/hands/glove_visual.gd")
const CableConnector := preload("res://assembly/cables/cable_connector.gd")
const CableGuide := preload("res://assembly/cables/precision_cable_guide.gd")
const CableFit := preload("res://assembly/cables/precision_cable_fit.gd")
const ENTRY_MARGIN := 0.001
const STANDOFF_TURNS := 2.0 # Representative socket engagement, pending hardware measurement.

var game: Node3D
var tools: Node3D
var tray: Node3D
var controls: Node3D
var hands: Array[Dictionary] = [{}, {}]
var shown_hands: Array[GloveVisual] = []
var item: Node3D
var part_id := &""
var cable_id := &""
var cable_lead: Node3D
var primary := -1
var secondary := -1
var primary_pad := -1
var secondary_pad := -1
var hold_offset := Transform3D.IDENTITY
var secondary_contact_local := Vector3.ZERO
var support_local := Vector3.ZERO
var grip_calibration: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var dimm_above_mat := false
var seated_palms: Array[Dictionary] = [{}, {}]
var last_supported := Transform3D.IDENTITY
var profile := {}
var cable_fit := CableFit.new()
var cable_guide := CableGuide.new()
var cable_hint := ""
var guide_entered := false
var ssd_socket_engaged := false
var ram_clips := {}
var ram_clip_ends := {}
var pcie_clip_open := false
var pending_removal := false
var standoff_engaged := false
var standoff_turn := 0.0
var standoff_regrip := false
var cpu_resting := false
var guides_visible := true
var cues: Array[MeshInstance3D] = []
var release_anchor := Vector3.ZERO
var supported_removal := false
var running := false
var last_message := ""


func setup(workbench: Node3D) -> void:
	game = workbench
	tray = BoardTray.new()
	add_child(tray)
	tray.setup(self, game)
	tools = Fasteners.new()
	add_child(tools)
	tools.setup(self, game)
	controls = BenchControls.new()
	add_child(controls)
	controls.setup(self, game)
	for index in 2:
		set_hand(index, Transform3D.IDENTITY, false, false, false, false)
		make_hand(index)
	make_guides()
	add_child(cable_guide)


func set_hand(index: int, pose: Transform3D, pinch: bool, grip: bool, press: bool, active: bool) -> void:
	var old := hands[index]
	if not pose.is_finite():
		active = false
	var resumed: bool = old.get("frozen", false)
	var edges := active and not resumed
	hands[index] = {
		"pose": pose.orthonormalized() if active else Transform3D.IDENTITY,
		"previous_pose": pose if resumed else old.get("pose", pose), "active": active, "frozen": false,
		"pinch": active and pinch, "grip": active and grip, "press": active and press,
		"just_pinch": edges and pinch and not old.get("pinch", false),
		"just_grip": edges and grip and not old.get("grip", false),
		"just_press": edges and press and not old.get("press", false),
	}


## Keep the last observed pose and ownership, but consume no interaction this tick.
func freeze_hand(index: int) -> void:
	var hand := hands[index]
	if hand.active:
		hand.frozen = true
		hand.just_pinch = false
		hand.just_grip = false
		hand.just_press = false


func make_hand(index: int) -> void:
	var hand := GloveVisual.new()
	hand.name = "LeftContact" if index == 0 else "RightContact"
	add_child(hand)
	hand.setup(index)
	shown_hands.append(hand)


func make_guides() -> void:
	# Four possible grip pads on the PSU and one independent guide for its mount.
	for i in 5:
		var dot := MeshInstance3D.new()
		var orb := SphereMesh.new()
		orb.radius = 0.003 if i < 4 else 0.002
		orb.height = orb.radius * 2
		dot.mesh = orb
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color("92e5ca") if i < 4 else Color("f0bc68")
		dot.material_override = mat
		add_child(dot)
		cues.append(dot)


func toggle_guides() -> void:
	guides_visible = not guides_visible
	cable_guide.visible = guides_visible and not cable_hint.is_empty()


func update_guides() -> void:
	for dot in cues:
		dot.hide()
	if game.powered and not cable_hint.is_empty():
		dismiss_cable_hint()
	if not guides_visible or game.powered or cable_id != &"":
		return
	var visual: Node3D = item
	var active_profile := profile
	if not item:
		var best := 0.21
		for id: StringName in game.source_nodes:
			if game.installed.has(id):
				continue
			var source: Node3D = game.source_nodes[id].model
			for h in hands:
				if not h.active:
					continue
				var distance: float = source.global_position.distance_to(h.pose.origin)
				if distance < best:
					best = distance
					visual = source
					active_profile = Profiles.part(id, game.parts[id].size)
	if visual:
		for i in active_profile.pads.size():
			cues[i].global_position = visual.global_transform * active_profile.pads[i]
			cues[i].show()
	if item and part_id != &"":
		cues.back().global_position = mount_pose() * ((profile.axis as Vector3) * float(profile.travel))
		cues.back().show()


## Only completed classic actions can advance a suspended precision assembly.
func apply_classic_changes(changes: Dictionary[StringName, bool]) -> void:
	if changes.is_empty():
		return
	tools.apply_classic_mounts(changes)
	for id: StringName in [&"ram_a", &"ram_b"]:
		if changes.get(id, false):
			close_part_clips(id)
	if changes.has(&"gpu"):
		pcie_clip_open = not changes[&"gpu"]
	if changes.get(&"cooler", false):
		controls.finish_classic_cooler()
	if changes.get(&"ssd_lock", false) or changes.get(&"cooler", false) or changes.get(&"post", false):
		controls.m2_cover.apply_classic_ssd(true)
	elif changes.get(&"ssd", false):
		controls.m2_cover.apply_classic_ssd(false)


func set_running(enabled: bool) -> void:
	running = enabled
	tray.set_enabled(enabled)
	controls.set_mode(enabled)
	visible = enabled
	if enabled:
		tools.return_classic_inventory_to_tray()
		controls.show()
		return
	clear_hold()
	controls.clear_contacts()
	for index in 2:
		tools.cancel_hand(index)
		set_hand(index, Transform3D.IDENTITY, false, false, false, false)


func reset() -> void:
	clear_hold()
	tools.reset()
	controls.reset()
	ram_clips.clear()
	ram_clip_ends.clear()
	pcie_clip_open = false
	last_message = ""


func close_part_clips(id: StringName) -> void:
	if id in [&"ram_a", &"ram_b"]:
		ram_clip_ends[id] = [false, false]
		ram_clips[id] = false
	elif id == &"gpu":
		pcie_clip_open = false


func ram_clip_open(id: StringName, end_index: int) -> bool:
	var ends: Array = ram_clip_ends.get(id, [false, false])
	return end_index >= 0 and end_index < ends.size() and bool(ends[end_index])


func ram_both_clips_open(id: StringName) -> bool:
	var ends: Array = ram_clip_ends.get(id, [false, false])
	return ends.size() == 2 and bool(ends[0]) and bool(ends[1])


func set_ram_clip_open(id: StringName, end_index: int, opened: bool) -> void:
	var ends: Array = ram_clip_ends.get(id, [false, false])
	if end_index >= 0 and end_index < ends.size():
		ends[end_index] = opened
	ram_clip_ends[id] = ends
	ram_clips[id] = bool(ends[0]) and bool(ends[1])


func say(text: String) -> void:
	last_message = text
	game.status.text = text


func hand_busy(index: int) -> bool:
	return index == primary or index == secondary or controls.occupied(index)


func other_hand_supports(index: int, point: Vector3, radius: float) -> bool:
	var other := hands[1 - index]
	return other.active and not other.frozen and (other.grip or other.press or other.pinch) and other.pose.origin.distance_to(point) <= radius


func update_hands(delta: float) -> void:
	if not running:
		return
	var accepts_parts: bool = not game.powered
	for i in 2:
		if not hands[i].active:
			tools.cancel_hand(i)
	if primary >= 0 and not hands[primary].active:
		clear_hold()
		say("手部追踪中断，已松开零件。")
	controls.tick()
	if accepts_parts:
		tools.tick(delta)
		if item:
			if not hands[primary].frozen and (secondary < 0 or not hands[secondary].frozen):
				update_item()
		else:
			for i in 2:
				var hand := hands[i]
				if hand.active and (hand.just_grip or hand.just_pinch) and not tools.occupied(i) and not controls.occupied(i):
					if try_pickup(i):
						break
	update_guides()
	var headset := is_instance_valid(game.precision_xr)
	for i in 2:
		var hand := hands[i]
		if hand.frozen:
			continue
		var operating: bool = hand.pinch or hand.grip or hand.press or hand_busy(i) or tools.occupied(i)
		if item and part_id != &"" and hand_holds(i) and (i == primary or i == secondary):
			hand = part_visual_hand(i, primary_pad if i == primary else secondary_pad, headset)
		elif item and cable_id != &"" and primary == i:
			hand = hand.duplicate()
			hand.pose = (item.get_node("Connector") as Node3D).global_transform
			hand.grip_style = CableConnector.SPECS[cable_id].style
		elif not seated_palms[i].is_empty():
			if hand.active and (hand.grip or hand.pinch) and not tools.occupied(i):
				var contact := seated_palms[i]
				hand = hand.merged(contact, true)
				hand.pose = hands[i].pose * contact.offset
			else:
				seated_palms[i] = {}
		if tools.driver_hand == i:
			hand = tools.driver_visual_hand(hand, i)
		elif controls.hand_contact[i].get("kind") == &"paste":
			hand = controls.paste_visual_hand(hand)
		shown_hands[i].display(hand, headset or operating, delta)


func grip_target(pose: Transform3D, pad: int) -> Transform3D:
	return pose * Transform3D(Profiles.grip_frame(part_id, pad), profile.pads[pad])


## For narrow components the actual input pad is on the rim. The hand art's
## opposition frame sits between the thumb and index, one pad on either edge.
func part_art_target(pose: Transform3D, pad: int) -> Transform3D:
	var target := grip_target(pose, pad)
	if part_id == &"cpu":
		target.origin = pose * Vector3(0, -0.001, 0)
	elif part_id == &"ssd":
		var size: Vector3 = game.parts[part_id].size
		target.origin = pose * Vector3(size.x * 0.5 - 0.010, -size.y * 0.5 + 0.0004, 0)
	return target


func part_visual_hand(index: int, pad: int, tracked: bool) -> Dictionary:
	var input := hands[index]
	if part_id == &"standoff":
		return input
	var hand := input.duplicate()
	var size: Vector3 = game.parts[part_id].size
	match part_id:
		&"board":
			hand.grip_style = &"board_pinch"
			hand.grip_thickness = size.y
		&"ram_a", &"ram_b":
			# The heat spreader lies flat on the mat. Pinch across its height
			# until the thumb has enough clearance to slip beneath the short end.
			var source: Node3D = game.source_nodes[part_id].model
			var height := item.global_position.y - source.global_position.y
			var flat := item.global_basis.x.dot(Vector3.UP) > 0.92
			var near_mat := item.global_position.distance_squared_to(source.global_position) < 0.24 * 0.24
			if flat and near_mat and height < 0.050:
				dimm_above_mat = false
			elif not flat or height > 0.061:
				dimm_above_mat = true
			hand.grip_style = &"board_pinch" if dimm_above_mat else &"precision_pinch"
			hand.grip_thickness = size.x if dimm_above_mat else size.y - 0.001
		&"cpu", &"ssd":
			hand.grip_style = &"precision_pinch"
			hand.grip_thickness = size.x if part_id == &"cpu" else size.z
		&"psu":
			if pad < 2:
				hand.brace = true # The carrier ears accept a rearward palm push on the rails.
			else:
				hand.grip_style = &"edge_wrap"
		&"cooler":
			hand.grip_style = &"tray_cradle"
		&"gpu", &"fan":
			hand.grip_style = &"shallow_wrap"
	# Correct the controller-to-palm transform once on contact; every subsequent
	# tracked translation and wrist rotation passes through unfiltered.
	if not tracked:
		hand.grip_approach = 0.075 if part_id == &"board" else 0.05
	var target: Transform3D = input.pose * grip_calibration[index] if tracked else part_art_target(item.global_transform, pad)
	if part_id in [&"ram_a", &"ram_b"]:
		if not dimm_above_mat:
			# Pinch on a rectangular section clear of the sloping end of the spreader.
			target = target.translated_local(Vector3(0.004 * (1.0 if pad == 0 else -1.0), 0, -0.015))
		else:
			# As the module turns upright, rest the pinch on its top lip and
			# bring the wrist upward, clear of the socket and adjacent DIMM.
			var upright := 1.0 - absf(item.global_basis.x.dot(Vector3.UP))
			var tilt := smoothstep(0.15, 0.86, upright)
			var sign_y := -1.0 if pad == 0 else 1.0
			target = target.translated_local(Vector3(-sign_y * 0.008 * tilt, 0, -0.012 * tilt))
			target.basis = target.basis * Basis(Vector3.UP, deg_to_rad(-sign_y * 70.0 * tilt))
	hand.pose = target
	return hand


func hand_holds(index: int) -> bool:
	if index < 0 or not hands[index].active:
		return false
	if cable_id != &"" or part_id in [&"cpu", &"ssd", &"standoff"]:
		return hands[index].pinch
	return hands[index].grip


func try_pickup(index: int) -> bool:
	var hand := hands[index]
	var best := 0.034
	var chosen: StringName = &""
	var chosen_pad := -1
	var removing := false
	for id: StringName in game.parts:
		var installed: bool = game.installed.has(id)
		if installed and (id != &"gpu" or not controls.gpu_release_held):
			continue
		if (id in [&"cpu", &"ssd", &"standoff"] and not hand.just_pinch) or (not id in [&"cpu", &"ssd", &"standoff"] and not hand.just_grip):
			continue
		var visual: Node3D = game.slot_nodes[id].model if installed else game.source_nodes[id].model
		var spec := Profiles.part(id, game.parts[id].size)
		var pad := Profiles.closest_pad(visual.global_transform, spec.pads, hand.pose.origin, spec.radius)
		if pad < 0:
			continue
		var error: float = hand.pose.origin.distance_to(visual.global_transform * spec.pads[pad])
		if error < best:
			best = error
			chosen = id
			chosen_pad = pad
			removing = installed
	if chosen != &"":
		if removing and (game.connected.has(&"gpu") or not tools.mount_clear(&"gpu")):
			say("先拔下显卡供电，并卸开挡片螺丝。")
			return false
		grab_part(index, chosen, chosen_pad, removing)
		return true
	if not hand.just_pinch:
		return false
	var nearest: Node3D
	var best_gap := 0.009
	var best_center := INF
	for id: StringName in game.cable_ports:
		var attached: bool = game.connected.has(id)
		var port: Node3D = game.cable_ports[id].end if attached else game.cable_ports[id].start
		if not port.visible:
			continue
		var p: Vector3 = port.to_local(hand.pose.origin)
		var half := Vector3(float(CableConnector.SPECS[id].width) * 0.5, float(CableConnector.SPECS[id].grip), 0.004)
		var gap := p.distance_to(p.clamp(-half, half))
		if gap < best_gap or (is_equal_approx(gap, best_gap) and p.length_squared() < best_center):
			nearest = port
			chosen = id
			removing = attached
			best_gap = gap
			best_center = p.length_squared()
	if not nearest:
		return false
	if removing and not CableConnector.is_fan(chosen) and not hand.press:
		say("捏住插头外壳，同时压下卡扣，然后沿插头轴抽出。")
		return false
	grab_cable(index, chosen, removing, nearest.global_position)
	return true


func grab_part(index: int, id: StringName, pad: int, removing: bool) -> void:
	part_id = id
	dimm_above_mat = false
	var visual: Node3D = game.slot_nodes[id].model if removing else game.source_nodes[id].model
	profile = Profiles.part(id, game.parts[id].size)
	if id == &"board":
		item = Node3D.new()
		add_child(item)
	else:
		item = game.make_part_model(self, Vector3.ZERO, id)
	item.global_transform = visual.global_transform
	last_supported = item.global_transform
	visual.hide()
	if id == &"board":
		tray.begin_board_carry(item)
	primary = index
	primary_pad = pad
	var pose: Transform3D = hands[index].pose
	grip_calibration[index] = pose.affine_inverse() * part_art_target(item.global_transform, pad)
	hold_offset = pose.affine_inverse() * item.global_transform
	pending_removal = removing
	release_anchor = item.global_position
	feedback.emit(index, 0.15)
	if removing:
		supported_removal = controls.gpu_release_held
		say("锁扣已释放。另一只手托住显卡另一端，再沿插槽轴向提起。")
	elif profile.dual:
		say("握住%s。另一只手放到零件另一侧。" % game.parts[id].label)
	else:
		say("已握住%s。按缺口和安装面调整姿态。" % game.parts[id].label)


func grab_cable(index: int, id: StringName, removing: bool, at: Vector3) -> void:
	cable_id = id
	primary = index
	pending_removal = removing
	release_anchor = at
	item = Node3D.new()
	add_child(item)
	var input: Transform3D = hands[index].pose
	item.global_transform = Transform3D(input.basis * Basis(Vector3.RIGHT, PI * 0.5), at)
	var plug := CableConnector.make(id)
	item.add_child(plug)
	plug.basis = CableConnector.orientation(id)
	cable_lead = CableConnector.new_lead(self, id)
	update_cable_lead(at)
	hold_offset = (hands[index].pose as Transform3D).affine_inverse() * item.global_transform
	if not removing:
		game.select_cable(id)
		if game.selected_cable != id:
			clear_hold()
			return
	else:
		game.refresh_parts()
	feedback.emit(index, 0.14)


func update_item() -> void:
	if standoff_engaged:
		turn_standoff()
		return
	if cpu_resting and not hand_holds(primary):
		var released_pose: Transform3D = hands[primary].pose * hold_offset
		var target := mount_pose()
		if released_pose.origin.distance_to(target.origin) <= 0.002 and Profiles.rotation_error(released_pose.basis, target.basis) <= deg_to_rad(profile.degrees):
			commit_part()
		else:
			clear_hold()
		return
	if pending_removal and not hand_holds(primary):
		clear_hold()
		return
	if not hand_holds(primary):
		if not hand_holds(secondary):
			clear_hold()
			return
		primary = secondary
		primary_pad = secondary_pad
		secondary = -1
		hold_offset = (hands[primary].pose as Transform3D).affine_inverse() * item.global_transform
	var pose: Transform3D = hands[primary].pose
	var wanted := pose * hold_offset
	if cable_id != &"":
		update_cable(wanted)
		return
	if profile.dual and not pending_removal and not hand_holds(secondary):
		wanted = last_supported
		if pose.origin.distance_to(wanted * profile.pads[primary_pad]) > float(profile.radius):
			clear_hold()
			say("握点已松开。用两只手握住不同接触点再抬起。")
			return
		hold_offset = pose.affine_inverse() * wanted
	update_support(wanted)
	if secondary >= 0:
		var from := wanted.basis * support_local
		var to: Vector3 = hands[secondary].pose.origin - pose.origin
		if from.length_squared() > 0.000001 and to.length_squared() > 0.000001:
			var swing := Basis(Quaternion(from.normalized(), to.normalized()))
			wanted = Transform3D(swing * wanted.basis, pose.origin + swing * (wanted.origin - pose.origin))
	# Keep the assembly-side representation of the object out of the tabletop.
	var half: Vector3 = game.parts[part_id].size * 0.5
	var extent := Vector3(absf(wanted.basis.x.y), absf(wanted.basis.y.y), absf(wanted.basis.z.y)).dot(half)
	if wanted.origin.x >= -1.06 and wanted.origin.x <= 0.80 and absf(wanted.origin.z) < 0.385:
		wanted.origin.y = maxf(wanted.origin.y, 0.872 + extent)
	item.global_transform = wanted
	if secondary >= 0:
		last_supported = wanted
	if pending_removal:
		update_gpu_removal(wanted)
	elif part_id == &"ssd":
		update_ssd(wanted)
	else:
		guide_part(wanted)


func update_support(wanted: Transform3D) -> void:
	if secondary >= 0 and not hand_holds(secondary):
		secondary = -1
	if not profile.dual or secondary >= 0:
		return
	var other := 1 - primary
	var hand := hands[other]
	if tools.occupied(other) or controls.occupied(other) or not hand.just_grip:
		return
	var pad := Profiles.closest_pad(wanted, profile.pads, hand.pose.origin, profile.radius, primary_pad)
	if pad < 0 or (part_id == &"psu" and pad % 2 == primary_pad % 2):
		return
	secondary = other
	secondary_pad = pad
	grip_calibration[other] = (hand.pose as Transform3D).affine_inverse() * grip_target(wanted, pad)
	var main: Transform3D = hands[primary].pose
	secondary_contact_local = wanted.affine_inverse() * hand.pose.origin
	support_local = wanted.basis.inverse() * (hand.pose.origin - main.origin)
	feedback.emit(other, 0.17)
	if not pending_removal:
		say("双手已托住%s。" % game.parts[part_id].label)


func support_at_pose(pose: Transform3D) -> bool:
	if secondary < 0:
		return false
	var actual: Vector3 = hands[secondary].pose.origin
	return actual.distance_to(pose * profile.pads[secondary_pad]) <= float(profile.radius) and actual.distance_to(pose * secondary_contact_local) <= 0.006


func ready_to_press() -> bool:
	if not profile.press:
		return true
	return hands[primary].press and (not profile.dual or (secondary >= 0 and hands[secondary].press))


func mount_pose() -> Transform3D:
	return (game.slot_nodes[part_id].model as Node3D).global_transform


func guide_part(wanted: Transform3D) -> void:
	cpu_resting = false
	var mount := mount_pose()
	var offset := wanted.origin - mount.origin
	var axis: Vector3 = mount.basis * profile.axis
	var along := offset.dot(axis)
	var near := offset.length() <= 0.055
	if not near:
		guide_entered = false
		return
	var issue: String = game.installation_issue(part_id)
	if not issue.is_empty():
		say(issue)
		return
	if part_id in [&"ram_a", &"ram_b"] and not ram_both_clips_open(part_id):
		var ends: Array = ram_clip_ends.get(part_id, [false, false])
		var opened_count := int(bool(ends[0])) + int(bool(ends[1]))
		say("还有一侧 DIMM 卡扣未打开，请先向外掰开。" if opened_count == 1 else "先向外掰开 DIMM 插槽两侧卡扣。")
		return
	if part_id == &"gpu" and not pcie_clip_open:
		say("先按下打开 PCI_E1 插槽尾端的显卡卡扣。")
		return
	if part_id == &"cooler" and not controls.cooler_mount.ready_for_cooler():
		say("散热器需要四个 AM5 隔柱和两条已紧固的安装桥。")
		return
	if part_id == &"cooler" and not controls.paste_applied:
		say("先在 AM5 顶盖中央点一大点 NT-H1，四角附近各点一小点。")
		return
	var aligned := offset.slide(axis).length() <= float(profile.clearance) and Profiles.rotation_error(wanted.basis, mount.basis) <= deg_to_rad(profile.degrees)
	if not aligned:
		guide_entered = false
		say("沿%s的安装方向对正缺口、边缘或孔位。" % game.parts[part_id].socket)
		return
	if profile.dual and not support_at_pose(wanted):
		guide_entered = false
		say("两只手分别握住两个接触区，保持零件水平。")
		return
	var travel: float = profile.travel
	if along >= travel - ENTRY_MARGIN and along <= travel + 0.018:
		if not guide_entered:
			feedback.emit(primary, 0.18)
		guide_entered = true
	if not guide_entered:
		say("从安装面的外侧对位，再沿插入轴推进。")
		return
	var fitted := mount
	var stop := 0.0 if ready_to_press() else travel * 0.54
	fitted.origin += axis * maxf(along, stop)
	item.global_transform = fitted
	if along >= -0.003 and along <= 0.001 and ready_to_press():
		if profile.dual and not support_at_pose(mount):
			say("保持两端同时接触并均匀推进。")
			return
		if part_id == &"cpu":
			cpu_resting = along >= -0.0015
			say("松开捏合，把 CPU 留在插座中。" if cpu_resting else "手已压过座面，抬起一点后松手。")
		elif part_id == &"standoff":
			standoff_engaged = true
			say("铜柱已起牙，顺时针转动手腕。可松手后重新捏住。")
		else:
			commit_part()
	elif profile.press:
		say("%s · %d%% · %s" % [game.parts[part_id].label, roundi(clampf((travel - maxf(along, stop)) / travel, 0, 1) * 100), "两端同时按下" if profile.dual else "沿轴按入"] )


func update_ssd(wanted: Transform3D) -> void:
	if not controls.shield_parked:
		if wanted.origin.distance_to(mount_pose().origin) < 0.06:
			say("先取下 M.2 散热盖，露出接口。")
		return
	var mount := mount_pose()
	var length: float = game.parts[part_id].size.x
	var pivot := Vector3(-length * 0.5, 0, 0)
	var local := mount.affine_inverse() * wanted
	var mouth := pivot
	var tip := local * pivot
	var angle := atan2(local.basis.x.y, local.basis.x.x)
	if not ssd_socket_engaged:
		if wanted.origin.distance_to(mount.origin) < 0.09:
			say("M.2 金手指朝接口，尾端抬起约 25°，沿板面插入。")
		var tilted := Basis(Vector3.BACK, angle)
		if angle < deg_to_rad(17) or angle > deg_to_rad(35) or Profiles.rotation_error(tilted, local.basis) > deg_to_rad(5):
			guide_entered = false
			return
		var delta := tip - mouth
		if Vector2(delta.y, delta.z).length() > 0.0018:
			guide_entered = false
			return
		if delta.x > 0.002 and delta.x < 0.012:
			guide_entered = true
		if guide_entered and delta.x <= 0.0012 and delta.x > -0.003:
			var issue: String = game.installation_issue(part_id)
			if not issue.is_empty():
				say(issue)
				return
			ssd_socket_engaged = true
			feedback.emit(primary, 0.22)
		return
	if (tip - mouth).length() > 0.008 or absf(tip.z - mouth.z) > 0.004 or Profiles.rotation_error(local.basis, Basis(Vector3.BACK, angle)) > deg_to_rad(7):
		ssd_socket_engaged = false
		guide_entered = false
		say("M.2 已退出接头，请重新斜插。")
		return
	var pivot_angle := clampf(angle, 0, deg_to_rad(35))
	var b := Basis(Vector3.BACK, pivot_angle)
	item.global_transform = mount * Transform3D(b, mouth - b * pivot)
	var tail := item.global_transform * Vector3(length * 0.5 - 0.010, 0.001, 0)
	if pivot_angle <= deg_to_rad(3) and (hands[primary].press or other_hand_supports(primary, tail, 0.011)):
		commit_part()
		say("M.2 尾端已压平，按住尾端并转动锁扣。")
	else:
		say("以插槽为支点压低 M.2 的尾端。")


func update_cable_lead(tip: Vector3) -> void:
	var plug := Transform3D(item.global_basis * CableConnector.orientation(cable_id), tip)
	CableConnector.route_lead(cable_lead, cable_id, game.cable_ports[cable_id].anchor, plug)


func update_cable(wanted: Transform3D) -> void:
	var port: Node3D = game.cable_ports[cable_id].end
	var at := port.global_position
	var delta := wanted.origin - at
	var hand := hands[primary]
	item.global_transform = Transform3D(hand.pose.basis * CableFit.PALM_DOWN.inverse(), wanted.origin)
	update_cable_lead(wanted.origin)
	if pending_removal:
		if CableFit.can_unplug(cable_id, delta, hand.pose.basis, hand.press):
			game.connect_cable(cable_id)
			clear_hold()
		return
	var stage := cable_fit.insertion_stage(delta, hand.pose.basis, hand.press, guide_entered)
	guide_entered = cable_fit.entered
	if stage == CableFit.Stage.SEATED:
		game.connect_cable(cable_id)
		if game.connected.has(cable_id):
			feedback.emit(primary, 0.4)
			clear_hold()
		else:
			dismiss_cable_hint()
		return
	if stage == CableFit.Stage.DISTANT or not port.is_visible_in_tree():
		dismiss_cable_hint()
	elif stage == CableFit.Stage.CORRECT_POSE:
		show_cable_hint(cable_guide.correct_pose(at, item.global_transform, cable_fit.lateral, cable_fit.off_center, cable_fit.tilted, guides_visible))
	else:
		var headset := is_instance_valid(game.precision_xr)
		var installing: bool = not headset and game.precision_desktop.is_busy()
		show_cable_hint(cable_guide.axial(at, delta.y, stage, guides_visible, headset, installing))


func show_cable_hint(message: String) -> void:
	if message != cable_hint:
		cable_hint = message
		say(message)


func dismiss_cable_hint() -> void:
	cable_guide.hide()
	if cable_hint.is_empty():
		return
	if game.status.text == cable_hint:
		game.status.text = ""
	if last_message == cable_hint:
		last_message = ""
	cable_hint = ""


func turn_standoff() -> void:
	var pose := mount_pose()
	var h := hands[primary]
	var gap := 0.0015 * (1.0 - standoff_turn / (TAU * STANDOFF_TURNS))
	item.global_transform = Transform3D(Basis(Vector3.UP, -standoff_turn), pose.origin + Vector3.UP * gap)
	if not h.pinch:
		standoff_regrip = true
		return
	if h.pose.origin.distance_to(pose.origin) > 0.012:
		return
	if standoff_regrip:
		standoff_regrip = false
		return
	var angle := Profiles.screw_turn(h.previous_pose.basis.x, h.pose.basis.x, Vector3.UP)
	if absf(angle) > deg_to_rad(42):
		return
	standoff_turn = clampf(standoff_turn - angle, 0, TAU * STANDOFF_TURNS)
	if standoff_turn >= TAU * STANDOFF_TURNS - 0.001:
		commit_part()


func update_gpu_removal(wanted: Transform3D) -> void:
	var lift := wanted.origin - release_anchor
	if not supported_removal or not support_at_pose(wanted) or lift.slide(Vector3.UP).length() > 0.006:
		item.global_transform = mount_pose()
		return
	if lift.y >= 0.014:
		game.installed.erase(part_id)
		pcie_clip_open = true
		pending_removal = false
		guide_entered = false
		game.refresh_parts()
		say("显卡已从 PCIe 槽拔出。")


func commit_part() -> void:
	var id := part_id
	var hand := primary
	var other := secondary
	# A click-fit or the guide can finish before the user's grip is released.
	# Preserve the fitted wrist over those final frames on the seated part.
	for i in [hand, other]:
		if i < 0 or not hand_holds(i):
			continue
		var palm := part_visual_hand(i, primary_pad if i == hand else secondary_pad, is_instance_valid(game.precision_xr))
		seated_palms[i] = {"offset": (hands[i].pose as Transform3D).affine_inverse() * palm.pose, "grip_style": palm.get("grip_style", &""), "grip_thickness": palm.get("grip_thickness", 0.0016), "brace": palm.get("brace", false)}
	clear_hold()
	if not game.finish_precision_install(id):
		return
	close_part_clips(id)
	controls.part_installed(id)
	feedback.emit(hand, 0.48 if id in [&"ram_a", &"ram_b", &"gpu"] else 0.24)
	if other >= 0:
		feedback.emit(other, 0.37)


func clear_hold() -> void:
	dismiss_cable_hint()
	if cable_lead:
		cable_lead.hide()
		cable_lead.queue_free()
		cable_lead = null
	if part_id == &"board":
		tray.finish_board_carry()
	if item:
		item.hide()
		item.queue_free()
	item = null
	var had_cable := cable_id != &""
	var had_item := part_id != &"" or had_cable
	part_id = &""
	cable_id = &""
	primary = -1
	secondary = -1
	primary_pad = -1
	secondary_pad = -1
	guide_entered = false
	ssd_socket_engaged = false
	cpu_resting = false
	standoff_engaged = false
	standoff_turn = 0.0
	standoff_regrip = false
	pending_removal = false
	supported_removal = false
	if had_item:
		if had_cable:
			game.selected_cable = &""
		game.refresh_parts()

