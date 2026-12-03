<p align="center"><img src="docs/darner-logo.png" alt="Darner" width="260"></p>

# Darner-Lite

**Darner-Lite 是 Darner 的低内存优化分支，在 Windows PC 上运行 Xbox Series X|S 游戏。**
它直接运行游戏自身的代码，并模拟主机的系统和图形接口，所需游戏文件由**你自己**提供。
本分支保留 Darner 的功能和纹理解码机制，修复内存压力下的资源管理问题，减少不必要的 CPU 工作。

[上游 Darner](https://codefloe.com/TrustNo1/Darner) · [English](README.md)

> **仅限合法取得的游戏。** 你需要拥有游戏，并从自己的主机导出。本项目不包含游戏文件，
> 与微软、游戏开发商、发行商及 NVIDIA 均无隶属关系。
> 参见 [docs/asset-policy.md](docs/asset-policy.md)。

> **反馈问题？** 请附上出错那次的游戏运行日志（`darner-play-….log`）和崩溃日志，并说明显卡、Windows 版本和发行版本。
> 默认位置为 `%LOCALAPPDATA%\darner\logs\` 和
> `%LOCALAPPDATA%\Darner\data\<title id>\crashes.log`。
> 参见[故障排查](docs/troubleshooting.md)。

## 插帧：你的显卡支持什么

| 显卡 | 插帧方式 | 限制 |
| --- | --- | --- |
| GeForce RTX 40、RTX 50 | DLSS 插帧 | RTX 40 支持 2x；超过 2x 需要 RTX 50 |
| GeForce RTX 20、RTX 30 | AMD FSR 3，或通过第三方 MFG Unlocker 使用 DLSS MFG | FSR 3 最高 2x，且需要开启 DLSS 超分；该模组由第三方提供，不由 NVIDIA 或本分支支持 |
| 其他不支持 DLSS 的显卡 | 无 | 上游的 FSR 3 路径需要 DLSS 超分 |

这些功能来自上游，具体要求见[上游功能说明](REFERENCE.md#frame-generation-what-your-card-supports)。
Darner-Lite 的改动对目标硬件基础帧率的影响仍待实测。

## 快速开始：如何运行

**最简单的方式：一个文件，无需编译**

1. 从[最新发行版](https://github.com/superhero-520/darner-lite/releases/latest)下载 **darner.exe**。
2. 放入你自己的完整 Xbox Series 游戏导出目录，与 `game_scarlett_master.exe` 放在一起。
3. 双击启动，按 **F1** 打开设置。

首次启动可能询问是否从 NVIDIA 或 AMD 官方来源下载可选运行库。
设置、存档、缓存和日志通常保存在 `%LOCALAPPDATA%\darner`。

## F1 菜单：各项设置说明

游戏运行时按 **F1**，使用方向键和回车，或鼠标操作。
修改会自动保存，大部分设置在下次启动时生效。
各页面和选项见[完整 F1 指南](REFERENCE.md#the-f1-menu-every-setting-explained)。

## 全部 DARNER_ 设置

[上游设置参考](REFERENCE.md#every-darner_-setting)列出了 `DARNER_` 选项、默认值及作用。
大部分玩家需要调整的设置均可在 F1 菜单中找到。

## 来自多个项目的积累与运行验证

Darner-Lite 基于 Darner，以及它所继承的 foxhound、VIctory 等项目。
原作者和贡献者的署名均保留。**v0.1.0** 基于上游提交 `962e4b2`。

### 本分支带来的改进

- **内存紧张时仍滞留的闲置缓冲。** 系统提交空间不足时，回收尚未使用的预分配缓冲。
- **停泊纹理池过度分配。** 限制空堆的预分配，并让并发分配的停泊纹理堆共同遵守 NonLocal 共享显存额度。
- **预算读数不一致引起的纹理移动判断。** 纹理停泊和回收使用同一次采样的预算与用量。
- **满池和 RT 扫描中的重复工作。** 显卡备用缓冲池已满时跳过多余的补充预算查询；同一 RT 结构地址只保留一个扫描项。
- **临时复制与内存分配。** 计算着色器缓存键时省去整块数据复制，生成命令列表计时标签时减少临时字符串分配。
- **更准确的内存与传输日志。** 小额 CPU/GPU 传输保留字节精度；持续渲染时定期记录内存放置信息；命令列表关闭失败时保留实际 HRESULT。

## 当前状态

目标是显存和系统内存有限的设备，包括 RTX 3060 Laptop 6GB、16GB 内存配置。
该配置上的实机测量仍待完成。

| | |
| --- | --- |
| Windows x64 Release 构建 | 通过 |
| 核心回归测试 | 通过 |
| 完整工作区回归 | 未完成 |
| R9000P 基础帧率、P99 帧时间和峰值内存 | 尚未实测 |

已知问题：

- **RT fault 页池满后仍可能无法接纳新页。** 本版尚未包含安全页复用。
- **低内存环境下的游戏稳定性仍待验证。** 不能据此认定所有 OOM、设备移除和场景切换崩溃均已解决。
- **游戏兼容性仍处于早期阶段。** 上游的渲染和兼容性限制仍然适用，上述修复不代表新增游戏兼容支持。

## 运行要求

使用[已编译的 Windows x64 EXE](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe)，
需要 Windows 10 或 11、支持 AVX2 的 CPU、SSD，以及安装较新驱动的 NVIDIA GeForce RTX 显卡。
还需支持 Direct3D 12 Shader Model 6.6 和直接索引描述符堆；使用网格着色器的场景需要相应硬件支持。
上游建议至少 32GB 内存；改善 16GB 设备上的运行表现是本分支的优化目标，尚不能作为已验证的最低配置。

## 工作原理与相关说明

- [发行说明](https://github.com/superhero-520/darner-lite/releases)：各版本改动和已知问题。
- [docs/architecture.md](docs/architecture.md)：运行时与图形层架构。
- [docs/troubleshooting.md](docs/troubleshooting.md)：常见错误和日志位置。
- [REFERENCE.md](REFERENCE.md)：保留的上游功能与运行参考。

## 致谢

- **[Darner](https://codefloe.com/TrustNo1/Darner)**：TrustNo1 及贡献者。
- **[foxhound](https://github.com/readmet3xt-lab/foxhound)**：readmet3xt-lab；**VIctory**：Marvisak；以及 Darner 所致谢的其他项目。
- 完整作者和第三方工作记录见 [CREDITS.md](CREDITS.md)、[上游致谢](REFERENCE.md#credits)及[第三方声明](release/compliance/THIRD-PARTY-NOTICES.txt)。

## 许可证

与 Darner、foxhound 一样，采用 GPL-3.0-or-later，见 [LICENSE](LICENSE)。
不属于该许可证范围的文件见 [docs/asset-policy.md](docs/asset-policy.md)。
第三方组件保留各自的许可证和声明。
