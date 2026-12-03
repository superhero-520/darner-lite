#!/usr/bin/env python3
"""Replay the five independently reviewable GPU fixes in a new local worktree."""
import argparse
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


def git(*args, cwd=None):
    return subprocess.check_output(["git", *args], cwd=cwd, text=True).strip()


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
    pending = []
    for patch in PATCHES:
        status = git("cherry", base, patch, patch + "^")
        if status.startswith("+"):
            pending.append(patch)
        else:
            print("Already present:", patch)
    branch = "sync/low-memory-" + base[:12]
    subprocess.run(["git", "worktree", "add", "-b", branch, str(dest), base], check=True)
    if pending:
        result = subprocess.run(["git", "cherry-pick", "-x", *pending], cwd=dest)
        if result.returncode:
            raise SystemExit(f"Replay stopped in {dest}. Inspect git status there, then use "
                             "git cherry-pick --continue or --abort.")
    print(f"{branch} {git('rev-parse', 'HEAD', cwd=dest)}\nWorktree: {dest}")


if __name__ == "__main__":
    main()
