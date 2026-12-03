<p align="center"><img src="docs/darner-logo.png" alt="Darner" width="260"></p>

# Darner-Lite

**Darner-Lite is a low-memory fork of Darner, an emulator for Xbox Series X|S games on Windows PCs.**
It runs a game's own code natively and emulates the console's system and graphics,
from files **you** supply. It keeps Darner's features and texture decoding, with
fixes for memory pressure and unnecessary CPU work.

[Upstream Darner](https://codefloe.com/TrustNo1/Darner) · [简体中文](README.zh-CN.md)

> **Legally obtained games only.** You need a game you own, dumped by you from
> your own console. No game files are included. Darner-Lite is not affiliated
> with Microsoft, any game's developer or publisher, or NVIDIA. See
> [docs/asset-policy.md](docs/asset-policy.md).

> **Reporting a problem?** Attach the play log and crash log from the failed
> run, and say which GPU, Windows version and release you used. The default
> locations are `%LOCALAPPDATA%\darner\logs\` and
> `%LOCALAPPDATA%\Darner\data\<title id>\crashes.log`.
> See [docs/troubleshooting.md](docs/troubleshooting.md).

## Frame generation: what your card supports

| Your card | Frame generation | Limits |
| --- | --- | --- |
| GeForce RTX 40 and RTX 50 | DLSS frame generation | 2x on RTX 40; more than 2x needs RTX 50 |
| GeForce RTX 20 and RTX 30 | AMD FSR 3, or DLSS MFG through the third-party MFG Unlocker | FSR 3 is 2x at most and needs DLSS upscaling; the mod is not made or supported by NVIDIA or this fork |
| Other cards (no DLSS) | None | This upstream FSR 3 path needs DLSS upscaling |

These are upstream features. See the [upstream feature guide](REFERENCE.md#frame-generation-what-your-card-supports)
for requirements. The effect of Darner-Lite's changes on base frame rate has
not yet been measured on the target hardware.

## Quick start: how to run it

**The easy way: one file, nothing to build**

1. Download **darner.exe** from the [latest release](https://github.com/superhero-520/darner-lite/releases/latest).
2. Put it in your own complete Xbox Series game dump, next to `game_scarlett_master.exe`.
3. Double-click it. Press **F1** to open settings.

The first start may offer to download the optional NVIDIA or AMD runtime files
from their publishers. Settings, saves, caches and logs normally live under
`%LOCALAPPDATA%\darner`.

## The F1 menu: every setting explained

Press **F1** while playing. Use the arrow keys and Enter, or the mouse.
Changes are saved as you make them; most apply at the next start.
The [full F1 guide](REFERENCE.md#the-f1-menu-every-setting-explained) describes
each page and setting.

## Every DARNER_ setting

The [upstream settings reference](REFERENCE.md#every-darner_-setting) lists
the `DARNER_` options, their defaults and effects. The F1 menu covers the
settings most players need.

## Built from many projects, and from running every one of them

Darner-Lite builds on Darner and its foxhound/VIctory ancestry. The original
contributors and their work remain credited. Version **v0.1.0** is based on
upstream commit `962e4b2`.

### What this fork brings

- **Unused buffers held during memory pressure.** Unissued preallocated
  buffers are now reclaimed when system commit headroom becomes critical.
- **Parked texture pools allocating too much.** Speculative empty-heap
  allocation is limited, and concurrent parked-heap allocations share the
  same NonLocal memory allowance.
- **Textures moving on inconsistent budget readings.** Parking and reclaiming
  now use budget and usage from the same sample.
- **Repeated work in full pools and RT scans.** A full spare GPU-buffer pool
  skips redundant refill-budget queries. Each RT structure address keeps
  one scan entry, avoiding duplicate registration and scanning.
- **Temporary copies and allocations.** Shader-cache keys no longer need a
  full data copy, and command-list timing labels need fewer temporary strings.
- **More useful memory and transfer logs.** Small CPU/GPU transfers retain
  byte precision; memory placement is reported periodically during continuous
  rendering. Command-list close failures preserve the actual HRESULT.

## Where it stands

The target is PCs with limited VRAM and system RAM, including the RTX 3060
Laptop 6GB with 16GB RAM. Measurements on that hardware are still pending.

| | |
| --- | --- |
| Windows x64 Release build | Passed |
| Core regressions | Passed |
| Full workspace regression run | Incomplete |
| Base FPS, P99 frame time and peak memory on R9000P | Not yet measured |

What is known to be wrong:

- **A full RT fault page pool can still reject new pages.** Safe page reuse
  is not included in this release.
- **Low-memory game stability is not established.** The fixes do not confirm
  that all OOM, device-removal or scene-transition failures are resolved.
- **Game compatibility is still early.** Upstream rendering and compatibility
  limitations still apply; the improvements above do not establish support
  for additional games.

## How to run it

Use the [prebuilt Windows x64 EXE](https://github.com/superhero-520/darner-lite/releases/latest/download/darner.exe)
with Windows 10 or 11, an AVX2-capable CPU, an SSD and an NVIDIA GeForce RTX
card with a recent driver. Direct3D 12 Shader Model 6.6 and directly indexed
descriptor heaps are required; scenes using mesh shaders also need hardware
support for them.
Upstream recommends at least 32GB RAM. Supporting 16GB more reliably is a
Darner-Lite optimisation target, not a verified minimum requirement.

## How it works, and the findings

- [Release notes](https://github.com/superhero-520/darner-lite/releases): changes and known issues by version.
- [docs/architecture.md](docs/architecture.md): the runtime and graphics layers.
- [docs/troubleshooting.md](docs/troubleshooting.md): common errors and log locations.
- [REFERENCE.md](REFERENCE.md): the retained upstream feature and runtime reference.

## Credits

- **[Darner](https://codefloe.com/TrustNo1/Darner)** by TrustNo1 and its contributors.
- **[foxhound](https://github.com/readmet3xt-lab/foxhound)** by readmet3xt-lab,
  **VIctory** by Marvisak, and the projects credited by Darner.
- All original authors and third-party work are listed in
  [CREDITS.md](CREDITS.md), the [upstream credits](REFERENCE.md#credits), and
  [third-party notices](release/compliance/THIRD-PARTY-NOTICES.txt).

## License

GPL-3.0-or-later, as Darner and foxhound. See [LICENSE](LICENSE); the file
outside that licence is identified in [docs/asset-policy.md](docs/asset-policy.md).
Third-party components retain their own licences and notices.
