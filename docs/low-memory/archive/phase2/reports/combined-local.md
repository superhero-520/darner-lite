# Combined phase-two candidate

The four production patches were applied together to `43eaf1418b271a7f21d649ecd478206f94fe8881`. The tested `crates/darner-gpu/src` Git tree was `73d4da178b063a633f847a661a9a82951bfc36ff`. This tree identifies the actual engine files independently of any accompanying documentation. The RT experiment has its own [branch and test instructions](https://github.com/superhero-520/darner-lite/tree/experiment/rt-fault-protocol).

| Local gate | Result |
| --- | --- |
| Rust 1.98.1, Windows x64 MSVC target, one PE test process under Wine | All four exact regressions below passed. |
| Expanded budget, park, spare and Close tests on the same build | 15 passed, 1 existing timing test ignored, 1,738 filtered. The 15 include the four exact regressions. |
| Cross-target workspace Clippy, all targets and features | Passed with warnings treated as errors. |
| Compiled budget/park policy replay | At the 7,679/7,680 MiB boundary admission flips fell from 119 to 0 in 120 samples. Under an 8→4 or 6 GiB budget drop the park worker reversed its previous promote decision in both cases. |

From a Windows developer PowerShell in the prepared source worktree, verify the staged engine tree and run the same four tests and Clippy configuration.

```powershell
$tree = git write-tree
if ((git rev-parse "$($tree):crates/darner-gpu/src") -cne '73d4da178b063a633f847a661a9a82951bfc36ff') { throw 'Wrong engine source' }
$exact = @(
    'host::planned_budget_tests::a_small_budget_change_cannot_release_the_whole_reserve',
    'host::spare::prelude_close_oom_replays_once_on_a_fresh_pair',
    'host::tests::list_close_reports_the_returned_hresult_without_guessing_the_cause',
    'resource::park::tests::each_move_uses_the_budget_from_its_own_sample'
)
cargo test --locked --target x86_64-pc-windows-msvc -p darner-gpu --lib -- --exact @exact
if ($LASTEXITCODE) { throw 'Core regressions failed' }
cargo clippy --locked --target x86_64-pc-windows-msvc --workspace --all-targets --all-features -- -D warnings
```

These checks exercise allocation policy and the retry contract. Real driver OOM recovery, texture upload volume, WDDM paging, visible frames and R9000P frame-time distributions still require native hardware. [Hosted native phase-two job](https://github.com/superhero-520/darner-lite/actions/runs/47032323148)
