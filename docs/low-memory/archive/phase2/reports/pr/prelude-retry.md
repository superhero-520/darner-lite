# [pr-fix][memory][rendering] Replay a state prelude on a fresh command list after E_OUTOFMEMORY

## What it changes

A state prelude can accumulate a recording error that D3D12 reports at Close. The existing recovery freed spare resources and replaced the allocator, then reset the same failed list. D3D12 specifies that every reset of a list whose close failed returns the original error. [ID3D12GraphicsCommandList::Reset](https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12graphicscommandlist-reset#remarks)

Replace the allocator and list together for the existing single OOM retry. Keep the old pair on the submission retirement queue and replay the original prelude plan. Failure to create the replacement or record the retry reports the failing recovery operation and its HRESULT. Device loss and other errors go straight to the existing failure path.

## How it was tested

- Base `43eaf14`. In a deterministic model of the documented Close/Reset contract, the base selected allocator/list IDs `(1,7) → (2,7)` and returned `0x8007000E` again. The fixed recorder selected `(1,7) → (2,8)`, retired the original pair and completed the replay.
- `cargo test --target x86_64-pc-windows-msvc --locked -p darner-gpu --lib prelude_close_oom_replays_once_on_a_fresh_pair` passed under Wine with Rust 1.98.1. The test injects the first close failure, repeated OOM, failure to create a replacement, invalid arguments, device removal and device hang.
- The test uses synthetic handles and HRESULTs. Native D3D12 recovery latency, submission correctness on the target driver and gameplay frame times still require a Windows run.

## Checklist

- [x] One recovery change and its regression.
- [x] Source and synthetic tests follow the asset policy.
- Depends on: none.

## Checked for overlap

The CodeFloe search for state preludes and OOM found crash reports including #53, #170 and #249. Their hardware causes remain unconfirmed. No matching prelude pair replacement was found.
