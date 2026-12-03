# Darner-Lite

Darner-Lite 面向独立显存和系统内存有限的 Windows x64 设备。其上游为 Darner。[English](README.md)

## 下载与运行

**目前没有可公开下载的正式 EXE。** 当前候选在解码部分 BCPack 数据时仍需要外部表。完成替代实现的正确性和第三方授权核验后，正式版将发布到 GitHub，唯一的自定义附件为 `darner.exe`。版本说明会列出 SHA-256、源码提交和更新内容。[官方发行页](https://github.com/superhero-520/darner-lite/releases)

正式版发布后，将 `darner.exe` 放入自己合法取得的 Xbox Series 游戏目录，与游戏可执行文件放在一起，双击启动，用 **F1** 打开设置。

## 候选版更新

系统提交量紧张时回收闲置上传缓冲，限制共享显存上的并发分配和空闲堆增长。缓冲池满时跳过重复 DXGI 查询，命令列表计时标签减少临时分配，小额 Host Copy 也会准确计入统计。R9000P 实机的基础帧率与 P99 仍待测量。

公开开发分支仅保留 `main`。[开发交接](HANDOFF.md) · [许可证](LICENSE) · [原作者和项目致谢](CREDITS.md) · [第三方声明](docs/bcpack-third-party.md)
