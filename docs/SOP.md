# 装机工作台 · 双端研发与验收标准作业程序（SOP）

本规范用于约束日常开发、双端适配、测试验证与文档维护，避免战线分散、单端遗漏或未提交改动失控。

---

## 1. 研发铁律

1. **单切片推进**：每次只开一个来自 [PDP](PDP.md) 的独立切片。上一个切片未跑通回归、未人工试玩、未提交前，不开下一个切片。
2. **双端一等公民**：任何新机构、新状态、新交互，**桌面键鼠与 PCVR 必须在同一切片内同步完成适配**，不允许“先写桌面，VR 以后再补”。
3. **小步勤提交**：每个切片验收通过立即提交一笔清晰的 Git commit，工作区不长期堆积跨主题的大批未提交改动。
4. **文档唯一事实源**：全仓库只维护四类文档——[README](../README.md)（入口说明）、[PDP](PDP.md)（产品计划）、[SOP](SOP.md)（本规范）、[装机操作手册](装机操作手册.md)（54 步玩家手册）及硬件样本说明 [hardware-samples.md](hardware-samples.md)。**禁止再随意新建临时方案/草案文档**，调整计划直接修订 `PDP.md`。

---

## 2. 架构职责边界（防止双端逻辑分叉）

```text
input/desktop/  (键鼠、相机、2D 引导标签)  ─┐
                                             ├─→  assembly/ + workbench/  (唯一规则与状态事实源)
input/xr/       (OpenXR 头显、手柄、菜单)  ─┘
```

- **共享层（`assembly/`、`workbench/`）拥有全部业务规则**：
  - 安装前置条件、防呆方向、碰撞避让、卡扣/压杆状态、螺丝深度与遮挡、风扇拆装、电气连接、自检灯与成绩单判定，**全部写在共享层**。
  - 动画播完不等于安装成功，状态提交必须以物理/机构条件为准。
- **输入层（`input/desktop/`、`input/xr/`）只表达意图与姿态**：
  - 桌面端负责光标拾取、视角辅助、2D 提示与动作编排；禁止在桌面端向共享输入伪造 `grip`/`press` 绕过机构规则。
  - VR 端负责真实手柄抓握、托持与按压映射；不得在 VR 端另写一套与桌面不一致的成功判定。

---

## 3. 单切片标准作业流程

### Step 1 · 切片定义（动代码前）
- 对照 [PDP](PDP.md) 明确本次切片的 **1 句话目标**、**涉及模块** 和 **桌面 + PCVR 双端验收场景**。
- 检查 `git status`，确保从干净的工作区出发。

### Step 2 · 共享机构实现
- 优先在 `assembly/` 或 `workbench/` 落地状态、几何/碰撞注册与规则判定。
- 涉及可动子部件（如卡扣、盖板、风冷中置风扇）时，必须在 [precision_session.gd](../assembly/precision_session.gd) 的 `register_collision_geometry()` 中独立注册碰撞，并从父模型中排除，保证阻挡判定真实。

### Step 3 · 桌面 + PCVR 双端适配
- **桌面端**（[precision_desktop.gd](../input/desktop/precision_desktop.gd)）：补齐热点收集、3D 盒体命中/2D 标签、手持避让高度与清晰提示语。
- **VR 端**（[precision_xr.gd](../input/xr/precision_xr.gd) / [precision_xr_menu.gd](../input/xr/precision_xr_menu.gd)）：补齐对应抓握/触发动作、触觉反馈与菜单项（如适用）。

### Step 4 · 自动化回归门禁（必须 0 失败）

使用工程根目录内置的 Godot 控制台运行受影响的回归脚本（全量或按改动范围选择）：

```powershell
# 1. 整机桌面装配主回归（必跑）
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_full_desktop_regression.gd

# 2. 内存机构与装反/卡扣回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/dimm_operation_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_dimm_regression.gd

# 3. 垫上自由预装与遮挡返工回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_board_preload_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_board_rework_regression.gd

# 4. 电动螺丝刀、碰撞与线缆避让回归
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://assembly/mounts/electric_driver_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/desktop/precision_desktop_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_collision_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_cable_collision_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_hand_clearance_regression.gd

# 5. XR 手柄输入、主板入箱、内存防呆和风扇拆装
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/xr/precision_xr_driver_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://input/xr/precision_xr_assembly_regression.gd

# 6. 默认全景下的机箱安装与目标标签，以及双端维修单入口
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/desktop_case_placement_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/precision_case_target_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/repair_service_regression.gd

# 7. 通电自检灯、UEFI 温控/转速返工、双端独立考核与视听反馈
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/post_lights_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/uefi_readings_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/assessment_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/assessment_full_desktop_regression.gd
```

新增机构或修复重要手感 Bug 时，须在对应回归脚本中补一条最小断言，防止后续回退。

### Step 5 · 人工实机短程试玩（不可跳过）

> **注意**：自动回归脚本会自动将镜头聚焦到目标坐标，**无法暴露默认全景视角下“点不到、看不清、撞箱壁、手感别扭”等问题**。每个切片必须人工打开实机验证。

- **桌面端**（双击 [Start-Desktop.cmd](../Start-Desktop.cmd)）：
  - 在默认全景视角下完成本次改动的操作（不依赖脚本自动聚焦）；
  - 检查：拿取是否跟手、移向机箱是否撞墙、目标是否一眼可见、受阻原因是否直观、取消/撤回/重开（长按 `R`）后状态是否干净。
- **PCVR 端**（连接头显，双击 [Start-PCVR.cmd](../Start-PCVR.cmd)）：
  - 用手柄复做受影响的操作（抓握、对位、扳机/侧握、菜单、对正），确认无穿模卡死与提示缺失。

### Step 6 · 收口与提交
- 若本次改动影响了玩家按键、入口或已完成基线，同步更新 [README.md](../README.md)、[开始游戏.txt](../开始游戏.txt) 或 [PDP.md](PDP.md) 第 5 节。
- 按规范提交 Git：
  - `feat(slice): ...` 新切片功能
  - `fix(area): ...` 手感与 Bug 修复
  - `docs: ...` 文档更新
  - `chore: ...` 工程清理与基线整理

---

## 4. 发行打包验收清单（大版本交付前）

1. 全量回归脚本 0 失败。
2. 打包 Godot 引擎、许可证、`project.godot`、脚本、运行资产、硬件样本、F2 索引及启动器，输出到 `release/`。
3. 解压到全新空目录，分别实测：
   - `Start-Desktop.cmd`：引导实训、独立考核出成绩单、故障排查、F2 硬件库；
   - `Start-PCVR.cmd`：头显启动、双手装配、菜单切换与对正；
   - `浏览装机素材.cmd`：素材画廊正常打开。
