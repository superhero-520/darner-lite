# darner-lite 开发交接

从 [开发与测量说明](docs/low-memory/HANDOFF.md) 查看源码位置、合成负载、实机参数和回退方式。GitHub `main` 的引擎基于 `73c2124`，其上维护构建、验证与测量工具。冻结基准为 `68cb7c85677733919455b75e8c8ea06821ea3177`，对应五项优化版为 `48462cedd2d9c1f7d26aa758cebb784ab62d2efe`。使用 `git ls-remote --heads origin` 可核对当前远端引用。[首轮审计、完整 diff、探针和英文 PR 草稿](https://github.com/superhero-520/darner-lite/tree/review/round1)

| 工作 | 交付入口 |
| --- | --- |
| 取得冻结 A/B | [下载可独立分发的 PowerShell 工具包](https://raw.githubusercontent.com/superhero-520/darner-lite/674e7a5d18b47bf9b19777a2fb0d5ddde105b437/darner-lite-local-build-kit.zip)。工具包 SHA-256 为 `19f9df89238549a770daece6ce873c2687cd3d96fb3cf87d7218d5913e67ad8f`。在有权使用的本地完整源码上运行，输出 `dist/baseline/darner.exe` 与 `dist/candidate/darner.exe`。 |
| 实机采样 | [成对执行工具](docs/low-memory/Invoke-DarnerPair.ps1)。用独立种子存档和相同场景，分别采集冷、热、切换及长跑。`runs.csv` 留存失败与硬件信息，`comparison.csv` 和 `comparison.html` 给出每对结果。 |
| 第二阶段候选 | [四项源码差异及应用顺序](https://github.com/superhero-520/darner-lite/tree/review/phase2)。完整补丁树为 `9508443d82e3162dae7986b65b6269782bf9ee31`，引擎的 `crates/darner-gpu/src` 子树为 `73d4da178b063a633f847a661a9a82951bfc36ff`。本地集成候选 `candidate/memory-phase2` 还附带传输审计，对上述引擎子树无额外变更。 |
| RT 满池 | [独立 RT 所有权实验](https://github.com/superhero-520/darner-lite/tree/experiment/rt-fault-protocol)。运行 `rustc --edition=2024 --test rt_fault_turnover.rs` 后执行测试程序。生产路径保持原有页槽生命周期；接入复用前须证明目录发布、旧录制列表重提、多队列完成值及内容可恢复性。 |
| 上游与发布 | [补丁重放](docs/low-memory/UPSTREAM.md) · [原始 EXE 发布审计](docs/low-memory/REDISTRIBUTION.md) · [经审查版本的发行流程](release/README.md)。冻结程序所含 BCPack 表的再分发依据仍待确认。既有公开历史中可达该文件。 |

## GitHub 同步

目标为公共仓库 `superhero-520/darner-lite`，账户 `superhero-520` 已通过 HTTPS 推送内容和工作流，并成功调用 `workflow_dispatch`。本次同步保留了 CodeFloe 上游 remote。读取仓库 Actions 管理设置的 API 曾返回 403，已成功执行的推送和调度有各自独立的权限记录。另一次 403 发生在 CLI 跟随临时 Actions 存储下载链接时，通过官方 GitHub 工件连接器取回并校验了元数据。上述两种 403 均无需更换 Git 凭据。

## 原生验证与接续开发

冻结两版的 EXE SHA-256、原生测试目标及失败名对照，以独立证据分支的[原生结果总表](https://github.com/superhero-520/darner-lite/blob/review/phase2/reports/native/RESULTS.md)为准。该表在工件到齐后更新，保留历史 CI 的限时策略差异以及每个二进制的来源。第二阶段四项精准回归和基准工具的两套 PowerShell 测试已在原生 Windows 通过。GitHub Windows Server 2022 的 A/B 与第二阶段检查按不同 SHA 执行。[冻结 A/B](https://github.com/superhero-520/darner-lite/actions/runs/47031785024) · [第二阶段原生回归](https://github.com/superhero-520/darner-lite/actions/runs/47032323148) · [实机统计脚本的 Windows 测试](https://github.com/superhero-520/darner-lite/actions/runs/47034022134)

先测原始冻结对照，复现同机基础帧率和异常场景，再逐项引入第二阶段补丁。预算策略在 7.5–8 GiB 附近会更保守，应对照 Non-Local 用量、重新上传量和 P99。对于 OOM，记录失败操作和首次 HRESULT，另取设备移除原因、系统提交量、Local 及 Non-Local 预算。实机继续使用原画质，特别检查纹理闪烁、黑块、设备丢失和长跑稳定性。已测的决策次数、测试时间均不能换算为真实游戏 FPS。[上游重叠与实机验收](https://github.com/superhero-520/darner-lite/blob/review/phase2/reports/upstream-overlap.md)

## 从上次云端交付无损恢复第二阶段源码

任务的本地附件 `darner-lite-phase2-source-delta.bundle` 大小为 34,336 字节，SHA-256 为 `a33e4b47130b2ca3630aa562fe07a4e01a268fc4dc697c8c0df15f664a4c8b41`。它以先前完整仓库包中实际存在的 `79500ecb5a5f17d9a100df747d27a2873da6d5b5` 为前置提交。已从上一份仓库包的 `main` 导入增量到全新裸库，复核两个关键树并通过 `git fsck`。可在包含该前置提交的本地克隆中执行以下命令。`restored/` 是本地引用命名空间。

```sh
git bundle verify /path/to/darner-lite-phase2-source-delta.bundle
git fetch /path/to/darner-lite-phase2-source-delta.bundle 'refs/heads/*:refs/heads/restored/*'
git rev-parse restored/candidate/memory-phase2:crates/darner-gpu/src
git worktree add --detach ../darner-phase2 restored/candidate/memory-phase2
```

四个可恢复引用包括集成候选 `f1505c0`、预算开发 `d557a35`、传输和诊断 `2264539` 与 RT 源码实验 `6ab879d`。没有本地附件时，可以从公开的 `review/phase2` 重放相同源码差异。
