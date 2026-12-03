# Shared-memory admission and the four phase-two candidates

Reviewed against fork candidate `f1505c0` and CodeFloe main `8a7ff4c02b9616a2a772b2a1389b94cb1d361390` on 2026-12-03. No title data was used.

## Merge decisions

| Patch on the candidate branch | What the evidence establishes | Decision |
| --- | --- | --- |
| `ac0079e` · `host::planned_budget` | The 7,679 → 7,680 MiB input boundary formerly released 512 MiB of default reserve in one step. A 120-sample policy replay changed 119 admission flips to zero. The candidate keeps additional headroom when a 7.5–8 GiB budget stays steady, so a formerly local working set may require more parking or uploads. Both policies agree at the default 4, 6, 8 and 16 GiB sample points. | Keep in the test candidate. Before enabling in a release, capture sustained 7.5–8 GiB and fluctuating budgets with the default reserve. Compare NonLocal usage, reloads and frame-time tails. The explicit budget override remains in force. Reverting this commit restores the earlier transition. |
| `7b29f91` · `pool::room`, `resource::park::tick` | The worker and the empty-block sweep previously took usage from the new sample and a target from a previous draw sample. A cut could request up to 256 MiB of promotion while the fresh sample requires parking. The paired implementation repairs that direction and leaves the steady control unchanged. Existing copies still need to satisfy the victim, pending-byte and cooldown rules. | Recommend independent merge as a budget-consistency fix. Test mode 1 for empty blocks and mode 2 for actual copy movement. No extra DXGI query or lower-level release path is added. |
| `9d6978f` · `HostList::record_prelude` | An OOM recording failure now gets one fresh allocator and list. `create_prelude` closes the fresh list before the normal reset/record sequence. The failed pair goes through `host::retire`, which consults queued, started and finished submissions. The second attempt reuses the prepared staging, explicitly clears the previous detile marks, and records the plan again. Only the closed replacement list can be returned for submission. Persistent OOM and secondary creation failure propagate. | Keep on the recovery candidate pending a Windows D3D12 run covering actual Close/Reset, multiple outstanding submissions and an upload/detile prelude with readback verification. A successful Rust model establishes the bounded control flow. It cannot establish driver memory recovery or output equivalence. Measure the peak with both pairs temporarily alive. Revert this commit to restore the earlier retry. |
| `8158686` · `HostList::close`, `list_close_error` | The fatal path reports the original Close HRESULT. An unsuccessful empty reset logs its own error separately. Memory queries run when formatting an OOM diagnosis. The pre-existing empty-list recovery policy still exists and can skip work after an injected failure. | Recommend independent merge for diagnostic correctness. This has no measured frame-time or OOM-rate improvement. No queue or allocator lifecycle decision changes. |

The prior Windows job built the optimized executable, passed version/help, four focused Rust regressions and both Clippy configurations. Reapplying the four byte-verified patches to `43eaf14` in the same order and with the workflow's three source paths reproduced all four native CI Git tree IDs. The final tree `b375e8de0287b93d6ca0892fdf5d79dc3eba3730` has the same `crates/` content as `f1505c0`. These results cover the four phase-two patches. [Native verification](https://github.com/superhero-520/darner-lite/actions/runs/47032323148)

## Phase-three finding

`draw::State::heap_textures` publishes a DXGI sample via `pool::park_card_room`. The pool sweep also calls `refresh_park_shared_room`. Both compute an allowance in bytes. With texture parking enabled, `pool::texture` uses `park_block_allowed` and `take_headroom` to debit a 64 MiB parked block before asking `parked_heap` to create it. That final gate already enforces an 85% NonLocal limit, using the last draw sample. Previously the allowance accounted for the configurable shared reserve, physical RAM, instant available commit and the maximum parked size. It omitted the final 85% limit. Multiple allocations on one sample could individually pass the final gate while collectively crossing its limit.

Commit `d0fee1e` adds the same 85% ceiling to the byte allowance. New requests see the allowance consumed by other threads. The second check still sees critical commit pressure that may have appeared after sampling. New blocks can be deferred before the driver call. When a budget refusal reached the old inner gate, `parked_heap` returned `None` and the outer pool treated it as a failed attempted allocation, which can start its 500 ms growth backoff. Actual driver failures retain that treatment. Existing pieces, eligible holes, and GPU completion tracking use the existing paths.

## Deterministic results

Each synthetic high-budget sample starts two 64 MiB blocks below the existing 85% limit. The low sample reduces that budget by 1 GiB at fixed usage. We tested 120 alternating readings, 60 at each level, separately at 4, 6, 8 and 16 GiB Local. Each phase tests independent identical snapshots. Counts cannot be added up as simultaneous residency or real memory savings.

| NonLocal budget and reserve | Grants per high sample, before → after | Grants per low sample | Low samples reaching the inner refusal, before → after |
| --- | ---: | ---: | ---: |
| 7 GiB, explicit 0 keep-free reserve | 18 → 2 | 0 | 60 → 0 |
| 32 GiB, default reserve capped at 3 GiB | 30 → 2 | 0 | 60 → 0 |
| 7 GiB, default reserve | 0 → 0 | 0 | 0 → 0 |

At all four Local sizes, eight simultaneous reservations for two blocks yielded eight grants in the old implementation and exactly two in the new one. The new regression also covers recovery, a remaining commit allowance one byte short of a block, critical commit, unavailable shared budget, and a stricter user reserve. The pre-existing regression for shared budget, host RAM and commit floors passes on both sides. The old and current upstream versions fail the new concurrency assertion. Rolled back to the pre-change code, the invalid grants reappear. No PCIe transfer, allocation, frame time or image is measured by the replay.

Run the source comparison with Python 3, Git and rustc 1.98.1. The script compiles the production Rust functions from each revision, the candidate's unit tests and the controlled input trace.

```console
python3 docs/low-memory/phase3/test_park_nonlocal.py f1505c0
python3 docs/low-memory/phase3/test_park_nonlocal.py 8a7ff4c02b9616a2a772b2a1389b94cb1d361390
cargo test --locked -p darner-gpu --lib parked_block_reservations_share_the_nonlocal_ceiling_between_samples
```

On a 16 GiB machine where the default shared reserve is stricter than 85%, this change alone may have no visible effect. A new sample can reset the allowance while driver accounting is still catching up. Other consumers can also use memory after the sample. The test bounds requests sharing an allowance. A system-wide reservation across refreshes would require accounting for pending creations and releases. Leave the remaining headroom in bytes and watch the allocation/refusal counters, NonLocal budget, available commit and recovered texture draws in a hardware run. Parked textures may wait if both placement pools are full. Reverting `d0fee1e` restores the old gate. No new mode switch is needed for this existing limit.

## Low-memory mode and upload scope

`ahead::first` already scales its default to 512 buffers on small hosts versus 4,096 on larger ones. Its optional `DARNER_LOWSPEC_ADAPTIVE=1` trims idle, never-issued buffers with independent physical/commit and Local pressure thresholds. That setting only affects the ahead store. The texture-pool planner separately honors current Local and NonLocal samples, the configured parked maximum and physical/instant-commit floors. A single global flag would couple distinct owners without evidence of a net benefit. Keep the existing switches and automatic budgets for the A/B tests.

The code path for retry records `PreludeUpload::record` again into a different command list. The first recording failed before submission. Two recordings alone cannot establish that the GPU transferred the same payload twice. For steady-state duplicate transfers, compare copy bytes, waits and texture output before changing dirty detection. Existing PRs #340 and #330 cover changed 4 KiB uploads and bounded submission sends. #322 changes prelude threading. Keep those tests separate from an OOM replay. [Changed-block uploads](https://codefloe.com/TrustNo1/Darner/pulls/340) · [Bounded sends](https://codefloe.com/TrustNo1/Darner/pulls/330) · [Prelude threads](https://codefloe.com/TrustNo1/Darner/pulls/322)

## English PR draft

**[pr-fix][memory] Charge parked heap growth against the shared memory ceiling**

### What it changes

Include the existing 85% DXGI NonLocal limit in the byte allowance consumed by parked block allocations between samples. Preserve the instant commit and physical RAM floors, the configurable shared reserve and the final critical-commit check before heap creation. This prevents concurrent allocations from repeatedly spending the same shared room and avoids treating a known budget refusal as a driver allocation failure.

### Verification

The source-level regression reproduced on the candidate base and current upstream. With room for two blocks, eight concurrent callers could all reserve one on both bases. The change grants two. The 4/6/8/16 GiB Local controls, a high shared-budget configuration and the existing 16 GiB-system default case are recorded above. Actual WDDM paging, title output and steady-state frame times still need a hardware comparison.

### Related work

Reviewed 41 open CodeFloe PRs on 2026-12-03. None touched `crates/darner-gpu/src/pool.rs` or `crates/darner-gpu/src/ahead.rs`. #269 introduced byte allowances for host physical/commit floors. Current main's `8a7ff4c` tunes optional parked texture compaction. Both address adjacent mechanisms. [Previous headroom fix](https://codefloe.com/TrustNo1/Darner/pulls/269) · [Current compaction](https://codefloe.com/TrustNo1/Darner/commit/8a7ff4c02b9616a2a772b2a1389b94cb1d361390)


## Ahead refill polling

After the first lot is made, `ahead::fill` sleeps for 20 ms on an idle pass. Once card buffers have been requested, it formerly called `Host::video_memory` before checking whether the store had reached its goal. Each successful call reads Local and NonLocal via `IDXGIAdapter3::QueryVideoMemoryInfo`. Neither result can affect allocation in a full store. The initial-lot completion condition also short-circuits when its card count is full. Commit `7eb1224` checks demand and capacity before querying. A depleted store still reads the current budget on each refill pass. The opt-in adaptive sample used to decide whether to discard already idle stores and the critical-commit probe still run at their own intervals.

The replay compiles the actual refill and first-lot decisions. It compared 4,800 combinations from each revision, including 4/6/8/16 GiB Local, unknown figures, full and pressured budgets, an unused card lane, changing goals and both pressure flags. Each tuple records the decision to refill shared buffers, refill card buffers, and finish the first lot. All matched. Fifty idle passes changed 50 successful budget calls (100 segment queries) to zero. A three-pass refill with room, no room and room again still issued three budget calls. These counts measure one worker. Real-time CPU savings and driver call duration have not been measured.

The engine's benchmark reads the most recent budget observation and its age. When rendering and other producers are quiet, the last observed DXGI figures can age longer. An idle worker can also report a budget step later in the log. Every consumer that explicitly requests current figures retains its own query. Revert `7eb1224` alone to restore polling for a controlled comparison.

### English PR draft for the ahead worker

**[pr-performance][memory] Skip DXGI refill queries when the ahead card store is full**

Check demand and pool capacity before sampling the live DXGI budget for a speculative 64 KiB card buffer. Each idle iteration previously queried both memory segments even when there was no free slot to fill. Keep the independent adaptive pressure sample and the critical-commit release path running. The first-lot transition and each actual refill opportunity retain their previous decisions.

Run `cargo test --locked -p darner-gpu --lib a_full_card_store_needs_no_refill_budget_query` and `python3 docs/low-memory/phase3/test_ahead_poll.py e01f9e8`. The latter replays both revisions' production decisions. Independent source replays also passed against fork candidate `f1505c0` and upstream `8a7ff4c`. Of the 41 open CodeFloe PRs, none changed `ahead.rs`. The existing 8 GB report covers testing the ahead percentage. [CodeFloe #84](https://codefloe.com/TrustNo1/Darner/issues/84)

## Build and regression evidence for both changes

The Windows-target GPU crate was compiled with rustc 1.98.1 for `x86_64-pc-windows-msvc`. Seven individually selected tests ran in that test executable under Wine 10.0. The two new regressions, the existing parked-block physical/commit-floor regression and the four phase-two cases in the first table each reported exactly one pass. The test executable SHA-256 was `89f106c97c84102da332671adc7706d5967f48e0f065f4ac9b2dee2fced14505`. This is the hash of a debug test binary. The Windows-target Clippy check passed for all GPU crate targets and all features with warnings denied (`cargo clippy --offline --locked --target x86_64-pc-windows-msvc -p darner-gpu --all-targets --all-features -- -D warnings`). The asset-policy scan passed all 572 files in the candidate checkout. The native Windows Release result above predates both new changes.

## Integrating the new fixes

The fork's remote main was `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9` at verification. Each individual patch applied cleanly to that tree and to CodeFloe `8a7ff4c`. A fresh local branch based solely on the fork main also received both cherry-picks in order. Its two new commits are `455cd19` and `f4d8784`. Its complete diff contains only `pool.rs`, `ahead.rs` and their two replay scripts. Both replays passed against the unmodified fork main. No phase-two source or RT experiment was imported. A maintainer can pick either fix independently. The following reproduces the joint case on a local branch.

```sh
git switch -c verify/phase3-budget e01f9e8
git cherry-pick -x d0fee1e 7eb1224
python3 docs/low-memory/phase3/test_park_nonlocal.py e01f9e8
python3 docs/low-memory/phase3/test_ahead_poll.py e01f9e8
git diff --stat e01f9e8..HEAD
```

Recommend the NonLocal accounting fix for enforcing the existing ceiling and the ahead change for removing redundant DXGI calls. The synthetic tests establish the budget decisions and query counts. Frame-rate and residency effects still require measurements on hardware. Keep their scopes and the four earlier decision points separate when preparing a release.
