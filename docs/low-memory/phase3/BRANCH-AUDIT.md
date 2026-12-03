# 分支合并前的内容与恢复审计

2026-12-03 北京时间 14:09 的只读快照记录了 GitHub 实际公布的 14 个分支、0 个标签，默认分支为 `main`。下表固定在删除前，保留服务器返回的完整提交 SHA。“独有”是此头可达且当时所有其他远端头均不可达的提交数，按 Git 对象计。独立提交可以有相同补丁，独有数为零的分支也可能是有用的历史基准。保留位置按第三阶段整合树与私有恢复演练分别说明。

| 原远端分支 | 原提交 SHA | 独有 | 内容及保留位置 |
|---|---|---:|---|
| `main` | `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9` | 24 | 整合前的 Windows 构建、基准工具、审批门禁与 shader 超时策略。原生可执行文件摘要及 45 分钟 shader 检查在 `docs/low-memory/archive/phase2/reports/native/main-47037138314/`。 |
| `perf/low-memory-round1` | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` | 5 | 基于 `68cb7c8` 的五项冻结修改，是原生 A/B 的 B。整合树的 `scripts/restore-frozen-round1.py` 可用已授权的原基线和五份原提交记录重建精确 SHA。 |
| `perf/low-memory-round1-962e4b2` | `73c2124c0106292b0267b76ccdbb097597665255` | 0 | 五项修改在较新上游的重放，是旧 main 的直接祖先。审查差异见 `archive/round1/patches/round1-962e4b2.diff.txt`。 |
| `perf/review-ahead` | `5c83cedcd32362e0cf35e6eefca6e633f23494f8` | 1 | 关键 commit 压力下回收尚未发放的预备缓冲。已在 main 的 `95124ba` 集成，独立补丁为 `archive/round1/patches/ahead.patch.txt`。 |
| `perf/review-parked` | `53a45022992ceb30bedaf8b61675878017916ebb` | 1 | 使提前创建的空显存块遵守驻留池上限。集成为 `e293380`，独立补丁为 `parked.patch.txt`。 |
| `perf/review-placement` | `01b1e32a6aaf0dcfcd5eab6c0324261a3ef54760` | 1 | 修正持续渲染会推迟内存放置诊断的问题。集成为 `73c2124`，独立补丁为 `placement.patch.txt`。 |
| `perf/review-rt-sweep` | `8a4a6d3f11ce92276e7c39edc7601ed064a1d837` | 1 | 同一 packed RT 地址保留一个巡检项。集成为 `b1ad4af`，独立补丁为 `rt-sweep.patch.txt`。 |
| `perf/review-shader-key` | `ded69e94d00ab3a501ac640243235b4a4dd42867` | 1 | shader key 按片段哈希，保留已有缓存键。集成为 `4fb474e`，独立补丁为 `shader-key.patch.txt`。 |
| `review/round1` | `cc4aa6f12cdae6b36742a6e2c6354063f0cc8936` | 2 | 孤立历史保存首轮合成探针、补丁、PR 草稿与原生前的测试记录。可审查材料在 `docs/low-memory/archive/round1/`。完整原树和其原始打包文件留在恢复点。 |
| `review/phase2` | `3202918c0854f9a99088ddd568ce31fd7bc086a6` | 0 | 第二轮预算/传输补丁与 Windows 证据在 `docs/low-memory/archive/phase2/`。十个提交的孤立证据历史在 `review/phase3` 的祖先中，包含构建包与测试回执。 |
| `review/phase3` | `69ce3322142e867ca04220690d2704d09895ca85` | 1 | 新增对各 ref、ZIP、Git bundle 及嵌套内容的逐对象检查。审计源码、清单与权利说明在 `docs/low-memory/archive/phase3/audit/`。 |
| `ci/phase3-shader-validation` | `44ee23d69e47d1ca887f2040a8b6bed046d3cd7a` | 2 | 用独立工作流比较 wave / depth 修复，记录 SDK 验证、可用硬件、每角色输出，保护 Windows 补丁换行。整合树含 `scripts/gpu-diagnostics.py`、对应工作流及 shader 回归。首份备份亦保留快进前 `ad99bd413c8f57b747aaea6b9528f724561690c1`。 |
| `experiment/rt-fault-protocol` | `bd547af03362e15531c2aedf98483cd12ad49c25` | 0 | 实验根含五项所有权模型测试及两份追踪修补。它是后续 WARP 实验的祖先。边界说明保存在 `archive/phase2/experiments/rt-fault-recovery.md`，完整独立实验保存在私有恢复点。 |
| `experiment/rt-native-phase3` | `d44a2e32bd9a15a104003f88907d1cfb09b3fde4` | 4 | Windows WARP 上实际验证旧命令列表再提交、三个独立队列发布、版本化目录和旧目录别名负对照；Linux 通过 5+3 项所有权与有界准入测试。运行时仍缺少实际页数据可重建的证明。源码、工作流、重跑方法和英文说明保存在私有恢复点。 |

表中的 `archive/` 位于 `docs/low-memory/` 下。首轮五个独立补丁同在 `archive/round1/patches/`。旧主分支与七个 `perf/` 分支在旧树和历史均可达 77,982 字节的上游公共表。其余六个孤立根或延续根属于审查、CI 与实验；远端分支删除只改变引用，不会撤回既有克隆、Git 对象、缓存或外部存档。[权利审计](../archive/phase3/audit/RIGHTS-AND-CONTAINMENT.md) · [WARP 实测](https://github.com/superhero-520/darner-lite/actions/runs/47047139874)

## 本地开发引用

远端分支以外的本地工作按 Git 公共对象仓库分别取证。本地同名分支允许指向不同版本。完整快照保存每个原始 ref 名、符号引用目标、对象 SHA、工作树 HEAD 及额外提交。以下是去向索引。

| 本地分支 | 内容与处置 |
|---|---|
| `candidate/memory-phase2`、`perf/budget-phase2`、`perf/transfer-recovery` | 第二轮候选、预算边界/纹理采样和 Close 恢复。各补丁与验证报告保存在第二轮归档；整合与实验的取舍见阶段交接。 |
| `candidate/phase3-budget`、`review/phase3-budget-main` | 停放纹理的 Non-Local 约束、满池查询及各自回归。已选择的修复经整合提交保留。 |
| `phase3/external-bcpack`、`phase3/frame-attribution` | 外置表加载/独立 golden 测试，逐帧传输精度、队列计时、CPU/GPU 归因。对应源码与测试已整合。 |
| `phase3/ci-fixes`、`ci/isolated-gpu-diagnostics`、`ci/shader-test-window`、`ci/windows-ab` | 原生测试驱动、隔离 GPU/shader 用例和分阶段时限。按 SHA 保存原始实验驱动，已选用的检查位于 `.github/workflows/` 和 `scripts/`。 |
| `phase3/r9000p-abc`、`tools/r9000p-phase2`、`tools/r9000p-pair-report`、`tools/r9000p-low-tail` | 三版本/此前的双版本测量、独立存档与慢帧统计。历史工作树、产生的提交和工具均可从本地恢复，实际硬件跑分需在相应设备采集。 |
| `experiment/rt-fault-recovery` | 位于引擎源码树上的实验性观测与周转模型；独立实验另有两条原远端 ref。保留在私有恢复点。 |
| `docs/phase2-handoff`、`release/verified-promotion` | 双语交接、审批及发布流程，主线保留已采用的入口。 |
| `sync/low-memory-73c2124c0106`、`sync/low-memory-de8d42006538` | 两次不同上游基准上的回放与冲突检查；本地归档保留其 SHA。 |
| `phase3/integration` | 构建单 main 的开发线。它在审计期间继续前移，最终保全核验需以最终提交后的新快照为准。 |

## 恢复核验

对 14 个远端头的完整保护在两个本地恢复点实测。第一次归档了远端 shader 驱动的旧 tip，再次执行后归档了表中快进后的 tip。第二次完整包计 8,566,529 字节，SHA-256 为 `988ed311b261f3f9dae4838697a4e2f6856f0f7b448aa894b427696196aab8b7`。它在空的 bare 仓库恢复了 175 个备份引用、449 个独立提交，所有 SHA 匹配，`git fsck --full --strict` 通过。恢复仓库没有 alternates。完整包保留历史受限表，只在本机保存；也不会成为 Release、Actions artifact 或 Git 附件。

另行试制的增量包恢复了表中全部 14 条远端引用。接收方须先合法持有 `68cb7c85677733919455b75e8c8ea06821ea3177` 与 `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc`。增量包有 613 个传输对象，遍历其还原后的 blobs 及嵌套 ZIP、bundle 未发现已知表对象或完整表字节，禁止夹带 Git 二进制补丁。给空仓库先导入这两个前置再导入增量包后，全部 ref 身份匹配，严格 fsck 通过。该快照增量文件大小为 440,141 字节，SHA-256 为 `5dc692fa3a60e6dcaff782698061ff8024dfef3bc11604cc35fcc1e1bfc4e8df`。检查仅涵盖已知对象与这些容器格式。增量包及全量包均未附入源码。
