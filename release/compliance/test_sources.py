import hashlib
import importlib.util
import io
from pathlib import Path
import tarfile
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("verify_sources", Path(__file__).with_name("verify-sources.py"))
verify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify)


class SourceTarTests(unittest.TestCase):
    def test_exact_members_content_and_type(self):
        expected = {"source.crate": hashlib.sha256(b"source").hexdigest()}
        cases = [
            ([], False), ([("source.crate", b"other", tarfile.REGTYPE)], False),
            ([("source.crate", b"source", tarfile.REGTYPE)] * 2, False),
            ([("source.crate", b"", tarfile.SYMTYPE)], False),
            ([("../source.crate", b"source", tarfile.REGTYPE)], False),
            ([("source.crate", b"source", tarfile.REGTYPE), ("extra", b"", tarfile.REGTYPE)], False),
            ([("source.crate", b"source", tarfile.REGTYPE)], True),
        ]
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "test.tar"
            for members, accepted in cases:
                with self.subTest(members=members):
                    with tarfile.open(path, "w") as archive:
                        for name, payload, kind in members:
                            member = tarfile.TarInfo(name)
                            member.type = kind
                            member.size = len(payload)
                            archive.addfile(member, io.BytesIO(payload))
                    if accepted:
                        verify.verify_tar(path, expected)
                    else:
                        with self.assertRaises(ValueError):
                            verify.verify_tar(path, expected)


if __name__ == "__main__":
    unittest.main()
