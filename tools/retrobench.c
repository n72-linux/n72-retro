/* SPDX-License-Identifier: MIT */
/*
 * retrobench: how long a libretro core takes per frame, alone.
 *   retrobench CORE.so CONTENT [FRAMES] [WARMUP]
 * Loads the core and the content, runs WARMUP frames (default 300), then
 * FRAMES more (default 1800) and prints wall and CPU (this thread) time per
 * frame. Video and audio are reported enabled (GET_AUDIO_VIDEO_ENABLE = 3),
 * so the core renders every frame as it would under RetroArch; frames and
 * samples go nowhere. No input, so games stay in their title or demo loops
 * (the same for every build being compared). System and save directories:
 * /root/retro/system and /tmp/retrobench.
 * RETROBENCH_STATE=FILE: that save state (RetroArch's .state/.state.auto,
 * whose "RASTATE" wrapper is skipped) is loaded first, so a scene can be
 * measured (e.g. the heavy one a game was left in).
 * RETROBENCH_OPT="key=value;key=value": those core options (GET_VARIABLE),
 * the core's defaults for the rest (e.g. fceumm_region=PAL).
 * RETROBENCH_PAD="FROM-TO:ID[+ID];...": port 0's joypad buttons (libretro
 * RETRO_DEVICE_ID_JOYPAD_* numbers, START 3, A 8, B 0, RIGHT 7) held from
 * frame FROM to TO (frames counted from the first retro_run, warm-up
 * included), so a run can get past a title screen into play.
 * RETROBENCH_SHOT=FILE: the last frame drawn, as "W H BYTESPP\n" then its
 * rows (to see where a run ended up; not for timed runs).
 */
#define _GNU_SOURCE
#define _GNU_SOURCE
#include <dlfcn.h>
#include <signal.h>
#include <ucontext.h>
#include <unistd.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include "libretro.h"

#ifndef RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE
#define RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE (47 | RETRO_ENVIRONMENT_EXPERIMENTAL)
#endif

static const char *sysdir = "/root/retro/system", *savedir = "/tmp/retrobench";
static unsigned long frames_seen, samples_seen;
static int crc_on;		/* RETROBENCH_CRC: a checksum of every frame (not timed runs) */
static uint64_t crc = 1469598103934665603ULL;
static unsigned bytes_pp = 2;	/* the core's pixel format (SET_PIXEL_FORMAT) */
static FILE *audio_dump;	/* RETROBENCH_AUDIO=FILE: the core's samples, s16 stereo */

static void log_cb(enum retro_log_level level, const char *fmt, ...)
{
	va_list ap;

	if (level < RETRO_LOG_WARN)
		return;
	va_start(ap, fmt);
	vfprintf(stderr, fmt, ap);
	va_end(ap);
}

static unsigned long frame_no;	/* retro_run calls so far */

static const char *opt_get(const char *key)
{
	static char val[128];
	const char *o = getenv("RETROBENCH_OPT"), *p;
	size_t k = strlen(key);

	for (p = o; p && *p; p = strchr(p, ';') ? strchr(p, ';') + 1 : NULL) {
		if (!strncmp(p, key, k) && p[k] == '=') {
			size_t n = strcspn(p + k + 1, ";");

			if (n >= sizeof(val))
				n = sizeof(val) - 1;
			memcpy(val, p + k + 1, n);
			val[n] = 0;
			return val;
		}
	}
	return NULL;
}

static bool env_cb(unsigned cmd, void *data)
{
	switch (cmd) {
	case RETRO_ENVIRONMENT_GET_VARIABLE: {
		struct retro_variable *v = data;

		v->value = v->key ? opt_get(v->key) : NULL;
		return v->value != NULL;
	}
	case RETRO_ENVIRONMENT_GET_CAN_DUPE:
		*(bool *)data = true;
		return true;
	case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
		*(const char **)data = sysdir;
		return true;
	case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
		*(const char **)data = savedir;
		return true;
	case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
		bytes_pp = *(const enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
		return true;		/* any (frames are only checksummed) */
	case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
		((struct retro_log_callback *)data)->log = log_cb;
		return true;
	case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
		*(int *)data = 3;	/* video and audio wanted: render everything */
		return true;
	default:
		return false;		/* core option defaults, no other services */
	}
}

static void video_cb(const void *data, unsigned w, unsigned h, size_t pitch)
{
	static const char *shot = (const char *)-1;

	frames_seen++;
	if (shot == (const char *)-1)
		shot = getenv("RETROBENCH_SHOT");
	if (shot && data) {	/* (rewritten each frame: the last one stays) */
		FILE *f = fopen(shot, "wb");
		unsigned y;

		if (f) {
			fprintf(f, "%u %u %u\n", w, h, bytes_pp);
			for (y = 0; y < h; y++)
				fwrite((const uint8_t *)data + y * pitch, bytes_pp, w, f);
			fclose(f);
		}
	}
	if (crc_on && data) {	/* FNV-1a of the visible pixels' bytes */
		unsigned y, x;

		crc = (crc ^ w ^ (uint64_t)h << 16) * 1099511628211ULL;
		for (y = 0; y < h; y++) {
			const uint8_t *r = (const uint8_t *)data + y * pitch;

			for (x = 0; x < w * bytes_pp; x++)
				crc = (crc ^ r[x]) * 1099511628211ULL;
		}
	}
}

static void audio_cb(int16_t l, int16_t r)
{
	if (audio_dump) {
		int16_t f[2] = { l, r };
		fwrite(f, 4, 1, audio_dump);
	}
	samples_seen++;
}

static size_t audio_batch_cb(const int16_t *data, size_t frames)
{
	if (audio_dump)
		fwrite(data, 4, frames, audio_dump);
	samples_seen += frames;
	return frames;
}

static void input_poll_cb(void) { }

static struct pad_range { unsigned long from, to; unsigned ids; } *pad;
static size_t npad;

static void pad_parse(void)	/* RETROBENCH_PAD, once */
{
	const char *p = getenv("RETROBENCH_PAD");

	for (; p && *p; p = strchr(p, ';') ? strchr(p, ';') + 1 : NULL) {
		struct pad_range r = { 0, 0, 0 };
		char *e;

		r.from = strtoul(p, &e, 10);
		if (*e != '-')
			continue;
		r.to = strtoul(e + 1, &e, 10);
		if (*e != ':')
			continue;
		while (*e == ':' || *e == '+') {
			unsigned long id = strtoul(e + 1, &e, 10);

			if (id < 16)
				r.ids |= 1u << id;
		}
		pad = realloc(pad, (npad + 1) * sizeof(*pad));
		pad[npad++] = r;
	}
}

static int16_t input_state_cb(unsigned port, unsigned dev, unsigned idx, unsigned id)
{
	size_t i;

	(void)idx;
	if (port || dev != RETRO_DEVICE_JOYPAD || id >= 16)
		return 0;
	for (i = 0; i < npad; i++)
		if (frame_no >= pad[i].from && frame_no <= pad[i].to && (pad[i].ids >> id & 1))
			return 1;
	return 0;
}

static double secs(clockid_t c)
{
	struct timespec ts;

	clock_gettime(c, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

#define SYM(name) do { \
	*(void **)&name = dlsym(h, #name); \
	if (!name) { fprintf(stderr, "retrobench: no %s in the core\n", #name); return 1; } \
} while (0)

/* a crash: the faulting pc and lr, as a library and offset (for llvm-addr2line
 * on the unstripped core) */
static void where(const char *what, unsigned long a)
{
	Dl_info di;

	if (dladdr((void *)a, &di) && di.dli_fname)
		fprintf(stderr, "%s %#lx = %s+%#lx (%s)\n", what, a, di.dli_fname,
			a - (unsigned long)di.dli_fbase, di.dli_sname ? di.dli_sname : "?");
	else
		fprintf(stderr, "%s %#lx\n", what, a);
}

static void on_crash(int sig, siginfo_t *si, void *ctx)
{
	ucontext_t *uc = ctx;

	fprintf(stderr, "signal %d at address %p, frame %lu\n", sig, si->si_addr, frame_no);
	where("pc", uc->uc_mcontext.arm_pc);
	where("lr", uc->uc_mcontext.arm_lr);
	signal(sig, SIG_DFL);
	raise(sig);
}

int main(int argc, char **argv)
{
	void (*retro_set_environment)(retro_environment_t);
	void (*retro_set_video_refresh)(retro_video_refresh_t);
	void (*retro_set_audio_sample)(retro_audio_sample_t);
	void (*retro_set_audio_sample_batch)(retro_audio_sample_batch_t);
	void (*retro_set_input_poll)(retro_input_poll_t);
	void (*retro_set_input_state)(retro_input_state_t);
	void (*retro_init)(void);
	void (*retro_deinit)(void);
	void (*retro_get_system_info)(struct retro_system_info *);
	bool (*retro_load_game)(const struct retro_game_info *);
	void (*retro_unload_game)(void);
	void (*retro_run)(void);
	size_t (*retro_serialize_size)(void);
	bool (*retro_unserialize)(const void *, size_t);
	struct retro_system_info si;
	struct retro_game_info gi = { 0 };
	unsigned long frames, warmup, i;
	double w0, c0, w1, c1;
	void *h, *buf = NULL;

	if (argc < 3) {
		fprintf(stderr, "usage: retrobench CORE.so CONTENT [FRAMES] [WARMUP]\n");
		return 2;
	}
	frames = argc > 3 ? strtoul(argv[3], NULL, 0) : 1800;
	warmup = argc > 4 ? strtoul(argv[4], NULL, 0) : 300;
	{
		struct sigaction sa;

		memset(&sa, 0, sizeof(sa));
		sa.sa_sigaction = on_crash;
		sa.sa_flags = SA_SIGINFO;
		sigaction(SIGSEGV, &sa, NULL);
		sigaction(SIGBUS, &sa, NULL);
		sigaction(SIGILL, &sa, NULL);
	}
	mkdir(savedir, 0755);
	if (!(h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL))) {
		fprintf(stderr, "retrobench: %s\n", dlerror());
		return 1;
	}
	SYM(retro_set_environment); SYM(retro_set_video_refresh);
	SYM(retro_set_audio_sample); SYM(retro_set_audio_sample_batch);
	SYM(retro_set_input_poll); SYM(retro_set_input_state);
	SYM(retro_init); SYM(retro_deinit); SYM(retro_get_system_info);
	SYM(retro_load_game); SYM(retro_unload_game); SYM(retro_run);
	SYM(retro_serialize_size); SYM(retro_unserialize);

	pad_parse();
	retro_set_environment(env_cb);
	retro_init();
	retro_set_video_refresh(video_cb);
	retro_set_audio_sample(audio_cb);
	retro_set_audio_sample_batch(audio_batch_cb);
	retro_set_input_poll(input_poll_cb);
	retro_set_input_state(input_state_cb);

	memset(&si, 0, sizeof(si));
	retro_get_system_info(&si);
	gi.path = argv[2];
	if (!si.need_fullpath) {
		FILE *f = fopen(argv[2], "rb");
		long n;

		if (!f || fseek(f, 0, SEEK_END) || (n = ftell(f)) < 0) {
			fprintf(stderr, "retrobench: cannot read %s\n", argv[2]);
			return 1;
		}
		rewind(f);
		buf = malloc(n ? n : 1);
		if (!buf || fread(buf, 1, n, f) != (size_t)n) {
			fprintf(stderr, "retrobench: cannot read %s\n", argv[2]);
			return 1;
		}
		fclose(f);
		gi.data = buf;
		gi.size = n;
	}
	if (!retro_load_game(&gi)) {
		fprintf(stderr, "retrobench: the core refused %s\n", argv[2]);
		return 1;
	}
	if (getenv("RETROBENCH_STATE")) {
		FILE *f = fopen(getenv("RETROBENCH_STATE"), "rb");
		unsigned char *st = NULL;
		long n = 0;
		size_t off = 0, len;

		retro_run();	/* (some cores take a state only after a frame) */
		frame_no++;
		if (!f || fseek(f, 0, SEEK_END) || (n = ftell(f)) <= 0 || fseek(f, 0, SEEK_SET) ||
		    !(st = malloc(n)) || fread(st, 1, n, f) != (size_t)n) {
			fprintf(stderr, "retrobench: cannot read the state\n");
			return 1;
		}
		fclose(f);
		len = n;
		/* RetroArch's wrapper: "RASTATE", a version byte, then blocks of
		 * a 4-byte tag and a 4-byte little-endian size; "MEM " is the core's */
		if (n > 16 && !memcmp(st, "RASTATE", 7)) {
			size_t p = 8;

			len = 0;
			while (p + 8 <= (size_t)n) {
				size_t sz = st[p + 4] | st[p + 5] << 8 | st[p + 6] << 16 | (size_t)st[p + 7] << 24;

				if (!memcmp(st + p, "MEM ", 4)) {
					off = p + 8;
					len = sz;
					break;
				}
				p += 8 + ((sz + 7) & ~(size_t)7);
			}
		}
		if (!len || off + len > (size_t)n || !retro_unserialize(st + off, len)) {
			fprintf(stderr, "retrobench: the core refused the state (%zu bytes; it wants %zu)\n",
				len, retro_serialize_size());
			return 1;
		}
		free(st);
	}
	for (i = 0; i < warmup; i++, frame_no++)
		retro_run();
	frames_seen = samples_seen = 0;
	crc_on = getenv("RETROBENCH_CRC") != NULL;
	if (getenv("RETROBENCH_AUDIO"))
		audio_dump = fopen(getenv("RETROBENCH_AUDIO"), "wb");
	w0 = secs(CLOCK_MONOTONIC);
	c0 = secs(CLOCK_THREAD_CPUTIME_ID);
	for (i = 0; i < frames; i++, frame_no++)
		retro_run();
	c1 = secs(CLOCK_THREAD_CPUTIME_ID);
	w1 = secs(CLOCK_MONOTONIC);
	printf("%-28s %6.2f ms/frame wall %6.2f cpu  (%lu frames drawn of %lu, %lu samples)\n",
	       strrchr(argv[1], '/') ? strrchr(argv[1], '/') + 1 : argv[1],
	       (w1 - w0) * 1000 / frames, (c1 - c0) * 1000 / frames,
	       frames_seen, frames, samples_seen);
	if (crc_on)
		printf("frames checksum %016llx\n", (unsigned long long)crc);
	retro_unload_game();
	retro_deinit();
	free(buf);
	return 0;
}
