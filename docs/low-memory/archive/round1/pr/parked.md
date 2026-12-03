# [pr-fix][memory] Respect the parked pool’s empty-block limit when making heaps ahead

## Contributor role (optional)

—

## What it changes

After a pressure sweep, the shared-memory texture pool may allow demand growth and keep zero empty heaps. Its make-ahead test used the card pool’s ripeness target alone. A small allocation satisfied from an existing block could then trigger a fresh 64 MiB heap, which the next sweep immediately reclaimed.

Bound the make-ahead target by the spare limit the allocator already uses. The test still counts blocks currently being made. Demand allocations can grow the pool when an actual request needs more space, and the normal spare returns when the limit rises. The regression covers those transitions and uses an independent pool limit in tests that exercise speculative growth.

The standard `play` profile enables `DARNER_TEX_PARK`. A raw run without that option does not create parked heaps.

## How it was tested

- The comparison uses upstream `68cb7c85677733919455b75e8c8ea06821ea3177` (BASE) and standalone commit `53a45022992ceb30bedaf8b61675878017916ebb` (PR). The same probe ran on the combined tree at `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` and reproduced the PR result. Commands below use the checkouts for BASE and PR. The probe and its captured output are in the review kit (`checks/parked-isolated.log`).
- `python3 parked-pool-probe.py BASE PR` compiled the allocator under Rust 1.98.1 on Debian x86-64. Three existing or stress checks passed on the base. The new regression failed there with ten heap creations against the expected two. All four passed on the PR.
- With simulated 16 GiB host memory, 7 GiB non-local budget and 4, 6 or 8 GiB local budget, eight concurrent callers issued 4,096 small requests across 16 reclaim cycles per profile. In each profile, the baseline made 16 speculative blocks and the PR made zero. Each block describes 64 MiB, giving 1 GiB of cumulative allocation requests avoided per profile. These are synthetic heap IDs and request counts.
- The exercise also checked lock release during backing allocation and use of blocks old enough for their submissions. Windows heap creation latency, peak local/shared usage, texture correctness and gameplay frame times still need a hardware run.
- On the combined tree, the repository asset policy passed for 540 files. On Linux, `cargo test --workspace --locked` stopped at an unresolved `tracing` reference in `darner-game/src/prompts/playstation.rs`. The base reproduced the same error.
- The frozen base and combined candidate both built in locked Release mode for `x86_64-pc-windows-msvc` and ran `--help` and `--version` under Wine 10. The combined tree passed both Windows-target Clippy configurations and all five change-specific PE regressions.
- The full workspace run under Wine had failures on both revisions, including the baseline wave-width assertion. Some test processes aborted or timed out. Native Windows rendering and performance still need hardware validation. See `checks/BUILD.md` in the review kit for the full results.

## Checklist

- [x] This PR contains one change based on `main`.
- [x] The diff follows `docs/asset-policy.md`.
- [x] I recorded this PR's dependencies below.
  - Depends on: none

## Checked for overlap

- The same change also applies independently to later upstream `962e4b2`. A local replay of the five changes produced `73c2124`; `git range-diff` reports all five patches unchanged. The full Release and workspace figures above refer to the frozen comparison.
- [x] I searched the open pull requests for the same issue and for the files this touches.
- The open-file search found no open PR changing `pool.rs`. #269 concerned shared headroom for parked textures and #283 moved destruction out of the allocator lock. This change covers the make-ahead target after a pressure sweep.
