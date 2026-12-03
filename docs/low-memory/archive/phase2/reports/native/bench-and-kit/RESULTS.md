# Windows 基准脚本与 Ubuntu 工具包验收

Windows Server 2022 上的两次矩阵运行均成功。每个作业分别执行完整的 `Test-Analysis.ps1` 和 `Test-DarnerPair.ps1`。日志输出的宿主版本为 Windows PowerShell Desktop 5.1.20348.5773 和 PowerShell Core 7.6.10。新版两套宿主均通过帧尾部均值与最小样本量的回归断言。两次运行覆盖了含缺失数据、失败样本、冷暖缓存和独立存档的合成输入。工作流只发布步骤与日志，产物列表均为空。这些结果验证采集分析脚本，没有实机游戏帧率数据。

| 运行 | 测试提交 | Windows PowerShell 5.1 作业 | PowerShell 7 作业 |
|---|---|---|---|
| [原版本](https://github.com/superhero-520/darner-lite/actions/runs/47032649503) | `ca14a4100e93b297dcd02ce7a77e47192f6460ae` | [144001026408 成功](https://github.com/superhero-520/darner-lite/actions/runs/47032649503/job/144001026408) | [144001026757 成功](https://github.com/superhero-520/darner-lite/actions/runs/47032649503/job/144001026757) |
| [含帧尾均值和样本量阈值](https://github.com/superhero-520/darner-lite/actions/runs/47034022134) | `bc9e2447fc84ca8ac9220777f92716ac6c8edc09` | [144005605382 成功](https://github.com/superhero-520/darner-lite/actions/runs/47034022134/job/144005605382) | [144005605055 成功](https://github.com/superhero-520/darner-lite/actions/runs/47034022134/job/144005605055) |

Ubuntu 24.04 的工具包工作流 `9a82d957df8e382c729f6bc7073d04e53865e212` 检出固定工具提交 `19c86287d59d6f70e2149efab9a307d4b050277d`，完成两组 Python 测试、精确重建 ZIP 和上传。已实际下载 Actions 产物，核对内外两层 SHA-256、清单和全部成员的 CRC。内层 ZIP 与本地交接包逐字节一致。保留期至 2027-01-02 04:38:09 UTC。[Ubuntu 运行](https://github.com/superhero-520/darner-lite/actions/runs/47032913101) · [产物 15686351695](https://github.com/superhero-520/darner-lite/actions/runs/47032913101/artifacts/15686351695)

| 对象 | 字节 | SHA-256 |
|---|---:|---|
| GitHub 提供的外层 Actions ZIP | 18,030 | `e8e4f6de1589e0facca65aac2da32914fa5386b56c45052c4186570fa8c330cf` |
| `darner-lite-local-build-kit.zip` | 17,953 | `19f9df89238549a770daece6ce873c2687cd3d96fb3cf87d7218d5913e67ad8f` |

同目录的 `windows-job-excerpts.json` 保留从四个原始作业日志抽取的版本与通过信息，三个带 run ID 的 JSON 记录最终的运行、步骤和产物状态。`verified-build-kit.json` 包含完整内外层校验值和工具包内的四个文件名。
