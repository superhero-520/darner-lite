"""Dry-run promotion with synthetic assets, native CI metadata and a temporary Git repo."""
import hashlib
import io
import json
import os
import sys
import runpy
import subprocess
import tarfile
import tempfile
import unittest
import zipfile
import zlib
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "verify-promotion.py"
V = runpy.run_path(str(SCRIPT))
REPO = "example/darner"
TAG = "v1.0.0"


class Promotion(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.git = lambda *args: subprocess.check_output(["git", "-C", self.root, *args]).strip()
        self.git("init", "-q")
        for name in ("LICENSE", "CREDITS.md", "Cargo.lock"):
            (self.root / name).write_text("Synthetic fixture.\n")
        self.git("add", ".")
        self.git("-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "fixture")
        sha = self.git("rev-parse", "HEAD").decode()
        data = {V["EXE"]: b"Synthetic executable token", V["NOTICES"]: b"Synthetic notices."}
        with io.BytesIO() as buffer:
            with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
                file = tarfile.TarInfo("crate/src/lib.rs")
                file.size = 1
                archive.addfile(file, io.BytesIO(b"x"))
            data[V["DEPENDENCIES"]] = buffer.getvalue()
        self.bundle = self.root / "staged.zip"
        with zipfile.ZipFile(self.bundle, "w") as archive:
            for name, contents in data.items():
                archive.writestr(name, contents)
        data[V["PROJECT"]] = subprocess.check_output(["git", "-C", self.root, "-c", "core.autocrlf=false",
                                                       "-c", "tar.umask=0022", "archive", "--format=tar", sha])
        hashes = {name: hashlib.sha256(payload).hexdigest() for name, payload in data.items()}
        self.entry = dict(source=sha, ci_run=123, ci_artifact=456, origin="windows-ci",
                          bundle_url="https://example.org/staged.zip", review="https://example.org/review",
                          bundle_sha256=V["digest"](self.bundle), native_exe_sha256=hashes[V["EXE"]], files=hashes)
        self.run = dict(id=123, head_repository={"full_name": REPO}, head_sha=sha, head_branch="main",
                        path=".github/workflows/windows.yml", status="completed", conclusion="success", event="push")
        self.artifact = dict(id=456, workflow_run={"id": 123}, name="build-manifest-current-" + sha, expired=False)
        self.source = dict(stage="Source", role="current", sha=sha, repository=REPO, driverSha=sha,
                           runId="123", target="x86_64-pc-windows-msvc")
        self.release = dict(stage="Release", role="current", sha=sha, sha256=hashes[V["EXE"]],
                            checks=[dict(name=n, status="passed") for n in ("build", "version", "help")])
        self.out = self.root / "output"

    def test_complete_read_only_promotion(self):
        entry = V["approved"]({TAG: self.entry}, TAG)
        metadata = {f"repos/{REPO}/git/matching-refs/tags/{TAG}": [],
                    f"repos/{REPO}/actions/runs/123": self.run, f"repos/{REPO}/actions/artifacts/456": self.artifact}
        real_output, real_run = subprocess.check_output, subprocess.run

        def get(args, **kw):
            if args[0] == "gh":
                self.assertEqual(args[:2], ["gh", "api"])
                if args[2].endswith("/releases?per_page=100"):
                    return ""
                return json.dumps(metadata[args[2]]).encode()
            return real_output(args, **kw)

        def fetch(args, **kw):
            if args[0] == "gh":
                self.assertEqual(args, ["gh", "api", f"repos/{REPO}/actions/artifacts/456/zip"])
                with zipfile.ZipFile(kw["stdout"], "w") as archive:
                    for name, stage in [("Source.json", self.source), ("Release.json", self.release)]:
                        archive.writestr(name, json.dumps(stage))
            elif args[0] == "curl":
                self.assertEqual(args[-1], self.entry["bundle_url"])
                Path(args[-2]).write_bytes(self.bundle.read_bytes())
            else:
                return real_run(args, **kw)

        with patch.object(subprocess, "check_output", get), patch.object(subprocess, "run", fetch):
            V["verify"](self.root, REPO, TAG, entry, self.out)
            metadata[f"repos/{REPO}/git/matching-refs/tags/{TAG}"] = [{"ref": "refs/tags/" + TAG, "object": {"type": "commit", "sha": "0" * 40}}]
            with self.assertRaisesRegex(ValueError, "does not point directly"):
                V["verify"](self.root, REPO, TAG, entry, self.out)
        self.assertEqual(self.git("tag"), b"")
        V["check_assets"](entry, self.out)
        (self.out / V["NOTICES"]).write_text("Replaced after verification")
        with self.assertRaisesRegex(ValueError, "mismatched asset"):
            V["check_assets"](entry, self.out)

    def test_publish_recheck_detects_revoked_or_changed_approval(self):
        policy = self.root / "release/approved.json"
        policy.parent.mkdir()
        policy.write_text(json.dumps({TAG: self.entry}))
        outputs = self.root / "outputs"
        env = {**os.environ, "GITHUB_OUTPUT": str(outputs), "GITHUB_REPOSITORY": REPO}
        subprocess.run([sys.executable, SCRIPT, "select", TAG], cwd=self.root, env=env, check=True)
        selected = dict(line.split("=", 1) for line in outputs.read_text().splitlines())
        V["prepare"](self.root, self.entry, self.bundle, self.out)
        env["VERIFIED_APPROVAL"] = selected["approval"]
        cmd = [sys.executable, SCRIPT, "recheck", TAG, "--assets", self.out, "--notes", self.root / "notes.md"]
        self.assertEqual(subprocess.check_output(cmd, cwd=self.root, env=env, text=True).strip(), self.entry["source"])
        sums = self.root / "SHA256SUMS.txt"
        expected = {f"{digest}  {name}" for name, digest in self.entry["files"].items()}
        self.assertEqual(set(sums.read_text().splitlines()), expected)
        self.assertEqual(len(sums.read_text().splitlines()), 4)
        self.entry["ci_run"] += 1
        for changed in ({TAG: self.entry}, {}):
            policy.write_text(json.dumps(changed))
            self.assertNotEqual(subprocess.run(cmd, cwd=self.root, env=env, capture_output=True).returncode, 0)
        self.assertEqual(self.git("tag"), b"")

    def test_retry_after_tag_creation_and_refuse_existing_releases(self):
        repo_refs = []
        release_rows = ""
        attempts = []
        sha = self.entry["source"]
        sums = self.root / "SHA256SUMS.txt"
        notes = self.root / "notes.md"

        def get(args, **kw):
            if "/releases?" in args[2]:
                return release_rows
            self.assertEqual(args, ["gh", "api", f"repos/{REPO}/git/matching-refs/tags/{TAG}"])
            return json.dumps(repo_refs).encode()

        def write(args, **kw):
            if args[:2] == ["gh", "api"]:
                self.assertEqual(args[2:], ["--method", "POST", f"repos/{REPO}/git/refs", "-f",
                                           "ref=refs/tags/" + TAG, "-f", "sha=" + sha])
                self.assertFalse(repo_refs, "An existing tag must never be modified")
                repo_refs.append({"ref": "refs/tags/" + TAG, "object": {"type": "commit", "sha": sha}})
                return
            self.assertEqual(args[:4], ["gh", "release", "create", TAG])
            self.assertEqual(args[-5:], [*[self.out / name for name in sorted(self.entry["files"])], sums])
            attempts.append("release")
            if len(attempts) == 1:
                raise subprocess.CalledProcessError(1, args, stderr="simulated interruption before Release creation")

        def send():
            V["publish"](REPO, TAG, self.entry, self.out, notes, sums)

        with patch.object(subprocess, "check_output", get), patch.object(subprocess, "run", write):
            with self.assertRaises(subprocess.CalledProcessError):
                send()
            self.assertEqual(repo_refs[0]["object"]["sha"], sha)
            send()
            self.assertEqual(len(attempts), 2)
            for state, expected in [("true", "Draft Release"), ("false", "was published")]:
                release_rows = f"{TAG}\t{state}\n"
                with self.assertRaisesRegex(ValueError, expected):
                    send()
            release_rows = ""
            for obj in ({"type": "commit", "sha": "0"*40}, {"type": "tag", "sha": sha}):
                repo_refs[0]["object"] = obj
                with self.assertRaisesRegex(ValueError, "does not point directly"):
                    send()
            self.assertEqual(len(attempts), 2)

    def test_wrong_windows_provenance_and_staged_hash(self):
        check = lambda: V["check_ci"](REPO, self.entry, self.run, self.artifact, self.source, self.release)
        for item, key, bad in [(self.run, "conclusion", "failure"), (self.run, "path", "other.yml"),
                               (self.source, "sha", "0"*40), (self.artifact, "id", 789),
                               (self.artifact, "expired", True), (self.release, "sha256", "0"*64)]:
            with self.subTest(key=key), patch.dict(item, {key: bad}), self.assertRaises(ValueError):
                check()
        self.entry["files"][V["EXE"]] = "1" * 64
        with self.assertRaisesRegex(ValueError, "differs from native"):
            check()
        self.entry["origin"] = "local"
        check()
        with self.assertRaisesRegex(ValueError, "mismatched asset"):
            V["prepare"](self.root, self.entry, self.bundle, self.out)

    def test_failed_approval_tree_and_embedded_bytes(self):
        with self.assertRaisesRegex(ValueError, "No reviewed approval"):
            V["approved"]({}, TAG)
        synthetic = bytes(range(150))
        probe = lambda contents: V["contains_common_table"](contents, len(synthetic),
                                  zlib.adler32(synthetic[:32]), hashlib.sha256(synthetic).hexdigest())
        self.assertTrue(probe(b"unaligned" + synthetic))
        self.assertFalse(probe(synthetic[:-1] + b"X"))
        path = self.root / "renamed.bin"
        path.write_bytes(synthetic)
        self.git("add", ".")
        self.git("-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "restricted")
        oid = self.git("rev-parse", "HEAD:renamed.bin")
        with patch.dict(V["check_tree"].__globals__, TABLE_BLOB=oid), self.assertRaisesRegex(ValueError, "Restricted BCPack table"):
            V["check_tree"](self.root, self.git("rev-parse", "HEAD").decode())


if __name__ == "__main__":
    unittest.main()
