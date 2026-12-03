# Darner-Lite R9000P measurement tools

Run repeatable A/B/C campaigns on a Windows x64 machine with a lawfully held
local source checkout, your authorized test title and a **copy** of its save.
Start with the quick profile. Keep the power mode, driver, output resolution,
scene actions and game settings identical. Frame generation stays off.

[中文使用说明与完整示例 / Build, run, resume and compare](R9000P-ABC.md)

The PowerShell scripts and synthetic tests are distributed under GPL-3.0-or-later
by the Darner-Lite contributors. The LICENSE file accompanies the source and
the release ZIP. This independent tools tag contains no emulator, game files,
format tables or measured hardware results. The separate emulator release
policy still applies to emulator source and binaries.

To run the hardware-free scheduling and analysis tests with Windows PowerShell
or PowerShell 7, run each file from this directory.

```powershell
.\Test-DarnerAbc.ps1
.\Test-Analysis.ps1
.\Test-DarnerGpuEngine.ps1
.\Test-DarnerPair.ps1
```

To reproduce the release ZIP from this tagged Git checkout, run
`python pack_tools.py C:/temp/darner-r9000p-tools.zip`. The packer uses the
committed text, an explicit file list, fixed timestamps and stored ZIP members.
