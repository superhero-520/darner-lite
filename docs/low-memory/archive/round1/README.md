# Darner 首轮低内存优化审查证据

`darner-lite` 的 `review/round1` 分支公开这轮优化的复现材料和测试证据。源码版本、审查补丁、构建结果和实机验证方法见 [HANDOFF.md](HANDOFF.md)。

原交付目录中有两份完整的 Wine 工作区输出。这份审查副本保留原文件名，逐目标提取 Cargo 测试、具名失败、测试汇总、明确出现的进程退出码或中止标记，以及 Cargo 最终的失败目标列表。两个版本都报告 8 个失败目标。测试进程可能启动子进程，其输出可能交错或在全部测试完成前中断。只有完整可辨认的汇总行才列出数量。

| 原交付文件 | 完整原始文件的 SHA-256 |
| --- | --- |
| [checks/baseline-68cb7c8-win64-workspace.log](checks/baseline-68cb7c8-win64-workspace.log) | `600e28725b28457d0bf5a3f9392e191be57d30ab0068d03565055d7c6df829f1` |
| [checks/integrated-48462ce-win64-workspace.log](checks/integrated-48462ce-win64-workspace.log) | `c802bfdcb9aa684bfedd2dd4a6454c6eebbf2d265a3708ae063c26f29c01073a` |

核对完整原件时运行以下 PowerShell 命令。精简副本有各自的文件哈希。

```powershell
Get-FileHash -Algorithm SHA256 -Path .\checks\*-win64-workspace.log
```

此副本另外更新了 HANDOFF 开头“本地开发”的历史时点，并增加本页。其余文件与冻结交付按字节一致。
