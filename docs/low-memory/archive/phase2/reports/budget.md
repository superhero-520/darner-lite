# Phase 2 local video-memory planning

## Reproduction and result

At base `43eaf14`, two DXGI local budgets only 1 MiB apart (7,679 and 7,680 MiB) produced effective budgets 513 MiB apart. With the texture park's 90% share, its admission line changed by over 460 MiB. Darner derives this planning budget from a live reading. Windows can change that reading while the adapter and its dedicated capacity stay the same.

Run `python3 docs/low-memory/phase2/test_budget.py 43eaf14` from the checkout with Python 3, Git and rustc 1.98.1 on PATH. It compiles each revision's actual `host::planned_budget`, `pool::park_target_with` and `pool::card_may_grow` with the candidate's Rust regression tests. The old policy fails the new boundary test. The updated policy passes both unit tests and the synthetic replay. Native Windows command: `cargo test --locked -p darner-gpu planned_budget_tests`.

| Windows local budget, MiB | Old planning budget, MiB | New planning budget, MiB |
|---:|---:|---:|
| 4,096 | 3,584 | 3,584 |
| 6,144 | 5,632 | 5,632 |
| 7,679 | 7,167 | 7,167 |
| 7,680 | 7,680 | 7,168 |
| 7,936 | 7,936 | 7,680 |
| 8,192 | 8,192 | 8,192 |
| 16,384 | 16,384 | 16,384 |

In a replay of 120 alternating samples at 7,679/7,680 MiB, local usage stayed at 6,750 MiB. The independent non-local reading was 2 GiB used of 7 GiB. With queue room available, default park share and no optional reserve, admission of another 64 MiB block flipped 119 times on the base and zero times on the candidate. The candidate refused that growth throughout. The trace measures policy decisions. Actual driver allocations, paging, shared placements and frame times still need a physical Windows run.

## Implementation and compatibility

`Host::video_memory_with_windows_budget` queries node 0 in both DXGI segment groups and returns effective local budget, local usage, shared budget and shared usage. It also preserves the raw local budget for diagnostics. CurrentUsage is OS process accounting. Individual ownership, local allocation size and migration require additional resource/ETW evidence.

The planner retains the full configured headroom up to 7.5 GiB. Beyond that point it releases one byte of reserve per extra byte of budget. With the default 512 MiB reserve, all raw budgets at or above 8 GiB produce the same effective budget as the base. The plan stays bounded by the Windows local budget, with the same 2 GiB floor where available. No timer, state, driver query or hardware-ID lookup was added.

At intermediate budgets the new line is more conservative. A working set that formerly fit at 7.5–8 GiB may park more textures in system memory, even with little budget fluctuation. Check non-local usage and texture reuploads as well as frame-time percentiles on this cohort. The user reserve controls the width of the transition. An explicit `DARNER_VRAM_BUDGET_MB` retains priority. `DARNER_SMALL_CARD_HEADROOM_MB=0` disables the automatic reserve with either binary. Comparing those switches changes the policy under test; use unmodified auto settings for before/after hardware runs. Reverting this isolated source change restores the original threshold.

This is a continuous response to changing budget. Stateful hysteresis is already present in texture residency's `plan` and in system RAM pressure enter/recover thresholds. The current patch adds no global low-memory flag. Further DXGI notification work needs evidence that periodic budget reads miss consequential changes, plus coordination with existing direct reads on allocation paths.

## English PR draft

**[pr-fix][memory] Taper the local VRAM reserve across the small-card budget boundary**

### What it changes

Release the configurable small-card headroom gradually above the 7.5 GiB boundary. Previously a 1 MiB increase from 7,679 MiB could release the entire default 512 MiB reserve. The new calculation preserves the reserve at lower budgets, the explicit budget override and the requested reserve's zero setting. It adds no queries or shared state.

### How it was tested

- Ran `python3 docs/low-memory/phase2/test_budget.py 43eaf14` on Linux with rustc 1.98.1. The new boundary assertion reproduces on the base. The fixed version passes and removes all 119 admission flips in the alternating-budget trace.
- Checked 4, 6, 8 and 16 GiB inputs, 64/512/2,048 MiB reserves, exact byte boundaries, explicit overrides, zero headroom and an unknown budget.
- Physical gameplay, WDDM paging and frame-time impact remain unmeasured.

### Checklist

- Based on the fork's requested `43eaf14` baseline. No prerequisite PR.
- Source, regression, reproduction command and asset policy check included.
- The older small-card headroom work is [CodeFloe #247](https://codefloe.com/TrustNo1/Darner/issues/247). The broader plan is [CodeFloe #215](https://codefloe.com/TrustNo1/Darner/issues/215). Neither tests the one-byte boundary.

### Checked for overlap

Reviewed the 25 open CodeFloe PRs. PRs #138, #164, #165, #224, #276, #310 and #322 touch host.rs. None cover this calculation.
