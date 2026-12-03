# main e01f9e8 的原生 Windows 验证

GitHub Actions push 运行 `47037138314`，attempt 1，总结果 **failure**。当前角色的作业结果为 **failure**。源码与工作流均固定在 `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`。环境为 `win22` 镜像 `20261123.376.1`、MSVC `14.44.35207`、`rustc 1.98.1 (48a229cea 2026-09-01)`，目标 `x86_64-pc-windows-msvc`。此次 push 只测 current。[运行](https://github.com/superhero-520/darner-lite/actions/runs/47037138314) · [Windows 作业](https://github.com/superhero-520/darner-lite/actions/runs/47037138314/job/144016093433)

| 阶段 | 实测结果 |
|---|---|
| Source | checkout 与工作流 SHA 一致 |
| Release | build passed（exit 0）、version passed（exit 0）、help passed（exit 0） |
| Core | 9/9 个指定回归通过 |
| Policy | policy passed（exit 0） |
| Clippy | clippy passed（exit 0） |
| ClippyAll | clippy-all passed（exit 0） |
| Format | fmt format-differences（exit 1） |
| Workspace | workspace failed（exit 101） |

Release 输出为 `darner 0.1.0`，大小 19,985,408 字节，记录的 EXE SHA-256 为 `67A3666122459F23BDA702490379BA67DFF2BA20615597BDE0CA243FF8A60320`。清单与末次验证包均下载并比对各自的 GitHub 外层摘要，且两个包的 Source、Release 数据相符。Actions 上传的是验证 JSON。[构建清单 15687680571](https://github.com/superhero-520/darner-lite/actions/runs/47037138314/artifacts/15687680571) · [完整验证 15688798818](https://github.com/superhero-520/darner-lite/actions/runs/47037138314/artifacts/15688798818)

workspace 的 Cargo 用时 2250.2 秒，退出码 101。记录 22 个 Windows 测试进程，20 个通过、2 个失败，无进程超时。GPU 库进程耗时 0.10 秒，退出码 3。Shader 进程 `darner_shader-233dcc1b167c374f.exe` 的独立上限为 2700 秒，实际 1967.58 秒，状态 **failed**，退出码 101。其他进程的独立上限均为 600 秒。超时与退出码回归步骤在作业中的结论为 **success**。[固定 runner](https://github.com/superhero-520/darner-lite/blob/e01f9e8ede2af9ab919cd236242cb1a65acfa8b9/scripts/windows-test-runner.ps1#L5)

已输出汇总的 32 组 libtest 合计 **1442 通过、66 失败、38 忽略**。从逐项输出提取 **66 个去重的具名失败**。Cargo 失败目标为 `-p darner-gpu --lib`, `-p darner-shader --lib`。组汇总来自 libtest 的结束行，具名失败来自逐项输出。格式检查报告 11,154 处 Diff。详情含逐进程状态、时限、退出码与失败名称，见同目录 `verification/Workspace.json`。

旧 current `3619882` 与此次运行共有 66 个具名失败，旧有而本次未见 0，本次另观测到 0。版本及 shader 时间上限均有变化，该对照用于定位，因果需要单独复现。未运行 R9000P 实机画质或性能测量。
