#!/usr/bin/env python3
"""Replay the five independently reviewable GPU fixes in a new local worktree."""
import argparse
import hashlib
from pathlib import Path
import subprocess

# Each independent commit is a child of the frozen upstream baseline.
PATCHES = [
    "5c83cedcd32362e0cf35e6eefca6e633f23494f8",
    "53a45022992ceb30bedaf8b61675878017916ebb",
    "8a4a6d3f11ce92276e7c39edc7601ed064a1d837",
    "ded69e94d00ab3a501ac640243235b4a4dd42867",
    "01b1e32a6aaf0dcfcd5eab6c0324261a3ef54760",
]

# The reviewed mboxes are the offline fallback when the five topic refs
# have never been fetched. Pin the complete original mail and diff.
ARCHIVE = {
    "ahead": "845be8f2b00a54377abaa7676ac07e7cf948ad64b6dd325fff1c6b5d98b23fcd",
    "parked": "e3ddc14d398e109d270b2ad17edb8d78ce819f0cb438fb390d25ebdbd0c0c37c",
    "rt-sweep": "2fe32260eb451471198464b06f3fdcacd1057c9e52def0762a5e3e47291e7692",
    "shader-key": "a0ca5c339c36f867cec95f34a2303f1ee678221839a94ccf6b6f61c8c00b5677",
    "placement": "e1c9d1ff6808fbf04f47dbbd4c2659ef61c4711a2a27c4454fed942a76b46ce8",
}


def git(*args, cwd=None):
    return subprocess.check_output(["git", *args], cwd=cwd, text=True).strip()


def archived_replay(root, base):
    archive = root / "docs/low-memory/archive/round1/patches"
    pending = []
    # Match the same stable patch IDs even when upstream cherry-picked the
    # work under different commit IDs. Stream diffs instead of buffering history.
    with subprocess.Popen(["git", "log", "--no-merges", "--no-ext-diff", "--no-textconv",
                           "-p", "--format=commit %H", base], stdout=subprocess.PIPE) as history:
        ids = subprocess.check_output(["git", "patch-id", "--stable"], stdin=history.stdout)
        if history.wait():
            raise SystemExit("Could not read patch history for " + base)
    applied = {line.split()[0] for line in ids.splitlines()}
    for name, digest in ARCHIVE.items():
        path = archive / (name + ".patch.txt")
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            raise SystemExit("Unexpected archived patch bytes: " + str(path))
        patch_id = subprocess.check_output(["git", "patch-id", "--stable"], input=data).split()[0]
        if patch_id not in applied:
            pending.append(str(path))
        else:
            print("Already present:", name)
    return ["am", "--3way"], pending


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="new directory outside the checkout")
    parser.add_argument("--onto", default="upstream/main", help="upstream commit or ref")
    args = parser.parse_args()
    root = Path(git("rev-parse", "--show-toplevel")).resolve()
    dest = args.destination.resolve()
    if dest.exists() or root in dest.parents:
        parser.error("choose a new directory outside the current checkout")
    base = git("rev-parse", "--verify", "--end-of-options", args.onto + "^{commit}")
    # Check object availability before creating the worktree. git cherry also
    # detects patches that upstream accepted under another commit ID.
    if all(subprocess.run(["git", "cat-file", "-e", patch + "^{commit}"],
                          stderr=subprocess.DEVNULL).returncode == 0 for patch in PATCHES):
        command = ["cherry-pick", "-x"]
        pending = []
        for patch in PATCHES:
            status = git("cherry", base, patch, patch + "^")
            if status.startswith("+"):
                pending.append(patch)
            else:
                print("Already present:", patch)
    else:
        command, pending = archived_replay(root, base)
    branch = "sync/low-memory-" + base[:12]
    subprocess.run(["git", "worktree", "add", "-b", branch, str(dest), base], check=True)
    if pending:
        result = subprocess.run(["git", *command, *pending], cwd=dest)
        if result.returncode:
            raise SystemExit(f"Replay stopped in {dest}. Inspect git status there, then use "
                             f"git {command[0]} --continue or --abort.")
    print(f"{branch} {git('rev-parse', 'HEAD', cwd=dest)}\nWorktree: {dest}")


if __name__ == "__main__":
    main()
