# Darner 内存架构与第一轮审计

审计基于 CodeFloe 的 `TrustNo1/Darner`。首次取得的 `main` 为 `a5944af`。开发期间上游合入 #187，涉及着色器翻译和一个参与缓存键的设置。五项修复已重放到 `68cb7c85677733919455b75e8c8ea06821ea3177`，独立分支均以该提交为直接父提交。下文文件路径相对 Darner 根目录，除特别说明外指最终基线。构建与模拟结果见 [交接记录](https://github.com/superhero-520/darner-lite/blob/522910165080e2457e2cc7ac0bda90bb7effe056/docs/low-memory/archive/round1/HANDOFF.md)。随后抓取的上游 `962e4b2` 与这五项修改的交互见[上游变更复核](UPSTREAM-DELTA.md)。

## 资源流向

Darner 在 Windows 上直接运行标题的 x86-64 代码。标题使用统一内存语义，宿主 D3D12 设备需要在不同内存域之间维持同样的可见性。图中的块表示所有者和流向。

```mermaid
flowchart TD
    A[标题分配与原始地址] --> B[darner-hle xmem / VM 与 section views]
    B --> C[shadow / CPU 镜像与写监视]
    A --> D[resource / 标题资源和视图]
    C --> E[send / 提交拥有的上传快照]
    D --> F[texture / staging 与布局转换]
    E --> G[D3D12 列表 / CopyBufferRegion]
    F --> G
    G --> H[卡端 buffer 与纹理 / DEFAULT 或放置堆]
    D --> I[描述符和命令列表持有资源引用]
    H --> J[需由 CPU 看见的写入 / readback 与 landing]
    J --> B
    I --> K[queue / 提交与 Fence 完成]
    K --> L[归还 scratch、readback、空闲块及延迟销毁]
    M[DXGI Local 与 Non-Local + 主机提交量] --> N[admission、池容量及纹理驱逐策略]
    N --> E
    N --> F
    N --> H
    O[运行时 shader 容器] --> P[shader_cache / 编译与转换磁盘缓存]
    P --> Q[pipeline / PSO 与驱动 library]
    Q --> I
```

| 对象 | 创建、所有者和释放点 | 压力下可做的工作 |
| --- | --- | --- |
| 系统内存、标题地址、几何数据 | `darner-hle/src/modules/xmem.rs` 的 `virtual_alloc/map_pages/commit/unmap` 管理虚拟地址和物理页视图。几何、索引、常量可按地址被 draw 读取，`shadow.rs` 实现镜像和窗口，`memory.rs` 持有 by-address 页、arena 和打包 RT 结构的所有权计数。 | VA 预留、页提交、Working Set 分开计量。标题仍能写入或多个地址仍能别名同一页时，不能只凭年龄丢弃。 |
| 预建 GPU 资源、纹理堆及空闲段 | `ahead::fill` 创建已就绪的 64 KiB shared/card 对象，`shared()/card()` 转交所有权。`pool::take_from_with_growth` 先在堆块切片，`Pool::give/reclaim` 在休整期后合并并归还空块。 | 从未发布的预建资源可直接回收。局部碎片要区分“空闲字节”与“最大连续空闲段”。停建空块仍允许需求侧增长。 |
| Upload、staging、readback | `upload::Upload::new/drop` 管理列表使用的低地址缓冲。`texture::upload_from` 和 `pool::staging` 准备纹理上传。已录制列表和传输持有 backing。`Host::recycle_read_backs` 归还完成的读回。 | 拷贝完成、CPU 可见、Fence 完成是不同的时点。GPU 写回、上传重试与描述符引用限制了回收范围。 [缓冲与压力细节](BUFFER-AUDIT.md) |
| 纹理、附件及描述符 | `resource::{create_committed,create_placed,try_host_texture,host_copy}`、`HostTexture`、`HostHeap` 接力。缓存项、视图和在途列表可各自持有 Arc。`let_go_idle`、`Drop for Resource`、`host::retire` 分阶段卸载。 | 从不再使用、可重建且引用允许的副本起步。检查被重新使用的地址、附件和 UAV 所有权；盲目按表项数驱逐有可见错误风险。 [纹理和 PSO 专项](CACHE-AUDIT.md) |
| Shader 与 Pipeline | shader 容器进入 `pipeline.rs`，`shader_cache::cached` 接入 darner-pipeline 的内容寻址缓存。`pipeline/library.rs` 装载、保存和裁剪驱动库，异步建管线需要保活其输入。 | 这次去掉计算缓存键的临时整容器副本，沿用原有 fingerprint、转换格式与磁盘命中路径。 |
| 同步与延迟释放 | `queue.rs::execute → list::detach / detach_parts → Host::submit`。一般资源经 `host::retire/retire_resource → bury(finished)`，UAV 大小桶有独立的完成批队列。 | Fence 加既有余量后再归还。通用队列只清连续就绪前缀，#289 有观测点；UAV 队列逆序处理已由 #279 修复。 |

源码位于 `crates/` 下的相应 crate。平台架构、内存域与既有实验记录见 [architecture](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/docs/architecture.md)、[memory-separation](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/docs/memory-separation.md) 和 [windows-memory](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/docs/windows-memory.md)。

## 预算与驻留

- `host.rs::video_memory_with_windows_budget` 使用同一个适配器、节点 0 分别调用两次 `IDXGIAdapter3::QueryVideoMemoryInfo`。Local 的系统预算、按 `planned_budget` 计算的内部预算、Non-Local 预算分别保留。小预算设备自动留余量；显式 cap 可限制内部规划。两次调用是顺序快照。未发现预算变更事件注册。
- `Host::video_memory_groups` 获取两个段各自的 Budget、CurrentUsage、AvailableForReservation、CurrentReservation。`residency::class_of/placed` 从 D3D12 堆属性统计分配类别。`GPU_UPLOAD` 的 CPU 可映射性、`CUSTOM/L0` 的共享访问和 `DEFAULT` 的分配类别不能单凭 bytes 相加推算出本地驻留。DXGI 提供进程段级统计，WDDM 的实际逐资源迁移需 ETW 取证。
- `resource::room_weighing/room_for_first_upload`、`shadow::window_admission`、`pool::park_card_room/park_shared_headroom` 管理不同类的新建许可。`host::vram_keep_below` 和 `resource/texres.rs::plan` 提供回收区间或带状态的滞回。路径选择受当前开关和资源类型影响。兼容性测试应包括预算突然下降及压力解除，静态显卡型号无法覆盖这两种状态。
- `resident/resident_soon` 走同步 MakeResident 或带 Fence 的 EnqueueMakeResident。全局提交压力来自 `residency::next_pressure/refresh/critical_commit`。作为策略输入的可提交量可包括估算的页文件增长空间；实机脚本通过 Windows GetPerformanceInfo 另记当前系统提交量与限制。物理可用量和提交余量有各自的阈值。
- `pool::park_on` 在开关未设置时关闭，而 `apps/darner/src/play.rs::SETTINGS` 在标准 `play` 启动路径设置 `DARNER_TEX_PARK=1`。是否发生 parking 还取决于 Local 与 shared 各自的余量。本轮通过在 parked 共享池施行它自己的空块上限，把已有预算结果落实到实际分配点。新的全局 Low Memory Mode、所有 GPU 资源统一驱逐、异步预算通知均留待证据支持。现有策略已区分多种内存域，再叠加一个全局模式需要先量化它解决的剩余问题。

## 提交、传输与帧尾

`shadow::refresh` 查找脏区，`host/send.rs` 打包并录制 buffer 传输；纹理还可能经过 detile。可选的 `host/upq.rs` 用 COPY 队列 Signal 并让 DIRECT 队列 Wait；依赖和失败回退由调用者维护。`texback.rs` 在录制读回与回写时校验对象/地址，`Host::settle` 等待并处理必须对 CPU 可见的数据。移除这些等待会改变程序行为，尚无证据能在目标场景中省掉它们。

P4 本轮修复了一个可准确计数的 CPU 热点。旧 `Memory::land` 在同地址替换打包 RT 结构时删除、重插元数据，每次又把地址加入 `packed_order`。`look_again` 遇到仍在使用的地址就继续读取 header。在一个地址反复替换、另一个地址保持活跃的输入上，扫描量随替换次数增长。新 `record_packed` 只为首次出现的地址登记扫描槽，发现结构已消失时同一次 sweep 移除槽和条目。页保护计数仍按替换前的长度扣减，沿用原有的缓冲地址、复制操作和 Fence 规则。这个结果适用于执行这条打包 RT 路径的工作负载。

## 诊断口径

| 指标 | 来源及解读 |
| --- | --- |
| Local/Non-Local 的使用和预算 | `bench.rs`、`host/frame_log.rs`、五秒 placement line。区分 OS 预算、内部计划线、样本年龄和进程用量。应用预算 cap 模拟的是策略输入。 |
| Working Set、Private Bytes、Commit | 帧 CSV 每 16 行采进程，每 32 行采系统。PowerShell 每约 2 秒独立采样，停帧时仍记录。采样峰值可能低于瞬时峰值。 |
| 池的 backing、已用、空闲和驱逐 | `pool::ledger_line/BlockCensus`、ahead 回收日志、`tex_let_go/tex_remade` 及 staging 字段。整池归还量、回收后的重新创建和纯缓存命中是不同事件。 |
| 资源创建、销毁与分配拒绝 | placement 账本按堆类累计创建。看 D3D HRESULT、memguard、各池自己的拒绝与延迟释放计数。没有覆盖所有分配入口的统一 OOM 计数；一次驱动拒绝可能触发数次回退，不将日志行数直接当 OOM 次数。 |
| Shader/纹理缓存 | `shader_hits/shader_misses` 是 Shader 缓存。`tex_remade`、待上传槽和复建后的命中可反映驱逐代价。第一轮没有定义跨纹理全部访问的“命中率”，分母需明确。 |
| 复制、Fence、GPU 时间 | `copies_mb` 计准备阶段 title→host，`tex_refresh_read_mb` 计扫描/哈希，`copyback_mb` 计写回。`waited_card_ms` 计线程等待，可能和其他耗时重叠。GPU 时间戳异步读取，按 `card_read_upto_present` 对齐。PCIe 总流量和 WDDM 换页不能由这些列求和得到。 |
| 基础帧时间 | 限定无插帧、同步 present 的同一场景。帧 CSV 记录逐帧区间，写入队列有界。分析脚本检查行缺失、遮挡/呈现失败和测量边界，输出真实渲染吞吐以及 P50/P95/P99/P99.9。1%/0.1% low 采用相应分位帧时的倒数。|

## 相关上游工作与下一轮优先级

已读取上游贡献规范、架构、内存分离与 Windows 内存文档，检索 CodeFloe 公开 issues/PR 和开放 PR 的文件清单。相关工作包括 [#269 的共享预算底线](https://codefloe.com/TrustNo1/Darner/pulls/269)、[#283 的池锁外释放](https://codefloe.com/TrustNo1/Darner/pulls/283)、[#289 的退休队列诊断](https://codefloe.com/TrustNo1/Darner/pulls/289) 与 [#302 的上传顺序](https://codefloe.com/TrustNo1/Darner/pulls/302)。历史记录中的其他卡、配置、标题及运行数据只用来指引代码阅读。

1. 在 R9000P 复现原先的渲染路径，对齐 1080p 输出、内部渲染尺寸、场景、缓存冷暖与驱动，使用同一套 A/B 采样。先确定慢帧落在 CPU 准备、GPU 执行、等待、缺页或编译的哪个时间段。
2. 若 Local 使用逼近 Windows 原始预算且换页与慢帧同时出现，为同一段运行采集 WPR/GPUView 的 DxgKrnl paging/queue 时间线，再比较预算通知和已有轮询采样的响应延迟。驱逐策略的评价还应包含重载量与渲染正确性。
3. 若 Private Bytes 与 commit 持续上升，区分存活资源、空堆、不可用的碎片、arena 高水位、在途 Fence 和 shader 强引用。用 `DARNER_RETIRE_ORDER_DIAG=1` 的 blocked/overdue 数据判断通用 retire 队列是否值得处理；比较早清理与复建成本。
4. 若长期分配拒绝仍然可复现，按失败入口区分“主动推迟”和“驱动确实失败”。对比固定冷却与封顶的指数退避，在相同输入下同时测重试次数和恢复到首个可用资源的时间。首轮没有改变上游的重试延时或添加全局 OOM 状态。
5. 对单项和集成版本分别做长时间场景切换、窗口重建、失焦/恢复与高显存对照。检查黑块、闪烁、贴图丢失、device removal 和驱逐后重新加载，保存采样时间。同条件图像与长稳数据决定是否进入上游合并评审。

## RT fault 页达到上限时的独立发现

核对 `memory.rs::Memory::take_faults` 后还发现一个与扫描槽重复无关的问题。fault 集合只有一个增加点，条件为 `len < limit`，而 `Faults::retire` 只在 `len > limit` 时选择旧页。在同一固定预算下，达到上限的新故障页无法通过这条路径替换旧页。两槽诊断模型与 1 MiB（16 槽）实际最小配置都重现了这个边界：连续 1,000 个合成帧中对下一页的映射尝试均为 0，即使有旧页符合已有的年龄/所有权条件。显式归还一个旧槽后同一请求被接纳。[探针记录](checks/rt-fault-capacity.log)

这是已确认的准入逻辑问题，影响有 fault 回收需求的按地址 RT 内存路径。直接改动大小比较会激活原先很少或无法执行的回收分支。需要先确保 GPU 页目录可见更新、已提交读者的完成序号和 arena 槽复用次序都正确，再验证流式重用下的 RT 画面。五份待评审补丁保留当前回收边界。该问题在 R9000P 原故障场景中的发生频率未知。
