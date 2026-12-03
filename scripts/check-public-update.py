"""Check a proposed Git update for the known common table before publication.

Give --published an exact commit already present on the destination (leave it
out for a new independent history). This is a read-only preflight for code
updates. Inspect new archives/bundles with the distribution audit separately.
"""
import argparse
import importlib.util
import re
from pathlib import Path
import subprocess

spec = importlib.util.spec_from_file_location("promotion", Path(__file__).with_name("verify-promotion.py"))
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


def check_update(repo, candidate, published=None, detect=promotion.contains_common_table):
    def git(*args, data=None):
        return subprocess.check_output(["git", "-C", repo, *args], input=data)

    def resolve(ref):
        return git("rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()

    tip = resolve(candidate)
    revisions = [tip]
    if published:
        old = resolve(published)
        subprocess.run(["git", "-C", repo, "merge-base", "--is-ancestor", old, tip], check=True)
        revisions.append("^" + old)

    # A new commit may reintroduce a blob already reachable from the published
    # history. Rev-list's object difference omits that blob. Inspect the actual
    # snapshots of all new commits, including commits merged on a side branch.
    trees = set(git("rev-list", "--format=%T", "--no-commit-header", *revisions).splitlines())
    trees.add(git("rev-parse", tip + "^{tree}").strip())
    blobs = set()
    for tree in trees:
        for entry in git("ls-tree", "-rz", tree).split(b"\0"):
            if entry:
                _, kind, oid = entry.split(b"\t", 1)[0].split()
                if kind == b"blob":
                    blobs.add(oid)
    if not blobs:
        return tip
    new_objects = set(git("rev-list", "--objects", "--no-object-names", *revisions).splitlines())
    result = git("cat-file", "--batch-check=%(objectname) %(objecttype) %(objectsize)",
                 data=b"\n".join(sorted(blobs)) + b"\n")
    for line in result.splitlines():
        oid, kind, size = line.split()
        if kind != b"blob":
            continue
        if oid == promotion.TABLE_BLOB:
            raise ValueError("Restricted common table at object " + oid.decode())
        data = git("cat-file", "blob", oid)
        if oid in new_objects and data.startswith((b"PK\x03\x04", b"# v2 git bundle", b"# v3 git bundle", b"\x1f\x8b", b"7z\xbc\xaf\x27\x1c")):
            raise ValueError("New archive requires separate content review: " + oid.decode())
        # Format-patch can carry deleted file contents in its compressed reverse
        # hunk even when the canonical bytes never appear literally in the mail.
        if re.search(rb"(?m)^GIT binary patch\r?$", data):
            raise ValueError("Git binary patch requires separate content review: " + oid.decode())
        if (oid in new_objects or int(size) >= promotion.TABLE_SIZE) and detect(data):
            raise ValueError("Embedded common table at object " + oid.decode())
    return tip


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate")
    parser.add_argument("--published")
    parser.add_argument("--repo", default=".")
    args = parser.parse_args()
    print("Source-update preflight passed for", check_update(args.repo, args.candidate, args.published))


if __name__ == "__main__":
    main()
