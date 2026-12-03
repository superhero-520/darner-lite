# R9000P 实机对照实验

这套脚本调用 Darner Release 的 `play` 和 `DARNER_BENCH_CSV`，另用 Windows `GetPerformanceInfo` 每两秒读取一次全系统提交量及提交上限，同时读取该 Darner 进程的工作集和 Private Bytes。采样只写本机。测试人员自行在正常运行窗口观察黑块、闪烁、纹理延迟、缺失和崩溃，记录时间及场景。

## 准备两个可执行文件

在 Windows x64 安装 Rust、Visual Studio Build Tools 的 Desktop development with C++ 和 Windows SDK。打开 x64 Native Tools 环境中的 PowerShell，在本交付包的 `r9000p` 目录执行下列命令。脚本将上游冻结在 `68cb7c85677733919455b75e8c8ea06821ea3177`，从交付的 Git bundle 恢复候选提交，用相同工具链、特性和 Release 配置各自构建，并运行 Windows 测试、Clippy 和资产策略检查。

```powershell
.\Build-Round1.ps1 -Out D:\DarnerRound1 -Gates
$base = 'D:\DarnerRound1\baseline'
$candidate = 'D:\DarnerRound1\candidate'
git -C $base rev-parse HEAD
git -C $candidate rev-parse HEAD
```

默认候选版本包含五项修复。单项归因时用新的输出目录及 `-Change ahead`、`parked`、`rt-sweep`、`shader-key` 或 `placement` 分别构建，每个单项均从同一冻结基线出发。两个工作树各有 `target\release\darner.exe`。

### 在较新上游重建整个补丁组

要在上游 `962e4b2` 上验证五项改动的兼容性，请从本交付包的 `r9000p` 目录运行下面的命令。这个选择使用 `patches/round1-962e4b2.bundle`。脚本在新目录创建独立的基线与候选 worktree，原生构建时分别将 `CARGO_TARGET_DIR` 指向各自的 `target`，运行同一组 Windows 检查。请使用上游锁定的 Rust 1.98.1 与 Windows x64 MSVC 工具链。带 `-Gates` 时，脚本会运行 `cargo test --workspace --locked --no-fail-fast`，继续收集后续测试目标的结果。

```powershell
.\Build-Round1.ps1 -Out D:\DarnerRound1-962e4b2 -Change all-962e4b2 -Gates
$base = 'D:\DarnerRound1-962e4b2\baseline'
$candidate = 'D:\DarnerRound1-962e4b2\candidate'
git -C $base rev-parse HEAD       # 962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc
git -C $candidate rev-parse HEAD  # 73c2124c0106292b0267b76ccdbb097597665255
```

保留这组 `$base`、`$candidate` 变量即可执行下节的采集和对比命令。比较两组集成时，每组分别使用新的 `TestHome`、日志目录和等价的冷/热缓存起点。原始五个单项的归因实验继续使用 `68cb7c8` 基线和对应的 `-Change` 名称。仅验证源码恢复时，使用另一个新输出目录并将 `-Gates` 换为 `-PrepareOnly`。

`Measure-Darner.ps1` 要求明确选择和原故障相同的 `-Console`（`series-s` 或 `series-x`）和 `-Dlss`。`-SeriesXResolution`、`-RayTracing`、`-TextureQuality`、`-FpsCap` 用于对齐两侧原机设置。下方示例选用 `series-s` 和 `off`，其输出为 1920×1080，场景为 Series S 的原始 1280×720，沿用游戏自己的上采样。使用 DLSS 的实验请先在本机准备运行库。在 Series X 配置里 `--res 1080to1440` 指 1080p 场景、1440p 输出。比较本轮补丁时两边使用同一配置。若原故障来自其他渲染路径，还须按当时的画幅、RT 和上采样设置单独复测。

## 采集

连接交流电，固定显卡模式、驱动、电源方案和页文件设置，关闭屏幕录制、驱动强制插帧及其他帧率覆盖。准备自有合法测试副本。脚本接受本地 EXE 路径，游戏与运行数据均放在源码库外。以下示例在包含本工具的目录执行。

```powershell
$common = @{
    GameExe = 'D:\Games\MyDump\game_scarlett_master.exe'
    Scene = 'checkpoint-city-camera-A'; Seconds = 180; Warmup = 30
    Console = 'series-s'; Dlss = 'off'; TextureQuality = 'full'; RayTracing = 'default'
}
.\Measure-Darner.ps1 @common -Darner "$base\target\release\darner.exe" -TestHome D:\DarnerBench\base-work -Out D:\DarnerBench\base-01
.\Measure-Darner.ps1 @common -Darner "$candidate\target\release\darner.exe" -TestHome D:\DarnerBench\patch-work -Out D:\DarnerBench\patch-01
.\Compare-Darner.ps1 -Baseline D:\DarnerBench\base-01 -Candidate D:\DarnerBench\patch-01 | Format-Table -AutoSize
.\Compare-Darner.ps1 D:\DarnerBench\base-01 D:\DarnerBench\patch-01 | Export-Csv -NoTypeInformation D:\DarnerBench\pair-01.csv
```

脚本读取启动日志的有效画质、同步 Present 和插帧开关，同时从交换链创建/调整日志核对采样窗口的输出画幅。若日志缺少尺寸，可核对实际画幅后传 `-ObservedOutput 1920x1080`。`run.json` 记录画幅及来源。A/B 会比对这些值。两边劣化画质会改变要研究的故障，因此应先复现原设置并保持一致。每次启动有独立的 F1 设置和日志目录。每个 `TestHome` 下的 `data` 和 `cache` 在相同版本的重复运行间复用。先在两个 `TestHome` 准备相同的合法本地测试存档和相同的初始缓存状态。单独记录冷启动；热缓存对照先给两个版本相同的暖机路线，丢弃训练轮。避免并行运行两个版本。在同一存档位置、视角、天气下按提示切回控制台回车，在预热期内将焦点切回游戏。测量同一镜头或重复相同路线，窗口结束后再运行几帧，正常退出。脚本不终止游戏进程。建议至少做三对，各对交替 A/B 与 B/A，按配对差及各次离散程度判断收益；固定机位和较重移动场景分开统计。

默认 `-BudgetMiB 0` 使用 Darner 自动预算。将相同的 `-BudgetMiB 4096`、`6144` 或 `8192` 同时用于对照两侧，可测试引擎预算上限。实际预算仍受 WDDM 限制，显式上限还会选择 Darner 的手动预算路径。6 GB 实卡调到 8192 不能代表 8 GB 卡。真实 4 GB 和 8 GB 设备需分别运行。16 GB 设备先测干净桌面，再在相同已知后台负载下重复，用 `memory.csv` 的实际提交压力核对两侧环境。长跑可传 `-Seconds 3600` 或更长。

## 读数与局限

- `frames.csv` 是引擎原始数字计数。同步 Present、关闭插帧，`frame_ms` 是引擎主机端本帧与前一帧的间隔。`rendered_fps` 为采样窗内的渲染 Present 数除以窗口秒数。P50/P95/P99/P99.9 对完全位于窗口内的单帧间隔取最近秩，1% Low 和 0.1% Low 分别为 `1000 / P99` 和 `1000 / P99.9`。0.1% 尾部需要足够帧数，3–7 FPS 时应延长采样并报告 `n_intervals`。屏幕显示帧率和真实 GPU 执行时间需要分别解读。
- `peak_vram_used_mb` 和 `peak_shared_used_mb` 对应 DXGI Local 与 Non-Local 的进程使用量，预算取对应样本最小值，单位均为十进制 MB。分析仅取年龄不超过 2 秒的缓存读数，空字段代表该计数没有可用读数。`n_dxgi_fresh_rows` 数的是带新鲜读数的行，同一读数可被多行复用。留存原始 `vram_age_ms`。这些值支持判断预算压力，无法单独证明迁移、驻留与分页的因果关系。需要时用 Windows Performance Recorder 的 GPU Activity / Video Memory 与 Windows Performance Analyzer 或 GPUView 对照实际迁移、队列和帧尖峰。
- `peak_*_bytes` 和 `peak_system_commit_pct` 为 2 秒采样最大值，短暂峰值可能漏采；`memory.csv` 可看停止出帧期间的变化。`staging_mb` 和 `host_tex_copies_mb` 来自引擎跟踪的资源类别。`sum_waited_card_ms` 是各线程 Fence 等待之和；`sum_card_lists_ms` 是延迟回收的硬件时间戳；`sum_copies_mb`、`sum_copyback_mb`、`sum_tex_uploaded_mb` 的口径由 `crates/darner-gpu/src/bench.rs` 列说明定义。多线程区间存在重叠，不宜相加当作单帧总耗时。`alloc_failed` 等预留空列不能当作零次 OOM。崩溃、缺图、OOM 应保留为失败样本。
- 每次输出包含 `run.json`（Darner EXE SHA-256、系统可见显卡及驱动、日志可读时的实际 D3D12 适配器、时间窗、退出码）、`frames.csv`、`memory.csv`。Darner 自身日志在屏幕打印的 `TestHome\sessions\...\logs`。若进程提前退出、窗口未覆盖、CSV 丢行或 Present 被拒绝/遮挡，对照工具拒绝出正常对比。原始材料留在本机以便追踪失败；核对存档、路线与缓存状态仍需测试人员记录。上游现有 `scripts/bench.ps1` 也可用于独立的诊断构建场景；它有自己的设置、菜单驱动和采样开销。

## 验证工具

```powershell
.\Test-Analysis.ps1
```

该测试使用合成时间窗、显存读数、系统提交量及缺行输入，覆盖百分位、低帧率、过期读数、零值/缺失、同构建对照与错误场景检测。已在 Linux PowerShell 7.4.19 实际执行。还在该环境编译了 PSAPI 声明，并用模拟渲染进程、模拟提交量和合成 CSV 跑通启动、PID 日志识别、10 秒采样、退出与画幅校验。云端未运行 Windows PSAPI、实际 Darner 游戏、D3D12 或 R9000P，因此没有硬件性能结果。

在 Linux PowerShell 7.4.19 上重新运行构建脚本的源码恢复阶段，原默认集成、五个单项和 `all-962e4b2` 全部恢复到预期 SHA，两侧 worktree 均为干净 detached HEAD。较新基线从 CodeFloe 读取，旧基线的六组从同一上游的本机 checkout 读取。另用模拟 Cargo 验证较新对照的十条构建/检查命令、两个独立 target 目录、测试的 `--no-fail-fast`、注入失败后的继续执行及环境变量恢复。真实 Windows 原生编译与游戏采样仍须在本机执行。 [七种选择的 SHA 核对记录](../checks/r9000p-source-choices.log) · [命令分发测试](../checks/r9000p-compat-gates.log)
