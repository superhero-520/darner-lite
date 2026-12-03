# Native Windows verification

`Windows native verification` builds the pushed `main` commit on `windows-2022` x64. To compare the first round, open **Actions → Windows native verification → Run workflow** on `main` with **Build and compare the pinned first-round revisions** selected. The corresponding CLI invocation is `gh workflow run windows.yml --ref main -f frozen_ab=true`.

When a newer push arrives, it replaces the previous push check. A manually dispatched frozen comparison runs its two pinned roles to completion. The push already covers the current revision. To run only the selected workflow revision manually, clear the frozen comparison checkbox.

The matrix checks out each tested commit by its full hash, installs the repository-pinned Rust toolchain through rustup, enters the Visual Studio x64 developer environment, and uses a separate Cargo target directory on each runner. The driver comes from the workflow revision. The artifact names distinguish the `current` job from the two fixed revisions.

| Role | Tested source |
| --- | --- |
| `current` | Workflow commit, including subsequent changes on `main` |
| `baseline` | `68cb7c85677733919455b75e8c8ea06821ea3177` |
| `candidate` | `48462cedd2d9c1f7d26aa758cebb784ab62d2efe` |

The fixed pair uses the same locked Release profile, x64 target and checks. Four exact baseline unit tests exercise pressure, idle pool trimming, texture prefetch and cache invalidation. The candidate and current jobs also require five exact regression tests introduced by that round. A missing exact match fails the gate. Both Clippy configurations use `--workspace --all-targets --locked -- -D warnings`, with `--all-features` on the second pass. Full workspace tests use `--no-fail-fast` and a Cargo target runner. Each test process gets ten minutes, except for Cargo’s hashed `darner_shader` library test executable, which gets 45 minutes. Its binary name, exit code and duration are recorded. On timeout the runner terminates its process tree and returns 124 to Cargo so later test targets can still run. A separate 90-minute limit covers the entire Cargo invocation, including compilation. A failed full suite still yields a failed job after its evidence is collected. The separate Core stage identifies the memory regressions independently of adapter-dependent tests.

In [the first native run](https://github.com/superhero-520/darner-lite/actions/runs/47031053537), the frozen candidate finished its entire workspace in 1,458.51 seconds, with a shader test group summary and 66 observed failure names. In [the ten-minute-per-process run](https://github.com/superhero-520/darner-lite/actions/runs/47031785024), the current shader process was terminated at 600 seconds and returned 124. The extended shader limit preserves more of the oracle’s results while still bounding the process.

Rustfmt runs as a separate gate and formatting differences fail the job. On Rust 1.98.1 `cargo fmt --all -- --check` returned 1 on the frozen baseline, with 11,138 `Diff in` sections. The job records the nonzero exit code and the difference count, then continues the remaining stages. A formatter execution error fails the step.

`build-manifest-ROLE-SHA` makes the source and Release reports downloadable as soon as the build step finishes. The other gates continue independently.

`verification-ROLE-SHA` contains UTF-8 JSON summaries recording the checked-out SHA, runner and tool versions, dependency lock hash, per-step exit codes, durations and the SHA-256/size of the locally built executable. GPU-dependent tests can skip, fail or time out on hosted runners. The A/B summary compares reported environments, statuses and observed failure names. Use the [hardware capture workflow](hardware-comparison.md) for FPS, WDDM pressure and image validation.

Executables built from those existing revisions contain the BCPack tables described in the [asset policy](../asset-policy.md). The CI artifact paths are an explicit allowlist of summary files. Release outputs, raw test logs, caches and object files stay in the job's temporary directories. Build from the selected source revision on an authorized machine to run gameplay captures.

### Second-round review

Use `gh workflow run phase2.yml --ref main -f evidence_commit=<full-review-commit>` to test a commit on this repository's `review/phase2` branch. The runner verifies its ancestry, then applies the engine files from the four numbered patches, in order, to `43eaf1418b271a7f21d649ecd478206f94fe8881`. The reviewed paths are `host.rs`, `pool.rs` and `resource/park.rs` in `darner-gpu`. The experimental RT patch is outside this suite.

The run requires four exact Rust tests, checks the locked Release and both Clippy configurations, and runs the comparison and paired-capture fixture scripts from the workflow revision under PowerShell 7 and Windows PowerShell 5.1. The `phase2-<commit>` JSON summaries identify the base, review and workflow revisions, ordered patch SHA-256 values, resulting Git tree, versions, tests and build hash.
