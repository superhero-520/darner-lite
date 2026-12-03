# Source revisions and reproduction results

Each patch is a full-index Git diff between one existing commit and its first parent. The original Git author display name for all six commits is `super hero`. The hashes identify the source commit with its original attribution. To reproduce the patch file from a source checkout, use Git Bash and replace `COMMIT` with its full hash.

```sh
git diff --binary --full-index --no-ext-diff --no-textconv COMMIT^ COMMIT -- > change.patch
```

| File | Source commit | Original parent |
| --- | --- | --- |
| [01 · Adaptive reserve](patches/01-adaptive-reserve.patch) | `be80bd340a437785fde51cef1b95e6bd0becb23d` | `43eaf1418b271a7f21d649ecd478206f94fe8881` |
| [02 · Sampled parking budget](patches/02-parked-budget.patch) | `d557a35a173e8d72dd93e1ef7395239342f8a3cd` | `be80bd340a437785fde51cef1b95e6bd0becb23d` |
| [03 · Prelude OOM retry](patches/03-prelude-retry.patch) | `7e58ddfd259f735e6271bcd915c594782eb9531e` | `43eaf1418b271a7f21d649ecd478206f94fe8881` |
| [04 · Close HRESULT](patches/04-close-hresult.patch) | `33509af226371e164b5cdb0106f28593da4caece` | `7e58ddfd259f735e6271bcd915c594782eb9531e` |
| [Experiment 01 · RT fault reporting](experiments/01-rt-fault-report.patch) | `84cbca462aaee0f4d58aacc5cabd7a804ec659d4` | `43eaf1418b271a7f21d649ecd478206f94fe8881` |
| [Experiment 02 · RT ownership model](experiments/02-rt-ownership-model.patch) | `6ab879d165bcb930f33823b7042e424751501c73` | `84cbca462aaee0f4d58aacc5cabd7a804ec659d4` |

The standalone reports [reserve boundary](reports/budget.md), [parking budget](../../phase2/park-budget.md) and [RT ownership](experiments/rt-fault-recovery.md) reproduce the source documents in commits `be80bd3`, `d557a35` and `6ab879d`, respectively. The [transfer audit](reports/transfers.md) and its linked PR drafts reproduce the Markdown of `226453921bc751cd26f373f88107ea3f5823fc86`, from `docs/low-memory/phase2/` in the source checkout. The SHA-256 manifest covers each distributed patch, report, archived and unpacked kit file.

## Verification on the Linux cloud host

Git 2.56.1, Python 3.12.14 and rustc 1.98.1 (48a229cea). For every patch, loading its parent via `git read-tree`, running `git apply --cached --check`, then applying it to that index reproduced the exact original commit tree. A new detached worktree accepted all four default patches in sequence with `git apply --index`. Its final tree matched `git merge-tree --write-tree d557a35 33509af`. A second clean worktree accepted the experimental pair in order and reproduced the tree of `6ab879d`.

| Synthetic test | Frozen baseline | Patched worktree |
| --- | --- | --- |
| 120 alternating DXGI budget samples around the small-card boundary | 119 admission changes, 60 samples allowed an extra 64 MiB block. The new boundary assertion failed as expected. | 0 admission changes, 0 such samples. All 3 tests passed. |
| Sampled budget fell from 8 GiB to 4 or 6 GiB | Park 0 MiB, promote 256 MiB in each falling-budget case. | Park 256 MiB, promote 0 MiB. The default and two override regression runs passed. |
| Sampled budget rose from 4 GiB to 8 GiB | Park 256 MiB, promote 0 MiB. | Park 0 MiB, promote 256 MiB. The steady 16 GiB control agreed on both sides. |
| Separate RT diagnostics, 1,000 denied frames at each cap | 0 sampled reports identifying both denial and cap, at 2 and 16 slots. | 49 and 10 sampled reports. The real fault handler still performed 0 new map attempts and 0 releases at both caps. |
| Separate RT ownership protocol | See the original model assumptions in the experimental patch. | 5 standalone Rust tests passed with synthetic data. |

Measurements above exercise policy decisions, CPU-visible directory state and a fence/ownership model. RTX 3060 Laptop frame times, real WDDM residency, sustained pressure and visual correctness require a hardware capture. See the [transfer audit](reports/transfers.md) for the source authors’ separate Windows-target and Wine test results.
