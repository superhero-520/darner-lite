# Darner-Lite

Darner-Lite 是面向低显存、低内存 Windows x64 设备的 Darner 优化分支，运行 Xbox Series X|S 游戏。[上游 Darner](https://codefloe.com/TrustNo1/Darner) · [English](README.md)

[下载 darner.exe](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe) · [版本更新](https://github.com/superhero-520/darner-lite/releases)

将 EXE 放在合法取得的完整游戏目录中，与游戏可执行文件放在一起，双击启动，按 **F1** 打开设置。

## v0.1.0 解决的问题

本版基于上游 `962e4b2`，包含以下修复。

- 系统提交空间紧张时，回收尚未使用的预分配缓冲，释放闲置内存。
- 限制停泊纹理池中空堆的预分配，并让并发分配的停泊纹理堆共同遵守共享显存额度。
- 纹理停泊和回收使用同一次读取的预算与用量，修正预算变化后资源移动方向判断不一致的问题。
- 显卡备用缓冲池已满时，跳过多余的补充预算查询。
- 同一 RT 结构地址只保留一个扫描项，避免重复登记和扫描。
- 计算着色器缓存键时省去整块数据复制，生成命令列表计时标签时减少临时字符串分配。

## 新增与改进

- 性能日志保留小额 CPU/GPU 传输的字节精度，便于准确统计 Host Copy 等传输量。
- 持续渲染时定期输出内存放置信息。命令列表关闭失败时记录实际 HRESULT，区分 OOM、设备移除等错误。

## 已知问题

- RT fault 页池满后仍可能无法接纳新页，安全页复用尚未完成。
- RTX 3060 Laptop 6GB、16GB 内存设备上的基础帧率、P99 帧时间和峰值内存收益仍待实机验证。
- 游戏兼容性仍处于早期阶段。Windows 原生构建和核心回归已通过，完整工作区回归尚未完成。

[许可证](LICENSE) · [原作者与致谢](CREDITS.md) · [第三方声明](release/compliance/THIRD-PARTY-NOTICES.txt) · [上游功能与运行参考](REFERENCE.md)
