# 装机工作台

在 Godot 4.7.2 中练习安装主板、紧固零件、连接电源并完成开机自检。Windows 用户解压整个发行包后，双击 `Start-Desktop.cmd` 进入桌面精细装配；连接 OpenXR 头显和手柄后，使用 `Start-PCVR.cmd`。游戏内按 F5 打开装机手册，按 F2 浏览硬件库。独立查看制作素材请打开 `浏览装机素材.cmd`。[按键速查](开始游戏.txt) · [从拆箱到首次开机的逐步装机手册](docs/装机操作手册.md)

## 跟手册装一台电脑

按 **F5 → 开始训练**，从清点配件做到整机交付。手册保留纸面版的 54 个编号，已有的装配会被识别。桌面按 **H** 跳到当前操作，或在手册里查看物件名称和位置。先在垫上预装 CPU、两条内存和 SSD，再入箱、装风冷和显卡。固定件、卡扣和线缆由工作台上的实际状态判定。前面板与前风扇可在放大的 3D 接线台操作，选错针位后可保留线头，再选正确接座。

第 52 步先接显示器、键盘与交流电源，再返回第 51 步按机箱键。UEFI 页会列出当前整机识别的 CPU、内存、SSD 与风扇接座。安装系统、接口抽测和负载读数在游戏内模拟，交付时的关机、固定侧板与复启也计入工序。头显内长按手柄菜单键约 0.65 秒进入手册。长按 R 重开本次装机时，零件与手册记录一起清空。

## 从哪里改

分配任务、约定模块交接和选择下一轮试玩目标时，见[四角色协作](docs/四角色协作.md)。

| 要修改的行为 | 主要入口 | 对应回归 |
| --- | --- | --- |
| 主场景、零件摆位、工单 | [工作台](workbench/workbench.gd)、[工单](workbench/work_order.gd) | [工作台](tests/integration/workbench_regression.gd)、[工单](tests/integration/work_order_regression.gd) |
| 精细装配、经典与精细模式的状态同步 | [装配会话](assembly/precision_session.gd)、[安装件](assembly/mounts/)、[手部](assembly/hands/) | [装配全流程](tests/integration/precision_regression.gd)、[模式切换](tests/integration/mode_sync_regression.gd) |
| 手册对象、步骤、补充操作与完成判定 | [对象与步骤](workbench/manual/assembly_manual.gd)、[手册训练](workbench/manual/manual_training.gd)、[术语](GLOSSARY.md) | [54 步整机交付](tests/integration/manual_training_regression.gd) |
| 线缆插接和对齐提示 | [线缆模块](assembly/cables/) | [桌面与 XR 线缆导向](assembly/cables/precision_cable_guide_regression.gd) |
| 鼠标、相机、手柄和菜单 | [桌面输入](input/desktop/)、[XR 输入](input/xr/) | [桌面](input/desktop/precision_desktop_regression.gd)、[模拟控制器](input/xr/precision_xr_regression.gd) |
| 装配样本、F2 预览 | [样本与规则](catalog/hardware_rules.gd)、[浏览器](catalog/catalog_browser.gd) | [目录模型全量核验](catalog/catalog_model_regression.gd) |

装配训练读[硬件样本](catalog/hardware-samples.json)。F2 浏览器读离线工具生成的模型索引，构建步骤见[目录维护说明](hardware-catalog/README.md)。游戏加载的场景与模型在 [assets](assets/)，Blender 制作源在 [blender-assets](blender-assets/)。

## 运行回归

在 Windows 工程根目录打开 PowerShell。验证线缆或跨模式状态时，分别运行对应脚本，检查退出码与失败数。

```powershell
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://assembly/cables/precision_cable_guide_regression.gd
.\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/integration/mode_sync_regression.gd
```

目录回归默认逐个生成模型。快速复查各类别的代表变体时，在脚本路径后追加 `-- --variants`。

## 发行验收

把引擎、许可证、工程配置、游戏脚本、运行资产、硬件样本和 F2 索引一起打包，保留三个启动器和玩家说明。将新包解压到空目录，分别检查桌面装配、F2 预览、素材画廊，并用头显复验抓取、菜单及对正。交付文件放在 [release](release/)。目录归属、迁移批次和回退办法见[项目重组方案](docs/项目重组方案.md)。
