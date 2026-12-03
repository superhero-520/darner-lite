"""Produce the exact source-only kit from the reviewed Git tree."""
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
from zipfile import ZIP_STORED, ZipFile, ZipInfo

FILES = (
    "Build-DarnerAbc.ps1", "Compare-Darner.ps1", "Invoke-DarnerAbc.ps1",
    "Invoke-DarnerPair.ps1", "LICENSE", "Measure-Darner.ps1", "R9000P-ABC.md",
    "README.md", "Read-DarnerGpuEngine.ps1", "Read-DarnerMemoryLog.ps1",
    "Test-Analysis.ps1", "Test-DarnerAbc.ps1", "Test-DarnerAbcSource.ps1",
    "Test-DarnerGpuEngine.ps1", "Test-DarnerPair.ps1", "Write-DarnerAbcReport.ps1",
)
CONTROL = ("pack_tools.py",)
MAIN_LAYOUT = Path(__file__).parent.name == "tools" and Path(__file__).parent.parent.name == "release"


def git(*args):
    return subprocess.check_output(["git", "-C", Path(__file__).resolve().parent, *args])


def pack(output):
    paths = {name: "docs/low-memory/" + name for name in FILES}
    paths.update({"pack_tools.py": "release/tools/pack_tools.py", "README.md": "release/tools/README.md", "LICENSE": "LICENSE"})
    selected = set(paths.values())
    tree = {}
    for row in git("ls-tree", "--full-tree", "-r", "-z", "HEAD").split(b"\0"):
        if not row:
            continue
        meta, path = row.split(b"\t")
        name = path.decode()
        if MAIN_LAYOUT and name not in selected:
            continue
        mode, kind, oid = meta.split()
        if (mode, kind) != (b"100644", b"blob"):
            raise ValueError("Only regular text sources are accepted")
        tree[name] = oid
    if MAIN_LAYOUT:
        tree = {name: tree[path] for name, path in paths.items()}
    if set(tree) != set(FILES + CONTROL):
        raise ValueError("Tagged source file list differs from the audited list")
    with ZipFile(output, "x", compression=ZIP_STORED) as archive:
        for name in sorted(tree):
            data = git("cat-file", "blob", tree[name])
            data.decode("utf-8-sig")
            if not data or b"\0" in data:
                raise ValueError("Unexpected non-text content in " + name)
            if name in FILES:
                info = ZipInfo(name, (2000, 1, 1, 0, 0, 0))
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                archive.writestr(info, data)
    return sha256(output.read_bytes()).hexdigest()


if __name__ == "__main__":
    path = Path(sys.argv[1])
    print(f"{pack(path)}  {path.name}")
