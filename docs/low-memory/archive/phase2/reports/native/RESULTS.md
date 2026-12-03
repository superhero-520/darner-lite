# Windows 原生验证与失败对照

原始冻结 A/B 的可执行文件身份取自同一次 [Windows 运行 47031053537](https://github.com/superhero-520/darner-lite/actions/runs/47031053537)。基线和候选使用同一工作流 `2b892a28eb8a892aa08e45967d2a297a60a4677d`，相同的 Windows Server 2022 镜像 `20261123.376.1`、Rust/Cargo 1.98.1、MSVC 14.44.35207、Windows SDK 10.0.26100.0、目标 `x86_64-pc-windows-msvc`，以及同一 Cargo.lock SHA-256 `af62b5918ef7f80cf530608d85a3b5ce41ce04b0029fe888f5e407b504592a4e`。两侧都执行 `cargo build --target x86_64-pc-windows-msvc --release --locked -p darner`，再运行版本及帮助检查。各角色由独立的托管 Windows 作业完成。

|冻结角色|源码提交|EXE 字节|同次 Release SHA-256|构建凭据 · GitHub 产物 ID|
|---|---|---|---|---|
|baseline|`68cb7c85677733919455b75e8c8ea06821ea3177`|19,964,416|`2d5683a3742ee4b7c67e14fa040bf03b53710898d42079d6b428fa4105681802`|[Release](original-47031053537/baseline/Release.json) · [15685869264](https://github.com/superhero-520/darner-lite/actions/runs/47031053537/artifacts/15685869264)|
|candidate|`48462cedd2d9c1f7d26aa758cebb784ab62d2efe`|19,965,440|`7586b3e1c94360a084c8e43021c2e059bc16a6017419affb62f2cc4ccb503398`|[Release](original-47031053537/candidate/Release.json) · [15684414945](https://github.com/superhero-520/darner-lite/actions/runs/47031053537/artifacts/15684414945)|

## 两套 Windows 工作流的六组结果

两轮的 current 分别检出 `2b892a2` 和 `3619882`。Release 列按成功的 build、version、help 项计。Core 以实际执行的精确用例为分母。Policy 与两组 Clippy 列为三个原始退出码。fmt 列为退出码与捕获的差异段数。原工作流将 fmt 差异记为警告，修订工作流据原始退出码判失败。

|运行 / 角色|源码|Release|Core|Policy / Clippy / 全特性 Clippy|fmt / 差异数|产物 ID|
|---|---|---|---|---|---|---|
|47031053537 / baseline|[68cb7c8](original-47031053537/baseline/Source.json)|3/3|4/4|0/0/0|1 / 11,132|[15685869264](https://github.com/superhero-520/darner-lite/actions/runs/47031053537/artifacts/15685869264)|
|47031053537 / candidate|[48462ce](original-47031053537/candidate/Source.json)|3/3|9/9|0/0/0|1 / 11,145|[15684414945](https://github.com/superhero-520/darner-lite/actions/runs/47031053537/artifacts/15684414945)|
|47031053537 / current|[2b892a2](original-47031053537/current/Source.json)|3/3|9/9|0/0/0|1 / 11,154|[15686528179](https://github.com/superhero-520/darner-lite/actions/runs/47031053537/artifacts/15686528179)|
|47031785024 / baseline|[68cb7c8](revised-47031785024/baseline/Source.json)|3/3|4/4|0/0/0|1 / 11,132|[15686402531](https://github.com/superhero-520/darner-lite/actions/runs/47031785024/artifacts/15686402531)|
|47031785024 / candidate|[48462ce](revised-47031785024/candidate/Source.json)|3/3|9/9|0/0/0|1 / 11,145|[15686840440](https://github.com/superhero-520/darner-lite/actions/runs/47031785024/artifacts/15686840440)|
|47031785024 / current|[3619882](revised-47031785024/current/Source.json)|3/3|9/9|0/0/0|1 / 11,154|[15684074592](https://github.com/superhero-520/darner-lite/actions/runs/47031785024/artifacts/15684074592)|

|Workspace JSON|状态 / 退出码|秒|完整组 · 通过/失败/忽略|具名失败 / 与 Wine 交集|进程观测|
|---|---|---|---|---|---|
|[47031053537 / baseline](original-47031053537/baseline/Workspace.json)|failed / 101|1923.65|32 组 · 1440/66/38|66 / 65|此版未单列进程|
|[47031053537 / candidate](original-47031053537/candidate/Workspace.json)|failed / 101|1458.51|32 组 · 1441/66/38|66 / 65|此版未单列进程|
|[47031053537 / current](original-47031053537/current/Workspace.json)|failed / 101|1944.57|32 组 · 1442/66/38|66 / 65|此版未单列进程|
|[47031785024 / baseline](revised-47031785024/baseline/Workspace.json)|failed / 101|903.35|31 组 · 950/0/23|66 / 65|22 个，darner_gpu failed (3)、darner_shader timeout (124)|
|[47031785024 / candidate](revised-47031785024/candidate/Workspace.json)|failed / 101|850.22|30 组 · 950/0/23|66 / 65|22 个，darner_gpu failed (3)、darner_shader timeout (124)|
|[47031785024 / current](revised-47031785024/current/Workspace.json)|failed / 101|767.76|31 组 · 952/0/23|66 / 65|22 个，darner_gpu failed (3)、darner_shader timeout (124)|

工作流的总退出码、完整测试组的计数、已经输出的具名失败属于不同层级。原流程给整条 Cargo 命令设 60 分钟上限。修订流程对单个测试进程设 600 秒、对 Cargo 设 90 分钟。提前退出或超时的进程可能只留下部分测试名。

### 其余四个 Release 的文件身份

|运行 / 角色|源码|字节|runner 上的 EXE SHA-256|
|---|---|---|---|
|47031785024 / baseline|68cb7c8|19,964,416|`b2217e4d9db4b00925fd305d8d143180d3be09f035b4fc433921815a723fec73`|
|47031785024 / candidate|48462ce|19,965,440|`0a3b69fc6865eb8a30b3a6a4220206cc40b9c639dda56bc32bc11226615081ac`|
|47031053537 / current|2b892a2|19,985,408|`0a7e0b2584edabc1a41616c55127cf42f0c8d46d7072ce887b9dc587edd438ac`|
|47031785024 / current|3619882|19,985,408|`34264dac8fcfb035baecb1939e50287ab0457471972e2178120fbc1e260841ee`|

修订运行的冻结组使用同一版 Rust、Cargo、MSVC 和 SDK 及相同 Cargo.lock，但 baseline runner 的镜像版本为 `20261129.381.1`，candidate 为 `20261123.376.1`。前述同配置原始 A/B 表只取 47031053537。

[47031053537](https://github.com/superhero-520/darner-lite/actions/runs/47031053537) 总结论 `failure`（Windows x64 / current failure，Windows x64 / baseline failure，Windows x64 / candidate failure）。[归档的 job / artifact 元数据](original-47031053537/run-status.json)

[47031785024](https://github.com/superhero-520/darner-lite/actions/runs/47031785024) 总结论 `failure`（Windows x64 / current failure，Windows x64 / candidate failure，Windows x64 / baseline failure，Frozen A/B evidence success）。[归档的 job / artifact 元数据](revised-47031785024/run-status.json)

## 首轮工作区与 Wine 的范围

原始冻结 A/B 两份工作区名单完全一致，66 项均来自 shader。两个 Wine 冻结版本都报告相同的 102 个用例，分布在 8 个 Cargo 目标，其中 65 项与原生名单重合。原生额外 1 项为 Early-Z 回归 `sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders`。Wine 名单中另有 37 项属于其他模块。原生 GPU 测试程序提前结束，不能把这 37 项当作原生通过。原始同次 A/B 均由 Cargo 报告 GPU 与 shader 两个失败目标，均以 101 退出。不同运行的同一源码可能产出不同 EXE 摘要。应保留每个运行的独立记录。[Wine 名单](original-47031053537/wine-failures.tsv) · [Wine 按目标计数](original-47031053537/wine-summary.json) · [失败定位及 Windows 单项复现](failure-analysis.md)

## 第二轮四份引擎补丁

托管 Windows 的结论为 **success**。基线 `43eaf1418b271a7f21d649ecd478206f94fe8881`，证据提交 `674e7a5d18b47bf9b19777a2fb0d5ddde105b437`。该工作流仅取四份补丁的三个生产 Rust 文件，得到实测树 `b375e8de0287b93d6ca0892fdf5d79dc3eba3730`。应用含文档的完整差异得到另一棵 Git 树，见[补丁来源](../../PROVENANCE.md)。Release 为 19,987,456 字节，SHA-256 `960d3d7fd7a426cf53b769991593a13e5a4cf90ba04e718f283b9171a3691cf9`。两个采集脚本按 PowerShell 7.6.10 与 Windows PowerShell 5.1.20348.5773 分开运行。[四个差异及每步 tree](phase2-47032323148/phase2/Patches.json) · [运行 47032323148](https://github.com/superhero-520/darner-lite/actions/runs/47032323148) · 产物 [15688125656](https://github.com/superhero-520/darner-lite/actions/runs/47032323148/artifacts/15688125656)。

|阶段|通过 / 执行|检查|
|---|---|---|
|[ReviewCore](phase2-47032323148/phase2/ReviewCore.json)|4/4|a_small_budget_change_cannot_release_the_whole_reserve、each_move_uses_the_budget_from_its_own_sample、prelude_close_oom_replays_once_on_a_fresh_pair、list_close_reports_the_returned_hresult_without_guessing_the_cause|
|[Bench](phase2-47032323148/phase2/Bench.json)|4/4|pwsh/Test-Analysis.ps1、pwsh/Test-DarnerPair.ps1、powershell/Test-Analysis.ps1、powershell/Test-DarnerPair.ps1|
|[Release](phase2-47032323148/phase2/Release.json)|3/3|build、version、help|
|[Clippy](phase2-47032323148/phase2/Clippy.json)|1/1|clippy|
|[ClippyAll](phase2-47032323148/phase2/ClippyAll.json)|1/1|clippy-all|

## 单进程 Windows 诊断

运行 [47037055263](https://github.com/superhero-520/darner-lite/actions/runs/47037055263) 独立诊断修订 current `361988281f2ee3961ad81dfd4c885aac98a77c07`。两个测试程序构建成功，四个精确用例均在 120 秒时限内返回失败。上传仅保留分类及数值结果，四项均未给出 HRESULT。下表的观察只适用于各自用例。[诊断 JSON](isolated-47037055263/gpu-diagnostics.json) · [凭据](isolated-47037055263/receipt.json) · [产物 15686460966](https://github.com/superhero-520/darner-lite/actions/runs/47037055263/artifacts/15686460966)。

|精确用例|退出码|原生观察|源码定位|
|---|---|---|---|
|lds_shared_atomic_add_producer_executes_wave32_on_hardware|101|WAVE 大小实际 64、预期 32。|`crates/darner-shader/src/emit/wave64_tests.rs` L1640|
|sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders|101|Early-Z 检查在 DXIL 验证阶段失败。|`crates/darner-shader/src/emit/waterfall_tests.rs` L1056|
|a_ray_query_program_validates_and_makes_a_pipeline_on_warp|101|WARP 设备未能创建，尚未执行 RayQuery PSO 检查。|`crates/darner-shader/src/emit/rayquery_tests.rs` L253|
|uploads_preserve_bytes_and_reuse_only_after_drawing|3|查询到 Shader Model 6.2，直接索引根签名创建成功。低于引擎所需 6.6。|能力诊断|

## Windows 采集脚本与可独立分发的工具包

Windows Server 2022 上的原版与新版矩阵各有两个成功作业。Windows PowerShell 5.1.20348.5773 和 PowerShell 7.6.10 分别执行 `Test-Analysis.ps1` 与 `Test-DarnerPair.ps1`。新版包含帧尾部均值与最小样本量检查。两次矩阵均未设置产物上传。Ubuntu 24.04 另行运行本地构建工具的回归并重建工具 ZIP。下载的外层 Actions ZIP 为 18,030 字节、SHA-256 `e8e4f6de1589e0facca65aac2da32914fa5386b56c45052c4186570fa8c330cf`。内层 ZIP 为 17,953 字节、SHA-256 `19f9df89238549a770daece6ce873c2687cd3d96fb3cf87d7218d5913e67ad8f`，逐字节匹配原工具包。[Windows 原版运行](https://github.com/superhero-520/darner-lite/actions/runs/47032649503) · [Windows 新版运行](https://github.com/superhero-520/darner-lite/actions/runs/47034022134) · [工具包产物 15686351695](https://github.com/superhero-520/darner-lite/actions/runs/47032913101/artifacts/15686351695) · [提取与核验记录](bench-and-kit/RESULTS.md)

以上 Windows 构建、合成用例、超时和失败统计均来自托管环境。R9000P 的实际 WDDM 驻留、画面正确性、基础 FPS、1% / 0.1% Low 和 P99 帧时间需要同场景的本机测量。各验证产物保存的是阶段凭据。在有权使用的本地 checkout 生成两侧可执行文件时，保存所属工作树的源码 SHA、各自可执行文件的 SHA-256 和本地运行记录。[本地 A/B 构建工具](../../local-build-kit/README.md)

## 发布门禁验证

手动 dry run 在 main `e01f9e8` 上请求 `frozen-round1`、`publish=false`。审批清单缺少对应条目，verify 在选择获批来源时以 1 退出。publish 跳过，产物数为 0。结束后 GitHub 对该 tag 与同名 Release 的查询均为 404。上述结果只描述该运行及取证时刻。[运行 47037725892](https://github.com/superhero-520/darner-lite/actions/runs/47037725892) · [审批与端点凭据](release-47037725892/RESULTS.md)

## 最终 main 的 45 分钟 shader 验证

[Windows current 47037138314](https://github.com/superhero-520/darner-lite/actions/runs/47037138314) 同时检出源码与驱动 `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`，整体 **failure**。Release build、版本、帮助全部通过，EXE 19,985,408 字节，SHA-256 为 `67a3666122459f23bda702490379ba67dff2ba20615597bde0ca243ff8a60320`。Core 9 项通过，Policy、默认和 all-features Clippy 通过。rustfmt 返回 1，捕获 11,154 个格式差异段。[构建清单 15687680571](https://github.com/superhero-520/darner-lite/actions/runs/47037138314/artifacts/15687680571) · [完整验证 15688798818](https://github.com/superhero-520/darner-lite/actions/runs/47037138314/artifacts/15688798818)

工作区 Cargo 返回 101。shader 进程时限 2700 秒，实耗 1967.58 秒，结论 **failed**，退出码 101。其余 21 个进程的时限为 600 秒。已产生 libtest 汇总的组共 1442 通过、66 失败、38 忽略，逐项输出提供 66 个去重失败名称。Cargo 报告失败目标为 `-p darner-gpu --lib`, `-p darner-shader --lib`。[本轮简报](main-47037138314/RESULTS.md) · [逐进程记录](main-47037138314/verification/Workspace.json)
