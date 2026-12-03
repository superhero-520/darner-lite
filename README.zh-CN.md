# darner-lite

darner-lite 基于 [Darner](https://codefloe.com/TrustNo1/Darner)，研究 Windows PC 在独立显存和系统内存紧张时的资源分配、缓存与帧时间。首轮针对 4、6、8 GiB 模拟预算验证了五项修复。实际 R9000P 上的基础 FPS、P99 和画面稳定性仍待同机对照。

公共开发分支为 `main`。第一轮五项修复、停泊纹理的当次预算采样、NonLocal 并发分配上限、满池时跳过 DXGI 查询以及命令列表诊断已进入稳定路径。RT 页槽复用和 OOM prelude 重录留在本地实验分支。各项取舍和复原方法见[开发交接](HANDOFF.md)。

从合法持有的本地源码运行三版本快测，工具会隔离存档与缓存，并保留失败及中断记录。BCPack 解码需通过 `DARNER_BCPACK_TABLES` 指定自备的合法外部表。[R9000P 操作说明](docs/low-memory/R9000P-ABC.md) · [BCPack 配置](docs/bcpack.md) · [Windows 原生构建](https://github.com/superhero-520/darner-lite/actions/workflows/windows.yml) · [发行审计](docs/low-memory/REDISTRIBUTION.md)

## Windows 本机构建

在装有 Git、Visual Studio C++ Build Tools 和 Windows SDK 的 x64 开发者 PowerShell 中运行以下命令。Rust 工具链由项目固定。

```powershell
git clone https://github.com/superhero-520/darner-lite.git
cd darner-lite
cargo build --release --locked -p darner
.\target\release\darner.exe --version
```

运行游戏需使用自己合法取得的本地副本。游戏文件、存档、运行时着色器缓存和厂商 SDK 不随项目分发。实机验证使用相同场景、画质和驱动，关闭插帧后再比较基础帧率及帧时间。[英文文档](README.md) · [资产要求](docs/asset-policy.md)
