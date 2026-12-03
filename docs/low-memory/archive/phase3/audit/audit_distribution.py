"""Inventory a known table in local copies of published refs, bundles and Actions ZIPs.

This read-only audit needs a lawful full source checkout containing the original
blob. Only object identities, file names, counts and digests enter the report.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
from zipfile import ZipFile

TABLE = '1e548501764588b06e2ed47aa7fed263cd797f3b'
DIGEST = '1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b'
MAX = 256 * 1024 * 1024


def git(repo, *args, data=None, env=None):
    return subprocess.check_output(['git', '-C', repo, *args], input=data, env=env)


class Audit:
    def __init__(self, repo):
        self.repo = repo
        self.table = git(repo, 'cat-file', 'blob', TABLE)
        if hashlib.sha256(self.table).hexdigest() != DIGEST:
            raise ValueError('Unexpected reference table digest')
        self.objects = Path(git(repo, 'rev-parse', '--path-format=absolute', '--git-path', 'objects').decode().strip())
        self.blobs = {}
        self.archives = {}

    def inspect(self, data, name, depth=0):
        if depth > 6 or len(data) > MAX:
            raise ValueError(f'Archive limit reached: {name}')
        hit = self.table in data
        if data.startswith(b'PK\x03\x04'):
            with ZipFile(io.BytesIO(data)) as z:
                if sum(x.file_size for x in z.infolist()) > MAX:
                    raise ValueError('Oversized archive')
                names = z.namelist()
                if len(set(names)) != len(names):
                    raise ValueError('Duplicate ZIP member')
                for item in z.infolist():
                    if not item.is_dir():
                        hit |= self.inspect(z.read(item), name + '!' + item.filename, depth + 1)
                self.archives[name] = dict(kind='zip', members=len(names), exact_bytes=hit)
        elif data.startswith((b'# v2 git bundle\n', b'# v3 git bundle\n')):
            head, pack = data.split(b'\n\n', 1)
            if pack[:4] != b'PACK':
                raise ValueError('Invalid Git bundle')
            count = struct.unpack('>I', pack[8:12])[0]
            with tempfile.TemporaryDirectory() as tmp:
                git(tmp, 'init', '--bare', '--quiet')
                env = dict(os.environ, GIT_ALTERNATE_OBJECT_DIRECTORIES=str(self.objects))
                git(tmp, 'index-pack', '--stdin', '--fix-thin', data=pack, env=env)
                idx, = Path(tmp, 'objects', 'pack').glob('*.idx')
                rows = git(tmp, 'verify-pack', '-v', str(idx), env=env).splitlines()
                # fix-thin appends missing bases; count only objects carried on the wire.
                contents = [row.split() for row in rows if len(row.split()) >= 5 and row.split()[1] in (b'blob', b'tree', b'commit', b'tag') and int(row.split()[4]) < len(pack) - 20]
                if len(contents) != count:
                    raise ValueError('Transmitted object count mismatch')
                for oid, typ, *_ in contents:
                    if typ == b'blob':
                        hit |= self.inspect(git(tmp, 'cat-file', 'blob', oid, env=env), name + '!' + oid.decode(), depth + 1)
            prerequisites = [x.split()[0][1:].decode() for x in head.splitlines() if x.startswith(b'-')]
            self.archives[name] = dict(kind='bundle', transmitted_objects=count, prerequisites=prerequisites, exact_bytes=hit)
        return hit

    def refs(self, rows):
        refs = []
        for line in rows:
            sha, ref = line.split()
            commit = git(self.repo, 'rev-parse', sha + '^{commit}').decode().strip()
            listed = git(self.repo, 'rev-list', '--objects', commit).splitlines()
            history = {x.split(b' ', 1)[0].decode() for x in listed}
            new = [x for x in listed if x.split(b' ', 1)[0].decode() not in self.blobs]
            if new:
                oid_bytes = b'\n'.join(x.split(b' ', 1)[0] for x in new) + b'\n'
                types = git(self.repo, 'cat-file', '--batch-check=%(objecttype)', data=oid_bytes).splitlines()
                for entry, typ in zip(new, types, strict=True):
                    oid, _, label = entry.partition(b' ')
                    found = typ == b'blob' and self.inspect(git(self.repo, 'cat-file', 'blob', oid), 'git:' + oid.decode() + ':' + label.decode(errors='replace'))
                    self.blobs[oid.decode()] = found
            paths = []
            for entry in git(self.repo, 'ls-tree', '-rz', commit).split(b'\0'):
                if entry:
                    meta, path = entry.split(b'\t', 1)
                    if self.blobs.get(meta.split()[2].decode()):
                        paths.append(path.decode())
            refs.append(dict(ref=ref, sha=sha, commits=int(git(self.repo, 'rev-list','--count',commit)), tip_paths=paths,
                             reachable_hits=sorted(o for o in history if self.blobs[o])))
        return refs


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--repo', type=Path, required=True)
    p.add_argument('--refs', type=Path, required=True, help='git ls-remote --refs output')
    p.add_argument('--artifacts', type=Path, required=True, help='TSV with ID, digest and name from GitHub')
    p.add_argument('--downloads', type=Path, required=True, help='local directory with downloaded artifact ZIPs')
    p.add_argument('--local-package', action='append', type=Path, default=[])
    args = p.parse_args()
    audit = Audit(args.repo)
    refs = audit.refs(args.refs.read_text().splitlines())
    packages = {f.name: dict(sha256=hashlib.sha256(f.read_bytes()).hexdigest(), exact_bytes=audit.inspect(f.read_bytes(), 'local:' + f.name)) for f in args.local_package}
    downloads = {hashlib.sha256(f.read_bytes()).hexdigest(): f for f in args.downloads.rglob('*.zip')}
    artifacts = []
    for line in args.artifacts.read_text().splitlines():
        ident, digest, name = line.split('\t')
        sha = digest.removeprefix('sha256:')
        if sha not in downloads:
            raise ValueError(f'Missing verified download for artifact {ident}')
        data = downloads[sha].read_bytes()
        key = 'artifact:' + ident
        with ZipFile(io.BytesIO(data)) as z:
            names = sorted(z.namelist())
        artifacts.append(dict(id=int(ident), name=name, sha256=sha, files=names, exact_bytes=audit.inspect(data, key)))
    print(json.dumps(dict(known_sha256=DIGEST, refs=refs, local_packages=packages, artifacts=artifacts, archives=audit.archives), indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
