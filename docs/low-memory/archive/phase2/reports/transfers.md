# Host copy, command recording and recovery

The code was audited on fork base `43eaf1418b271a7f21d649ecd478206f94fe8881`. A title’s console address can need a host mirror plus a local side. Recording a state prelude orders buffered transfers and texture work ahead of a draw. Failure to allocate a resource, failure to record work into those resources and the removal reason obtained from a device are separate observations.

| Source operation | Available observation | Consequence |
|---|---|---|
| `shadow::buffer_sides`, `Host::shared_buffer_now` and `Host::shared_buffer_own` | The requested size, underlying HRESULT and the shared-buffer refusal message identify the allocation path. A staged upload or parked texture can use a different heap class. | Correlate the actual failure with host commit and both DXGI segment budgets. A “host copy” label on its own gives neither a failing heap class nor the size of a transfer. |
| `late_blocked`, `host::blamed` and `WHY_READ` | A diagnostics line saying “waited for flights” and naming “a host copy of what a copy done on the card wrote” records a GPU dependency wait. | Its units are time and waits per frame. Consult the allocation and copy counters separately for bytes. |
| `HostList::prepare_prelude` → `HostList::record_prelude` | A state prelude records barriers, card copies, depth-twin copies, uploads and detiles. D3D12 may surface a recording error at Close. | On E_OUTOFMEMORY, the new path releases existing spare storage, clears the same submission-local detile markers as before and records the plan once on a fresh allocator **and** command list. The old pair goes through `host::retire`. |
| Ordinary `HostList::close` | The failing operation’s HRESULT is available immediately. Resetting the list for an empty recovery can return a secondary error. | The fatal report preserves the original HRESULT. OOM adds memory readings where available. Device removal and hang are reported as returned, and `host::fail` queries the driver’s removal reason separately. |
| `host::upq::send` / `give_back` | The optional COPY queue hands work to DIRECT with a queue fence, and the bounce slot returns after DIRECT completes. | No queue order, fence threshold, dirty-range detection or copy-elision rule was changed in this round. |

## Deterministic comparison

The prelude regression models the documented D3D12 rule that a failed Close permanently poisons Reset on that list. In a Linux Rust probe, the base's actual allocator-swap and second-record statements selected allocator/list IDs `(1,7) → (2,7)`. Both attempts returned `0x8007000E`. In the production retry function after the fix, the selected pairs were `(1,7) → (2,8)`. The second recording succeeded and the old pair was retired once. Persistent OOM remained bounded at two attempts. Device removal, hang and invalid arguments each returned immediately, and a failed replacement creation preserved its own HRESULT. This measures recovery decisions using synthetic resources. [D3D12 Reset contract](https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12graphicscommandlist-reset#remarks)

| Close result | Previous fatal diagnosis | New fatal diagnosis |
|---|---|---|
| `0x8007000E` | The PC ran out of memory | E_OUTOFMEMORY and the available OS/DXGI readings. |
| `0x887A0005` | Invalid recorded command | DXGI_ERROR_DEVICE_REMOVED. The driver’s removal reason is queried separately. |
| `0x887A0006` | Invalid recorded command | DXGI_ERROR_DEVICE_HUNG. |
| `0x80070057` | Invalid recorded command | E_INVALIDARG. The D3D12 debug layer may identify the call. |
| Other HRESULT | Invalid recorded command | Original operation and Windows error. |

Source commits `7e58ddf` (prelude recovery) and `33509af` (Close diagnosis) each include a regression and an English PR draft. The Windows-target `darner-gpu` Clippy check passed with all targets, all features and warnings denied. The repository asset check passed for all 553 files in this worktree. The failure tests run without a game or an adapter. Both use executable code compiled for `x86_64-pc-windows-msvc` with Rust 1.98.1; the cloud runner is Wine. The in-tree regressions can also be run on Windows from the checkout.

```powershell
cargo test --locked -p darner-gpu --lib prelude_close_oom_replays_once_on_a_fresh_pair
cargo test --locked -p darner-gpu --lib list_close_reports_the_returned_hresult_without_guessing_the_cause
cargo test --locked -p darner-gpu --lib reset_error_preserves_the_operation_and_hresult
```

## Scope for hardware tests

Record the first failure, attempted recovery, any secondary HRESULT, DXGI usage and budget in both segments, available physical RAM and available commit at the same timestamp. Compare the same driver, scene and 1080p settings with frame generation off. The cloud tests do not exercise a real driver OOM, shader output or gameplay. A successful model retry cannot show how often a physical device will have room to allocate the new list. Walking a removed D3D12 device forward or dropping a state prelude would require different recovery semantics.

Ordinary list recovery currently tries to reset the existing command list and submit it empty. `DARNER_TEST_CLOSE_FAIL` can exercise that policy after an actual *successful* Close. A genuine failed Close has the persistent D3D12 error described above. Replacing an ordinary title list or re-recording its draw work would require preserving every recorded command and its dependencies. This change is confined to the prelude for which the engine already owns a replayable plan, and to reporting ordinary list failures accurately.

[Prelude PR draft](https://github.com/superhero-520/darner-lite/blob/522910165080e2457e2cc7ac0bda90bb7effe056/docs/low-memory/archive/phase2/reports/pr/prelude-retry.md) · [Close diagnostic PR draft](https://github.com/superhero-520/darner-lite/blob/522910165080e2457e2cc7ac0bda90bb7effe056/docs/low-memory/archive/phase2/reports/pr/command-close.md)
