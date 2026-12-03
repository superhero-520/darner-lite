# Replaying Darner changes

The GitHub repository is the downstream. CodeFloe maintains the upstream. Use main and its archived, digest-checked text patches. Fetch new upstream commits before deciding which ones to adopt.

```sh
git clone https://github.com/superhero-520/darner-lite.git
cd darner-lite
git remote add upstream https://codefloe.com/TrustNo1/Darner.git
git fetch --no-tags upstream main
git rev-parse upstream/main
python scripts/replay-low-memory.py ../darner-replay --onto upstream/main
```

The script uses the original local commits when available and otherwise reads the five reviewed mail patches archived on main. It creates a new local branch and worktree, and skips changes that already have a matching upstream patch. It refuses to reuse an existing destination or branch. Run `git status` in the new worktree if a conflict stops a replay. Inspect the upstream implementation before deciding whether to continue or skip the commit. Use `git cherry-pick --abort` there to cancel.

Review the resulting `git range-diff`, build the Windows target, and run each core regression. Record the upstream SHA, the patches and the results before proposing a fast-forward or reviewed merge to the downstream. Keep experimental RT changes and upstream submissions separate. The script does not push or change the checked-out downstream branch.

On 2026-12-03 the five patches applied to upstream `de8d4200653806ef26af3999f703efc05b0d5b6e`. All five stable patch IDs matched `962e4b2..73c2124`. Replaying onto `73c2124` skipped all five. This tests replay mechanics. The frozen native A/B still uses `68cb7c8` and `48462ce`.

## Public update preflight

The historical five-patch replay creates a **local** worktree with its upstream
ancestry. As of upstream `8a7ff4c02b9616a2a772b2a1389b94cb1d361390`, that
ancestry still carries the common BCPack table. Keep such worktrees offline.
For a public update, start from the downstream's clean **tip**, compare
upstream changes, and transfer reviewed source changes as individual commits.
Keep the original upstream decoder and validate the authorized compile-time table. Carry the tracked-asset checks and binary publication gates forward.
A merge of an unreviewed upstream history can publish new object IDs even when
the merge's final tree looks clean. Recheck the upstream policy when updating.

Use an exact published ref from the intended destination. Run from the current
downstream tooling checkout. For a new parentless branch omit `--published`.

```sh
git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
python3 -B scripts/check-public-update.py --repo ../candidate --published origin/main HEAD
python3 -B scripts/tests/test_public_update.py
```

The check inspects the candidate tree and all newly reachable Git blobs, rejects
the known full table including embedded copies, requires a fast-forward when a
base is supplied, and flags recognized new archives for separate inspection.
It does not grant a license or replace asset/provenance review and the stricter
binary promotion workflow. A clean tip does not remove the old published history.

The single-main migration verified all five patches again on
`8a7ff4c02b9616a2a772b2a1389b94cb1d361390`. They applied in order without
a conflict. The local replay ended at `79661114588bb5f26e3618fd8b49e749f47c76be`;
all five stable patch IDs matched the frozen series. This is a patch-equivalence
check, with separate Windows and hardware validation needed for that newer
upstream build.


On 2026-12-03 CodeFloe advanced to `6ff7e83a4728ff4fa2ab3904a296de116fa21da6`.
The common table, complete darner-formats tree and DirectStorage implementation
remained identical to the frozen decoder. The five memory patches applied in
order in an isolated local worktree. Local result `cce0850133d6a43a83379f89c78c7dcd94a4bcb9`.
Review later upstream changes separately before selecting them for stable main.
