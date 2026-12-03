# Darner-Lite

Darner-Lite is a Windows x64 fork of Darner for PCs with limited dedicated GPU memory and system RAM. [简体中文](README.zh-CN.md)

## Download

**A public Windows executable is pending.** The current candidate still needs external data to decode some BCPack streams. Its replacement and third-party redistribution rights must be verified before publication. The official release page will provide a single `darner.exe`, with its SHA-256, source commit and changes in the release notes. [GitHub Releases](https://github.com/superhero-520/darner-lite/releases)

## Run a verified release

Place `darner.exe` alongside the title executable in your legally obtained Xbox Series game directory, then double-click it. On Windows, launching without arguments selects Play. Press **F1** for runtime settings.

## Candidate changes

- Return unused upload buffers during system commit pressure. Limit speculative heap growth and account for concurrent parked blocks within the shared-memory budget.
- Skip redundant DXGI queries when the upload pool is full. Reduce allocations in command-list timing labels and preserve small Host Copy transfers in diagnostic totals.
- Report command-list failures using the returned HRESULT. Physical RTX 3060 Laptop frame-rate and frame-time comparisons are pending.

Development and verification use one public branch, `main`. [Handoff](HANDOFF.md) · [License and credits](CREDITS.md) · [GPL-3.0-or-later](LICENSE) · [BCPack and third-party notices](docs/bcpack-third-party.md)
