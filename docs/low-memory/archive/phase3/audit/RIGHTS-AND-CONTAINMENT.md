# Distribution inventory and proposed containment

Snapshot on 2026-12-03 (Asia/Shanghai), before Phase 3 publication. The JSON inventory
records each advertised ref, verified artifact ID/digest, paths and object identities.
The independent RT branch and tools tag that follow this snapshot have separate checks.

## Provenance and scope

Darner imported the common format table in its first available snapshot
`02c89696893810fea749acd48695fa04a9249a84` under
`crates/victory-formats/src/bcpack-tables.bin`. In `a3c19c8` the crate became
`darner-formats`. Both paths have Git blob `1e548501764588b06e2ed47aa7fed263cd797f3b`.
The data is 77,982 bytes. Its SHA-256 is in the inventory. There is no individual
copyright or license declaration in that file. The first snapshot already recorded
the project owner's 2026-11-23 packaging exception and explicitly excluded the
table from the project's GPL. Neither the actual author, a chain of title, nor a
license granting downstream publication could be established from the available
history. Public availability and an upstream allowlist do not supply that grant.

Keep the GPL-3.0-or-later license, full original credits, XCL relicensing record and
third-party notices. Mandy cb947ea documents the GPL decoder and synthetic oracle
cases. The Xbox2Windows d049001 MIT notice covers its BC2 companion constants
and reconstruction. Microsoft silicon-rans 2f6827d covers its entropy scheduling
algorithm. None identifies a grant for this separate common table. Upstream
describes the test streams as synthetic, with lengths/hashes of independently
computed results. Keep the inputs' provenance in any source offering.

- [Upstream policy and exception](https://codefloe.com/TrustNo1/Darner/src/commit/02c89696893810fea749acd48695fa04a9249a84/docs/asset-policy.md)
- [BC2 and scheduler notices](https://github.com/superhero-520/darner-lite/blob/e01f9e8ede2af9ab919cd236242cb1a65acfa8b9/docs/bcpack-third-party.md)
- [XCL GPL-3.0-or-later declaration](https://github.com/xcl-dev/xcl/commit/06f90c1986f43698d0405eff3c2ab0af230e1ed9)

GitHub returned HTTP 451 for the predecessor VIctory-NVIDIA repository. The published
notice identifies other copyright claims; GitHub states that it lacked sufficient
information to determine a valid anti-circumvention claim. This is further reason to
review the entire emulator and corresponding source before distributing a binary.
The notice supplies no table license. No copy of the disabled repository is needed
for this audit. [GitHub notice](https://github.com/github/dmca/blob/master/2026/12/2026-12-01-take-two-2.md)

## Public exposure

Eight of eleven existing heads contained the table in the tip tree and in history.
These were main, both low-memory integrations and all five independent perf/review
branches. The phase-two review, round-one review and RT ownership experiment had
zero hits across their histories, including the two thin review bundles. There were
no advertised tags, pull refs, Release records, reported forks or Actions caches at
inspection. This says nothing about third-party clones, CDN retention or unadvertised
objects. Changing main's tip removes the table from that tip's new source snapshot;
the old refs, commit URLs and old automatic source archives remain relevant.

All twelve available pre-phase-three Actions ZIPs were downloaded and matched to
GitHub's SHA-256. Eleven contain machine-readable reports and one contains a
checksum and four-file tool ZIP. None contains the exact common table, including
nested ZIPs. The private full repository bundle **does** contain it. Keep that
bundle local. Round-one's review ZIP and two thin bundles, the old tool ZIP, and
the phase-two source delta did not carry the table bytes. Thin bundles still
require locally held prerequisite commits. An exact-byte scan cannot give legal
clearance to transformed material, arbitrary source or other dependencies.

## Restricted historical refs — approval required

1. The owner chooses temporary private visibility or keeping the repository
   public during remediation. A private switch limits new public access as soon
   as GitHub applies it. Clone, fork and cache copies need separate handling.
   Record protected branches, CI dependencies, remote object IDs and expected
   owners before changing anything. Keep authorized recovery materials offline.
2. Prepare a local mirror and an independently reviewed mapping for **each of
   the eight affected heads**, plus any new affected refs. Strip the exact object
   ID across paths and any other confirmed representations or nested packages.
   Scan all replacement trees and pack contents. Reapply attribution, licenses
   and the external provider where needed. Record old and new commit IDs and
   patch IDs. Verify that all three initially clean heads keep their original
   IDs. Review tests that intentionally refer to the old frozen commits and agree
   on a private/offline recovery path before replacing those refs.
3. Send the full proposed ref-by-ref transaction, branch protection changes,
   effects on old URLs and rollback plan to the owner. After **separate explicit
   approval**, use create-only refs and exact expected-old-SHA leases for any
   necessary replacements. Recheck the remote immediately before the transaction.
   No unconditional force push. Delete branches/tags or change visibility only if
   the owner separately approved those operations. A separate clean-history public
   tools project is also possible without moving existing refs.
4. Check pulls, releases, attached artifacts, Actions caches, source archives,
   forks, mirrors and default-branch settings again. Request GitHub Support to
   review retained unreachable objects and cached archive URLs as appropriate.
   Inform collaborators which refs need replacement and how to avoid republishing
   old objects. Verify from a fresh public view. No procedure here can revoke
   copies held independently. Reopen public access only after the owner reviews
   the result and clears outstanding component provenance.

## New releases

User-provided data should be opened lazily from an explicit local file and checked
against a bounded size and an independently recorded digest. Ship no fallback data.
The decoder must return an actionable failure on missing/wrong input, while
non-BCPack work remains usable. Keep byte-level reference coverage available for
an authorized local run; use independently generated format tests in public CI.

An independent decoder can implement the algorithm, but that alone cannot infer
the fixed probability models, control mappings and dictionaries a producer used.
An alternative requires a licensed public specification or an independently
lawful derivation, a traceable review of every constant, all 1,076 independent
oracle cases, malformed-input coverage and native throughput/latency comparisons
on representative synthetic BC1–BC7 loads. Completeness, legal provenance and
performance of such a replacement are open. No modified table is distributed.

Keep the executable promotion workflow and approval list in force. Verify source
archives as well as download assets, corresponding sources for linked dependencies,
notices, native test status and exact checksums. Tools can have their own tag on a
parentless, reviewed, source-only tree with its own license. Its contents and
archive must be reproducible and separately tested. An engine tag remains a
separate decision.
