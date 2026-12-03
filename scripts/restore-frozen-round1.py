"""Recreate the original frozen integration in a clean detached baseline worktree."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

BASE = "68cb7c85677733919455b75e8c8ea06821ea3177"
FINAL = "48462cedd2d9c1f7d26aa758cebb784ab62d2efe"
ARCHIVE = Path(__file__).resolve().parents[1] / "docs/low-memory/archive/round1"


def restore(repo):
    def git(*args, data=None):
        return subprocess.check_output(["git", "-C", repo, *args], input=data).decode().strip()
    if git("rev-parse", "HEAD") != BASE or git("branch", "--show-current") or git("status", "--porcelain"):
        raise ValueError("A clean, detached worktree of the frozen baseline is required")
    commits = json.loads((ARCHIVE / "commit-records.json").read_text(encoding="utf-8"))
    if len(commits) != 5 or commits[-1]["sha"] != FINAL:
        raise ValueError("Unexpected frozen integration manifest")
    parent = BASE
    for entry in commits:
        data = entry["record"].encode()
        ident = hashlib.sha1(b"commit " + str(len(data)).encode() + b"\0" + data).hexdigest()
        header = data.decode().split("\n\n", 1)[0].splitlines()
        if ident != entry["sha"] or header[1] != "parent " + parent:
            raise ValueError("Unexpected original commit or parent")
        git("apply", "--index", "--whitespace=nowarn", str(ARCHIVE / "patches" / entry["patch"]))
        if header[0] != "tree " + git("write-tree"):
            raise ValueError("The replayed source differs from the recorded tree")
        if git("hash-object", "-t", "commit", "-w", "--stdin", data=data) != ident:
            raise ValueError("Commit ID mismatch")
        git("checkout", "--detach", "--quiet", ident)
        parent = ident
    print("Recovered exact frozen integration", parent)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worktree", type=Path)
    restore(parser.parse_args().worktree.resolve())
