# Core sources

Every core is built from a commit of its official libretro repository on
GitHub, pinned in `build.sh` (`pin`). `build.sh STEP` fetches it once into
`alpine-work/src/retro`. This file lists the extra cores added for
comparison, with their licences.

| core | repository | commit (date) | licence |
|---|---|---|---|
| snes9x2002 | https://github.com/libretro/snes9x2002 | 6ffbf9ef4f0063e1f1b78a40d10c50fc52f2524c (2026-09-21) | Snes9x licence: **non-commercial only** |
| quicknes | https://github.com/libretro/QuickNES_Core | 26bb785c9deddb66a17717b21bb4e328f03ade32 (2026-07-06) | GPL v2 (`LICENSE`); `nes_emu` by Shay Green is LGPL v2.1 or later |

The Snes9x licence (in each source file's header, e.g. `src/ppu.c`) allows
use, copying, changing and distribution in source and binary form "for
non-commercial purposes", with the licence and copyright notice kept with
every copy. Commercial use (charging money for it, or for software derived
from it) needs the copyright holders' permission. snes9x2005 is under the
same licence. This port is personal and not sold, so that is fine, but a
snes9x core may never go into anything sold.

Fetched on 2026-11-17, with the user's OK.

Both are extra cores beside the defaults: snes9x2005 stays the SNES core
and fceumm the NES core until the user chooses otherwise.
