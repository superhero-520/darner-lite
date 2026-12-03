# 发布门禁的只读 dry run

手动触发运行 `47037725892`，attempt 1，工作流与实际 checkout 均为 main `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`。本次请求指定 `tag=frozen-round1`、`publish=false`。GitHub REST 运行元数据未返回 dispatch inputs；verify 作业日志另外确认了 tag 值与 checkout SHA。[运行](https://github.com/superhero-520/darner-lite/actions/runs/47037725892) · [固定工作流](https://github.com/superhero-520/darner-lite/blob/e01f9e8ede2af9ab919cd236242cb1a65acfa8b9/.github/workflows/promote-release.yml)

`verify` 在 **Read the reviewed source and approval** 命中预期拒绝。审批清单内容为 `{}`，日志记录 `ValueError: No reviewed approval for frozen-round1` 和退出码 1。后续源码校验、二进制 smoke test 和产物交接均跳过。GitHub 将整体结论记为 **failure**，发布作业 **skipped**，该次运行的产物数为 0。两项不可由此推断的结果是获批条目能否完整晋级，以及真实 EXE 能否启动。[verify 作业](https://github.com/superhero-520/darner-lite/actions/runs/47037725892/job/144018035802) · [固定审批清单](https://github.com/superhero-520/darner-lite/blob/e01f9e8ede2af9ab919cd236242cb1a65acfa8b9/release/approved.json)

运行后只读查询 `git/ref/tags/frozen-round1` 与 `releases/tags/frozen-round1`，均为 HTTP 404。仓库可见的 tags 与 releases 列表当时也均为空。取证时间和端点状态见同目录的 `post-run-gate.json`，步骤状态见 [run-status.json](run-status.json)。
