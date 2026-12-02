# 真实硬件样本包

这批数据以一套 AM5 台式装机为中心，包含替代散热、原配线材、风扇与紧固件。[硬件样本 JSON](../catalog/hardware-samples.json) 是结构化数据入口。每条记录包含稳定 ID、型号、版本、属性、证据和明确的缺项。

## 样本与详细属性

| 类型 | 型号 | 已录入的重点 |
| --- | --- | --- |
| 机箱 | Fractal North Charcoal Black TG Dark · FD-C-NOR1C-02 | 447 × 215 × 469 mm，7.7 kg，7 个扩展槽，机箱风扇、硬盘架、冷排位、面板 I/O、出厂件和条件净空。 |
| 主板 | MSI MAG B650 TOMAHAWK WIFI · 911-7D75-010（法国） | ATX 304.80 × 243.84 mm，AM5，4 个 DDR5 插槽，3 个 M.2、6 个 SATA，PCIe 实际通道、共享关系、内部排针、电源输入与板载控制器。 |
| CPU | AMD Ryzen 7 7700X · 100-100000591WOF | 8 核 16 线程，4.5/最高 5.4 GHz，105 W 默认 TDP，95 °C Tjmax，缓存、集显、PCIe 和不同装条方式的标称内存速度。 |
| 显卡 | MSI RTX 4070 GAMING X TRIO 12G | 338 × 141 × 52 mm，12 GB GDDR6X，215 W 板卡功耗，PCIe 4.0 x16，1 个 16 针电源口，3 个 DP 1.4a 和 1 个 HDMI 2.1a。 |
| 内存套装 | Kingston FURY KF560C36BBEK2-32 | 2 × 16 GB DDR5 UDIMM，单条 34.9 mm 高，1Rx8。SPD 4800 MT/s、40-39-39、1.1 V；超频档 6000 MT/s、36-38-38、1.35 V。 |
| 固态硬盘 | Samsung 990 PRO 2 TB · MZ-V9P2T0BW | 非散热片版，80 × 22 × 2.3 mm，M.2 2280，PCIe 4.0 x4/NVMe 2.0，标称最高顺序读写 7450/6900 MB/s，1200 TBW。 |
| 电源 | MSI MPG A850G PCIE5 | 深 150 mm，850 W，12 V 最高 70.8 A，分路、保护、附带端口数量及短时功率声明。 |
| 模组线 | A850G PCIE5 原配 16 针电源线 | 两端接口、适用电源与厂商标称 600 W。端到端映射和弯折半径待核对。 |
| 主板供电线 | A850G PCIE5 原配 ATX 主板线 | 原配 1 条，设备端 20+4 针，电源端接头和映射待核对。 |
| CPU 供电线 | A850G PCIE5 原配 EPS 线 | 原配 2 条，8 针电源端转 4+4 针 CPU 端。 |
| 风冷 | Noctua NH-D15S | 160 × 150 × 135 mm，1150 g 含风扇，AM5 扣具、风扇参数、鳍片和附件。 |
| 水冷 | ARCTIC Liquid Freezer III 360 · ACFRE00136A | 360 级，冷排实长 398 mm、宽 120 mm、厚 38 mm，450 mm 软管，泵与三个风扇的转速。 |
| 风扇 | ARCTIC P12 PWM PST · ACFAN00120A | 120 × 120 × 25 mm，12 V、0.1 A、400 mm 线，PWM/PST，风量与风压。 |
| 原配风扇 | North 原配 Aspect 140 mm PWM | 原配前置两只，每只独立实例。安装孔与电气细节待核对。 |
| 零售风扇 | Fractal Aspect 14 PWM · FD-F-AS1-1403 | 140 × 140 × 25 mm，孔距 125 × 125 mm，500–1700 RPM，500 mm 线。 |
| 原配螺丝 | North 主板固定螺丝 | 配件包 8 颗 #6-32 螺丝。头型有评测证据，牙长与扭矩待测。 |
| 原配铜柱 | North 备用主板铜柱 | 配件包额外 1 颗，柱高、孔深、双端螺纹和实际材料待测。 |
| 替换螺丝 | StarTech SCREW6_32 | #6-32 UNC，标称 1/4 in（6.35 mm），每英寸 32 牙。实配前核对铜柱母螺纹和孔深。 |

## 两个装配案例

| 检查项 | 前置无冷排 | 前置安装 360 级冷排时 |
| --- | --- | --- |
| MSI 显卡标称长度 | 338 对 355 mm，余 17 mm | 338 对 300 mm，超 38 mm |
| 具体 AIO 能否安装 | 使用 NH-D15S | 需核对 ARCTIC 冷排、原配风扇和软管的完整空间与安装路径 |
| 显卡供电线能否合板 | 资料不足，需实测插头突出量和弯折空间 | 条件限长已失败 |

风冷样本还检查了 150 mm 电源和双硬盘托的 155 mm 限值，裸电源尺寸余 5 mm。160 mm 散热器与无侧风扇架时的 170 mm 限值，标称高度余 10 mm。机箱前置 USB-C 标 20 Gb/s，这块主板的前置 Type-C 上限标为 10 Gb/s，实际还需要核对内部接头和连接能力。上述均为指定条件下的单项检查。完整合盖、布线、稳定性与开机尚待真机验证。

## 字段用法与资料出处

- `evidence` 每项列出适用字段和来源 ID。`unknown` 用于记录缺项与原因。零售风扇与机箱原配风扇使用不同记录，以便将来用实测料号核对。
- 容量、速度和功耗按各自语义存储。CPU 的 105 W 是默认 TDP，电源的 1700 W 是厂商在 100 μs 条件下的声称值。内存超频档受 CPU、主板、BIOS 和插条配置影响。
- 数据记录包含 21 个来源。显卡尺寸交叉核对 MSI 数据表的索引内容和可读取的二手规格。主板特定 BIOS 最低版本、内存 QVL 和未公开的精细几何仍标为未知。

- Fractal Design North TG 官方规格。 规格、兼容性、尺寸、其他。 [资料](https://www.fractal-design.com/zh/products/cases/north/north/charcoal-black-tg-dark/)
- Fractal Design North 发布说明。 355 mm / 300 mm 条件限长。 [资料](https://www.fractal-design.com/news/introducing-north/)
- Guru3D North 配件开箱。 Accessory box。 [资料](https://www.guru3d.com/review/fractal-design-north-chassis-review/page-3)
- PCMag North 安装评测。 Hardware kit and expansion opening。 [资料](https://au.pcmag.com/pc-cases/98039/fractal-design-north)
- AMD Ryzen 7 7700X 官方规格。 CPU、PCIe、内存、集显、盒装 ID。 [资料](https://www.amd.com/en/products/processors/desktops/ryzen/7000-series/amd-ryzen-7-7700x.html)
- MSI MAG B650 TOMAHAWK WIFI 官方规格。 CPU、DIMM、PCIe、M.2、Internal IO。 [资料](https://www.msi.com/Motherboard/MAG-B650-TOMAHAWK-WIFI/Specification)
- MSI 主板手册下载入口。 Manual & Document。 [资料](https://www.msi.com/Motherboard/MAG-B650-TOMAHAWK-WIFI/support#manual)
- MSI GeForce RTX 4070 GAMING X TRIO 12G 型号页。 确认型号。 [资料](https://www.msi.com/Graphics-Card/GeForce-RTX-4070-GAMING-X-TRIO-12G/Specification)
- MSI 日版显卡数据表（搜索索引）。 已核对索引中的卡体尺寸，PDF 正文未能直接获取。 [资料](https://storage-asset.msi.com/datasheet/vga/jp/GeForce-RTX-4070-GAMING-X-TRIO-12G.pdf#page=1)
- Heise 该型号规格表。 卡体尺寸、板卡功耗、连接器及输出。 [资料](https://preisvergleich.heise.de/msi-geforce-rtx-4070-gaming-x-trio-12g-v513-059r-a2930737.html)
- Samsung 990 PRO 2 TB 非散热片版规格。 Specifications / General Feature / Performance。 [资料](https://www.samsung.com/in/memory-storage/nvme-ssd/990-pro-2tb-nvme-pcie-gen-4-mz-v9p2t0bw/)
- Kingston 精确套装 SKU 条目。 KF560C36BBEK2-32 产品条目；页面标题对应另一款主板。 [资料](https://www.kingston.com/de/memory/search/model/108369/gigabyte-b650m-d2h-motherboard)
- LaptopDirect 转录的 Kingston 套装规格。 组织、散热片高度和 EXPO/XMP；用于交叉确认。 [资料](https://www.laptopdirect.co.za/info-sheet.php?product=304779)
- Noctua NH-D15S 官方规格。 Mechanical specifications / Scope of delivery。 [资料](https://www.noctua.at/en/products/nh-d15s/specifications)
- ARCTIC Liquid Freezer III 360 官方规格。 Technical Specifications / Packaging。 [资料](https://www.arctic.de/en/Liquid-Freezer-III-360/ACFRE00136A)
- MSI MPG A850G PCIE5 官方规格。 Protection / connectors / dimensions。 [资料](https://www.msi.com/Power-Supply/MPG-A850G-PCIE5/Specification)
- MSI MPG A850G PCIE5 产品页。 Cable List / Power Specifications。 [资料](https://www.msi.com/Power-Supply/MPG-A850G-PCIE5)
- ARCTIC P12 PWM PST 官方规格。 Technical Specifications。 [资料](https://www.arctic.de/en/P12-PWM-PST/ACFAN00120A)
- Fractal Design Aspect 14 PWM 零售版规格。 Characteristics, hole pattern, electrical。 [资料](https://www.fractal-design.com/products/fans/aspect/aspect-14-pwm/black/)
- StarTech SCREW6_32 官方产品页。 螺纹与标称长度。 [资料](https://www.startech.com/de-de/computerteile/screw6_32)
- MSI 法国商店列出该主板的地区 SKU 与两组 8 针 CPU 供电。 [资料](https://eu-business-store.msi.com/en-fr/products/mag-b650-tomahawk-wifi-motherboard-fr)
