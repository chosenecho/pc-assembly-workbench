# 主板厂商资料补查

2026-11-30 核验。旧板按 SQLite 中的 `parts.id` 关联，工作站板逐款与厂商补录名单核对。尺寸沿用厂商的两轴及顺序，保留来源精度。插座与芯片组支持平台归类，具体处理器型号和最低 BIOS 仍以该板的厂商 CPU 支持表为准。 [现有补录](manufacturer-supplement.json) · [平台定义](platforms.json) · [Intel 两组 LGA1151 兼容说明](https://www.intel.com/content/www/us/en/support/articles/000025694/processors/intel-core-processors.html)

## LGA1151 旧板

以下 10 款板对应 11 条待归类记录。`100/200` 对应 `intel.lga1151.100-200`，`300` 对应 `intel.lga1151.300`。C/Q 系列的归类沿用目录平台 ID，支持的 Xeon 或 Core 型号按各板记录。ASUS 与 ASRock Rack 标为服务器的旧板仅用于匹配目录已有记录。

| 目录记录 | 芯片组 / 平台 | 厂商规格及支持条件 | 一手资料 |
| --- | --- | --- | --- |
| `pcpp:YwcMnQ` ASRock Rack E3C232D4U-V1L | C232 / 100/200 | mATX 244 × 244 mm，Xeon E3-1200 v5/v6，4 个 DDR4 UDIMM 插槽，6 个 SATA。共用手册 §1.2 的 v4 脚注与正文及厂商产品页列出的 v5/v6 不一致，最低 BIOS 待对应 CPU 支持表确认。 | [产品页](https://www.asrockrack.com/general/productdetail.asp?Model=E3C232D4U-V1L) · [手册 §1.2](https://download.asrock.com/Manual/E3C232D4U.pdf#page=8) |
| `pcpp:4GL7YJ` ASRock Rack E3C236D4U | C236 / 100/200 | mATX 244 × 244 mm，Xeon E3-1200 v5/v6，4 个 DDR4 UDIMM 插槽，8 个 SATA。共用手册按型号列出芯片组及 SATA 数。 | [手册 §1.2](https://download.asrock.com/Manual/E3C232D4U.pdf#page=8) |
| `pcpp:bntWGX` ASUS P10S-M WS | C236 / 100/200 | mATX 244 × 244 mm，手册列第 6 代 Core 与 Xeon E3-1200 v5，4 个 DDR4 ECC 或非 ECC UDIMM 插槽。手册另一列的 `P10S-M WS/IPMI-O` 有独立管理网口及 AST2400。 | [手册规格表 ix–xi](https://dlcdnet.asus.com/pub/ASUS/mb/socket1151/P10S-M_WS/Manual/E11180_P10S-M_WS_Series_UM_V2_WEB.pdf#page=9) |
| `pcpp:RPX2FT` ASUS P10S WS | C236 / 100/200 | ATX 305 × 244 mm，第 6/7 代 Core 与 Xeon E3-1200 v5/v6，4 个 DDR4 ECC 或非 ECC UDIMM 插槽。 | [CPU、芯片组和板型](https://www.asus.com/uk/motherboards-components/motherboards/workstation/p10s-ws/techspec/) |
| `pcpp:BJM323` GIGABYTE GA-X150M-PRO ECC Rev. 1.0 | C232 / 100/200 | mATX 244 × 225 mm，4 个 DDR4 DIMM 插槽，上限 64 GB。规格页要求更新 BIOS 以支持 Xeon E3-1200 v6 与第 7 代 Core。 | [Rev. 1.0 规格](https://www.gigabyte.com/Motherboard/GA-X150M-PRO-ECC-rev-10/sp) · [手册 §1-2](https://download.gigabyte.com/FileList/Manual/mb_manual_ga-x150m-pro-ecc_e.pdf#page=6) |
| `pcpp:kTnG3C` Supermicro MBD-X11SSV-Q-O | Q170 / 100/200 | 对应厂商板型 X11SSV-Q，Mini-ITX 170.2 × 170.2 mm，2 个非 ECC DDR4 SO-DIMM 插槽，上限 32 GB。第 7 代 Core 需要 BIOS 2.0 或以上。 | [Specifications → Processor、System Memory](https://www.supermicro.com/en/products/motherboard/x11ssv-q) |
| `pcpp:pvMTwP` ASRock Rack E3C246D4U2-2L2T | C246 / 300 | mATX 244 × 244 mm，产品页列 Xeon E-2100/E-2200，4 个 DDR4 ECC 或非 ECC UDIMM 插槽，双 10GbE、双 1GbE 和独立 IPMI 网口。手册同时覆盖 C242 兄弟款，§1.4 板图标明该变体为 C246。 | [产品页](https://www.asrockrack.com/general/productdetail.asp?Model=E3C246D4U2-2L2T) · [手册 §1.2](https://download.asrock.com/Manual/E3C242D4U2-2T.pdf#page=8) · [板图](https://download.asrock.com/Manual/E3C242D4U2-2T.pdf#page=13) |
| `pcpp:LnfhP6` ASUS P11C-I | C242 / 300 | Mini-ITX 6.7 × 6.7 英寸，Xeon E-21xxx/E-22xxx、Core i3、Pentium 或 Celeron，2 个 DDR4 ECC 或非 ECC UDIMM 插槽，上限 64 GB。 | [数据表第 2 页](https://dlcdnets.asus.com/pub/ASUS/mb/socket1151/P11C-I/DataSheet/DataSheet_Server_P11C-I_20191018.pdf#page=2) |
| `pcpp:mwbwrH` Supermicro MBD-X11SCV-Q-O | Q370 / 300 | 对应厂商板型 X11SCV-Q，Mini-ITX 170.2 × 170.2 mm，第 8/9 代 Core，2 个非 ECC DDR4 SO-DIMM 插槽，上限 64 GB。 | [Key Features、Specifications](https://www.supermicro.com/en/products/motherboard/x11scv-q) |
| `pcpp:vzJtt6`、`pcpp:6qtQzy` Supermicro X11SCL-iF | C242 / 300 | Mini-ITX 170.2 × 170.2 mm，2 个 DDR4 ECC UDIMM 插槽，上限 64 GB。Xeon E-2200 或第 9 代 Core i3、Pentium、Celeron 需要 BIOS 1.0b 或以上。两个零售 ID 的板型相同。 | [Specifications → Processor](https://www.supermicro.com/en/products/motherboard/x11scl-if) · [板图](https://www.supermicro.com/QuickRefs/motherboard/X11/QRG-2088.pdf) |

## 工作站主板补录候选

以下 11 个型号均缺于现有厂商补录。W890 映射到 `intel.lga4710.w890`，W790 映射到 `intel.lga4677.w790`，W880 映射到 `intel.lga1851.800`。TRX50 与 WRX90 沿用 `amd.str5.trx50-wrx90`，各行保留实际芯片组及 CPU 系列。 [W890 兼容处理器](https://www.intel.com/content/www/us/en/products/sku/240124/intel-w890-chipset/compatible.html) · [AMD Threadripper 工作站平台](https://www.amd.com/en/products/processors/workstations/ryzen-threadripper.html)

| 厂商型号 | 芯片组 / 插座 | 板型及可区分规格 | 一手资料 |
| --- | --- | --- | --- |
| ASRock Rack W890 WS | W890 / Socket E2（厂商手册写作 LGA 4710） | CEB-like 304.8 × 276.9 mm，Xeon 600 for Workstations，8 个 DDR5 RDIMM、3DS RDIMM 或 MRDIMM 插槽。Xeon 630 仅支持四个内存通道。手册将 MRDIMM 支持列给 670 和 690 系列。双 10GbE 加双 1GbE。 | [2026 年 3 月手册 v1.00，§1.2](https://download.asrock.com/Manual/W890%20WS.pdf#page=11) |
| GIGABYTE MW94-RP0 Rev. 1.x | W890 / LGA 4710-2（Socket E2） | E-ATX 304.8 × 330.2 mm，Xeon 600 for Workstations，最高 350 W，8 个 DDR5 RDIMM 或 MRDIMM 插槽，可用八通道，双 10GbE。Xeon 630 只支持四个 DIMM，部分接口依赖 690/670/650 系列。 | [厂商规格](https://www.gigabyte.com/dk/Enterprise/Server-Motherboard/MW94-RP0-rev-1x) · [内存脚注](https://www.gigabyte.com/ca/Enterprise/Server-Motherboard/MW94-RP0-rev-1x) · [工作站索引](https://www.gigabyte.com/Enterprise/Workstation-Motherboard) |
| GIGABYTE MW54-HP0 Rev. 1.x | W890 / LGA 4710-2（Socket E2） | ATX 304.8 × 244 mm，Xeon 600 for Workstations，最高 350 W，8 个 DDR5 RDIMM 或 MRDIMM 插槽、四通道，双 2.5GbE。MRDIMM 只支持指定 CPU 及每通道一条。 | [厂商规格与内存脚注](https://www.gigabyte.com/au/Enterprise/Server-Motherboard/MW54-HP0-rev-1x) · [工作站索引](https://www.gigabyte.com/Enterprise/Workstation-Motherboard) |
| Supermicro X14SRA-F | W890 / LGA 4710-2（Socket E2） | ATX 304.8 × 243.84 mm，Xeon 600 for Workstation，最高 350 W，8 个 DDR5 插槽、四通道。双 1GbE，其中 I210AT 与 IPMI 共用，厂商同时列出 OpenBMC。 | [对应型号规格](https://www.supermicro.com/en/products/motherboard/x14sra-f) · [F/T 共用手册](https://www.supermicro.com/manuals/motherboard/X14/MNL-2802.pdf) |
| Supermicro X14SRA-T | W890 / LGA 4710-2（Socket E2） | ATX 304.8 × 243.84 mm，Xeon 600 for Workstation，最高 350 W，8 个 DDR5 插槽、四通道。1GbE（Intel I219LM）加 10GbE（Marvell AQC113）。 | [对应型号规格](https://www.supermicro.com/en/products/motherboard/x14sra-t) · [F/T 共用手册](https://www.supermicro.com/manuals/motherboard/X14/MNL-2802.pdf) |
| ASUS Pro WS W790E-SAGE SE | W790 / LGA4677 | EEB 305 × 330 mm，Xeon W-3500/3400 与 W-2500/2400，8 个 DDR5 ECC RDIMM 插槽，上限 2,048 GB。厂商分别列出 7 个及 4 个可用 PCIe 5.0 插槽。 | [CPU、Memory、Expansion Slots、Form Factor](https://www.asus.com/motherboards-components/motherboards/workstation/pro-ws-w790e-sage-se/techspec/) |
| ASUS Pro WS W880-ACE SE | W880 / LGA1851 | ATX 305 × 244 mm，Core Ultra Series 2，4 个 DDR5 插槽，上限 256 GB。双 2.5GbE，另有 1GbE 专用于 AST2600。 | [CPU、Memory、Ethernet、Form Factor](https://www.asus.com/motherboards-components/motherboards/workstation/pro-ws-w880-ace-se/techspec/) |
| Supermicro X14SAE | W880 / LGA1851 | ATX 305 × 244 mm，Core Ultra 9/7/5 Series 及 200S Plus Ultra 7/5。4 个 DDR5 ECC 或非 ECC UDIMM/CUDIMM 插槽，上限 256 GB，1 × 2.5GbE 加 1 × 1GbE。 | [Key Features、Specifications](https://www.supermicro.com/en/products/motherboard/x14sae) |
| ASUS Pro WS TRX50-SAGE WIFI A | TRX50 / sTR5 | CEB 305 × 280 mm，Threadripper 7000/9000 及 PRO 7000/9000 WX，4 个 DDR5 ECC RDIMM 插槽、四通道，Wi-Fi 7，双 USB4。型号末尾的 `A` 与厂商独立的 BIOS 支持页对应。 | [CPU、内存与网络](https://www.asus.com/ch-en/motherboards-components/motherboards/workstation/pro-ws-trx50-sage-wifi-a/techspec/) · [板型](https://www.asus.com/ca-en/motherboards-components/motherboards/workstation/pro-ws-trx50-sage-wifi-a/techspec/) · [BIOS](https://www.asus.com/motherboards-components/motherboards/workstation/pro-ws-trx50-sage-wifi-a/helpdesk_bios?model2Name=Pro-WS-TRX50-SAGE-WIFI-A) |
| ASRock TRX50 WS | TRX50 / sTR5 | EATX，手册列 Threadripper 7000 及 PRO 7000。4 个 DDR5 ECC RDIMM 或 3DS RDIMM 插槽、四通道，上限 1 TB，1 × 10GbE 加 1 × 2.5GbE。逐颗 9000 系列的支持及最低 BIOS 待 CPU 支持表核实。 | [手册 §1.2](https://download.asrock.com/Manual/TRX50%20WS.pdf#page=6) |
| ASRock WRX90 WS EVO | WRX90 / sTR5 | EEB，手册列 Threadripper PRO，8 个 DDR5 ECC RDIMM 或 3DS RDIMM 插槽、八通道，上限 2 TB。7 个物理 PCIe 5.0 x16 插槽，其中 PCIE6 为 x8。双 10GbE 及专用 IPMI 网口。逐颗 CPU 的最低 BIOS 待支持表核实。 | [手册 §1.2](https://download.asrock.com/Manual/WRX90%20WS%20EVO.pdf#page=6) |

GIGABYTE 的 W890 两个产品页及 GA-X150M-PRO ECC 规格页在本次直接访问中返回 HTTP 403。上述对应规格来自检索服务收录的厂商页面文本，旧板的芯片组和尺寸另经厂商手册复核。ASUS TRX50-SAGE WIFI A 的规格来自检索服务收录的区域厂商页面，独立 BIOS 页已直接读取。未为缺少版本证据的处理器推定最低 BIOS。
