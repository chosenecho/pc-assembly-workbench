# 台式 CPU 与主板平台证据

核验日期为 2026-11-30。`platforms.json` 收录 22 个 Intel 与 AMD 可更换 CPU 平台。桌面、HEDT 和工作站分别标注。`current_documented` 指本次找到并核对的一手资料中的最新平台层级。商品供货、厂商生命周期和未来平台另以各自证据记录。

## 已核对的兼容性边界

- **Intel LGA1151**　6/7 代桌面 Core 归入 100/200 系列，8/9 代归入 300 系列。两条记录共享 `socket_id`，拥有不同的 `id`。Intel 明确排除两组的双向互通，并提示部分 300 系列主板运行 9 代前需更新 BIOS。[I1 Intel 兼容性文章](https://www.intel.com/content/www/us/en/support/articles/000025694/processors/intel-core-processors.html) · [I2 Intel 插座对照](https://www.intel.com/content/www/us/en/support/articles/000056574/processors.html)
- **Intel LGA1200、LGA1700、LGA1851**　400/500 系列覆盖 10/11 代候选，其中 B460、H410 明确排除 11 代。600/700 系列覆盖 12/13/14 代，跨代可能需要 BIOS、固件或 CSME。800 系列对应 Core Ultra Series 2，包括 200S Plus。LGA1700 与 LGA1851 的散热孔位可机械共用，仍需核对散热器规格及功耗。[I2 LGA1200](https://www.intel.com/content/www/us/en/support/articles/000056574/processors.html) · [I3 LGA1700](https://www.intel.com/content/www/us/en/support/articles/000092149/processors.html) · [I4 LGA1851](https://www.intel.com/content/www/us/en/support/articles/000099723/processors.html) · [I6 200S Plus](https://www.intel.com/content/www/us/en/support/articles/000099656/processors.html)
- **AMD AM4**　AMD 官方矩阵分别列出 Ryzen 2000/3000 的普通及带 Radeon 显卡列。B550/A520 的 3000 系列普通 CPU 列为支持，带 Radeon 的 3000 系列列为不支持。X370/B350/A320 若涉及矩阵中的选择性 Beta BIOS，按主板实际名单记录。在 PRIME B350-PLUS 上，5800X3D 从 6042 开始验证，而 A10-9700 标注从 0406 开始验证并在 6042 起移除。该 BIOS 号仅适用于此板型。[A1 AMD AM4 矩阵](https://www.amd.com/en/products/processors/chipsets/am4.html) · [B1 ASUS CPU 支持名单](https://www.asus.com/supportonly/prime%20b350-plus/helpdesk_cpu/)
- **AMD AM5**　AMD 明列 Ryzen 7000、8000、9000 与 600/800 系列芯片组的兼容范围，并说明 600 系列搭配 8000/9000 时可能需要更新 BIOS。2026 年 Ryzen AI 5 PRO 440GE 的 SKU 页标明 Gorgon Point AM5，并单列适用芯片组。此条只给已验证的台式 SKU 作分类示例，同名移动 SKU 仍按封装辨别。[A2 AMD AM5 矩阵](https://www.amd.com/en/products/processors/chipsets/am5.html) · [A7 Ryzen AI 5 PRO 440GE](https://www.amd.com/en/products/processors/desktops/ryzen-pro/ai-400-series/amd-ryzen-ai-5-pro-440ge.html)
- **HEDT 与工作站**　区分 Intel X79/LGA2011、X99/LGA2011-v3、X299/LGA2066、Xeon W-2100/2200/C422（同为 LGA2066）、Xeon W/W790/LGA4677、Xeon 600 for Workstation/W890/LGA4710，以及 AMD X399/sTR4、TRX40/sTRX4、WRX80/sWRX8、TRX50 与 WRX90/sTR5。TRX50 可用普通和部分 PRO 台式工作站 CPU，WRX90 采用 PRO，并须核验主板 CPU 名单。Intel 明列 W790 的四个 Xeon W 家族并排除 Xeon Scalable。W890 的 ARK 分类标题使用 Xeon 6，但产品表和发布资料一起界定其工作站 SKU。[I11 Intel HEDT 插座](https://www.intel.com/content/www/us/en/support/articles/000005592/processors/intel-core-processors.html) · [I16 C422](https://www.intel.com/content/www/us/en/products/sku/126691/intel-c422-chipset/compatible.html) · [I5 W790](https://www.intel.com/content/www/us/en/support/articles/000093600/processors/intel-xeon-processors.html) · [I8 Xeon 600 发布](https://www.intel.com/content/www/us/en/newsroom/news/client-computing/intel-launches-new-intel-xeon-600-processors-for-workstation.html) · [I9 W890](https://www.intel.com/content/www/us/en/products/sku/240124/intel-w890-chipset/compatible.html) · [A3 Threadripper 平台表](https://www.amd.com/en/products/processors/workstations/ryzen-threadripper.html)

## CPU 与主板导入规则

1. **识别 CPU。** 用厂商产品规格建立 `manufacturer`、完整 `model`、厂商编号（如 OPN、sSpec、订购编号）、stepping、市场类别、地区和 `raw_package`。连字符、空格、品牌后缀和数字写法仅用于检索归一化，商用版、散片、盒装、带显卡、F/K/KF、G/GE、XT/X3D 与 PRO 型号保留各自身份。依据厂商 `form_factor` / `vertical_segment` 与封装识别桌面可更换型号。移动、焊接 BGA、服务器、工程样品和嵌入式可另建类别。[I13 Intel ARK](https://www.intel.com/content/www/us/en/ark.html) · [A8 AMD 处理器规格](https://www.amd.com/en/products/specifications/processors.html)
2. **识别主板。** 记录厂商、准确型号与后缀、PCB revision、原始插座/芯片组标识、内存代际和板型。OEM 系统另记品牌、型号、机箱规格、主板料号、区域及厂商固件分支。用主板规格校验硬件字段，用厂商 CPU 支持页核对 BIOS 和 CPU stepping。对修订不明或同名 DDR4/DDR5、Wi-Fi、商用版本冲突的记录保留待核验状态。[B1 ASUS 的 PCB 和 BIOS 字段](https://www.asus.com/supportonly/prime%20b350-plus/helpdesk_cpu/) · [B6 ASUS 的 stepping 例子](https://www.asus.com/me-en/supportonly/p7p55d/helpdesk_cpu/)
3. **规范化平台。** 同时写 `socket_id` 和 `platform_id`，保留原始来源文本。芯片组名按厂商命名空间匹配，保留 Q/W/PRO、A/B 等后缀及不同 SKU。遇到多候选或只有泛称时保留未知值，等待主板及 CPU 官方资料。跨平台硬性排除可以引用电气或芯片组文档。散热扣具、内存类型、RDIMM/UDIMM、VRM/TDP、PCIe 和显卡输出分别校验。[I1 LGA1151 分组](https://www.intel.com/content/www/us/en/support/articles/000025694/processors/intel-core-processors.html) · [I4 散热与 CPU 区分](https://www.intel.com/content/www/us/en/support/articles/000099723/processors.html)
4. **建立兼容边。** 用完整 CPU SKU（必要时加 stepping）与精确主板型号/PCB 或 OEM 整机型号配对。至少保存最早支持 BIOS、生效和移除版本、指定 BIOS 分支或测试版、更新前提和功耗限制。落状态 `supported`、`conditional`、`unsupported` 或 `unknown`。官方明确排除记 `unsupported`，只有同插座、芯片组匹配、名单缺失或手册未列升级承诺时记 `unknown`。按厂商版本顺序解析 BIOS，保留原始值。`supported` 需要精确名单且当前前提已满足。[B1 BIOS 加入与移除](https://www.asus.com/supportonly/prime%20b350-plus/helpdesk_cpu/) · [B3 高功耗散热限制](https://www.asus.com/us/supportonly/m5a99fx_pro_r20/helpdesk_cpu/)
5. **记录可追溯证据。** 每个字段或兼容边保存 `source_url`、页面标题、章节/表行、原始值、文档版本或修订日、检索日期和适用型号。芯片厂产品规格用于 SKU 与封装，芯片组表用于候选范围，板厂或 OEM 的型号列表用于实际支持。来源不完整或冲突时保留原值并标注，独立保存实测与非官方修改结果。OEM 出厂配置、固件限制、厂商锁定、TDP 与升级清单是不同证据字段。Dell OptiPlex 7050 Micro 手册的出厂 CPU 列表不能套用到 Tower 或 SFF。[B2 Dell 整机手册](https://www.dell.com/support/manuals/zh-hk/optiplex-7050-micro/optiplex-7050-desktop-micro-owners-manual/processor-specifications?guid=guid-8ca53ab2-a85d-42d5-9106-5214220306aa&lang=en-us)

## 历史覆盖与待扩充范围

- 芯片组成员是常用代表值，产品页中的家族关系和旧板级样例只覆盖各自声明的范围。LGA1156/1155/1150、X79/X99、AM3+ 和 FM2+ 以厂商 CPU 支持表提供锚点。旧网页重定向或仅剩索引时，优先找同一厂商存档规格、手册、CPU 清单、BIOS 更改记录与精确 PCB 资料，再扩展记录。
- LGA775、LGA1366/X58、AM2/AM2+/AM3、FM1/FM2、其他 Intel C 系列工作站及更早平台需要独立的逐平台证据。本批没有建立这些独立平台行。OEM 仅核验一个整机证据例子，不视为所有配件或整机变体的覆盖。
- 平台来源和规格索引已读取正文。未逐一核验目录列出的所有芯片组 SKU，也未做装机实测。当前状态以资料快照为限。

## 官方来源索引

- `I1` Intel 000025694｜第 8/9 代 Core 需 300 系列，并明确同插座的 6/7 代和旧芯片组双向不支持。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000025694/processors/intel-core-processors.html)
- `I2` Intel 000056574｜LGA1200、400/500 系列、11 代 B460/H410 限制、入门 SKU 例外和固件提示。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000056574/processors.html)
- `I3` Intel 000092149｜第 12/13/14 代、LGA1700、600/700 系列和 BIOS/FW/CSME。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000092149/processors.html)
- `I4` Intel 000099723｜LGA1851 与 LGA1700 的 CPU 插座和芯片组互斥，以及散热器安装孔位。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000099723/processors.html)
- `I5` Intel 000093600｜W790 支持 W-2400/3400/2500/3500，并排除 Xeon Scalable。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000093600/processors/intel-xeon-processors.html)
- `I6` Intel 000099656｜LGA1851/800 系列及 Core Ultra 270K Plus、250K/KF Plus。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000099656/processors.html)
- `I7` Intel 000024298｜Core X 型号清单，LGA2066、X299。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000024298/processors.html)
- `I8` Intel 2026-02-02 工作站发布资料｜Xeon 600 for Workstation 和 W890。 [www.intel.com](https://www.intel.com/content/www/us/en/newsroom/news/client-computing/intel-launches-new-intel-xeon-600-processors-for-workstation.html)
- `I9` Intel ARK W890 兼容产品｜逐 SKU 列出 FCLGA4710，包括 Xeon 698X、636。 [www.intel.com](https://www.intel.com/content/www/us/en/products/sku/240124/intel-w890-chipset/compatible.html)
- `I10` Intel ARK W880 兼容产品｜Core Ultra Series 2，包括 200S Plus SKU，可用于商用主板分类。 [www.intel.com](https://www.intel.com/content/www/us/en/products/sku/241151/intel-w880-chipset/compatible.html)
- `I11` Intel 000005592｜FCLGA2011、FCLGA2011-v3 与 FCLGA2066 及对应 CPU 型号。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000005592/processors/intel-core-processors.html)
- `I12` Intel ARK W790 兼容产品｜型号条目使用 FCLGA4677。 [www.intel.com](https://www.intel.com/content/www/us/en/products/sku/218824/intel-w790-chipset/compatible.html)
- `I13` Intel 产品规格索引｜由此查逐 CPU 封装、市场分类、规格、型号及兼容产品。 [www.intel.com](https://www.intel.com/content/www/us/en/ark.html)
- `I14` Intel 000099798｜Core Ultra 台式机 Series 2、LGA1851 与 800 系列。 [www.intel.com](https://www.intel.com/content/www/us/en/support/articles/000099798/processors.html)
- `I15` Intel 台式芯片组入口｜查单项 chipset 与兼容 CPU。 [www.intel.com](https://www.intel.com/content/www/us/en/products/details/chipsets/desktop-chipsets.html)
- `A1` AMD AM4 芯片组规格与矩阵｜逐系列 CPU、显卡版本、选择性 Beta BIOS 及小型/商业芯片组。 [www.amd.com](https://www.amd.com/en/products/processors/chipsets/am4.html)
- `A2` AMD AM5 芯片组规格｜Ryzen 7000/8000/9000，600/800 系列、商业芯片组及 BIOS 提示。 [www.amd.com](https://www.amd.com/en/products/processors/chipsets/am5.html)
- `A3` AMD Threadripper 产品页｜sTR5 的 TRX50/WRX90 CPU 及内存矩阵，并记录早期 PRO 系列历史。 [www.amd.com](https://www.amd.com/en/products/processors/workstations/ryzen-threadripper.html)
- `A4` AMD X399 平台｜Socket TR4 与第一、二代 Threadripper，注明可能需更新 BIOS。 [www.amd.com](https://www.amd.com/en/products/processors/chipsets/str4.html)
- `A5` AMD Threadripper 3990X 规格｜sTRX4、TRX40、Threadripper 3000。 [www.amd.com](https://www.amd.com/en/support/downloads/drivers.html/processors/ryzen-threadripper/ryzen-threadripper-3000-series/amd-ryzen-threadripper-3990x.html)
- `A6` AMD StoreMI 2.1.0.218 发布说明｜列出 WRX80/sWRX8、TRX40/sTRX4 及 PRO 5000 WX 支持。 [www.amd.com](https://www.amd.com/en/resources/support-articles/release-notes/RN-STOREMI-WIN-2-1-0-218.html)
- `A7` AMD Ryzen AI 5 PRO 440GE 规格｜2026 台式 Gorgon Point SKU，AM5，含明确芯片组清单。 [www.amd.com](https://www.amd.com/en/products/processors/desktops/ryzen-pro/ai-400-series/amd-ryzen-ai-5-pro-440ge.html)
- `A8` AMD 处理器规格索引｜查 CPU socket、OPN、地区及支持芯片组等字段。 [www.amd.com](https://www.amd.com/en/products/specifications/processors.html)
- `B1` ASUS PRIME B350-PLUS CPU Support｜PCB、最低 BIOS 和旧 CPU 从 6042 起移除等注释。 [www.asus.com](https://www.asus.com/supportonly/prime%20b350-plus/helpdesk_cpu/)
- `B2` Dell OptiPlex 7050 Micro 手册的处理器规格｜按具体机型记录出厂 CPU 范围。 [www.dell.com](https://www.dell.com/support/manuals/zh-hk/optiplex-7050-micro/optiplex-7050-desktop-micro-owners-manual/processor-specifications?guid=guid-8ca53ab2-a85d-42d5-9106-5214220306aa&lang=en-us)
- `B3` ASUS M5A99FX PRO R2.0 CPU Support｜AM3+ FX 和部分 AM3 CPU，FX-9590 有特定散热要求。 [www.asus.com](https://www.asus.com/us/supportonly/m5a99fx_pro_r20/helpdesk_cpu/)
- `B5` ASUS P8Z77-V CPU Support｜Sandy Bridge/Ivy Bridge 的板级例证。 [www.asus.com](https://www.asus.com/supportonly/p8z77v/helpdesk_cpu/)
- `B6` ASUS P7P55D CPU Support｜Lynnfield/Clarkdale 的板级例证，部分相同 CPU 名称按 stepping 区分 BIOS。 [www.asus.com](https://www.asus.com/me-en/supportonly/p7p55d/helpdesk_cpu/)
- `B7` ASUS A88X-PRO CPU Support｜FM2+ 和部分 FM2 SKU 的板级例证。 [www.asus.com](https://www.asus.com/latin/supportonly/a88x-pro/helpdesk_cpu/)
- `B8` ASUS Z97-A CPU Support｜i7-5775C 条目验证 BIOS 2401 起，并列完整支持所需显示驱动。 [www.asus.com](https://www.asus.com/supportonly/z97-a/helpdesk_cpu/)
- `B9` ASUS P9X79 CPU Support｜Core i7-3960X C1/C2 条目。 [www.asus.com](https://www.asus.com/supportonly/p9x79/helpdesk_cpu/)
- `B10` ASUS X99-DELUXE CPU Support｜Core i7-5960X R2 等逐型号支持。 [www.asus.com](https://www.asus.com/supportonly/x99-deluxe/helpdesk_cpu/)
- `I16` Intel ARK C422 兼容产品｜列出 Xeon W-2100/2200 SKU 的 FCLGA2066。 [www.intel.com](https://www.intel.com/content/www/us/en/products/sku/126691/intel-c422-chipset/compatible.html)
