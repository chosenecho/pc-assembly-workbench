extends RefCounted
## Player-facing steps follow docs/装机操作手册.md. Step numbers are one-based.
## Keys identify bench instances. model_id refers to catalog/hardware-samples.json;
## asset_id refers to assets/assembly_library/catalog.json, including separate accessories.
## For the six bench connections, connection_id is a key in Workbench.CONNECTIONS.

const OBJECTS := {
	# Main parts. The DIMMs share a kit definition; the front fans share a bundled definition.
	&"case": {"label": "Fractal North TG 机箱", "kind": "机箱", "location": "工作台右侧，托盘朝上", "model_id": "fractal.north.tgd.black", "asset_id": "fractal_north_open"},
	&"board": {"label": "MSI MAG B650 TOMAHAWK WIFI", "kind": "主板", "location": "从防静电垫移至机箱 ATX 托盘", "model_id": "msi.mag.b650.tomahawk.wifi", "asset_id": "msi_b650_tomahawk_wifi"},
	&"cpu": {"label": "AMD Ryzen 7 7700X", "kind": "处理器", "location": "从零件垫移至主板 AM5 插座", "model_id": "amd.ryzen7.7700x", "asset_id": "amd_ryzen_7_7700x"},
	&"ram_a": {"label": "Kingston FURY DDR5 16 GB · 内存 A", "kind": "内存条", "location": "从零件垫移至 DIMMA2", "model_id": "kingston.fury.kf560c36bbek2-32", "asset_id": "kingston_fury_beast_ddr5"},
	&"ram_b": {"label": "Kingston FURY DDR5 16 GB · 内存 B", "kind": "内存条", "location": "从零件垫移至 DIMMB2", "model_id": "kingston.fury.kf560c36bbek2-32", "asset_id": "kingston_fury_beast_ddr5"},
	&"ssd": {"label": "Samsung 990 PRO 2 TB", "kind": "NVMe 固态盘", "location": "从零件垫移至 M.2_1，盘尾对准 2280 位", "model_id": "samsung.990pro.2tb.bw", "asset_id": "samsung_990_pro_2tb"},
	&"cooler": {"label": "Noctua NH-D15S", "kind": "塔式散热器", "location": "从零件垫移至 CPU 上方两条安装桥", "model_id": "noctua.nh-d15s", "asset_id": "noctua_nh_d15s"},
	&"gpu": {"label": "MSI RTX 4070 GAMING X TRIO 12G", "kind": "显卡", "location": "从零件垫移至 PCI_E1，挡片朝机箱后窗", "model_id": "msi.rtx4070.gaming.x.trio.12g", "asset_id": "msi_rtx_4070_gaming_x_trio"},
	&"psu": {"label": "MSI MPG A850G PCIE5", "kind": "模组电源", "location": "从零件垫推入机箱底部电源仓", "model_id": "msi.mpg.a850g.pcie5", "asset_id": "msi_mpg_a850g_pcie5"},
	&"fan": {"label": "后置 ARCTIC P12 PWM PST", "kind": "排风扇", "location": "机箱后壁，上方排风口", "model_id": "arctic.p12.pwm.pst", "asset_id": "arctic_p12_pwm_pst"},
	&"fan_front_top": {"label": "前上 Aspect 140 mm PWM", "kind": "原配进风扇", "location": "前面板内侧，上方风扇位", "model_id": "fractal.north.aspect140.bundled"},
	&"fan_front_bottom": {"label": "前下 Aspect 140 mm PWM", "kind": "原配进风扇", "location": "前面板内侧，下方风扇位", "model_id": "fractal.north.aspect140.bundled"},
	&"fan_cpu": {"label": "中央 NF-A15 HS-PWM", "kind": "散热塔风扇", "location": "NH-D15S 两组鳍片之间"},
	&"radiator": {"label": "Liquid Freezer III 360 冷排样件", "kind": "布局样件", "location": "机箱前框试装位", "model_id": "arctic.liquid.freezer.iii.360"},

	# CPU socket, memory slots and the primary M.2 mount.
	&"rear_io": {"label": "主板后置 I/O 挡板", "kind": "定位件", "location": "主板接口侧，对准机箱后窗"},
	&"am5_socket": {"label": "AM5 插座", "kind": "处理器插座", "location": "主板内存槽旁，有定位三角"},
	&"am5_lever": {"label": "AM5 金属压杆", "kind": "锁止件", "location": "插座边缘的挂钩处", "asset_id": "am5-actuation-lever"},
	&"am5_frame": {"label": "AM5 金属压框", "kind": "锁止件", "location": "铰接在 CPU 插座上方", "asset_id": "am5-load-frame"},
	&"socket_cap": {"label": "插座塑料保护盖", "kind": "保护件", "location": "实机压框上，取下后放原件格", "asset_id": "am5-socket-protector"},
	&"dimm_a2": {"label": "DIMMA2 内存槽", "kind": "插槽", "location": "从 CPU 起第二条长槽"},
	&"dimm_b2": {"label": "DIMMB2 内存槽", "kind": "插槽", "location": "从 CPU 起第四条长槽"},
	&"a2_latch_top": {"label": "A2 上端卡扣", "kind": "内存卡扣", "location": "DIMMA2 靠主板上缘的一端", "asset_id": "ddr5-dimm-latch"},
	&"a2_latch_bottom": {"label": "A2 下端卡扣", "kind": "内存卡扣", "location": "DIMMA2 靠 PCIe 的一端", "asset_id": "ddr5-dimm-latch"},
	&"b2_latch_top": {"label": "B2 上端卡扣", "kind": "内存卡扣", "location": "DIMMB2 靠主板上缘的一端", "asset_id": "ddr5-dimm-latch"},
	&"b2_latch_bottom": {"label": "B2 下端卡扣", "kind": "内存卡扣", "location": "DIMMB2 靠 PCIe 的一端", "asset_id": "ddr5-dimm-latch"},
	&"m2_socket": {"label": "M.2_1 插座", "kind": "插槽", "location": "CPU 与第一条全长 PCIe 插槽之间"},
	&"m2_cover": {"label": "M.2_1 散热盖", "kind": "散热件", "location": "主板第一条 M.2 槽上方", "asset_id": "m2-shield-slot-1"},
	&"m2_screw_1": {"label": "盖板螺钉 1", "kind": "防脱螺钉", "location": "M.2_1 盖板一端，随盖移动", "asset_id": "m2-shield-captive-screw"},
	&"m2_screw_2": {"label": "盖板螺钉 2", "kind": "防脱螺钉", "location": "M.2_1 盖板另一端，随盖移动", "asset_id": "m2-shield-captive-screw"},
	&"m2_cradle": {"label": "M.2 盖板托位", "kind": "工位", "location": "工作垫后排，扣具盘旁"},
	&"m2_pad": {"label": "M.2 导热垫", "kind": "导热件", "location": "散热盖内面，复装后贴近 SSD", "asset_id": "m2-2280-thermal-pad"},
	&"m2_liner": {"label": "导热垫保护膜", "kind": "保护件", "location": "导热垫表面，膜舌在短边", "asset_id": "m2-thermal-pad-liner"},
	&"m2_latch": {"label": "2280 盘尾旋扣", "kind": "锁止件", "location": "M.2_1 尾部的支撑点", "asset_id": "m2-ez-rotary-latch"},

	# Tray, retention kit and expansion mounts.
	&"board_tray": {"label": "ATX 主板托盘", "kind": "安装位", "location": "机箱内，平放时朝上"},
	&"standoff": {"label": "North 备用铜柱", "kind": "紧固件", "location": "从附件区移至 ATX 托盘指定空孔", "model_id": "fractal.north.mainboard_standoff"},
	&"standoff_hole": {"label": "待补铜柱孔", "kind": "安装孔", "location": "ATX 托盘上，对应主板缺支撑的一孔"},
	&"board_screws": {"label": "North 主板螺丝组（8 颗）", "kind": "紧固件组", "location": "从主板螺丝格逐颗移至八个铜柱孔", "model_id": "fractal.north.mainboard_screw", "asset_id": "north_6_32_pan_5"},
	&"am5_backplate": {"label": "AM5 原配背板", "kind": "承托件", "location": "CPU 插座正下方，主板背面", "asset_id": "am5-backplate"},
	&"stock_rail_top": {"label": "原厂上扣条", "kind": "原厂扣具", "location": "CPU 插座上方一排", "asset_id": "am5-stock-rail-upper"},
	&"stock_rail_bottom": {"label": "原厂下扣条", "kind": "原厂扣具", "location": "CPU 插座下方一排", "asset_id": "am5-stock-rail-lower"},
	&"stock_screws": {"label": "原厂扣条螺钉（4 颗）", "kind": "紧固件组", "location": "上下扣条的四角，拆下后归原件格", "asset_id": "am5-stock-rail-screw"},
	&"spacers": {"label": "SecuFirm2 隔柱（4 个）", "kind": "扣具附件", "location": "从扣具盘分别套到 CPU 周围四个安装孔", "asset_id": "secufirm2-spacer"},
	&"bridge_top": {"label": "NORTH 安装桥", "kind": "散热器扣具", "location": "CPU 上方一排的两个隔柱上", "asset_id": "secufirm2-bridge-upper"},
	&"bridge_bottom": {"label": "SOUTH 安装桥", "kind": "散热器扣具", "location": "CPU 下方一排的两个隔柱上", "asset_id": "secufirm2-bridge-lower"},
	&"bridge_screws": {"label": "安装桥长螺钉（4 颗）", "kind": "紧固件组", "location": "两条安装桥的四个端孔", "asset_id": "secufirm2-long-screw"},
	&"spring_left": {"label": "塔体左弹簧螺钉", "kind": "紧固件", "location": "散热塔底部左侧，演示螺头在塔旁"},
	&"spring_right": {"label": "塔体右弹簧螺钉", "kind": "紧固件", "location": "散热塔底部右侧，演示螺头在塔旁"},
	&"fan_clip_left": {"label": "中央风扇左钢丝扣", "kind": "风扇卡扣", "location": "塔扇左侧，钩住鳍片与扇框", "asset_id": "tower-fan-wire-left"},
	&"fan_clip_right": {"label": "中央风扇右钢丝扣", "kind": "风扇卡扣", "location": "塔扇右侧，钩住鳍片与扇框", "asset_id": "tower-fan-wire-right"},
	&"paste": {"label": "Noctua NT-H1 硅脂针管", "kind": "耗材", "location": "工作垫工具区，针尖对准 CPU 顶盖", "asset_id": "thermal-paste-syringe"},
	&"psu_filter": {"label": "电源底部滤网", "kind": "防尘网", "location": "机箱底部电源风扇开口处", "asset_id": "north-psu-bottom-filter"},
	&"psu_screws": {"label": "电源后托架固定螺钉", "kind": "紧固件组", "location": "电源后托架周边的固定点"},
	&"rear_fan_screws": {"label": "后风扇螺丝（4 颗）", "kind": "紧固件组", "location": "P12 扇框四角，对准后壁四孔"},
	&"pcie_slot": {"label": "PCI_E1 显卡槽", "kind": "插槽", "location": "最靠近 CPU 的全长 PCIe 插槽"},
	&"gpu_bracket": {"label": "显卡输出挡片", "kind": "定位件", "location": "显卡视频接口一端，对准机箱后槽口"},
	&"gpu_screw": {"label": "显卡挡片固定螺丝", "kind": "紧固件", "location": "机箱后沿与显卡挡片相接处"},
	&"gpu_support": {"label": "显卡远端支架", "kind": "辅助支撑", "location": "按需布置在显卡外端下方，避开叶片", "asset_id": "gpu-adjustable-support"},
	&"pcie_latch": {"label": "PCI_E1 末端卡扣", "kind": "锁止件", "location": "第一条全长 PCIe 槽远离后窗的一端", "asset_id": "pcie-x16-release-latch"},
	&"psu_bracket": {"label": "North 电源后托架", "kind": "托架", "location": "电源交流入口周围，与机箱后沿贴合"},

	# Cables, plugs and sockets. The two EPS leads have separate identities at both ends.
	&"cable_atx": {"label": "A850G 原配 ATX 主板线", "kind": "供电线", "location": "从电源模组面经右侧线孔至主板 24 针座", "model_id": "msi.mpg.a850g.cable.atx", "asset_id": "cable-atx-24-modular", "connection_id": &"board"},
	&"cable_eps1": {"label": "原配 CPU/EPS 线 1", "kind": "供电线", "location": "从电源模组面经上方线孔至 CPU_PWR1", "model_id": "msi.mpg.a850g.cable.eps", "asset_id": "cable-eps-4-plus-4", "connection_id": &"cpu_1"},
	&"cable_eps2": {"label": "原配 CPU/EPS 线 2", "kind": "供电线", "location": "从电源模组面经上方线孔至 CPU_PWR2", "model_id": "msi.mpg.a850g.cable.eps", "asset_id": "cable-eps-4-plus-4", "connection_id": &"cpu_2"},
	&"cable_gpu": {"label": "A850G 原配显卡 16 针线", "kind": "供电线", "location": "从电源模组面至 RTX 4070 顶边", "model_id": "msi.mpg.a850g.cable.16pin", "asset_id": "cable-gpu-12-plus-4", "connection_id": &"gpu"},
	&"cpu_fan_lead": {"label": "中央风扇 PWM 插头", "kind": "风扇线端", "location": "从两塔之间的扇框引出，通往 CPU_FAN1", "connection_id": &"cpu_fan"},
	&"rear_fan_lead": {"label": "P12 主 PWM 插头", "kind": "风扇线端", "location": "从后部扇框引出，沿机箱后缘走线", "connection_id": &"rear_fan"},
	&"rear_pst": {"label": "P12 的 PST 串接分支", "kind": "风扇线端", "location": "后风扇线身上的备用分支"},
	&"psu_atx18": {"label": "演示电源主板线 18 针座", "kind": "电源端插座", "location": "电源模组面，主板线配对座之一"},
	&"psu_atx10": {"label": "演示电源主板线 10 针座", "kind": "电源端插座", "location": "电源模组面，主板线配对座之二"},
	&"psu_eps_a": {"label": "电源端 EPS 插座 A", "kind": "电源端插座", "location": "电源模组面，两条原配 EPS 线可任选空座"},
	&"psu_eps_b": {"label": "电源端 EPS 插座 B", "kind": "电源端插座", "location": "电源模组面，与 EPS 插座 A 分开占用"},
	&"foreign_modular": {"label": "其他型号电源的模组线", "kind": "辨认样件", "location": "配线工位的对照线材，单独收存"},
	&"psu_gpu16": {"label": "电源端显卡 16 针座", "kind": "电源端插座", "location": "电源模组面，原配显卡线的起点", "asset_id": "socket-gpu-12-plus-4"},
	&"atx_pwr": {"label": "主板 ATX 24 针座", "kind": "设备端插座", "location": "主板右边缘，DIMM 槽外侧", "asset_id": "socket-atx-24", "connection_id": &"board"},
	&"cpu_pwr1": {"label": "CPU_PWR1 八针座", "kind": "设备端插座", "location": "主板上缘，辨认 CPU_PWR1 丝印", "asset_id": "socket-eps-8", "connection_id": &"cpu_1"},
	&"cpu_pwr2": {"label": "CPU_PWR2 八针座", "kind": "设备端插座", "location": "主板上缘，辨认 CPU_PWR2 丝印", "asset_id": "socket-eps-8", "connection_id": &"cpu_2"},
	&"gpu_16pin": {"label": "显卡顶边 16 针座", "kind": "设备端插座", "location": "RTX 4070 顶边，朝向玻璃侧板", "asset_id": "socket-gpu-12-plus-4", "connection_id": &"gpu"},
	&"cpu_fan1": {"label": "CPU_FAN1 四针排针", "kind": "设备端插座", "location": "主板 CPU 插座区域上方", "asset_id": "socket-pwm-4", "connection_id": &"cpu_fan"},
	&"sys_fan_rear": {"label": "SYS_FAN 后风扇排针", "kind": "设备端插座", "location": "主板后侧的系统风扇接线位", "asset_id": "socket-pwm-4", "connection_id": &"rear_fan"},
	&"power_sw": {"label": "POWER SW 两针插头", "kind": "前面板线端", "location": "机箱开机按钮线的主板端", "asset_id": "cable-front-power-led"},
	&"hd_audio": {"label": "HD AUDIO 插头", "kind": "前面板线端", "location": "前置音频线末端，靠托盘下方出线", "asset_id": "cable-front-hd-audio"},
	&"usb_a_lead": {"label": "前置 USB-A 内接插头", "kind": "前面板线端", "location": "前置 USB-A 线末端，宽插壳带定位键", "asset_id": "cable-front-usb3-dual-a"},
	&"usb_c_lead": {"label": "前置 USB-C 内接插头", "kind": "前面板线端", "location": "前置 Type-C 线末端，独立内接头", "asset_id": "cable-front-type-e-usbc"},
	&"jfp1_power": {"label": "JFP1 开机开关针位", "kind": "前面板排针", "location": "主板底边 JFP1 上的 Power Switch 两针", "asset_id": "socket-front-panel"},
	&"jfp1_reset": {"label": "JFP1 复位开关针位", "kind": "前面板排针", "location": "同组 JFP1 中标为 Reset Switch 的两针"},
	&"jfp1_led": {"label": "JFP1 电源指示灯针位", "kind": "前面板排针", "location": "同组 JFP1 中标有正负极的 Power LED 针位"},
	&"jaud1": {"label": "JAUD1 音频排针", "kind": "前面板排针", "location": "主板左下方，座上有缺针", "asset_id": "socket-hd-audio"},
	&"front_usb_a_header": {"label": "主板前置 USB-A 排针座", "kind": "前面板插座", "location": "主板上带导向缺口的 USB 3.x 宽排针座", "asset_id": "socket-usb3-19"},
	&"front_usb_c_header": {"label": "主板前置 Type-C 内接座", "kind": "前面板插座", "location": "主板前置 USB 区域的独立 Type-C 内接座", "asset_id": "socket-type-e"},
	&"sys_fan2": {"label": "SYS_FAN2 系统风扇排针", "kind": "风扇排针", "location": "主板上标有 SYS_FAN2 的空闲排针位", "asset_id": "socket-pwm-4"},
	&"sys_fan3": {"label": "SYS_FAN3 系统风扇排针", "kind": "风扇排针", "location": "主板上标有 SYS_FAN3 的空闲排针位", "asset_id": "socket-pwm-4"},

	# Case preparation, external connections and delivery objects.
	&"build_sheet": {"label": "本机配置工单", "kind": "工单", "location": "工作台资料区，列有本次整机配置"},
	&"tool_roll": {"label": "装机工具卷", "kind": "工具", "location": "工作台工具区，内有螺丝刀、批头和扎带"},
	&"driver": {"label": "十字螺丝刀", "kind": "工具", "location": "防静电垫后排的工具位", "asset_id": "ph2-long-driver"},
	&"screw_tray": {"label": "分格螺丝盘", "kind": "收纳件", "location": "工作台附件区，按主板、M.2 和扣具分格", "asset_id": "magnetic-parts-tray"},
	&"esd_mat": {"label": "防静电工作垫", "kind": "工位", "location": "主板和零件下方的平整工作面", "asset_id": "esd-bench-mat"},
	&"ties": {"label": "理线扎带", "kind": "耗材", "location": "从工具卷取出，用于托盘背面的束线点", "asset_id": "nylon-cable-tie"},
	&"psu_switch": {"label": "电源 O/I 开关", "kind": "开关", "location": "电源后面板，交流入口旁"},
	&"ac_cord": {"label": "交流电源线", "kind": "外部线缆", "location": "电源外侧与市电插座之间", "asset_id": "cable-iec-c13-cn-type-i"},
	&"psu_ac": {"label": "电源交流入口", "kind": "外部插座", "location": "电源后面板，I/O 开关旁", "asset_id": "socket-iec-c14"},
	&"peripherals": {"label": "外设线束", "kind": "外部线缆", "location": "机箱外侧，清点后暂放桌边"},
	&"glass_panel": {"label": "North 玻璃侧板", "kind": "侧板", "location": "机箱展示侧，拆下后平稳放在软垫上", "asset_id": "north-glass-side-panel"},
	&"cable_panel": {"label": "North 理线侧板", "kind": "侧板", "location": "机箱主板托盘背侧", "asset_id": "north-steel-side-panel"},
	&"case_accessories": {"label": "机箱附件盒与运输填料", "kind": "随箱附件", "location": "从机箱内部取出，附件盒放到工作台"},
	&"front_io_bundle": {"label": "机箱前面板线束", "kind": "线束", "location": "从前面板沿托盘背侧引出"},
	&"cooler_guard": {"label": "散热塔底座运输护盖", "kind": "保护件", "location": "散热塔接触 CPU 的底面"},
	&"cleaning_cloth": {"label": "清洁布", "kind": "工具", "location": "工作台清洁用品格", "asset_id": "microfiber-cleaning-cloth"},
	&"slot_covers": {"label": "扩展槽挡片及螺丝", "kind": "机箱附件", "location": "机箱后壁，与 PCI_E1 对应的槽口", "asset_id": "north-pcie-slot-cover"},
	&"gpu_protection": {"label": "显卡保护套与防尘塞", "kind": "保护件", "location": "显卡金手指和输出接口上"},
	&"inspection_light": {"label": "检查灯", "kind": "工具", "location": "工作台工具区，用于照亮板边、线头和箱底"},
	&"power_button": {"label": "机箱电源键", "kind": "开关", "location": "North 前面板顶端"},
	&"monitor": {"label": "自检显示器", "kind": "外设", "location": "机箱旁的测试工位", "asset_id": "post-monitor-24"},
	&"video_cable": {"label": "DisplayPort 显示线", "kind": "视频线", "location": "显示器输入口与独显输出口之间"},
	&"gpu_dp": {"label": "独立显卡 DP 输出", "kind": "视频接口", "location": "机箱后部，RTX 4070 的金属挡片上"},
	&"board_dp": {"label": "主板 DP 输出", "kind": "视频接口", "location": "机箱后部，主板 I/O 窗内"},
	&"keyboard": {"label": "测试键盘", "kind": "外设", "location": "测试工位，接后置 USB 口", "asset_id": "bench-keyboard-65"},
	&"rear_usb": {"label": "后置 USB 接口", "kind": "外部接口", "location": "主板后置 I/O 窗内"},
	&"front_usb_a": {"label": "机箱前置 USB-A", "kind": "外部接口", "location": "前面板 I/O 区的矩形 USB 口"},
	&"front_usb_c": {"label": "机箱前置 USB-C", "kind": "外部接口", "location": "前面板 I/O 区的 Type-C 口"},
	&"test_headset": {"label": "测试耳机", "kind": "外设", "location": "测试工位，用于核对前后音频输出"},
	&"front_audio": {"label": "前置音频口", "kind": "外部接口", "location": "前面板 I/O 区的音频插孔"},
	&"rear_audio": {"label": "后置音频口", "kind": "外部接口", "location": "主板后置 I/O 的音频插孔"},
	&"network_cable": {"label": "测试网线", "kind": "外部线缆", "location": "测试工位与机箱后置网口之间"},
	&"lan_port": {"label": "主板有线网口", "kind": "外部接口", "location": "主板后置 I/O 窗内的 RJ45 接口"},
	&"install_usb": {"label": "系统安装 U 盘", "kind": "启动介质", "location": "测试工位，启动时接可用 USB 口", "asset_id": "usb-install-media"},
	&"driver_media": {"label": "驱动与诊断工具盘", "kind": "测试介质", "location": "测试工位，系统安装后使用"},
	&"delivery_kit": {"label": "随机器交付的附件袋", "kind": "收纳件", "location": "交付工位，存放原配模组线和剩余紧固件"},
}

const STEPS := [
	# 1–6. Inventory, isolation and the case.
	{
		"title": "核对本机配置", "kind": "action",
		"detail": "拿配置工单逐件对标签。主板是 B650 TOMAHAWK WIFI，处理器是 7700X。内存要数出两条 16 GB，990 PRO 选 2 TB 无散热片版。再核对 NH-D15S、RTX 4070、A850G 和后置 P12。North 自带的上下两只进风扇都留在前框。",
		"objects": [&"build_sheet", &"case", &"board", &"cpu", &"ram_a", &"ram_b", &"ssd", &"cooler", &"gpu", &"psu", &"fan", &"fan_front_top", &"fan_front_bottom"],
	}, {
		"title": "给长显卡留出前方空间", "kind": "action",
		"detail": "从侧面看 PCI_E1 到前框的通道。此配置用塔式风冷，保留前框两只风扇。若前方占着冷排样件，先撤回样件，再看显卡远端能否放下。显卡顶边插头朝玻璃，合板前还要单独检查这处空间。",
		"objects": [&"gpu", &"radiator", &"case", &"cooler", &"fan_front_top", &"fan_front_bottom", &"glass_panel"],
	}, {
		"title": "铺好工作垫，分好工具", "kind": "action",
		"detail": "在平稳、明亮的台面铺好防静电垫，给平躺的机箱留出位置。展开工具卷，检查十字批头是否贴合螺头，给 M.2 小螺钉选合适的批头。把机箱螺丝、M.2 件和塔式扣具分格，扎带放在手边。",
		"objects": [&"esd_mat", &"tool_roll", &"screw_tray", &"driver", &"ties"],
	}, {
		"title": "断开交流电源和外设", "kind": "action",
		"detail": "到电源后面把开关拨到 O。握住交流插头外壳拔下电源线，再断开外设，把线放到桌边。接下来用正确接地的防静电垫操作，主板只拿板边并平放在垫上。",
		"objects": [&"psu_switch", &"ac_cord", &"psu_ac", &"peripherals", &"esd_mat"],
	}, {
		"title": "卸下侧板，收好附件", "kind": "action",
		"detail": "一手扶稳玻璃，一手松开固定件，沿滑槽取下侧板，放在远离硬边的软垫上。取下另一面的理线侧板，拿出附件盒与运输填料。找到托架、主板螺丝和备用铜柱，再把机箱平放，托盘朝上。",
		"objects": [&"glass_panel", &"cable_panel", &"case_accessories", &"case", &"psu_bracket", &"board_screws", &"standoff", &"board_tray"],
	}, {
		"title": "预留前面板线和两条 CPU 线的通道", "kind": "action",
		"detail": "从托盘背面看右侧线孔、上方线孔和电源仓出口。把前面板线束暂放背面。将两条标有 CPU/EPS 的线分开，各从背侧引至主板上方，给插头留够长度，装上散热塔后也能握住插壳。",
		"objects": [&"board_tray", &"front_io_bundle", &"cable_eps1", &"cable_eps2", &"psu"],
	},
	# 7–18. CPU, memory and NVMe on the bench.
	{
		"title": "在主板上找准方向", "kind": "guide",
		"detail": "定位到主板，先找到 USB 和网口集中的后置 I/O 边。沿 CPU 插座向外数四条长内存槽，读出 DIMMA2 和 DIMMB2。再找第一条全长 PCIe 槽，它与 CPU 之间的散热盖下面就是 M.2_1。",
		"objects": [&"board", &"rear_io", &"am5_socket", &"dimm_a2", &"dimm_b2", &"pcie_slot", &"m2_socket"],
	}, {
		"title": "拨开 AM5 压杆", "kind": "live",
		"detail": "扶住主板边缘，将插座压杆的末端轻轻下压、向外拨出挂钩，再抬起。实机随后翻开金属压框。确认 CPU 落座区已经打开，手和工具都避开插座触点。",
		"objects": [&"board", &"am5_lever", &"am5_frame", &"am5_socket"],
	}, {
		"title": "捏住 7700X，找出定位三角", "kind": "live",
		"detail": "捏住处理器两条侧边，从垫上拿起，让有型号字样的金属顶盖朝上。将一角的小三角转向插座的同一标记，看看两侧定位缺口是否吻合，再移到插座正上方。",
		"objects": [&"cpu", &"am5_socket"],
	}, {
		"title": "将 CPU 水平放入插座", "kind": "live",
		"detail": "保持顶盖朝上，沿竖直方向轻放。四边都落在定位区后松手，从侧面看有没有翘角。如果一边高，捏住两侧垂直提起，重新对三角和缺口，等 CPU 自然落平再扣杆。",
		"objects": [&"cpu", &"am5_socket"],
	}, {
		"title": "扣回压杆，锁住 CPU", "kind": "live",
		"detail": "核对 CPU 四角齐平。实机先合下压框、对好扣舌，再把金属杆压低，移回侧边挂钩下。松手确认压杆扣牢。按主板说明收好随合框弹出的保护盖，留作日后运输或返修。",
		"objects": [&"cpu", &"am5_frame", &"am5_lever", &"socket_cap"],
	}, {
		"title": "打开 DIMMA2 两端卡扣", "kind": "live",
		"detail": "从 CPU 向外找到第二槽，读丝印 DIMMA2。演示中先后向外拨开上端和下端的卡扣，让两端导槽都露出来。实物只拨可活动的扣。拿起内存 A，让金手指朝向插槽。",
		"objects": [&"dimm_a2", &"a2_latch_top", &"a2_latch_bottom", &"ram_a"],
	}, {
		"title": "将第一条 16 GB 内存压入 A2", "kind": "live",
		"detail": "让内存 A 的偏心缺口对准 DIMMA2 槽内凸键，两端同时进入导槽。沿上边两端均匀下压，直到活动卡扣咬进侧面缺口。侧看两头高度应一致，一头翘起就退出来重新对正。",
		"objects": [&"ram_a", &"dimm_a2", &"a2_latch_top", &"a2_latch_bottom"],
	}, {
		"title": "将第二条 16 GB 内存装入 B2", "kind": "live",
		"detail": "从 CPU 数到第四槽，读 DIMMB2。拨开两端卡扣，将内存 B 的缺口对键，两端一起压到底，再看卡扣是否回到条身缺口。俯视时 A2、B2 各有一条，两条之间隔着一个空槽。",
		"objects": [&"ram_b", &"dimm_b2", &"b2_latch_top", &"b2_latch_bottom", &"ram_a"],
	}, {
		"title": "取下 M.2_1 散热盖", "kind": "live",
		"detail": "找到 PCI_E1 上方的长盖。用十字批头先后压住两端螺钉，逆时针旋松，两端都能抬起后再放下工具。握长边竖直提盖，翻面放入托位，让导热垫朝上。若一头提不动，回查那端的螺钉。",
		"objects": [&"m2_cover", &"m2_screw_1", &"m2_screw_2", &"driver", &"m2_cradle"],
	}, {
		"title": "揭下盖内的导热垫保护膜", "kind": "live",
		"detail": "盖板翻面放稳后，捏起保护膜伸出的膜舌，沿导热垫长边慢慢揭到尽头。导热垫应完整留在盖板上，990 PRO 的产品标签也保留。找到 2280 支撑位，让旋扣避开盘尾落下的位置。",
		"objects": [&"m2_liner", &"m2_pad", &"m2_cover", &"m2_latch", &"ssd"],
	}, {
		"title": "沿 M.2_1 键位斜插 990 PRO", "kind": "live",
		"detail": "捏硬盘两条长边，抬高尾端，金手指缺口对准 M.2_1 的凸键。保持这个角度，沿盘身方向送入。插接到位时，盘尾半圆缺口正好在 2280 支撑上方。若还差一截，退出再查插入深度。",
		"objects": [&"ssd", &"m2_socket", &"m2_latch"],
	}, {
		"title": "锁住盘尾，复装散热盖", "kind": "live",
		"detail": "一手压平 SSD 尾端，另一手转动旋扣盖住半圆缺口，松手确认盘尾仍贴平。从托位拿回盖板，翻成导热垫朝下，两端一起对孔。两颗盖螺钉各自起牙，再轮流顺时针拧到盖板贴平。",
		"objects": [&"ssd", &"m2_latch", &"m2_cover", &"m2_pad", &"m2_screw_1", &"m2_screw_2", &"driver"],
	},
	# 19–23. Transfer the populated board to its case.
	{
		"title": "从主板安装孔核对铜柱", "kind": "guide",
		"detail": "定位到托盘上的空铜柱孔，沿着 ATX 安装孔逐一比对主板。每个铜柱上方应是主板安装孔，板背实心区域下要留空。分清预装定位柱和缺柱的位置，再从附件格取备用铜柱。",
		"objects": [&"board_tray", &"standoff_hole", &"board", &"standoff"],
	}, {
		"title": "将备用铜柱拧入托盘", "kind": "live",
		"detail": "让铜柱底部的外螺纹竖直对准缺柱孔。先轻轻顺时针转动，感觉螺纹吃上后继续转到柱底贴合。若刚转就卡或柱身歪斜，旋出后重新对正。",
		"objects": [&"standoff", &"standoff_hole", &"board_tray"],
	}, {
		"title": "双手把主板移入机箱", "kind": "live",
		"detail": "放回工具，双手托住板边，避开 CPU、内存和 M.2 盖。将一体式 I/O 挡板朝向机箱后窗，保持板面水平，把安装孔落到对应铜柱上。从机箱后面看 USB 和网口是否完整露出。",
		"objects": [&"board", &"rear_io", &"board_tray", &"standoff"],
	}, {
		"title": "将八颗主板螺丝放入孔位", "kind": "live",
		"detail": "透过安装孔确认下方有铜柱，从分格盘取 North 的 #6-32 主板螺丝。先在相距较远的两孔轻轻起牙，看到其他孔也自然对齐，再逐孔放入。若孔偏开，托稳主板重新定位。",
		"objects": [&"board_screws", &"screw_tray", &"board", &"standoff"],
	}, {
		"title": "交错拧紧八个主板固定点", "kind": "live",
		"detail": "将批头垂直压入十字槽，交替移到相隔较远的固定点，顺时针拧至螺头贴合。观察主板保持平直，再看工作台的紧固计数。八颗都已放入孔后，仍要逐颗检查是否拧紧。",
		"objects": [&"driver", &"board_screws", &"board"],
	},
	# 24–31. Fit the AM5 kit and install the tower.
	{
		"title": "辨认 NH-D15S 的 AM5 扣具", "kind": "guide",
		"detail": "定位到扣具盘，数出四个隔柱、两条金属安装桥和四颗长螺钉。再到塔体上找两颗带弹簧的螺钉。预看非对称塔体的方向，让靠近 PCI_E1 的一侧给显卡留出空间。",
		"objects": [&"spacers", &"bridge_top", &"bridge_bottom", &"bridge_screws", &"spring_left", &"spring_right", &"cooler"],
	}, {
		"title": "拆下两条原厂塑料扣条", "kind": "live",
		"detail": "对准 CPU 两侧扣条的四颗螺钉，轮流逆时针旋松，逐颗取出。把上下两条塑料扣条提走，与四颗原厂螺钉一起放进扣具盘原件格。AM5 背板和固定插座的金属压框都留在板上。",
		"objects": [&"driver", &"stock_screws", &"stock_rail_top", &"stock_rail_bottom", &"am5_backplate", &"am5_frame"],
	}, {
		"title": "在四角分别放好隔柱", "kind": "live",
		"detail": "从扣具盘拿一个匹配的隔柱，移到 CPU 旁的空孔正上方，垂直套下。依次填满四角，逐一看隔柱底部是否贴平，确认四个隔柱都在位后再放安装桥。",
		"objects": [&"spacers", &"am5_backplate", &"cpu"],
	}, {
		"title": "对向安装两桥，拧紧四颗长螺钉", "kind": "live",
		"detail": "一条桥跨同一排的两个隔柱。将桥上 CPU 标记朝处理器放平，再放另一排。四颗长螺钉先分别起牙，再交替紧固。查看两桥高度相同、支点牢靠，塔体的两颗弹簧螺钉随后要在这里吃牙。",
		"objects": [&"bridge_top", &"bridge_bottom", &"spacers", &"bridge_screws", &"driver"],
	}, {
		"title": "清洁塔底与 CPU 接触面", "kind": "action",
		"detail": "翻看塔底，取下运输护盖。检查底面和 CPU 顶盖，若有旧硅脂先清理，两面清洁、干燥后再点新硅脂。实机若中央风扇挡住螺丝刀，托住扇框并松开两侧钢丝扣，将风扇暂放垫上。",
		"objects": [&"cooler_guard", &"cleaning_cloth", &"cpu", &"cooler", &"fan_cpu", &"fan_clip_left", &"fan_clip_right"],
	}, {
		"title": "在顶盖中央和四角点硅脂", "kind": "live",
		"detail": "拿起 NT-H1 针管，针尖悬在 CPU 顶盖中央，按压一次活塞。再对准四个向内留边的角点，各点一次。看齐中央和四角共五点，放回针管，保持接触面洁净。",
		"objects": [&"paste", &"cpu"],
	}, {
		"title": "将 NH-D15S 垂直落到双桥上", "kind": "live",
		"detail": "双手握住塔体稳固的两侧，让底座水平。俯视两颗弹簧螺钉，使它们分别对正安装桥的螺柱，缓缓放低塔体。底座应贴住 CPU，两边都能自然对上螺纹。",
		"objects": [&"cooler", &"cpu", &"bridge_top", &"bridge_bottom", &"spring_left", &"spring_right"],
	}, {
		"title": "交替拧紧两颗塔体弹簧螺钉", "kind": "live",
		"detail": "扶平塔体，左右两颗先各自吃牙，再每边短程轮换，拧至扣具止点。一侧够不到就回松另一侧，重新扶平。检查中央风扇已装回，钢丝扣牢，气流朝后；把风扇引线从扇框外侧引向 CPU_FAN1。",
		"objects": [&"driver", &"spring_left", &"spring_right", &"cooler", &"fan_cpu", &"fan_clip_left", &"fan_clip_right", &"cpu_fan_lead"],
	},
	# 32–38. PSU, rear fan and graphics card.
	{
		"title": "核对原配线，接好电源模组端", "kind": "action",
		"detail": "确认交流线已拔下。从 A850G 原配线中选出主板线、两根 CPU/EPS 线和一根显卡 16 针线。照电源模组面标识，将主板线配对的两个插头分别插到底，再接好两根 EPS 和显卡线的电源端。其他型号电源的线单独收好。",
		"objects": [&"psu", &"cable_atx", &"psu_atx18", &"psu_atx10", &"cable_eps1", &"psu_eps_a", &"cable_eps2", &"psu_eps_b", &"cable_gpu", &"psu_gpu16", &"foreign_modular"],
	}, {
		"title": "沿后托架推入电源", "kind": "live",
		"detail": "托好电源和后托架，使交流入口、拨动开关朝机箱后面，电源风扇朝向底部滤网。先把线束从电源仓出口送进箱内，再双手握稳，沿导轨把模组面先推进去。查看后托架是否平贴机箱后沿。",
		"objects": [&"psu", &"psu_bracket", &"psu_filter", &"psu_ac", &"psu_switch"],
	}, {
		"title": "锁紧电源后托架", "kind": "live",
		"detail": "从机箱后面检查托架四周平贴、底部滤网通畅，再对准各个固定点逐颗紧固。若托架还悬着一边，先退出一点，理顺线束、检查仓内阻挡物，等托架自然贴合再锁螺丝。",
		"objects": [&"psu_bracket", &"psu_screws", &"psu_filter", &"psu", &"driver"],
	}, {
		"title": "将 P12 装为后置排风扇", "kind": "live",
		"detail": "握住 P12 扇框，从框侧找到气流箭头，将箭头朝机箱外。引线留在便于走线的一侧，扇框贴平后壁，先固定对角再补另两角。核对四颗螺丝都已紧固，并检查叶片转动时碰不到引线。",
		"objects": [&"fan", &"rear_fan_screws", &"driver", &"rear_fan_lead"],
	}, {
		"title": "打开显卡槽，清出后窗通道", "kind": "action",
		"detail": "找最靠近 CPU 的 PCI_E1，打开插槽末端卡扣。对照显卡挡片，取下后窗对应的槽挡片，收好螺丝。移除金手指保护套和妨碍试装的包装，检查挡片下端的导槽与独显输出口都已露出。",
		"objects": [&"pcie_slot", &"pcie_latch", &"slot_covers", &"screw_tray", &"gpu_protection", &"gpu_bracket", &"gpu"],
	}, {
		"title": "双手托住显卡，平行落入 PCI_E1", "kind": "live",
		"detail": "一手托长卡外端，一手扶住挡片侧。先让挡片下端进入机箱导槽，使金手指与 PCI_E1 全长平行，再均匀压入。观察末端卡扣回锁、挡片螺孔自然对齐。若一端翘起，提起卡检查挡片下端。",
		"objects": [&"gpu", &"pcie_slot", &"pcie_latch", &"gpu_bracket"],
	}, {
		"title": "固定显卡后挡片", "kind": "live",
		"detail": "保持托举，先将显卡金属挡片对准机箱固定点，拧紧螺丝，再缓慢松手，看卡身是否保持平直。若实物另配支架，使支架托住外端并避开风扇。记住挡片上的 DP 输出，首次开机时把显示器接到这里。",
		"objects": [&"gpu", &"gpu_bracket", &"gpu_screw", &"driver", &"gpu_support", &"gpu_dp"],
	},
	# 39–44. Each device plug and socket pair maps to one Workbench.CONNECTIONS entry.
	{
		"title": "接主板右侧 ATX 24 针", "kind": "live",
		"detail": "从托盘右侧穿线孔取出主板线。把 20+4 两段并齐，握插壳，让锁扣正对 24 针座的凸台，托稳板边沿接口轴线送入。检查两段深度相同，锁扣越过凸台。若线头擦着侧面，先抬回入口再对正。",
		"objects": [&"cable_atx", &"atx_pwr", &"board"],
	}, {
		"title": "第一根 EPS 线接 CPU_PWR1", "kind": "live",
		"detail": "沿背面和上方线孔找到第一根标有 CPU/EPS 的线。将设备端 4+4 拼齐，对准主板上缘 CPU_PWR1 的方形和倒角键位，压至锁扣扣牢。看到 PCIe 6+2 标识时，放回并重新取 CPU 线。",
		"objects": [&"cable_eps1", &"cpu_pwr1", &"board"],
	}, {
		"title": "第二根 EPS 线接 CPU_PWR2", "kind": "live",
		"detail": "沿另一根 CPU 线从电源追到主板上方，确认第一根仍插在 CPU_PWR1。并齐第二根的 4+4，将它对正 CPU_PWR2 压到底，查看卡扣。两根线都沿上缘出线，给中央风扇的叶片留出空间。",
		"objects": [&"cable_eps2", &"cpu_pwr2", &"cpu_pwr1", &"fan_cpu"],
	}, {
		"title": "将原配 16 针线接入显卡顶边", "kind": "live",
		"detail": "扶稳显卡，另一手握住 16 针线的插头外壳，正对显卡顶边插座，沿轴线完全送入。检查左右结合面都贴合，卡扣已经越过卡台。插头后留出自然伸展的一段，再把余线引向托盘背面。",
		"objects": [&"cable_gpu", &"gpu_16pin", &"gpu", &"glass_panel"],
	}, {
		"title": "将散热塔风扇接到 CPU_FAN1", "kind": "live",
		"detail": "从 NH-D15S 中央风扇沿线找到四针 PWM 插壳。将插壳导槽套在 CPU_FAN1 旁的塑料导轨上，垂直送到底。沿排针两侧查看四根针都进了插壳，收线到扇框外侧，检查叶片与线之间留有空隙。",
		"objects": [&"cpu_fan_lead", &"cpu_fan1", &"fan_cpu"],
	}, {
		"title": "将后置 P12 接到系统风扇排针", "kind": "live",
		"detail": "从机箱后壁的 P12 沿线找到主 PWM 插头，顺后缘引到预留的 SYS_FAN。沿排针导轨压到底，确认后扇与塔扇各有自己的接口。PST 串接分支空着时，把它收在框边，转动叶片检查间隙。",
		"objects": [&"rear_fan_lead", &"sys_fan_rear", &"rear_pst", &"fan"],
	},
	# 45–50. Front I/O, airflow and final internal inspection.
	{
		"title": "把 POWER SW 接到 JFP1", "kind": "action",
		"detail": "拿起机箱上印有 POWER SW 的两针插头。看 JFP1 的缺针和针脚 1，对照针脚图找 Power Switch 的两针，将插壳直压到位。瞬时开关两个方向都能用。若实机还配指示灯，要按各自的正负极接到灯的针位。",
		"objects": [&"power_sw", &"jfp1_power", &"jfp1_reset", &"jfp1_led", &"front_io_bundle", &"power_button"],
	}, {
		"title": "把 HD AUDIO 接到 JAUD1", "kind": "action",
		"detail": "在前面板线束找到 HD AUDIO，沿托盘下缘引到主板左下角 JAUD1。确认插头堵孔与排针缺口相对，捏住插壳垂直压入。沿一侧看两排是否对齐，余线沿底边走，避开显卡风扇。",
		"objects": [&"hd_audio", &"jaud1", &"front_audio"],
	}, {
		"title": "分别接好前置 USB-A 与 USB-C", "kind": "action",
		"detail": "先拿前置 USB-A 的宽插头，对准 USB 3.x 排针座的外壳凸键，沿导向直进。再取前置 USB-C 单独的内接头，照缺口插入 Type-C 内接座。两处分别查到位，若线身互相顶住，退回线孔放出余量。",
		"objects": [&"usb_a_lead", &"front_usb_a_header", &"usb_c_lead", &"front_usb_c_header", &"front_usb_a", &"front_usb_c"],
	}, {
		"title": "给前框两只原配风扇分别接线", "kind": "action",
		"detail": "沿上扇扇框追到 PWM 线头，将它插入空闲的 SYS_FAN2 或 SYS_FAN3。沿下扇的线再接到另一个空口。两只前扇都向内送风，后扇向外排风。此配置的 990 PRO 从 M.2 槽取电，SATA 电源线和数据线可留在附件里。",
		"objects": [&"fan_front_top", &"fan_front_bottom", &"sys_fan2", &"sys_fan3", &"fan"],
	}, {
		"title": "收拢线束，轻合侧板试间隙", "kind": "action",
		"detail": "沿托盘背面线槽收拢线束，扎带留些活动余量，收好未用分支。检查前后机箱扇、中央塔扇及显卡风扇的叶片范围。轻合两侧板，特别观察玻璃是否推歪显卡 16 针插头。若有阻力，取下侧板重新走线。",
		"objects": [&"ties", &"cable_panel", &"glass_panel", &"cable_gpu", &"gpu_16pin", &"fan_front_top", &"fan_front_bottom", &"fan", &"fan_cpu", &"gpu"],
	}, {
		"title": "保持断电，复查机箱内部", "kind": "action",
		"detail": "拿检查灯从板面扫到箱底。依次查 CPU 压杆、A2/B2 卡扣、盘尾锁和 M.2 盖、塔体两颗螺钉，再查主板、电源、后扇和显卡固定点。逐个核对六个设备端与模组端，收走散落螺丝、工具和薄膜。把机箱立回稳固台面，给进出风口留空间。",
		"objects": [&"inspection_light", &"case", &"am5_lever", &"ram_a", &"ram_b", &"m2_latch", &"m2_cover", &"spring_left", &"spring_right", &"board", &"psu", &"fan", &"gpu"],
	},
	# 51 runs on the physical case switch. Step 52 simulates the external preparation for it.
	{
		"title": "按机箱电源键，读取模拟自检", "kind": "live",
		"detail": "初次上电先做第 52 步，接好外设和交流电，把电源拨到 I。再回到机箱，放下手里的工具，按一次前面板电源键。读自检结果；提示紧固、盖板或接线缺项时，按 H 定位，断电补好再开机。看到自检通过后继续第 53 步。",
		"objects": [&"power_button", &"psu_switch", &"monitor"],
	}, {
		"title": "接上外设与交流电，准备首次开机", "kind": "action",
		"detail": "把显示线从 RTX 4070 挡片上的 DP 口接到显示器，选对应输入源，接好 USB 键盘。交流线插进电源后面的入口，将开关从 O 拨到 I，然后回第 51 步按机箱电源键。首次内存训练时可能重启，等 CPU、DRAM、VGA、BOOT 指示完成自检。",
		"objects": [&"monitor", &"video_cable", &"gpu_dp", &"board_dp", &"keyboard", &"rear_usb", &"ac_cord", &"psu_ac", &"psu_switch", &"power_button"],
	}, {
		"title": "进入 UEFI 核对识别结果", "kind": "action",
		"detail": "自检通过、出现 MSI 启动画面时按 Delete。查看处理器为 Ryzen 7 7700X、总内存 32 GB、存储设备为 990 PRO 2 TB。查看 CPU 风扇转速和温度趋势。若风扇停转或温度持续快速上升，关机断电，回查塔底、硅脂、扣具与 CPU_FAN1。首轮保留默认内存设置。",
		"objects": [&"keyboard", &"monitor", &"cpu", &"ram_a", &"ram_b", &"ssd", &"fan_cpu", &"cpu_fan1"],
	}, {
		"title": "模拟装系统，复验并交付", "kind": "action",
		"detail": "从安装 U 盘启动，核对安装目标为 990 PRO 2 TB。实机旧盘先备份。安装系统及芯片组、网络和显卡驱动，实测前后 USB、音频和网口，观察负载温度与风扇噪声。系统关机后拨 O、拔交流线，复查走线并固定侧板，再接电、拨 I，用机箱键复验冷启动。记录硬件与测试结果，原配模组线和剩余紧固件装袋交付。",
		"objects": [&"install_usb", &"ssd", &"driver_media", &"keyboard", &"rear_usb", &"front_usb_a", &"front_usb_c", &"test_headset", &"front_audio", &"rear_audio", &"network_cable", &"lan_port", &"psu_switch", &"ac_cord", &"psu_ac", &"glass_panel", &"cable_panel", &"power_button", &"build_sheet", &"delivery_kit"],
	},
]

