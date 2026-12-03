# RT fault 槽位与饥饿实验

原生 Windows Server 2022 WARP 作业与 Ubuntu Rust 作业均已通过。二者实际检出代码提交 `dfe78e0046fb9ecc0e8c0916a2b08f31b0e39316`。实验分支 `experiment/rt-native-phase3` 的文档提交 `d44a2e32bd9a15a104003f88907d1cfb09b3fde4` 保持相同的测试源码与工作流。[原生与 Linux CI](https://github.com/superhero-520/darner-lite/actions/runs/47047139874) · [复现步骤、结果和英文 PR 草稿](https://github.com/superhero-520/darner-lite/blob/d44a2e32bd9a15a104003f88907d1cfb09b3fde4/native/README.md)

WARP 适配器 `1414:008c`、D3D12 debug layer 启用。DIRECT 与 COMPUTE 各重复提交同一条已关闭的命令列表。旧目录读回 A=`0x12345678`、B=0、epoch=1，空目录为 0/0/2。一个仍未执行的 COMPUTE 读取和三条独立队列上各自延迟的发布回读均能阻止复用。安全条件满足后同一个 64 KiB payload 存储 B=`0xcafef00d`，新目录在 DIRECT/COMPUTE 读回 0/B/3，保留的空目录重提交仍为 0/0/2。负对照通过有效且全部存活的 D3D12 资源故意重新绑定旧目录，将 B 的字节读作 A。辅助目录、上传和回读缓冲另有开销。作业退出 0，已检查 ZIP 外层 SHA-256，与 GitHub 公布值一致。[WARP 产物 15691561192](https://github.com/superhero-520/darner-lite/actions/runs/47047139874/artifacts/15691561192)

Linux 原所有权模型 5/5、新公平准入模型 3/3。稳定故障集合中，固定从头扫描的负对照在 100 次服务机会内只处理 page 10；使用有界 FIFO 和循环扫描后 page 15 获服务 20 次。连续拒绝周转 4,096 次时，已有两项保持顺序。持续无法重建源数据、无限新故障或没有任何安全周转机会时不保证进度。中间快照 `9cbf414` 的 Windows job 通过，Linux job 曾因当时缺少独立 Rust 文件失败；完整定版已通过。云端同样以 rustc 1.98.1 复跑 8 项测试，使用 clang-cl 和 Windows SDK 26100 编译、链接 x64 PE。[中间运行记录](https://github.com/superhero-520/darner-lite/actions/runs/47047126388)

运行中的引擎仍缺跨录制的目录快照持有、所有实际读写别名的登记和数据可重建性证明。WARP 测试使用计算和复制队列操作合成数据。RTX 3060 Laptop 的硬件 DXR 构建、设备移除 #31、分页、帧时间和画面尚待实机测试。
