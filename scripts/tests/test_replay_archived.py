"""Exercise archived replay in a repository with no topic branch objects."""
from contextlib import chdir
import hashlib
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "replay-low-memory.py"
spec = importlib.util.spec_from_file_location("replay", SCRIPT)
replay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(replay)


class ReplayArchive(unittest.TestCase):
    def test_replay_and_overlap_with_different_commit_ids(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / "source"
            root.mkdir()
            def git(*args):
                return subprocess.check_output(["git", "-C", root, *args])

            git("init", "-q")
            git("config", "user.name", "Fixture")
            git("config", "user.email", "fixture@example.invalid")
            target = root / "counter"
            target.write_bytes(b"a\n")
            git("add", "counter")
            git("commit", "-qm", "base")
            base = git("rev-parse", "HEAD").decode().strip()
            target.write_bytes(b"b\n")
            git("commit", "-qam", "increment")
            mail = git("format-patch", "-1", "--stdout")
            git("commit", "--amend", "-qm", "upstream took the same change")
            integrated = git("rev-parse", "HEAD").decode().strip()
            archive = root / "docs/low-memory/archive/round1/patches"
            archive.mkdir(parents=True)
            path = archive / "example.patch.txt"
            path.write_bytes(mail)

            def run(base_ref, dest):
                with chdir(root), patch("sys.argv", [str(SCRIPT), str(dest), "--onto", base_ref]):
                    replay.main()

            with (patch.object(replay, "PATCHES", ["f" * 40]),
                  patch.object(replay, "ARCHIVE", {"example": hashlib.sha256(mail).hexdigest()})):
                replayed = Path(temp) / "replayed"
                run(base, replayed)
                self.assertEqual((replayed / "counter").read_bytes(), b"b\n")
                skipped = Path(temp) / "skipped"
                run(integrated, skipped)
                self.assertEqual(subprocess.check_output(["git", "-C", skipped, "rev-parse", "HEAD"]), git("rev-parse", "HEAD"))
                path.write_bytes(mail + b"trailing change")
                with self.assertRaisesRegex(SystemExit, "Unexpected archived patch"):
                    run(base, Path(temp) / "bad")
                self.assertFalse((Path(temp) / "bad").exists())


if __name__ == "__main__":
    unittest.main()
