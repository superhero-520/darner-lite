"""Local git and input-policy regressions using a tiny synthetic stand-in."""
from contextlib import redirect_stdout
import hashlib
import importlib.util
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

script = Path(__file__).resolve().parents[1] / "prepare-upstream-bcpack.py"
spec = importlib.util.spec_from_file_location("prepare_bcpack", script)
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class BuildInput(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name) / "source"
        self.target = self.repo / tool.RELATIVE
        self.target.parent.mkdir(parents=True)
        self.payload = b"synthetic unit-test fixture"
        self.target.write_bytes(self.payload)
        self.git("init", "-q")
        self.git("add", tool.RELATIVE)
        self.git("commit", "-qm", "synthetic ancestor")
        origin = self.git("rev-parse", "HEAD")
        oid = self.git("rev-parse", f"HEAD:{tool.RELATIVE}")
        self.git("rm", "-q", tool.RELATIVE)
        (self.repo / ".gitignore").write_text("*.bin\n")
        self.git("add", ".gitignore")
        self.git("commit", "-qm", "keep build input outside the index")
        self.target.parent.mkdir(parents=True, exist_ok=True)
        overrides = patch.multiple(tool, FROZEN=origin, OID=oid, SIZE=len(self.payload),
                                   SHA256=hashlib.sha256(self.payload).hexdigest())
        overrides.start()
        self.addCleanup(overrides.stop)

    def git(self, *args):
        result = subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.test",
                                 "-c", "commit.gpgsign=false", *args], cwd=self.repo,
                                check=True, capture_output=True, text=True)
        return result.stdout.strip()

    def test_local_ancestor_is_atomic_and_idempotent(self):
        with redirect_stdout(io.StringIO()):
            tool.prepare(self.repo)
            stamp = self.target.stat().st_mtime_ns
            tool.prepare(self.repo)
        self.assertEqual(self.target.read_bytes(), self.payload)
        self.assertEqual(self.target.stat().st_mtime_ns, stamp)
        self.assertEqual(self.git("status", "--porcelain"), "")

    def test_preserves_existing_different_input_and_rejects_tracked_input(self):
        self.target.write_bytes(b"different bytes")
        with self.assertRaises(ValueError):
            tool.prepare(self.repo)
        self.assertEqual(self.target.read_bytes(), b"different bytes")
        self.git("add", "-f", tool.RELATIVE)
        self.target.unlink()
        with self.assertRaisesRegex(ValueError, "index"):
            tool.prepare(self.repo)
        self.assertFalse(self.target.exists())

    def test_explicit_local_source_checks_every_byte(self):
        local = self.repo.parent / "operator"
        input_file = local / tool.RELATIVE
        input_file.parent.mkdir(parents=True)
        input_file.write_bytes(b"x" * len(self.payload))
        with self.assertRaises(ValueError):
            tool.prepare(self.repo, local)
        self.assertFalse(self.target.exists())
        input_file.write_bytes(self.payload)
        with redirect_stdout(io.StringIO()):
            tool.prepare(self.repo, local)
        self.assertEqual(self.target.read_bytes(), self.payload)


if __name__ == "__main__":
    unittest.main()
