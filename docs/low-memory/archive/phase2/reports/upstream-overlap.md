# Darner 上游重叠审查与 RT 实机验收

审查源码固定在 CodeFloe main 的 `de8d4200653806ef26af3999f703efc05b0d5b6e`。文中的行号均指该提交。源码链接使用公开只读 raw API，8 个返回文件均与本地 Git 对象逐字节相符。公开讨论单独核查，页面后续可更新。所有探针使用合成数据。此次没有采集 R9000P 游戏或 WDDM 性能数据。[上游提交](https://codefloe.com/TrustNo1/Darner/commit/de8d4200653806ef26af3999f703efc05b0d5b6e)

## P0 · RT 地址缺页与设备移除

**#31 是仍开启的 issue。** 公开 issues API 返回正文和 8 条评论，公开 pulls/31 API 返回 HTTP 404。首报来自 4080 SUPER 16 GB、5800X、64 GB、Win11。表格第 4、5 次分别在 23、39 分钟由用户手动停止，仍存活。若干移除发生在本地用量低于预算时。作者在补充中指出 CPU 侧环形日志只记了部分操作，不能据此还原移除时 GPU 正在执行哪条命令。[正文及逐次数据](https://codefloe.com/TrustNo1/Darner/issues/31) · [作者更正](https://codefloe.com/TrustNo1/Darner/issues/31#issuecomment-625978)

同帖的 4090 报告中，分别关闭 traversal lift 或 refit 仍遇到 0x887A0005。另一次 debug-layer 运行有资源状态类错误，DRED 未给出 page fault。GBV 评论报告 compute SRV 的预期 TEXTURE2D 与实际 TEXTURE1D 不同，发布评论时该次运行仍在进行。已有材料足以安排受控分组，尚未给出从 BY-ADDRESS 页上限到设备移除的因果证据。另有一例 RTX 3060 12 GB crash fragment，显存规格与 R9000P 的 6 GB 不同。[4090 的两组对照](https://codefloe.com/TrustNo1/Darner/issues/31#issuecomment-629832) · [DRED 和资源状态](https://codefloe.com/TrustNo1/Darner/issues/31#issuecomment-629812) · [GBV 报告](https://codefloe.com/TrustNo1/Darner/issues/31#issuecomment-630241) · [其他显卡报告](https://codefloe.com/TrustNo1/Darner/issues/31#issuecomment-626592)

- 上游 `c758153` 和 `de8d420` 提供硬件 RT 排除开关。BLAS=0 跳过 BLAS 构建和 refit 并遮蔽实例。TLAS_INSTANCES=0 保留 BLAS 构建，将 TLAS 建空。REHYDRATE=0 忽略重建回来的静态几何。实现分别在 `hwrt.rs:2942`、`:3947`、`:4619`。它们改变画面，仅用于定位。默认路径照常构建。[BLAS，第 2942 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/hwrt.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [TLAS，第 3947 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/hwrt.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [rehydrate，第 4619 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/hwrt.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e)
- 翻译着色器的 BY-ADDRESS 路径按帧读取反馈。`memory.rs:950` 只在已计费页数小于上限时准入，而 `:274` 在页数等于上限时即停止回收。`:984` 在有新页持续被拒时仍声称游戏页现已就绪。`962e4b2..de8d420` 这份源文件无改动。实验分支 `84cbca4` 增加已采样警告中的 `unmapped / charged / limit`，`6ab879d` 增加独立的周转契约模型。运行时物理槽位复用仍待实现。[接收反馈，第 947 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/memory.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [回收门槛，第 271 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/memory.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e)
- 已合并 #320 为成功的 XMem 64 KiB 映射建账，针对已解除映射的 placed texture 延迟回收。`stream_retire.rs:69` 的实际启用条件是显式设置 `DARNER_STREAM_RETIRE=1`。页大小相同，但其 generation 和 fence 没有覆盖 `Memory` 的 GPU 目录/arena 别名、可重复提交的旧命令列表或仅存于 arena 的写入。上游 `Memory::release` 在 CPU 锁内立即将偏移交给 free list，清除 CPU 目录；`gone` 另有目录写通知，`retire_faults` 自己未发。直接以年龄或 XMem fence 强制周转会缺少所有权及可见性保证。[#320](https://codefloe.com/TrustNo1/Darner/pulls/320) · [实际默认值，第 66 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/stream_retire.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [RT 槽位释放，第 614 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/memory.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e)

## P1 · 动态显存预算与纹理驻留

#247 对小卡保留余量，#215 是跨消费者预算管理规划。`host.rs:1815,1842` 在 7680 MiB 处一次性去掉默认 512 MiB 保留量。新上游仍在 `pool.rs:1197` 由绘制线程设置全局预算，清理线程 `:68` 和 `resource/park.rs:173` 用它解释一次新的使用量采样。候选 `be80bd3` 将余量逐步释放，`d557a35` 将同次 DXGI 采样的预算传入决策处。已合并 #317 修复装饰纹理的 committed fallback 和非 OOM 创建失败后的回退。开放的 #197 在同一 park 文件调整 worker CPU 亲和性。两者都保留上述预算决策。[#247](https://codefloe.com/TrustNo1/Darner/issues/247) · [#215](https://codefloe.com/TrustNo1/Darner/issues/215) · [预算函数，第 1842 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/host.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [park worker，第 173 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/resource/park.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [#317](https://codefloe.com/TrustNo1/Darner/pulls/317) · [#197](https://codefloe.com/TrustNo1/Darner/pulls/197)

## P2 · 传输、命令记录恢复与 Close 错误

#258 的后台纹理上传已经在记录失败后检查设备、换新命令对象，实际 copy 完成才发布纹理。`texture/ahead.rs:431` 明确说明 Close 失败的 list 不能 Reset。不同入口的状态 prelude 仍在 `host.rs:14099–14105` 只换 allocator，用同一 list 再录。`host.rs:12956–12960` 将普通 list 的 Close OOM 直接归因于 PC 内存不足，将其他 HRESULT 一概归为命令无效。候选 `7e58ddf` 针对前者整对更换，最多重录一次，`33509af` 针对后者保留实际 HRESULT 和恢复阶段错误。#198 的 scratch placement 和 submission 内 refresh 开关、#330 提议的分块上传均在其他路径。开放 #322 改同一文件的 `record_preludes` 调度，公开 diff 未改 `HostList` 的 OOM 重试体。若 #322 合并，须复核 prelude 工作线程持有的计划、旧 pair 的延迟释放及提交顺序。[纹理上传恢复，第 431 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/texture/ahead.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [prelude 重试，第 14098 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/host.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [普通 Close，第 12956 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/crates/darner-gpu/src/host.rs?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [Reset 文档](https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12graphicscommandlist-reset#remarks) · [#258](https://codefloe.com/TrustNo1/Darner/pulls/258) · [#198](https://codefloe.com/TrustNo1/Darner/pulls/198) · [#322](https://codefloe.com/TrustNo1/Darner/pulls/322) · [#330](https://codefloe.com/TrustNo1/Darner/pulls/330)

## P3 · 配对测量与原生验证

上游 `scripts/bench.ps1:9–50` 已支持同一存档、固定录制路线、真实 present 帧时间/P99、可选闪烁检测和日志，注明跨运行共享 shader/pipeline 缓存。`scripts/lowspec-audit.ps1:29–42` 已按秒记录系统 commit、page reads、进程 WS/private bytes。公开 fork 的 `3619882` 为两二进制分配彼此隔离的 cache/save，交替 AB/BA，冷、暖、转场、长跑分别保存。fork 的 windows-2022 工作流覆盖构建和命名测试。冻结上游无 `.github/workflows`，开放 #325 是单个慢帧分解。不同工具可以共用同一呈现窗口，需保留各自采样范围，托管运行器的构建结果无法给出笔记本的帧时间和画面结果。[上游基准，第 18 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/scripts/bench.ps1?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [低配采样，第 29 行](https://codefloe.com/api/v1/repos/TrustNo1/Darner/raw/scripts/lowspec-audit.ps1?ref=de8d4200653806ef26af3999f703efc05b0d5b6e) · [fork 配对工具](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/docs/low-memory/Invoke-DarnerPair.ps1#L43) · [fork 原生工作流](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/.github/workflows/windows.yml#L19) · [#325](https://codefloe.com/TrustNo1/Darner/pulls/325)

## 本次实际重跑

| 真实函数、合成输入 | de8d420 | 候选 |
|---|---|---|
| RT 页上限 2、16，有效的新页连续请求 1,000 帧 | 两组均为 0 次映射尝试、0 次回收，分别有 951、996 帧存在符合年龄条件的页。该探针通过即复现饱和 | 本次未另测候选的 RT 运行行为 |
| 7679 与 7680 MiB 在 120 个样本中交替 | 准入翻转 119 次，候选边界回归在原树失败 | `d557a35` 工作树 0 次翻转，3 项测试通过 |
| 上次 draw 预算 8192 MiB，本次预算 4096/6144 MiB，用量 4000/5900 MiB | 均计划晋升最多 256 MiB | 均计划移出最多 256 MiB。预算恢复时两个版本反向表现，稳定 16 GiB 对照一致。3 种设置通过 |

将下方三个示例目录替换为你本机相应 checkout 的路径。第一项从独立的干净 checkout 读取上游代码。预算脚本在 `d557a35` checkout 运行并以 `de8d420` 为对照。工具链为 Python 3、Git、rustc。实际帧时间、提交量、PCIe 流量和画面不在合成探针输出中。

```sh
python3 ./round1-evidence/rt-fault-probe.py ./upstream-de8d420
cd ./budget-d557a35
python3 docs/low-memory/phase2/test_budget.py de8d420
python3 docs/low-memory/phase2/test_park_sample.py de8d420
```

## R9000P 原生 RT 验收清单

1. 确认实际 D3D12 adapter 为 RTX 3060 Laptop。记录两构建 SHA/配置、Windows/驱动、独显标称容量、DXGI Local/Non-Local 预算和用量、物理内存/commit、ReBAR 状态、电源模式。锁定 1080p、同一 RT/画质、FG 关闭、本地合法同一存档及固定路线。每条证据保留启动时的有效设置。
2. 先分别记录默认硬件 RT、仅软件 BVH 和 RT 关闭的对照。对 #31 的开关每次只改变一个，分别记录是否到达世界、场景时长、移除代码、驱动移除原因、DRED page-fault/breadcrumb/debug layer。BLAS/TLAS 置零等运行应标为预期缺失光追内容的诊断组。GBV 单列，记录采样结束时是否仍运行。
3. 在确实执行 BY-ADDRESS 的组检查 fault 日志是否出现，记录反馈数、仍 unmapped、charged、limit、队列与 submit/complete。可在单独诊断组设小 `DARNER_RT_FAULT_MB` 促使达到上限，保存相同合法地址重复未映射的序列。CPU 目录观测与 GPU 可见状态分别记录。未进入该路径或未触顶应标作未覆盖。
4. 将来若在运行时复用槽位，先用自制 D3D12 fixture 在直接与计算队列各保留能再次提交的旧录制，用复制队列发布目录。两个逻辑地址写入不同哨兵字节，在旧录制待提交、再次提交、任一队列尚未完成、失效目录尚未对每个消费者可见、源数据无法重建时均应保持旧内容并拒绝复用。解除所有阻塞后回读新旧绑定结果，核对哨兵、目录 epoch、隔离中的槽位始终计入预算。注入失败的 fence/device removal 时应继续阻止复用。启用 debug layer 和 GBV 检查 descriptor、状态和生命周期，再单独测关闭诊断的常规负载。
5. 默认画质运行至少覆盖转场、同一冷/暖路线和一段长跑，报告真实 present P50/P95/P99、1%/0.1% low、缺纹理/黑块/闪烁、远近景反射与阴影、崩溃或手动停止的曝光时长。用同段时间对齐 Local/Non-Local、commit、队列滞后与 fault 序列。保留无法区分的原因。合成模型和诊断字段目前均未证明可以启用生产槽位回收，也未解释目标设备的 3–7 FPS。
