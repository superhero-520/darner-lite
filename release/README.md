# Publishing the Windows executable

A public executable release has one custom asset, `darner.exe`. GitHub adds its standard source archives. The release description identifies the tested commit, EXE SHA-256, changes, corresponding project and dependency sources, third-party notices and table grant. The publishing job marks the verified release Latest.

The approval registry is empty. There is currently no independently established right to distribute the BCPack common table with Darner-Lite. The upstream source grant covers the application and its applicable notices. The upstream asset policy and the licenses for the rANS code and separate BC2 constants do not grant redistribution of the common table. [Rights audit](../docs/low-memory/REDISTRIBUTION.md)

## Exact upstream build inputs

The production BCPack decoder, BC2 constants, DirectStorage implementation and all seven groups of golden cases must have their original Git identities from upstream commit `962e4b2e0fb94bbbd4994ca5b94e342a52ba01fc`. The release runner restores the input at `crates/darner-formats/src/bcpack-tables.bin` from the existing local upstream object. The file is 77,982 bytes, Git blob `1e548501764588b06e2ed47aa7fed263cd797f3b`, SHA-256 `1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b`.

After independent authorization, the source offer can consist of the pinned GitHub project archive, the table at a stable, public, unauthenticated, approved source URL and the complete dependency source archive. Place the table at the path above for the corresponding build. The release process downloads the public source component and verifies its bytes against both hashes. A tracked table in a reviewed project archive is permitted only at its original path and with the approved contents. Other project files, dependency sources and third-party notices retain the restricted-table checks. The resulting EXE must actually contain the verified original table. Ordinary installation requires only the shipped executable.

## Independent table permission

A maintainer with an independently verified rights decision records the primary instrument and its scope review. The gate binds them to their public URLs and SHA-256. The named rightsholder must have authority over this specific asset. The published scope review is a UTF-8 JSON document with these fields.

| Field | Required evidence |
| --- | --- |
| `decision`, `reviewer`, `authority_basis` | An affirmative `approved` decision, a named reviewer and verifiable grounds for the grantor's authority. |
| `rightsholder`, `table_path`, `table_sha256`, `table_git_blob` | The actual holder and exact asset identified above. |
| `grant_url`, `grant_sha256` | The primary, independently auditable rights instrument. |
| `scope_evidence` | Verbatim grant passages keyed by `windows_executable`, `corresponding_source` and `gpl_3_or_later_compatible`. They must support binary redistribution, redistribution in corresponding source, and permission compatible with distribution and modification under the project's GPL terms. |
| `compatibility_basis` | The reviewer's legal basis for the GPL-3.0-or-later conclusion, including conditions that must be fulfilled. |
| `transcript` | For scanned or other non-text instruments, an optional object with the public `url` and `sha256` of the reviewed UTF-8 transcript. The original instrument is still fetched and verified. |

The primary text or its reviewed transcript must identify the rightsholder and the table by name or digest and contain the quoted language. Hash and quotation matching establishes the identity of the reviewed materials. A human reviewer must verify the authenticity of the instrument, its scope, authority, conditions and continued applicability. A generic project license or an allowlist entry alone cannot qualify.

## Approval and automatic verification

In `release/approved.json`, the key is the immutable release tag. An entry pins the independently reviewed source ancestor in `source`. Only `release/approved.json` may differ between that ancestor and the tested commit. The approval commit therefore need not include its own hash. The following field names describe the entry without creating an approval.

- `review` and `changes` record the public distribution decision and the changelog.
- `dependency_sources_url` and `notices_url` identify the reviewed, freely downloadable dependency source archive and complete third-party notices. `files` supplies the respective SHA-256 under `dependency-sources.tar.gz` and `THIRD-PARTY-NOTICES.txt`, and the reviewed anchor's normalized Git tar SHA-256 under `project-source.tar`. Use `git -c core.autocrlf=false -c tar.umask=0022 archive --format=tar --output=project-source.tar <anchor>` for the latter.
- `bcpack_grant` supplies `rightsholder`, `table_git_blob`, `table_sha256`, `table_url`, `grant_url`, `grant_sha256`, `authority_review_url` and `authority_review_sha256`. The instrument and review must be distinct.
- `expected_exe_sha256` optionally pins a specific PE digest. Otherwise the release uses the digest of the exact EXE built, smoke-tested and inspected on the publishing runner.

A successful `windows.yml` run on a push to `main` triggers the publication workflow. The read-only job checks its provenance and all eight native manifests. It verifies the approval, sources and public rights evidence. A separately authorized native Windows job builds the same commit, repeats the required core, policy, Clippy, rustfmt and workspace checks, runs the executable's existing version/help smoke checks and validates corresponding dependency source members and notices against the locked build inputs.

The native release job runs the original `bcpack::goldens::independent_synthetic_goldens` test by exact name. The pinned upstream test checks 1,076 independently established BC1–BC7 output cases. It also checks guard bytes and invalid inputs. The gate verifies the exact EXE's embedded bytes separately. The release job uploads just that local EXE to a draft, downloads and checks the asset, then publishes the draft. Retries preserve existing tags and identical, previously verified assets. No release candidate binary passes through public staging artifacts. [Publisher](../.github/workflows/promote-release.yml) · [Verifier](../scripts/verify-promotion.py)
