# MoonBit IBIS 项目申报书

## 1. 项目名称

MoonBit IBIS：纯 MoonBit ANSI/EIA-656 IBIS（`.ibs`）半导体引脚信号完整性模型编解码、IBISCHK 物理合规审计、非线性 DC 负载线求解与 Bergeron 传输线反射仿真库（模块名 `dimondtree/ibis`）

## 2. 项目简介

MoonBit IBIS（`dimondtree/ibis`）是一个零第三方运行时依赖（仅依赖 `moonbitlang/core`）、零 C FFI 的纯 MoonBit 1.0 Clean-Room 电子设计自动化（EDA）信号完整性（Signal Integrity, SI）核心库，面向 **ANSI/EIA-656 IBIS（I/O Buffer Information Specification）v3.2 / v4.2 / v5.1** 规范，完整实现了零数组分配热路径 Fail-Closed `.ibs` 词法/语法解析器与无损回写器（支持全部 **15 类标准 `Model_type`**、`[Model Selector]` 可编程驱动库、`[Model Spec]` 三工艺角过冲/门限规范、IBIS v4.0+ 拆分 `C_comp_*`、9 档区分大小写 SI 单位前缀 0-ULP 指数折叠、自定义 `[Comment Char]`、`NA` 缺省角与差分输出 `NA` `vdiff`、UTF-8/UTF-16 BOM 与 CRLF、常见工业厂商空格/跨行语法习惯，以及 `[Pullup]`/`[POWER Clamp]` 精确 VCC 相对电压坐标 $V_{\text{table}} = V_{\text{ref}} - V_{\text{out}}$）、**IBISCHK 风格物理合规审计器（`IbisAuditCertificate`）**、**分段线性 I-V 插值与 Brent 括号法非线性 DC 负载线求解器**、**含接收端 ESD 钳位二极管、`[Model Spec]` 过冲违例检查、开漏浮空保护与可选并联端接的无损传输线 Bergeron 格点反射仿真器**、**快照回归比对工具（`diff_ibis`）**，以及**零依赖纯 MoonBit 三联 SVG 仪表盘与单文件离线 HTML 信号完整性审计报告渲染器**。项目全面支持 `js`、`wasm-gc`、`native` 三后端，已在 `moonc >= 1.0.0-rc3` 下通过全部 **48 项**三后端 debug 与 `--release` `--deny-warn` 单元测试且全仓非测试 `.mbt` 零 `unwrap()`/`panic()`/`abort()`/`Err(_) => ()`/`_ => ()` 路径，并经独立 Python 3 + NumPy/SciPy（`scipy.optimize.brentq`、`scipy.interpolate.interp1d`）预言机对 7 份样例交叉验证，DC 工作点、V-t 稳态端点与 342 步 Bergeron 反射波形最大偏差均 **`<= 1.508e-13 V`**，SI 单位换算与三后端浮点漂移均为 **`0.000e+00`**。

## 3. 项目方向、通用性与生态复用价值说明

- **方向**：EDA / 芯片与高速 PCB 信号完整性基础设施 / 科学数值计算 / 工业标准编解码与 CI 质量门禁。
- **通用性抽象与跨场景复用价值（非单一小众脚本）**：IBIS（ANSI/EIA-656）是全球几乎所有芯片原厂（MCU、SoC、FPGA、DDR、SerDes、电源/接口芯片）发布 I/O 电气模型、以及所有高速 PCB 硬件团队开展通道反射与端接筛查的事实通用工业标准，传统商业 SI 工具（HyperLynx、ADS、HSPICE）单席位年费高达上万美元且难以嵌入浏览器或开源 CI。`dimondtree/ibis` 将这一核心能力抽象为一组**零依赖、可跨后端组合复用的基础原语**：
  1. 完整 ANSI/EIA-656 v3.2/v4.2/v5.1 标准编解码与引证检查器（覆盖全部 **15 类 `Model_type`**、`[Model Selector]` 可编程引脚库、`[Model Spec]` 规范限值与拆分 `C_comp_*`）；
  2. 可独立复用的非线性分段线性 I-V 求解与无损传输线 Bergeron 特征行波仿真内核（三 PVT 工艺角过冲/下冲、ESD 钳位电流、`[Model Spec]` 静态过冲违例与 `Vinh`/`Vinl` 回沟裕量）；
  3. 面向 **Wasm-GC 浏览器端免安装在线 SI 计算器**、**Node.js CI 质量门禁**（`js/` CommonJS 导出与零依赖 CLI `tools/ibis.cjs`，`"schema": "moonbit.ibis.v1"`）及 **Native 批处理流水线**的三端同构交付能力，并内置纯 MoonBit SVG/HTML 离线审计报告引擎。
- **生态查重记录（2026-12-28 核查）**：于 **2026-12-28** 对 `mooncakes.io` 全量 **4,936** 个注册包及 GitHub `language:MoonBit` 公开仓库执行概念与同义词全量检索（关键词：`ibis, ibischk, eia-656, signal-integrity, pullup, pulldown, rising-waveform, bergeron`）。检索结果：**`mooncakes.io` 中 IBIS（`.ibs`）/ 半导体 I/O 缓冲器行为模型包数量为 0，GitHub `language:MoonBit` 仓库数量为 0**（检索仅命中 Markdown 解析器对 `pulldown-cmark` 的词法匹配以及片内 SPEF 寄生 RC 分析包 `alicedhaha/moonrcinspect`，见下表对比）。
- **相邻包对比与芯片到板级 EDA 信号完整性生态衔接表**：

| 生态包 / 工具 | 所属 EDA 环节 | 核心输入与算法能力 | 与 `dimondtree/ibis@0.2.2` 的差异与协同衔接方式 |
|---|---|---|---|
| `SongYZZZ/moon-liberty@0.5.0` & `yesuifengliu/sta@0.1.0` | 片内逻辑综合与静态时序分析（STA） | 解析 Liberty `.lib` NLDM 查表单元延迟并做片内路径时序分析 | 面向片内标准单元门级延迟，不建模片外 I/O 引脚非线性 I-V/V-t 与 PCB 传输线反射；与 `dimondtree/ibis` 分别负责片内 STA 与片外 I/O 引脚 SI 签核 |
| `alicedhaha/moonrcinspect@0.2.1` | 片内寄生 RC 网络（SPEF）分析 | 解析 SPEF 寄生电阻/电容网络并评估片内互连延时 | 聚焦片内 RC 互联寄生参数提取与分析，不涉及 ANSI/EIA-656 引脚封装模型与传输线行波反射 |
| `guolei-dev/touchstone@0.2.1` | 高速通道 / 射频 S 参数（`.sNp`） | 解析 Touchstone 多端口频域散射参数与无源性检验 | 在芯片到板级高速互连链路中，`dimondtree/ibis` 提供收发端非线性芯片驱动/接收端模型，与 `guolei-dev/touchstone` 所描述的 PCB 通道模型构成上下游互补 |
| **`dimondtree/ibis@0.2.2`（本项目）** | **芯片引脚 I/O 模型质检与板级 SI 预筛选** | **ANSI/EIA-656 `.ibs` 编解码（含 `[Model Selector]`/`[Model Spec]`）、IBISCHK 物理审计、Brent DC 求解、Bergeron 传输线反射仿真与 SVG/HTML 报告** | **补齐片外半导体引脚建模与高速板级反射评估环节，支持 Wasm-GC / Node / Native 免商业 SPICE 许可运行** |

- **真实落地场景**：（1）半导体原厂 / IP 团队发布 `.ibs` 模型前的自动化 CI 质量门禁（自动拦截 V-t 端点与 I-V 负载线不一致、负阻非单调毛刺、扫描电压覆盖不足、悬空 `[Pin]`/`[Model Selector]` 引用及 `[Model Spec]` 限值倒挂）；（2）高速 PCB 硬件工程师在布局前无需商业 SPICE 许可证，即可在浏览器 Wasm-GC、Node.js 或原生终端中对 3.3V CMOS、1.8V SSTL、1.5V DDR3 可编程驱动库及 Open-Drain I2C/SMBus 链路执行三 PVT 角 Bergeron 过冲/下冲、`[Model Spec]` 过冲违例、ESD 钳位电流与 `Vinh`/`Vinl` 回沟违例（ringback）快速筛查；（3）作为上游 MoonBit 包嵌入国产 Web-EDA 工具或与 `moon-liberty`/`sta`/`touchstone` 组成片内到板级完整 EDA 工具链。

## 4. 预期使用场景（3 个具体端到端案例）

1. **半导体原厂 IBIS 发版 CI 质量门禁（捕获经典 V-t/I-V 端点失配与非单调缺陷）**
   - **解决的问题**：IBIS 模型手工裁剪或 SPICE 抽取配置错误常导致 `[Rising/Falling Waveform]` 稳态起点/终点偏离 `[Pullup]`/`[Pulldown]` DC 负载线，或在 I-V 曲线中残留负阻毛刺，直接造成下游 SI 仿真发散。
   - **真实复现命令与实测结果**：
     - 对合规模型执行 `node tools/ibis.cjs audit examples/cmos33_io.ibs` → 退出码 **`0`**，`certified: true`，`error_count: 0`，12 组波形-工艺角最大 V-t DC 端点残差仅 **`0.0000315%`**（`0.49 uV`）；对含 `[Model Selector]`、`[Model Spec]`、拆分 `C_comp_*` 与 `I/O_open_drain` 的可编程 DDR3 银行模型 `node tools/ibis.cjs audit examples/ddr3_selector.ibs` → 退出码 **`0`**，`certified: true`，3 个模型最大 V-t 残差 **`0.0000701%`**。
     - 对缺陷模型执行 `node tools/ibis.cjs audit examples/defect_vt_mismatch.ibs` → 退出码 **`3`**，`certified: false`，检出 3 项 `VT_ENDPOINT_MISMATCH` 错误（最大端点偏差 **`22.51%`** / `350.0 mV`）；对 `examples/defect_nonmonotonic.ibs` 执行审计 → 退出码 **`3`**，检出 4 项错误（含 `IV_COMBINED_NONMONOTONIC` 与 `IV_SWEEP_COVERAGE`）。
2. **高速 PCB 布局前 1.8V SSTL/DDR 传输线过冲、ESD 钳位电流与端接方案筛查**
   - **解决的问题**：低阻抗高速驱动器（如 `SSTL18_FAST`，`Max` 角输出阻抗约 `9.5 Ω`）直驱未端接 65 Ω PCB 走线时会产生严重过冲、触发接收端 `[POWER Clamp]` 二极管大电流导通甚至回沟违例。
   - **真实复现命令与实测结果**：
     - 未端接筛查：`node tools/ibis.cjs simulate --driver SSTL18_FAST --receiver SSTL18_RX --z0 65 --td-ns 0.8 --bounces 14 --edge rising --corner all examples/sstl18_fast.ibs` → `Max` 角接收端过冲达 **`582.94 mV`**，接收端 ESD 钳位峰值电流达 **`12.71 mA`**。
     - 加入 65 Ω 并联端接至 `Vtt = 0.9 V`：`node tools/ibis.cjs simulate --driver SSTL18_FAST --receiver SSTL18_RX --z0 65 --td-ns 0.8 --bounces 14 --edge rising --corner max --rx-r-term 65 --rx-v-term 0.9 examples/sstl18_fast.ibs` → 接收端过冲降至 **`0.00 mV`**（`< 1e-9 V`）。
3. **跨版本模型回归门禁与零依赖离线可视化报告生成**
   - **解决的问题**：对比模型重构/单位重格式化前后是否存在电气漂移，并向硬件评审输出可离线归档的可视化审计报告。
   - **真实复现命令与实测结果**：
     - 单位不变性比对：`node tools/ibis.cjs diff --v-tol 1e-12 --i-tol 1e-12 examples/cmos33_io.ibs examples/cmos33_io_si_twin.ibs`（后者全部改写为 `mV`/`mA`/`ps`/`kohm`/`mohm`/`fF`/`pH` 并切换 `[Comment Char] !_char`）→ 退出码 **`0`**，`max_iv_delta_a = 0.0`、`max_dc_point_delta_v = 0.0`、`max_vt_delta_v = 0.0`、`max_bergeron_delta_v = 0.0`。
     - 离线工程图与 HTML 报告：`node tools/ibis.cjs render-svg --out si_dashboard.svg --exclusive examples/cmos33_io.ibs` 与 `node tools/ibis.cjs render-html --z0 65 --out si_report.html --exclusive examples/sstl18_fast.ibs`，一键生成纯 MoonBit 渲染的 20.8 KB 三联 SVG 工程图与 22.1 KB 单文件离线 HTML 审计报告。

## 5. 拟实现的核心功能与验证边界

### 5.1 规范内核心范围（In-Spec Core Scope，已全部实现并通过验证）

- **Fail-Closed ANSI/EIA-656 v3.2 / v4.2 / v5.1 编解码器（`types.mbt`、`units.mbt`、`parser.mbt`、`writer.mbt`）**：
  - 完整支持文件头关键字（支持 `[File Name]`/`[File Rev]`/`[Manufacturer]` 同行或跨行）、`[Comment Char]` 动态切换、`[Component]`/`[Manufacturer]`/`[Package]`/`[Pin]`/`[Diff Pin]`（含差分输出 `vdiff = NA` / `tdelay_typ = NA`）、`[Model Selector]` 可编程驱动库、全部 **15 类标准 `Model_type`**（`Input`、`Output`、`I/O`、`3-state`、`Open_drain`、`Open_sink`、`Open_source`、`I/O_open_drain`、`I/O_open_sink`、`I/O_open_source`、`Input_ECL`、`Output_ECL`、`I/O_ECL`、`3-state_ECL`、`Terminator`）、`[Model Spec]`（14 项三工艺角门限与静态/动态过冲规范）、IBIS v4.0+ 拆分 `C_comp_pullup`/`C_comp_pulldown`/`C_comp_power_clamp`/`C_comp_gnd_clamp`、6 类电压/温度参考段、4 类三工艺角 I-V 表、`[Ramp]` 与多组 `[Rising/Falling Waveform]`（含 `R_fixture`/`V_fixture`/`V_fixture_min`/`V_fixture_max`/`C_fixture`/`L_fixture`/`R_dut`/`L_dut`/`C_dut`，兼容等号与空格写法及可选表头行）。
  - 严格 UTF-8（含可选 BOM）与 UTF-16 LE/BE BOM 解码（拒绝非法字节序，绝不静默插入 `U+FFFD`）；基于 UTF-16 `code_unit_at` 的零中间数组分配热路径扫描与 9 档 SI 前缀（`T, G, M, k, m, u, n, p, f`）十进制指数直接折叠实现 0-ULP 单位不变性；兼容大小写合法物理单位词（`V`/`v`/`volts`、`A`/`a`/`amps`、`ohm`/`ohms` 等）同时严格拒绝大写 `K`、错误物理量纲、未知关键字、缺失 `[End]`、非单调时间/电压轴及未定义 `[Pin]`/`[Model Selector]` 引用。
  - `format_ibis` 实现规范无损回写（`parse_ibis(format_ibis(file)) == Ok(file)`）。
- **非线性 DC 求解器与 Bergeron 传输线仿真器（`solver.mbt`、`bergeron.mbt`）**：
  - 严格遵循 ANSI/EIA-656 VCC 相对坐标系（`eval_pullup_current` 与 `eval_power_clamp_current` 采用 $V_{\text{table}} = V_{\text{ref}} - V_{\text{out}}$）与流入引脚为正的电流符号约定；兼容升序与降序 I-V 表格。
  - 自动扩界 Brent 括号法（`solve_dc_operating_point`、`solve_waveform_dc_endpoint`、`solve_driver_receiver_dc`）求解精度达 `1e-13 V`，严格拦截 `NaN`/`Inf` 非法参数与非有限残差。
  - `simulate_bergeron` / `simulate_bergeron_all_corners` 求解三工艺角入射/反射行波、过冲、下冲、ESD 钳位峰值电流、稳定时间、基于 `[Model Spec]` 的 `spec_overshoot_high/low_violation` 规范违例判定、`Vinh`/`Vinl` 回沟裕量，并对未接外部上拉/下拉端接的 Open-Drain/Open-Source 驱动严格 Fail-Closed 拦截（杜绝浮空节点伪解）。
- **IBISCHK 风格物理审计、快照比对与离线可视化（`audit.mbt`、`svg.mbt`、`fixtures.mbt`）**：
  - `audit_ibis` 输出 `IbisAuditCertificate`（`[Pin]`/`[Diff Pin]`/`[Model Selector]` 引用完整性、`[Model Spec]` 限值顺序检查、I-V 扫描范围与单调性、组合曲线负阻检测、钳位零点与无源性、黄金 V-t/I-V DC 端点一致性、`[Ramp]` 斜率交叉检查及防空洞保护）；`diff_ibis` 执行跨版本回归门禁（含开漏驱动自动上拉端接比对）；`render_si_svg` 与 `render_html_report` 零依赖输出 XML 安全转义 SVG 与离线 HTML。
- **已验证测试与独立预言机指标（详见 `VALIDATION.md`）**：
  - **三后端单元测试（debug + `--release`）**：`moonc v1.0.0-rc3`（`tools/check-moonc-version.py` 强制 `>= 1.0.0-rc3`）、`moon fmt --check`、冻结 `pkg.generated.mbti`（`rc3` 标准首行）、全仓非测试 `.mbt` 零 `unwrap()`/`panic()`/`abort()`/`Err(_) => ()`/`_ => ()`；**48 项** MoonBit 测试（含 40 项黑盒编解码/求解器/审计/边界与一致性测试、3 项白盒数学不变式测试与 5 项 `README.mbt.md` 可执行文档测试）在 `js` / `wasm-gc` / `native` 三后端 debug 与 `--release` 双模式 `--deny-warn` 全绿通过。
  - **独立 Python 3 + NumPy/SciPy 预言机（`verification/verify_oracle.py`）**：SI 单位与自定义注释符不变性误差 **`0.000e+00`**；30 组 DC 负载线求解对照 `scipy.optimize.brentq` 最大误差 **`1.101e-13 V`** / **`4.025e-16 A`**；7 份样例 78 组 V-t 稳态端点最大误差 **`1.508e-13 V`**；24 组 342 步 Bergeron 行波反射最大误差 **`4.986e-14 V`** / **`3.504e-16 A`**；`cmd/audit_suite` 7 份样例三后端交叉漂移 **`0.000e+00`**。
  - **工程与消费者门禁**：`.moonignore` + `moon package --list` + `tools/ci-package.py` 验证真包（`dimondtree-ibis-0.2.2.zip`，0 个离线 Python/`verification/` 文件泄露）、OSI Apache-2.0 `LICENSE` SHA-256 并拒绝 **11 项对抗变异包**（含 `leaked-verification` 与 `leaked-python`）；`tools/ci-consumers.py` 通过 **32 项** `tools/ibis.cjs` 真实子进程契约测试（含 `--stdin`、`--out --exclusive`、UTF-8/UTF-16 BOM、确定性退出码 `0`/`2`/`3`、开漏浮空与半端接 Fail-Closed 拦截、`ddr3_selector.ibs` 检验、非 ASCII 含空格路径与跨目录调用）；`tools/ci-public-consumer.py` 在隔离 `moon work` 工作区三后端实跑 `examples/public_consumer` 输出完全一致；4 个可运行示例位于 `cmd/main`、`cmd/audit_suite`、`cmd/render_svg`、`cmd/render_html`。
  - **Release 端到端实测耗时（`tools/bench_perf.py` 运行 `cmd/audit_suite` 全量 7 份样例，5 次中位数，`moonc v1.0.0-rc3`）**：Native **`38.61 ms`**、Wasm-GC **`104.43 ms`**、JS **`198.42 ms`**。

### 5.2 规范外非目标边界（Out-of-Spec Non-Goals）

为确保核心规范目标清晰无矛盾，以下独立外部扩展或应用层明确位于本项目范围之外（解析器遇到未支持的扩展关键字如 `[Algorithmic Model]`、`[External Circuit]` 时严格 Fail-Closed 返回带行号的 `UnsupportedKeyword` 错误，绝不静默忽略）：
- **IBIS-AMI（`[Algorithmic Model]`）编译态 C/C++ DLL/SO SerDes 均衡器插件加载与统计眼图仿真**（属跨语言二进制插件扩展）；
- **SPICE / VHDL-AMS 外部电路网表协同仿真（`[External Circuit]` / `[External Model]`）**；
- **频变有损传输线（趋肤效应/介质损耗）S 参数卷积与三维全波电磁场提取**（可与 `guolei-dev/touchstone` 在上层链路集成）；
- **桌面 GUI 原理图编辑器或商业 EDA 工具专有工程格式转换**。

## 6. 项目原创性说明

本项目 100% 为纯 MoonBit Clean-Room 原创工程实现：全部 `.ibs` 解析与回写代码、0-ULP SI 单位折叠器、VCC 相对 I-V 求值与 Brent 求解器、非线性 Bergeron 传输线反射仿真器、IBISCHK 风格物理审计器、快照比对工具、SVG/HTML 渲染器、`js/` 导出层、`tools/ibis.cjs` CLI、7 份 `examples/*.ibs` 数学合成样例文件以及全套测试与 SciPy 验证脚本均为本项目独立编写，未拷贝或改写 IBISCHK 或任何第三方商业/开源解析器源码或芯片厂商私有 `.ibs` 文件。

## 7. 依赖与参考项目说明

- **运行时依赖**：零第三方运行时依赖（仅依赖 MoonBit 标准库 `moonbitlang/core/math` 与 `moonbitlang/core/string`），零 C FFI。
- **规范与测试数据三级溯源（详见 `SOURCES.md` 与 `NOTICE`）**：
  - **技术标准与经典算法（Tier 3 公开标准/数学算法）**：依据 IBIS Open Forum 公开的 ANSI/EIA-656 v3.2/v4.2/v5.1 规范文档、R. P. Brent (1973) 无导数括号求根算法与 L. Bergeron (1949) 传输线特征行波法独立实现。
  - **全部样例模型（Tier 1 原创合成，Apache-2.0）**：`examples/cmos33_io.ibs`、`examples/cmos33_io_si_twin.ibs`、`examples/sstl18_fast.ibs`、`examples/i2c_opendrain.ibs`、`examples/ddr3_selector.ibs`、`examples/defect_vt_mismatch.ibs`、`examples/defect_nonmonotonic.ibs` 均由第一性原理晶体管/二极管解析模型数学合成，不含任何第三方受版权保护的芯片原厂模型。
- **离线对照工具**：`verification/verify_oracle.py` 仅在本地开发与 CI 阶段作为独立离线验证脚本调用 Python 3 + NumPy/SciPy，未链接、未拷贝且经 `.moonignore` 与 `tools/verify-package.py` 机械强制隔离，绝不随 MoonBit 包分发。
- **本项目许可证**：`Apache-2.0`（根目录 `LICENSE` 通过自动化脚本逐字节安装 OSI 官方 11,358 字节 LF 原文，SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`，已在 `.gitattributes` 锁定 LF 并纳入 CI 与打包门禁强校验）。

## 8. GitHub 仓库、Mooncakes 包与提交记录

- **GitHub 仓库**：`https://github.com/dimondtree/moonbit-ibis`
- **Mooncakes.io 已实发上线**：`dimondtree/ibis@0.2.2` 已正式发布且文档构建成功（`https://mooncakes.io/docs/dimondtree/ibis`，`HTTP 200`，`build_status: success`，支持直接执行 `moon add dimondtree/ibis@0.2.2` 安装；`.moonignore` 已彻底隔离离线 Python 验证脚本、`verification/` 与嵌套示例，`v0.1.0`/`v0.2.0`/`v0.2.1`/`v0.2.2` 发布历史完整留档）；本地与 CI 均通过 `moon package --list`、`tools/verify-package.py` 与 `tools/ci-package.py` 11 项对抗变异归档检验。
- **Git 提交记录与绿灯 CI**：`main` 分支按模块与验证里程碑规范提交 **20 个清晰原子提交**（无单次巨型转储、无构建产物污染），配套 12 步 GitHub Actions 工作流（`.github/workflows/ci.yml`）覆盖 `moonc >= 1.0.0-rc3` 版本下限、格式、冻结 `.mbti`、三后端 debug + `--release` 测试与 Release 构建、11 变异打包门禁、32 项 CLI 契约、独立 `examples/public_consumer` 三后端验证及 SciPy 独立预言机交叉验证，已在 `moonc v1.0.0-rc3` 上全步绿灯通过（GitHub Actions **Run `52773415801`**：`https://github.com/dimondtree/moonbit-ibis/actions/runs/52773415801`）。
