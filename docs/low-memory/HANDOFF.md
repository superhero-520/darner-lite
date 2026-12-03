# darner-lite 低内存开发交接

目标设备为搭载 RTX 3060 Laptop 6 GB 和 16 GB 内存的 R9000P。已修复五处可独立复现的问题。原场景的 3–7 FPS 尚未在该机复现；整机峰值内存、真实基础帧率、P99、画面正确性和运行稳定性等待实机测量。

| 对照组 | 上游基线 | 五项修复的集成提交 | 已验证范围 |
| --- | --- | --- | --- |
| 冻结 A/B | `68cb7c85677733919455b75e8c8ea06821ea3177` | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` | 两侧 Windows x64 Release 交叉构建、Wine 完整测试和源码探针。 |
| 重放 A/B | `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc` | `73c2124c0106292b0267b76ccdbb097597665255` | 五项补丁的 `git range-diff` 均为 `=`；两侧重跑五类源码探针；候选通过 Windows 目标全工作区、全特性 Clippy。 |

普通分支 `review/round1` 保留完整架构审计、独立 PR 草稿、测试结果、Git 增量包及可执行探针。在普通克隆根目录运行 `git worktree add --detach ../darner-round1-evidence origin/review/round1` 可单独查看。

## 第二阶段与发布状态（2026-12-03）

稳定分支沿用 `962e4b2` 上的五项修复 `73c2124`。冻结的第一轮 A/B 仍是表中第一行。保留这两组提交可把上游差异与优化效果分开。已按 `git ls-remote --heads origin` 核对原有九个分支（含 `main`），已有上游历史沿用原 SHA。CodeFloe 后续提交 `de8d420` 在独立工作树上成功重放五个补丁，采用该版本还需 Windows 验证。[上游同步说明](UPSTREAM.md)

第二阶段公开审查分支保存源码差异、回归用例与英文 PR 草稿。普通源码工作树采用 `43eaf1418b271a7f21d649ecd478206f94fe8881` 为基线，依次应用 `patches/01` 至 `04`。实验目录中的 RT 模型另外验证。下载独立构建工具包后，从有权使用的本地源码运行 `Build-LocalAB.ps1`，将输出的 `dist/baseline/darner.exe` 和 `dist/candidate/darner.exe` 传给下方配对工具。[第二阶段审查分支](https://github.com/superhero-520/darner-lite/tree/review/phase2) · [Windows 构建与校验](windows-ci.md)

| 第二阶段问题 | 复现和当前状态 | 下次验收 |
| --- | --- | --- |
| GPU 预算边界跳变 | WDDM 预算在 7,679 与 7,680 MiB 间变化，原计划预算跳变 513 MiB。渐退保留量把跳变降到 1 MiB，120 次输入中的堆准入翻转由 119 次降为 0。 | 统计真实堆创建、WDDM 迁移和 P99，特别覆盖接近 8 GiB 的机器。 |
| 纹理迁回使用旧预算 | 原后台线程把当前用量与绘制线程的旧预算配对。在 8→4 或 6 GiB 的合成预算变化中，迁回最多 256 MiB 的决策改为朝回收方向动作。 | 在驱动实际改变预算时采集 Local 与 Non-Local 的使用量、迁回流量。 |
| 状态前置列表 OOM 后复用失败列表 | D3D12 `Close` 失败后同一列表不能成功 `Reset`。测试驱动中第二次记录改用新 allocator 与新 list 后成功。持续 OOM 最多尝试两次，其他 HRESULT 直接返回。 | 驱动故障注入、调试层、提交与 Fence 日志及画面检查。 |
| 普通 `Close` 错误归因 | 保存第一次 `Close` 的 HRESULT，分辨 OOM、REMOVED、HUNG 和 E_INVALIDARG。设备移除原因单独查驱动。 | 对照故障现场、系统 Commit 与两段 DXGI 预算。 |
| RT fault 满池 | 2、16 槽的真实源码探针连续 1,000 帧均未能接纳新页。实验模型通过 4,096 次有界交接及四个负向控制。实际 GPU 仍可能引用之前录制的目录。 | 优先证明录制、重提、目录可见性、多队列 Fence 和内容可还原性，再接入物理槽复用。 |

下一轮先在同一台 R9000P 上完成冻结 A/B，再单独测试预算、迁移与恢复候选。记录冷启动、热缓存、切场景、长跑和相应的计数单位。以实测完成情况决定是否需要额外的低内存模式；当前保留用户原分辨率、纹理和渲染设置。

上游明确将 BCPack 通用数据表排除在仓库许可证外，原始两份 EXE 中已检出该表。表也存在于此前已公开的历史中。当前通过单独审查的工具和差异可公开获取，原版 EXE 的公开发行等待再分发依据。已核对 XCL 的 GPL-3.0-or-later 重新授权。[发布审计](REDISTRIBUTION.md)

## 首轮源码修复与证据

| 审查说明 | 修改入口 | 相同合成输入下的对照 |
| --- | --- | --- |
| [预建缓冲回收](pr/ahead.md) | `ahead.rs` 中的 `fill` | 64 KiB 资源、shared 与 card 各 512 槽时，临界提交量期间仍持有的闲置资源描述总量由 64 MiB 降为 0；显式各 4,096 槽时由 512 MiB 降为 0。压力解除后两组均重新补充，已借出的资源继续存活。 |
| [Parked 堆预分配](pr/parked.md) | `pool.rs` 中的 `Pool::short_ahead` | 4/6/8 GiB Local 预算各配独立的 7 GiB 共享预算与 16 GiB 系统内存模型，每档 4,096 次并发请求产生的额外 64 MiB 块由 16 个降为 0。 |
| [RT 扫描索引](pr/rt-sweep.md) | `memory.rs` 中的 `Memory::land` 与 `look_again` | 两个活跃地址、65,536 轮替换后，扫描槽从 65,537 降为 2，末次扫描读取的头部从 513 次降为 1 次。 |
| [Shader 缓存键](pr/shader-key.md) | `shader_cache.rs` 中的 `cached`，`darner-pipeline` 的缓存键计算 | 对同一 1 MiB 容器做 128 次暖命中，指定大小的临时分配从 128 次、累计 134,221,824 字节降至 0；原键保持兼容。 |
| [Placement 诊断](pr/placement.md) | `residency.rs` 中的 `placement_line`，由 `host.rs` 的帧计数触发 | 每秒检查一次、持续 12 秒，报告从 0 次变为第 5 和 10 秒各 1 次。修复的是诊断可见性。 |

合成资源计数和累计申请字节可用于归因；实际驻留、系统提交峰值、画面与帧时间需要在相同场景实测。另外的 RT fault 满池探针在两版都能复现后续有效页无法准入的问题。解决它仍需确认在途 GPU 读取与旧页复用的顺序。

## 已执行的检查

云端使用 Debian x86-64、Rust/Cargo 1.98.1 和 Windows MSVC 目标。冻结组两份 PE64 Release 在 Wine 上执行 `--version`、`--help` 均成功。候选的相关模块合计 113 项通过、3 项标记忽略。两侧完整工作区均返回 Cargo 101，有相同的 8 个失败测试目标、相同的 102 个已报告失败测试名。环境缺少 D3D12/WARP；部分进程因 COM 函数、超时等提前退出，上游也存在 shader 断言失败。Windows 原生检查在 GitHub Actions 单独记录。Linux 可移植子集为 160 通过、8 忽略；完整 Linux 工作区两侧也均失败。

## 从普通 Git 分支构建

在包含上述提交历史的非浅克隆根目录，用 Windows x64 Native Tools PowerShell、Rust 1.98.1、MSVC Build Tools 和 Windows SDK 执行。下例选择有完整工作区对照记录的冻结组。验证重放组时同时替换两列 SHA。每棵树独立设置构建输出目录，便于保留两份 Release。

```powershell
$repo = (Get-Location).Path
$pair = [ordered]@{ baseline='68cb7c85677733919455b75e8c8ea06821ea3177'; candidate='48462cedd2d9c1f7d26aa758cebb784ab62d2efe' }
$work = 'D:\Darner-A-B'
$oldTarget = $env:CARGO_TARGET_DIR
try {
    foreach ($name in $pair.Keys) {
        $tree = Join-Path $work $name
        git -C $repo worktree add --detach $tree $pair[$name]
        if ($LASTEXITCODE) { throw "Cannot prepare $name" }
        Push-Location $tree
        try {
            $env:CARGO_TARGET_DIR = Join-Path $tree 'target'
            cargo build --release --locked -p darner
            if ($LASTEXITCODE) { throw "Build failed for $name" }
        } finally { Pop-Location }
    }
} finally { $env:CARGO_TARGET_DIR = $oldTarget }
```

工作树所在路径应为新目录。分别进入两棵工作树可用 `cargo test --workspace --locked --no-fail-fast` 复查原生 Windows 全量测试。回退对照直接运行冻结的 `baseline`。

## 实机采样与下一步

在包含此文的目录运行下列命令。示例的 Series S 原始场景为 1280×720、输出 1920×1080；请在两侧都选择当初复现低帧率时的 Console、DLSS、RT、纹理质量和 FPS 上限。用自有合法测试副本，保持驱动、电源模式、显卡模式、页文件、存档和路线一致。冷热缓存分开，每个版本使用独立 `TestHome`，先走相同暖机路线，再交替 A/B、B/A 至少三对。原始 CSV、存档、缓存与日志留在本机源码库外。

```powershell
.\Test-Analysis.ps1
$common = @{ GameExe='D:\Games\MyDump\game_scarlett_master.exe'; Scene='city-camera-A'; Console='series-s'; Dlss='off'; Seconds=180; Warmup=30 }
.\Measure-Darner.ps1 @common -Darner 'D:\Darner-A-B\baseline\target\release\darner.exe' -TestHome D:\Bench\base-state -Out D:\Bench\base-01
.\Measure-Darner.ps1 @common -Darner 'D:\Darner-A-B\candidate\target\release\darner.exe' -TestHome D:\Bench\new-state -Out D:\Bench\new-01
.\Compare-Darner.ps1 D:\Bench\base-01 D:\Bench\new-01 | Format-Table -AutoSize
```

[采集脚本](Measure-Darner.ps1) 启用 Darner 的异步帧 CSV，关闭插帧并检查 Present 路径、画幅和配置。它还每两秒读取进程 Working Set、Private Bytes 与系统提交量。[对照脚本](Compare-Darner.ps1) 输出 P50/P95/P99/P99.9、基础 FPS、低帧率、Local/Non-Local 用量及预算、拷贝与等待计数。`-BudgetMiB 4096/6144/8192` 仅改变引擎计划上限，默认 0 使用系统预算。先对照原生预算并检查黑块、闪烁、CPU/GPU 等待与分页，需要定位 WDDM 迁移时采集本地 ETW。脚本已通过 PowerShell 7.4.19 合成回归和模拟采集。[统计测试](Test-Analysis.ps1)

两种 Low FPS 使用同一采样窗口内的 `n_intervals` 个完整渲染帧间隔，以毫秒计。旧列 `low1_fps` 和 `low01_fps` 分别取 `1000 / P99` 和 `1000 / P99.9`。分位点取排序后第 `ceil(n × 分位数)` 个帧间隔。早期脚本的浮点舍入可能让整千样本的 P99.9 多取一项，对照时应使用同一版脚本重新分析两侧 CSV。新列 `slowest1_fps` 和 `slowest01_fps` 分别取最慢 1% 和 0.1% 帧间隔的平均时长，再用 1000 除以该值。CSV 和 HTML 同时列出尾部帧数 `n_slowest1` 和 `n_slowest01`，分别为 `ceil(n/100)` 和 `ceil(n/1000)`。少于 100 或 1000 个完整间隔时，对应的尾部帧数和 FPS 在 CSV 中留空，HTML 显示 `n/a`。例如 1000 个间隔中有 999 个 10 ms 和一个 1010 ms，P99.9 为 10 ms，对应 100 FPS，最慢 0.1% 只有一帧，对应约 0.99 FPS。

## 成对采集冷启动、热缓存、切场景与长跑

要在同一次 R9000P 测试中构建原版、第一轮和第二阶段候选，使用 [A/B/C 实机套件](R9000P-ABC.md)。它可以从已核验的样本继续，并保留每次失败和中断。

在 Windows PowerShell 中从本目录运行。`SeedData` 指向本机单独准备的 Darner 存档种子目录。工具为每次启动复制种子，游戏只收到当次运行的私有 `data` 路径。`Out` 使用仓库外的新目录。不要把游戏目录、缓存或日志用作种子。脚本复用本机自有的游戏文件。

```powershell
$bench = @{
    Baseline = 'D:\Darner-A-B\baseline\target\release\darner.exe'
    Candidate = 'D:\Darner-A-B\candidate\target\release\darner.exe'
    GameExe = 'D:\Games\MyDump\game_scarlett_master.exe'
    SeedData = 'D:\Bench\seed-data'; Out = 'D:\Bench\series01'
    Console = 'series-s'; Dlss = 'off'; Scene = 'city A-to-B-to-A at the same checkpoints'
    ExpectedGpu = 'RTX 3060 Laptop'; ExpectedRamGiB = 16; ExpectedVramGiB = 6; Warmup = 30; Seconds = 180; SoakSeconds = 3600
}
.\Invoke-DarnerPair.ps1 @bench -Scenario cold,warm,transition,soak -Pairs 3
Invoke-Item D:\Bench\series01\comparison.html
Import-Csv D:\Bench\series01\runs.csv | Format-Table -AutoSize
Import-Csv D:\Bench\series01\comparison.csv | Where-Object metric -in 'rendered_fps','p99_ms','sum_waited_card_ms','oom_hresult_lines' | Format-Table -AutoSize
```

每对交替 AB 与 BA。`cold` 从两个空的 Darner 缓存启动，记录启动到第一个 host Present 的毫秒数和固定窗口的帧时间。`warm` 先给每个程序单独训练一轮，再用同一个缓存与重新复制的初始存档测量。`transition` 和 `soak` 各自从独立缓存和存档开始；切场景时须在控制台回车后的预热期内返回游戏，按相同路线、时点切换，长跑按 `SoakSeconds` 计时。安装的驱动缓存、OS 文件缓存和环境温度仍由测试人员控制。种子、输出目录和游戏之间不共享可写存档。退出游戏后工具继续下一侧。

- 选择的 GPU 名称和专用显存来自 Darner 创建 D3D12 设备时记录的 `adapter`、`own_memory_mb`，显存以 MiB 计。驱动和已安装 DIMM 容量来自 Windows CIM，另记 OS 可见物理内存。混合显卡机器以 Darner 实际使用的适配器为准。`ExpectedGpu` 按名称片段匹配。`ExpectedVramGiB`（4、6、8，允许 256 MiB 枚举差异）与 `ExpectedRamGiB`（允许 1 GiB）可选；与期望不符或无法验证时保留失败运行。`BudgetMiB` 是引擎预算上限，单独记录。
- `tex_let_go_mb` 是被回收的 host texture copy 字节数（十进制 MB），同一资源重建再回收可以再次计入；`idle_let_go_runs` 是 idle sweep 运行次数。`ahead_trim_nominal_bytes` 据日志的 shared/card 句柄数乘 65,536 计算。三种口径衡量不同事件，不能相加当作实际驻留下降。`peak_title_copies_mb` 是活跃 host 副本覆盖的 title 字节，`sum_copies_mb`、`sum_copyback_mb` 和 `sum_waited_card_ms` 分别记录上传准备路径复制、写回差异字节和线程等待 Fence 的累计耗时。
- `oom_hresult_lines` 是采样时间窗内明确包含 `E_OUTOFMEMORY` 或 `0x8007000E` 的 WARN/ERROR 日志行数。同一失败可能被多层记录，未记录的失败无法计入。`sum_alloc_failed` 读取引擎 CSV 的对应列；当前基线该列为预留空值。报告对缺测列留空并标注 `missing_both`、`missing_baseline` 或 `missing_candidate`。`runs.csv` 保留失败原因和可得的窗口内 OOM 行数。提前退出或缺失有效窗口的对照不出正常性能差值。

无需显卡的检查可运行 `.\Test-Analysis.ps1` 和 `.\Test-DarnerPair.ps1`。前者检查统计、OOM/回收日志、缺测与硬件匹配；后者使用替身检查配对顺序、缓存预热、存档隔离以及单侧失败。云端的脚本验证不能替代原生 Windows、16 GiB 实机负载和画面检查。[配对工具](Invoke-DarnerPair.ps1) · [窗口日志提取](Read-DarnerMemoryLog.ps1)

## Windows 原生故障单项复查

在 Actions 选择 **Isolated Windows GPU diagnostics**，或从本仓库执行以下命令。默认源码 `native-current` 是原生工作区测试失败的 `3619882`。另可选择 `frozen-baseline`（`68cb7c8`）或 `frozen-candidate`（`48462ce`）。

```powershell
gh workflow run gpu-diagnostics.yml -f revision=native-current
```

工作流一次构建 GPU 和 shader 两个测试程序，用合成输入在独立进程中运行上传队列、Wave32、Early-Z 和 WARP RayQuery。每项限时 120 秒，失败或超时后继续执行其余用例，最后汇总作业状态。`gpu-diagnostics.json` 给出源码 SHA、测试名、libtest 是否确实启动该项、进程退出码与识别出的错误。测试程序超时被终止时原生退出码留空。仅当捕获到明确的能力门输出、波宽差异、WARP 或 PSO 等诊断时才归类；退出码 3 单独出现时标为 `unknown`。DXR 1.1 不可用但 WARP 用例正常返回时，报告同时注明跳过 PSO 创建。Early-Z 用例原有的可选设备路径不会逐项报告执行覆盖率。归档只含 JSON；每项用例的结果也会出现在作业注释中。
