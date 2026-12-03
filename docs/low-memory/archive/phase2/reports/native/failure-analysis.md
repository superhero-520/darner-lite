# Windows 原生工作区失败与 Wine 对照

原生运行 `47031785024` 的 `current` 检出 `361988281f2ee3961ad81dfd4c885aac98a77c07`。Windows Server 2022（build 20348）上，22 个测试程序中 20 个成功，`darner-gpu --lib` 在 0.06 秒后以 3 退出，`darner-shader --lib` 在 600.03 秒触发单个进程时限。124 是测试运行器给超时进程的状态码。Cargo 最终以 101 退出。已输出完整总结的测试组共 952 项通过、23 项忽略、0 项失败。另有 66 行 shader 测试明确报告失败，随后该程序未能输出完整总结。[构建环境](revised-47031785024/current/Source.json) · [逐进程、逐测试证据](revised-47031785024/current/Workspace.json) · [运行记录](https://github.com/superhero-520/darner-lite/actions/runs/47031785024)

| 对照 | 已观察结果 |
| --- | --- |
| 两个冻结 Wine 版本，基线 `68cb7c8`、候选 `48462ce` | 各有相同的 102 个具名失败，涵盖 8 个 Cargo 目标，其中 65 个在 shader |
| 原生 current 的 66 个具名失败 | 与上述 65 个 shader 失败名称全部重合。新增 1 个是 `emit::waterfall_tests::sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders`，它在两个 Wine 版本中均有明确的通过记录 |
| Wine 其余 37 个具名失败 | 属于其他模块。原生 GPU 测试程序提前结束，原生结果也未保留每个成功测试的名称，不能用名单差集认定 37 项全部通过 |

两个冻结版本与原生 current 的源码提交不同。这三个提交中的 `crates/darner-shader/` 和 `Cargo.lock` 内容一致。66 项按模块计为 VALU 53、BVH 相交 5、waterfall 3、bitcode 优化、DS、host、ray query、wave64 各 1。[Wine 名单](original-47031053537/wine-failures.tsv) · [Wine 分组与原日志摘要](original-47031053537/wine-summary.json)

## 同一提交的四次原生单项复现

后续运行 `47037055263` 再次检出 `3619882`。两个测试程序编译通过，四个独立进程均命中指定用例，全部失败，无超时。上传队列用例以 3 退出，实际报告 Shader Model 6.2，直接索引根签名创建成功。波宽断言在创建设备前得到 64、预期 32。Early-Z 在 `waterfall_tests.rs:1056` 的 DXIL 验证失败；RayQuery 在 `rayquery_tests.rs:253` 获取 WARP 宿主时报错，还未查询 DXR tier。后三项退出码均为 101。[四项结果、取证边界及归档摘要](isolated-47037055263/RESULTS.md)

## GPU 程序为何会退出

`host() → create() → require_direct_heaps()` 先创建 FL 12_0 设备，再检查 Shader Model 6.6，并实际序列化、创建同时启用资源堆和采样器堆直接索引的根签名。后两项任一失败，会打印最高 shader model 和根签名是否创建成功，然后显式 `exit(3)`。设备创建本身报错则由 `host()` 记录并返回 `None`。另一个终止入口 `host::fail` 会在测试输出写入 `host GPU failure:` 和可得的设备移除或调试层信息，未注册回调时调用 `abort()`。[设备创建](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-gpu/src/host.rs#L2009) · [根签名检查](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-gpu/src/host.rs#L21177) · [host::fail](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-gpu/src/host.rs#L1726)

第一次全工作区运行的 JSON 没有这两种错误正文、HRESULT、适配器名称或第一个触发终止的测试名。具名失败来自另一个程序，工作流在导出前已将其排序并去重。独立运行已重现能产生同一退出码的 SM 6.6 能力门，并确定该次是报告的 Shader Model 偏低。第一次整组运行最先触发终止的具体用例仍然未知。两次运行均未提供 OOM 证据。shader 超时时正在执行或等待哪项测试也未知。[证据筛选](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/scripts/windows-verify.ps1#L60)

## shader 失败涵盖不同阶段

下表列出项目自带合成输入的代表用例。Wine 栏是同一云环境再次逐项运行 Windows 测试程序的观察；它能定位该次 Wine 运行的失败点。第一次原生工作区没有保留 panic 正文。后续四个单项的分类见上节。

| 用例 | 源码中的执行路径 | Wine 单项复现 |
| --- | --- | --- |
| `split_lds_wave32_read_after_read_barrier_coalescing_and_parity` | 检查翻译后的 barrier 模式及执行结果，可使用 SDK 的 DXIL 验证器及 `dxc -dumpbin`，最后的合成 shader 独立要求 WARP | 失败于 `opt.rs:7476` 的 WARP 创建设备断言。这一项是原生 JSON 按名称排序的首项 |
| `v_fract_f32_never_returns_one`、`ds_nop_executes_without_lds_on_hardware_and_warp`、空 root constants、32 位 host-buffer BVH | 翻译自造程序，再创建硬件或 WARP 设备、构建 PSO、执行 draw/dispatch 并检查结果。代表性 VALU 测试的共用路径会在两侧都不可用时断言；部分仅硬件测试允许跳过 | 四个用例分别在无可用 SM 6.6 后端处失败 |
| `a_ray_query_program_validates_and_makes_a_pipeline_on_warp` | 有 `dxil.dll` 时先验证 DXIL，再强制创建 WARP。只有通过 DXR Tier 1.1 检查才创建 RayQuery PSO | 缺少验证 DLL，随后在创建 WARP 时失败，尚未查询 DXR tier |
| `lds_shared_atomic_add_producer_executes_wave32_on_hardware` | 首先固定期望的宿主波宽为 32，检查翻译器恢复的 wave size，然后才选择硬件、构建 PSO 并 dispatch | 在 `wave64_tests.rs:1640` 收到 `Some(64)`，预期 `Some(32)`。本次失败发生在创建设备之前，原生单项也记录了相同的源码行与波宽差值 |
| `sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders` | 检查像素 shader 的 Early-Z、丢弃分支、原子计数及 UAV 声明。有验证器就验证 DXIL，有硬件或 WARP 设备就创建两个 graphics PSO；两种设备都不可用时仍执行结构断言 | 再次独立通过。可选的 PSO 检查没有成功执行的记录。原生单项定位到第 1056 行可选的 DXIL 验证器，尚未获得触发的具体校验规则 |

VALU 的 53 项还包括纹理操作与优化成本对照，后者会同时比较执行结果与 DXIL 指令统计。相同失败名称无法区分设备选择、验证、PSO 创建、dispatch 或参考值断言。[VALU 共用路径](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-shader/src/emit/valu_tests.rs#L243) · [wave32 断言及设备选择](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-shader/src/emit/wave64_tests.rs#L1616) · [Early-Z 的 PSO 检查](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-shader/src/emit/waterfall_tests.rs#L1139)

## Windows 复现

在仓库的 Visual Studio x64 Developer PowerShell 中执行。每次 Cargo 调用只选一个测试并保留输出，单个进程异常不会掩盖下一条用例。工作区和输出目录均由本地用户控制。以下用例全部自建输入，不需游戏、存档或游戏 shader 缓存。

```powershell
git worktree add --detach ..\darner-native-repro 361988281f2ee3961ad81dfd4c885aac98a77c07
Set-Location ..\darner-native-repro
$target = 'x86_64-pc-windows-msvc'
$env:RUST_BACKTRACE = '1'
$out = New-Item -Type Directory -Path (Join-Path $env:TEMP ("darner-native-" + [guid]::NewGuid()))
function Test-Exact($package, $name) {
    $opts = @('--locked','--target',$target,'-p',$package,'--lib')
    if ($package -eq 'darner-shader') { $opts += @('--features','host') }
    $file = Join-Path $out.FullName (($name -replace '::','-') + '.txt')
    cargo test @opts $name -- --exact --test-threads=1 --nocapture 2>&1 | Tee-Object -FilePath $file
    Write-Host "Cargo exit $LASTEXITCODE ($file)"
}
Test-Exact darner-gpu 'host::upq::tests::uploads_preserve_bytes_and_reuse_only_after_drawing'
Test-Exact darner-shader 'emit::bitcode::opt::tests::hw_tests::split_lds_wave32_read_after_read_barrier_coalescing_and_parity'
Test-Exact darner-shader 'emit::ds_permute_tests::ds_nop_executes_without_lds_on_hardware_and_warp'
Test-Exact darner-shader 'emit::host::tests::empty_root_constants_bind_zero_in_draw_and_dispatch'
Test-Exact darner-shader 'emit::intersect_tests::the_32_bit_node_test_in_a_host_buffer_matches_the_reference_on_the_card'
Test-Exact darner-shader 'emit::valu_tests::v_fract_f32_never_returns_one'
Test-Exact darner-shader 'emit::rayquery_tests::a_ray_query_program_validates_and_makes_a_pipeline_on_warp'
Test-Exact darner-shader 'emit::wave64_tests::lds_shared_atomic_add_producer_executes_wave32_on_hardware'
Test-Exact darner-shader 'emit::waterfall_tests::sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders'
```

上传队列用例会调用真实 `host()`。Wine 独立运行该用例时因 `host()` 返回 `None` 而 panic，退出码为 101。原生单项运行获取到了 FL 12_0 设备，随后触发 Shader Model 门槛并返回 3。若原生单项无法重现 GPU 程序终止，在同一目录运行下列命令，保留首个诊断、最后开始的测试及 Cargo 报告的底层退出码。串行用例的执行顺序可能与工作流的并行执行不同。

```powershell
cargo test --locked --target $target -p darner-gpu --lib -- --test-threads=1 --nocapture 2>&1 |
    Tee-Object -FilePath (Join-Path $out.FullName 'gpu-serial.txt')
```
