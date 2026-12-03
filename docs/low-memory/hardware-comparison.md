# 在 Windows 上对照三个 Darner 版本

在有合法完整 Darner Git 源码、游戏本地副本和独立种子存档的 Windows x64 电脑上运行。工具目录可从仓库取出或单独解压；保留各脚本在同一目录。首次构建需要 Git、Rustup 的 `1.98.1-x86_64-pc-windows-msvc`、Visual Studio x64 C++ 工具和 Windows SDK。脚本检查编译器、链接器、D3D12/DXGI SDK 文件、显卡与系统 RAM。实际使用的适配器及专用显存取自 Darner 启动时的 DXGI 信息。构建需要 Cargo 能获取锁定的公开依赖或使用本机已有缓存。

| 侧 | 固定版本 | 比较意义 |
| --- | --- | --- |
| A | `68cb7c85677733919455b75e8c8ea06821ea3177` | 原版冻结基准 |
| B | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` | 同一基准上第一轮的五项修复 |
| C | `f1505c0121141e0fecdf07ed81ea80988fe55933` | 第二阶段的四项引擎修改，基于 `43eaf14`。B→C 还跨越了上游重放，无法单独归因于这四项修改 |

优先使用本地已有的固定 B、C 提交。单 main 克隆缺少 B 时，从 A 应用 `archive/round1/patches/round1.diff.txt` 并核对 B 完整树 `6e00fd416b073cd619b7430d8d08d9ea7e6176c1`。缺少 C 时，在本地 `43eaf1418b271a7f21d649ecd478206f94fe8881` 上应用 `archive/phase2/patches/` 的四个 `*.patch.txt` 源码补丁。脚本先检查 `-Archive` 指定的备份目录，再查源码的 `docs/low-memory/archive` 和脚本旁的 `archive`。旧的本地审查对象也可通过 `-ReviewSource` 使用。恢复源码无需网络或已删除的远端分支。每个补丁必须匹配固定 SHA-256，C 的恢复树必须与原生 CI 的 `b375e8de0287b93d6ca0892fdf5d79dc3eba3730` 一致，两种 C 路径的 GPU 子树都必须为 `73d4da178b063a633f847a661a9a82951bfc36ff`。需要测量四项修改的净效应时，另在相同场景配对比较 `43eaf14` 和 C。

## 一次命令开始实测

在工具目录打开 64 位 PowerShell。将示例中的路径、模拟主机、画质和输出尺寸替换为本次实测值。游戏使用自己的驱动、分辨率、光追、DLSS 和纹理配置；三个版本使用同一设置，采样关闭插帧。启用 DLSS 时，按自己的合法安装将环境变量 `DARNER_STREAMLINE_DIR` 指向含 `sl.interposer.dll` 的运行库目录。各版本缺少必需运行库时会保留未完成的运行。示例的 1920×1080 用于交叉检查实际输出画幅，操作者应核对实际呈现尺寸。

```powershell
$run = @{
    Source = 'D:\Source\Darner'; GameExe = 'D:\Games\OwnDump\game.exe'
    SeedData = 'D:\DarnerTests\original-save-copy'; Out = 'D:\DarnerTests\abc-01'
    Scene = 'City checkpoint, fixed route'; Console = 'series-s'; Dlss = 'quality'
    MeasureOptions = @{ ObservedOutput = '1920x1080'; RayTracing = 'default'; TextureQuality = 'full' }
}
.\Invoke-DarnerAbc.ps1 @run -Profile Quick
```

默认记录本机的显卡和内存，无需填写机型。要限定测试硬件，可在首次启动前给 `$run.MeasureOptions` 添加 `ExpectedGpu`（适配器名称片段）、`ExpectedVramGiB` 或 `ExpectedRamGiB`。显存检查支持 4、6、8 GiB 档，容差为 256 MiB，物理内存检查容差为 1 GiB。其他显存容量留空即可记录实际值。

`Quick` 默认每侧一次冷启动，热身 15 秒后采 60 秒。`Long` 默认包含冷启动、热缓存、切场景和长跑。为新对照更换输出目录，再运行以下命令。按提示每次走相同路线、预热期间回到游戏并在测量结束后正常退出。可用 `-Scenario cold,warm,transition,soak` 自选场景，用 `-Rounds` 增加重复次数。

```powershell
$run.Out = 'D:\DarnerTests\abc-soak'
.\Invoke-DarnerAbc.ps1 @run -Profile Long -Rounds 3 -Seconds 180 -Warmup 30 -SoakSeconds 3600
```

各场景和轮次依次使用 ABC、BCA、CAB、CBA、BAC、ACB 顺序，每批使用独立的引擎缓存及新种子存档副本。每个热缓存样本先用本侧程序和本侧缓存训练，再从新的种子副本开始正式测量。其他侧、其他轮次与重试都不会复用这份缓存。驱动缓存、系统文件缓存、温度、功耗模式、后台负载仍需操作者控制。不会下载或发布游戏资产、游戏 shader、驱动运行库、原始 EXE。历史 A/B/C 使用各自固定源码中的 BCPack 实现；只在明确支持外部表的其他版本按其文档设置合法自备的 `DARNER_BCPACK_TABLES`。

## 暂停、恢复和报告

例如在新的输出目录运行 `.\Invoke-DarnerAbc.ps1 @run -Profile Long -MaxNewRuns 2`，会在两个新样本后保存进度。重新运行同样的场景、版本与参数并加 `-Resume`，会跳过已验证的成功样本和已记录失败的样本，恢复意外中断的样本。已启动的本地游戏仍在运行时先正常退出。使用 `-Resume -RetryFailed` 会在新目录重试失败侧。历史尝试保存在 `attempts.csv`，便于看清第一遍通过率，以及重试后才补齐了多少。更换种子、游戏、可执行文件、测量脚本、驱动、相关环境或设置时另建输出目录。恢复将重验已完成样本的数据摘要。

`report.html` 展示计划分母与逐对重点指标，`report.json` 提供同一数据的结构化记录。`runs.csv` 含全部计划槽，`attempts.csv` 保留中断与失败，`metrics.csv` 保留每侧单次窗口，`comparison.csv` 给出 A/B、B/C、A/C。样本缺失或画幅、硬件、配置不一致时，比较会标出原因，不能作为性能提升。两种 Low FPS、尾部样本数和帧间隔见 `metrics.csv`。可在所有进程退出后运行 `.\Write-DarnerAbcReport.ps1 -Out $run.Out` 重新生成报告。核对画质、黑块与闪烁时，应记下场景、轮次和侧别；脚本不能代替画面检查。原始存档、运行目录、游戏日志与缓存只保存在本机。

无需显卡即可执行 `.\Test-DarnerAbc.ps1`，它使用合成帧检查失败、中断及恢复。已有等同冻结 A/B 与 C 基线的合法仓库时，使用 `.\Test-DarnerAbcSource.ps1 -Source $run.Source` 验证提交与补丁来源。真实游戏 FPS、帧时间与分页仍需上述本机采集。
