# Use one DXGI reading for texture parking

## Root cause and scope

At the fork baseline `43eaf14`, the texture pass in `draw.rs` calls `pool::park_card_room`, which writes its effective local budget to a process-global `CARD_BUDGET`. The periodic empty-block sweep in `pool::room` and the mode-2 migration worker in `resource/park.rs::tick` each receive a new DXGI sample. They compare its current local use with a target derived from the older draw-thread budget. When Windows changes the local budget between the reads, they can choose the wrong trim or migration direction. The parked-texture report could show a budget and target from different observations.

The fix passes the already available budget to `park_card_target` at each decision. The draw, sweep, worker and report use their own sample. The global cached budget and its per-pass store disappear. No extra DXGI calls, timer or locks are needed. The fallback target shown before the first query is now labelled as such.

## Measured policy decisions

Run `python3 docs/low-memory/phase2/test_park_sample.py 43eaf14` from the checkout with Python 3.9+, Git and rustc 1.98.1. The harness compiles the actual per-revision park target, worker decision and sweep predicate. An injected previous draw and later worker read reproduce the ordering without a GPU. The local inputs below are effective budgets supplied by the host, in MiB. At every point non-local usage is 2 GiB of 7 GiB, the configured park share is 90%, the promotion band is 384 MiB and no movement is already pending.

| Previous draw local budget | Current local budget | Current local use | Baseline sweep / planned move | Candidate sweep / planned move |
|---:|---:|---:|---|---|
| 8192 | 4096 | 4000 | Keep / promote up to 256 MiB | Trim / park up to 256 MiB |
| 8192 | 6144 | 5900 | Keep / promote up to 256 MiB | Trim / park up to 256 MiB |
| 4096 | 8192 | 5900 | Trim / park up to 256 MiB | Keep / promote up to 256 MiB |
| 16384 | 16384 | 14000 | Keep / promote up to 256 MiB | Keep / promote up to 256 MiB |

“Trim” is the park's contribution to the empty local-block limit. Other pressure rules may trim independently. A planned move is an upper bound before shared-room, victim eligibility, cooldown, pending-byte accounting and GPU lifetime checks. The harness counts no transferred bytes, measures no WDDM paging, and makes no frame-time claim. The regression also runs against the candidate with default settings, a fixed park target and a user VRAM cap.

## Risks and validation

The sweep can now release already-empty local blocks sooner when a budget contracts. Mode 2 can move cold textures sooner in the same condition. Local/non-local pressure, per-pass byte limits and victim/reference rules still govern whether any move proceeds. The sample can age after it is taken. These consumers now use a consistent pair; they do not reserve memory globally. Future Windows runs should compare the park ledger target, local and non-local usage, actual park/promotion counts, visual correctness and raw frame P99 around a reproducible change in memory pressure. The ordinary launcher uses park mode 1, where the sweep correction applies. Mode 2 is needed to exercise the transfer direction. This contribution can be reverted independently.

## English PR draft

**[pr-fix][memory] Use the current DXGI budget when sweeping and moving parked textures**

### What it changes

Compare current local usage with the local budget from the same DXGI observation in the pool sweep and texture migration worker. Previously a new worker observation could be paired with an older budget stored by the draw thread. A budget cut could then select a promotion while the current target calls for parking. The same correction applies to recovering budgets and to the diagnostic target.

### How it was tested

- Reproduced on fork base `43eaf14` with `python3 docs/low-memory/phase2/test_park_sample.py 43eaf14`. The candidate reverses the incorrect decisions on falling and recovering budgets and matches the 16 GiB steady-state control.
- Ran the candidate's new Rust test extracted from the production crate under three configurations. On Windows run `cargo test --locked -p darner-gpu each_move_uses_the_budget_from_its_own_sample`.
- Gameplay, actual resource moves and WDDM paging remain to be measured. No shader or title assets were used.

### Checklist

- One independent fix against the requested fork base. No dependency on the small-card threshold change.
- Source, regression and synthetic reproduction included.

### Checked for overlap

The central-manager plan in [CodeFloe #215](https://codefloe.com/TrustNo1/Darner/issues/215) is related. This change does not implement that proposal. [CodeFloe #197](https://codefloe.com/TrustNo1/Darner/pulls/197) touches the park worker; recheck overlap on the current upstream before submitting.
