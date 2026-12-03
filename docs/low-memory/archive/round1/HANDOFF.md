# Darner 低内存设备第一轮交接

## 版本与交付

上游为 [TrustNo1/Darner](https://codefloe.com/TrustNo1/Darner)。首轮冻结和验收时，源码改动及审查材料均保存在本地。首次读取 `main` 为 `a5944af`，重放和最终测试的基线为 `68cb7c85677733919455b75e8c8ea06821ea3177`。该对照的集成分支为 `perf/low-memory-round1`，提交为 `48462cedd2d9c1f7d26aa758cebb784ab62d2efe`。截至本轮冻结交付时，对上游的推送、开单、评论及远程 PR 均为零。此份副本用于 `darner-lite` 的公开审查。

五个独立评审分支各自只比同一基线多一个提交，任取一项即可构建；集成分支顺序包含全部五项。下表左列的提交用于独立 PR，右列是同一修改在集成历史中的提交。

| 改动与英文 PR 草稿 | 独立分支后缀 `perf/review-…` | 独立提交 | 集成提交 |
| --- | --- | --- | --- |
| [危急提交量回收预建缓冲](pr/ahead.md) | ahead | `5c83ced` | `2fa5d70` |
| [按所在池的空块上限预建纹理堆](pr/parked.md) | parked | `53a4502` | `746bbdc` |
| [同地址 RT 结构替换复用扫描槽](pr/rt-sweep.md) | rt-sweep | `8a4a6d3` | `978ddc0` |
| [Shader 缓存键分段计算](pr/shader-key.md) | shader-key | `ded69e9` | `b0f322c` |
| [恢复持续渲染期间的内存放置日志](pr/placement.md) | placement | `01b1e32` | `48462ce` |

[完整 diff](patches/round1.diff) 涉及 7 个 Rust 文件。另附 [完整提交与分支映射](patches/commits.tsv)、每项的 `.patch` 和 [增量 Git bundle](patches/round1.bundle)。bundle 已用 Git 验证，5 个独立补丁与整体 diff 均在固定基线通过 `git apply --check`。bundle 可精确恢复提交 ID；直接应用文本补丁可审查同样的改动。测试、说明和实机工具放在评审包内，未混入引擎补丁。

测试期间上游继续前进。另已获取 `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc`，在本地分支 `perf/low-memory-round1-962e4b2` 重放为 `73c2124c0106292b0267b76ccdbb097597665255`。五个独立补丁和总 diff 都可直接应用到这个新基线，`git range-diff` 确认五项补丁内容一致。下方完整 Release、工作区和 CPU A/B 数字均来自冻结版本；新基线复跑五类探针，并通过 Windows 目标全工作区、全特性 Clippy。[上游变更复核](UPSTREAM-DELTA.md)。[新基线 diff](patches/round1-962e4b2.diff) · [新基线 Git bundle](patches/round1-962e4b2.bundle) · [独立应用与提交对照](checks/latest-962e4b2-apply.log)

[内存流向图、指标口径与路线图](MEMORY-AUDIT.md) · [缓冲池生命周期](BUFFER-AUDIT.md) · [纹理、Shader 和 PSO 缓存](CACHE-AUDIT.md)

## 已验证的变化

以下数字来自相同输入下的新基线、对应独立提交与集成提交。使用实际源码及合成输入；测试替身的范围和命令记在每份日志与探针开头。MiB 按 1,048,576 字节换算。

| 问题与修改入口 | 上游表现 | 修复后 | 数字的含义 |
| --- | --- | --- | --- |
| `ahead.rs::fill` 满池早退发生在危急提交量检查之前，未满时也只暂停补充。新增 `trim_on_critical` 先移出未交付资源，再在锁外析构。 | shared 与 card 各 512 槽时仍持有 64 MiB；显式各 4,096 槽时持有 512 MiB。 | 两组在持续危急期间均降为 0，已借出的句柄仍存活，恢复后重新补充。 | 两种池的 64 KiB 资源描述大小之和。512 MiB 只对显式的大槽数成立。不能换算成同等 RAM/VRAM 双重降幅。[实跑](checks/ahead-isolated.log) |
| `pool.rs::Pool::short_ahead` 按 Local 池允许预建的数量决策，忽略 parked 共享池自身已经生效的保留上限。 | 8 次压力循环重复建 8 个 64 MiB 堆。4、6、8 GiB Local 各自的 16 批并发工作负载均重复建 16 个。 | 相应额外建设次数均为 0。现有活动块继续分配，整块需求仍可满足，解除压力后恢复预建。 | 并发组给定 16 GiB 物理内存、2.5 GiB 空闲、独立的 7 GiB shared 预算，每种预算下 8 线程共 4,096 次申请。每档各少 1 GiB **累计申请**，单池每次避免一个 64 MiB 空堆。[实跑](checks/parked-isolated.log) |
| `memory.rs::Memory::land/look_again` 在同地址更替结构时反复加入 sweep 表。 | 两个活跃地址，65,536 轮替换输入，65,537 个登记项，末次 sweep 读取 513 次 header。 | 2 项，读取 1 次。消失后再使用同地址正常。 | 扫描项有效载荷从 524,296 字节到 16 字节；含容器预留容量的峰值另计。合成输入模拟宿主读和页放置。[实跑](checks/rt-sweep-isolated.log) |
| `shader_cache.rs::cached` 为键拼接 32 字节设置指纹及容器。 | 1 MiB 容器一次 miss 临时分配 1,048,608 字节。128 次 hit 再累计分配 134,221,824 字节。 | 两组中这个大小的分配次数均为 0；miss 翻译器收到原始 slice；旧 key 与条目仍可命中。 | 计指定大小的临时分配，未计实际编译耗时或进程峰值。[实跑](checks/shader-key-isolated.log) |
| `host.rs::Meter::frame → residency.rs::placement_line` 每秒把上次报告时间推到当前，稳定渲染时五秒条件无法满足。 | 以一秒间隔连续检查 12 秒，该段没有 placement 报告。 | 5 s 与 10 s 各触发一次，长空档后只触发一次；开关或所有权条件决定是否查询 DXGI 与写日志。 | 直接执行实际节流逻辑，未测驱动调用耗时。[实跑](checks/placement-isolated.log) |

独立 Shader 补丁另有实测 CPU 对照。Linux EPYC 上固定同一逻辑 CPU，1 MiB 合成容器，24 对 AB/BA 交错批次，每批 512 次暖缓存查找。每次命中的线程 CPU 时间中位数由 223.447 降至 191.237 微秒。逐对计算的降幅中位数为 13.467%，四分位区间 8.887%–17.535%；24 对中有 3 对变慢。可据此评价这条查找路径，不能推算游戏 FPS。[48 批原始记录](checks/shader-cache-cpu.csv) · [编译与运行设置](checks/shader-cache-cpu.log)

**3–7 FPS 的原因仍待实机定位。** 没有原故障场景的 GPU 时间线和对照测量。显存、进程内存峰值变化、基础 FPS、1%/0.1% low、P99、PCIe 分页、画面正确性与长稳收益均无实机数据。以上计数针对不同路径，不应相加或作为整机峰值百分比。

另有一项已复现、未纳入发布补丁的 RT fault 页准入缺陷：达到配置上限时，新的 fault 页不能通过现有路径替换已过保护期的旧页。两槽和 16 槽各经历 1,000 个虚拟帧，下一页的映射尝试始终为零。改动此边界前，需要证明 GPU 页目录写入可见及在途读取与旧 arena 页复用的顺序。详见 [专项风险分析](rt-fault-findings.md)、[RT 故障记录](checks/rt-fault-capacity.log) 和 [架构审计](MEMORY-AUDIT.md)。

## 构建与测试记录

环境为 Debian 13.7 x86-64，Rust/Cargo 1.98.1，目标 `x86_64-pc-windows-msvc`。云机没有 R9000P 显卡；机器和交叉构建工具版本见 [环境记录](checks/cloud-build-environment.txt)。[检查输出](checks/) 保留通过和失败两类结果。

| 检查 | 结果与边界 |
| --- | --- |
| Windows x64 两种 Clippy | 集成分支在 `--workspace --all-targets --locked -- -D warnings` 及增加 `--all-features` 的配置均通过。[默认](checks/integrated-48462ce-win64-clippy.log) · [全特性](checks/integrated-48462ce-win64-clippy-all-features.log) |
| Windows 格式的关键回归 | 交叉编译的 PE64 在 Wine 10 上运行，五项各自的核心回归 5/5 通过。独立问题还按基线、各自独立提交和集成提交跑了上表的源代码探针。[运行记录](checks/integrated-48462ce-win64-regressions.log) |
| 长时间虚拟压力、失败恢复、释放次序 | 基线和集成各 2/2。每版 10,000 次需求侧分配失败/恢复、30,000 次区段归还，驱动时钟推进 27.778 小时。40,000 个乱序 UAV 批次按注入的完成序号处理，无提前或二次释放。2,500 ms 休整规则和 GPU Fence 是两个独立条件。这项验证使用合成时钟和完成序号。[源码复现](pool-lifetime-probe.py) · [实跑](checks/pool-lifetime.log) |
| Linux 宿主测试 | 可移植子集 5 个包共 160 通过、8 ignored。完整 `cargo test --workspace --locked` 在上游和候选均因 Windows 依赖等问题失败，其中两版都报告了 `darner-game/src/prompts/playstation.rs` 的 tracing 依赖错误。[基线](checks/baseline-68cb7c8-linux-workspace.log) · [候选](checks/integrated-48462ce-linux-workspace.log) · [可移植子集](checks/integrated-48462ce-linux-portable.log) |
| 资产策略、补丁、PowerShell | 集成全树 540 files ok，逐项 staged 内容均通过，`git diff --check` 通过。PowerShell 7 在 Linux 上从真实上游和本地 bundle 恢复了准确的两个 SHA；另以替身验证命令分发、失败传播，以及采样、行缺失检测和统计逻辑。[资产](checks/asset-policy.log) · [逐补丁](checks/per-patch-policy.log) · [恢复](checks/windows-source-prepare.log) · [采样工具](checks/r9000p-analysis.log) |
| Windows x64 Release | 使用独立输出目录在云端交叉编译，两版的锁定 Release 和 fat LTO 均成功。两份 PE64 在 Wine 上执行 `--version`、`--help` 均退出 0。可执行文件字节数、SHA-256 和日志见[构建记录](checks/BUILD.md)。 |
| Windows 目标完整测试 | 两版均编译并链接全部测试程序，Wine 完整测试均以 Cargo 101 退出。8 个失败 target 和实际报出的 102 个失败测试名相同。[逐目标对照](checks/win64-workspace-comparison.txt)。缺少 GPU/WARP、未实现的 COM 函数、限时 300 秒的穷举用例及上游 #187 的 wave32 断言都影响结果。部分测试进程提前退出，原生 Windows 仍须重跑。[基线明细](checks/baseline-68cb7c8-win64-workspace.log) · [候选明细](checks/integrated-48462ce-win64-workspace.log) |
| 直接相关的 Windows 模块 | 针对 ahead、pool、memory、residency、shader cache 和 pipeline 的 Windows PE 模块测试合计 113 项通过、3 项标记 ignored，包含五项核心回归。[模块日志](checks/integrated-48462ce-win64-related-modules.log) · [ahead 单独核对](checks/integrated-48462ce-win64-ahead-module.log) |
[构建记录与实际 Cargo 命令](checks/BUILD.md)

## 恢复与复现

在 Windows x64 Native Tools PowerShell 中安装工作区所需的 Rust 工具链、MSVC C++ 工具及 Windows SDK。在解压后的评审包运行：

```powershell
.\r9000p\Build-Round1.ps1 -Out D:\DarnerRound1 -Gates
.\r9000p\Test-Analysis.ps1
```

脚本读取固定上游 SHA 和包内 bundle，生成独立的 `baseline`、`candidate` worktree，分别构建 Release。两份可执行文件在各自的 `target\release\darner.exe`。`-Change parked` 等参数可构建单项候选，`-PrepareOnly` 可仅恢复源码。`-Change all-962e4b2` 选择第二组基线和集成。脚本为基线和候选分别指定构建输出目录，并在各项结束后恢复调用方环境。单独回退时直接运行本次冻结的基线程序，或者在自己的集成分支 `git revert` 表中对应集成提交。

无游戏的云端探针可以在已安装 Rust 1.98.1、Python 3、Cargo 的 Linux 主机上重跑。进入评审包根目录，将两个参数替换成上一步的 checkout。脚本使用临时目录。Shader 探针首次构建需能取得 Cargo 依赖。

```bash
python3 ahead-probe.py /path/to/baseline
python3 ahead-probe.py /path/to/candidate --fixed
python3 parked-pool-probe.py /path/to/baseline /path/to/candidate
python3 pool-lifetime-probe.py /path/to/baseline /path/to/candidate
python3 packed-sweep-probe.py /path/to/baseline
python3 packed-sweep-probe.py /path/to/candidate --fixed
python3 shader-cache-probe.py /path/to/baseline
python3 shader-cache-probe.py /path/to/candidate
python3 shader-cache-cpu.py /path/to/baseline /path/to/candidate --csv /tmp/darner-shader-cpu.csv
python3 placement-probe.py /path/to/baseline
python3 placement-probe.py /path/to/candidate --fixed
python3 rt-fault-probe.py /path/to/baseline /path/to/candidate
```

Windows 自带 GPU 的开发机器还可以用上游的合成场景分别测试实际内存回收、正确字节及资源重新增长。每项单独启动测试进程。涉及 adapter 的路径若因无可用设备提前返回，须记为跳过。

```powershell
cargo test --release --locked -p darner-gpu --lib memory_bench_steady_state -- --ignored --nocapture
cargo test --release --locked -p darner-gpu --lib memory_bench_pressure_lets_idle_go -- --ignored --nocapture
cargo test --release --locked -p darner-gpu --lib memory_bench_reclaims_and_regrows_with_correct_bytes -- --ignored --nocapture
```

[实机采样和比较命令](r9000p/README.md) 要求显式选择原场景的 Console 档、DLSS 和画幅，关闭插帧后测基础帧。在同一存档、场景、驱动、页文件和电源模式下交替测试基线和候选，分开记录冷启动与暖缓存。先跑原生 WDDM 预算，后跑显式 cap。6 GiB 物理卡上的 8 GiB cap 不能增加驱动预算或显存。可执行文件、测试资产、日志及缓存留在使用者机器的仓库外。

## 风险和下一次决策

- 危急状态下释放库存会把部分创建成本推迟到恢复阶段，需在场景切换和连续 OOM 恢复时核对补充次数、P99 和首帧等待。已发出的资源不属于 ahead 空闲向量。检查实现与虚拟测试未发现历史所述的 critical 期间失败闸门被重置。
- parked 堆仅限制猜测性扩容，压力检查前已开始的并发创建可完成并在随后清理。目标卡与高显存卡都应检查从压力区返回后的纹理到达时间。
- RT 扫描修复要求按旧长度正确扣除页所有者。合成检查涵盖替换、消失和重用；真实几何、硬件 RT 开关和长时间流式加载的画面需复验。
- Shader 变更保留当前上游的 key 输入、指纹和版本，磁盘失败仍走原有错误路径。大容器频繁命中时才会明显改变临时分配量。上游自身 #187 可能使更旧版本的缓存失效，A/B 首轮需控制缓存状态。
- placement 日志的取样恢复后每约五秒可能增加一对 DXGI 查询与一次日志行。禁用或没有所需活跃类别时跳过查询。CPU、GPU 时间和长时分页的因果归属依赖同机对照。
- 尚无足够实机证据支持移除同步点、回收在途资源或改变画质。下一位开发者优先取得原故障场景的帧 CSV、进程/system commit 和 DxgKrnl 事件，按 [路线图](MEMORY-AUDIT.md) 选择第二轮问题，并以实际同条件对照更新英文 PR 草稿。
