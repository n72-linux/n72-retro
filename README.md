# n72-retro

RetroArch and libretro cores for the iPod touch 2G Linux port (Alpine armhf:
ARM1176, ARMv6 + VFPv2, hard float, musl, MBX Lite GLES 1.1).

Plan: RetroArch runs the games on display layer 0. Our own Material You
front end in n72-ui (layer 1) drives it over RetroArch's command port. We
reuse RetroArch's file formats (.info, .lpl, thumbnail names, save-state
PNGs, overlay .cfg) but not its menus.

| Phase | What | State |
|---|---|---|
| 0 | Build RetroArch + cores, measure core speed on the device | builds done; device runs need test games |
| 1 | gl1 video driver ported to GLES 1.1, KMS/GBM context, rotation | |
| 2 | udev multitouch for overlays, Material You overlay set | |
| 3 | Games app in n72-ui | |
| 4 | Home = pause panel (+ core-option / slot commands) | |
| 5 | Polish | |

## Build

    docker run --rm --tmpfs /build:size=3g,exec -v ~/n72-linux:/work \
        n72-alpine sh n72-retro/build.sh [STEP...]

Steps: `retroarch`, `fceumm`, `gambatte`, `snes9x2005`, `picodrive`, `gpsp`,
`pcsx_rearmed`, `mame2003_plus`, `kit`. Pinned sources are shallow clones in
`alpine-work/src/retro`. Builds run in the tmpfs, because the Mac's disk is
nearly full. Results go to `n72-retro-build/out` (stripped) and
`n72-retro-build/debug` (unstripped). `kit` packs
`n72-retro-build/n72-retro-phase0.tar.gz`, which unpacks into
`/root/retro` on the device.

RetroArch 1.22.2 phase 0 configuration: no video or input drivers (speed
runs use the null video driver), ALSA, threads, command port, RGUI only.

## Build notes

- clang's integrated assembler rejects pre-UAL ARM syntax (`ldmeqfd`,
  `stmneia`), so pcsx_rearmed and picodrive use GNU as (`-fno-integrated-as`;
  `armv6-…-as` links to `arm-none-eabi-as`).
- musl's loader cannot apply text relocations, so `put_core` refuses any
  core with TEXTREL. Two ARMv6 assembly paths loaded absolute addresses and
  are patched to load them PC-relative: pcsx_rearmed's dfsound `load_varadr`
  (`patches/pcsx_rearmed/0001`) and picodrive's mixer `filter`
  (`patches/picodrive/0002`).
- musl cannot load initial-exec TLS from a dlopen()ed library either.
  mame2003-plus's ST-V video forced that model (`patches/mame2003_plus/0001`:
  glibc only), so `put_core` also refuses any core with TLS_TPOFF.
- picodrive builds its Cyclone 68000 generator with the host compiler
  (`CYCLONE_CC=gcc`). Pass CC through the environment only, or the sub-make
  gets the cross compiler.
- picodrive's Makefile took "clang" to mean Apple's ld64 (`-Wl,-map`); patch
  0001 decides by OS instead.
- Checked under `qemu-arm -cpu arm1176`: every core loads and initialises.

## Measuring (phase 0)

On the device: `/root/retro/corebench.sh CORE ROM [FRAMES]` prints wall and
CPU ms per frame, with audio off and with ALSA, plus peak RSS. 60 Hz
systems need well under 16.7 ms, because video upload and presentation
still come on top (phase 1).
