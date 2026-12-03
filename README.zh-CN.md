<p align="center"><img src="docs/darner-logo.png" alt="Darner" width="260"></p>

# Darner-Lite

**Darner-Lite 在 Windows PC 上运行 Xbox Series X|S 游戏，重点改善显存和系统内存紧张时的资源分配。** v0.1.0 会在 Windows 可提交内存不足时释放闲置缓冲，并限制纹理占用的共享 GPU 内存。目标配置是 RTX 3060 Laptop 6 GB、16 GB 内存，实机帧率和峰值内存仍待测量。

[下载 darner.exe（Windows x64）](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe) · [v0.1.0 发行说明](https://github.com/superhero-520/darner-lite/releases/tag/v0.1.0) · [English](README.md)

> **游戏文件由你提供。** 请使用从自己主机合法导出的完整游戏目录。Darner-Lite 与微软、NVIDIA、游戏开发商和发行商均无隶属关系。

## 插帧支持

| 显卡 | 可用方式 |
| --- | --- |
| RTX 20 / 30 系列（含 RTX 3060 Laptop） | 开启 DLSS 超分后可用 AMD FSR 3 插帧，最高 2×。F1 菜单另有第三方 MFG Unlocker 选项。 |
| RTX 40 系列 | 原生 DLSS 插帧支持 2×。 |
| RTX 50 系列 | DLSS 多帧生成最高支持 6×。 |

插帧会额外占用显存。比较两版在同一场景的性能时，将 **FRAME GENERATION** 设为 **OFF**，保持分辨率和画质一致，再用 F3 读取游戏实际渲染的帧率和帧时间。

## 快速开始

1. 下载上方的 **darner.exe**，放入完整的 Xbox Series 游戏目录，与 `game_scarlett_master.exe` 放在一起。
2. 双击 **darner.exe**。首次启动可能询问是否从厂商下载 DLSS、FSR 插帧所需的可选组件。在 Windows 10 上，如果系统的 D3D12 运行库过旧，启动器还会提示获取微软的运行库。
3. 如果出现找不到游戏可执行文件的提示，检查两个 EXE 是否在同一目录。也可以从 PowerShell 直接指定游戏路径。

```powershell
.\darner.exe play "D:\Games\MyDump\game_scarlett_master.exe"
```

## 游戏内设置与性能面板

| 按键 | 用途 |
| --- | --- |
| **F1** | 打开设置。用方向键或鼠标切换页面和选项。更改会自动保存，多数在下次启动时生效。 |
| **F2** | 显示性能提示，帮助判断当前帧主要耗在 GPU、CPU 还是着色器编译。 |
| **F3** | 打开统计面板，查看帧时间、GPU 耗时、独立显存用量与 Windows 预算、共享 GPU 内存和系统剩余可提交内存。 |

**MEMORY → VIDEO MEMORY LIMIT** 默认为 **AUTO**，按 Windows 当前分给进程的显存预算运行。6 GB 是显卡容量，桌面和其他程序也会使用其中一部分。如果在浏览器或录屏软件同时运行时频繁出现显存压力，可以尝试较低上限，观察同一场景的显存用量与帧时间。上限越低，部分纹理就可能越晚加载。

## 设置、缓存与存档

F1 把设置写入 `%LOCALAPPDATA%\darner\darner-settings.txt`。在文件资源管理器地址栏输入 `%LOCALAPPDATA%\darner` 即可打开默认目录。其中 `cache` 保存可重建的缓存，`data` 保存游戏数据和存档，`logs` 保存运行日志。若使用了自定义路径，在 EXE 所在目录运行以下命令即可查看实际的 `cache_dir` 和 `data_dir`。

```powershell
.\darner.exe config
```

## v0.1.0 修复与改进

| 问题 | 本版改动 |
| --- | --- |
| Windows 即将达到提交上限时，预分配池仍占用内存 | 释放已经分配、尚未交给渲染器的备用缓冲，给后续分配腾出提交空间。 |
| 多个线程为暂存纹理申请新堆时，都以为能用同一份共享内存 | 限制空堆预分配。同一次预算采样内，各线程从同一份 NonLocal（共享 GPU 内存）额度扣减。回归测试中，剩余额度只够两个 64 MiB 块时，八个并发请求获准的数量从八个降为两个。 |
| 显存预算变化后，纹理可能被移往错误方向 | 决定将纹理移出独立显存或移回时，预算与用量取自同一次 DXGI 采样。 |
| 后台线程反复做无效工作 | 显卡备用缓冲池已满时跳过补充缓冲所需的预算查询。同一光追结构地址只登记一次，避免重复扫描。 |
| 查询着色器缓存和生成计时标签产生临时分配 | 计算缓存键时直接读取各段输入，省去整块数据复制。生成命令列表计时标签时也减少了临时字符串。 |
| 小额传输在日志中被舍入，命令列表关闭失败时错误原因难以区分 | CPU/GPU 传输量保留到字节，持续渲染时定期记录资源放置情况。D3D12 命令列表关闭失败时保留原始 HRESULT，可区分内存不足与设备移除。 |

## 当前状态与已知问题

- **验证范围。** Windows x64 Release 构建和核心回归测试已通过。该版本的完整工作区回归尚未完成。
- **光追页池。** RT fault 页池装满后，新请求的页仍可能无法加入。相同地址去重解决了重复扫描，满池后的安全复用仍待完成。
- **16 GB 设备与游戏兼容性。** R9000P 在 1080p 下的基础帧率、P99 帧时间、内存峰值以及场景切换稳定性仍待实测。当前游戏兼容范围有限。

## 运行要求

Windows 10 或 11 x64、支持 AVX2 的 CPU、SSD，以及安装较新驱动的 NVIDIA GeForce RTX 显卡。D3D12 运行库和驱动须支持 Shader Model 6.6 及直接索引描述符堆。使用网格着色器绘制的场景还需要 GPU 支持该功能。建议配置为 32 GB 或更多系统内存。

## 反馈运行问题

提交问题时请写明版本、Windows 版本、显卡及显存、系统内存，以及具体在哪一步出错。打开 `%LOCALAPPDATA%\darner\logs`，附上对应时间的 `darner-play-*.log`。如果程序崩溃，再附上 `data_dir\<title id>\crashes.log`，以及该游戏 `temp` 目录下本次生成的 `*.crash.log`（如有）。

## 致谢

本版基于 TrustNo1 及贡献者的 Darner 提交 `962e4b2`，继承了 readmet3xt-lab 的 foxhound 和 Marvisak 等人开发的 VIctory。纹理解码沿用 Darner 的实现。[Darner 项目](https://codefloe.com/TrustNo1/Darner) · [完整贡献者名单](CREDITS.md)

## 许可证

Darner-Lite 代码采用 GPL-3.0-or-later。BCPack 数据表不在该许可证范围内，第三方组件保留各自的许可和版权声明。[许可证](LICENSE) · [资产政策](docs/asset-policy.md) · [第三方声明](release/compliance/THIRD-PARTY-NOTICES.txt)
