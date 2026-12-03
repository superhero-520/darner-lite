# Darner 缓冲池与系统提交量

初读 CodeFloe `main` 为 `a5944af6e9b8f2a00499de8cf79212d0183dcc2d`。重放后的测试基线为 `68cb7c85677733919455b75e8c8ea06821ea3177`；其间上游更改集中在 Shader 路径，本文涉及的缓冲池实现相同。下文函数路径相对该源码树。首轮改动集中在 `crates/darner-gpu/src/ahead.rs`。各池中的“空闲”有不同含义，仅能立即释放从未发布给调用方的对象，或已满足各池归还条件的对象。

## 低地址 Upload

`crates/darner-gpu/src/list.rs::allocate_upload` 校验对齐并通过 `upload.rs::Upload::new` 分配，将对象存入命令表的 `uploads`。命令表重置或脱离时把这批对象移走，提交完成的 `Detached` 由 `list::recycle` 等路径销毁。

- `upload::reserve_space` 最多预留 32 段 64 MiB 低地址空间，约 2 GiB。Windows 的调用只有 `MEM_RESERVE` 和标志位。`reserve_early` 在启用 BVH builder 或显式配置时还可另外预留多个 64 MiB 区段。两者这一步只占用地址范围。
- `reserve` 依次试用 `from_early`、`from_pool` 和窗口内直接查找。`VirtualAlloc(..., MEM_COMMIT, ...)` 成功才更新前两者的库存或游标。窗口搜索同时 reserve/commit，失败的慢查找串行执行，并从失败返回开始冷却 1 秒。低地址范围起点 4 GiB，上端低于 2^37，最后一个 64 KiB 页保留给着色器地址表的边界处理。
- `Upload::new` 先在 64 KiB 块中查找连续空位，缺少空间才增加 arena，普通 arena 至少 4 MiB。交付前只将请求的字节清零。低地址路径耗尽时可以回退到可失败分配的零填充堆缓冲。按低地址读取的着色器可能无法访问此回退。
- `Upload::drop` 将所占块的 `ends` 清零，供同一虚拟地址复用。堆分支随 `Vec` 释放。已向 `shadow::register` 登记的低地址 arena 在进程期间保留。高水位之后可能留下已提交页。安全地 decommit/recommit 要先证明地址索引、写监视、冻结中的命令表和首次复用时的清零条件，本轮未动该语义。

## 纹理 staging

`crates/darner-gpu/src/texture.rs::upload_from → staging` 按资源、宿主副本序列及 mip 范围判断能否复用 `Arc<Staging>`，按宿主 copy footprint 准备数据。CPU detile 路径优先走 `pool.rs::staging`。GPU detile 使用自己的原始布局。池未能提供空间时，`texture::staging` 还会检查是否允许增长，再决定是否尝试独立 upload。命令表持有记录复制所需的 staging。

- `pool::staging → take_from_with_growth → Pool::cut` 先以 512 字节对齐从已有映射区段分配，再考虑增长。新 backing 的驱动调用移出分配器锁。推测性请求被预算延后时，`BlockGrowth::Deferred` 保留后续必需分配的增长权限。驱动确实拒绝增长才启动该池的 500 ms 冷却。冷却期间仍可分配已有空位。
- `StagingGrowth::make` 在 E_OUTOFMEMORY 时逐步缩小同一次请求的 backing，最小单位为请求上取整到 64 KiB。成功的小尺寸短期成为首选。这里减半的是块容量，重试的时间间隔固定。
- `texture::let_go_staging` 根据最近使用的时间、帧数和 `Arc::strong_count` 清理表项。仍由命令表持有的 staging 会继续存活。`StagingPiece::drop → Pool::give` 将区段放入 2,500 ms 的 resting 队列。`Pool::reclaim → Ranges::give` 合并已到期区段，整块空闲才有资格释放 backing。该额外等待按时间计量。独立的命令表生命周期仍须正确。空闲 block 数、resting 字节、碎片、资源引用数应分别观察。
- `pool::room → host_spares` 在正常情况下限制 staging 空块至多两个，普通主机内存压力下至多一个，危急时为零。该数值只约束全空块。已用或仍在 resting 的范围可能让 backing 继续占用。源码中的 128 MiB 对应两个 64 MiB 块的上限。

## 命令表 scratch、提前补充与回收

`crates/darner-gpu/src/host.rs::HostList::scratch_alloc_from` 将小请求按 256 字节对齐切分。池开启时首块可取 256 KiB，此后通常为 4 MiB。超过 4 MiB 的一次性请求转为独立缓冲，进入命令表的 deferred 持有集合。`take_chunk_kind` 先尝试可复用 spares，再尝试 `host/reserve.rs` 的库存，最后现场创建。记录中的命令表保有这些资源。`HostList::release_scratch → give_chunks/give_chunks_to` 与 reset/landing 生命周期相连。`sweep_spare_chunks` 和 `trim_spare_chunks` 管理已经归还的空闲部分。

`host/reserve.rs::Lane` 为 scratch、shared scratch、card 各尺寸保留独立库存。`take` 记录需求，`target` 取最近八个一秒窗口及当前窗口的最高请求数，并受每个 lane 的字节上限约束。`tick → over` 在请求消退后退还多余库存。`step` 危急时清空仍未交付的四个主机 scratch lane，并暂停这些 lane 的新建。card lane 仍可处理。每个 lane 分配失败后独立固定等待 250 ms，成功会清除此 lane 的期限。消费者取不到库存仍能走按需创建。这组库存和下面的 64 KiB 双池有各自的持有者。

`host/uav_pool.rs::take_uav_from` 对可复用 UAV 先查同尺寸 spares，通过预备库存或 `Host::uav_buffer` 满足空缺。`retire_uavs → drain_retired_uavs → give_uavs` 依据完成序号把合格批次加入空闲池。超上限的对象在锁外释放。通用对象经 `host.rs::retire/retire_resource → bury`，需计入 queued submissions 及配置的延迟。首轮修复仅释放从未交付的库存，未缩短这些完成条件。

## 64 KiB 缓冲提前创建的确认问题

`crates/darner-gpu/src/shadow.rs` 在需要 card side 时调用 `ahead::want_card`。后台 `ahead.rs::fill` 调用 `Host::shared_buffer_now` 与 `Host::uav_buffer_now`，把返回对象放入 `SHARED` 与 `CARD`。调用方分别通过 `ahead::shared`、`ahead::card` 或 `card_if_ready` 取走对象。取出的句柄不再属于库存。`Host::shared_buffer_own` 创建 write-back、L0、可映射的 CUSTOM 资源。`shared_buffer_now` 也可能从 CPU 可见块中切片。实际设备的内存回落可能有 backing、driver 和 WDDM 延迟。

基线在 `fill` 先计算两池是否达到目标。两池都满时，线程直接睡眠。尚未满时，即使后续 `critical_commit()` 为真，也只暂停补充。默认关闭的 `DARNER_LOWSPEC_ADAPTIVE` 另有主动收缩逻辑，但其启用条件和内存阈值与全局 commit 危急判定不同。

修复把危急检查放到满池早退之前。每轮有补充意图时检查，空闲时最多每 200 ms 检查一次。`residency::critical_commit` 复用最多每 32 ms 更新的有效可用 commit 估计。低于 1,536 MiB，或被记录的 E_OUTOFMEMORY 发生在最近 500 ms，均可触发。有效可用量受 `available_commit/commit_growth` 影响，可能包括可增长页文件空间。两池以 `mem::take` 摘走未交付句柄，锁外 drop。本次确有释放才记录数量。一般压力继续抑制补充，正常恢复沿用既有逻辑。需要分别观察恢复后的重建量、渲染线程驱动等待与基础帧时间。

| 合成场景 | 基线危急期闲置句柄 | 修复危急期闲置句柄 | 资源描述容量差 |
| --- | ---: | ---: | ---: |
| 模拟两池各 512 槽 | 512 + 512 | 0 + 0 | 64 MiB |
| 模拟两池各 4,096 槽 | 4,096 + 4,096 | 0 + 0 | 512 MiB |

两场景均显式将初始和稳态目标设置为相同容量，并保持 card side 已请求、预算允许。`small_host_ram` 以物理内存小于 24 GiB 为小主机，其默认初始目标为每池 512 槽。其他主机为 4,096，稳态目标另受 `kept` 约束。R9000P 的原版启动脚本或环境配置可能覆盖默认值。512 MiB 是第二个场景的两类资源描述容量之和。实际系统内存、独显使用量及 FPS 均须独立采集。

`RetryGate::completed` 为失败的 lane 设置 50 ms 固定期限，成功只清本 lane。危急期分支跳过 `completed`。原版源码和两项独立闸门测试均未显示“critical_commit 重置退避”。持续失败的压力只是就绪或阻止下一次尝试。本轮没有改变调度算法。

## 提交发送与回读

- `host/send.rs::take → Memory → give_back` 汇集脏区段并保留发送缓冲直到提交执行完成。`give_back` 对大于 256 MiB 的一次性缓冲走 `let_go`。其他按池上限归还。`tick/trim_line/trim` 根据近期同时在用的大小和空闲内存调整，危急时可将所有可回收条目清空。尺寸级别、高水位和空闲库存都已有计数。
- `host.rs::resize_fetch → fetch_buffer → fetchmem.rs::buffer` 为 relay 等写回路径准备可映射的 shared buffer，通常以 16 MiB 进位，允许时缩至 1 MiB、64 KiB 进位。容量始终覆盖有效字节。可选的 step-down 默认启用。各尺寸均失败后暂停 5 ms 再试最小规格一次，再失败则按相应调用路径报告跳过。最近一次读回已等完，增长时可先释放过小的旧对象。收缩替换失败则保留旧对象。
- `gpu_owned.rs::ReadbackEngine::new` 是另一个可选路径，持有专用 COPY 队列、allocator、list、fence、event 和一个常驻映射的 64 KiB READBACK 缓冲。`materialize_block → wait_host → read_back → ReadbackEngine::copy` 等待写入与 COPY 队列完成后才让 CPU 取得数据。去掉等待可能读到陈旧值。R9000P 是否实际走此路径、等待占总帧时间多少，仍需真实 trace。
- `ramtrim.rs::backoff` 在归还的页有超过四分之一被重新取回时，跳过轮数由 1 翻倍到最多 16，热度下降时归零。这是页回收器避免反复回收的指数间隔。`ahead::RetryGate`、`reserve::step`、`Pool::failed_growth`、`upload::search_after_backoff` 和 `fetchmem::buffer` 的失败重试分别按上述规则执行。

## 回归验证

以下两条命令已在 Linux、Rust 1.98.1 上运行，目录参数分别为原始 checkout 与候选 checkout。相邻的 `ahead-probe.rs` 由脚本一并读取。脚本编译整个 `ahead.rs`，实际启动其工作线程，以合成句柄、预算和压力输入替代 Win32 与 D3D12。先从两池各借出一件，再补满、施加持续压力、核对 idle drop 数。候选版本还验证在用句柄单独归还与压力解除后补满。基线内置 7 项单测、候选内置 8 项单测均通过。以 `--fixed` 检查基线时，满池断言如预期失败。

```sh
python3 ahead-probe.py /path/to/upstream
python3 ahead-probe.py /path/to/candidate --fixed
```

以下为 Windows checkout 可执行的专项测试入口。需要 D3D 适配器的部分有 early-return 条件，解释结果前应确认该分支的前提。此表提供复测命令。完整构建与各平台实际执行状态见 HANDOFF。

```powershell
cargo test -p darner-gpu --locked --lib upload::tests::
cargo test -p darner-gpu --locked --lib pool::tests::
cargo test -p darner-gpu --locked --lib host::reserve::tests::
cargo test -p darner-gpu --locked --lib host::uav_pool::tests::
cargo test -p darner-gpu --locked --lib ahead::
cargo test -p darner-gpu --locked --lib fetchmem::tests::
cargo test -p darner-gpu --locked --lib gpu_owned::tests::
```

优先留意 `simultaneous_failed_searches_enter_the_kernel_only_once`、`a_failed_commit_can_retry_the_same_reservation`、`a_failed_block_is_not_retried_for_each_small_upload`、`speculative_staging_deferral_leaves_required_growth_available`、`completed_uav_batches_behind_future_head_are_selected`、`the_least_is_tried_once_more_after_a_pause_and_then_the_fetch_is_skipped` 与 `pending_fence_drop_guard_unblocks_waiter`。它们分别检查并发低地址觅位、提交失败后的重试、扩容冷却、推测请求与刚需隔离、乱序批次回收、最小回读失败及 fence 等待者唤醒。
