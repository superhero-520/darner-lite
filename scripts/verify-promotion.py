"""Publish one native Windows executable after independent source approval and native verification."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import zlib
from pathlib import Path
from urllib.parse import urlsplit


EXE = "darner.exe"
DEPENDENCIES = "dependency-sources.tar.gz"
NOTICES = "THIRD-PARTY-NOTICES.txt"
PROJECT = "project-source.tar"
POLICY = "release/approved.json"
STAGES = ("Source", "Release", "Core", "Policy", "Clippy", "ClippyAll", "Format", "Workspace")
FROZEN = "962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc"
TABLE_PATH = "crates/darner-formats/src/bcpack-tables.bin"
TABLE_SHA = "1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b"
UPSTREAM_PATHS = ("crates/darner-formats/src/bcpack.rs", "crates/darner-formats/src/bcpack_bc2_tables.rs",
                  "crates/darner-formats/src/bcpack_goldens.rs", "crates/darner-formats/src/bcpack_goldens",
                  "crates/darner-hle/src/modules/dstorage.rs")
SCOPES = {"windows_executable", "corresponding_source", "gpl_3_or_later_compatible"}
GOLDEN = "bcpack::goldens::independent_synthetic_goldens"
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


def https(url):
    parts = urlsplit(url)
    require(parts.scheme == "https" and parts.hostname and not parts.username and not parts.password,
            "Expected a public HTTPS evidence URL without credentials")
    return url


def sha256(s):
    require(isinstance(s, str) and re.fullmatch("[0-9a-f]{64}", s), "Expected a lowercase SHA-256")
    return s


def approved(policy, tag):
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}", tag), "Invalid release tag")
    subprocess.run(["git", "check-ref-format", "refs/tags/" + tag], check=True)
    require(tag in policy, f"No reviewed approval for {tag}")
    e = policy[tag]
    require(re.fullmatch("[a-f0-9]{40}", e["source"]), "Expected a reviewed source commit")
    require(set(e["files"]) == {DEPENDENCIES, NOTICES, PROJECT}, "Incomplete corresponding sources")
    for h in e["files"].values():
        sha256(h)
    for key in ("review", "dependency_sources_url", "notices_url"):
        https(e[key])
    require(e["changes"].strip(), "Missing reviewed changes")
    g = e["bcpack_grant"]
    require(isinstance(g["rightsholder"], str) and g["rightsholder"].strip(), "Missing identified table rightsholder")
    require(g["table_sha256"] == TABLE_SHA and g["table_git_blob"] == TABLE_BLOB.decode(), "Wrong granted table")
    for k in ("table_url", "grant_url", "authority_review_url"):
        https(g[k])
    for k in ("grant_sha256", "authority_review_sha256"):
        sha256(g[k])
    require(g["grant_url"] != g["authority_review_url"] and g["grant_sha256"] != g["authority_review_sha256"],
            "Require distinct primary rights instrument and review")
    if "expected_exe_sha256" in e:
        sha256(e["expected_exe_sha256"])
    return e


def git(repo, *args):
    return subprocess.check_output(["git", "-C", repo, *args])


def same_review(repo, anchor, tested):
    require(re.fullmatch("[0-9a-f]{40}", tested), "Invalid tested SHA")
    return (subprocess.run(["git", "-C", repo, "merge-base", "--is-ancestor", anchor, tested],
                           check=False).returncode == 0
            and not git(repo, "diff", "--no-ext-diff", "--name-only", "-z", anchor, tested,
                        "--", ".", ":(exclude)" + POLICY))


def select(repo, policy, tested):
    found = []
    for tag in policy:
        e = approved(policy, tag)
        if same_review(repo, e["source"], tested):
            found.append(tag)
    require(len(found) < 2, "Multiple approvals for this source")
    return found[0] if found else None


def fingerprint(entry):
    return hashlib.sha256(json.dumps(entry, sort_keys=True).encode()).hexdigest()


def check_tree(repo, sha, *, authorized=False):
    def git(*args):
        return subprocess.check_output(["git", "-C", repo, *args])

    require(git("cat-file", "-t", sha).strip() == b"commit", "Expected a source commit")
    tree = git("ls-tree", "-rz", sha).split(b"\0")
    paths = set()
    for row in filter(None, tree):
        meta, path = row.split(b"\t", 1)
        _, kind, oid = meta.split()
        if oid == TABLE_BLOB or path == TABLE_PATH.encode():
            require(authorized and path == TABLE_PATH.encode() and oid == TABLE_BLOB,
                    "Restricted BCPack table without grant or at unexpected path or hash")
        require(kind != b"commit", "Submodule sources require a reviewed packaging rule")
        paths.add(path)
    require({b"LICENSE", b"CREDITS.md", b"Cargo.lock"} <= paths, "Missing project notices or lockfile")
    for path in UPSTREAM_PATHS:
        original = git("ls-tree", "-rz", FROZEN, "--", path)
        require(original and original == git("ls-tree", "-rz", sha, "--", path), "Different upstream implementation: " + path)


def check_manifests(reports, repo, tested, run_id, driver_sha):
    require(set(reports) == set(STAGES), "Incomplete native verification manifests")
    for name, stage in reports.items():
        require(stage["stage"] == name and stage["role"] == "current" and stage["sha"] == tested,
                "Wrong native stage: " + name)
        if name != "Source":
            require(stage["checks"] and all(c["status"] == "passed" and c["exitCode"] == 0
                                            for c in stage["checks"]), "Failed native check: " + name)
    s = reports["Source"]
    require(s["repository"] == repo and str(s["runId"]) == str(run_id) and s["driverSha"] == driver_sha
            and s["target"] == "x86_64-pc-windows-msvc", "Wrong Windows source manifest")
    r = reports["Release"]
    require({c["name"] for c in r["checks"]} == {"build", "version", "help"} and r["bytes"] > 0,
            "Native executable smoke checks missing")
    return sha256(r["sha256"].lower())


def check_ci(repo, tested, run_id, manifest):
    run = api(repo, "actions/runs/" + str(run_id))
    require(run["id"] == run_id and run["head_repository"]["full_name"] == repo and run["head_sha"] == tested
            and run["head_branch"] == "main" and run["event"] == "push"
            and run["path"] == ".github/workflows/windows.yml" and run["status"] == "completed"
            and run["conclusion"] == "success", "Expected successful native CI for the selected main push")
    artifact = api(repo, "actions/artifacts/" + str(manifest))
    require(artifact["id"] == manifest and artifact["workflow_run"]["id"] == run_id
            and artifact["workflow_run"]["head_sha"] == tested and not artifact["expired"]
            and artifact["name"] == "verification-current-" + tested, "Wrong Windows verification artifact")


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
                if member.name == TABLE_PATH and path.name == PROJECT:
                    with archive.extractfile(member) as table:
                        require(member.size == TABLE_SIZE and hashlib.file_digest(table, "sha256").hexdigest() == TABLE_SHA,
                                "Project archive contains a different table")
                elif member.size >= TABLE_SIZE:
                    with archive.extractfile(member) as stream:
                        scan_table(stream)
    require(files, "Empty source archive: " + path.name)
    if path.name == PROJECT:
        require({"LICENSE", "CREDITS.md", "Cargo.lock"} <= files, "Project archive lacks notices or lockfile")


def api(repo, path):
    return json.loads(subprocess.check_output(["gh", "api", "repos/" + repo + "/" + path]))


def download(url, expected, path):
    subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
                    "--proto-redir", "=https", "--output", path, url], check=True)
    require(digest(path) == expected, "Mismatched reviewed download: " + path.name)


def download_reviewed(entry, name, url_key, path):
    download(entry[url_key], entry["files"][name], path)


def check_table(raw):
    require(len(raw) == TABLE_SIZE and hashlib.sha256(raw).hexdigest() == TABLE_SHA
            and hashlib.sha1(b"blob " + str(len(raw)).encode() + b"\0" + raw).hexdigest().encode() == TABLE_BLOB,
            "Expected exact upstream BCPack common table")


def verify_grant(repo, grant, folder):
    instrument = folder / "primary-grant"
    review = folder / "authority-review.json"
    download(grant["grant_url"], grant["grant_sha256"], instrument)
    download(grant["authority_review_url"], grant["authority_review_sha256"], review)
    require(instrument.stat().st_size > 0, "Empty table grant")
    # A copy of a known policy, existing MIT notices or the project GPL
    # cannot stand in for an instrument from the owner of this table.
    instrument_bytes = instrument.read_bytes()
    for path in ("LICENSE", "docs/asset-policy.md", "docs/bcpack-third-party.md"):
        known = git(repo, "show", FROZEN + ":" + path).replace(b"\r\n", b"\n").strip()
        require(instrument_bytes.replace(b"\r\n", b"\n").strip() != known,
                "Upstream policy or existing project notices are not a table grant")
    decision = json.loads(review.read_text(encoding="utf-8-sig"))
    for k in ("rightsholder", "table_git_blob", "table_sha256", "grant_url", "grant_sha256"):
        require(decision[k] == grant[k], "Rights review does not match " + k)
    require(decision["table_path"] == TABLE_PATH and decision["decision"] == "approved"
            and decision["reviewer"].strip() and decision["authority_basis"].strip(), "Incomplete issuer authority review")
    require(set(decision["scope_evidence"]) == SCOPES
            and all(isinstance(v, str) and v.strip() for v in decision["scope_evidence"].values()),
            "The grant review must cite executable, source and GPL-compatible rights")
    if decision.get("transcript"):
        # A scanned or signed instrument can have a separately reviewed plain-text transcript.
        transcript = decision["transcript"]
        text_file = folder / "transcript"
        download(https(transcript["url"]), sha256(transcript["sha256"]), text_file)
        text = text_file.read_text(encoding="utf-8-sig")
    else:
        text = instrument_bytes.decode("utf-8-sig")
    normalize = lambda value: " ".join(value.casefold().split())
    text = normalize(text)
    require(normalize(grant["rightsholder"]) in text and
            any(identity in text for identity in (TABLE_SHA, TABLE_BLOB.decode(), "bcpack-tables.bin")),
            "The primary grant must identify both the rightsholder and the specific common table")
    require(all(normalize(quote) in text for quote in decision["scope_evidence"].values())
            and decision["compatibility_basis"].strip(), "Scope quotations or GPL compatibility basis missing")
    # Verify recipient access to the independent source component only after
    # verifying the primary rights instrument and scope record.
    table = folder / "common-table"
    download(grant["table_url"], TABLE_SHA, table)
    check_table(table.read_bytes())


def verify_sources(source, entry, tested):
    require(same_review(source, entry["source"], tested), "Source differs from independent approval")
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        verify_grant(source, entry["bcpack_grant"], folder)
        check_tree(source, tested, authorized=True)
        for name, url_key in ((DEPENDENCIES, "dependency_sources_url"), (NOTICES, "notices_url")):
            path = folder / name
            download_reviewed(entry, name, url_key, path)
            if name == NOTICES:
                require(path.read_text(encoding="utf-8-sig").strip(), "Empty third-party notices")
                with path.open("rb") as stream:
                    scan_table(stream)
            else:
                check_sources(path)
        # Hash the pre-approval archive to avoid a self-referential digest of
        # approved.json. Scan both Git archives, including the actual tag tree.
        for sha in dict.fromkeys([entry["source"], tested]):
            path = folder / PROJECT
            with path.open("wb") as output:
                subprocess.run(["git", "-C", source, "-c", "core.autocrlf=false", "-c", "tar.umask=0022",
                                "archive", "--format=tar", sha], stdout=output, check=True)
            if sha == entry["source"]:
                require(digest(path) == entry["files"][PROJECT], "Unexpected reviewed Git source archive")
            check_sources(path)


def probe(exe, source):
    raw = (source / TABLE_PATH).read_bytes()
    check_table(raw)
    check_tree(source, git(source, "rev-parse", "HEAD").decode().strip(), authorized=True)
    with exe.open("rb") as inp:
        tail = b""
        found = False
        while chunk := inp.read(4 << 20):
            joined = tail + chunk
            if raw in joined:
                found = True
                break
            tail = joined[-(len(raw) - 1):]
    require(found, "Approved common-table bytes missing from the shipping executable")
    # The pinned upstream test asserts the BC1–BC7 case count is exactly
    # 1,076 and checks each output against independently established goldens.
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith("DARNER_")}
    env["CARGO_TARGET_DIR"] = str(exe.parents[2])
    result = subprocess.check_output(["cargo", "test", "--target", "x86_64-pc-windows-msvc", "--locked",
                                      "-p", "darner-formats", "--lib", GOLDEN, "--", "--exact"],
                                     cwd=source, env=env, encoding="utf-8", timeout=1200)
    require(re.search(r"^test " + re.escape(GOLDEN) + r" \.\.\. ok$", result, re.M)
            and re.search(r"^test result: ok\. 1 passed; 0 failed; 0 ignored;", result, re.M),
            "The native upstream 1076-case regression did not run successfully")


def tag_state(repo, tag, sha):
    refs = api(repo, f"git/matching-refs/tags/{tag}")
    for ref in refs:
        if ref["ref"] == "refs/tags/" + tag:
            require(ref["object"]["type"] == "commit" and ref["object"]["sha"] == sha,
                    "Existing tag does not point directly to the approved commit")
            return True
    return False


def publish(repo, tag, tested, entry, run_id, exe, notes, expected):
    require(digest(exe) == expected and exe.name == EXE, "Unexpected executable before upload")

    def gh(*cmd):
        return subprocess.check_output(["gh", "release", *cmd, "--repo", repo], encoding="utf-8")

    if not tag_state(repo, tag, tested):
        subprocess.run(["gh", "api", "--method", "POST", f"repos/{repo}/git/refs", "-f",
                        "ref=refs/tags/" + tag, "-f", "sha=" + tested], check=True)
    require(tag_state(repo, tag, tested), "Tag disappeared")
    rows = subprocess.check_output(["gh", "api", f"repos/{repo}/releases?per_page=100", "--paginate",
                                    "--jq", ".[] | .tag_name"], text=True).splitlines()
    if tag not in rows:
        gh("create", tag, "--draft", "--verify-tag", "--title", tag, "--notes-file", notes)
    state = json.loads(gh("view", tag, "--json", "name,author,body,assets,isDraft"))
    require(state["name"] == tag and state["author"]["login"] == "github-actions[bot]",
            "Existing release has a different title or publisher")
    names = [a["name"] for a in state["assets"]]
    require(names in ([], [EXE]), "Existing release has unexpected assets")
    wanted = expected
    if state["body"].replace("\r\n", "\n").strip() != notes.read_text(encoding="utf-8").strip():
        # Another native build of these sources may legitimately have a different
        # PE timestamp. Resume only our own recorded, previously probed bytes.
        body = state["body"].replace("\r\n", "\n")
        match = re.search(r"SHA-256 of `darner\.exe`: `([a-f0-9]{64})`", body)
        prior = re.search(r"\[Native publication check\]\(https://github\.com/" + re.escape(repo)
                          + r"/actions/runs/(\d+)\)", body)
        require(match and prior, "Existing release lacks original executable verification")
        prior_id = int(prior[1])
        original = release_notes(repo, tag, tested, entry, run_id, match[1], prior_id)
        require(body.strip() == original.strip(), "Existing release metadata differs from approval")
        prior_run = api(repo, f"actions/runs/{prior_id}")
        require(prior_run["head_repository"]["full_name"] == repo and prior_run["head_sha"] == tested
                and prior_run["event"] == "workflow_run" and prior_run["path"] == ".github/workflows/promote-release.yml",
                "Unrelated prior publication run")
        jobs = api(repo, f"actions/runs/{prior_id}/jobs?per_page=100")
        require(any(step["name"] == "Check the canonical table in the EXE and run the upstream BC1 through BC7 goldens"
                    and step["conclusion"] == "success" for job in jobs["jobs"] for step in job["steps"]),
                "Prior executable did not complete the standalone oracle")
        if names:
            wanted = match[1]
        else:
            require(state["isDraft"], "Incomplete published release")
            gh("edit", tag, "--notes-file", notes)
    if not names:
        require(state["isDraft"], "Incomplete published release")
        gh("upload", tag, exe)
    with tempfile.TemporaryDirectory() as tmp:
        gh("download", tag, "--pattern", EXE, "--dir", tmp)
        require(digest(Path(tmp) / EXE) == wanted, "Uploaded executable differs")
    require(tag_state(repo, tag, tested), "Tag changed during publication")
    if state["isDraft"]:
        require(api(repo, "git/ref/heads/main")["object"]["sha"] == tested, "Main changed before publication")
        gh("edit", tag, "--draft=false", "--latest=true")
    state = json.loads(gh("view", tag, "--json", "isDraft,assets,url"))
    require(not state["isDraft"] and [a["name"] for a in state["assets"]] == [EXE], "Invalid published assets")
    print(state["url"])


def manifests(folder):
    return {name: json.loads((folder / (name + ".json")).read_text(encoding="utf-8-sig")) for name in STAGES}


def release_notes(repo, tag, tested, entry, run_id, actual, build_id):
    return (f"{entry['changes'].strip()}\n\nWindows x64 Release · {tag} · source `{tested}`\n\n"
            f"SHA-256 of `darner.exe`: `{actual}`\n\n"
            f"[Corresponding project source](https://github.com/{repo}/archive/{tested}.tar.gz) · "
            f"[Dependency sources]({entry['dependency_sources_url']}) · [Third-party notices]({entry['notices_url']})\n\n"
            f"Reviewed project source archive (Git tar of `{entry['source']}`): `{entry['files'][PROJECT]}`\n\n"
            f"Dependency source SHA-256: `{entry['files'][DEPENDENCIES]}` · "
            f"Notice SHA-256: `{entry['files'][NOTICES]}`\n\n"
            f"[Upstream BCPack table for this source]({entry['bcpack_grant']['table_url']}) · SHA-256 `{TABLE_SHA}`\n\n"
            f"[Table grant]({entry['bcpack_grant']['grant_url']}) · [Scope and authority review]({entry['bcpack_grant']['authority_review_url']}) · "
            f"[Distribution review]({entry['review']}) · "
            f"[Native CI](https://github.com/{repo}/actions/runs/{run_id}) · "
            f"[Native publication check](https://github.com/{repo}/actions/runs/{build_id})\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("select", "verify", "probe", "publish"))
    parser.add_argument("--source", type=Path, default=Path("source"))
    parser.add_argument("--policy", type=Path, default=Path("driver") / POLICY)
    parser.add_argument("--ci-manifests", type=Path, default=Path("ci"))
    args = parser.parse_args()
    tested = os.environ["VERIFIED_SHA"]
    repo = os.environ["GITHUB_REPOSITORY"]
    run_id = int(os.environ["NATIVE_RUN_ID"])
    policy = json.loads(args.policy.read_text(encoding="utf-8"))
    tag = select(args.source, policy, tested)
    if args.mode == "select":
        output = {"eligible": str(bool(tag)).lower()}
        if tag:
            entry = approved(policy, tag)
            result = api(repo, f"actions/runs/{run_id}/artifacts?name=verification-current-{tested}&per_page=100")
            matches = [a["id"] for a in result["artifacts"] if a["name"] == "verification-current-" + tested and not a["expired"]]
            require(len(matches) == 1, "Ambiguous or missing native verification artifact")
            check_ci(repo, tested, run_id, matches[0])
            output.update(tag=tag, approval=fingerprint(entry), manifest_id=matches[0])
        if not tag:
            print("No independently approved release matches this native build.")
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as stream:
            for k, v in output.items():
                print(f"{k}={v}", file=stream)
        return
    require(tag and tag == os.environ["TAG"], "Independent approval is absent")
    e = approved(policy, tag)
    require(fingerprint(e) == os.environ["VERIFIED_APPROVAL"], "Approval changed since verification")
    if args.mode == "verify":
        check_ci(repo, tested, run_id, int(os.environ["MANIFEST_ID"]))
        native = check_manifests(manifests(args.ci_manifests), repo, tested, run_id, tested)
        verify_sources(args.source, e, tested)
        print("Prior green CI executable digest:", native)
        return
    temp = Path(os.environ["RUNNER_TEMP"])
    exe = temp / "darner-target/x86_64-pc-windows-msvc/release/darner.exe"
    native = check_manifests(manifests(temp / "darner-evidence"), repo, tested,
                             os.environ["GITHUB_RUN_ID"], os.environ["GITHUB_SHA"])
    require(digest(exe) == native and e.get("expected_exe_sha256", native) == native, "Unexpected native build digest")
    if args.mode == "probe":
        with tempfile.TemporaryDirectory() as work:
            dep_tar = Path(work) / DEPENDENCIES
            download_reviewed(e, DEPENDENCIES, "dependency_sources_url", dep_tar)
            # Reconcile the archive and the notices with the actual target's
            # Cargo.lock, Rust toolchain and SDK provenance after native compilation.
            verifier = (args.source / "release/compliance/verify-sources.py").resolve()
            subprocess.run([sys.executable, verifier, "--check", "--source-tar", dep_tar], cwd=args.source, check=True)
        notices = args.source / "release/compliance/THIRD-PARTY-NOTICES.txt"
        require(digest(notices) == e["files"][NOTICES], "Embedded notice source differs from approved download")
        probe(exe, args.source)
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
            print("sha256=" + native, file=f)
        return
    require(native == os.environ["PROBED_SHA256"], "Digest differs from the tested production EXE")
    with tempfile.TemporaryDirectory() as work:
        verify_grant(args.source, e["bcpack_grant"], Path(work))
    require(api(repo, "git/ref/heads/main")["object"]["sha"] == tested,
            "A newer main superseded this publication")
    notes = temp / "darner-release-notes.md"
    notes.write_text(release_notes(repo, tag, tested, e, run_id, native, os.environ["GITHUB_RUN_ID"]), encoding="utf-8", newline="\n")
    publish(repo, tag, tested, e, run_id, exe, notes, native)


if __name__ == "__main__":
    main()
