# [pr-diagnostics][memory][RAYTRACING] Report unresolved RT faults at the page cap and exercise safe turnover prerequisites

## What it changes

When a translated shader reads an unmapped title address, its read yields zero and a store is dropped. Its feedback can make a later access succeed. At the configured fault-page limit, `Memory::take_faults` stops admitting new arena pages. The later retirement pass releases pages only when the population exceeds that same limit. The old warning claimed the title's pages were now mapped even if a valid page had been denied 1,000 consecutive times.

The sampled warning now includes the number of fault slots still unmapped after processing, the number of charged arena pages, and the admission limit. An unmapped slot may represent an invalid title address or a failed mapping. The diagnostic describes the observed directory state without attributing every miss to the cap. It runs inside the existing sampling gate and takes no additional mutex or GPU query. Counts describe CPU directory observations. The next GPU access can still see an older directory.

The experimental tests specify a single bounded handover at capacity. Additional requests cannot accumulate behind it. The old slot retains its contents while any recorded list can submit the old snapshot, any consumer queue has unfinished use, or any consumer has yet to acknowledge invalidation. Replacement requires a reconstructible read-only source and an unprotected owner. Ready data is published in a new epoch. A previous empty snapshot remains empty when resubmitted. The test covers three independent queue timelines, resubmission, failed fence observations and repeated reuse of one physical slot. New mapping publication and payload initialization use explicit simulated events.

## Integration blockers

| Required invariant | Current runtime evidence | Work needed to enable recycling |
| --- | --- | --- |
| The content is reconstructible | `memory.rs::bring` merges only changed CPU words. Builder results and scratch can exist solely in the arena. `Held::looked` records CPU maintenance. Zero packed owners gives no proof about arbitrary shader writes. | Track all writer aliases and an immutable or reconciled source for each candidate. Otherwise keep the page pinned. |
| Every recorded reader has a lifetime | `memory::ready → bring_up` records shared directory and arena refreshes. A list can be recorded, retained, resubmitted or reset without a corresponding in-flight fence at selection time. | Preserve directory and descriptor snapshots across each recording, its resets and all its flights. Cover late lists from the time they can first name the directory. |
| Every consumer has published the invalidation | The runtime has one mutable CPU directory with a GPU shadow. `fill` calls `watch::owner_wrote`; `gone` signals a cleared entry, while `release` alone does not. Neither action provides a GPU publication receipt. | Version the directory/descriptor mappings or implement an equivalent ordering protocol. Collect completion after the upload and an ordered wait on each distinct native consumer queue. |
| No old use can race reuse | `release` immediately returns the arena offset to `free`. `map` and `place` can take that offset under the mutex. CPU mutual exclusion does not wait for GPU access. `host::submissions` measures global submission progress and cannot describe a future resubmission of an old recording. | Maintain queue- and device-specific last-use evidence. Quarantine must consume the same cap as live pages. With missing proof, keep the old bytes and defer admission. |

The executable model assumes immutable, pinned snapshots and one publication fence per consumer. It does not allocate D3D resources or exercise an actual descriptor heap. A future integration needs an authored Windows D3D12 test using two distinct logical addresses with distinguishable data, late command-list resubmission, direct/compute/copy synchronization, old and new bindings, and a debug-layer check. Additional snapshots, their residency, fence waits and sustained fault churn need their own memory/frame-time measurement.

## How it was tested

Base revision `43eaf1418b271a7f21d649ecd478206f94fe8881`. All page IDs, contents and fault sequences are synthetic.

- The round-one capacity probe exercised the real bodies of `Memory::take_faults`, `retire_faults` and `look_again`. At 2 and 16 charged pages it reported zero new map attempts and zero retired pages over 1,000 denied frames on both base and candidate. The two runs observed age-eligible candidates in 951 and 996 frames respectively.
- The sampled-report check observed zero complete cap samples at both limits on the base. The candidate recorded 49 and 10 respectively, following the existing process-wide warning cadence. The candidate assertion failed on the unmodified base.
- The standalone Rust protocol suite passed all five tests, including 4,096 handovers and 32 rejected waiting requests per handover. Four negative controls were compiled in temporary copies. Independently omitting the recording pin, completed consumer fence, invalidation visibility, or recoverable-content condition failed its targeted assertion.
- Rust 1.98.1 cross-compiled the candidate for `x86_64-pc-windows-msvc`. Under Wine the linked `rt_fault_turnover` target passed all five tests and the existing GPU crate's `memory::tests::` group passed all seven tests.
- The hardware path, actual backing reuse, sustained title workload, rendered output and frame time are unverified. The live runtime remains capped and saturation may persist.

From this experiment checkout, make the first-round evidence available via `git worktree add --detach ../darner-round1-evidence origin/review/round1`. Supply an independent base checkout at `../darner-rt-base`.

```sh
python3 ../darner-round1-evidence/rt-fault-probe.py ../darner-rt-base .
python3 tools/check_rt_fault_report.py ../darner-round1-evidence/rt-fault-probe.py ../darner-rt-base --baseline
python3 tools/check_rt_fault_report.py ../darner-round1-evidence/rt-fault-probe.py .
rustc --edition=2024 --test -O crates/darner-gpu/tests/rt_fault_turnover.rs -o rt-fault-protocol
./rt-fault-protocol
```

On Windows from the experiment checkout run the linked test targets.

```powershell
cargo test -p darner-gpu --locked --test rt_fault_turnover
cargo test -p darner-gpu --locked --lib memory::tests::
```

## Checklist

- [x] Based on the fork revision above, on a separate experimental branch.
- [x] Synthetic fixtures only. No external game data is required.
- [x] Runtime page ownership and reuse remain as on the base revision.
- Depends on the fork's round-one packed RT sweep fix already included in the base.

## Checked for overlap

This follows the first-round capacity finding on the fork's `review/round1` evidence branch. Before an upstream submission, refresh the open-issue and PR search at the intended upstream revision.
