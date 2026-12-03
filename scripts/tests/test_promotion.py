"""Exercise the single-EXE publisher against a synthetic source and GitHub API."""
import hashlib
import io
import json
import os
import runpy
import subprocess
import sys
import tarfile
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest.mock import patch


V = runpy.run_path(str(Path(__file__).resolve().parents[1] / "verify-promotion.py"))
G = V["main"].__globals__
REPO = "example/darner"
TAG = "v1.0.0"


class Promotion(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.src = self.root / "src"
        self.src.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "fixture@example.invalid")
        for name in ("LICENSE", "CREDITS.md", "Cargo.lock"):
            (self.src / name).write_text("Synthetic fixture.\n")
        for path in (*V["UPSTREAM_PATHS"], "docs/asset-policy.md", "docs/bcpack-third-party.md"):
            path = self.src / path
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"fixture source or existing notice")
        self.table = b"synthetic reference table"
        table_path = self.src / V["TABLE_PATH"]
        table_path.write_bytes(self.table)
        self.git("add", ".")
        self.git("commit", "-qm", "original upstream")
        frozen = self.git("rev-parse", "HEAD")
        oid = self.git("rev-parse", "HEAD:" + V["TABLE_PATH"])
        self.table_sha = hashlib.sha256(self.table).hexdigest()
        constants = patch.dict(G, FROZEN=frozen, TABLE_SHA=self.table_sha, TABLE_SIZE=len(self.table), TABLE_BLOB=oid.encode())
        constants.start()
        self.addCleanup(constants.stop)
        self.git("rm", "-q", V["TABLE_PATH"])
        self.git("commit", "-qm", "already reviewed")
        self.anchor = self.git("rev-parse", "HEAD")
        with tarfile.open(self.root / V["DEPENDENCIES"], "w:gz") as t:
            f = tarfile.TarInfo("crate/src/lib.rs")
            f.size = 1
            t.addfile(f, io.BytesIO(b"x"))
        (self.root / V["NOTICES"]).write_text("test license\n")
        (self.root / V["PROJECT"]).write_bytes(subprocess.check_output([
            "git", "-C", self.src, "-c", "core.autocrlf=false", "-c", "tar.umask=0022", "archive",
            "--format=tar", self.anchor]))
        hashes = {name: V["digest"](self.root / name) for name in (V["DEPENDENCIES"], V["NOTICES"], V["PROJECT"])}
        texts = {"windows_executable":"Redistribute inside the standalone executable.",
                 "corresponding_source":"Redistribute in corresponding source.",
                 "gpl_3_or_later_compatible":"You may modify and redistribute under GPL-3.0-or-later."}
        grant_text = "Synthetic Fixture Owner grants rights for bcpack-tables.bin. " + " ".join(texts.values())
        grant_url = "https://example.org/original-instrument"
        authority = dict(rightsholder="Synthetic Fixture Owner", table_git_blob=oid, table_sha256=self.table_sha,
                         grant_url=grant_url, grant_sha256=hashlib.sha256(grant_text.encode()).hexdigest(),
                         decision="approved", reviewer="Independent synthetic reviewer", table_path=V["TABLE_PATH"],
                         authority_basis="Synthetic chain of title", compatibility_basis="Express synthetic permission",
                         scope_evidence=texts)
        approval_data = json.dumps(authority).encode()
        self.downloads = {grant_url:grant_text.encode(),"https://example.org/decision":approval_data,
                          "https://example.org/table":self.table}
        grant = {k: authority[k] for k in ("rightsholder","table_git_blob","table_sha256","grant_url","grant_sha256")}
        grant.update(authority_review_url="https://example.org/decision",table_url="https://example.org/table",
                     authority_review_sha256=hashlib.sha256(approval_data).hexdigest())
        self.entry = dict(source=self.anchor, review="https://example.org/distribution", changes="Fix tests",
                          dependency_sources_url="https://example.org/deps", notices_url="https://example.org/notices",
                          files=hashes, bcpack_grant=grant)
        self.downloads[self.entry["dependency_sources_url"]] = (self.root / V["DEPENDENCIES"]).read_bytes()
        self.downloads[self.entry["notices_url"]] = (self.root / V["NOTICES"]).read_bytes()
        # Commit the policy AFTER the review anchor. No hash points to its own commit.
        policy = self.src / V["POLICY"]
        policy.parent.mkdir()
        policy.write_text(json.dumps({TAG: self.entry}))
        self.git("add", ".")
        self.git("commit", "-qm", "maintainer approval only")
        self.tested = self.git("rev-parse", "HEAD")
        self.exe = self.root / V["EXE"]
        self.exe.write_bytes(b"synthetic executable bytes" + self.table)
        self.sha = V["digest"](self.exe)
        self.ci = dict(id=123, head_repository=dict(full_name=REPO), head_sha=self.tested, head_branch="main",
                       path=".github/workflows/windows.yml", event="push", status="completed", conclusion="success")
        self.artifact = dict(id=456, workflow_run=dict(id=123, head_sha=self.tested), expired=False,
                             name="verification-current-" + self.tested)
        self.reports = {n: dict(stage=n, role="current", sha=self.tested,
                                checks=[dict(name=n, status="passed", exitCode=0)]) for n in V["STAGES"]}
        self.reports["Source"].update(repository=REPO, driverSha=self.tested, runId=123, target="x86_64-pc-windows-msvc")
        self.reports["Release"].update(bytes=17, sha256=self.sha,
                                      checks=[dict(name=n, status="passed", exitCode=0) for n in ("build","version","help")])

    def git(self, *args):
        return subprocess.check_output(["git", "-C", self.src, *args], text=True).strip()

    def test_complete_read_only_promotion(self):
        e = V["approved"]({TAG: self.entry}, TAG)
        self.assertEqual(V["select"](self.src, {TAG: e}, self.tested), TAG)
        def fetch(args, **kw):
            Path(args[-2]).write_bytes(self.downloads[args[-1]])
        real_run = subprocess.run
        with patch.object(subprocess, "run", side_effect=lambda a, **kw: fetch(a, **kw) if a[0]=="curl" else real_run(a, **kw)):
            V["verify_sources"](self.src, e, self.tested)
            with patch.dict(e["files"], {V["DEPENDENCIES"]: "f"*64}), self.assertRaisesRegex(ValueError, "Mismatched"):
                V["verify_sources"](self.src, e, self.tested)
        self.assertFalse(self.git("tag"))

    def test_policy_only_commit_can_complete_select_verify_probe_publish(self):
        # The only simulated boundaries are GitHub, the Windows process, HTTP
        # downloads and the independent oracle output. Source, patch ancestry,
        # manifests, digests, tests and all four public CLI modes remain active.
        self.git("checkout", "-q", "--detach", self.anchor)
        compliance = self.src / "release/compliance"
        compliance.mkdir(parents=True)
        (compliance / V["NOTICES"]).write_bytes((self.root / V["NOTICES"]).read_bytes())
        (compliance / "verify-sources.py").write_text(
            "import sys,tarfile\nassert sys.argv[1:3] == ['--check','--source-tar']\n"
            "with tarfile.open(sys.argv[3]) as t: assert 'crate/src/lib.rs' in t.getnames()\n")
        self.git("add", ".")
        self.git("commit", "-qm", "reviewed source, verifier and oracle")
        anchor = self.git("rev-parse", "HEAD")
        e = self.entry
        e["source"] = anchor
        e["files"][V["PROJECT"]] = hashlib.sha256(subprocess.check_output([
            "git", "-C", self.src, "-c", "core.autocrlf=false", "-c", "tar.umask=0022", "archive",
            "--format=tar", anchor])).hexdigest()
        policy = self.src / V["POLICY"]
        policy.write_text(json.dumps({TAG: e}))
        self.git("add", ".")
        self.git("commit", "-qm", "independent release approval")
        sha = self.git("rev-parse", "HEAD")
        self.ci["head_sha"] = self.artifact["workflow_run"]["head_sha"] = sha
        self.artifact["name"] = "verification-current-" + sha
        self.reports["Source"]["driverSha"] = sha
        for r in self.reports.values():
            r["sha"] = sha
        for d in ("ci", "darner-evidence"):
            folder = self.root / d
            folder.mkdir()
            self.reports["Source"]["runId"] = 123 if d == "ci" else 777
            for name, r in self.reports.items():
                (folder / (name + ".json")).write_text(json.dumps(r))
        exe = self.root / "darner-target/x86_64-pc-windows-msvc/release/darner.exe"
        exe.parent.mkdir(parents=True)
        exe.write_bytes(self.exe.read_bytes())
        outputs = self.root / "out"
        env = dict(GITHUB_OUTPUT=str(outputs),VERIFIED_SHA=sha,GITHUB_SHA=sha,GITHUB_RUN_ID="777",
                   NATIVE_RUN_ID="123",GITHUB_REPOSITORY=REPO,RUNNER_TEMP=str(self.root))
        def api(repo, path):
            if "artifacts?" in path:
                return {"artifacts":[self.artifact]}
            if "artifacts/" in path:
                return self.artifact
            if path.startswith("actions/runs/"):
                return self.ci
            self.assertEqual(path, "git/ref/heads/main")
            return {"object":{"sha":sha}}
        real_run, real_output = subprocess.run, subprocess.check_output
        def cmd(args, **kw):
            if args[0] == "curl":
                Path(args[-2]).write_bytes(self.downloads[args[-1]])
            else:
                return real_run(args, **kw)
        def output(args, **kw):
            if args[0] == "cargo":
                self.assertIn("--exact", args)
                return "test " + V["GOLDEN"] + " ... ok\ntest result: ok. 1 passed; 0 failed; 0 ignored; 31 filtered out."
            return real_output(args, **kw)
        with (patch.dict(os.environ,env), patch.dict(G,api=api),
              patch.object(subprocess,"run",cmd), patch.object(subprocess,"check_output",output),
              patch.dict(G,publish=lambda repo,tag,tested,entry,run,asset,notes,h: sent.append((tag,tested,asset.name,h)))):
            sent = []
            for mode in ("select","verify","probe","publish"):
                if mode == "probe":
                    (self.src / V["TABLE_PATH"]).write_bytes(self.table)  # untracked overlay
                outputs.write_text("")
                args = ["verify-promotion.py",mode,"--source",str(self.src),"--policy",str(policy),
                        "--ci-manifests",str(self.root/"ci")]
                with patch("sys.argv", args):
                    V["main"]()
                fields=dict(line.split("=",1) for line in outputs.read_text().splitlines())
                if mode == "select":
                    self.assertEqual(fields["eligible"],"true")
                    os.environ.update(TAG=fields["tag"],VERIFIED_APPROVAL=fields["approval"],MANIFEST_ID=fields["manifest_id"])
                elif mode == "probe":
                    os.environ["PROBED_SHA256"]=fields["sha256"]
            self.assertEqual(sent, [(TAG,sha,"darner.exe",self.sha)])

    def test_publish_recheck_detects_revoked_or_changed_approval(self):
        self.assertIsNone(V["select"](self.src, {}, self.tested))
        old = V["fingerprint"](self.entry)
        with patch.dict(self.entry, changes="new"):
            self.assertNotEqual(old, V["fingerprint"](self.entry))
        (self.src / "Cargo.lock").write_text("new hidden dependency")
        self.git("commit", "-qam", "source changed after review")
        self.assertIsNone(V["select"](self.src, {TAG:self.entry}, self.git("rev-parse","HEAD")))

    def test_wrong_windows_provenance_and_staged_hash(self):
        with patch.dict(G, api=lambda repo, path: self.artifact if "artifacts" in path else self.ci):
            V["check_ci"](REPO, self.tested, 123, 456)
            for obj, k, bad in [(self.ci, "conclusion","failure"), (self.ci,"path","other.yml"),
                                 (self.ci,"head_sha","0"*40), (self.artifact,"id",5), (self.artifact,"expired",True)]:
                with self.subTest(k=k), patch.dict(obj,{k:bad}), self.assertRaises(ValueError):
                    V["check_ci"](REPO, self.tested, 123, 456)
        check = lambda: V["check_manifests"](self.reports,REPO,self.tested,123,self.tested)
        self.assertEqual(check(),self.sha)
        for obj, changes in [(self.reports["Source"],dict(driverSha="0"*40)),(self.reports["Format"],dict(checks=[])),
                             (self.reports["Core"]["checks"][0],dict(status="paused")),
                             (self.reports["Release"],dict(sha256="not a hash"))]:
            with patch.dict(obj,changes), self.assertRaises(ValueError):
                check()

    def test_failed_approval_tree_and_embedded_bytes(self):
        with self.assertRaisesRegex(ValueError,"No reviewed approval"):
            V["approved"]({},TAG)
        data = bytes(range(150))
        probe = lambda contents: V["contains_common_table"](contents,len(data),zlib.adler32(data[:32]),hashlib.sha256(data).hexdigest())
        self.assertTrue(probe(b"unaligned"+data))
        self.assertFalse(probe(data[:-1]+b"X"))
        (self.src/"renamed.bin").write_bytes(data)
        self.git("add",".")
        self.git("commit","-qm","restricted")
        with patch.dict(G,TABLE_BLOB=self.git("rev-parse","HEAD:renamed.bin").encode()), self.assertRaisesRegex(ValueError,"Restricted BCPack"):
            V["check_tree"](self.src,self.git("rev-parse","HEAD"))

    def test_authorized_source_may_include_only_original_table_and_decoder(self):
        original = G["FROZEN"]
        with self.assertRaisesRegex(ValueError, "without grant"):
            V["check_tree"](self.src,original)
        V["check_tree"](self.src,original,authorized=True)
        path = self.src / V["UPSTREAM_PATHS"][0]
        path.write_text("another decoder")
        self.git("commit","-qam","changed decoder")
        with self.assertRaisesRegex(ValueError,"Different upstream implementation"):
            V["check_tree"](self.src,self.git("rev-parse","HEAD"),authorized=True)
        self.git("checkout","-q","--detach",original)
        self.git("mv",V["TABLE_PATH"],"concealed.bin")
        self.git("commit","-qm","moved table")
        with self.assertRaisesRegex(ValueError,"unexpected path"):
            V["check_tree"](self.src,self.git("rev-parse","HEAD"),authorized=True)

    def test_upstream_format_oracle_and_presence_in_the_exact_executable(self):
        table = self.src / V["TABLE_PATH"]
        table.write_bytes(self.table)
        real = subprocess.check_output
        def runner(args, **kwargs):
            if args[0] == "cargo":
                self.assertEqual(args[-4:], ["--lib",V["GOLDEN"],"--","--exact"])
                self.assertFalse(any(k.startswith("DARNER_") for k in kwargs["env"]))
                return response
            return real(args, **kwargs)
        response = "test " + V["GOLDEN"] + " ... ok\ntest result: ok. 1 passed; 0 failed; 0 ignored;"
        with patch.dict(os.environ,DARNER_BCPACK_TABLES="foreign"), patch.object(subprocess,"check_output",runner):
            V["probe"](self.exe,self.src)
            response = "test result: ok. 0 passed; 0 failed; 0 ignored;"
            with self.assertRaisesRegex(ValueError,"did not run"):
                V["probe"](self.exe,self.src)
            self.exe.write_bytes(b"external-only build")
            with self.assertRaisesRegex(ValueError,"missing from the shipping executable"):
                V["probe"](self.exe,self.src)
            table.write_bytes(self.table[:-1])
            with self.assertRaisesRegex(ValueError,"exact upstream"):
                V["probe"](self.exe,self.src)

    def test_project_gpl_or_policy_does_not_supply_a_table_grant(self):
        g = self.entry["bcpack_grant"]
        real_run = subprocess.run
        def fetch(args, **kwargs):
            if args[0] != "curl":
                return real_run(args, **kwargs)
            Path(args[-2]).write_bytes(self.downloads[args[-1]])
        with patch.object(subprocess,"run",side_effect=fetch):
            for grant in [b"Synthetic fixture.\n", b"fixture source or existing notice"]:
                with patch.dict(self.downloads,{g["grant_url"]:grant}), patch.dict(g,grant_sha256=hashlib.sha256(grant).hexdigest()):
                    with self.assertRaisesRegex(ValueError,"not a table grant"):
                        V["verify_grant"](self.src,g,self.root)
            review_url = g["authority_review_url"]
            for bad in [dict(rightsholder="another holder"), dict(scope_evidence={"windows_executable":"binary only"}),
                        dict(scope_evidence={k:"This scope is absent from the instrument" for k in V["SCOPES"]})]:
                replacement = json.dumps({**json.loads(self.downloads[review_url]), **bad}).encode()
                with patch.dict(self.downloads,{review_url:replacement}), patch.dict(g,authority_review_sha256=hashlib.sha256(replacement).hexdigest()):
                    with self.assertRaises(ValueError):
                        V["verify_grant"](self.src,g,self.root)

    def test_retry_after_tag_creation_and_refuse_existing_releases(self):
        notes = self.root / "release.md"
        notes.write_text(V["release_notes"](REPO,TAG,self.tested,self.entry,123,self.sha,4567))
        refs, state = [], {}
        payload = {}
        calls = []
        def api(repo,path):
            if path.endswith(TAG):
                return refs
            if path == "git/ref/heads/main":
                return {"object": {"sha": self.tested}}
            if path.endswith("/jobs?per_page=100"):
                return {"jobs": [{"steps": [{"name": "Check the canonical table in the EXE and run the upstream BC1 through BC7 goldens",
                                             "conclusion": "success"}]}]}
            return {"head_repository": {"full_name": repo}, "head_sha": self.tested, "event": "workflow_run",
                    "path": ".github/workflows/promote-release.yml"}
        def write(cmd,**kw):
            self.assertEqual(cmd[:4],["gh","api","--method","POST"])
            self.assertFalse(refs)
            refs.append(dict(ref="refs/tags/"+TAG,object=dict(type="commit",sha=self.tested)))
        def get(cmd,**kw):
            if cmd[1]=="api":
                return TAG if state else ""
            self.assertEqual(cmd[1],"release")
            action = cmd[2]
            calls.append(action)
            if action=="create":
                self.assertIn("--draft",cmd)
                self.assertIn("--verify-tag",cmd)
                state.update(name=TAG,author=dict(login="github-actions[bot]"),isDraft=True,body=notes.read_text(),url="fake-url")
            elif action=="view":
                return json.dumps({**state,"assets":[{"name":n} for n in payload]})
            elif action=="upload":
                self.assertEqual(cmd[4],self.exe)
                self.assertNotIn("--clobber",cmd)
                payload[V["EXE"]]=self.exe.read_bytes()
            elif action=="download":
                self.assertEqual(cmd[cmd.index("--pattern")+1],V["EXE"])
                if calls.count("download")==1:
                    raise OSError("temporary network failure")
                (Path(cmd[cmd.index("--dir")+1])/V["EXE"]).write_bytes(payload[V["EXE"]])
            elif action=="edit":
                self.assertIn("--latest=true",cmd)
                state["isDraft"]=False
            else:
                self.fail(action)
            return ""
        def send():
            V["publish"](REPO,TAG,self.tested,self.entry,123,self.exe,notes,self.sha)
        with patch.dict(G,api=api), patch.object(subprocess,"run",write), patch.object(subprocess,"check_output",get):
            with self.assertRaises(OSError):
                send()
            self.assertTrue(state["isDraft"])
            send()
            send()
            self.assertFalse(state["isDraft"])
            self.assertEqual(calls.count("upload"),1)
            self.assertEqual(calls.count("edit"),1)
            # A new native PE may contain a different link timestamp. A retry
            # keeps the already verified uploaded bytes and tag.
            self.exe.write_bytes(b"a later native build of the same source")
            self.sha=V["digest"](self.exe)
            notes.write_text(V["release_notes"](REPO,TAG,self.tested,self.entry,123,self.sha,777))
            send()
            self.assertEqual(calls.count("upload"),1)
            self.assertEqual(payload[V["EXE"]], b"synthetic executable bytes" + self.table)
            payload["other.zip"]=b"extra"
            with self.assertRaisesRegex(ValueError,"unexpected assets"):
                send()
            payload.pop("other.zip")
            refs[0]["object"]["sha"]="0"*40
            with self.assertRaisesRegex(ValueError,"approved commit"):
                send()


if __name__ == "__main__":
    unittest.main()
