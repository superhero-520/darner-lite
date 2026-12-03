# [pr-fix][memory] Release unissued ahead buffers when commit becomes critical

## Contributor role (optional)

—

## What it changes

The ahead worker could sleep with its shared and card stores full before looking at critical commit. Even when it did see critical commit, the worker paused refills and kept the buffers it had already made. A full idle store could therefore consume headroom throughout a pressure episode.

Check critical commit before the full-store sleep. When pressure is critical, detach the unused contents of each store and release the handles outside the store mutex. The worker checks a full idle store at most once per 200 ms and consults the pressure state before allocating. Each lane keeps its existing allocation-failure retry deadline through the pause. Buffers already checked out remain with their callers.

## How it was tested

- The comparison uses upstream `68cb7c85677733919455b75e8c8ea06821ea3177` (BASE) and standalone commit `5c83cedcd32362e0cf35e6eefca6e633f23494f8` (PR). The same probe ran on the combined tree at `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` and reproduced the PR result. Commands below use the checkouts for BASE and PR. The probe and its captured output are in the review kit (`checks/ahead-isolated.log`).
- `python3 ahead-probe.py BASE` and `python3 ahead-probe.py PR --fixed` exercised the actual worker on Debian x86-64 using Rust 1.98.1, counted mock resource handles and injected the critical-commit signal. The fixed run also passed eight module tests, including the full-store regression, recovery gates and independent retry lanes.
- The exercise filled each lane with 512 or 4,096 buffers, borrowed one from each lane and allowed the worker to replace both. Under critical commit the baseline retained 512 or 4,096 idle handles **per lane**. The fix released all of them, kept both loans valid and refilled after recovery. At 64 KiB per handle the two test sizes represent 64 MiB and 512 MiB of idle resource descriptions across both lanes.
- These sizes are controlled probe inputs. Windows commit, local residency, placement overhead and time to refill after a real pressure episode still require driver measurements. The scenario used synthetic resources throughout.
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
- No open PR changed `ahead.rs` or covered this full-store retention case in the overlap search. The broader budget-management discussion is #215.
