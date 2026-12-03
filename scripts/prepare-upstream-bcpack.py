"""Stage the frozen upstream compiler input using existing local sources only."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

FROZEN = "962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc"
RELATIVE = "crates/darner-formats/src/bcpack-tables.bin"
OID = "1e548501764588b06e2ed47aa7fed263cd797f3b"
SHA256 = "1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b"
SIZE = 77982


def git(repo, *args):
    env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_TERMINAL_PROMPT="0",
               GIT_NO_REPLACE_OBJECTS="1", GIT_ALLOW_PROTOCOL="")
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, env=env)


def checked(data):
    oid = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
    if len(data) != SIZE or hashlib.sha256(data).hexdigest() != SHA256 or oid != OID:
        raise ValueError("original compiler input failed its length, SHA-256 or Git OID check")
    return data


def read_checked(path):
    if not path.is_file():
        raise ValueError("local compiler input is missing")
    with path.open("rb") as stream:
        return checked(stream.read(SIZE + 1))


def prepare(repo, source_checkout=None):
    repo = repo.resolve(strict=True)
    top = git(repo, "rev-parse", "--show-toplevel")
    if top.returncode or Path(os.fsdecode(top.stdout).strip()).resolve() != repo:
        raise ValueError("--repo must be the root of the destination Git checkout")
    indexed = git(repo, "ls-files", "-z", "--", RELATIVE)
    if indexed.returncode or indexed.stdout:
        raise ValueError("destination compiler input must be absent from the Git index")
    if git(repo, "check-ignore", "-q", "--", RELATIVE).returncode:
        raise ValueError("destination compiler input must be gitignored")
    target = repo / RELATIVE
    if target.resolve() != target:
        raise ValueError("destination compiler input must be inside the checkout without redirection")
    if source_checkout:
        payload = read_checked(source_checkout / RELATIVE)
        mode = "local-checkout"
    else:
        if git(repo, "merge-base", "--is-ancestor", FROZEN, "HEAD").returncode:
            raise ValueError("frozen ancestor unavailable; use the authorized local --source-checkout")
        rev = f"{FROZEN}:{RELATIVE}"
        identity = git(repo, "rev-parse", "--verify", rev)
        if identity.returncode or identity.stdout.strip() != OID.encode():
            raise ValueError("frozen ancestor does not contain the expected blob")
        size = git(repo, "cat-file", "-s", OID)
        if size.returncode or size.stdout.strip() != str(SIZE).encode():
            raise ValueError("the complete compiler input must already exist locally")
        blob = git(repo, "cat-file", "blob", OID)
        if blob.returncode:
            raise ValueError("cannot read frozen compiler input from the local object store")
        payload = checked(blob.stdout)
        mode = "frozen-ancestor"
    if target.exists():
        read_checked(target)
    else:
        # Publish a complete file atomically. Never replace an operator's different input.
        with tempfile.NamedTemporaryFile(dir=target.parent, prefix=".bcpack-", suffix=".bin",
                                         delete=False) as temp:
            path = Path(temp.name)
        try:
            path.write_bytes(payload)
            try:
                if os.name == "nt":
                    path.rename(target)  # Windows rejects an existing destination.
                else:
                    os.link(path, target)
            except FileExistsError:
                read_checked(target)
        finally:
            path.unlink(missing_ok=True)
    print(f"source={mode} bytes={SIZE} sha256={SHA256} git_blob={OID}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path)
    parser.add_argument("--source-checkout", type=Path, help="authorized local upstream source tree")
    args = parser.parse_args()
    try:
        prepare(args.repo, args.source_checkout)
    except (OSError, ValueError) as error:
        # Do not print the bytes, command output or user-specific local paths.
        parser.exit(1, (str(error) if isinstance(error, ValueError) else "local filesystem/git error") + "\n")
