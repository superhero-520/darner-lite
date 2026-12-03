# Distribution status

The optimized candidate uses the original upstream decoder and common table.
The native Windows compiler embeds the unchanged table from its temporary
authorized build input. This makes the executable subject to the table's
redistribution terms. The current public tree leaves that file untracked.
The upstream packaging exception and the project's GPL do not supply an
independent grant. Release requires a verified grant from the rights holder
for both redistribution in the standalone EXE and access to the corresponding
source, compatible with the licenses of the combined work. No replacement
decoder or substitute table is under development.

The legacy public main history still contains the table. Removing development
branches does not remove that main ancestor or other parties' copies.
[Inventory and containment](archive/phase3/audit/RIGHTS-AND-CONTAINMENT.md) · [Original decoder](../bcpack.md)

## Frozen builds

The workspace declares GPL-3.0-or-later. Preserve the upstream commit history, notices, [license](../../LICENSE) and [credits](../../CREDITS.md). Source releases and corresponding source for binaries also need to account for third-party components. A successful test or asset-policy check is insufficient to clear those components.

| Component | Evidence and release decision |
| --- | --- |
| BCPack common tables | Upstream's [asset policy](../asset-policy.md) explicitly excludes `crates/darner-formats/src/bcpack-tables.bin` from the project license. Its [third-party notices](../bcpack-third-party.md) give licenses for the separate BC2 constants and entropy algorithm. Neither supplies a distribution grant for the common binary table. |
| Stock Windows executable | `crates/darner-formats/src/bcpack.rs` embeds the common table using `include_bytes!`. Both frozen cross-built executables contained one exact copy of all 77,982 bytes (table SHA-256 `1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b`). Withhold these binaries, archives containing them and fresh source packages containing that table until its distribution rights are established. |
| XCL processor-instruction code | The old Darner credits describe a GPL-2.0-only incompatibility. XCL later explicitly relicensed its project to GPL-3.0-or-later. Preserve the relicensing evidence and check the provenance and notices of the version distributed. [XCL relicensing commit](https://github.com/xcl-dev/xcl/commit/06f90c1986f43698d0405eff3c2ab0af230e1ed9) |
| Other work | Darner identifies FFmpeg, Mesa, AMD addrlib, Xbox2Windows and silicon-rans code in its credits and files. Retain each applicable notice and provide corresponding sources for the build and its linked dependencies as required. Vendor runtime DLLs, game assets, caches, personal files and SDKs are outside the distribution. |

The table predates the downstream and is already reachable from its published branches. Keeping the nine branch histories intact does not remove it. No new binary release of the frozen combined program is being issued. An independently authored build script and a report of the binary's SHA-256 can be distributed separately. Build the exact revisions locally from a lawfully held checkout for hardware comparison.

A future release must document the actual grant, the applicable notices, the
exact upstream build input, complete corresponding sources and a passing
native Windows verification of the shipping revision. Each approved Release
contains one custom asset, `darner.exe`. [Release requirements](../../release/README.md)
