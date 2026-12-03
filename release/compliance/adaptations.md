FFmpeg's LGPL-2.1-or-later WMA Pro frame decoder and tables are adapted in
crates/darner-formats/src/xma.rs and xma/tables.rs. These files elect
GPL-3.0-or-later. The license terms and attribution in the original files apply.
https://github.com/FFmpeg/FFmpeg/blob/master/libavcodec/wmaprodec.c
https://github.com/FFmpeg/FFmpeg/blob/master/libavcodec/wmaprodata.h

XCL's console instruction decoder/emulation is adapted in
crates/darner-loader/src/console_insn.rs and console_insn_decode.rs. XCL's
maintainers recorded the move from GPL-2.0-only to GPL-3.0-or-later for use
by VIctory and its forks.
https://github.com/xcl-dev/xcl/commit/06f90c1986f43698d0405eff3c2ab0af230e1ed9

Mandy's D3D12 workspace declares GPL-3.0-or-later. It is credited by Darner
for the BCPack scheduler adaptation and synthetic regressions.
https://github.com/ProjectLeonida/mandy/blob/cb947eac0d1b46ac8a5938d06a17fe7bd95cfe12/d3d12/Cargo.toml
