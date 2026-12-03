# P6 · Shader 测试、DXIL 验证与硬件覆盖

首轮 Windows 原生全工作区有 66 个具名失败。P6 单独处理其中的 Wave32 与 Early-Z 两项。原始四项隔离运行另外发现宿主只有 SM 6.2、WARP 创建设备失败。完整工作区的 66 项、单独运行的测试进程状态、编译器断言和实际 GPU 覆盖应分别计数。[原生隔离运行](https://github.com/superhero-520/darner-lite/actions/runs/47037055263) · [e01f9e8 全工作区结果](https://github.com/superhero-520/darner-lite/actions/runs/47037138314)

## 两个已确认的失败

| 既有测试 | 根因 | 修改与未覆盖范围 |
| --- | --- | --- |
| `emit::wave64_tests::lds_shared_atomic_add_producer_executes_wave32_on_hardware` | 引擎将单个 LDS 共享加法转到 32-lane wave 的策略默认为关。测试将模拟宿主宽度设为 32，但没有启用该策略，却直接断言应选择 Wave32。原生和 Wine 均实际选择 Wave64。 | 测试内的线程局部覆盖在作用域末尾恢复，分别断言关时为 64、开时为 32，保留可用 GPU 上七组活跃 lane 输出的逐值比较。翻译器的发行版本保持原来的开关和默认值。 |
| `emit::waterfall_tests::sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders` | “写出深度”子例给像素着色器手工声明 `SV_Depth`，却传入仅写颜色的 `opaque` 程序。微软校验器拒绝它并报告 `Not all elements of output SV_Depth were written.` | 合成程序现在通过 `exp mrtz` 写出 v4 的深度分量，并写出已有颜色输出。校验保持启用，禁止强制 Early-Z 的断言保留。硬件/WARP 两个 PSO 后端各自报告是否实际创建。 |

源码基线为 `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`。在本轮核查的 CodeFloe 上游 `28ef3ddb36cc3c526f7913c3a738b0deda453a98`，`lower.rs`、`waterfall_tests.rs` 和 `wave64_tests.rs` 均与该基线逐文件相同。两个问题均出自合成测试，结果不构成引擎画质或硬件性能的测量。

## Wine 单项对照

相同云机使用 Windows x64 测试程序和 Microsoft DirectXShaderCompiler v1.8.2505.1 的 x64 验证器。公开 DXC ZIP 的 SHA-256 为 `9ad895a6b039e3a8f8c22a1009f866800b840a74b50db9218d13319e215ea8a4`，`dxil.dll` SHA-256 为 `0cf5fa4b90f74550166108b3870c883f4a85243976b246b1da3ea90ad5b92015`。可从受权的本地 Windows SDK 使用验证器。两个程序的实际 SHA-256 及所测用例记录在汇总 JSON 中。[官方 DXC 发布](https://github.com/microsoft/DirectXShaderCompiler/releases/tag/v1.8.2505.1) · [Wine 分类结果](wine-classified.json)

| 独立用例 | 基线 | 修订后 | 修订后的执行范围 |
| --- | --- | --- | --- |
| Wave | 101，64 与预期的 32 不符 | 0，通过 | 默认和显式选项均检查了实际翻译出的 wave size。设备缺少 SM 6.6，真实硬件 dispatch 未执行。 |
| Early-Z | 101，未写出的 SV_Depth | 0，通过 | 微软 DXIL 校验器通过全部合成变体。Hardware 与 WARP 均未创建 PSO。 |
| WARP RayQuery | 101，WARP 设备无法创建 | 101，同一失败 | 流程未进入 DXR Tier 1.1 或 RayQuery PSO 检查。 |

## GPU 进程提前退出

`darner_gpu --lib` 在 e01f9e8 全量运行中 0.10 秒后以 3 退出。在 `3619882` 的独立上传队列用例中，适配器报告的最高 Shader Model 为 6.2，直接索引的根签名创建成功。`host::require_direct_heaps` 对任一不满足的能力执行 `exit(3)`。该用例未开始实际上传、等待或复用操作。两个提交之间的 GPU/shader 源码相同；全量历史记录未保留最后开始执行的 GPU 测试名，无法确认最初终止者，也无法将剩余 GPU 测试逐一列为失败、未执行或通过。shader lib 是另一个进程，在延长 45 分钟上限后以 101 完成，仍得到 66 个具名失败。新诊断保留真实退出码与失败状态，单独记录未到达的操作、无法创建的设备；缺少测试程序的精确用例标为 `not_run`。

## Windows 复现

在 VS x64 开发 PowerShell 中由相同 Rust 1.98.1、SDK 和源码 checkout 运行。每条命令只选一个合成用例，可独立记录退出码。设置 `DARNER_DXIL` 可显式选择获准使用的本地验证器 DLL。

```powershell
cargo test --target x86_64-pc-windows-msvc --locked -p darner-shader --features host --lib emit::wave64_tests::lds_shared_atomic_add_producer_executes_wave32_on_hardware -- --exact --nocapture
cargo test --target x86_64-pc-windows-msvc --locked -p darner-shader --features host --lib emit::waterfall_tests::sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders -- --exact --nocapture
cargo test --target x86_64-pc-windows-msvc --locked -p darner-shader --features host --lib emit::rayquery_tests::a_ray_query_program_validates_and_makes_a_pipeline_on_warp -- --exact --nocapture
cargo test --target x86_64-pc-windows-msvc --locked -p darner-gpu --lib host::upq::tests::uploads_preserve_bytes_and_reuse_only_after_drawing -- --exact --nocapture
python -B scripts/tests/test_gpu_diagnostics.py
```

第一次 Windows 再现运行完成基线三项，与 Wine 的三个原因一致。Windows 检出时补丁的默认 CRLF 转换导致第一份补丁未能应用，候选三项均未执行，工作流失败，产物数为 0。[原生第一次运行](https://github.com/superhero-520/darner-lite/actions/runs/47047441407) · [实际基线观察](native-first-run.json)

Linux 上用同一 rustfmt 1.9.0-stable 执行 `cargo fmt --all -- --check`，干净基线 e01f9e8 与 P6 完整候选 20f29bd 均返回 1，stdout 的 `Diff in` 段数分别为 11,160 与 11,158。Windows 基线的既有归档为 11,154；这些数值按各自宿主保留。独立格式提交只调整新改动中的两处测试调用。带环境开关 `DARNER_LDS_ISOLATED_ADD=0` 和 `=1` 的两个独立 Wine 进程均通过修改后的 Wave 回归。[同机格式检查](rustfmt-counts.json)

## Windows 原生同机红绿验证

修订运行使用 Windows Server 2022，在同一作业依次构建原始源码和三份 shader 测试差异，使用机器自带 SDK 验证器。工作流 `success` 表示重现了预期的两个红绿变化。基线 Wave 以 101 退出（实际 64、预期 32）；Early-Z 以 101 退出，实际 validator 规则明确为未写出 `SV_Depth`；WARP RayQuery 以 101 退出。候选 Wave 与 Early-Z 均以 0 退出，候选 Early-Z DXIL 实际通过 SDK 校验。宿主没有可用的 Wave32 硬件 dispatch 或 Early-Z 的 hardware/WARP PSO。原有 WARP RayQuery 仍以 101 失败，未到达 DXR 能力或管线创建。每侧三项均明确匹配并执行。[Windows 运行 47047866103](https://github.com/superhero-520/darner-lite/actions/runs/47047866103) · [产物 15691782687](https://github.com/superhero-520/darner-lite/actions/runs/47047866103/artifacts/15691782687) · [逐项原始 JSON](shader-comparison.json) · [核验凭据](receipt.json)

下载的 1,030 字节归档 SHA-256 与 GitHub 公布值 `2e3f6b7c052b9f0a982d29cdf988e29e6ed7e357daad030464f43c59774d2fff` 一致。唯一成员为分类 JSON，逐项校验了原始提交和候选补丁字节身份。
