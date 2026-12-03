# Darner-Lite

Darner-Lite is a Windows x64 fork of Darner for PCs with limited dedicated GPU memory and system RAM. [简体中文](README.zh-CN.md)

## Download

**A public Windows executable is pending.** Darner-Lite uses Darner's original BCPack decoder and compile-time tables. Upstream excludes the common table from the project's license. A separate redistribution grant and successful Windows verification are required before publication. Each approved release offers one executable, `darner.exe`. Its SHA-256, source commit and changes appear in the release notes. [Latest release](https://github.com/superhero-520/darner-lite/releases/latest)

## Run a verified release

Place `darner.exe` alongside the title executable in your legally obtained Xbox Series game directory, then double-click it. On Windows, launching without arguments selects Play. Press **F1** for runtime settings.

## Candidate changes

- Return unused upload buffers during system commit pressure. Limit speculative heap growth and account for concurrent parked blocks within the shared-memory budget.
- Skip redundant DXGI queries when the upload pool is full. Reduce allocations in command-list timing labels and preserve small Host Copy transfers in diagnostic totals.
- Report command-list failures using the returned HRESULT. Physical RTX 3060 Laptop frame-rate and frame-time comparisons are pending.

Development and verification use one public branch, `main`. [Handoff](HANDOFF.md) · [License and credits](CREDITS.md) · [GPL-3.0-or-later](LICENSE) · [BCPack and third-party notices](docs/bcpack-third-party.md)
