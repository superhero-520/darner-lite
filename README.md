<p align="center"><img src="docs/darner-logo.png" alt="Darner" width="260"></p>

# Darner-Lite

**Darner-Lite runs Xbox Series X|S games on Windows PCs and focuses on how the emulator uses limited VRAM and system RAM.** When Windows runs short of commit headroom, v0.1.0 releases idle buffers. It also limits how much shared GPU memory the texture pools can reserve. The target system has an RTX 3060 Laptop GPU with 6 GB VRAM and 16 GB RAM. Frame rates and peak memory use on that system still need measurement.

[Download darner.exe for Windows x64](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe) · [v0.1.0 release notes](https://github.com/superhero-520/darner-lite/releases/tag/v0.1.0) · [简体中文](README.zh-CN.md)

> **Bring your own game files.** Use a complete, legally obtained dump from your own console. Darner-Lite is independent of Microsoft, NVIDIA and the game's developers and publishers.

## Frame generation: what your card supports

| GPU | Frame generation |
| --- | --- |
| RTX 20 and 30 series, including RTX 3060 Laptop | AMD FSR 3 at up to 2× with DLSS upscaling enabled. The F1 menu also offers the third-party MFG Unlocker mod. |
| RTX 40 series | Native DLSS frame generation at 2×. |
| RTX 50 series | DLSS multi frame generation at up to 6×. |

Frame generation uses additional VRAM. To compare two builds, set **FRAME GENERATION** to **OFF**, keep the scene, resolution and picture settings the same, and read the rendered frame rate and frame time in the F3 panel.

## Quick start: how to run it

1. Download **darner.exe** above. Place it beside `game_scarlett_master.exe` in your complete Xbox Series game dump.
2. Double-click **darner.exe**. On the first run it may offer to download optional components for DLSS or FSR frame generation from their publishers. On Windows 10 it may also offer Microsoft's D3D12 runtime if the installed version is too old.
3. If the launcher cannot find the game executable, check that both files are in the same folder. You can also specify the path from PowerShell.

```powershell
.\darner.exe play "D:\Games\MyDump\game_scarlett_master.exe"
```

## In-game settings and performance

| Key | What it does |
| --- | --- |
| **F1** | Opens settings. Use the arrow keys or mouse to switch pages and change options. Changes are saved automatically. Most apply at the next start. |
| **F2** | Toggles the frame-rate explainer. It indicates whether GPU work, CPU work or shader compilation appears to be holding up frames. |
| **F3** | Toggles the stats panel. It shows frame time, GPU time, local VRAM use against the Windows budget, shared GPU memory and remaining system commit headroom. |

**MEMORY → VIDEO MEMORY LIMIT** defaults to **AUTO**, which follows the budget Windows reports for the process. A 6 GB card also serves the desktop and other applications. If memory pressure appears while a browser or recorder is open, try a lower limit and compare VRAM use and frame times in the same scene. Some textures may load later with a lower limit.

## Settings, caches and saves

F1 saves settings in `%LOCALAPPDATA%\darner\darner-settings.txt`. Paste `%LOCALAPPDATA%\darner` into File Explorer to open the default folder. Its `cache` folder holds rebuildable caches, `data` holds game data and saves, and `logs` holds play logs. If you use custom paths, run this command from the EXE folder to see the active `cache_dir` and `data_dir`.

```powershell
.\darner.exe config
```

## What this fork brings in v0.1.0

| Problem | What changed |
| --- | --- |
| Preallocated buffers occupied memory as Windows approached its commit limit | The pool releases spare buffers it has allocated but has yet to hand to the renderer, leaving commit headroom for other allocations. |
| Threads reserving heaps for parked textures could each spend the same shared memory | The pool limits speculative empty heaps. Between budget samples, each request draws from one NonLocal (shared GPU memory) allowance. In a regression test with room for two 64 MiB blocks, eight concurrent requests received two grants, down from eight. |
| A change in the VRAM budget could send textures in the wrong direction | Decisions to move textures out of local VRAM or bring them back now use the budget and usage from the same DXGI sample. |
| Background workers repeated work | A full spare GPU-buffer pool skips budget queries for refills. Each ray-tracing structure address has one scan entry, avoiding duplicate scans. |
| Shader-cache lookups and timing labels needed temporary allocations | The cache hashes the input slices directly, saving a copy of the entire shader container. Command-list timing labels also use fewer temporary strings. |
| Logs rounded away small transfers and obscured command-list close failures | Transfer totals retain byte precision, and memory placement is reported periodically during continuous rendering. D3D12 command-list close failures keep the original HRESULT so that out-of-memory and device-removal errors can be distinguished. |

## Where it stands

- **Verification.** The Windows x64 Release build and core regression tests passed. The full workspace regression run for this version is incomplete.
- **Ray-tracing page pool.** When the RT fault page pool fills, it can still reject requests for new pages. Address deduplication fixes repeated scanning. Safe reuse of occupied slots is still open.
- **16 GB PCs and game compatibility.** Base FPS, P99 frame time, peak memory use and stability across scene changes at 1080p still need measurement on the R9000P. Game compatibility remains limited.

## System requirements

Windows 10 or 11 x64, an AVX2-capable CPU, an SSD, and an NVIDIA GeForce RTX card with a recent driver. Both the D3D12 runtime and the driver must support Shader Model 6.6 and directly indexed descriptor heaps. Scenes drawn with mesh shaders also need GPU support for them. The recommended system RAM is 32 GB or more.

## Reporting a problem

Include the release, Windows version, GPU and VRAM, installed RAM and the step at which the problem occurs. Attach the matching `darner-play-*.log` from `%LOCALAPPDATA%\darner\logs`. For a crash, also attach `data_dir\<title id>\crashes.log` and any `*.crash.log` from that run in the title's `temp` folder.

## Credits

This release builds on Darner commit `962e4b2` by TrustNo1 and the Darner contributors, foxhound by readmet3xt-lab, and VIctory by Marvisak and its contributors. It uses Darner's texture decoder. [Darner project](https://codefloe.com/TrustNo1/Darner) · [Full credits](CREDITS.md)

## License

Darner-Lite code is licensed under GPL-3.0-or-later. The BCPack data table falls outside that licence. Third-party components retain their own licences and notices. [Licence](LICENSE) · [Asset policy](docs/asset-policy.md) · [Third-party notices](release/compliance/THIRD-PARTY-NOTICES.txt)
