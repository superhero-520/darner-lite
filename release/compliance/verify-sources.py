"""Verify source inputs and notices for the default x86_64-pc-windows-msvc darner build."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import subprocess
import tarfile
import tomllib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
TARGET = "x86_64-pc-windows-msvc"
NOTICE = re.compile(r"(?:licen[cs]e|unlicense|copying|notice|copyright)(?:[. _-].*)?", re.I)
RUST_SRC = "rust/rust-src-1.98.1.tar.xz"
RUST_URL = "https://static.rust-lang.org/dist/2026-09-03/rust-src-1.98.1.tar.xz"
RUST_SHA = "5c846ebcebcc7e2e0777a4cdaa12051691593f16a7e94edbae5e6241cc62d98c"


def command(*args):
    return subprocess.check_output(args, cwd=ROOT, encoding="utf-8")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inputs():
    lock = (ROOT / "Cargo.lock").read_bytes()
    packages = tomllib.loads(lock.decode())["package"]
    if any(p.get("source") not in (None, "registry+https://github.com/rust-lang/crates.io-index") for p in packages):
        raise ValueError("Review the new dependency source before updating the manifest")
    packages = {(p["name"], p["version"]): p["checksum"] for p in packages if "source" in p}
    graph = command("cargo", "tree", "--locked", "--offline", "-p", "darner", "--target", TARGET,
                    "--edges", "normal,build", "--prefix", "none", "--format", "{p}|{f}", "--color", "never")
    metadata = json.loads(command("cargo", "metadata", "--locked", "--offline", "--format-version=1",
                                  "--filter-platform", TARGET))
    identities = {(p["name"], p["version"]): p for p in metadata["packages"]}
    enabled = {}
    for row in graph.splitlines():
        item, features = row.split("|")
        name, version = item.split()[:2]
        key = (name, version.removeprefix("v"))
        features = features.removesuffix(" (*)")
        enabled.setdefault(key, set()).add(features)
    resolved = []
    directories = {}
    for key in sorted(enabled):
        name, version = key
        package = identities[key]
        record = {"name": name, "version": version, "feature_sets": sorted(enabled[key]),
                  "license": package["license"], "workspace": not package["source"]}
        if package["source"]:
            record["archive_sha256"] = packages[key]
            directories[key] = Path(package["manifest_path"]).parent
        resolved.append(record)
    archives = {f"crates/{n}-{v}.crate": digest for (n, v), digest in sorted(packages.items())}
    archives[RUST_SRC] = RUST_SHA
    return {"target": TARGET, "root": "darner", "profile": "release", "cargo_lock_lf_sha256": sha(lock.replace(b"\r\n", b"\n")),
            "rust_src_url": RUST_URL, "source_archive_members": archives, "build_graph": resolved}, directories


class RustNotices(HTMLParser):
    """Retain the distribution's complete copyright index and de-duplicate license bodies."""
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.index = []
        self.bodies = {}
        self.pre = None

    def handle_starttag(self, tag, attrs):
        if tag == "pre":
            self.pre = []
        elif tag == "a" and self.pre is None:
            href = dict(attrs).get("href", "")
            if href and not href.startswith("#"):
                self.index.append(href)

    def handle_data(self, data):
        if self.pre is not None:
            self.pre.append(data)
        elif data.strip():
            self.index.append(" ".join(data.split()))

    def handle_endtag(self, tag):
        if tag == "pre":
            body = "".join(self.pre).strip()
            self.pre = None
            number = self.bodies.setdefault(body, len(self.bodies) + 1)
            self.index.append(f"[Rust license text {number}]")

    def render(self):
        if self.pre is not None or len(self.bodies) < 1:
            raise ValueError("Incomplete Rust standard-library copyright document")
        return "\n".join(self.index) + "\n\n" + "\n\n".join(
            f"Rust license text {number}\n{body}" for body, number in self.bodies.items())


def notices(manifest, directories, vendor, cache):
    entries = {}
    def add(label, text):
        clean = "\n".join(line.rstrip() for line in text.splitlines()).strip()
        entries.setdefault(clean, []).append(label)
    add("Darner and its GPL-covered adaptations", (ROOT / "LICENSE").read_text(encoding="utf-8"))
    add("Darner upstream credits", (ROOT / "CREDITS.md").read_text(encoding="utf-8"))
    for label, path in [("NVIDIA Image Scaling", "crates/darner-gpu/src/sharpen/LICENSE"),
                        ("BCPack code", "docs/bcpack-third-party.md")]:
        add(label, (ROOT / path).read_text(encoding="utf-8"))
    for label, path, last in [("Mesa GFX10 opcode names", "crates/darner-shader/src/gfx10/opcodes.rs", "IN THE SOFTWARE."),
                              ("AMD addrlib", "crates/darner-formats/src/texture.rs", "EXPRESS OR IMPLIED.")]:
        lines = (ROOT / path).read_text(encoding="utf-8").splitlines()
        start = next(i for i, line in enumerate(lines) if "Copyright " in line)
        end = next(i for i, line in enumerate(lines[start:], start) if line.endswith(last))
        add(label, "\n".join(line.removeprefix("//").removeprefix("!").lstrip(" ") for line in lines[start:end+1]))
    note = (HERE / "adaptations.md").read_text(encoding="utf-8")
    add("Ported implementations and source references", note)
    for (name, version), registry_dir in sorted(directories.items()):
        directory = vendor / f"{name}-{version}" if vendor else registry_dir
        folder = cache or (registry_dir.parents[2] / "cache" / registry_dir.parent.name)
        crate = folder / f"{name}-{version}.crate"
        with crate.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != manifest["source_archive_members"]["crates/" + crate.name]:
                raise ValueError(f"Crate checksum mismatch: {crate.name}")
        found = 0
        with tarfile.open(crate) as archive:
            for member in sorted(archive, key=lambda m: m.name):
                prefix = f"{name}-{version}/"
                if not member.isfile() or not NOTICE.fullmatch(Path(member.name).name):
                    continue
                if not member.name.startswith(prefix) or ".." in Path(member.name).parts:
                    raise ValueError(f"Unexpected package path: {member.name}")
                path = member.name.removeprefix(prefix)
                data = archive.extractfile(member).read()
                if data != (directory / path).read_bytes():
                    raise ValueError(f"Installed notice differs from locked source: {member.name}")
                add(f"{name} {version}/{path}", data.decode("utf-8-sig"))
                found += 1
        if not found:
            raise ValueError(f"No notice found for {name} {version}")
    rust = Path(command("rustc", "--print", "sysroot").strip()) / "share/doc/rust"
    copyright_html = (rust / "COPYRIGHT-library.html").read_text(encoding="utf-8")
    standard = RustNotices()
    standard.feed(copyright_html)
    standard.close()
    add("Rust standard library: distribution copyright index and license texts", standard.render())
    for path in sorted((rust / "licenses").glob("*.txt")):
        add("Rust project licenses/" + path.name, path.read_text(encoding="utf-8"))
    header = "Darner licensing and copyright notices\nDefault Windows x64 build, Rust 1.98.1\n"
    sections = ["\n".join(labels) + "\n\n" + body for body, labels in entries.items()]
    return header + "\n" + "\n\n--------------------\n\n".join(sections) + "\n"


def verify_tar(path, expected):
    remaining = set(expected)
    with tarfile.open(path, "r|*") as archive:
        for item in archive:
            if not item.isfile() or item.name not in remaining or item.size > 128 * 1024 * 1024:
                raise ValueError(f"Unexpected source archive member: {item.name}")
            with archive.extractfile(item) as source:
                if hashlib.file_digest(source, "sha256").hexdigest() != expected[item.name]:
                    raise ValueError(f"Source digest mismatch: {item.name}")
            remaining.remove(item.name)
    if remaining:
        raise ValueError(f"Missing source archive members: {sorted(remaining)}")


def make_tar(path, expected, cache, rust_source):
    if not cache or not rust_source:
        raise ValueError("Supply --crate-cache and --rust-src for a local source tar")
    stream = path.open("xb")
    try:
        with stream, tarfile.open(fileobj=stream, mode="w") as archive:
            for name in sorted(expected):
                source = rust_source if name == RUST_SRC else cache / Path(name).name
                info = tarfile.TarInfo(name)
                info.size = source.stat().st_size
                with source.open("rb") as member:
                    archive.addfile(info, member)
        verify_tar(path, expected)
    except BaseException:
        path.unlink()
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--write", action="store_true", help="regenerate both reviewable outputs")
    parser.add_argument("--vendor", type=Path, help="versioned directories from cargo vendor")
    parser.add_argument("--crate-cache", type=Path, help="directory of original locked .crate downloads")
    parser.add_argument("--source-tar", type=Path, help="also verify a prepared corresponding-dependency-source tar")
    parser.add_argument("--make-source-tar", type=Path, help="create a local tar at a new path and verify every member")
    parser.add_argument("--rust-src", type=Path, help="official pinned Rust standard-library source archive")
    args = parser.parse_args()
    manifest, directories = inputs()
    text = notices(manifest, directories, args.vendor, args.crate_cache)
    for filename, expected in [("windows-inputs.json", json.dumps(manifest, indent=2) + "\n"),
                               ("THIRD-PARTY-NOTICES.txt", text)]:
        path = HERE / filename
        if args.write:
            path.write_bytes(expected.encode("utf-8"))
        elif path.read_text(encoding="utf-8") != expected:
            raise ValueError(f"{filename} differs from the locked inputs")
    if args.source_tar:
        verify_tar(args.source_tar, manifest["source_archive_members"])
    if args.make_source_tar:
        make_tar(args.make_source_tar, manifest["source_archive_members"], args.crate_cache, args.rust_src)
    print(f"{len(directories)} registry packages in the target graph; {len(manifest['source_archive_members'])} corresponding-source members")


if __name__ == "__main__":
    main()
