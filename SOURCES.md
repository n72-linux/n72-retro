# Core sources

RetroArch and every core are built from a commit of their official
libretro repository on GitHub, pinned in `build.sh` (`pin`). `build.sh STEP`
fetches it once into `build/alpine/src/retro`. The licences below were read
from each tree's own licence file at the pinned commit (2026-11-22).

| step | repository | commit (date) | licence (file in the tree) |
|---|---|---|---|
| retroarch | https://github.com/libretro/RetroArch | v1.22.2 = 69a4f0ea1e8aaf442ae4858f2e7f2b31a1776576 (2025-11-20) | GPL v3 (`COPYING`) |
| fceumm | https://github.com/libretro/libretro-fceumm | e0f3086a8104f8fbbe49a2615b10401504a9533f (2026-11-02) | GPL v2 (`Copying`) |
| gambatte | https://github.com/libretro/gambatte-libretro | 77f2567d718b8973d02caa2daa8dce4953faf811 (2026-10-30) | GPL v2 (`COPYING`) |
| gpsp | https://github.com/libretro/gpsp | 5819380c2ffb0900219d700a382ee68c464ebb99 (2026-09-19) | GPL v2 (`COPYING`) |
| pcsx_rearmed | https://github.com/libretro/pcsx_rearmed | 7b0e8f8fadfbce3d170d195b9d9eecaabfa08c8e (2026-10-29) | GPL v2 (`COPYING`) |
| quicknes | https://github.com/libretro/QuickNES_Core | 26bb785c9deddb66a17717b21bb4e328f03ade32 (2026-07-06) | GPL v2 (`LICENSE`); `nes_emu` by Shay Green is LGPL v2.1 or later |
| snes9x2005 | https://github.com/libretro/snes9x2005 | a79dfe9047e7fec58808aefe48ad2bf499c7af11 (2026-09-26) | Snes9x licence (`copyright`): **non-commercial only** |
| snes9x2002 | https://github.com/libretro/snes9x2002 | 6ffbf9ef4f0063e1f1b78a40d10c50fc52f2524c (2026-09-21) | Snes9x licence (source file headers, e.g. `src/ppu.c`; no licence file): **non-commercial only** |
| picodrive | https://github.com/libretro/picodrive | 1890c2932234c9d30f4cd3851d02228baae8f09e (2026-09-26) | PicoDrive licence (`COPYING`): **may not be sold or used in a commercial product** |
| mame2003_plus | https://github.com/libretro/mame2003-plus-libretro | b8f3861f76cfa8e326ccd2ae14e5fc715228c1c7 (2026-11-13) | MAME 0.78 licence (`LICENSE.md`): **non-commercial only** |
| (kit: overlays) | https://github.com/libretro/common-overlays | 8cc97a529fc642ec9e40e2c2f7e7e5c53ea88428 (2026-11-04) as fetched; not pinned in `build.sh` | CC BY 4.0 (`COPYING`) |

What follows from that for the full local kit (`build.sh kit`): it puts GPL v3
RetroArch, the GPL v2 cores, four non-commercial cores and the CC BY
overlays into one archive and ships only the overlays' `COPYING`. That is
fine for personal use on your own iPod, whereas public distribution uses
`build.sh kit-gpl` / `build.sh apk-gpl` (which omit the four non-commercial
cores `snes9x2002`, `snes9x2005`, `picodrive`, `mame2003_plus`, bundle
`COPYING.RetroArch` + `COPYING.common-overlays`, and feed the public
`n72-retro` package). Any distributed GPL binary archive must still comply
with the corresponding source-offer terms and never be sold.

The Snes9x licence (in each source file's header, e.g. `src/ppu.c`) allows
use, copying, changing and distribution in source and binary form "for
non-commercial purposes", with the licence and copyright notice kept with
every copy. Commercial use (charging money for it, or for software derived
from it) needs the copyright holders' permission. snes9x2005 is under the
same licence. A snes9x core may never go into anything sold.

In `build.sh`, `snes9x2005` (SNES) and `quicknes` (NES) are the defaults
(`tools/n72-retro-launch`), while `snes9x2002` and `fceumm` remain opt-in
steps outside the default `STEPS` list.

## Licences of this repository

The scripts, tests and documents of this repository are MIT (`LICENSE`).
Each patch under `patches/` is offered under the licence of the project it
patches: RetroArch GPL-3.0-or-later, the cores as listed in the table above.
Use `kit-gpl` / `apk-gpl` for public/redistributable `n72-retro` packages;
`kit` includes all cores for personal local use only.
