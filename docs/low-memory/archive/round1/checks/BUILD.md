# 构建与回归记录

| 版本 | Git 提交 |
| --- | --- |
| 最初获取的上游 | `a5944af6e9b8f2a00499de8cf79212d0183dcc2d` |
| 最终对照基线 | `68cb7c85677733919455b75e8c8ea06821ea3177` |
| 五项修复集成 | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` |

所有结果均来自本地构建。工作区中没有游戏、用户着色器或硬件运行缓存。

## 工具链与命令

云端宿主为 Debian 13.7 x86-64。Rust/Cargo 1.98.1，目标 `x86_64-pc-windows-msvc`，Debian clang-cl/lld-link 19.1.7。CRT 14.44.17.14，Windows SDK 10.0.26100.0，Universal CRT 10.0.10240.0。`cloud-build-environment.txt` 记录版本。Wine 10.0 运行交叉编译的 PE64，环境没有 `/dev/dri` 或 NVIDIA 设备。

临时会话的交叉环境可由 `source /tmp/darner-prewarm-env` 恢复，运行 Windows 测试还可 `source /tmp/darner-wine-env`。重建时单独设置 `CARGO_TARGET_DIR`。用 cargo-xwin 0.24.2 获取微软的 MSVC/SDK 包。它在解包时重试，本次实际构建使用同一批微软头文件和导入库，另用 msiextract 完成 SDK 解包。工作区源码和锁文件未作构建适配。`CC_x86_64_pc_windows_msvc=clang-cl`，`CXX_x86_64_pc_windows_msvc=clang-cl`，`AR_x86_64_pc_windows_msvc=llvm-lib`，`CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER=lld-link`。`CFLAGS/CXXFLAGS` 指定 MSVC 的 crt、ucrt、um、shared 包含目录，C++ 增加 `/EHsc`。目标 Rust flags 为 `-C linker-flavor=lld-link` 和三个 `-Lnative=...`，依次指向 x64 的 CRT、SDK um 和 ucrt 库。Wine 使用独立前缀，未加载游戏及显卡厂商 SDK。

以下命令中的 `target` 为 `x86_64-pc-windows-msvc`。在装有 VS C++ Build Tools、Windows SDK 和 Git 的 Windows x64 开发者终端可执行同一组命令，由 Cargo 自动使用仓库固定工具链。Linux 实验需事先配置上述交叉环境，或使用上游 `docs/linux-proton.md` 的 `cargo xwin` 流程。

```sh
cargo build --target x86_64-pc-windows-msvc --release --locked -p darner
cargo clippy --target x86_64-pc-windows-msvc --workspace --all-targets --locked -- -D warnings
cargo clippy --target x86_64-pc-windows-msvc --workspace --all-targets --all-features --locked -- -D warnings
cargo test --target x86_64-pc-windows-msvc --workspace --locked --no-fail-fast
cargo test --target x86_64-pc-windows-msvc -p darner-gpu -p darner-pipeline --lib --no-run --locked
cargo xtask policy
```

## 静态检查与定向回归

- 集成版通过 Windows 目标 Clippy 两个门槛，默认特性及全特性均覆盖工作区全部 targets。两份 `integrated-48462ce-win64-clippy*.log` 记录结果。
- 在真正的 Windows 目标 GPU/Pipeline 测试二进制中逐项运行新增的五个回归，5 项均通过。`integrated-48462ce-win64-regressions.log` 记录每项名称和实跑计数。测试执行器为 Wine，未运行 R9000P 上的渲染负载。
- 用同一组 PE 测试程序运行直接相关模块。`pool::tests::` 59 通过、3 ignored，`memory::tests::` 7 通过，`residency::tests::` 13 通过，`shader_cache::tests::` 13 通过，直接 `ahead::tests::` 5 通过，pipeline lib 16 通过。合计 113 通过、3 ignored，包含上述新增回归。原始 `ahead::tests::` 字符串还会命中另一个 `texture::ahead` 模块，该模块执行 fence 用例时 Wine 报 `combase.dll.RoOriginateErrorW` 未实现并终止进程。随后以 `ahead::tests:: --skip texture::ahead::` 实跑全部直接匹配 `ahead` 文件的测试。两次日志均保留。
- 平台无关的 Linux 子集 `cargo test --locked --no-fail-fast -p darner-core -p darner-formats -p darner-pipeline -p darner-simd -p xtask` 运行 160 通过、8 ignored。两版本的 `cargo xtask policy` 均报告 540 files ok。
- 原始 `cargo test --workspace --locked` 在 Linux 宿主目标下不能完成。最初上游、最终基线和集成版的错误日志分别以三份 `*-linux-workspace.log` 保存。最终基线和集成版都触发 `darner-game/src/prompts/playstation.rs` 的 Windows 专属 tracing 依赖问题。额外调用 darner-pe 的 Linux 单测有四例把自身 ELF 当作 PE 解析失败，原始上游也有相同结果。系统相关门槛使用 Windows 目标验证。

## Windows Release 与无游戏启动检查

| 修订 | PE 架构 | 字节数 | SHA-256 | `--version` / `--help` |
| --- | --- | ---: | --- | --- |
| `68cb7c8` | PE32+ x86-64 console | 19,974,656 | `055a61fb9c792c89aae850f5c6f9b885d72394bfc186cc380cb85c53f7adbb48` | `darner 0.1.0`，两个命令退出码 0 |
| `48462ce` | PE32+ x86-64 console | 19,975,680 | `dab59d9ef0874722ce54845fe5be26aa19c0ba637eb0c99d9061919c60bbe91f` | `darner 0.1.0`，两个命令退出码 0 |

云端对照程序暂存于 `/tmp/darner-baseline-release.exe`，集成程序位于 `/tmp/darner-final-release-target/x86_64-pc-windows-msvc/release/darner.exe`。交付包保留源码、构建与 smoke 日志。上游和候选使用独立的 Release 输出目录。首次尝试跨工作树复用同一个 Cargo target 时命中了旧 `darner-pipeline` 的 rlib，产生 `CacheKey::from_parts` 缺失的编译错误；最终候选构建从空目录重新编译所有 workspace 与 registry 包，日志中可见各包来源及 `Finished release`。A/B 实机复现应保留每个工作树自己的 target；若设置过 `CARGO_TARGET_DIR`，请给两个构建指定不同目录。

两个 Windows 目标 Clippy 与回归 PE 都来自候选源码单独使用的 debug/test 配置。全工作区在两个修订均成功链接测试程序。`--no-fail-fast` 在目标失败后继续下一个，云端每个 PE 测试程序运行限时 300 秒。`RoOriginateErrorW` 和 Wine 页错误会使测试进程提前中止，因此部分目标不会输出 libtest 汇总，无法据此给出完整的通过例数。

`darner-shader` 含遍历全部 `u32` 值后再进行多轮穷举的 `oracle64::legacy_mul_forms_are_exact`。额外以 `darner_shader-*.exe --skip oracle64::legacy_mul_forms_are_exact` 运行同一包，两版本均得到 490 通过、65 失败、15 ignored、1 filtered，65 个失败测试名相同。缺少 SM 6.6 或 Microsoft WARP 的错误包括 GPU 算术和转译验证用例。一个独立失败来自基线 #187 的默认设置，`emit/wave64_tests.rs:1640` 的 `lds_shared_atomic_add_producer_executes_wave32_on_hardware` 在创建设备之前断言预期 32、实际 64。两版均复现。单独以 `DARNER_LDS_ISOLATED_ADD=1` 执行该测试可通过波宽断言，随后测试因无设备早退。此对照只解释上游单测，常规工作区门槛全程使用默认设置。

## Wine 工作区失败定位

| Cargo target | 在当前云端环境观测到的症状 |
| --- | --- |
| `darner --bin darner` | 两例失败，涉及 `windows_is_not_wine` 与 System32 D3D12 文件版本。 |
| `darner-game --lib` | 主机字体的 `↵` 字形断言失败。 |
| `darner-gpu --lib` | 多个着色器、D3D12、字体及虚拟内存用例报告失败；Wine 对 `combase.dll.RoOriginateErrorW` 的调用中止进程。 |
| `darner-hle --lib` | 八个文件路径映射测试报告失败，随后测试进程出现 Wine 页错误。 |
| `darner-loader --lib` | 远地址分配距离及并发写入崩溃记录的两处断言失败。 |
| `darner-loader --test load_probe` | fixture 构建无法从 PE 测试按本机 Windows 路径调用 Cargo。 |
| `darner-shader --lib` | GPU/WARP、上游波宽断言以及上述穷举测试限时。 |
| `xtask --bin xtask` | PE 进程中运行 `git` 报 `program not found`；同树在宿主直接运行 `cargo xtask policy` 通过。 |

以上失败均需在原生 Windows 再运行。不能据此次 Wine 测试推算 GPU 耗时或画质。

基线和修复版的完整测试命令均以 Cargo 退出码 101 结束；八个失败 target 及日志中实际报出的 102 个失败测试名完全相同。GPU/HLE 提前退出、shader 达到 300 秒限时，仍有未运行或未汇总的测试。五项修复的独立回归已在前述各自的测试进程验证。逐目标结果见 `win64-workspace-comparison.txt`，两份 `*-win64-workspace.log` 保存原始输出。Windows 实际设备上的 D3D12/WDDM 运行、渲染正确性、长时间稳定性和帧时间对照均待实机测试。
