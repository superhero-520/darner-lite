# Darner-Lite 维护说明

稳定线为 `main`。v0.1.0 的 Windows x64 可执行文件来自 `6379ead`，引擎基于 Darner `962e4b2`。面向用户的改动、运行要求和已知问题记录在[中文 README](README.zh-CN.md)。正式附件及 SHA-256 见[发行说明](https://github.com/superhero-520/darner-lite/releases/tag/v0.1.0)。

## 构建与验证

维护者使用仓库锁定的 Rust 工具链和 Cargo 依赖，在 Windows x64 MSVC 环境构建。CI 对已获准使用的上游编译输入校验摘要，再执行 Release 构建和核心回归。完整工作区测试单独报告。v0.1.0 的原生构建和核心回归已通过，完整工作区验证仍待完成。[Windows 验证流程](docs/low-memory/windows-ci.md) · [发行核验与第三方材料](release/README.md)

## 继续开发

- 按实际硬件记录相同场景下的基础帧率、P99 帧时间、Local/NonLocal 用量和剩余系统提交空间。合成预算测试已有结果，实机峰值与持续运行表现仍待验证。[硬件对照流程](docs/low-memory/hardware-comparison.md) · [帧时间分析](docs/low-memory/phase3-frame-attribution.md)
- RT 页池满后的安全复用仍在实验阶段。合入前需要验证多队列完成条件、命令列表重新提交、页内容可恢复性及画面正确性。[WARP 实验记录](docs/low-memory/phase3/rt-warp/RESULTS.md)
- 新的上游改动先在本地逐项对照。提交记录、固定版本补丁和测试入口用于重放与复现。[上游同步](docs/low-memory/UPSTREAM.md) · [显存预算回归](docs/low-memory/phase3/budget-review.md)

旧版交接、审查草稿、分支盘点和逐次 CI 回执可从清理前的提交取回。[历史开发记录](https://github.com/superhero-520/darner-lite/tree/522910165080e2457e2cc7ac0bda90bb7effe056/docs/low-memory)
