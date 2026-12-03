# darner-lite 低内存设备首轮交接

目标设备为搭载 RTX 3060 Laptop 6 GB 和 16 GB 内存的 R9000P。已修复五处可独立复现的问题。原场景的 3–7 FPS 尚未在该机复现；整机峰值内存、真实基础帧率、P99、画面正确性和运行稳定性等待实机测量。

| 对照组 | 上游基线 | 五项修复的集成提交 | 已验证范围 |
| --- | --- | --- | --- |
| 冻结 A/B | `68cb7c85677733919455b75e8c8ea06821ea3177` | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` | 两侧 Windows x64 Release 交叉构建、Wine 完整测试和源码探针。 |
| 重放 A/B | `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc` | `73c2124c0106292b0267b76ccdbb097597665255` | 五项补丁的 `git range-diff` 均为 `=`；两侧重跑五类源码探针；候选通过 Windows 目标全工作区、全特性 Clippy。 |

普通分支 `review/round1` 保留完整架构审计、独立 PR 草稿、测试结果、Git 增量包及可执行探针。在普通克隆根目录运行 `git worktree add --detach ../darner-round1-evidence origin/review/round1` 可单独查看。

## 源码修复与证据

| 审查说明 | 修改入口 | 相同合成输入下的对照 |
| --- | --- | --- |
| [预建缓冲回收](pr/ahead.md) | `ahead.rs` 中的 `fill` | 64 KiB 资源、shared 与 card 各 512 槽时，临界提交量期间仍持有的闲置资源描述总量由 64 MiB 降为 0；显式各 4,096 槽时由 512 MiB 降为 0。压力解除后两组均重新补充，已借出的资源继续存活。 |
| [Parked 堆预分配](pr/parked.md) | `pool.rs` 中的 `Pool::short_ahead` | 4/6/8 GiB Local 预算各配独立的 7 GiB 共享预算与 16 GiB 系统内存模型，每档 4,096 次并发请求产生的额外 64 MiB 块由 16 个降为 0。 |
| [RT 扫描索引](pr/rt-sweep.md) | `memory.rs` 中的 `Memory::land` 与 `look_again` | 两个活跃地址、65,536 轮替换后，扫描槽从 65,537 降为 2，末次扫描读取的头部从 513 次降为 1 次。 |
| [Shader 缓存键](pr/shader-key.md) | `shader_cache.rs` 中的 `cached`，`darner-pipeline` 的缓存键计算 | 对同一 1 MiB 容器做 128 次暖命中，指定大小的临时分配从 128 次、累计 134,221,824 字节降至 0；原键保持兼容。 |
| [Placement 诊断](pr/placement.md) | `residency.rs` 中的 `placement_line`，由 `host.rs` 的帧计数触发 | 每秒检查一次、持续 12 秒，报告从 0 次变为第 5 和 10 秒各 1 次。修复的是诊断可见性。 |

合成资源计数和累计申请字节可用于归因；实际驻留、系统提交峰值、画面与帧时间需要在相同场景实测。另外的 RT fault 满池探针在两版都能复现后续有效页无法准入的问题。解决它仍需确认在途 GPU 读取与旧页复用的顺序。

## 已执行的检查

云端使用 Debian x86-64、Rust/Cargo 1.98.1 和 Windows MSVC 目标。冻结组两份 PE64 Release 在 Wine 上执行 `--version`、`--help` 均成功。候选的相关模块合计 113 项通过、3 项标记忽略。两侧完整工作区均返回 Cargo 101，有相同的 8 个失败测试目标、相同的 102 个已报告失败测试名。环境缺少 D3D12/WARP；部分进程因 COM 函数、超时等提前退出，上游也存在 shader 断言失败。完整原生 Windows 测试仍待执行。Linux 可移植子集为 160 通过、8 忽略；完整 Linux 工作区两侧也均失败。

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

[采集脚本](Measure-Darner.ps1) 启用 Darner 的异步帧 CSV，关闭插帧并检查 Present 路径、画幅和配置。它还每两秒读取进程 Working Set、Private Bytes 与系统提交量。[对照脚本](Compare-Darner.ps1) 输出 P50/P95/P99/P99.9、基础 FPS、低帧率、Local/Non-Local 用量及预算、拷贝与等待计数。0.1% Low 需要足够长的窗口；记录 `n_intervals`。`-BudgetMiB 4096/6144/8192` 仅改变引擎计划上限，默认 0 使用系统预算。先对照原生预算并检查黑块、闪烁、CPU/GPU 等待与分页，需要定位 WDDM 迁移时采集本地 ETW。脚本已通过 PowerShell 7.4.19 合成回归和模拟采集。[统计测试](Test-Analysis.ps1)
