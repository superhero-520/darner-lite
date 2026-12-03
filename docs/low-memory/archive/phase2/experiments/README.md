# Experimental RT fault reporting and page ownership tests

Apply these two patches to their **own clean worktree** at `43eaf1418b271a7f21d649ecd478206f94fe8881`. The main four-patch candidate is defined separately in the [root instructions](../README.md).

1. [Experiment 01](01-rt-fault-report.patch) corrects sampled diagnostics for unresolved arena faults. Its observations concern the CPU directory.
2. [Experiment 02](02-rt-ownership-model.patch) adds a standalone synthetic test model and its integration prerequisites. The engine continues to retain pages when the arena is saturated. Enabling runtime reuse requires ownership, directory-publication and queue-lifetime evidence for every affected consumer.

From this directory in PowerShell, supply your existing source checkout and a fresh experimental worktree path.

```powershell
$experiment = (Get-Location).Path
$source = 'D:\source\Darner'
$rt = 'D:\work\darner-phase2-rt'
git -C $source worktree add --detach $rt 43eaf1418b271a7f21d649ecd478206f94fe8881
if ($LASTEXITCODE) { throw 'Could not prepare the source revision.' }
foreach ($name in @('01-rt-fault-report.patch', '02-rt-ownership-model.patch')) {
    $patch = Join-Path $experiment $name
    git -C $rt apply --index --check $patch
    if ($LASTEXITCODE) { throw "Patch check failed for $name." }
    git -C $rt apply --index $patch
    if ($LASTEXITCODE) { throw "Could not apply $name." }
}
git -C $rt write-tree
```

Expected staged tree is `f249fbf736a3ddc503d32fc4490e2aed1d2cd4e4`. From the prepared worktree on Windows, run `cargo test -p darner-gpu --locked --test rt_fault_turnover`. The applied file `docs/low-memory/pr/rt-fault-recovery.md` explains the five protocol tests, how to exercise the real diagnostic path using the round-one probe, and which hardware checks remain open. [Full experimental report and PR draft](rt-fault-recovery.md) · [Measured cloud results](../PROVENANCE.md)
