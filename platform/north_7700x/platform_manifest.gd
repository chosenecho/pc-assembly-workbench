extends RefCounted
## Declarative manifest for Platform 1:
## Fractal North TG + MSI MAG B650 TOMAHAWK WIFI + Ryzen 7 7700X
## + Noctua NH-D15S (split tower & NF-A15 fan) + RTX 4070 + MSI A850G PCIE5.

const PCMachine := preload("res://core/pc_machine.gd")
const MountablePart := preload("res://core/primitives/mountable_part.gd")
const FastenerPrimitive := preload("res://core/primitives/fastener.gd")
const MechanismPrimitive := preload("res://core/primitives/mechanism.gd")
const CableHarnessPrimitive := preload("res://core/primitives/cable_harness.gd")
const SurfaceStatePrimitive := preload("res://core/primitives/surface_state.gd")

const BOARD_TRAVEL := 0.0024
const MOUNT_TRAVEL := 0.0024
const M2_TRAVEL := 0.0018
const KIT_TRAVEL := 0.0020


static func build_machine() -> PCMachine:
	var m := PCMachine.new()
	_register_mechanisms(m)
	_register_surfaces(m)
	_register_parts(m)
	_register_fasteners(m)
	_register_cables(m)
	m.reset()
	return m


static func _register_mechanisms(m: PCMachine) -> void:
	m.register_mechanism({
		"id": &"am5_lever", "label": "AM5 金属压杆", "kind": MechanismPrimitive.Kind.LEVER,
		"part_id": &"board", "initial_open": false,
		"blocked_by_parts": [&"cooler_tower"],
		"require_part_mounted_to_close": &"cpu",
	})
	for slot_prefix in [["dimm_a2", "DIMMA2"], ["dimm_b2", "DIMMB2"]]:
		for end_pair in [["north", "上端"], ["south", "下端"]]:
			m.register_mechanism({
				"id": StringName("%s_%s" % [slot_prefix[0], end_pair[0]]),
				"label": "%s %s卡扣" % [slot_prefix[1], end_pair[1]],
				"kind": MechanismPrimitive.Kind.LATCH,
				"part_id": &"board", "initial_open": false,
			})
	m.register_mechanism({
		"id": &"pcie_clip", "label": "PCI_E1 显卡插槽卡扣", "kind": MechanismPrimitive.Kind.LATCH,
		"part_id": &"board", "initial_open": false,
	})
	m.register_mechanism({
		"id": &"m2_latch", "label": "M.2_1 尾端旋转锁扣", "kind": MechanismPrimitive.Kind.LATCH,
		"part_id": &"board", "initial_open": true,
		"require_part_mounted_to_close": &"ssd",
	})
	m.register_mechanism({
		"id": &"psu_switch", "label": "电源背面 O/I 总开关", "kind": MechanismPrimitive.Kind.SWITCH,
		"part_id": &"psu", "initial_open": false, "is_external": true,
	})
	m.register_mechanism({
		"id": &"case_power_button", "label": "机箱顶部电源键", "kind": MechanismPrimitive.Kind.BUTTON,
		"part_id": &"case", "initial_open": false, "is_external": true,
	})


static func _register_surfaces(m: PCMachine) -> void:
	m.register_surface({
		"id": &"cpu_paste", "label": "CPU 顶盖硅脂 (NT-H1)", "kind": SurfaceStatePrimitive.Kind.PASTE_DOTS,
		"owner_part_id": &"cpu", "target_count": 5,
	})
	m.register_surface({
		"id": &"m2_liner", "label": "M.2 导热垫蓝色离型膜", "kind": SurfaceStatePrimitive.Kind.PEEL_LINER,
		"owner_part_id": &"m2_cover", "target_count": 1,
	})
	m.register_surface({
		"id": &"cooler_base_guard", "label": "散热塔底保护膜/护盖", "kind": SurfaceStatePrimitive.Kind.PROTECTIVE_GUARD,
		"owner_part_id": &"cooler_tower", "target_count": 1,
	})
	m.register_surface({
		"id": &"am5_socket_cap", "label": "AM5 插座塑料保护盖", "kind": SurfaceStatePrimitive.Kind.PROTECTIVE_GUARD,
		"owner_part_id": &"board", "target_count": 1,
	})


static func _register_parts(m: PCMachine) -> void:
	m.register_part({
		"id": &"standoff", "label": "备用铜柱", "definition_id": "fractal.north.mainboard_standoff",
		"socket_id": &"case_standoff_9", "fastener_ids": [&"standoff_thread"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"board", "label": "主板", "definition_id": "msi.mag.b650.tomahawk.wifi",
		"socket_id": &"case_atx_tray",
		"fastener_ids": [
			&"board_screw_0", &"board_screw_1", &"board_screw_2",
			&"board_screw_3", &"board_screw_4", &"board_screw_5",
			&"board_screw_6", &"board_screw_7", &"board_screw_8",
		],
		"min_fasteners_for_flip": 2,
	})
	m.register_part({
		"id": &"cpu", "label": "处理器", "definition_id": "amd.ryzen7.7700x",
		"socket_id": &"am5_socket", "parent_part_id": &"board", "can_preinstall_on_mat": true,
		"required_mechanisms_open": [&"am5_lever"],
		"required_mechanisms_for_remove": [&"am5_lever"],
		"flip_lock_mechanisms_closed": [&"am5_lever"],
	})
	m.register_part({
		"id": &"ram_a", "label": "内存 A", "definition_id": "kingston.fury.kf560c36bbek2-32",
		"socket_id": &"dimm_a2", "parent_part_id": &"board", "can_preinstall_on_mat": true,
		"required_mechanisms_open": [&"dimm_a2_north", &"dimm_a2_south"],
		"required_mechanisms_for_remove": [&"dimm_a2_north", &"dimm_a2_south"],
		"auto_close_mechanisms_on_install": [&"dimm_a2_north", &"dimm_a2_south"],
		"flip_lock_mechanisms_closed": [&"dimm_a2_north", &"dimm_a2_south"],
		"orientation_steps": 2,
	})
	m.register_part({
		"id": &"ram_b", "label": "内存 B", "definition_id": "kingston.fury.kf560c36bbek2-32",
		"socket_id": &"dimm_b2", "parent_part_id": &"board", "can_preinstall_on_mat": true,
		"required_mechanisms_open": [&"dimm_b2_north", &"dimm_b2_south"],
		"required_mechanisms_for_remove": [&"dimm_b2_north", &"dimm_b2_south"],
		"auto_close_mechanisms_on_install": [&"dimm_b2_north", &"dimm_b2_south"],
		"flip_lock_mechanisms_closed": [&"dimm_b2_north", &"dimm_b2_south"],
		"orientation_steps": 2,
	})
	m.register_part({
		"id": &"m2_cover", "label": "M.2 散热盖",
		"socket_id": &"m2_1_cover", "parent_part_id": &"board", "can_preinstall_on_mat": true,
		"initial_state": MountablePart.State.MOUNTED,
		"fastener_ids": [&"m2_cover_screw_0", &"m2_cover_screw_1"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"ssd", "label": "M.2 固态硬盘", "definition_id": "samsung.990pro.2tb.bw",
		"socket_id": &"m2_1_slot", "parent_part_id": &"board", "can_preinstall_on_mat": true,
		"blocked_by_mounted": [&"m2_cover"],
		"required_mechanisms_for_remove": [&"m2_latch"],
		"flip_lock_mechanisms_closed": [&"m2_latch"],
	})
	# Factory AM5 plastic rails (start mounted on motherboard, removed before Noctua kit)
	for i in 2:
		m.register_part({
			"id": StringName("stock_rail_%d" % i), "label": "原厂塑料支架 %d" % (i + 1),
			"socket_id": StringName("am5_rail_%d" % i), "parent_part_id": &"board", "can_preinstall_on_mat": true,
			"initial_state": MountablePart.State.MOUNTED,
			"fastener_ids": [StringName("stock_screw_%d" % (i * 2)), StringName("stock_screw_%d" % (i * 2 + 1))],
			"min_fasteners_for_flip": 1,
		})
	# Noctua AM5 spacers & mounting bridges
	for i in 4:
		m.register_part({
			"id": StringName("spacer_%d" % i), "label": "AM5 灰色隔柱 %d" % (i + 1),
			"socket_id": StringName("am5_spacer_%d" % i), "parent_part_id": &"board",
			"blocked_by_mounted": [&"stock_rail_0", &"stock_rail_1"],
		})
	m.register_part({
		"id": &"bridge_north", "label": "NORTH 安装桥",
		"socket_id": &"am5_bridge_north", "parent_part_id": &"board",
		"required_mounted_parts": [&"spacer_0", &"spacer_1"],
		"fastener_ids": [&"kit_screw_0", &"kit_screw_1"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"bridge_south", "label": "SOUTH 安装桥",
		"socket_id": &"am5_bridge_south", "parent_part_id": &"board",
		"required_mounted_parts": [&"spacer_2", &"spacer_3"],
		"fastener_ids": [&"kit_screw_2", &"kit_screw_3"],
		"min_fasteners_for_flip": 1,
	})
	# NH-D15S SPLIT: bare heatsink tower + independent NF-A15 center fan!
	m.register_part({
		"id": &"cooler_tower", "label": "NH-D15S 散热塔体", "definition_id": "noctua.nh-d15s",
		"socket_id": &"cpu_cooler_mount", "parent_part_id": &"board",
		"required_mounted_parts": [&"cpu", &"bridge_north", &"bridge_south"],
		"required_fasteners_for_install": [&"kit_screw_0", &"kit_screw_1", &"kit_screw_2", &"kit_screw_3"],
		"fastener_ids": [&"cooler_spring_0", &"cooler_spring_1"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"cooler_fan", "label": "NF-A15 中央风扇", "definition_id": "noctua.nh-d15s",
		"socket_id": &"tower_center_bay", "parent_part_id": &"cooler_tower",
		"required_mounted_parts": [&"cooler_tower"],
	})
	# GPU rear expansion slot covers (start mounted, must be removed before GPU)
	for i in 2:
		m.register_part({
			"id": StringName("gpu_cover_%d" % i), "label": "PCIe 槽挡片 %d" % (i + 1),
			"socket_id": StringName("case_pcie_cover_%d" % i),
			"initial_state": MountablePart.State.MOUNTED,
			"fastener_ids": [StringName("gpu_cover_screw_%d" % i)],
		})
	m.register_part({
		"id": &"gpu", "label": "显卡", "definition_id": "msi.rtx4070.gaming.x.trio.12g",
		"socket_id": &"pcie_1", "parent_part_id": &"board",
		"blocked_by_mounted": [&"gpu_cover_0", &"gpu_cover_1"],
		"required_mechanisms_open": [&"pcie_clip"],
		"required_mechanisms_for_remove": [&"pcie_clip"],
		"auto_close_mechanisms_on_install": [&"pcie_clip"],
		"fastener_ids": [&"gpu_screw_0"],
		"min_fasteners_for_flip": 1,
		"flip_lock_mechanisms_closed": [&"pcie_clip"],
	})
	m.register_part({
		"id": &"psu", "label": "电源", "definition_id": "msi.mpg.a850g.pcie5",
		"socket_id": &"case_psu_bay",
		"fastener_ids": [&"psu_screw_0", &"psu_screw_1", &"psu_screw_2", &"psu_screw_3"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"fan", "label": "后置机箱风扇", "definition_id": "arctic.p12.pwm.pst",
		"socket_id": &"case_rear_fan",
		"fastener_ids": [&"fan_screw_0", &"fan_screw_1", &"fan_screw_2", &"fan_screw_3"],
		"min_fasteners_for_flip": 1,
	})
	m.register_part({
		"id": &"glass_panel", "label": "玻璃侧板",
		"socket_id": &"case_glass_side",
	})
	m.register_part({
		"id": &"cable_panel", "label": "理线钢侧板",
		"socket_id": &"case_cable_side",
	})


static func _register_fasteners(m: PCMachine) -> void:
	m.register_fastener({
		"id": &"standoff_thread", "label": "备用铜柱螺纹", "kind": FastenerPrimitive.Kind.STANDOFF,
		"part_id": &"standoff", "travel": 0.002, "initial_location": FastenerPrimitive.Location.SEATED,
	})
	for i in 9:
		var occ := [&"fan"] if i == 0 else []
		m.register_fastener({
			"id": StringName("board_screw_%d" % i), "label": "主板螺丝 #%02d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": &"board",
			"travel": BOARD_TRAVEL, "occluded_by_parts": occ,
		})
	for i in 2:
		m.register_fastener({
			"id": StringName("m2_cover_screw_%d" % i), "label": "M.2 散热盖螺钉 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.CAPTIVE_SCREW, "part_id": &"m2_cover",
			"travel": M2_TRAVEL, "initial_depth": M2_TRAVEL, "initial_location": FastenerPrimitive.Location.SEATED,
		})
	for i in 4:
		var rail := StringName("stock_rail_%d" % (i / 2))
		m.register_fastener({
			"id": StringName("stock_screw_%d" % i), "label": "原厂扣具螺钉 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": rail,
			"travel": KIT_TRAVEL, "initial_depth": KIT_TRAVEL, "initial_location": FastenerPrimitive.Location.SEATED,
		})
	for i in 4:
		var bridge := &"bridge_north" if i < 2 else &"bridge_south"
		m.register_fastener({
			"id": StringName("kit_screw_%d" % i), "label": "扣具长螺钉 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": bridge,
			"travel": KIT_TRAVEL,
		})
	# NH-D15S captive spring screws: alternating tightening + occluded when NF-A15 fan is mounted!
	m.register_fastener({
		"id": &"cooler_spring_0", "label": "散热塔弹簧螺丝 1", "kind": FastenerPrimitive.Kind.CAPTIVE_SCREW,
		"part_id": &"cooler_tower", "travel": MOUNT_TRAVEL,
		"alternate_pair_id": &"cooler_spring_1", "alternate_lead": MOUNT_TRAVEL * 0.5,
		"occluded_by_parts": [&"cooler_fan"],
	})
	m.register_fastener({
		"id": &"cooler_spring_1", "label": "散热塔弹簧螺丝 2", "kind": FastenerPrimitive.Kind.CAPTIVE_SCREW,
		"part_id": &"cooler_tower", "travel": MOUNT_TRAVEL,
		"alternate_pair_id": &"cooler_spring_0", "alternate_lead": MOUNT_TRAVEL * 0.5,
		"occluded_by_parts": [&"cooler_fan"],
	})
	for i in 2:
		m.register_fastener({
			"id": StringName("gpu_cover_screw_%d" % i), "label": "PCIe 挡片螺丝 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": StringName("gpu_cover_%d" % i),
			"travel": MOUNT_TRAVEL, "initial_depth": MOUNT_TRAVEL, "initial_location": FastenerPrimitive.Location.SEATED,
		})
	m.register_fastener({
		"id": &"gpu_screw_0", "label": "显卡挡板螺丝", "kind": FastenerPrimitive.Kind.SCREW,
		"part_id": &"gpu", "travel": MOUNT_TRAVEL,
	})
	for i in 4:
		m.register_fastener({
			"id": StringName("psu_screw_%d" % i), "label": "电源固定螺丝 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": &"psu", "travel": MOUNT_TRAVEL,
		})
		m.register_fastener({
			"id": StringName("fan_screw_%d" % i), "label": "后风扇固定螺丝 %d" % (i + 1),
			"kind": FastenerPrimitive.Kind.SCREW, "part_id": &"fan", "travel": MOUNT_TRAVEL,
		})


static func _register_cables(m: PCMachine) -> void:
	# 4 Double-ended modular PSU cables
	m.register_cable({
		"id": &"board", "label": "主板 24 针供电线", "tag": "24P ATX",
		"category": CableHarnessPrimitive.Category.PSU_MODULAR, "double_ended": true,
		"source_part_id": &"psu", "source_socket_ids": [&"psu_atx24"],
		"device_part_id": &"board", "compatible_sockets": [&"atx_24pin"], "expected_sockets": [&"atx_24pin"],
		"default_grommet": &"Grommet_ATX24", "allowed_grommets": [&"Grommet_ATX24", &"Grommet_Upper", &"Grommet_Lower"],
	})
	m.register_cable({
		"id": &"cpu_1", "label": "CPU EPS 1 (8 针)", "tag": "CPU1",
		"category": CableHarnessPrimitive.Category.PSU_MODULAR, "double_ended": true,
		"source_part_id": &"psu", "source_socket_ids": [&"psu_eps_a", &"psu_eps_b"],
		"device_part_id": &"board", "compatible_sockets": [&"cpu_eps1", &"cpu_eps2"], "expected_sockets": [&"cpu_eps1", &"cpu_eps2"],
		"default_grommet": &"Grommet_EPS",
	})
	m.register_cable({
		"id": &"cpu_2", "label": "CPU EPS 2 (8 针)", "tag": "CPU2",
		"category": CableHarnessPrimitive.Category.PSU_MODULAR, "double_ended": true,
		"source_part_id": &"psu", "source_socket_ids": [&"psu_eps_a", &"psu_eps_b"],
		"device_part_id": &"board", "compatible_sockets": [&"cpu_eps1", &"cpu_eps2"], "expected_sockets": [&"cpu_eps1", &"cpu_eps2"],
		"default_grommet": &"Grommet_EPS",
	})
	m.register_cable({
		"id": &"gpu", "label": "显卡 16 针供电线 (12VHPWR)", "tag": "GPU 16P",
		"category": CableHarnessPrimitive.Category.PSU_MODULAR, "double_ended": true,
		"source_part_id": &"psu", "source_socket_ids": [&"psu_gpu16"],
		"device_part_id": &"gpu", "compatible_sockets": [&"gpu_16pin"], "expected_sockets": [&"gpu_16pin"],
		"default_grommet": &"Grommet_PSU_GPU", "allowed_grommets": [&"Grommet_PSU_GPU", &"Grommet_Lower"],
	})
	# 4 Internal fan PWM cables (including 2 pre-installed case front fans)
	m.register_cable({
		"id": &"cpu_fan", "label": "CPU 风扇线", "tag": "CPU_FAN",
		"category": CableHarnessPrimitive.Category.INTERNAL_FAN,
		"source_part_id": &"cooler_fan", "device_part_id": &"board",
		"compatible_sockets": [&"cpu_fan1", &"sys_fan1", &"sys_fan2", &"sys_fan3"],
		"expected_sockets": [&"cpu_fan1"],
	})
	m.register_cable({
		"id": &"rear_fan", "label": "后置风扇线", "tag": "REAR FAN",
		"category": CableHarnessPrimitive.Category.INTERNAL_FAN,
		"source_part_id": &"fan", "device_part_id": &"board",
		"compatible_sockets": [&"sys_fan1", &"sys_fan2", &"sys_fan3", &"cpu_fan1"],
		"expected_sockets": [&"sys_fan1", &"sys_fan2", &"sys_fan3"],
	})
	m.register_cable({
		"id": &"fan_front_top", "label": "前上进风扇线", "tag": "FRONT-T",
		"category": CableHarnessPrimitive.Category.INTERNAL_FAN,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"sys_fan2", &"sys_fan3", &"sys_fan1", &"cpu_fan1"],
		"expected_sockets": [&"sys_fan2", &"sys_fan3"],
		"default_grommet": &"Grommet_FrontFans",
	})
	m.register_cable({
		"id": &"fan_front_bottom", "label": "前下进风扇线", "tag": "FRONT-B",
		"category": CableHarnessPrimitive.Category.INTERNAL_FAN,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"sys_fan2", &"sys_fan3", &"sys_fan1", &"cpu_fan1"],
		"expected_sockets": [&"sys_fan2", &"sys_fan3"],
		"default_grommet": &"Grommet_FrontFans",
	})
	# 4 Front-panel physical harnesses (allow realistic mis-plugging on JFP1!)
	m.register_cable({
		"id": &"power_sw", "label": "前面板 POWER SW", "tag": "PWR SW",
		"category": CableHarnessPrimitive.Category.FRONT_IO,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"jfp1_power", &"jfp1_reset", &"jfp1_led"],
		"expected_sockets": [&"jfp1_power"],
		"default_grommet": &"Grommet_FrontIO",
	})
	m.register_cable({
		"id": &"hd_audio", "label": "前置音频 HD AUDIO", "tag": "HD AUDIO",
		"category": CableHarnessPrimitive.Category.FRONT_IO,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"jaud1"], "expected_sockets": [&"jaud1"],
		"default_grommet": &"Grommet_FrontIO",
	})
	m.register_cable({
		"id": &"usb_a_lead", "label": "前置 USB-A (19 针)", "tag": "USB3 19P",
		"category": CableHarnessPrimitive.Category.FRONT_IO,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"front_usb_a_header"], "expected_sockets": [&"front_usb_a_header"],
		"default_grommet": &"Grommet_Lower",
	})
	m.register_cable({
		"id": &"usb_c_lead", "label": "前置 USB-C (Type-E)", "tag": "TYPE-E",
		"category": CableHarnessPrimitive.Category.FRONT_IO,
		"source_part_id": &"case", "device_part_id": &"board",
		"compatible_sockets": [&"front_usb_c_header"], "expected_sockets": [&"front_usb_c_header"],
		"default_grommet": &"Grommet_ATX24",
	})
	# 3 External cables (rear of upright chassis)
	m.register_cable({
		"id": &"ac_cord", "label": "交流电源线 (AC)", "tag": "AC C13",
		"category": CableHarnessPrimitive.Category.EXTERNAL,
		"source_part_id": &"external", "device_part_id": &"psu",
		"compatible_sockets": [&"psu_ac"], "expected_sockets": [&"psu_ac"],
	})
	m.register_cable({
		"id": &"dp_cable", "label": "DisplayPort 显示线", "tag": "DP",
		"category": CableHarnessPrimitive.Category.EXTERNAL,
		"source_part_id": &"external", "device_part_id": &"gpu",
		"compatible_sockets": [&"gpu_dp", &"board_dp"], "expected_sockets": [&"gpu_dp"],
	})
	m.register_cable({
		"id": &"usb_keyboard", "label": "USB 键盘线", "tag": "USB KB",
		"category": CableHarnessPrimitive.Category.EXTERNAL,
		"source_part_id": &"external", "device_part_id": &"board",
		"compatible_sockets": [&"rear_usb"], "expected_sockets": [&"rear_usb"],
	})
