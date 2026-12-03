# 新上游与首轮五项修复的兼容性

冻结基线 `68cb7c85677733919455b75e8c8ea06821ea3177` 的集成为 `48462ce`。新上游 `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc` 的集成为 `73c2124`。`git range-diff 68cb7c8..48462ce 962e4b2..73c2124` 对五对提交均输出 `=`。以下行号取自新集成源码。该比较验证了补丁内容，实机渲染与时序仍以对应版本的 A/B 记录为准。

| 首轮修复与新提交 | 新上游的实际交集 |
| --- | --- |
| 64 KiB ahead 库存 `95124ba` | `ahead.rs:352` 在满池早退前查询 `residency.rs:437` 的危急信号。上游 `8f19e38` 在 `host/low_commit.rs:58` 由 presenter 每 5 秒检查，低于可配置的 2,048 MiB 默认门槛时提醒一次。它没有改变 `critical_commit` 的有效可提交量 1,536 MiB 或已记录 OOM 后 500 ms 门槛。即使设置 `DARNER_LOW_COMMIT_MB=0`，池仍可回收。 |
| Parked 预建块 `e293380` | `pool.rs:746` 规定追加空块的上限。#317 在同文件 `pool.rs:2615` 分类已取得区段后的 placed 创建失败，parked 且 E_OUTOFMEMORY 返回 `Deferred`，其他创建失败可走 `Unpooled`。在 `draw.rs:3805`、`draw.rs:4017` 包起来的 decoration bake 内，`resource.rs:6818` 可让 `Deferred` 继续尝试 committed，仍受 commit 危急门控。限制备用块不改变必需分配、错误分类或 bake 的授权范围。 |
| Packed RT 地址扫描 `b1ad4af` | `memory.rs:182` 管理同一标题地址的扫描槽，`memory.rs:700` 分批复查。上游 `962e4b2` 的 `pool.rs:2104` 是另一张表，诊断构建用原生 heap 指针和纹理地址估算区段位置，以 heap 长度识别可能复用的旧地址。它不访问 packed RT 索引，也不改变 backing 归还、GPU 访问指令或 fence。#314 的 `watch.rs:3498` 写入发布方式另有开关，默认关闭；实机两组应使用同一值。 |
| Shader 缓存键 `4fb474e` | 冻结基线已包含 #187 的 `DARNER_LDS_ISOLATED_ADD`。`shader_cache.rs:85` 保留该项，`shader_cache.rs:156` 仍把配置写入 build 指纹，`shader_cache.rs:458` 依原顺序哈希 build 与容器。冻结基线到新上游之间，`shader_cache.rs`、`darner-pipeline/src/cache.rs` 均无上游改动。 |
| Placement 日志 `73c2124` | `host.rs:18604` 从帧计数器触发 `residency.rs:717` 的 5 秒日志闸门。上游 commit 提醒在 `host.rs:19627` 由 presenter 单独绘制，并有自己的时钟与开关。两种 5 秒周期各自计时。上游 crash 报告新增的在途提交数也未改变完成序号。 |

`*.rs` 简写均在 `crates/darner-gpu/src/` 下，表中另列出的 pipeline crate 除外。建议在本轮 R9000P 实机记录中标明是否发生 decoration bake 回退、commit 提醒和未交付池回收。三个事件有不同的阈值和作用，合并为单个“内存不足”计数会妨碍归因。

[上游差异](https://codefloe.com/TrustNo1/Darner/compare/68cb7c85677733919455b75e8c8ea06821ea3177...962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc) · [#317 的合并记录](https://codefloe.com/TrustNo1/Darner/pulls/317) · [commit 提醒](https://codefloe.com/TrustNo1/Darner/commit/8f19e38) · [heap 地址诊断](https://codefloe.com/TrustNo1/Darner/commit/962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc)

## 新基线复验

在 `962e4b2` 与 `73c2124` 的实际源码上重跑五类定向探针。危急提交量下的空闲池保留、parked 池额外分配、RT 扫描表重复、Shader 命中的整容器临时分配和定时报告均在新上游重现，五项修复在相同输入下得到与冻结版本一致的结果。另跑的区段/Fence 生命周期压力检查通过，已知的 RT fault 满池问题在两版仍可重现。[完整命令和结果](checks/latest-962e4b2-probes.log)

新集成在独立构建目录通过 Windows MSVC 目标的 `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`。两组 Release、Wine 全工作区的详细对照与线程 CPU 微基准仍以冻结版本报告，复验没有重新采集这三组结果。在 Windows 选择 `Build-Round1.ps1 -Change all-962e4b2` 可构建上述两个新版本。[Clippy 日志](checks/latest-962e4b2-win-clippy.log) · [实机说明](https://github.com/superhero-520/darner-lite/blob/522910165080e2457e2cc7ac0bda90bb7effe056/docs/low-memory/archive/round1/r9000p/README.md)
