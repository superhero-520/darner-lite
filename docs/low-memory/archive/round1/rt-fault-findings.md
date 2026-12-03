# RT fault page turnover at capacity

**Status.** Source-confirmed and reproduced on baseline `68cb7c8` and integrated `48462ce`. No runtime change in this round. The finding applies when a translated shader uses the title-memory-by-address directory and its recycled fault-page budget fills. The affected scene, rate in gameplay, effect on rendered content and FPS on the R9000P remain unknown.

## Reproduction

Run `python3 rt-fault-probe.py BASE_CHECKOUT PATCHED_CHECKOUT` with the pinned rustc available. See `checks/rt-fault-capacity.log`. The probe compiles the checked-out bodies of `Memory::take_faults`, `Memory::retire_faults`, `Memory::look_again` and `Faults`. Synthetic valid page IDs and an in-memory fault array stand in for title mappings and the GPU. The mock mapper would accept every request. Its lone independent-release control confirms that the same denied page enters when a slot becomes available. Sixty-four additional mapped, non-fault pages allow the actual round-robin sweep to run while some fault pages age.

| Fault slots | New valid page | Frames requesting it | Frames with an eligible victim | Map attempts | Recycled pages |
|---|---:|---:|---:|---:|---:|
| 2 (synthetic) | 3rd | 1,000 | 951 | 0 | 0 |
| 16 (1 MiB of 64 KiB pages, minimum configurable) | 17th | 1,000 | 996 | 0 | 0 |

## Reachability

- `draw.rs` and `descriptor.rs` call `memory::ready`. The singleton `MEMORY` mutex serializes state. Each new frame observed on this path invokes `take_faults`, then `look_again`.
- Both `fault_recycle()` and `fault_limit()` are cached for the lifetime of the process. In recycle mode `take_faults` is the only production caller of `Faults::add`. It accepts a new page only below the static limit, after a successful map, and charges only arena pages tracked in `Memory::pages`. With recycling switched off, admission uses the existing `FAULTS_ALL` cap.
- `Memory::retire_faults` is called at the end of a nonempty fault batch in recycle mode. `Faults::retire` breaks when the live count is **at or below** the same limit. The population starts empty and the only addition cannot cross that limit. Thus this entry point cannot reclaim any fault-owned page. The upstream unit test directly adds four entries before asking `retire(2, …)` and exercises a different state.
- The other release path, `Memory::gone`, applies to packed structures and releases only pages whose owner count reaches zero and whose `theirs` bit is set. `release` calls `forgot` to remove an existing charge. Root/view-driven maps can resolve a missing address independently. The cap does not imply that every unmapped page stays unresolved for the entire run.

## Before enabling turnover

1. Preserve ownership across overlapping packed structures, builder-writable and `theirs` pages, protected birth/last-observed frames and repeated faults. Exercise a full budget containing only protected pages. Scan observations (`Held::looked`) include CPU maintenance and do not prove the last GPU reader has completed.
2. `Memory::release` clears the CPU directory entry and immediately returns the arena offset to the free list. `gone` also calls `watch::owner_wrote(entry, 8)`; the dormant retirement path lacks this step. Verify invalidation is published to the GPU directory, with ordering across recorded, deferred and in-flight lists, before any old physical slot can reappear under a different page identity. Establish a completion/submission boundary or equivalent safe ownership proof.
3. Test stale directory entries, queue/fence delay, two addresses acquiring the same arena offset, repeated ownership changes and re-addition of a previously forgotten logical page. Observe actual host-to-device directory updates and shader read/write results using authored synthetic D3D12 inputs. Validate at least one full queue pipeline and WARP or physical D3D12 debug-layer run.
4. Preserve the opt-out semantics, collection bound per pass, and frame budget. Measure cap occupancy, denied attempts, eligible/protected candidates, subsequent readback outcomes and churn. Compare identical title scenes separately on hardware before attributing stutters or image errors to this mechanism.
