# PC 装机硬件资料库

截至 2026-11-30 的公开数据快照，用于桌面装机模拟器的选型、兼容性调查和外观建模。SQLite 保存产品、参考规格与来源，JSON 保存平台分组、显卡家族、兼容性边界和厂商实物样本。

## 收录范围

- Intel 从 LGA1151 起，含 LGA1200、LGA1700、LGA1851 及桌面 HEDT 和工作站。AMD 主线从 AM4 起，含 AM5、Threadripper 与 Threadripper PRO。平台表含少量旧插槽用于标记历史兼容边界。
- 游戏显卡按 GTX 10、Radeon RX 500 及后续代际收录，同代较低型号也纳入。另含 Vega、Radeon VII、TITAN、Quadro、RTX A/PRO、Radeon PRO、Intel Arc 与部分有一手资料的区域或 OEM 型号。摩尔线程 MTT S70、S80 另有厂商补录。
- 主板、CPU 和显卡应用平台或代际筛选。通用配件保留历史库存，DDR3 保留给部分 LGA1151 主板查询，实际支持 DDR3L、DDR4 或 DDR5 以主板资料为准。笔记本焊接件、独立服务器部件和数据中心加速卡没有纳入主目录。

## 数据规模

SQLite 含 **61,457 条产品、24 类、1,467 条参考记录**。产品表有 41,842 条图片链接、3,818 条显卡长度。参考表中有 279 条至少包含一项尺寸，14 条包含预览图或官方图片直链。参考记录按来源保存，同一型号可有多行。

| 类别 | 产品条目 |
| --- | ---: |
| 主板 | 3,211 |
| 处理器 | 549 |
| 显卡 | 3,829 |
| 内存 | 13,844 |
| 内部硬盘 | 6,647 |
| CPU 散热器 | 3,075 |
| 电源 | 3,659 |
| 机箱 | 7,028 |
| 机箱风扇 | 2,537 |

内部硬盘进一步分为 1,971 条 NVMe SSD、2,526 条 SATA SSD、1,778 条 HDD、30 条混合硬盘和 342 条接口待确认的 SSD。全分类计数在 [coverage.json](coverage.json)。

## 表与字段

- `parts` 保存有商品识别信息的零售记录和辅助目录条目。`id` 保留来源命名空间，`parameters` 和 `appearance` 是 JSON。多数零售参数保持原单位。辅助目录以类别、名称与规格生成 ID，完全相同的记录合并。
- `reference_specs` 保存 AMD 官方规格、Intel ARK 镜像、显卡参考规格、家族名单与厂商补录。`product_url` 可能指向厂商商品页、数据表或原始索引，具体含义以来源为准。`gpu_reference_candidates` 按归一化型号名提供关联候选，匹配结果需要结合显存、板型、地区和 MPN 核实。
- `sources` 与 `snapshots` 保存来源、可固定的提交或版本、文件大小和 SHA-256。AMD 官网页面会更新，历史采集版本由本次字节摘要识别。`supporting_data` 保存项目用于建模的 JSON。
- `appearance.preview_url` 是图片地址。`official_gallery_url` 与 `gallery_url` 是参考网页。显卡长度是单轴，部分厂商样本有三轴或部件尺寸。`reported_width` 和 `vendor_axis_1/2` 保留来源命名及次序，建模前需要对照原图或图纸。

## 查询及重建

用支持 JSON 函数的 SQLite 查询工具打开 [hardware.sqlite3](hardware.sqlite3)。下例查找有尺寸的 RX 580 和 GTX 1060 板卡。

```sql
SELECT id, model,
       json_extract(parameters, '$.Memory') AS memory,
       json_extract(appearance, '$.dimensions_mm.length') AS length_mm,
       json_extract(appearance, '$.preview_url') AS image_url, product_url
FROM parts
WHERE category = 'video-card'
  AND (gpu_model_key LIKE 'rx-580%' OR gpu_model_key LIKE 'gtx-1060%')
  AND json_extract(appearance, '$.dimensions_mm.length') IS NOT NULL
ORDER BY model;
```

查询补录的板卡尺寸，或读取机箱的条件化限位。

```sql
SELECT model, appearance, parameters, product_url
FROM reference_specs
WHERE id IN ('oem_gpu_details:powercolor-rx9070gre-12g-a',
             'fit_details:fractal-fd-c-ter1n-03');
```

在项目根目录运行 `python hardware-catalog/build_catalog.py` 可从 [source-snapshots.zip](source-snapshots.zip) 离线重建。`--cache` 可指定已有来源目录。运行 `--online --cache <新目录>` 可按来源清单重新下载，结果取决于网络及仍可访问的上游版本。构建过程校验数据库、外键、代表型号、两组 LGA1151 和平台引用后再替换数据库。Python 需要内置 JSON 函数可用的 SQLite。

## 游戏内硬件模型库

打开 Godot 工作台后按 **F2** 进入硬件库，可按型号、厂商或目录编号搜索，也可按类别与尺寸依据筛选。预览支持拖动旋转、滚轮缩放，以及聚焦预览区后用方向键和加减键操作。按 **Esc** 返回当前装配。

[建模索引](model-index.json) 为全部 61,457 条产品和 1,467 条参考规格提供参数化模型，保留同名产品的独立目录编号。大部分条目使用类别模板和已知规格绘制，匹配的工作台样件会显示「工作台精细模型」。外观细节、端口坐标和安装孔位仍需按具体产品图纸或实物核对。测量不足的轴在界面中标「估」，技术图、厂商网页和图片按来源链接查阅。

更新 SQLite 后，在项目根目录运行以下命令以刷新建模索引。导出不联网。

```powershell
python hardware-catalog/export_model_catalog.py
```

[`catalog_part_model.gd`](../catalog/catalog_part_model.gd) 按需生成米制网格。预览相机按模型大小取景。模型库用于查看零件，零件的碰撞、插槽、连接器与固定步骤由工作台的装配规则定义。

更新索引或模型后，按 F2 搜索一个受影响的型号或目录编号，用对应类别筛选，选中条目后核对型号、尺寸依据与预览。拖动旋转、滚轮缩放，再按 Esc 返回工作台。改到工作台样件映射时，可查 `PCPP:LwNxFT`，核对 TOMAHAWK 主板的预览标有「工作台精细模型」。

## 建模资料与覆盖缺口

- [platforms.json](platforms.json) 有 22 个平台与 33 个一手链接，区分 LGA1151 100/200 系和 300 系，以及 LGA2066 X299 与 C422。本轮为 52 条原本未归类的 LGA1151 主板记录补上芯片组依据，剩余 33 条待查。证据保存在 `parts.parameters.manufacturer_chipset_evidence`。即使分到同一平台，具体 CPU 支持还要看板卡版本和 BIOS。 [平台证据](platform-sources.md)
- [gpu-families.json](gpu-families.json) 收录 29 个显卡家族、209 个型号、24 组变体和 20 条 PCI 设备 ID 示例。OEM、地区特供、晚近发布和停产型号仍可能缺失。 [显卡证据](gpu-sources.md)
- [vendor-details.json](vendor-details.json) 有 14 条按产品整理的官方样本，13 条含整件或部分组件三轴，9 条官方图片直链已验证。补录资料包括 GTX 1060、RX 580 的板卡三轴、11 款 Xeon 600 和 5 款工作站主板。 [配件证据](vendor-sources.md) · [厂商补录](manufacturer-supplement.json)
- [显卡补录](oem-gpu-details.json) 新增 13 条地区、OEM 和工作站显卡参考。包含 RX 580 2048SP 板卡、GTX 1060 5GB、RX 6750 GRE 10GB/12GB、Dell RX 7400 选件、RX 9050 4GB/8GB 和 Intel Arc Pro B65/B70。PowerColor Reaper RX 9070 GRE 带挡板和卡体各有一组尺寸。
- [装配规格](fit-details.json) 新增 17 条机箱、电源、内存、SSD 及散热器参考。Fractal Terra、Ridge 与 North XL 的显卡空间随安装配置变化，NH-D15 G2 的内存间隙随风扇位置变化。涉及多个配件的测量需在同一套配置下使用。
- [工作站主板](workstation-details.json) 新增 11 条 W890、W790、W880、TRX50 和 WRX90 参考。 [旧板芯片组证据](lga1151-board-evidence.json) · [主板查证记录](board-followup.md)
- 批量记录主要来自公开零售索引。存在旧条目、同名 SKU、过期图链和缺少端口坐标、装配孔位、三轴尺寸或材质的情况。公开快照的计数无法代表全球历年全部 SKU。
- 图像资源保留外部链接。数据集所声明的许可见来源清单，厂商照片和标识的权利信息按原始来源记录。 [来源清单](sources.json)
