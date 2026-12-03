# [pr-performance][memory][shaders] Hash shader cache keys without joining the input buffers

## Contributor role (optional)

—

## What it changes

Each disk cache lookup concatenated the translator’s 32-byte build fingerprint and the entire shader container in a new allocation. That allocation and copy happened even on a cache hit. On a miss, translation consumed the copied container payload.

Feed both slices to the existing BLAKE3 key calculation in their original order. Translate the caller’s original container on a miss. The tests compare split and contiguous inputs, including empty parts and splits near a BLAKE3 chunk boundary, and check that the previous key locates the file published by the new path. The converter ID, version, fingerprint and container bytes keep the same on-disk hash.

## How it was tested

- The comparison uses upstream `68cb7c85677733919455b75e8c8ea06821ea3177` (BASE) and standalone commit `ded69e94d00ab3a501ac640243235b4a4dd42867` (PR). The same probe ran on the combined tree at `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` and reproduced the PR result. Commands below use the checkouts for BASE and PR. The probe and its captured output are in the review kit (`checks/shader-key-isolated.log`).
- `python3 shader-cache-probe.py BASE --target-dir TARGET` and the same command on the PR ran the production cache path using a synthetic 1 MiB container and a local test cache. A tracking allocator counted allocations of exactly 1,048,608 bytes. Across 128 warm hits the count fell from 128 to zero, eliminating 134,221,824 bytes of cumulative allocation requests in that size class. The cold miss also avoided one such allocation and passed the original slice to the test translator.
- All four probe tests passed on the base, PR and combined tree, covering cache hits, an unreplaceable file and environment settings that distinguish cache entries. The compatibility test checks the original contiguous-key path. The measured quantity is allocation volume in the selected size class. Peak RSS, real shader sizes, translation latency and rendered FPS require separate measurements.
- A separate warm-cache run of the real lookup on a pinned Linux EPYC hardware thread alternated 24 baseline/PR pairs, 512 hits per timed batch, with a 1 MiB synthetic container. Median thread CPU per hit was 223.447 µs on BASE and 191.237 µs on PR. The median paired reduction was 13.467% (interquartile range 8.887% to 17.535%). Three pairs regressed. The 48 batch readings are in `checks/shader-cache-cpu.csv`.
- Validation used Debian x86-64 and Rust 1.98.1. Shader generation, driver pipeline compilation and gameplay on wave32 or wave64 hardware were outside this experiment.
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
- #183 and #295 also touch `shader_cache.rs` for translation variants. The overlap search found no open PR removing the joined key buffer.
