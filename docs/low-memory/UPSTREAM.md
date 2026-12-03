# Replaying Darner changes

The GitHub repository is the downstream. CodeFloe maintains the upstream. Use a full clone with the five independent review branches. Fetch new upstream commits before deciding which ones to adopt.

```sh
git clone https://github.com/superhero-520/darner-lite.git
cd darner-lite
git remote add upstream https://codefloe.com/TrustNo1/Darner.git
git fetch --no-tags upstream main
git rev-parse upstream/main
python scripts/replay-low-memory.py ../darner-replay --onto upstream/main
```

The script uses five immutable patch commits from the first round. It creates a new local branch and worktree, and skips changes that already have a matching upstream patch. It refuses to reuse an existing destination or branch. Run `git status` in the new worktree if a conflict stops a replay. Inspect the upstream implementation before deciding whether to continue or skip the commit. Use `git cherry-pick --abort` there to cancel.

Review the resulting `git range-diff`, build the Windows target, and run each core regression. Record the upstream SHA, the patches and the results before proposing a fast-forward or reviewed merge to the downstream. Keep experimental RT changes and upstream submissions separate. The script does not push or change the checked-out downstream branch.

On 2026-12-03 the five patches applied to upstream `de8d4200653806ef26af3999f703efc05b0d5b6e`. All five stable patch IDs matched `962e4b2..73c2124`. Replaying onto `73c2124` skipped all five. This tests replay mechanics. The frozen native A/B still uses `68cb7c8` and `48462ce`.
