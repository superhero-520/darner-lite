# darner-lite

darner-lite 基于 [Darner](https://codefloe.com/TrustNo1/Darner)，研究 Windows PC 在独立显存和系统内存紧张时的资源分配、缓存与帧时间。首轮针对 4、6、8 GiB 模拟预算验证了五项修复。实际 R9000P 上的基础 FPS、P99 和画面稳定性仍待同机对照。

- [低内存开发交接](docs/low-memory/HANDOFF.md) 记录了五项独立修复、上游版本及测试范围。
- [Windows 原生构建](https://github.com/superhero-520/darner-lite/actions/workflows/windows.yml) 按提交构建，输出来源、校验值和测试结果。
- [上游同步](docs/low-memory/UPSTREAM.md) 说明如何在独立工作树上重放补丁。
- [发布条件](docs/low-memory/REDISTRIBUTION.md) 记录源码与完整可执行文件的再分发差异。

从已有、获准使用的本地源码一键构建冻结基线和五项优化版，可下载[Windows A/B 构建工具包](https://raw.githubusercontent.com/superhero-520/darner-lite/674e7a5d18b47bf9b19777a2fb0d5ddde105b437/darner-lite-local-build-kit.zip)。另见[第二阶段补丁及结果](https://github.com/superhero-520/darner-lite/tree/review/phase2)与[独立 RT 实验](https://github.com/superhero-520/darner-lite/tree/experiment/rt-fault-protocol)。

## Windows 本机构建

在装有 Git、Visual Studio C++ Build Tools 和 Windows SDK 的 x64 开发者 PowerShell 中运行以下命令。Rust 工具链由项目固定。

```powershell
git clone https://github.com/superhero-520/darner-lite.git
cd darner-lite
cargo build --release --locked -p darner
.\target\release\darner.exe --version
```

运行游戏需使用自己合法取得的本地副本。游戏文件、存档、运行时着色器缓存和厂商 SDK 不随项目分发。实机验证使用相同场景、画质和驱动，关闭插帧后再比较基础帧率及帧时间。[英文文档](README.md) · [资产要求](docs/asset-policy.md)
