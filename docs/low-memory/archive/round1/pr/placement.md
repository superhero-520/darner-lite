# [pr-diagnostics][memory] Restore the five-second memory placement report

## Contributor role (optional)

—

## What it changes

During steady rendering the frame meter checked placement reporting roughly once per second. Each check replaced the timestamp used as the start of the five-second interval. Consequently the interval never elapsed and a forced report could disappear for an entire run.

Advance the shared timer only when five seconds have elapsed. Its lifetime follows the process-wide placement counters across presenter recreation. The existing report switch and active-resource checks run before querying the adapter. A visible report includes both DXGI segment groups and their usage and budget.

## How it was tested

- The comparison uses upstream `68cb7c85677733919455b75e8c8ea06821ea3177` (BASE) and standalone commit `01b1e32a6aaf0dcfcd5eab6c0324261a3ef54760` (PR). The same probe ran on the combined tree at `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` and reproduced the PR result. Commands below use the checkouts for BASE and PR. The probe and its captured output are in the review kit (`checks/placement-isolated.log`).
- `python3 placement-probe.py BASE` and `python3 placement-probe.py PR --fixed` compiled the corresponding source gates with Rust 1.98.1 on Debian x86-64. Polling at one-second intervals for 12 seconds produced zero due reports on the baseline and two on the PR, at 5 and 10 seconds.
- Further ticks at 28,000, 28,000, 32,999 and 33,000 ms produced one due report on the baseline and two on the PR, at 28,000 and 33,000 ms. A long gap allows one report on resumption. The first eligible check claims that timestamp. The committed regression covers both sequences.
- The probe tests the scheduler. The values returned by DXGI, emission into a live Windows log and overhead on the presentation thread still require a Windows run.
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
- #246 changed how the report accounts for a graphics heap twin. The open-file search found other changes to `host.rs` in #138, #164, #165, #198, #224, #276 and #310. None covered this timing condition.
