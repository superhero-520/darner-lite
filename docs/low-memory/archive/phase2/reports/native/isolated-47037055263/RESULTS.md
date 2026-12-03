# Windows 原生四项独立复现

GitHub Actions 运行 `47037055263` 的工作流驱动为 `9ea13db574456a35c669aa206245b0dbc46feb01`，被测源码为第一次原生工作区失败的 `361988281f2ee3961ad81dfd4c885aac98a77c07`。解析器回归通过，Cargo 一次编译两个测试程序成功。四个独立进程均实际运行所选用例，均在 120 秒时限内返回失败。工作流按用例结果返回失败，JSON 上传成功。[GitHub 作业](https://github.com/superhero-520/darner-lite/actions/runs/47037055263/job/144015779822) · [逐项 JSON](gpu-diagnostics.json)

| 原生用例 | 退出码 | 耗时 | 直接观测 |
| --- | ---: | ---: | --- |
| 上传队列与宿主设备 | 3 | 0.03 s | `require_direct_heaps` 报告 Shader Model `0x62`（6.2），项目需要 6.6。直接索引根签名创建成功 |
| Wave32 的 LDS 原子加 | 101 | 0.02 s | `wave64_tests.rs:1640`，翻译器恢复的波宽是 64，断言预期 32。断言发生在创建设备之前 |
| Early-Z 与采样标记 | 101 | 0.30 s | `waterfall_tests.rs:1056`，已加载的 DXIL 验证器拒绝了一段生成的 pixel shader。该位置在多个合成输入中复用，证据没有标识具体输入或验证规则 |
| WARP RayQuery | 101 | 0.03 s | `rayquery_tests.rs:253`，`Host::new(true)` 返回错误，后续的 DXR Tier 1.1 查询未执行。适配器枚举、设备创建及 SM 检查均可能导致该入口失败 |

全部 `hresults` 数组为空。原始工作区的 GPU 程序也以 3 退出，独立用例重现了这一终止路径。原始并行测试的首个触发用例、shader 程序 600 秒时正在执行的测试以及其余具名失败的原因仍待定位。这些原生单项没有采集游戏帧时间或独立显存压力。[全工作区与 Wine 对照](../failure-analysis.md)

同一提交的 Wine 辅助复查将两个波宽用例进程分别置于 `DARNER_LDS_ISOLATED_ADD=0` 和 `=1`。默认关闭时重现 64 对 32，打开时通过该断言，随后报告无可用 SM 6.6 硬件并跳过设备执行。这将默认配置下的测试预期与受开关控制的翻译路径联系起来。Windows 原生结果来自默认配置，硬件上的 shader 执行仍未验证。[开关默认值](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-shader/src/emit/lower.rs#L1408) · [参与波宽调度的条件](https://github.com/superhero-520/darner-lite/blob/361988281f2ee3961ad81dfd4c885aac98a77c07/crates/darner-shader/src/emit/lower.rs#L1581)

归档 `15686460966` 大小为 739 字节，下载后的 SHA-256 与 GitHub 公布的 `746ec473d3247cba0f6c4037f9ddf3edfcba4c4549aaf01631ed472b1a0b3fc2` 一致。ZIP 中唯一文件为 `gpu-diagnostics.json`，此处保留原始 JSON 字节，校验信息可供复查。[归档凭据](receipt.json) · [GitHub 归档](https://github.com/superhero-520/darner-lite/actions/runs/47037055263/artifacts/15686460966)
