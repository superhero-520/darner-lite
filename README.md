# Darner-Lite

Darner-Lite is a Windows x64 fork of Darner focused on PCs with limited GPU memory and system RAM. It runs Xbox Series X|S games. [Upstream Darner](https://codefloe.com/TrustNo1/Darner) · [简体中文](README.zh-CN.md)

[Download darner.exe](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe) · [Release notes](https://github.com/superhero-520/darner-lite/releases)

Place the EXE beside the game executable in your legally obtained, complete game directory, then double-click it. Press **F1** to open settings.

## Fixes in v0.1.0

This release is based on upstream commit `962e4b2`.

- Reclaim unused preallocated buffers when system commit headroom becomes critical.
- Limit speculative allocation of empty heaps in parked texture pools and make concurrent parked-heap allocations share the same NonLocal memory allowance.
- Use budget and usage from the same sample when parking or reclaiming textures, correcting inconsistent movement decisions after budget changes.
- Skip redundant refill-budget queries when the spare GPU-buffer pool is full.
- Keep one scan entry per RT structure address to avoid duplicate registration and scanning.
- Avoid a full data copy when calculating shader-cache keys and reduce temporary string allocations in command-list timing labels.

## Additions and improvements

- Preserve byte precision for small CPU/GPU transfers in performance logs, improving Host Copy and transfer totals.
- Report memory placement periodically during continuous rendering and preserve the actual HRESULT when closing a command list fails to distinguish OOM, device removal and other errors.

## Known issues

- A full RT fault page pool can still prevent new pages from being admitted. Safe page reuse remains unfinished.
- Base FPS, P99 frame time and peak-memory improvements on RTX 3060 Laptop 6GB systems with 16GB RAM still require hardware measurements.
- Game compatibility remains at an early stage. Native Windows builds and core regressions passed, while full workspace regression testing remains incomplete.

[License](LICENSE) · [Original authors and credits](CREDITS.md) · [Third-party notices](release/compliance/THIRD-PARTY-NOTICES.txt) · [Upstream features and runtime reference](REFERENCE.md)
