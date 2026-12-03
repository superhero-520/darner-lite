# Darner-Lite 开发交接

本仓库只在 GitHub 维护 `main`。开发者在本地创建分支，核对上游重叠、检查许可、复现问题并按独立提交验证，再快进整合。运行 `git rev-parse HEAD` 可获得当前精确版本。整合始于 `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`。引擎固定 Rust 1.98.1，Cargo 锁定依赖。CI 在同一源码 SHA 上记录 MSVC、Windows SDK、Release EXE 的 SHA-256、具名核心回归及完整工作区结果。

## 已整合与待验证项目

| 来源 | 主线取舍 | 证据 |
|---|---|---|
| 首轮 `68cb7c8 → 48462ce` 和 `962e4b2 → 73c2124` | 五项已随 `73c2124` 进入原 main。包括 commit 压力下释放未提交的 ahead 缓冲、限制停泊空堆、RT 地址扫描去重、无复制的 shader key、定时输出 placement。此次未重复应用 | [架构与首轮结果](docs/low-memory/archive/round1/MEMORY-AUDIT.md) |
| 第二阶段四项，以 `43eaf14` 为基线 | 主线采用当前预算样本决定 park/promote 和按实际 HRESULT 报告 Close 失败。平滑预留策略需测 7.5–8 GiB 稳态；重录 OOM state prelude 需实卡在途读取及输出验证。这两项保留在本地候选 `f1505c0` | [逐项审查](docs/low-memory/phase3/budget-review.md) · [原生对照及四项补丁](docs/low-memory/archive/phase2) |
| 第三阶段内存与 CPU 开销 | 共享预算按已准入的块累计扣减；ahead 满池时跳过双分段 DXGI 查询；命令列表标签截取借用字符串；Host Copy 保留每帧小额传输的字节精度；捕获进程 GPU 引擎与 CPU 利用率 | [预算及并发回归](docs/low-memory/phase3/budget-review.md) · [帧时间归因](docs/low-memory/phase3-frame-attribution.md) |
| BCPack 与着色器测试 | BCPack 解码器、BC2 常量、黄金样本与 DirectStorage 按上游原样使用；CI 编译时校验原表，程序不读取运行时外部表。着色器回归区分默认 Wave64 和显式 Wave32；Early-Z 深度输出夹具实际写入所声明的 SV_Depth | [当前 BCPack 实现与权利边界](docs/bcpack.md) · [Wave 和 Early-Z 同机对照](docs/low-memory/phase3/shader-ci/RESULTS.md) |
| RT fault 页槽复用 | 满池后的所有权、旧列表重提、公平准入和多队列 fence 实验保留在本地 `experiment/rt-native-phase3`。实测 WARP 支持这些合成用例；真实游戏中旧页内容的可恢复性、命令引用和画面仍待验证。生产路径不启用页复用 | [WARP 原始数值与校验](docs/low-memory/phase3/rt-warp) · [原生作业](https://github.com/superhero-520/darner-lite/actions/runs/47047139874) |

4/6/8/16 GiB 合成预算与 Windows WARP 可以验证决策及引用顺序。R9000P 的基础 FPS、1% Low、P99、峰值内存、画面与分页仍需实机数据。最近核对的 CodeFloe 上游为 `6ff7e83a4728ff4fa2ab3904a296de116fa21da6`。其可选停泊堆碎片阈值和可选 TLAS fresh buffer 与本轮的并发额度、空池轮询和页所有权是不同路径；保留本地对照。上游 #340 的重复上传实验也在进行。[上游同步与安全预检](docs/low-memory/UPSTREAM.md)

## 构建、测试与复原

```powershell
cargo build --locked --release --target x86_64-pc-windows-msvc -p darner
.\target\x86_64-pc-windows-msvc\release\darner.exe --version
cargo clippy --locked --workspace --all-targets --all-features -- -D warnings
cargo fmt --all -- --check
cargo test --locked --workspace --no-fail-fast
```

在装有 MSVC x64 和 Windows SDK 的开发者 PowerShell 中运行。开发者在临时源码工作树运行 `python scripts/prepare-upstream-bcpack.py --repo .` 准备已获准使用的原始编译输入。上游 `include_bytes!` 将同一份表编入 EXE。格式、Clippy、核心及完整 Windows 作业分别保留实际结果，失败的工作区也有 CI 清单。R9000P 工具从合法的本地源码准备 A、B、C，复制种子存档并隔离运行目录，保留失败及重试。B→C 跨越上游修订；归因这四项修复时应另用 `43eaf14` 对照。[一键操作与恢复](docs/low-memory/R9000P-ABC.md)

原始独立提交和历史树保存在经空仓库恢复验证的本地 Git 备份中。完整备份含历史 BCPack 表，只能在授权环境内保存。主线保有审查过的文本补丁、作者与提交记录，以及原生测试结果。老的增量包、全部工作树及未采纳的实验可由本地快照继续开发。历史报告中出现的旧分支名为记录当时的引用。GitHub 分支删除无法清除 main 祖先中的原表；可见性变更及历史重写须另行授权。[分支盘点](docs/low-memory/phase3/BRANCH-AUDIT.md) · [历史分发审计](docs/low-memory/archive/phase3/audit/RIGHTS-AND-CONTAINMENT.md)

下一步在 R9000P 做冻结场景与过场的 A/B/C 快测，再测为期一小时的稳定性；按 CPU 工作、队列等待、Host Copy、PSO 编译和分页事件归因。独立开发 RT 实验，继续调查 WARP 适配器、剩余 shader 断言及完整工作区失败。引擎 Release 需要源码、依赖及二进制的许可审核和同一 main SHA 的通过记录。[发行门禁](release/README.md)

## 取得本次检出的原生结果

在本仓库运行以下命令。按 SHA 选择 `windows.yml`，避免把冻结版本、脚本验证或前一次推送误认成当前版本。完整组即使有失败也会尽量上传 `Workspace.json`，其中保留通过、失败、忽略名称和异常进程。与旧 `main` 的 66 个失败名使用相同的集合口径；崩溃或未报告的测试需单独标记。旧版完整清单位于 [archive/phase2](docs/low-memory/archive/phase2/reports/native/main-47037138314/verification)。

```powershell
$sha = git rev-parse HEAD
$id = gh run list --workflow windows.yml --branch main --commit $sha --limit 1 --json databaseId --jq '.[0].databaseId'
gh run view $id
gh run download $id --name "verification-current-$sha" --dir "verification-$id"
```

## 发行策略

面向用户仅发布 Windows x64 原生 `darner.exe`。Release 描述列出源码 SHA、可执行文件 SHA-256 和变更。开发脚本用于维护者的回归测试。旧工具包发行与对应远端标签已撤下。原生检查使用上游的 1,076 个独立参考向量。公开包含原表的 EXE 还需要单独的权利人授权、相应源码的可分发性和完整 Windows 验证。[发行检查](release/README.md)


`release/approved.json` 仍为空。2026-11-23 上游所有者的打包例外不授予下游分发这份表的权利；没有据此签发模拟器 Release。旧的外置表试验和其历史 CI 回执仅作归档。继续开发的重点为在 1080p、相同画质和关闭插帧的条件下确认帧时间瓶颈，不再开发替代 BCPack 实现。
