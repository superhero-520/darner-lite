> Historical experiment superseded by the upstream-compatible build. Current main uses the original Darner decoder and embeds the original table on its native build runner. See [current behavior](../../../bcpack.md).

# External BCPack tables · source and validation

The experiment starts at `e01f9e8ede2af9ab919cd236242cb1a65acfa8b9`. Source changes are `8b5e6c5337c43c5b3f3da4b0160bd47878476c64` (runtime loader and table-free compilation), `13b007834f3e640c274ae2258443d46a91cd98ed` (asset policy) and `d4d0e5b33aca0c82007698a6409a20d48afa4fef` (production loader in oracle tests). The historical baseline embedded a 77,982-byte common table. Software DirectStorage requests now read the caller-selected `DARNER_BCPACK_TABLES` path on the first BCPack request. A missing setting returns E_NOTIMPL. An invalid length or BLAKE3 digest returns HRESULT_FROM_WIN32(ERROR_INVALID_DATA). OS file errors retain their Win32 code. One initialization serves concurrent requests and caches success or failure until process exit. Uncompressed and zlib-only requests continue to work without the file.

## Coverage

| Run | Result |
| --- | --- |
| Rust 1.98.1 Linux, `cargo test --locked -p darner-formats`, with the table absent from the tree and the environment unset | 87 passed, 0 failed, 9 ignored. Includes path errors, a changed last byte and a reader that cannot consume more than 77,983 bytes. |
| Opt-in canonical table from an authorized local checkout | Independent synthetic goldens checked 1,076 BC1–BC7 length/hash pairs through the production `Tables::load` entry point. The separate scalar parity suite passed. |
| `cargo clippy --locked -p darner-formats --all-targets -- -D warnings` | Passed. |
| `cargo test --locked -p xtask policy::tests::` | 8 passed, including refusal of the old table path and the complete repository check. |
| Windows x64 MSVC-format `darner-hle` tests, cross-compiled and executed using Wine | 39 DirectStorage tests passed, 0 failed, 9 ignored. Four targeted BCPack tests passed, including concurrent initialization, error mapping, BC4 and zlib→BCPack decoding. The concurrency test forces 8 simultaneous callers for successful and failing initialization and exercises 64 lookups per caller. |
| Uncompressed Git archive from the final experimental tip | Scanned all 576 ordinary files (22,651,583 bytes) against the entire known byte sequence; zero matches. The historical restricted Git object is absent from the tip tree. Earlier source commits are still reachable from this development branch. |
| New Windows HLE test executable | 44,028,928 bytes. SHA-256 `806531d94df28d49c9d77c50a399918db0e40c96cee598f9b8ef074e9490bc3a`. Zero complete table matches. An earlier separate Windows Release image used as a positive control contained exactly one match. |
| Full Windows Release executable, local Linux cross-build of `d4d0e5b` | 19,922,432 bytes, SHA-256 `1abf8ae3c77ff60c2ed5b785b4da41db3e0864494e5d00f397fd3bb1e1ae8fe0`. Scanned the final PE byte-for-byte with zero complete common-table matches. Wine 10.0 returned exit zero for `--version` (darner 0.1.0) and `--help`. The build script recorded `DARNER_BUILD=d4d0e5b3`. [Receipt](release-receipt.json) |

Set `DARNER_BCPACK_TABLES` to an authorized local copy before running the two ignored tests explicitly. They fail if the file is missing or invalid. The default suite requires no table. The following commands use the Rust 1.98.1 Windows x64 MSVC toolchain.

```powershell
cargo test --locked -p darner-formats
cargo test --locked -p darner-formats --lib bcpack::tests::external_tables_match_the_scalar_oracle -- --exact --ignored
cargo test --locked -p darner-formats --lib bcpack::goldens::independent_synthetic_goldens -- --exact --ignored
cargo test --locked -p darner-hle --lib modules::dstorage::tests -- --test-threads=1
cargo clippy --locked -p darner-formats --all-targets -- -D warnings
cargo test --locked -p xtask policy::tests::
cargo build --locked --release --target x86_64-pc-windows-msvc -p darner
```

## Rights and independent implementation

The maintainer’s prior asset policy expressly excluded the common table from the project license. The following notices identify the separately licensed implementation components. They supply no grant for distributing Darner's original common binary. GitHub license metadata and the source manifest were checked at the pinned revisions. [Receipts](license-receipts.json)

- Microsoft's MIT silicon-rans covers the referenced entropy scheduling design. [License](https://github.com/microsoft/silicon-rans/blob/2f6827d/LICENSE)
- Xbox2Windows' MIT project includes the BC2 companion constants and reconstruction used by Darner. Its standalone experimental decoder documents dictionary research against a developer oracle using chosen synthetic inputs and gives finite coverage limits. Replacing the full Darner decoder or using independently authored tables is a separate implementation that would require per-file rights review, retained notices, independent format parity and validation of unsupported cases. [License](https://github.com/R0Y00/Xbox2Windows/blob/d049001ab9a906588f47868277b77e9a00e27053/LICENSE) · [Independent work and coverage](https://github.com/R0Y00/Xbox2Windows/blob/d049001ab9a906588f47868277b77e9a00e27053/docs/experiments/bcpack-standalone.md)
- Mandy's D3D12 workspace declares GPL-3.0-or-later. Darner identifies the scheduler adaptation and synthetic regressions from that project. [Workspace license declaration](https://github.com/ProjectLeonida/mandy/blob/cb947eac0d1b46ac8a5938d06a17fe7bd95cfe12/d3d12/Cargo.toml) · [License](https://github.com/ProjectLeonida/mandy/blob/cb947eac0d1b46ac8a5938d06a17fe7bd95cfe12/LICENSE)

For both `e01f9e8` and `d4d0e5b`, the Windows-target Cargo metadata closure rooted at the `darner` package and following normal dependency edges contained the same 92 package names, versions and license declarations (11 in-tree and 81 from the registry). The format crate now uses the same locked BLAKE3 1.8.7 package already present in that closure. This comparison excludes dev and build dependency edges and does not certify native runtime or format-data rights.

A first BCPack request now incurs one filesystem read, BLAKE3 verification and parsing. A warm lookup reuses the parsed tables. The tests count initializer calls. No real GPU frame times, WDDM transfer costs or new redistribution rights for any other component were measured or established.
