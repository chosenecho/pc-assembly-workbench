extends SceneTree
## Headless regression for Layer 1 PCMachine + 5 generic physical primitives + Platform 1 manifest.

const PCMachine := preload("res://core/pc_machine.gd")
const FastenerPrimitive := preload("res://core/primitives/fastener.gd")
const North7700XManifest := preload("res://platform/north_7700x/platform_manifest.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func verify(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: %s" % msg)


func _tighten_all(m: PCMachine, part_id: StringName) -> void:
	var p := m.parts[part_id]
	for fid in p.fastener_ids:
		var f := m.fasteners[fid]
		if not f.is_seated():
			m.seat_fastener(fid)
	# Drive iteratively so alternating spring screws complete cleanly.
	for _pass in 6:
		var any := false
		for fid in p.fastener_ids:
			var f := m.fasteners[fid]
			if not f.is_tight():
				var res := m.drive_fastener(fid, f.travel)
				if res.ok:
					any = true
		if not any:
			break


func _loosen_and_remove(m: PCMachine, part_id: StringName) -> void:
	var p := m.parts[part_id]
	for fid in p.fastener_ids:
		var f := m.fasteners[fid]
		if not f.is_loose():
			m.drive_fastener(fid, -f.travel)
		if f.kind != FastenerPrimitive.Kind.CAPTIVE_SCREW and f.is_seated():
			m.unseat_fastener(fid)
	var res := m.remove_part(part_id)
	verify(res.ok, "Remove %s succeeds (%s)" % [part_id, res.reason])


func run() -> void:
	var m := North7700XManifest.build_machine()

	# 1) Empty machine scores 0 / 100.
	verify(m.evaluate_score().total == 0, "Empty PCMachine scores 0")

	# 2) Pre-assemble motherboard on mat: CPU + AM5 cap auto-pop + keyed RAM + M.2 cover/liner/SSD.
	verify(m.toggle_mechanism(&"am5_lever", true).ok, "Open AM5 lever")
	verify(m.install_part(&"cpu").ok, "Seat Ryzen 7 7700X")
	verify(not m.surfaces[&"am5_socket_cap"].is_complete(), "AM5 socket cap starts present")
	var close_am5 := m.toggle_mechanism(&"am5_lever", false)
	verify(close_am5.ok and m.surfaces[&"am5_socket_cap"].is_complete(), "Closing AM5 lever auto-pops socket protector cap")

	# RAM orientation keying check
	m.toggle_mechanism(&"dimm_a2_north", true)
	m.toggle_mechanism(&"dimm_a2_south", true)
	m.parts[&"ram_a"].rotate_step(1)
	verify(not m.install_part(&"ram_a").ok, "Backwards RAM is blocked by physical key")
	m.parts[&"ram_a"].rotate_step(1)
	verify(m.install_part(&"ram_a").ok and m.dimm_recognized(&"ram_a"), "Rotated RAM seats and auto-locks clips")
	m.toggle_mechanism(&"dimm_b2_north", true)
	m.toggle_mechanism(&"dimm_b2_south", true)
	verify(m.install_part(&"ram_b").ok and m.dimm_recognized(&"ram_b"), "RAM B seats cleanly")

	# M.2 cover removal -> SSD -> latch -> peel liner -> refit cover
	verify(not m.install_part(&"ssd").ok, "M.2 cover blocks SSD installation")
	_loosen_and_remove(m, &"m2_cover")
	verify(m.install_part(&"ssd").ok, "SSD seats after cover removal")
	verify(m.toggle_mechanism(&"m2_latch", false).ok and m.ssd_recognized(), "M.2 latch secures SSD")
	verify(m.apply_surface(&"m2_liner").ok, "Peel blue M.2 thermal liner while cover is on tray")
	verify(m.install_part(&"m2_cover").ok, "Refit M.2 cover")
	_tighten_all(m, &"m2_cover")
	verify(m.is_part_secured(&"m2_cover"), "M.2 cover fastened")

	# 3) Case standoff + board + screws (and rear fan occlusion rule on board_screw_0)
	verify(m.install_part(&"standoff").ok, "Install 9th standoff")
	_tighten_all(m, &"standoff")
	verify(m.install_part(&"board").ok, "Install motherboard into case")

	# Test hardcore flip slip BEFORE fastening board!
	var flip_loose := m.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	verify(&"board" in flip_loose.slipped_parts and not m.is_part_mounted(&"board"), "Flipping case with 0 board screws slips motherboard safely back to tray")
	m.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)
	verify(m.install_part(&"board").ok, "Re-seat motherboard after slip")

	# Rear fan occludes board_screw_0 if installed early
	verify(m.install_part(&"fan").ok, "Install rear fan")
	verify(not m.seat_fastener(&"board_screw_0").ok, "Rear fan physically occludes board corner screw 0")
	verify(m.remove_part(&"fan").ok, "Remove unfastened rear fan")
	_tighten_all(m, &"board")
	verify(m.fastened_count(&"board") == 9, "All 9 board screws tightened")
	verify(m.install_part(&"fan").ok, "Re-install rear fan")
	_tighten_all(m, &"fan")

	# 4) Cooler mount kit -> paste + guard peel -> SPLIT NH-D15S (tower first, screws, THEN NF-A15 fan!)
	_loosen_and_remove(m, &"stock_rail_0")
	_loosen_and_remove(m, &"stock_rail_1")
	for i in 4:
		verify(m.install_part(StringName("spacer_%d" % i)).ok, "Install spacer %d" % i)
	verify(m.install_part(&"bridge_north").ok and m.install_part(&"bridge_south").ok, "Install Noctua mounting bridges")
	_tighten_all(m, &"bridge_north")
	_tighten_all(m, &"bridge_south")
	for i in 5:
		verify(m.apply_surface(&"cpu_paste", i).ok, "Apply paste dot %d" % i)
	verify(m.apply_surface(&"cooler_base_guard").ok, "Remove cooler base protective guard")
	verify(m.install_part(&"cooler_tower").ok, "Install bare NH-D15S heatsink tower")

	# If player clips NF-A15 fan BEFORE tightening spring screws, fan occludes spring screws!
	verify(m.install_part(&"cooler_fan").ok, "Clip NF-A15 fan")
	verify(not m.can_drive_fastener(&"cooler_spring_0", true).ok, "Mounted NF-A15 fan blocks spring screw driver axis")
	verify(m.remove_part(&"cooler_fan").ok, "Remove NF-A15 fan to expose spring screws")

	# Alternating spring screw tightening check
	var one_side := m.drive_fastener(&"cooler_spring_0", 0.0024)
	verify(one_side.ok and one_side.stop_reason == &"alternate", "Single-side spring screw stops at alternating limit")
	_tighten_all(m, &"cooler_tower")
	verify(m.is_part_secured(&"cooler_tower"), "Cooler tower fastened via alternating spring screws")
	verify(m.install_part(&"cooler_fan").ok, "Clip NF-A15 center fan after tower is secured")

	# 5) GPU blocked by rear slot covers -> loosen & remove covers -> open PCIe clip -> install GPU
	m.toggle_mechanism(&"pcie_clip", true)
	verify(not m.install_part(&"gpu").ok, "GPU blocked by installed PCIe slot covers")
	_loosen_and_remove(m, &"gpu_cover_0")
	_loosen_and_remove(m, &"gpu_cover_1")
	verify(m.install_part(&"gpu").ok, "GPU installs after slot covers removed")
	_tighten_all(m, &"gpu")

	# 6) PSU + Double-ended modular cables + manual & smart back-side grommet routing
	verify(m.install_part(&"psu").ok, "Install MSI A850G PSU")
	_tighten_all(m, &"psu")
	verify(not m.connect_cable_device(&"board", &"atx_24pin").ok, "Modular 24-pin cannot connect device end before PSU modular end")
	verify(m.connect_cable_source(&"board", &"psu_atx24").ok, "Connect 24-pin PSU modular end")
	verify(m.connect_cable_source(&"cpu_1", &"psu_eps_a").ok, "Connect EPS 1 PSU modular end")
	verify(m.connect_cable_source(&"cpu_2", &"psu_eps_b").ok, "Connect EPS 2 PSU modular end")
	verify(m.connect_cable_source(&"gpu", &"psu_gpu16").ok, "Connect GPU 16-pin PSU modular end")

	# Flip to back-routing side (all fastened parts stay put!)
	var flip_back := m.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BACK)
	verify(flip_back.slipped_parts.is_empty(), "All fastened parts remain secure when flipped to back-routing side")
	verify(m.route_cable_grommet(&"board", &"Grommet_ATX24").ok, "Manually pass 24-pin through rubber grommet on back side")
	verify(m.install_part(&"cable_panel").ok, "Mount steel cable side panel on back side")

	# Flip back to board side and plug internal + front-panel cables (testing smart auto-grommet & JFP1 miswire!)
	m.set_chassis_posture(PCMachine.ChassisPosture.FLAT_BOARD)
	verify(m.connect_cable_device(&"board", &"atx_24pin").ok, "Connect 24-pin to motherboard")
	verify(m.connect_cable_device(&"cpu_1", &"cpu_eps1").ok and m.cables[&"cpu_1"].routed_grommet == &"Grommet_EPS", "EPS 1 smart-routes through EPS grommet")
	verify(m.connect_cable_device(&"cpu_2", &"cpu_eps2").ok, "Connect EPS 2")
	verify(m.connect_cable_device(&"gpu", &"gpu_16pin").ok, "Connect GPU 16-pin")
	verify(m.connect_cable_device(&"cpu_fan", &"cpu_fan1").ok, "Connect CPU_FAN")
	verify(m.connect_cable_device(&"rear_fan", &"sys_fan1").ok, "Connect rear fan")
	verify(m.connect_cable_device(&"fan_front_top", &"sys_fan2").ok, "Connect front top fan")
	verify(m.connect_cable_device(&"fan_front_bottom", &"sys_fan3").ok, "Connect front bottom fan")
	verify(m.connect_cable_device(&"hd_audio", &"jaud1").ok, "Connect HD AUDIO")
	verify(m.connect_cable_device(&"usb_a_lead", &"front_usb_a_header").ok, "Connect front USB-A")
	verify(m.connect_cable_device(&"usb_c_lead", &"front_usb_c_header").ok, "Connect front USB-C")

	# Miswire POWER SW to JFP1 RESET -> case power button does nothing!
	verify(m.connect_cable_device(&"power_sw", &"jfp1_reset").ok, "POWER SW physically fits wrong JFP1 RESET pins")
	verify(m.install_part(&"glass_panel").ok, "Mount glass side panel")
	var upright := m.set_chassis_posture(PCMachine.ChassisPosture.UPRIGHT)
	verify(upright.slipped_parts.is_empty(), "Standing chassis upright keeps all fastened parts secure")

	verify(m.connect_cable_device(&"ac_cord", &"psu_ac").ok, "Connect AC cord")
	verify(m.connect_cable_device(&"dp_cable", &"board_dp").ok, "DP cable can be mis-plugged into motherboard DP")
	verify(m.connect_cable_device(&"usb_keyboard", &"rear_usb").ok, "Connect USB keyboard")
	verify(m.toggle_mechanism(&"psu_switch", true).ok, "Switch PSU O/I rocker to I")

	verify(not m.press_case_power().powered, "Miswired POWER SW on JFP1 RESET does not power on the PC")

	# Fix POWER SW -> boot -> verify board DP gives no signal -> move DP to GPU -> signal!
	m.disconnect_cable_device(&"power_sw")
	verify(m.connect_cable_device(&"power_sw", &"jfp1_power").ok, "Move POWER SW to JFP1 PWR_SW")
	verify(m.press_case_power().powered and m.post_passed(), "Correctly wired PC powers on and passes POST")
	verify(not m.display_has_signal(), "DP plugged into motherboard gives no GPU signal")
	m.disconnect_cable_device(&"dp_cable")
	verify(m.connect_cable_device(&"dp_cable", &"gpu_dp").ok and m.display_has_signal(), "Moving DP to GPU delivers UEFI signal")

	# 7) Full 100 / 100 scorecard from PCMachine alone!
	var score := m.evaluate_score()
	verify(score.total == 100, "Complete real build earns 100 / 100 (got %d)" % score.total)

	# 8) Hardcore live-power trip check!
	var live_unplug := m.disconnect_cable_device(&"cpu_fan")
	verify(live_unplug.tripped and not m.powered and not m.is_mechanism_open(&"psu_switch"), "Unplugging internal cable while powered trips PSU protection and cuts power")

	print("PCMachine core regression: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
