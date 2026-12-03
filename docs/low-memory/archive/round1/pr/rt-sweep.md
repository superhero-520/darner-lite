# [pr-fix][memory][RAYTRACING] Keep one packed-structure sweep slot per address

## Contributor role (optional)

—

## What it changes

Streaming can replace a packed ray-tracing structure at a title address before the next validation sweep reaches it. The map had one current owner per address, but each replacement appended another entry to the sweep vector. Looking up each duplicate found the current live structure, so steady address reuse increased both the vector and the number of header reads per sweep.

Reuse the slot when replacing the map entry. The previous record supplies the length needed to release its former page owners. A failed validation removes the sweep slot on the same visit. The next structure at a fully retired address enters the sweep normally.

## How it was tested

- The comparison uses upstream `68cb7c85677733919455b75e8c8ea06821ea3177` (BASE) and standalone commit `8a4a6d3f11ce92276e7c39edc7601ed064a1d837` (PR). The same probe ran on the combined tree at `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` and reproduced the PR result. Commands below use the checkouts for BASE and PR. The probe and its captured output are in the review kit (`checks/rt-sweep-isolated.log`).
- `python3 packed-sweep-probe.py BASE` and `python3 packed-sweep-probe.py PR --fixed` exercised the source implementations of `Memory::land` and `Memory::look_again` on Debian x86-64 with Rust 1.98.1. Two synthetic addresses remained live over 65,536 frames, with one header alternating. The baseline accumulated 65,537 sweep entries and issued 513 header reads in the sampled pass. The PR retained two entries and issued one read.
- Occupied address entries accounted for 524,296 and 16 bytes respectively. This counts eight-byte entries, excluding capacity slack and allocator overhead. The probe also checked page-owner counts, disappearance and reuse. The in-tree test checks slot uniqueness after repeated replacements and verifies the previous frame and length returned to the page-ownership code.
- GPU page placement, rendering, WDDM paging and gameplay frame time remain hardware checks. This path concerns the raw-address packed-structure directory.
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
- No open PR in the search changed this file or addressed duplicate packed-structure sweep slots.
