"""Verify fast-forward and newly reachable history checks using synthetic files."""
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("public_update", Path(__file__).resolve().parents[1] / "check-public-update.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class PublicUpdate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")

    def git(self, *args):
        return subprocess.check_output(["git", "-C", self.repo, *args]).decode().strip()

    def commit(self, data):
        (self.repo / "fixture").write_bytes(data)
        self.git("add", "fixture")
        self.git("commit", "-qm", "synthetic")
        return self.git("rev-parse", "HEAD")

    def check(self, tip, base=None):
        return module.check_update(self.repo, tip, base, lambda data: b"synthetic marker" in data)

    def test_old_data_removed_but_new_intermediate_still_counts(self):
        old = self.commit(b"synthetic marker")
        clean = self.commit(b"clear")
        self.assertEqual(self.check(clean, old), clean)
        with self.assertRaisesRegex(ValueError, "Embedded"):
            self.check(clean)
        self.commit(b"prefix synthetic marker")
        end = self.commit(b"again clear")
        with self.assertRaisesRegex(ValueError, "Embedded"):
            self.check(end, clean)

    def test_wrapped_archive_needs_separate_review(self):
        base = self.commit(b"baseline")
        tip = self.commit(b"PK\x03\x04synthetic")
        with self.assertRaisesRegex(ValueError, "archive"):
            self.check(tip, base)


if __name__ == "__main__":
    unittest.main()
