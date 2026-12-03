# 纹理、CPU 镜像与管线缓存

审计基线为 CodeFloe `main` 的 `68cb7c85677733919455b75e8c8ea06821ea3177`。本报告固定到该提交行号。初始 checkout 为 `a5944af`。上游更新在 `KEYED` 中增加了 `DARNER_LDS_ISOLATED_ADD`，新基线与独立修复 `ded69e94d00ab3a501ac640243235b4a4dd42867` 都保留此设置。缓存键临时分配一项有云端复现和修复数据。其余生命周期来自源码，R9000P 上各类资源的数量、峰值与帧时间贡献仍待测量。

CodeFloe 链接固定到审计提交。离线查行号可在 Darner checkout 中运行以下命令，将文件名和行号替换为链接中的值。

```bash
git show 68cb7c85677733919455b75e8c8ea06821ea3177:crates/darner-gpu/src/resource.rs | nl -ba | sed -n '7761,7799p'
```

## 一张纹理有哪些持有者

| 阶段 | 谁持有数据 | 复用、失效或释放条件 |
| --- | --- | --- |
| 标题提供地址和资源描述 | `Resource` 记录标题 backing。`texture_at` 为视图取得资源对象 | 默认先清除描述中两个填充字，再按地址和描述查 `PLACED_TEXTURES`。兼容的 GPU 写入资源可直接作为视图来源。相同地址也可能有不同布局、用途或别名。 |
| 首次实际需要纹理 | `hosted_with` 在资源的 `made` 锁下创建并保存 `Arc<HostTexture>`，深度/UAV 等路径可能持有额外的 twin | 成功后复用同一副本，并唤醒等待该资源的描述符。创建失败或推迟是一种独立状态。 |
| 上传与绘制 | `Staging` 持有上传缓冲或池切片、footprint、已上传状态和标题源地址。`STAGING` 按资源对象缓存。`HostList` 持有记录和执行所需的对象，描述符槽另有 COM 引用 | `upload_from` 会检查本列表的首次使用、已上传层级和内容状态。闲置回收要求 staging 只剩缓存表持有，同时满足时间及帧数条件。下次需要可重建。 |
| 标题对象释放，或某个 host 副本被替换 | `Drop for Resource` 从索引移除对象、清理纹理/描述符记录并退役 host/twin。`want_level` 等替换路径把旧副本放入 `REPLACED` | 槽仍可显示旧副本直到新上传可用。`let_go_idle` 检查旧副本空闲时间和 COM 引用后交给 `host::retire`。该队列结合提交完成进度和额外保护间隔释放。普通闲置驱逐还检查列表的 Arc 持有和槽引用。 |

[放置纹理查找](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L7761) · [首次创建](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L2959) · [上传](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/texture.rs#L1739) · [描述符持有](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/descriptor/host.rs#L267) · [标题释放](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L7189) · [退役](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/host.rs#L1070)

### 驱逐、重载和正确性边界

- `let_go_idle` 从卡预算、其他资源占用、预留空间和主机内存压力推导闲置时长和每轮回收量。有字节目标时，通常在本轮扫描的候选切片内按最后使用时间优先淘汰。已流出的标题页另有扫描路径。卡预算、已分配的 host 纹理字节数以及驱逐时记账的字节数各有口径。后者不能作为 DXGI 已释放驻留量。 [动态软上限](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L3398) · [候选排序和引用检查](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L4583)
- 可重建的普通 host 副本驱逐时，一并失效 staging 的“已上传”记录，随后重新绑定会创建、上传新副本。更积极的槽驱逐另有 `slot_evict`、候选复核、保护期和空扫描退避。`SLOT_EVICT` 分别记录释放、返回和快速返回。快速返回次数与上传量同步升高时，应优先调查驱逐抖动。shader 的磁盘命中计数不能充当纹理命中率。 [槽驱逐](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L5500) · [重载计数](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L3170) · [staging 清理](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/texture.rs#L3225)
- 当 GPU 产生了唯一有效内容，标题页可能只含旧数据。`host_wrote`、`TARGETS_AT`、`alias_of` 以及描述符/列表持有共同约束回收。单看地址、字节散列或 Arc 数量就合并或释放资源，会漏掉别名、COM 引用或刚取得借用、尚未记录引用的线程。后者在 `host_resource` 等路径靠闲置保护窗口覆盖。收紧这一窗口需要 WARP/真机的并行记录、迟交列表和场景切换测试。 [别名保护](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L2640) · [闲置释放约束](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L4415)
- 渲染/几何缓冲的 `Shadow` 保存标题地址范围、已复制页、host buffer 与可选的 device-local 副本。CPU mirror 支持局部刷新及 GPU 写入后的回传。现有 `release_mirror` 要求 backing 可丢弃、没有待写回的范围，且卡写入已经冷却。在锁内复核后才清除复制状态、丢弃 backing。后续刷新或回传会重建所需状态。判断重复内存需同时看镜像字节、复用次数、回传和重新上传量。 [Shadow 所有权](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/shadow.rs#L69) · [mirror 回收及恢复](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/shadow.rs#L10455)

## Shader 与 Pipeline

`pipeline::shader` 按完整 BLAKE3 哈希在进程级 `SHADERS` 表共享原始容器。`Shader::translated` 按需生成结果。`shader_cache::cached` 管理磁盘上的翻译条目。译器、设置、变体、输入、converter ID 和版本参与其身份。`pipeline::make::adopt` 可复用预热的早期 PSO，工作队列持有 `Arc<Pending>`，允许标题在工作线程结束前释放自己的 pipeline。驱动 library 使用独立文件。映射的后备字节须在 driver library 的生命周期内有效。`library::trim` 请求 Windows 回收映射视图的工作集页，其累计请求字节不等于实际物理内存降幅。 [内存表与译码](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/pipeline.rs#L87) · [预热 PSO](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/pipeline/make.rs#L916) · [驱动库回收](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/pipeline/library.rs#L497)

### 已复现并修复的整份 shader 容器复制

原路径对每次磁盘查找先拼接 `32 字节 build 指纹 + N 字节容器`。即便命中，也先分配、复制，再计算 key。未命中时转换器立即跳过前 32 字节。修复让 BLAKE3 先后接收两个借用切片，将原容器直接传给转换器。磁盘格式和 key 字节顺序兼容。损坏条目重建及缓存写失败的功能用例均保留。 [原查找路径](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/shader_cache.rs#L446) · [原键格式](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-pipeline/src/cache.rs#L17)

Linux 合成实验直接编译所选 checkout 的缓存模块。它给真实磁盘缓存输入 1 MiB 合成数据，调用一次冷查找及 128 次热查找。计数器只监测恰好为 1,048,608 字节的分配请求。翻译器返回可验证的合成输出。在最新基线 `68cb7c8`、独立修复 `ded69e9`、集成版本 `48462ce` 各执行四个选定用例，三组均通过。下表列出新基线与独立修复的实测值，集成版本每项与独立修复一致。 [三组原始输出](checks/shader-key-isolated.log)

| 指标 | 上游 | 修复 |
| --- | ---: | ---: |
| 冷查找的该大小分配次数 | 1 | 0 |
| 128 次热查找的该大小分配次数 | 128 | 0 |
| 128 次热查找的该大小累计申请字节 | 134,221,824 | 0 |
| 冷查找翻译器收到原容器地址 | 否 | 是 |

这组数值量化了一次查找的临时存储及累计分配流量。真实容器大小、同时翻译的线程数、RSS/Private Bytes 峰值、PSO 创建时长和游戏帧时间仍待 R9000P 采集。运行 `python3 shader-cache-probe.py <checkout>` 可重复测量。 [合成探针](shader-cache-probe.py)

### 暖缓存查找的 CPU 微基准

可在 Linux x86-64 上对两个干净的 checkout 顺序执行基准。与分配探针使用相同的 1 MiB 合成容器和磁盘缓存模块，保留默认系统分配器。两侧 Rust 热路径和 BLAKE3 都以 `opt-level=3`、`lto=false`、`codegen-units=16` 构建，仅本实验未调用的 shader 翻译器单独以 `opt-level=0` 编译。复现命令如下。

```bash
python3 shader-cache-cpu.py /path/to/baseline /path/to/shader-key \
  --csv /tmp/darner-warm-cache.csv --target-dir /tmp/darner-warm-cache-target
```

每个新进程先建立临时缓存，生成一个已有条目，执行 64 次预热，再计量 512 次真实命中。每次查找都读取和解码条目并核对合成输出，意外 miss 会使基准失败。每对包含基线和修复版各一个进程，奇数对按基线、修复顺序运行，偶数对相反。两个版本固定在相同逻辑 CPU。主指标是同一线程的 `CLOCK_THREAD_CPUTIME_ID`（用户态与内核态 CPU 时间）之差除以 512。CSV 同时记录每批墙钟时间。

在 AMD EPYC 9V74 云主机的逻辑 CPU 0 上取得 24 对完整样本，每个版本计时 12,288 次命中。四分位采用含端点线性插值。表中的一次命中时间来自“每批总时间 ÷ 512”，再对 24 个批均值取四分位。

| µs / 命中 | 上游中位数 [P25, P75] | 独立补丁中位数 [P25, P75] |
| --- | ---: | ---: |
| 线程 CPU | 223.447 [213.920, 229.264] | 191.237 [183.633, 203.795] |
| 墙钟 | 380.089 [352.579, 528.282] | 348.095 [281.738, 445.278] |

对每一对批次计算 `100 × (上游线程 CPU − 修复版线程 CPU) / 上游线程 CPU`。**降幅中位数 13.467%，四分位区间 8.887% 至 17.535%。** 21 对 CPU 时间减少，3 对增加。单对范围为 −41.293% 至 +63.005%，共享主机的调度、缓存竞争和频率变化限制精度。基线先运行的 12 对中位降幅 13.131%，补丁先运行的 12 对为 13.810%。该实验反映固定大小的文件系统暖缓存查找、BLAKE3、条目解码和结果核对。R9000P 的真实容器分布、端到端帧耗时、冷加载和 GPU 驻留需要单独采样。 [逐批线程与墙钟时间](checks/shader-cache-cpu.csv) · [主机、提交、编译与统计输出](checks/shader-cache-cpu.log) · [基准脚本](shader-cache-cpu.py)

### 后续取证

1. 同场景记录 `pipeline::kept`、shader cache hits/misses、PSO load/create 耗时和真实帧时间。区分 shader 冷缓存、driver library 冷缓存、稳态采样，再判断 3–7 FPS 与编译/加载是否同窗。
2. `SHADERS` 持有强引用，`Shader::masked` 的 `Vec::clone` 会为用到采样遮罩的变体复制容器。可统计 masked 容器总大小与个数，评估共享只读 backing。给全局 shader 或预热 PSO 表设置上限之前，需检验持有者、重新编译成本以及高显存设备回退。 [masked 变体](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/pipeline.rs#L229)
3. 放置纹理表的对象数量可能随新地址和描述增加。请分别采集对象数、仍持有 host 副本的对象数和字节数、槽驱逐后快速返回数，以及池的空块字节。这能区分表项增长、host 副本滞留和堆碎片，直接按表项数推算显存会失真。 [现有表项数](https://codefloe.com/TrustNo1/Darner/src/commit/68cb7c85677733919455b75e8c8ea06821ea3177/crates/darner-gpu/src/resource.rs#L6586)
