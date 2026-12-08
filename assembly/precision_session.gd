extends Node3D

signal feedback(hand_index: int, strength: float)
signal cpu_seated_on_release(pickup: Transform3D, released: Transform3D)

const Profiles := preload("res://assembly/precision_profiles.gd")
const PrecisionKit := preload("res://assembly/precision_kit.gd")
const Fasteners := preload("res://assembly/mounts/precision_fasteners.gd")
const BoardTray := preload("res://assembly/mounts/precision_board_tray.gd")
const BenchControls := preload("res://assembly/precision_bench_controls.gd")
const GloveVisual := preload("res://assembly/hands/glove_visual.gd")
const CableConnector := preload("res://assembly/cables/cable_connector.gd")
const CableGuide := preload("res://assembly/cables/precision_cable_guide.gd")
const CableFit := preload("res://assembly/cables/precision_cable_fit.gd")
const Collision := preload("res://assembly/precision_collision.gd")
const DimmOperation := preload("res://assembly/mounts/dimm_operation.gd")
const ENTRY_MARGIN := 0.001
const PSU_TUCK_CLEARANCE := 0.065
const STANDOFF_TURNS := 2.0 # Representative socket engagement, pending hardware measurement.
const MOUNT_CABLE := {&"cooler": &"cpu_fan", &"fan": &"rear_fan", &"gpu": &"gpu"}

var game: Node3D
var tools: Node3D
var tray: Node3D
var controls: Node3D
var collision: Collision
var dimm: DimmOperation
var hands: Array[Dictionary] = [{}, {}]
var shown_hands: Array[GloveVisual] = []
var item: Node3D
var item_volumes: Array = []
var hold_pose_correction := Transform3D.IDENTITY
var part_id := &""
var cable_id := &""
var cable_lead: Node3D
var cable_path := PackedVector3Array()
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
var pickup_pose := Transform3D.IDENTITY
var profile := {}
var cable_fit := CableFit.new()
var cable_guide := CableGuide.new()
var cable_hint := ""
var guide_entered := false
var ssd_socket_engaged := false
var pcie_clip_open := false
var pending_removal := false
var standoff_engaged := false
var standoff_turn := 0.0
var standoff_regrip := false
var cpu_resting := false
var _guides_enabled := true
var guides_visible: bool:
	get:
		return _guides_enabled and not game.is_assessment_active()
var cues: Array[MeshInstance3D] = []
var release_anchor := Vector3.ZERO
var supported_removal := false
var last_message := ""


## Initialize after the workbench has created its models and status display.
func setup(workbench: Node3D) -> void:
	game = workbench
	dimm = DimmOperation.new(self, game)
	collision = Collision.new(get_world_3d())
	tray = BoardTray.new()
	add_child(tray)
	tray.setup(game)
	tools = Fasteners.new()
	add_child(tools)
	tools.setup(self, game)
	controls = BenchControls.new()
	add_child(controls)
	controls.setup(self, game)
	register_collision_geometry()
	for index in 2:
		set_hand(index, Transform3D.IDENTITY, false, false, false, false)
		make_hand(index)
	make_guides()
	add_child(cable_guide)


func register_collision_geometry() -> void:
	# These direct children are the room, table, legs and rubber component mat.
	for node in game.get_children():
		if node is MeshInstance3D and node.mesh is BoxMesh:
			collision.register_box(node, node.get_aabb())
	for path in [^"FractalNorthChassis/Geometry", ^"FractalNorthChassis/GPUExpansionCovers", ^"WorkshopSurface/ChassisServiceBed", ^"WorkshopSurface/BenchFittings"]:
		collision.register_model(game.get_node(path))
	# Register moving board hardware separately so its current hinge angle is used.
	var subassemblies: Array = [&"PrimaryM2Shield", &"M2CaptiveCover", game.latch_target.name, game.ssd_lock.name]
	for cover: Node3D in controls.covers:
		subassemblies.append(cover.name)
		collision.register_model(cover)
	for dimm: Array in controls.clips.values():
		for pair: Array in dimm:
			for clip: Node3D in pair:
				subassemblies.append(clip.name)
				collision.register_model(clip)
	collision.register_model(controls.gpu_clip)
	collision.register_model(game.latch_model)
	var lock: MeshInstance3D = game.ssd_lock_model
	collision.register_model(game.ssd_lock, [lock.name])
	collision.register_model(lock)
	for nested_id: StringName in BoardTray.BENCH_PARTS:
		subassemblies.append(game.slot_nodes[nested_id].target.name)
	for id: StringName in game.parts:
		var excluded := subassemblies
		if id == &"board":
			# Printed layers, tiny passives and contact arrays sit on physical housings.
			excluded = subassemblies + [&"Silkscreen", &"BoardTraces", &"MicroComponents", &"SocketContacts", &"PCIe1Latch"]
		collision.register_model(game.source_nodes[id].model, excluded)
		if id == &"cooler":
			var cooler_excluded := excluded + [&"CoolerCenterFan", &"SecuFirm spring screw", &"SecuFirm spring screw_001"]
			collision.register_model(game.slot_nodes[id].model, cooler_excluded)
			if is_instance_valid(game.cooler_center_fan):
				collision.register_model(game.cooler_center_fan)
		else:
			collision.register_model(game.slot_nodes[id].model, excluded)
	var cover: Node3D = controls.m2_cover.cover
	collision.register_model(cover)
	collision.register_model(controls.paste_tool)
	for screw: Node3D in game.screw_instances:
		collision.register_model(screw)
	if is_instance_valid(tools.cooler_ears):
		collision.register_model(tools.cooler_ears)
	for entry in tools.mount_fasteners.values():
		for target in entry:
			collision.register_model(target.head)
	for id: StringName in game.cable_ports:
		var port: Dictionary = game.cable_ports[id]
		collision.register_model(port.loose)
		collision.register_model(port.seated)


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
		"driver_direction": -1, "driver_toggle": false, "driver_enabled": true,
	}


## Input adapters publish driver-only intent after sampling the ordinary hand.
## direction: -1 keeps the rocker setting, 0 is forward, 1 is reverse.
func set_driver_input(index: int, direction := -1, toggle := false, enabled := true) -> void:
	var hand := hands[index]
	hand.driver_direction = direction
	hand.driver_toggle = toggle
	hand.driver_enabled = enabled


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
		dot.hide()
		add_child(dot)
		cues.append(dot)


func toggle_guides() -> void:
	if game.is_assessment_active():
		return
	_guides_enabled = not _guides_enabled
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


func reset() -> void:
	clear_hold()
	tray.tick()
	tools.reset()
	controls.reset()
	dimm.reset()
	pcie_clip_open = false
	last_message = ""


func close_part_clips(id: StringName) -> void:
	if id in [&"ram_a", &"ram_b"]:
		dimm.lock(id)
	elif id == &"gpu":
		pcie_clip_open = false


func ram_clip_open(id: StringName, end_index: int) -> bool:
	return dimm.clip_open(id, end_index)


func ram_both_clips_open(id: StringName) -> bool:
	return dimm.both_clips_open(id)


func set_ram_clip_open(id: StringName, end_index: int, opened: bool) -> void:
	dimm.set_clip(id, end_index, opened)


func say(text: String) -> void:
	last_message = text
	game.status.text = text


func hand_busy(index: int) -> bool:
	return index == primary or index == secondary or controls.occupied(index)


func other_hand_supports(index: int, point: Vector3, radius: float) -> bool:
	var other := hands[1 - index]
	return other.active and not other.frozen and (other.grip or other.press or other.pinch) and other.pose.origin.distance_to(point) <= radius


func update_hands(delta: float) -> void:
	var accepts_parts: bool = not game.powered
	for i in 2:
		if not hands[i].active:
			tools.cancel_hand(i)
	if primary >= 0 and not hands[primary].active:
		if DimmOperation.supports(part_id):
			if not dimm.busy():
				dimm.release_tracked()
		else:
			clear_hold()
			say("手部追踪中断，已松开零件。")
	dimm.tick(delta)
	controls.tick()
	if accepts_parts:
		tools.tick(delta)
		if item:
			if not dimm.desktop_active() and not dimm.busy() and not hands[primary].frozen and (secondary < 0 or not hands[secondary].frozen):
				update_item()
		else:
			for i in 2:
				var hand := hands[i]
				if hand.active and (hand.just_grip or hand.just_pinch) and not tools.occupied(i) and not controls.occupied(i):
					if try_pickup(i):
						break
	else:
		tools.suspend_driver()
	update_guides()
	var headset := is_instance_valid(game.precision_xr)
	var clearance_synced := false
	for i in 2:
		var hand := hands[i]
		if hand.frozen:
			continue
		var operating: bool = hand.pinch or hand.grip or hand.press or hand_busy(i) or tools.occupied(i)
		var on_part := false
		if item and dimm.desktop_active():
			hand = part_visual_hand(i, i, false)
			hand.grip = true # Presentation only; session.hands remains unpressed.
			on_part = true
		elif item and part_id != &"" and hand_holds(i) and (i == primary or i == secondary):
			hand = part_visual_hand(i, primary_pad if i == primary else secondary_pad, headset)
			on_part = true
		elif item and cable_id != &"" and primary == i:
			hand = hand.duplicate()
			hand.pose = (item.get_node("Connector") as Node3D).global_transform
			hand.grip_style = CableConnector.SPECS[cable_id].style
		elif not seated_palms[i].is_empty():
			if hand.active and (hand.grip or hand.pinch) and not tools.occupied(i):
				var contact := seated_palms[i]
				hand = hand.merged(contact, true)
				hand.pose = hands[i].pose * contact.offset
				on_part = true
			else:
				seated_palms[i] = {}
		if tools.driver_hand == i:
			hand = tools.driver_visual_hand(hand, i)
			on_part = true
		elif controls.hand_contact[i].get("kind") == &"paste":
			hand = controls.paste_visual_hand(hand)
			on_part = true
		elif controls.m2_cover.is_held(i):
			hand = hand.duplicate()
			hand.pose = controls.m2_cover.hand_pose_for(controls.m2_cover.cover.global_transform)
		elif controls.cooler_mount.occupied(i):
			hand = hand.duplicate()
			hand.pose = controls.cooler_mount.held_hand_pose(i)
		if not headset and is_instance_valid(game.precision_desktop):
			hand = game.precision_desktop.part_hand_visual(i, hand, on_part, delta)
		var bench_contact: bool = hand.get("bench_pinch", false) or hand.get("bench_support", false) or hand.get("psu_ear", false)
		var check_clearance: bool = hand.active and hand.get("grip_style", &"") == &"" and (headset or bench_contact)
		if check_clearance and not clearance_synced:
			collision.sync()
			clearance_synced = true
		var desktop_gloves: bool = is_instance_valid(game.precision_desktop) and game.precision_desktop.show_virtual_gloves
		var show_idle_hand: bool = desktop_gloves and i == 1 and hand.active and game.precision_desktop.show_idle_hand()
		var show_glove: bool = headset or (desktop_gloves and (operating or hand.get("pregrasp", false) or show_idle_hand))
		shown_hands[i].display(hand, show_glove, delta,
			collision if check_clearance else null, headset, item if on_part else null)


func grip_target(pose: Transform3D, pad: int) -> Transform3D:
	return pose * Transform3D(Profiles.grip_frame(part_id, pad), profile.pads[pad])


## For narrow components the actual input pad is on the rim. The hand art's
## opposition frame sits between the thumb and index, one pad on either edge.
func part_art_target(pose: Transform3D, pad: int) -> Transform3D:
	return _art_target(part_id, pose, pad, profile, game.parts[part_id].size)


func _art_target(id: StringName, pose: Transform3D, pad: int, spec: Dictionary, size: Vector3) -> Transform3D:
	var target := pose * Transform3D(Profiles.grip_frame(id, pad), spec.pads[pad])
	if id == &"cpu":
		target.origin = pose * Vector3(0, -0.001, 0)
	elif id == &"ssd":
		target.origin = pose * Vector3(size.x * 0.5 - 0.010, -size.y * 0.5 + 0.0004, 0)
	return target


## Both palms roll around the front lower lip. The second hand slides deeper
## once the box clears the bench so the two palms support different corners.
func _psu_carry_frame(half: Vector3, pad: int, lift: float) -> Transform3D:
	var support := pad == 2
	var side := 1.0 if support else -1.0
	var tuck := smoothstep(0.0, PSU_TUCK_CLEARANCE, lift)
	var roll := Basis(Vector3.RIGHT, -PI * 0.5 * tuck)
	# Turn around the thumb on approach so the wrists come in below the label.
	var angle := 28.0 if support else 35.0
	var turn := Basis(Vector3.FORWARD, deg_to_rad(angle * side * (1.0 - tuck)))
	var thumb := Vector3(0.0046 * side, -0.0462, 0.0179)
	var dorsal := roll * Vector3.FORWARD
	var wrist := roll * turn * Vector3(cos(deg_to_rad(30)) * side, sin(deg_to_rad(30)), 0)
	var anchor := Vector3((half.x - 0.019 + 0.0025 * (1.0 - tuck)) * side, -half.y, -half.z)
	anchor += roll * (thumb - turn * thumb + Vector3.UP * lerpf(0.075, -0.026, tuck))
	if not support:
		anchor.x -= PrecisionKit.PSU_PLATE_THICKNESS
		anchor += roll * Vector3.UP * (0.008 * (1.0 - tuck))
		anchor.z += 0.042 * smoothstep(PSU_TUCK_CLEARANCE, 0.082, lift)
	return Transform3D(Basis(dorsal.cross(wrist), dorsal, wrist), anchor)


func part_visual_hand(index: int, pad: int, tracked: bool, source_id: StringName = &"") -> Dictionary:
	var input := hands[index]
	var preview := source_id != &""
	var id := source_id if preview else part_id
	if id == &"standoff":
		return input
	var size: Vector3 = game.parts[id].size
	var source: Node3D = game.source_nodes[id].model
	var pose := source.global_transform if preview else item.global_transform
	var hand := input.duplicate()
	var dimm_regrip := 0.0
	match id:
		&"board":
			hand.grip_style = &"board_pinch"
			hand.grip_thickness = size.y
		&"ram_a", &"ram_b":
			# The heat spreader lies flat on the mat. Pinch across its height
			# until the thumb has enough clearance to slip beneath the short end.
			if not preview:
				var height := pose.origin.y - source.global_position.y
				var flat := pose.basis.x.dot(Vector3.UP) > 0.92
				var near_mat := pose.origin.distance_squared_to(source.global_position) < 0.24 * 0.24
				if flat and near_mat and height < 0.050:
					dimm_above_mat = false
				elif not flat or height > 0.061:
					dimm_above_mat = true
				dimm_regrip = 1.0 if dimm_above_mat else 0.0
				if not tracked:
					var progress: float = dimm.regrip_progress(index)
					if progress >= 0.0:
						dimm_regrip = progress
			if dimm_regrip > 0.0 and dimm_regrip < 1.0:
				hand.dimm_regrip = dimm_regrip
				hand.dimm_edge_width = size.x
			hand.grip_style = &"precision_pinch" if dimm_regrip < 1.0 else &"board_pinch"
			hand.grip_thickness = size.y - 0.001 if dimm_regrip < 1.0 else size.x
		&"cpu":
			hand.grip_style = &"cpu_pinch"
			hand.grip_thickness = size.x
		&"ssd":
			hand.grip_style = &"precision_pinch"
			hand.grip_thickness = size.z
		&"psu":
			if pad < 2:
				hand.brace = true # The carrier ears accept a rearward palm push on the rails.
			else:
				hand.grip_style = &"psu_cradle"
		&"cooler":
			hand.grip_style = &"tray_cradle"
		&"gpu", &"fan":
			hand.grip_style = &"shallow_wrap"
	# Correct the controller-to-palm transform once on contact; every subsequent
	# tracked translation and wrist rotation passes through unfiltered.
	if not tracked:
		hand.grip_approach = 0.075 if id == &"board" else 0.05
	var target: Transform3D = hold_pose_correction * input.pose * grip_calibration[index] if tracked else _art_target(id, pose, pad, Profiles.part(id, size) if preview else profile, size)
	if id == &"ssd" and not tracked:
		# The distal rubber pad extends below the rigid shell at pickup.
		target.origin += Vector3.UP * 0.0012
	if id == &"psu" and pad >= 2:
		var half := size * 0.5
		# During the initial tilt the near corner can admit the palm before the
		# far edge leaves the mat. Measure clearance where each hand rolls in.
		var side := 1.0 if pad == 2 else -1.0
		var lip := pose * Vector3((half.x - 0.042) * side, -half.y, -half.z)
		var clearance := lip.y - (source.global_position.y - half.y)
		var lift := maxf(clearance, 0.0)
		var pads: Array = Profiles.part(id, size).pads if preview else profile.pads
		var input_frame := Transform3D(Profiles.grip_frame(id, pad), pads[pad])
		target *= input_frame.affine_inverse() * _psu_carry_frame(half, pad, lift)
		if not tracked:
			# Clear the sidewall with the thumb when spreading the fingers.
			var outside := Vector3.RIGHT if pad == 2 else Vector3.LEFT
			hand.grip_outward = (target.basis.y + pose.basis * outside).normalized()
			# On a rail hand-off the other hand holds the load. Leave both
			# contact faces before opening, including when the load is rolled.
			if lift >= PSU_TUCK_CLEARANCE:
				hand.grip_departure = hand.grip_outward * 0.085
			else:
				hand.grip_departure = hand.grip_outward * 0.060 + Vector3.UP * 0.067
	if id == &"board" and not tracked:
		# At rest there is only 1 mm under the PCB. Oppose the two hands
		# across its cut edges, then roll the thumbs underneath after lift.
		var rest := pose if preview else pickup_pose
		var offset := pose.origin - rest.origin
		var on_mat := (1.0 - smoothstep(0.006, 0.055, offset.y)) * (1.0 - smoothstep(0.06, 0.12, offset.slide(Vector3.UP).length()))
		var wrist_side := 1.0 if index == 0 else -1.0
		var outside := target.basis.z.slide(Vector3.UP).normalized()
		target.origin += (outside * 0.008 + Vector3.UP * 0.003) * on_mat
		target.basis *= Basis(Vector3.BACK, deg_to_rad(84.0 * wrist_side * on_mat))
	if id in [&"ram_a", &"ram_b"]:
		var end := -1.0 if pad == 0 else 1.0
		# Keep the pad away from the chamfer at the short end while the module lies flat.
		var flat := target.translated_local(Vector3(-end * 0.004, 0, -0.015))
		# As the module turns upright, migrate to the top lip to clear the socket.
		var tilt := smoothstep(0.15, 0.86, 1.0 - absf(pose.basis.x.dot(Vector3.UP)))
		var thin := target.translated_local(Vector3(-end * 0.008 * tilt, 0, -0.012 * tilt))
		thin.basis *= Basis(Vector3.UP, deg_to_rad(-end * 70.0 * tilt))
		target = flat.interpolate_with(thin, dimm_regrip)
		if not tracked and pad == 1:
			# Swing the far wrist around the pinch axis to pass alongside the cooler.
			var flat_alignment := pose.basis.x.dot(Vector3.UP)
			var carry_weight := smoothstep(0.65, 0.98, flat_alignment)
			target.basis *= Basis(Vector3.UP, deg_to_rad(-70.0) * carry_weight)
		if not tracked and not preview and dimm.press_pose_active():
			# Index pads push down on the upper lip, one at each end. The wrists
			# recede toward opposite short ends, revealing the slot and notch.
			var wrist := (Vector3.BACK * end + Vector3.UP * 0.30).normalized()
			var across := Vector3.UP.cross(wrist).normalized()
			var press_at := Vector3(0.0, size.y * 0.5 + 0.001, (size.z * 0.5 - 0.014) * end)
			target = pose * Transform3D(Basis(across, wrist.cross(across), wrist), press_at)
			hand.grip_style = &"dimm_press"
			hand.erase("dimm_regrip")
			hand.grip_departure = pose.basis * (Vector3.BACK * end * 0.057 + Vector3.UP * 0.086)
	hand.pose = target
	return hand


func hand_holds(index: int) -> bool:
	if index < 0 or not hands[index].active:
		return false
	if cable_id != &"" or part_id in [&"cpu", &"ssd", &"standoff"]:
		return hands[index].pinch
	return hands[index].grip


func mount_removal_issue(id: StringName) -> String:
	if game.powered:
		return "先按机箱电源键关机。"
	if id == &"cooler" and controls.cooler_fan_held():
		return "先放稳中置风扇，再移动散热器。"
	var cable: StringName = MOUNT_CABLE[id]
	if game.connected.has(cable):
		return "先拔下%s线头。" % game.CONNECTIONS[cable][0]
	if not tools.mount_clear(id):
		return "先用螺丝刀反转，退松%s的固定螺丝。" % game.parts[id].label
	return ""


func try_pickup(index: int) -> bool:
	var hand := hands[index]
	var best := 0.034
	var chosen: StringName = &""
	var chosen_pad := -1
	var removing := false
	for id: StringName in game.parts:
		var installed: bool = game.installed.has(id)
		if installed:
			if DimmOperation.supports(id):
				if not dimm.removal_issue(id).is_empty():
					continue
			elif id == &"gpu":
				if not controls.gpu_release_held:
					continue
			elif id not in [&"cooler", &"fan"]:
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
		if removing and not DimmOperation.supports(chosen):
			var issue := mount_removal_issue(chosen)
			if not issue.is_empty():
				say(issue)
				return false
		grab_part(index, chosen, chosen_pad, removing)
		# Both controllers can close on their pads during the same sample.
		update_support(item.global_transform)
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
	pickup_pose = game.source_nodes[id].model.global_transform
	visual.hide()
	if id == &"board":
		tray.begin_board_carry(item)
		# End a cover grip before sampling its attachment, as the bench controls
		# do while the board is in the air.
		if controls.m2_cover.is_held():
			controls.m2_cover.clear_contacts()
	item_volumes = part_collision_volumes(id)
	if id != &"board":
		collision.register(item, item_volumes)
	primary = index
	primary_pad = pad
	var pose: Transform3D = hands[index].pose
	grip_calibration[index] = pose.affine_inverse() * part_art_target(item.global_transform, pad)
	hold_offset = pose.affine_inverse() * item.global_transform
	pending_removal = removing
	if removing:
		tools._sync_mounts()
		collision.sync()
	release_anchor = item.global_position
	feedback.emit(index, 0.15)
	if removing and DimmOperation.supports(id):
		guide_entered = true
		say("卡扣已打开。双手托住内存两端，沿插槽轴抬起。")
	elif removing and id == &"gpu":
		supported_removal = controls.gpu_release_held
		say("锁扣已释放。另一只手托住显卡另一端，再沿插槽轴向提起。")
	elif removing:
		say("双手托住散热器两侧，竖直抬离安装桥。" if profile.dual else "握住风扇边框，沿安装方向退出固定孔。")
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
	var port: Dictionary = game.cable_ports[id]
	var parked: Node3D = port.seated if removing else port.loose
	item.global_transform = parked.global_transform * Transform3D(CableConnector.orientation(id).inverse(), Vector3.ZERO)
	var plug := CableConnector.make(id)
	item.add_child(plug)
	plug.basis = CableConnector.orientation(id)
	item_volumes = collision.model_boxes(item)
	collision.register(item, item_volumes)
	cable_lead = CableConnector.new_lead(self, id)
	cable_path = game.fixed_cable_path(id)
	game.refresh_parts()
	if not move_cable_lead(item.global_transform):
		clear_hold()
		say("线束走线受阻，请让出插头周围的空间。")
		return
	hold_offset = (hands[index].pose as Transform3D).affine_inverse() * item.global_transform
	feedback.emit(index, 0.14)


func update_item() -> void:
	if DimmOperation.supports(part_id) and not hand_holds(primary) and not hand_holds(secondary):
		dimm.release_tracked()
		return
	if standoff_engaged:
		turn_standoff()
		return
	if cpu_resting and not hand_holds(primary):
		var released_pose: Transform3D = hands[primary].pose * hold_offset
		var target := mount_pose()
		if released_pose.origin.distance_to(target.origin) <= 0.002 and Profiles.rotation_error(released_pose.basis, target.basis) <= deg_to_rad(profile.degrees):
			var picked_up := pickup_pose
			commit_part()
			if game.installed.has(&"cpu"):
				cpu_seated_on_release.emit(picked_up, released_pose)
		else:
			clear_hold()
		return
	if pending_removal and not DimmOperation.supports(part_id) and not hand_holds(primary):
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
		if DimmOperation.supports(part_id) and (guide_entered or pose.origin.distance_to(last_supported * profile.pads[primary_pad]) > float(profile.radius)):
			dimm.release_tracked()
			return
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
	if DimmOperation.supports(part_id):
		if pending_removal and secondary < 0:
			dimm.release_tracked()
			return
		var requested := wanted
		dimm.move_tracked(wanted)
		if item != null:
			hold_pose_correction = item.global_transform * requested.affine_inverse()
			if secondary >= 0:
				last_supported = item.global_transform
		return
	var requested := wanted
	wanted = resolve_part_pose(wanted)
	item.global_transform = wanted
	hold_pose_correction = wanted * requested.affine_inverse()
	if secondary >= 0:
		last_supported = wanted
	if pending_removal:
		update_mount_removal(wanted)
	elif part_id == &"ssd":
		update_ssd(wanted)
	else:
		guide_part(wanted)
	if item != null:
		hold_pose_correction = item.global_transform * requested.affine_inverse()


func part_collision_volumes(id: StringName) -> Array:
	var size: Vector3 = game.parts[id].size
	if id == &"standoff":
		# The narrow thread enters the tray's pilot bore; sweep the brass shoulder.
		return [collision.box(AABB(Vector3(-0.003, -0.0015, -0.003), Vector3(0.006, 0.0075, 0.006)))]
	if id in [&"ram_a", &"ram_b"]:
		# The thin PCB extends past both ends of the wider heat spreader and
		# slides between the open latch cheeks. Sweep each mesh at its own width.
		var volumes := []
		var to_item := item.global_transform.affine_inverse()
		for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
			var bounds: AABB = (to_item * mesh.global_transform) * mesh.get_aabb()
			if bounds.size.x > Collision.SKIN * 2.0: # Skip printed surface markings.
				volumes.append(collision.box(bounds))
		return volumes
	if id == &"ssd":
		# The 2280 tail surrounds a 3 mm-radius mounting post. Keep its cutout
		# free while sweeping the laminate and the packages above it.
		var pcb := item.find_child("M-key 2280 laminate", true, false) as MeshInstance3D
		var bounds: AABB = (item.global_transform.affine_inverse() * pcb.global_transform) * pcb.get_aabb()
		var main := bounds
		main.size.x -= 0.003
		var volumes := [collision.box(main)]
		for side: float in [-1, 1]:
			var wing := bounds
			wing.position.x = main.end.x
			wing.size.x = 0.003
			wing.size.z = bounds.size.z * 0.5 - 0.003
			if side > 0:
				wing.position.z = bounds.end.z - wing.size.z
			volumes.append(collision.box(wing))
		var chips := item.find_child("Controller DRAM and NAND packages", true, false) as MeshInstance3D
		volumes.append(collision.box((item.global_transform.affine_inverse() * chips.global_transform) * chips.get_aabb()))
		return volumes
	if id == &"gpu":
		# Sweep the shroud, backplate and bracket separately. Only the thin
		# keyed fingers extend all the way down into the PCIe channel.
		var volumes := []
		var inverse := item.global_transform.affine_inverse()
		for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
			var bounds: AABB = (inverse * mesh.global_transform) * mesh.get_aabb()
			if mesh.name == &"PCIeKeyedEdge":
				var notch := AABB(Vector3(game.GPU_EDGE_KEY - 0.0016, bounds.position.y, bounds.position.z), Vector3(0.0032, 0.004, bounds.size.z))
				volumes.append(collision.box(AABB(bounds.position, Vector3(notch.position.x - bounds.position.x, bounds.size.y, bounds.size.z))))
				volumes.append(collision.box(AABB(Vector3(notch.end.x, bounds.position.y, bounds.position.z), Vector3(bounds.end.x - notch.end.x, bounds.size.y, bounds.size.z))))
				volumes.append(collision.box(AABB(notch.position + Vector3.UP * notch.size.y, Vector3(notch.size.x, bounds.size.y - notch.size.y, bounds.size.z))))
			elif bounds.has_volume():
				volumes.append(collision.box(bounds))
		return volumes
	if id == &"cooler":
		return PrecisionKit.cooler_volumes(item, collision)
	if id == &"board":
		return tray.carry_collision_volumes(collision)
	return [collision.box(AABB(-size * 0.5, size))]


func active_model(id: StringName) -> Node3D:
	return game.slot_nodes[id].model if game.installed.has(id) else game.source_nodes[id].model


func resolve_part_pose(wanted: Transform3D) -> Transform3D:
	var receivers: Array = []
	var mount := mount_pose()
	var axis: Vector3 = mount.basis * profile.axis
	var delta := wanted.origin - mount.origin
	var along := delta.dot(axis)
	# The guided insertion can include deliberate overlap with a modeled socket.
	# The rest of the bench and all other components continue to block movement.
	var insertion := guide_entered and delta.slide(axis).length() <= float(profile.clearance) and along >= -0.003 and along <= float(profile.travel) + 0.018 and Profiles.rotation_error(wanted.basis, mount.basis) <= deg_to_rad(profile.degrees)
	if (part_id in [&"cpu", &"ram_a", &"ram_b", &"gpu"] and insertion) or (part_id == &"ssd" and (guide_entered or ssd_socket_engaged) and delta.length() < 0.028):
		receivers.append(active_model(&"board"))
	if part_id == &"cpu" and insertion and game.cpu_latch_open:
		receivers.append(game.latch_model)
	if part_id == &"standoff" and insertion:
		var case_geom := game.get_node_or_null(^"FractalNorthChassis/Geometry")
		if case_geom != null:
			receivers.append(case_geom)
	if part_id in [&"ram_a", &"ram_b"] and insertion and dimm.both_clips_open(part_id):
		var board_idx := 1 if game.installed.has(&"board") else 0
		if controls.clips.has(part_id):
			for clip in controls.clips[part_id][board_idx]:
				receivers.append(clip)
	if part_id == &"gpu" and insertion and pcie_clip_open and is_instance_valid(controls.gpu_clip):
		receivers.append(controls.gpu_clip)
	if part_id == &"ssd" and (guide_entered or ssd_socket_engaged) and delta.length() < 0.028 and is_instance_valid(game.ssd_lock):
		receivers.append(game.ssd_lock)
	return collision.move_volume(item, wanted, item_volumes, receivers)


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
	if DimmOperation.supports(part_id):
		dimm.guide(wanted)
		return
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
	if part_id == &"gpu" and not pcie_clip_open:
		say("先按下打开 PCI_E1 插槽尾端的显卡卡扣。")
		return
	if part_id == &"cooler" and not controls.cooler_mount.ready_for_cooler():
		say("散热器需要四个 AM5 隔柱和两条已紧固的安装桥。")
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
	var ready := ready_to_press()
	var seating := ready and along >= -0.003 and along <= 0.001
	var stop := 0.0 if ready else travel * 0.54
	# The board and cooler must reach their exact contact planes before committing.
	if part_id not in [&"board", &"cooler"] or not seating:
		fitted.origin += axis * maxf(along, stop)
	var accepted := resolve_part_pose(fitted)
	if not accepted.is_equal_approx(fitted):
		return
	item.global_transform = accepted
	if seating:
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
	item.global_transform = resolve_part_pose(mount * Transform3D(b, mouth - b * pivot))
	var tail := item.global_transform * Vector3(length * 0.5 - 0.010, 0.001, 0)
	if Profiles.rotation_error(item.global_basis, mount.basis) <= deg_to_rad(3) and item.global_position.distance_to(mount.origin) <= 0.002 and (hands[primary].press or other_hand_supports(primary, tail, 0.011)):
		commit_part()
		say("M.2 尾端已压平，按住尾端并转动锁扣。")
	else:
		say("以插槽为支点压低 M.2 的尾端。")


func move_cable_lead(pose: Transform3D) -> bool:
	var connector := item.get_node(^"Connector") as Node3D
	var previous := item.global_transform
	item.global_transform = pose
	collision.sync()
	var plug := connector.global_transform
	var path: PackedVector3Array = game.cable_router.route(cable_lead, cable_id, game.cable_ports[cable_id].anchor, plug, item, cable_path)
	if path.is_empty():
		item.global_transform = previous
		collision.sync()
		return false
	cable_path = path
	CableConnector.show_lead(cable_lead, path, plug)
	return true


func update_cable(wanted: Transform3D) -> void:
	var port: Node3D = game.cable_ports[cable_id].end
	var at := port.global_position
	var hand := hands[primary]
	var pose := Transform3D(hand.pose.basis * CableFit.PALM_DOWN.inverse(), wanted.origin)
	var offset := pose.origin - at
	var receivers: Array = []
	var at_socket := offset.slide(Vector3.UP).length() <= 0.004 and offset.y >= CableFit.SEAT_HEIGHTS.x and offset.y <= CableFit.ENTRY_HEIGHTS.y and CableFit.aligned(hand.pose.basis)
	if at_socket and (pending_removal or guide_entered):
		var device: StringName = &"gpu" if cable_id == &"gpu" else &"board"
		receivers.append(active_model(device))
	var fitted := collision.move_volume(item, pose, item_volumes, receivers)
	if not move_cable_lead(fitted):
		show_cable_hint("线束走线受阻，请退回或改变方向。")
		return
	var delta := item.global_position - at
	if pending_removal:
		if CableFit.can_unplug(cable_id, delta, hand.pose.basis, hand.press) and game.disconnect_cable(cable_id):
			clear_hold()
		return
	var stage := cable_fit.insertion_stage(delta, hand.pose.basis, hand.press, guide_entered)
	guide_entered = cable_fit.entered
	if stage == CableFit.Stage.SEATED:
		if game.connect_cable(cable_id):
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
	item.global_transform = resolve_part_pose(Transform3D(Basis(Vector3.UP, -standoff_turn), pose.origin + Vector3.UP * gap))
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


func update_mount_removal(wanted: Transform3D) -> void:
	var mount := mount_pose()
	var axis: Vector3 = (mount.basis * profile.axis).normalized()
	var lift := wanted.origin - release_anchor
	if (part_id == &"gpu" and not supported_removal) or (profile.dual and not support_at_pose(wanted)) or lift.slide(axis).length() > 0.006:
		item.global_transform = mount
		return
	var clearance := 0.014 if part_id == &"gpu" else float(profile.travel)
	if lift.dot(axis) < clearance - 0.0001:
		return
	var issue := mount_removal_issue(part_id)
	if not issue.is_empty():
		clear_hold()
		say(issue)
		return
	game.installed.erase(part_id)
	if part_id == &"gpu":
		pcie_clip_open = true
		game.manual_training.procedures.remove_placement(52, &"video_cable", &"gpu_dp")
	pending_removal = false
	guide_entered = false
	game.refresh_parts()
	say("%s已从安装位取下。" % game.parts[part_id].label)


func commit_part() -> void:
	var id := part_id
	var hand := primary
	var other := secondary
	var is_dimm := DimmOperation.supports(id)
	var desktop_dimm := is_dimm and dimm.desktop_active()
	if is_dimm and not dimm.commit_install():
		return
	# A click-fit or the guide can finish before the user's grip is released.
	# Preserve the fitted wrist over those final frames on the seated part.
	for i in [hand, other]:
		if i < 0 or not hand_holds(i):
			continue
		var palm := part_visual_hand(i, primary_pad if i == hand else secondary_pad, is_instance_valid(game.precision_xr))
		seated_palms[i] = {"offset": (hands[i].pose as Transform3D).affine_inverse() * palm.pose, "grip_style": palm.get("grip_style", &""), "grip_thickness": palm.get("grip_thickness", 0.0016), "brace": palm.get("brace", false)}
		if palm.has("grip_departure"):
			seated_palms[i].grip_departure = palm.grip_departure
	clear_hold()
	if not is_dimm and not game.finish_precision_install(id):
		return
	close_part_clips(id)
	controls.part_installed(id)
	feedback.emit(hand, 0.48 if id in [&"ram_a", &"ram_b", &"gpu"] else 0.24)
	if other >= 0:
		feedback.emit(other, 0.37)
	if desktop_dimm:
		dimm.finish_release()


func clear_hold() -> void:
	dimm.clear_motion()
	dismiss_cable_hint()
	if cable_lead:
		cable_lead.hide()
		cable_lead.queue_free()
		cable_lead = null
		cable_path = PackedVector3Array()
	if part_id == &"board":
		tray.finish_board_carry()
	if item:
		item.hide()
		item.queue_free()
	item = null
	item_volumes = []
	hold_pose_correction = Transform3D.IDENTITY
	var had_item := part_id != &"" or cable_id != &""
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
		game.refresh_parts()

