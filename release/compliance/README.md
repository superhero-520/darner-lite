# Corresponding source for a Windows build

The assessed target is the default-feature, locked Release build of `darner` for
`x86_64-pc-windows-msvc` using Rust 1.98.1. Recheck the final release commit on
the native builder. A clean review requires the exact tagged project source,
build scripts, locked dependency sources, copyright notices and provenance for
any additional compiled material. This directory records dependency inputs and provides local checks. The
original decoder requires the upstream common table during compilation. This
source tar excludes the table. Distribution of an executable incorporating it
requires separate rights covering that exact component and a compatible way to
provide the necessary build inputs to recipients.

## Build inputs and notices

`windows-inputs.json` records the build graph observed by `cargo tree -p darner
--target x86_64-pc-windows-msvc --edges normal,build`. Each entry includes the
resolved feature set or sets. The source-member list conservatively covers
every registry archive in Cargo.lock, including configurations outside this
target, plus the pinned Rust standard-library sources. Cargo needs the full
locked set for a fresh offline vendor step. `cargo metadata` supplies license
expressions and package paths. Its workspace graph can include extra features.

Link THIRD-PARTY-NOTICES.txt directly from the Release's distribution
documentation. The notices are drawn from the original source archives after
checking their SHA-256 against Cargo.lock. Included texts cover
the BSD conditions of opus-pure, both MIT and Unicode notices in unicode-ident,
mimalloc's C sources, the BCPack implementation, Mesa, NIS, Rust's own
standard-library distribution notices, and the project GPL. Identical license
bodies have a shared text with their individual attributions preserved. The
release checklist must also review file-level notices and any sources compiled
outside Cargo, especially when a codec or dependency changes.

From the source root using Python 3.11 or later and the pinned Rust toolchain:

```sh
cargo fetch --locked
python release/compliance/verify-sources.py --check
```

Use `--write` after reviewing a change to the build inputs. The verifier can
cross-check the installed files against `cargo vendor --versioned-dirs` using
`--vendor DIRECTORY`. The default Cargo source cache is also supported. Supply
`--crate-cache DIRECTORY` if the registry's original archives are elsewhere.
The Rust toolchain's distribution file `share/doc/rust/COPYRIGHT-library.html`
must be present. Store transformed vendor inputs, build-time changes and
instructions alongside the project source if a particular build uses them.

## Local source tar

Prepare a local registry cache with `cargo fetch --locked`; obtain the official
`rust-src` archive named in the manifest. This command exclusively creates and
verifies a local tar. It never uploads files. Inspect rights and contents before
copying source to any public server.

```sh
python release/compliance/verify-sources.py --check --make-source-tar dependency-sources.tar --crate-cache /path/to/registry/cache/index.crates.io-HASH --rust-src /path/to/rust-src-1.98.1.tar.xz
python release/compliance/verify-sources.py --check --source-tar dependency-sources.tar
```

The tar contains original `crates/NAME-VERSION.crate` files plus
`rust/rust-src-1.98.1.tar.xz`. The verifier rejects extra, duplicate, altered
or missing members. A recipient can put the original .crate files in a Cargo
registry cache or unpack them to inspect and modify their source. Rust's
source installer contains `library/` and the standard-library dependencies
shipped in the official component. The pinned rust-src archive also contains
wit-bindgen WASI build/test objects. Review their file-level provenance when
selecting a source host. They are outside the Windows target program.
[Cargo source replacement](https://doc.rust-lang.org/cargo/reference/source-replacement.html)
· [Cargo vendor](https://doc.rust-lang.org/cargo/commands/cargo-vendor.html)
· [Pinned official Rust sources](https://static.rust-lang.org/dist/2026-09-03/rust-src-1.98.1.tar.xz)

## Binary-only Release assets

GPLv3 section 6(d) permits offering equivalent access to Corresponding Source
from another server if clear directions appear next to the object code. Source
access must be available at no further charge, and the conveyor remains
responsible for availability. The release description can link to the exact
tagged project source, the reviewed dependency source tar and the complete
notices at fixed HTTPS URLs. The manual asset list may contain only darner.exe.
Retain copies, hashes, build commands and the author's notices for recipients.
[GPLv3 sections 1, 4, 5 and 6](https://www.gnu.org/licenses/gpl-3.0.html)

GitHub's automatic source archives are snapshots of tracked files in that
commit. The assessed tree includes Cargo.lock and the project's source, but not
the registry archives or Rust standard-library source. Publish and maintain the
approved supplemental source through a durable, publicly readable channel
that permits equivalent copying, with no account-specific artifact URL.
[GitHub source archives](https://docs.github.com/en/repositories/working-with-files/using-files/downloading-source-code-archives)

Windows' normal system components must be evaluated under GPLv3 section 1's
System Libraries definition. Record the actual PE imports and dynamically
loaded components for the final binary. A local sidecar cross-build imported
Windows DLLs including KERNEL32, dxgi, d3dcompiler_47 and VCRUNTIME140.
No general exception follows for statically linked Rust crates, embedded shader
sources, codec tables, optional vendor SDKs, or material distributed alongside
the executable. Retain Microsoft's redistribution/license documentation for
any runtime actually supplied.
[Microsoft C++ redistribution](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files)
