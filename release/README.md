# Promoting a Windows release

`Promote a reviewed Windows release` is a manual workflow on `main`. Dispatching it with only a tag performs verification and a native Windows smoke test. It creates no release, tag or artifact. The `publish` input enables a separate publishing job after verification. The approval list starts empty. [Frozen build and third-party rights review](../docs/low-memory/REDISTRIBUTION.md)

## Preparing an approval

1. Start with a source commit cleared for redistribution, including GitHub's automatic source snapshots. Run the repository's `windows.yml` on that exact commit on `main`. Record the successful run ID, the immutable ID of its `build-manifest-current-<sha>` artifact and the executable SHA-256 from `Release.json`. Promote while the artifact is available.
2. Prepare a ZIP containing exactly three regular files at the top level. Supply the Windows `darner.exe`, a UTF-8 `THIRD-PARTY-NOTICES.txt` and `dependency-sources.tar.gz` containing complete corresponding sources for dependencies requiring them, plus any build scripts or materials beyond the tracked project tree. Stage this already-cleared ZIP at the reviewed HTTPS URL. The native workflow currently retains manifests, so the package may use an independently built, cleared executable. Describe its exact revision, build environment, commands, source patches and license evidence in the linked review. Source changes require a new source commit and native run.
3. Generate the project source tar with the exact command below. Compute SHA-256 of this tar, the staged ZIP and each named asset. Review the complete tagged tree, dependency sources, executable and notices together. The gates detect the known common table in the source tree, the staged executable and the regular files in both source tars. The clearance decision also covers transformed data and other third-party material. [Asset policy](../docs/asset-policy.md)
4. Add a tag entry to `release/approved.json` through review on `main`. The following schema shows a future entry. Replace each placeholder with reviewed values. `windows-ci` requires the staged EXE to match the CI digest. With `local`, the approval binds the independently built EXE to the same tested source and records both digests. Both origins smoke-test the exact staged executable on Windows.

```sh
git -c core.autocrlf=false -c tar.umask=0022 archive --format=tar --output=project-source.tar <cleared-commit>
```

```json
{
  "vX.Y.Z": {
    "source": "<40 lowercase hex digits>",
    "review": "https://example.org/review/<distribution-decision>",
    "origin": "local",
    "ci_run": 123,
    "ci_artifact": 456,
    "native_exe_sha256": "<lowercase SHA-256 from Release.json>",
    "bundle_url": "https://example.org/staging/<approved-bundle>.zip",
    "bundle_sha256": "<lowercase SHA-256>",
    "files": {
      "darner.exe": "<lowercase SHA-256>",
      "project-source.tar": "<lowercase SHA-256>",
      "dependency-sources.tar.gz": "<lowercase SHA-256>",
      "THIRD-PARTY-NOTICES.txt": "<lowercase SHA-256>"
    }
  }
}
```

## Verification and publication

```sh
gh workflow run promote-release.yml --ref main -f tag=vX.Y.Z
```

The read-only job verifies CI repository, workflow, status, source SHA and target, verifies the reviewed files and runs the actual executable's `--version` and `--help`. The source snapshot comes directly from the approved Git commit. To publish an approved tag, dispatch the same command with `-f publish=true`. The publisher rechecks the current approval and the digests received from the read-only job, then creates the tag with a create-only API call. Release notes link the review and native CI and list the released file digests. Download `SHA256SUMS.txt` with the four assets to verify them using `sha256sum -c SHA256SUMS.txt`. If a run stops after creating the tag and before creating a Release, repeat the same dispatch. The publisher accepts an existing lightweight tag pointing directly to the approved commit and checks again before creating the Release. An existing published Release ends the operation. A draft requires inspection of its origin and uploaded files, and a tag pointing elsewhere requires inspection of the ref or a new reviewed tag.

The synthetic dry run exercises the verifier with a temporary Git repository, ZIP, tar and mocked CI/staging downloads. It makes no network calls.

```sh
python scripts/tests/test_promotion.py
```

## Standalone measurement tools

An R9000P tools release ships the measurement scripts and license only. Package
from the single main branch using `python release/tools/pack_tools.py NEW.zip`.
The Windows build-kit job exercises the extracted ZIP in Windows PowerShell 5.1
and PowerShell 7. Compare the locally reproduced digest with the Windows
artifact. The downloadable scripts and instructions must be byte-identical to
the reviewed inputs.

A tools release tag identifies a separate source-only commit whose entire tree
contains the enumerated kit files and the packer. Check that it has no parents,
verify both GitHub-generated source archives and retain the artifact and Release
checksums. This gate is specific to the independent tools. The emulator still
requires the complete approvals above.
