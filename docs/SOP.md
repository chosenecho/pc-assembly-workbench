# 装机工作台 · 研发与验收标准作业程序（SOP）

> **当前版本**：v2.0 · 2026-12-09  
> 本规范用于约束《装机工作台》Demo 冲刺及后续阶段的日常开发、双端合流、性能与回归门禁、正式打包与文档维护，避免战线分散、逻辑分叉或未提交改动失控。

---

## 1. 研发铁律

1. **单切片推进**：每次只开一个来自 [PDP](PDP.md) 的独立切片（如 `D1`、`D2`、`D3`）。上一个切片未跑通回归、未实机试玩、未提交前，不开下一个切片。
2. **共享层双端无耦合 · 桌面先行 · 里程碑 PCVR 合流**：
   - **共享层红线**：任何新物理规则、状态判定、电气/热力学因果、故障注入与成绩计算必须全部落在 `core/`、`assembly/`、`workbench/`，严禁混入键鼠或 VR 专属特例。
   - **桌面快跑**：日常手感打磨、教学关、视听升级与 M2 故障单允许以桌面端为主快速闭环验收，保证高频迭代速度。
   - **里程碑 VR 合流**：每个大阶段收尾必须安排专门的 PCVR 合流切片（如 `D5`），集中补齐 `input/xr/` 物理交互、触觉震动曲线、读卡器菜单、全量 XR 回归与头显 90fps 实测，严禁无限期拖欠 VR 债。
3. **坚持唯一极硬核物理基线**：严禁为了图省事在桌面或故障单里重新引入“大范围自动磁吸/脚本瞬移绕过碰撞”的捷径；所有上手难度问题统一通过教学引导、视觉/声音清晰度和微操手感打磨解决。
4. **小步勤提交**：每个切片验收通过立即提交一笔清晰的 Git commit，工作区不长期堆积跨主题的大批未提交改动。
5. **文档唯一事实源**：
   - 全仓库主文档只维护六份：[README](../README.md)（入口说明）、[PDP](PDP.md)（产品计划与唯一路线图）、[SOP](SOP.md)（本规范）、[装机操作手册](装机操作手册.md)（54 步玩家手册）、[hardware-samples.md](hardware-samples.md)（硬件样本说明）以及可复用方法论 [AI物理模拟游戏研发框架](AI物理模拟游戏研发框架.md)。
   - 已落地的阶段专项文档（[架构重构与体验整改方案](架构重构与体验整改方案.md)、[拟真物理规则与系统开发研究方案](拟真物理规则与系统开发研究方案.md)）作为历史归档保留，**禁止再随意新建临时方案/草案文档**，计划调整一律直接修订 `PDP.md`。

---

## 2. 架构职责边界（防止双端与物理逻辑分叉）

```text
input/desktop/  (自由防穿模相机、6DoF 键鼠微操、T 切电批、2D 提示) ─┐
                                                                      ├─→ core/ (PCMachine + 5 原语)
input/xr/       (OpenXR 真手抓取、胸口挂刀、触觉反馈、读卡器菜单)   ─┘        ↑
                                                                              │
workbench/ (Jolt 90Hz 刚体、14 盒机箱、15 线 Verlet、模式层；D2 目标：Forward+ / Foley) ┘
```

- **仿真内核层（`core/`）是唯一真相源**：
  - `core/pc_machine.gd` 与 `core/primitives/` 拥有整机装配拓扑、阻挡依赖、供电链路、POST 自检灯与成绩单规则。
  - 教学、考核、故障排查与 UEFI 显示器全部只读此真相源，禁止维护第二套平行状态字典。
- **物理与表现层（`workbench/`、`assembly/`）负责真实物理仿真与视听反馈**：
  - 承载 Jolt 90Hz 7 层碰撞矩阵、PD 抓握、动态质心、`<3mm / <5°` 微倒角约束、Verlet 线缆；当前使用 GL Compatibility 与合成音效，Forward+ 灯光和 Foley 音频总线是 D2 目标。
  - 动画或光标到位不等于安装成功，状态提交必须以真实物理位姿、深度与卡扣/螺丝锁止条件为准。
- **输入层（`input/desktop/`、`input/xr/`）只表达操作意图与姿态**：
  - 桌面端负责视角控制、6DoF 抓取微操、独立放下（`X`/`Esc`）与快捷工具切换；禁止绕过物理碰撞直接写成功状态。
  - VR 端负责真实手柄抓握、托持、按压与触觉震动映射；不得另写一套与桌面不一致的判定逻辑。

---

## 3. 单切片标准作业流程

### Step 1 · 切片定义（动代码前）
- 对照 [PDP](PDP.md) 明确本次切片的 **1 句话目标**、**涉及模块**、**受影响的回归脚本**和**实机验收场景**（注明属于「桌面快跑切片」还是「PCVR 合流切片」）。
- 检查 `git status`，确保从干净的工作区出发。

### Step 2 · 内核与共享物理实现
- 优先在 `core/`、`assembly/` 或 `workbench/` 落地状态、物理约束、几何碰撞与视听反馈。
- 新增可动子部件、紧固件或故障注入点时，必须同步注册到 `PCMachine` 与对应碰撞层（遵循 P0 的 7 层碰撞矩阵），确保阻挡、质心、线缆与成绩单自动联动。

### Step 3 · 输入适配与表现调优
- **桌面快跑切片**：完成 `input/desktop/` 交互手感、清晰视听提示与防误操作校验；确保未破坏 `input/xr/` 编译与既有 XR 回归。
- **PCVR 合流切片**：补齐 `input/xr/` 对应抓握/物理微操/触觉反馈/读卡器菜单，复核头显文字可读性与低配档 90fps 帧率。

### Step 4 · 自动化回归门禁（必须 0 失败）

使用工程根目录内置的 Godot 控制台运行受影响的回归脚本（大阶段收尾必须跑全量）：

```powershell
# 1. 核心真相源与整机桌面主回归（必跑）
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/pc_machine_core_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_full_desktop_regression.gd

# 2. R1–R5 架构重构回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/r1_workbench_chassis_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/r2_camera_and_screwdriver_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/r3_cooler_split_and_physics_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/r4_physical_cables_3d_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/r5_mode_convergence_regression.gd

# 3. P0–P4 极硬核物理基线回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/p0_jolt_physics_foundation_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/p1_pd_grab_6dof_chassis_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/p2_chassis_com_and_continuous_slip_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/p3_micro_chamfer_and_rigid_fasteners_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/p4_verlet_cables_tension_and_impulse_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/physics_objects_and_driver_drag_regression.gd

# 4. 精密机构、碰撞、线缆与桌面鼠标手感回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/dimm_operation_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/d1_dimm_practice_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_dimm_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_board_preload_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_board_rework_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_collision_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_cable_collision_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_hand_clearance_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_held_blocker_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/desktop_case_placement_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_case_target_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://assembly/mounts/electric_driver_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/desktop/precision_desktop_regression.gd

# 5. 通电自检、热插拔、UEFI 温控、独立考核与故障排查回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/post_lights_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/display_hotplug_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/uefi_readings_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/repair_service_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/assessment_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/assessment_full_desktop_regression.gd

# 6. XR 回归（日常改共享层必跑防破坏；D5 合流切片扩展并全绿）
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/xr/precision_xr_driver_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/xr/precision_xr_assembly_regression.gd
```

新增机构、故障单或修复重要手感 Bug 时，必须在对应回归脚本中补一条最小断言，防止后续回退。

### Step 5 · 人工实机短程试玩与性能红线（不可跳过）

> **注意**：无头自动化回归无法暴露“视角别扭、对位发飘、反光刺眼、音效割裂、掉帧微卡”等真实体感问题。每个切片必须人工打开实机验证。

- **桌面端**（双击 [Start-Desktop.cmd](../Start-Desktop.cmd)）：
  - 在默认视角与自由相机下完成本次改动操作；
  - 检查：滚轮缩放、右键环视、中键平移和按住 `R` 旋转持物是否顺手、`X`/`Esc` 独立放下是否防误摔、受阻原因是否一眼看懂、`F9` 重置后物理与线缆状态是否干净；
  - **性能红线（D2 切 Forward+ 后生效）**：1080p 标准档稳 ≥60fps，Jolt 90Hz 物理步不产生明显抖动或穿模。
- **PCVR 端**（里程碑合流切片必测，双击 [Start-PCVR.cmd](../Start-PCVR.cmd)）：
  - 用实体头显和手柄复做核心抓握、微倒角压入、胸口挂刀、翻转机箱与菜单切换；
  - **性能红线**：VR/低配画质档稳 90fps（最低不低于 72fps），无明显重投影晕动与文字模糊。

### Step 6 · 收口与提交
- 若本次改动影响了玩家按键、入口或已完成基线，同步更新 [README.md](../README.md)、[开始游戏.txt](../开始游戏.txt) 或 [PDP.md](PDP.md) 第 5 节。
- 按规范提交 Git：
  - `feat(slice): ...` 新切片功能（如 `feat(d1): ...`、`feat(d3-m2): ...`）
  - `fix(area): ...` 手感与 Bug 修复
  - `refactor(area): ...` 结构与输入重构
  - `docs: ...` 文档与方法论更新
  - `chore: ...` 工程打包与基线整理

---

## 4. 试玩包正式导出与交付验收清单（D6 生效）

1. 全量自动化回归脚本 0 失败（含桌面、物理、M2 故障单与 XR 回归）。
2. 通过 Godot `export_presets.cfg` 正式导出 Windows 发行包（`.exe + .pck`，不暴露明文 `.gd` 源码），附带版本号说明、崩溃日志采集目录与启动说明，输出到 `release/`。
3. 解压到全新空目录，分别实测：
   - **桌面正式包**：3 分钟微操教学关、引导实训、独立考核出成绩单并持久化、全部 M2 故障单、F2 硬件库、断点续装存档；
   - **PCVR 入口**：头显启动、低配档 90fps、双手物理装配、胸口挂刀、菜单切换与对正；
   - **日志验证**：确认正常运行无刷屏报错，模拟异常时日志落盘路径清晰可定位。

> 过渡期说明：在 D6 完成 `export_presets.cfg` 正式导出前，临时内部包仍可沿用 [README.md](../README.md) 中“内置引擎 + 运行资产 + 启动器”打包流程进行内部核验。
