# n72-retro

RetroArch and libretro cores for the iPod touch 2G Linux port (Alpine armhf:
ARM1176, ARMv6 + VFPv2, hard float, musl, MBX Lite GLES 1.1).

Plan: RetroArch runs the games on display layer 0. Our own Material You
front end in n72-ui (layer 1) drives it over RetroArch's command port. We
reuse RetroArch's file formats (.info, .lpl, thumbnail names, save-state
PNGs, overlay .cfg) but not its menus.

| Phase | What | State |
|---|---|---|
| 0 | Build RetroArch + cores, measure core speed on the device | done (homebrew test games; MD/arcade wait for the user's games) |
| 1 | gl1 video driver ported to GLES 1.1, KMS/GBM context, rotation | done (0001-0002, 0014: touches and overlay on the turned screen) |
| 2 | udev multitouch for overlays | done: RetroArch's own flat overlays (the user's choice), visible since 0015 |
| 3 | Games app in n72-ui | done (merged; rows reused, zipped games by content, gamepad icon) |
| 4 | Home = pause panel | done (Resume, Save/Load slot 0 with picture, RetroArch's menu, Quit) |
| 5 | Polish | open (list below) |

### Phase 5 (polish), open

- Mega Drive and arcade cores (picodrive, mame2003-plus) untested: no
  freely licensed test games; the user's own games will do.
- Games page: a "recently played" list (Continue card and box art are
  done: n72-ui games-3).
- Pause panel: the auto save is not offered (slot 0 only).
- Speed: SNES gameplay mostly holds 60 fps. The 2026-11-16 note that
  dmix period 256 cured a periodic audio-write stall is superseded: on
  2026-11-18 (kernel #61, snes9x2002) audio writes never blocked longer
  than 10 ms at either 1024 or 256, and the remaining missed vblanks come
  from a "slow mode" (the same deterministic run costing 4-5 ms more CPU a
  frame) that shows at both periods and is not the cpuidle states. The
  period is back at 1024 (n72-alpine 0300a8d). Cause still open: a perf
  run with PMU counters, fast vs slow run. Heavy scenes (Gothicvania's title:
  ~22.8 ms a frame, ~44 fps) are core-bound: the core alone needs 13.8 ms
  a frame there (retrobench from that state), so 60 fps needs a faster
  SNES renderer, not frontend tuning. See "Profiling the heavy SNES scene".
- Start-up: libudev-zero walks ~600 legacy pty entries several times.
- Core .info files are not shipped (0012 covers the crash they caused).

### Profiling the heavy SNES scene (2026-11-17)

No perf kernel for #58, so `tools/n72prof.c` (LD_PRELOAD sampler:
ITIMER_PROF at the kernel's tick, pc/lr/tid per sample) and
`tools/n72prof.py` (symbols from the unstripped builds, segment-aware).
Gothicvania's title scene, 19,811 samples: core 64% (DrawTile16 23%,
DrawBackground 10%, S9xUpdateScreen 8%), libc 15% (memset 5.6% from the
core's z-buffer line clears, ioctl 4.5%, memcpy 3.4% = gl1's row copy of
the 2048-byte-pitch frame), RetroArch 11% (sinc 5.6%, input ~2.5%),
n72-gles 9% (gl_update_bstate 5.7%: per draw call).
Tried and dropped (equal-quality rule, measured on the device):
- core z-buffer fills by word stores: frames bit-identical, but 0.3-0.5 ms
  slower (memory-bound stores; the change also loses the PGO profile).
- gl1 overlay pictures in one texture, one draw (0016, reverted): 0.3 ms
  saved, but 873 pixels at button outlines differ by up to 7/255.
Asked for (n72-gles, native runner session): GL_EXT_unpack_subimage, so
gl1 need not copy each frame row by row (~0.8 ms); patch 0016 now uses it
(the number 0016 above was the overlay attempt, reverted before this one).
`retrobench` takes `RETROBENCH_STATE` (a RetroArch .state, uncompressed)
and `RETROBENCH_CRC` (a checksum of all frames, for equal-output checks),
`RETROBENCH_OPT` (core options), `RETROBENCH_PAD` (buttons held over frame
ranges) and `RETROBENCH_SHOT` (the last frame, to check where a run is);
NES in play (2026-11-17): RoboRun level 1 needs `fceumm_region=PAL` and
`RETROBENCH_PAD="200-210:4;300-310:3"` (Up, Start): fceumm alone 17.2-17.3
ms per frame standing or walking, against 20 ms at PAL's 50 fps (title
15.8 ms, the region-error screen 14.2 ms, where the earlier NES numbers came
from); not yet measured end to end in RetroArch.
`tools/variants-gcc.sh try CORE NAME` builds a test core beside the release.

## Build

    sh n72-retro/build.sh [STEP...]

On the Mac, with the cross gcc of `n72-alpine/toolchain` (its README;
`N72_CC=clang` for clang). Until 2026-11-22 this ran in the n72-alpine
container: clang for RetroArch and most cores, Alpine's gcc 15.2 under qemu
for the tuned ones. The measurements below are of those builds.

Default steps: `retroarch`, `gambatte`, `snes9x2005`, `quicknes`, `picodrive`,
`gpsp`, `pcsx_rearmed`, `mame2003_plus`, `kit` (`fceumm` and `snes9x2002`
remain opt-in steps; `kit-gpl` / `apk-gpl` package only the GPL-compatible
subset for public distribution). `vkit` packs build variants (see "Core build
tuning"). Pinned sources are shallow clones in `build/alpine/src/retro`. Each
build runs in a copy under `build/n72-retro/work`. Results go to
`build/n72-retro/out` (and `out-gpl`, stripped) and `build/n72-retro/debug`
(unstripped). `kit` packs `build/n72-retro/n72-retro-kit.tar.gz`, which unpacks
into `/root/retro` on the device; `kit-gpl` packs `n72-retro-kit-gpl.tar.gz`.

RetroArch 1.22.2 configuration: `gl1` (OpenGL ES 1.1 over KMS/GBM on
`n72-gles`) and `n72scaler` (V4L2 M2M hardware scaler + KMS planes), ALSA,
threads, the command port, RGUI for debugging, and udev input (`libudev-zero`,
patch 0004). The build links against `../n72-gles` (headers and
`build/libn72gles.so.1`, or `build-clang/` with `N72_CC=clang`).

## RetroArch patches (`patches/retroarch`)

The patches are made from the `n72` branch of the worktree
`build/alpine/src/retro/RetroArch-n72`: `git format-patch v1.22.2..n72`.

- 0001 `--enable-opengles1`: gl1 on `GLES/gl.h`, built without
  gl_common or glsym (as vitaGL is), plus an ES 1.1 context from the drm
  context (`EGL_OPENGL_ES_BIT`, client version 1). Formats are the way ES
  wants them: the internal format equals the format, BGRA comes through
  EXT_texture_format_BGRA8888, and there are no row lengths and no
  glReadBuffer. The frame path is our own. RGB565 stays 16 bits and
  XRGB8888 goes up as BGRA, with no CPU conversion. The power-of-two
  texture is made once per size and cleared, and each frame replaces only
  its own rectangle (n72-gles keeps such a texture in its twiddled layout).
  Rows are packed only when the core's pitch fits no unpack alignment. The
  opaque frame is drawn without blending; the X byte is undefined.
- 0002 Screen orientation by the display: `screen_orientation` 1 (90) or 3
  (270) sets the primary plane's DRM `rotation` (n72-clcd turns RGB
  layers in hardware), and the frame buffers become landscape. Nothing is
  turned on the GPU. Restoring the CRTC switches the plane off and
  straightens it first. A new orientation takes effect at the next video
  init.
- 0003 KMS devices are tried in name order (card0 first). A device whose
  DRM master another program holds (n72-ui on card1) is passed over.
- 0004 udev: every finger on a touch screen is a pointer (index 0, 1, ...,
  plus `RETRO_DEVICE_ID_POINTER_COUNT`). That's what input overlays need to
  hold the d-pad and press a button at the same time. Upstream gave a touch
  screen one pointer; its experimental `UDEV_TOUCH_SUPPORT` isn't built, and
  its pointer case breaks out before its switch anyway. The contacts come
  from MT protocol B (slots), MT protocol A (one `SYN_MT_REPORT` per
  finger, as Zephyr2 and n72-ui's "n72-ui touch" uinput device send) or
  single touch. Positions turn with the screen orientation, because the
  panel's axes don't turn with the picture. Touch screens are also opened
  at start-up, not only on hotplug. libudev-zero ships in the kit
  (`/root/retro/lib`, LD_LIBRARY_PATH in the scripts), not as a system package.
- 0006 The CRTC goes off before the plane turns: the console's upright buffer
  on layer 0 can't be shown turned, and the iPod refused the rotation.
  udev also skips pointers another program has grabbed (n72-ui grabs
  Zephyr2), so pointer #0 is "n72-ui touch".
- 0005 `RETROARCH_DRM_DRIVER=n72-clcd` picks the KMS device by its DRM
  driver's name (layer 0). Card numbers aren't stable across kernels, so
  the scripts set it.
- 0007, 0009, 0011 `RETROARCH_N72_TIMING=1`: per-stage frame timing on
  stderr (video stages, core run and audio flush, the audio write).
  0008 says why udev input init failed. 0013 `RETROARCH_N72_TOUCHLOG`
  logs each touch. 0014 `check_window` reports the turned frame buffer
  size. 0015 draws the overlay in gl1. 0016 uploads a frame wider in
  memory than on screen in place (`GL_EXT_unpack_subimage`). 0017 is the
  faster 16-bit sinc path (see below). 0018 caches `glTexParameteri` and
  uses `glColor4f` on GLES 1.1. 0019 writes to ALSA before waiting and
  skips redundant dmix `hwsync`. 0020 wires `lis3lv02d` sysfs
  accelerometer readings to the libretro sensor API. 0021 adds the
  `n72scaler` V4L2 M2M hardware scaler + KMS video driver.

Device tests (phase 1): `/root/retro/play.sh CORE ROM [SECS]` with
`play.cfg` (gl1 + kms, vsync, ALSA, orientation 1). Things to check first:

- RetroArch opens n72-clcd (layer 0), not n72-clcd-shell (patch 0005).
- The 480x320 frame buffer is accepted with ROTATE_90.
- The picture shows on layer 0 under n72-ui's layer 1.
- XRGB8888 cores (gambatte) draw opaque.
- `N72_GLES_LOG_UPLOADS=1` shows one sub-image upload per frame.
- Touch: `[udev] Touch screen "n72-ui touch": multi-touch, protocol A`, and
  the touch direction matches the picture's turn (the mapping follows DRM's
  counter-clockwise 90; if it comes out mirrored, swap the 90 and 270
  cases in `udev_abs_to_full`).

## Build notes

- clang's integrated assembler rejects pre-UAL ARM syntax (`ldmeqfd`,
  `stmneia`), so with `N72_CC=clang` pcsx_rearmed and picodrive use GNU as
  (`-fno-integrated-as`; `armv6-…-as` links to `arm-none-eabi-as`).
- musl's loader cannot apply text relocations, so `put_core` refuses any
  core with TEXTREL. Two ARMv6 assembly paths loaded absolute addresses and
  are patched to load them PC-relative: pcsx_rearmed's dfsound `load_varadr`
  (`patches/pcsx_rearmed/0001`) and picodrive's mixer `filter`
  (`patches/picodrive/0002`).
- musl cannot load initial-exec TLS from a dlopen()ed library either.
  mame2003-plus's ST-V video forced that model (`patches/mame2003_plus/0001`:
  glibc only), so `put_core` also refuses any core with TLS_TPOFF.
- picodrive builds its Cyclone 68000 generator with the host compiler
  (`CYCLONE_CC`, from `HOSTCC`, default `cc`). Pass CC through the environment only, or the sub-make
  gets the cross compiler.
- picodrive's Makefile took "clang" to mean Apple's ld64 (`-Wl,-map`); patch
  0001 decides by OS (`uname -s`) instead.
- Checked under `qemu-arm -cpu arm1176`: every core loads and initialises.

## Overlays (phase 2)

RetroArch's own "flat" gamepads (libretro/common-overlays, CC-BY-4.0), one
layout per system, picked by n72-retro-launch. (Our own Material You pad,
tools/mkoverlay.py, was removed on 2026-11-17: the user keeps RetroArch's
overlays.)

## Launching a game

`n72-retro-launch [--rot 90|270] [--core NAME] [--video gl1|n72scaler] ROM` picks
the core from the file type (NES, GB/GBC, SNES, Mega Drive/SMS/GG/32X, GBA,
PS1 cue/chd/pbp, arcade zip). It turns the picture to n72-ui's landscape
side (n72-ui's 90/270 equal DRM's on both layers, so screen_orientation is
1 or 3), selects `gl1` (default) or `n72scaler` (`N72_RETRO_VIDEO`), and takes
RetroArch's flat overlay for the core's system. It runs RetroArch with
`play.cfg` plus `/run/n72-retro.cfg`, invoked by `n72-ui`'s Games launcher.

## Device results (2026-11-14, night; panel off, speaker muted)

Speed runs (`benchall.sh 1800`, null video, unthrottled; ms per frame, CPU
time; with ALSA = core + resampler + ALSA):

| Core | Game | core only | with ALSA | peak RSS |
|---|---|---|---|---|
| fceumm | RoboRun (NES) | 20.0 | 22.7 | 14 MiB |
| gambatte | µCity (GBC) | 7.1 | 9.2 | 14 MiB |
| snes9x2005 | Gothicvania (SNES) | 5.7 | 7.7 | 20 MiB |
| gpsp | Blind Jump (GBA) | 9.9 | 11.5 | 29 MiB |
| pcsx_rearmed | Quake PSX (PS1) | 6.3 | 7.9 | 28 MiB |

These are preliminary. With null video nobody presses a button, so SNES and
PS1 probably sat on title or boot screens. fceumm at 20 ms on a NES game is
far too slow for this CPU and needs looking into (build flags, a profile).
The ALSA path costs 1.6–2.5 ms per frame.

On layer 0, all five ran through gl1/GLES 1.1 with no errors:
- The device was picked by name (n72-clcd).
- Each frame is one RGB565 sub-image upload into a twiddled 256x256 texture.
- The display turns a 480x320 picture.
- Touch comes from "n72-ui touch".
- The plane is straight again afterwards (debugfs `rotation=1` means
  DRM_MODE_ROTATE_0).

Frame rate wasn't measurable: the panel was off, so 20 Hz vblank fallback.
Next, with the panel lit: fps, the picture's direction, touch direction
on the overlay. `tools/n72rot.c` (static) prints or sets layer 0's
rotation.

### Frame rate on the lit panel (2026-11-14, `fpsbench.sh`)

Layer 0, gl1/GLES 1.1, vsync, ALSA with audio sync, overlay on (fps over 900
frames, start-up left out):

| Core | fps |
|---|---|
| fceumm (NES) | 30.3 |
| gambatte (GBC) | 36.5 |
| snes9x2005 (SNES) | 20.7 |
| gpsp (GBA) | 30.6 |
| pcsx_rearmed (PS1, Quake boot/title) | 61.5 |

SNES with the overlay off gave 21.6 fps; with audio off as well, 29.5. The
overlay costs nothing measurable. The video path alone misses vblank (more
than 16.7 ms per frame, although the core takes 5.7 ms), and audio sync
costs more on top. Suspects:
- The GPU's fill per frame (a full-screen clear plus the scaled game quad
  on an MBX at ~25 Mpix/s).
- n72-gles waiting for the GPU (`gl_gpu_sync` in the texture upload)
  serializing emulation and rendering.
- Page flip waits in the drm context.

Stage timing (`profile.sh`, `RETROARCH_N72_TIMING=1`, ms per frame, averages):

| Stage | SNES | SNES, audio off | NES |
|---|---|---|---|
| upload | 9.2 | 9.2 | 3.2 |
| draw | 0.15 | 0.15 | 0.15 |
| EGL swap | 0.9 | 0.9 | 0.9 |
| wait, no free buffer | 18.5 | 6.6 | 7.0 |
| outside video (core, audio, frontend) | 19.5 | 17.1 | 21.6 |
| GPU render (N72_GLES_STATS, synchronous) | 4.2 | | 4.3 |

1. n72-gles `gbm_surface_has_free_buffers` counts only FREE bos. Mesa
   counts every bo the client hasn't locked, so with three buffers
   RetroArch blocks for a flip every frame.
2. The RGB565 sub-image upload costs 3–9 ms: per-pixel writes into an
   uncached, twiddled store, plus possibly a GPU sync.
3. SNES with audio off spends 17 ms outside video, against 5.7 ms with
   null video. That needs perf.

### Fixes and the next limits (perf kernel k39perf, 2026-11-14)

An `n72-gles` streaming update brought Mesa-style `has_free_buffers`, the EGL
render buffer taken when a frame begins, word-sized writes into the
twiddled store, and no GPU wait unless the frame in flight uses the
texture. Tried on the device for RetroArch only
(`/root/retro/lib-test`):
- upload 9.2 -> 1.7 ms
- "wait, no free buffer" 20 -> 0 ms
- the period stays 50 ms: RetroArch now waits ~28 ms for the *previous*
  page flip. A flip completes about one vblank later than "GPU done, then
  the next vblank" (on the `n72-clcd`/atomic-commit side: implicit MBX
  fence wait and commit timing).

perf (`perfprof.sh`, cpu-clock, old n72-gles):

| | SNES | NES |
|---|---|---|
| core | 44% (DrawTile16 14, DrawBackground 8, S9xUpdateScreen 7) | 57% (RefreshLine 16, X6502_Run 15) |
| n72-gles | 24% (the texture store loop; fixed above) | 11% |
| kernel | 13% (path lookups, kernfs: some file is read every frame) | 15% |
| musl memset/memcpy | 10% | 6% |
| retroarch | 6% (sinc resampler 3.4) | 8% (sinc 5) |

The null-video benchmark understates the cores: they skip rendering when
there's no video. With rendering, SNES needs about 13 ms of core time per
frame. Even after the n72-gles fixes and a flip that lands on time, a
frame costs ~24 ms of CPU in total, so 30 fps, not 60. Next on the CPU:
- find and remove the per-frame file accesses (`strace -c`)
- build the cores for speed (flags, PGO)
- see who calls memset/memcpy per frame

### RetroArch's own overlays (default since 2026-11-14)

At the user's request the launcher uses RetroArch's own "flat" gamepads
from libretro/common-overlays (CC-BY-4.0; shallow clone in
`build/alpine/src/retro/common-overlays`, shipped in the kit as
`overlays/flat` with `COPYING` and `SOURCE`), one layout per system:
snes9x2005 snes, fceumm nes, gambatte gameboy, gpsp gba, picodrive genesis
(sms for .sms/.gg/.sg), pcsx_rearmed psx, mame2003-plus arcade. Each has
landscape A/B, portrait and hidden layouts, which the overlay's own top
buttons switch between, plus a RetroArch menu button.
`input_overlay_auto_scale` keeps the 16:9-designed images' shape on 3:2.
Our own Material You pad was removed (2026-11-17): the user keeps
RetroArch's overlays.

### Settings: RetroArch's own menu (RGUI)

At the user's choice, settings go through RetroArch's menu. The flat
overlays' top-centre button opens it. The overlay stays up in the menu, so
its d-pad and A/B drive it, and taps on entries work too
(`menu_pointer_enable`). Settings persist in
`/root/.config/retroarch/retroarch.cfg`, seeded once from
`tools/defaults.cfg` (auto save and load of state, so Home doesn't lose
your place; `quit_press_twice` off) and saved on exit. Each launch forces
only what this device needs (`/run/n72-retro.cfg`): `gl1` on KMS (or
`n72scaler`), the screen side, udev input, ALSA (`hw:0,0` at the core's
native rate when local audio is active and idle, falling back to `n72out`
for Bluetooth or `N72_RETRO_DMIX=1`), RGUI, the command port, and the
system's overlay.

Patch 0012: RetroArch crashed at the first GET_STATUS on the command port.
Without core `.info` files a core_info exists with `system_id` NULL, and
strlcpy read from it. Under qemu now: GET_STATUS replies, MENU_TOGGLE works,
and QUIT exits cleanly (exit 0; `quit_press_twice` off).

## Measuring (phase 0)

On the device: `/root/retro/corebench.sh CORE ROM [FRAMES]` prints wall and
CPU ms per frame, with audio off and with ALSA, plus peak RSS. 60 Hz
systems need well under 16.7 ms, because video upload and presentation
still come on top (phase 1).

### Recheck, panel lit (2026-11-14, frame interrupts ~60/s throughout)

- Old n72-gles (`.prev`): SNES period 46–48 ms, upload 9.2 ms, "wait, no
  free buffer" 17 ms. The buffer wait was real.
- New n72-gles (system, merged): the run failed with "Cannot initialize
  input driver" (the same binary and config had worked with the old lib).
  Not measured yet; look at the udev input init first.
- strace over 300 frames: ~3,000 walks through /sys (`/sys/dev/char`,
  `/sys/devices/virtual/tty`, ...) and repeated sysfs reads for the sound
  card (`controlC0`). That's libudev-zero enumerating devices again and
  again (RetroArch's udev input/joypad hotplug), and the source of the 13%
  kernel time. Next: find which RetroArch call re-enumerates per frame
  (udev joypad hotplug poll with libudev-zero), and fix it at the root.

### Re-test, panel lit, merged n72-gles (2026-11-14)

The "Cannot initialize input driver" failures came from the test script,
not n72-gles. It put `/usr/lib` before `/root/retro/lib`, so RetroArch
loaded eudev's `libudev.so.1`, which finds no devices without udevd. With
the bundled libudev-zero first, and frame interrupts ~59/s throughout:

| ms per frame | SNES | NES |
|---|---|---|
| frame period | 24.0 (~41.6 fps) | 26.5 (~37.7 fps) |
| whole video step (upload 1.8–2.2) | 3.5 | 3.9 |
| core + audio | 20.5 | 22.7 |

(Old n72-gles, same conditions: SNES 46.5–47.8 ms per frame, video 27 ms.)

There's no per-frame file waste. The `/sys` walks are start-up enumeration:
libudev-zero walks `/sys/dev/char` (~600 entries, mostly legacy BSD ptys)
about five times, several seconds of start-up. The video path is done; the
cores (plus audio) are the whole limit now. Next: core build tuning (clang
vs gcc, -O3, PGO, ARM1176 specifics), and the resampler's cost without
lowering its quality.

### Release cores

Current GCC 16 defaults in `build.sh` (without PGO, since GCC 15.2 `.gcda`
profiles are incompatible with GCC 16):
- `retroarch`: `-Os + LTO`
- `snes9x2002`, `quicknes`, `gpsp`: `-O3 + LTO`
- `gambatte`: `-O3`
- `pcsx_rearmed`: `-O2` (`CFLAGS_OPT=-O2`, preventing upstream `-Ofast`)
- `picodrive`, `mame2003_plus` (plus opt-in `fceumm`, `snes9x2005`): `-O2`

`tools/variants-gcc.sh release` still supports `pgo-gcc<major>/` overrides
when new GCC 16 profiles are trained (`build.sh` also picks up `pgo-gcc<major>/`
when present). Unless `N72_CC=clang` is passed, every build uses the cross GCC.

### SNES & NES defaults (`snes9x2002` and `quicknes`)

`n72-retro-launch` starts SNES files with `snes9x2002` and NES files with
`quicknes` by default (`--core snes9x2005` / `--core fceumm` remain supported
when built explicitly). `snes9x2002` is built with its ARM renderer (`ARM_ASM=1`,
without the assembly CPU and SPC700), GCC 16 `-O3 + LTO`, and
`patches/snes9x2002/0001`: upstream's inline asm writes registers it
declares as input-only operands, which crashed the -O3 build
(`tools/asmcheck.py` finds them, `tools/asmfix.py` made the patch).
Gothicvania on the device (kernel #59, musl 1.2.6-r50), ms of CPU per
frame, with frames identical to snes9x2005's:

| build | play (trained) | held-out play |
|---|---|---|
| snes9x2005 (-O3 + PGO) | 17.82 | 17.97 |
| snes9x2002 -O2 | 11.55 | 12.54 |
| snes9x2002 -O3 | 11.73 | 11.82 |
| snes9x2002 -O2 + PGO (installed) | 11.03 | 11.42 |
| snes9x2002 -O3 + PGO | 11.12 | 11.59 |

snes9x2002 in C (`ARM_ASM=0`) is no faster (17.8) and draws the outer 3
columns differently. Its save states are not snes9x2005's (431412 bytes
against 529140): they are kept in their own folder ("Snes9x 2002"). Back
to snes9x2005 on the device: `cp -p /root/retro/n72-retro-launch.s05
/root/retro/n72-retro-launch`. The PGO training ran under qemu
(`pgotrain.sh`, see its header): the counts are the device's.
QuickNES (also in `SOURCES.md`) replaced `fceumm` as the default NES core
(3.2 ms against fceumm's 14; `--core fceumm` remains available when built
for games requiring PAL/uncommon mappers).

### LTO + PGO (2026-11-17, kernel #61)

`variants-gcc.sh lto-gen`, `pgotrain.sh` with `PGO_LEVELS` (under qemu),
then `lto-use`. Frames identical to the installed cores on every scene.
Device, ms of CPU per frame (2 interleaved rounds, shortened windows: only
comparable within this table); inst = the installed build:

| core | build | trained | held-out |
|---|---|---|---|
| snes9x2002 | inst (-O2 + PGO) | 11.25 | 11.82 |
| snes9x2002 | -O2 + LTO + PGO | 10.69 | 10.93 |
| snes9x2002 | -O3 + LTO + PGO | 10.40 | 10.42 |
| snes9x2005 | inst (-O3 + PGO) | 18.08 | 17.93 |
| snes9x2005 | -O2 + LTO + PGO | 19.76 | 20.86 |
| snes9x2005 | -O3 + LTO + PGO | 20.33 | 20.85 |
| fceumm | inst (-O3 + PGO) | 16.49 | 15.98 |
| fceumm | -O2 + LTO + PGO | 16.75 | 16.84 |
| fceumm | -O3 + LTO + PGO | 18.54 | 18.40 |

LTO helps only snes9x2002 (its hot renderer is assembly, out of LTO's
reach); on the C cores the cross-file inlining makes them slower, probably
the 16 KiB I-cache. snes9x2002 -O3 + LTO + PGO is the release build since (the user's choice);
the others stay as they were.

## Kits: how to make and unpack them

Kits hold only `retro/...`, owned by root. `build.sh kit` (or `kit-gpl`) runs on
the Mac and packs with `n72-alpine/toolchain/roottar.py`, which writes every
entry as 0:0, leaves out macOS metadata and refuses `.`, `./...` and `root`
entries. Unpack kits with
`tar xzf KIT -C /root`. Never make a kit with the Mac's own tar, and never
let one contain `./` or `./root/`. Unpacked as
root at `/`, such entries give `/` and `/root` the archive's owner and
modes. On 2026-11-14 a Mac-made kit (uid 501) did exactly that, and
Dropbear refused every key until `/root` was root-owned again.

## Core build tuning (2026-11-14, kernel #39)

`retrobench` (`tools/retrobench.c`) runs a core alone, with video
reported enabled so it renders every frame; picture and sound go nowhere.
`tools/variants.sh` (cross gcc by default, `N72_CC=clang` for clang) and
`tools/variants-gcc.sh` (the cross gcc; built in a chroot under qemu with
Alpine's armhf gcc 15.2 until 2026-11-22) build variants
that differ only in flags; `build.sh vkit` packs them, and
`variantbench.sh` runs them (1,200 frames after 300 of warm-up; CPU ms per
frame):

| variant | snes9x2005 (Gothicvania) | fceumm (RoboRun) |
|---|---|---|
| base: clang -O2 | 16.7 | 18.1 |
| clang -O2, no -fno-builtin | 16.8 | 18.1 |
| clang -O3 | 15.1 | 23.3 |
| clang -O3, builtins | 16.1 | 19.4 |
| clang -O3, builtins, aligned word access | 15.3 | |
| gcc -O2 | 14.8 | 16.6 |
| gcc -O3, builtins | 15.2 | 20.7 |

gcc -O2 is fastest for both (SNES −11%, NES −8%). -O3 makes fceumm much
slower, probably because the bigger code no longer fits the ARM1176's
16 KB instruction cache. Dropping `-fno-builtin` doesn't help.

PGO: the -O3 gcc build was trained with `pgotrain.sh` (2,400 frames each,
the same games as the benchmark, so the gains may be flattered). The
profiles are in `build/n72-retro/pgo`; `variants-gcc.sh pgo-use` builds
from them:

| variant | snes9x2005 | fceumm |
|---|---|---|
| gcc -O2 | 14.7 | 16.5 |
| gcc -O2 + PGO | 14.5 | 15.9 |
| gcc -O3, builtins + PGO | **13.9** | **15.1** |

With profiles, -O3 wins: against the clang -O2 release that's −17% for
both cores. gambatte (µCity) with gcc -O2: 4.07 ms against clang -O2's
4.41 (−8%).

(These variants were built in the container. Since 2026-11-22
`tools/variants-gcc.sh` runs on the Mac with the cross gcc.)

### On screen with the tuned cores (2026-11-14, kernel #39)

Kit: gcc/PGO cores, `play.cfg` with sound to `n72out` (S16_LE, 44.1 kHz).
Panel lit, ~58–60 frame interrupts/s, sound on, overlay on:

| | before (clang, ALSA "default") | now |
|---|---|---|
| SNES (Gothicvania) | 24.0 ms (~41.6 fps) | 21.1 ms (~47.4 fps) |
| NES (RoboRun) | 26.5 ms (~37.7 fps) | 22.8 ms (~43.9 fps) |
| GBC (µCity) | – | 16.67 ms, locked 60 fps |

*(2026-11-14 historical note: under GCC 15.2 vs clang 22, gpsp and
pcsx_rearmed measured 7.30/7.33 and 2.82/2.81 ms; today `build.sh` builds
gpsp at GCC 16 `-O3 + LTO` and pcsx_rearmed at GCC 16 `-O2`.)* What's
left: SNES core 13.9 ms plus ~4 ms of audio and frontend outside video,
plus 3.2 ms of video.

### 16-bit audio path (RetroArch patch 0010)

The flush's float path cost ~2.2 ms per SNES frame: s16 to float, the
NORMAL Kaiser sinc in C floats on the VFP11, then float to s16 for
`n72out`. Patch 0010 runs the same filter in integers (Q30 coefficients,
64-bit sums, rounding) whenever nothing needs floats: 16-bit output,
unity gain, no DSP filter, no mixer. Quality, from
`tests/sinc_s16_quality.c` (host and ARM1176 under qemu give the same
results):

| tone | level | THD+N, float path | THD+N, 16-bit path |
|---|---|---|---|
| 100 Hz | -1 dBFS | -71.2 dB | -71.3 dB |
| 1 kHz | -1 dBFS | -66.1 | -66.1 |
| 5 kHz | -1 dBFS | -66.1 | -66.1 |
| 12 kHz | -1 dBFS | -61.5 | -61.5 |
| 100 Hz .. 12 kHz | -40 dBFS | -51.3 .. -54.3 | -52.8 .. -55.3 (rounding, not truncation) |

A log sweep from 20 Hz to 15.5 kHz differs by at most 1 LSB between the
paths, so there's no added aliasing or imaging. `tests/sinc_s16_test.c` gives
the same 1 LSB over 882k samples of tones and noise. The THD+N figures
are the NORMAL filter's own; the quality setting is unchanged.

Against an ideal reference (`tests/sinc_s16_vs_ideal.c`: the same filter,
from its own tables, in double precision and unquantized), SNR:

| input | float path | 16-bit path |
|---|---|---|
| 1 kHz, -1 dBFS | 91.1 dB | 97.2 dB |
| 10 kHz, -1 dBFS | 91.1 dB | 97.0 dB |
| log sweep 20 Hz..15.5 kHz, -3 dBFS | 88.9 dB | 94.9 dB |
| music (Gothicvania's SNES audio, 15 s, captured with retrobench `RETROBENCH_AUDIO`) | 82.1 dB | 88.1 dB |

The 16-bit path is ~6 dB closer to ideal: RetroArch's float-to-16
conversion truncates, a half-step bias, while this path rounds.

On the iPod (#46, panel lit, sound on): the log confirms the 16-bit path.
The audio flush went 2.2 -> 1.75 ms per SNES frame; SNES 20.9 -> 20.7 ms
per frame, NES 22.8 -> 22.5-23.1. The resampler was a smaller part of the
flush than estimated. Patch 0011 times the driver's write alone, in wall
and CPU time, to see whether the rest is ALSA (plug, dmix) work or blocking.

### Frontend CPU (2026-11-18/19)

Measurements on kernel #61, snes9x2002, Gothicvania:

| Change | Measured on the iPod | Landed |
|---|---|---|
| 0017: 16-bit sinc reads windows from the input, one SMLAWB a tap, PLD of the next row | resample 0.97 -> 0.61 ms/frame (32040 Hz), 1.19 -> 0.78 (48000 Hz); bit-identical (1630 runs, ARM and C kernels) | yes |
| `input_max_users = "1"` (forced in `/run/n72-retro.cfg` by the launcher) | input-poll + sys-input ~0.70 -> ~0.35 ms/frame | yes |
| 0019: ALSA write first, wait only on EAGAIN, skip redundant dmix hwsync | SYNC_PTR 11.5 -> 9.2 per frame | yes |

RetroArch's buffer under dmix is 3 periods (3072 frames at 1024); no
audio write blocked longer than 10 ms at 1024 or 256 (`hw:0,0` at native
core rate further bypasses dmix when local audio is idle).
