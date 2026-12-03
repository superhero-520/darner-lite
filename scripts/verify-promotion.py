"""Verify reviewed release assets, or publish them when explicitly requested."""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import tarfile
import tempfile
import zipfile
import zlib
from pathlib import Path
from urllib.parse import urlsplit


EXE = "darner.exe"
DEPENDENCIES = "dependency-sources.tar.gz"
NOTICES = "THIRD-PARTY-NOTICES.txt"
PROJECT = "project-source.tar"
STAGED = (EXE, DEPENDENCIES, NOTICES)
TABLE_SIZE = 77982
TABLE_BLOB = b"1e548501764588b06e2ed47aa7fed263cd797f3b"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def contains_common_table(data, size=TABLE_SIZE, prefix_adler=0x37150300,
                          expected="1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b"):
    # Slide only a byte sum. Hash the full window only on a prefix checksum match.
    if len(data) < size:
        return False
    window = 32
    total = sum(data[:window])
    target = (prefix_adler & 0xffff) - 1
    for i in range(len(data) - size + 1):
        if total == target and zlib.adler32(data[i:i + window]) == prefix_adler:
            if hashlib.sha256(data[i:i + size]).hexdigest() == expected:
                return True
        total += data[i + window] - data[i]
    return False


def approved(policy, tag):
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}", tag), "Invalid release tag")
    subprocess.run(["git", "check-ref-format", "refs/tags/" + tag], check=True)
    require(tag in policy, f"No reviewed approval for {tag}")
    entry = policy[tag]
    require(re.fullmatch("[a-f0-9]{40}", entry["source"]), "Expected an exact source commit")
    require(set(entry["files"]) == {*STAGED, PROJECT}, "Incomplete asset list")
    require(entry["origin"] in ("windows-ci", "local"), "Expected a reviewed executable origin")
    for value in [entry["native_exe_sha256"], entry["bundle_sha256"], *entry["files"].values()]:
        require(re.fullmatch("[a-f0-9]{64}", value), "Expected SHA-256 for each asset")
    require(entry["review"].startswith("https://"), "Expected the reviewed distribution decision")
    url = urlsplit(entry["bundle_url"])
    require(url.scheme == "https" and url.hostname and not url.username and not url.password,
            "Expected an approved HTTPS staging URL without credentials")
    for key in ("ci_run", "ci_artifact"):
        require(type(entry[key]) is int and entry[key] > 0, "Expected positive CI identifiers")
    return entry


def check_tree(repo, sha):
    def git(*args):
        return subprocess.check_output(["git", "-C", repo, *args])

    require(git("cat-file", "-t", sha).strip() == b"commit", "Expected a source commit")
    tree = git("ls-tree", "-rz", sha).split(b"\0")
    paths = set()
    for row in filter(None, tree):
        meta, path = row.split(b"\t", 1)
        _, kind, oid = meta.split()
        require(oid != TABLE_BLOB, "Restricted BCPack table in release tree")
        require(kind != b"commit", "Submodule sources require a reviewed packaging rule")
        paths.add(path)
    require({b"LICENSE", b"CREDITS.md", b"Cargo.lock"} <= paths, "Missing project notices or lockfile")


def check_ci(repo, entry, run, artifact, source, release):
    sha = entry["source"]
    require(run["id"] == entry["ci_run"] and run["head_repository"]["full_name"] == repo
            and run["head_sha"] == sha and run["head_branch"] == "main"
            and run["path"] == ".github/workflows/windows.yml" and run["status"] == "completed"
            and run["conclusion"] == "success" and run["event"] in ("push", "workflow_dispatch"),
            "Expected a successful native Windows run of this source in this repository")
    require(artifact["id"] == entry["ci_artifact"] and artifact["workflow_run"]["id"] == run["id"]
            and artifact["name"] == "build-manifest-current-" + sha and not artifact["expired"],
            "Wrong or expired Windows manifest artifact")
    require(source["stage"] == "Source" and source["role"] == "current" and source["sha"] == sha
            and source["repository"] == repo and source["driverSha"] == sha
            and str(source["runId"]) == str(run["id"]) and source["target"] == "x86_64-pc-windows-msvc",
            "Wrong Windows source manifest")
    require(release["stage"] == "Release" and release["role"] == "current" and release["sha"] == sha
            and {c["name"]: c["status"] for c in release["checks"]} ==
            {"build": "passed", "version": "passed", "help": "passed"}, "Native Release checks failed")
    require(re.fullmatch("[0-9a-fA-F]{64}", release["sha256"]), "Missing native build digest")
    native = release["sha256"].lower()
    require(native == entry["native_exe_sha256"], "Native digest differs from approval")
    if entry["origin"] == "windows-ci":
        require(native == entry["files"][EXE], "Staged executable differs from native CI")
    return native


def check_assets(entry, out):
    require({p.name for p in out.iterdir()} == set(entry["files"]), "Unexpected release asset")
    for name, expected in entry["files"].items():
        require((out / name).stat().st_size > 0 and digest(out / name) == expected,
                "Missing or mismatched asset: " + name)


def scan_table(stream):
    # Keep windows that straddle a chunk boundary while bounding memory usage.
    tail = b""
    while part := stream.read(4 << 20):
        data = tail + part
        require(not contains_common_table(data), "Restricted BCPack table in staged content")
        tail = data[-(TABLE_SIZE - 1):]


def check_sources(path):
    files = set()
    with tarfile.open(path, "r|*") as archive:
        for member in archive:
            if member.isfile() and member.size:
                files.add(member.name)
                if member.size >= TABLE_SIZE:
                    with archive.extractfile(member) as stream:
                        scan_table(stream)
    require(files, "Empty source archive: " + path.name)
    if path.name == PROJECT:
        require({"LICENSE", "CREDITS.md", "Cargo.lock"} <= files, "Project archive lacks notices or lockfile")


def prepare(repo, entry, bundle, out):
    require(digest(bundle) == entry["bundle_sha256"], "Staged bundle digest differs")
    out.mkdir()
    with zipfile.ZipFile(bundle) as archive:
        require(sorted(archive.namelist()) == sorted(STAGED), "Unexpected staged files")
        for name in STAGED:
            with archive.open(name) as src, (out / name).open("xb") as dst:
                shutil.copyfileobj(src, dst)
    with (out / PROJECT).open("xb") as dst:
        subprocess.run(["git", "-C", repo, "-c", "core.autocrlf=false", "-c", "tar.umask=0022", "archive", "--format=tar",
                        entry["source"]], stdout=dst, check=True)
    check_assets(entry, out)
    with (out / EXE).open("rb") as executable:
        scan_table(executable)
    require((out / NOTICES).read_text(encoding="utf-8-sig").strip(), "Empty notices")
    for name in (PROJECT, DEPENDENCIES):
        check_sources(out / name)


def tag_ready(repo, tag, sha):
    releases = subprocess.check_output(
        ["gh", "api", f"repos/{repo}/releases?per_page=100", "--paginate", "--jq",
         ".[] | [.tag_name, .draft] | @tsv"], encoding="utf-8")
    for line in releases.splitlines():
        name, draft = line.split("\t")
        if name == tag:
            if draft == "true":
                raise ValueError(f"Draft Release for {tag} exists. Inspect its origin and assets before recovery.")
            raise ValueError(f"Release for {tag} was published. Use a new approved tag for a different release.")
    refs = json.loads(subprocess.check_output(["gh", "api", f"repos/{repo}/git/matching-refs/tags/{tag}"]))
    for ref in refs:
        if ref["ref"] == "refs/tags/" + tag:
            require(ref["object"]["type"] == "commit" and ref["object"]["sha"] == sha,
                    f"Existing {tag} does not point directly to the approved commit. Inspect the ref or approve a new tag.")
            return True
    return False


def publish(repo, tag, entry, assets, notes, sums):
    sha = entry["source"]
    if not tag_ready(repo, tag, sha):
        subprocess.run(["gh", "api", "--method", "POST", f"repos/{repo}/git/refs",
                        "-f", "ref=refs/tags/" + tag, "-f", "sha=" + sha], check=True)
    # Recheck just before creation, including any draft left by an interrupted upload.
    require(tag_ready(repo, tag, sha), "Tag disappeared before publication. Inspect the repository and retry.")
    subprocess.run(["gh", "release", "create", tag, "--repo", repo, "--verify-tag", "--title", tag,
                    "--notes-file", notes, *[assets / name for name in sorted(entry["files"])], sums], check=True)


def verify(root, repo, tag, entry, out):
    check_tree(root, entry["source"])
    tag_ready(repo, tag, entry["source"])
    api = f"repos/{repo}/actions/"

    def metadata(path):
        return json.loads(subprocess.check_output(["gh", "api", api + path]))

    run = metadata(f"runs/{entry['ci_run']}")
    path = f"artifacts/{entry['ci_artifact']}"
    artifact = metadata(path)
    with tempfile.TemporaryDirectory() as work:
        manifest = Path(work) / "manifest.zip"
        with manifest.open("wb") as dst:
            subprocess.run(["gh", "api", api + path + "/zip"], stdout=dst, check=True)
        with zipfile.ZipFile(manifest) as archive:
            source, release = (json.loads(archive.read(name)) for name in ("Source.json", "Release.json"))
        native_sha256 = check_ci(repo, entry, run, artifact, source, release)
        bundle = Path(work) / "staged.zip"
        subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
                        "--proto-redir", "=https", "--output", bundle, entry["bundle_url"]], check=True)
        prepare(root, entry, bundle, out)
    print(f"Approved source {entry['source']}; verified Windows run {entry['ci_run']}.")
    if native_sha256 == entry["files"][EXE]:
        print("Approved executable matches the native CI build byte for byte.")
    else:
        print("Approved local executable differs from the CI build; native smoke checks use the staged file.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("select", "verify", "recheck", "publish"))
    parser.add_argument("tag")
    parser.add_argument("--source", type=Path, default=Path("."))
    parser.add_argument("--assets", type=Path)
    parser.add_argument("--notes", type=Path)
    args = parser.parse_args()
    policy = json.loads(Path("release/approved.json").read_text())
    entry = approved(policy, args.tag)
    fingerprint = hashlib.sha256(json.dumps(entry, sort_keys=True).encode()).hexdigest()
    if args.mode == "select":
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as stream:
            print(f"source={entry['source']}\napproval={fingerprint}", file=stream)
    elif args.mode == "verify":
        verify(args.source, os.environ["GITHUB_REPOSITORY"], args.tag, entry, args.assets)
    else:
        require(fingerprint == os.environ["VERIFIED_APPROVAL"], "Approval changed since verification")
        check_assets(entry, args.assets)
        notes = [
            f"Windows x64 executable from `{entry['source']}` ({entry['origin']} build).",
            f"[Native CI](https://github.com/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{entry['ci_run']})"
            f" · [Distribution review]({entry['review']})",
            f"Native CI executable SHA-256: `{entry['native_exe_sha256']}`",
            "## Release asset SHA-256", "",
            *[f"- `{value}`  {name}" for name, value in sorted(entry["files"].items())],
        ]
        args.notes.write_text("\n".join(notes) + "\n", encoding="utf-8")
        sums = args.notes.parent / "SHA256SUMS.txt"
        sums.write_text("".join(f"{value}  {name}\n" for name, value in sorted(entry["files"].items())),
                        encoding="ascii", newline="\n")
        if args.mode == "publish":
            publish(os.environ["GITHUB_REPOSITORY"], args.tag, entry, args.assets, args.notes, sums)
        else:
            print(entry["source"])
