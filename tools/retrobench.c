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
 */
#define _GNU_SOURCE
#include <dlfcn.h>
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

static bool env_cb(unsigned cmd, void *data)
{
	switch (cmd) {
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
		return true;		/* any: frames are not looked at */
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
	(void)data; (void)w; (void)h; (void)pitch;
	frames_seen++;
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

static int16_t input_state_cb(unsigned port, unsigned dev, unsigned idx, unsigned id)
{
	(void)port; (void)dev; (void)idx; (void)id;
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
	for (i = 0; i < warmup; i++)
		retro_run();
	frames_seen = samples_seen = 0;
	if (getenv("RETROBENCH_AUDIO"))
		audio_dump = fopen(getenv("RETROBENCH_AUDIO"), "wb");
	w0 = secs(CLOCK_MONOTONIC);
	c0 = secs(CLOCK_THREAD_CPUTIME_ID);
	for (i = 0; i < frames; i++)
		retro_run();
	c1 = secs(CLOCK_THREAD_CPUTIME_ID);
	w1 = secs(CLOCK_MONOTONIC);
	printf("%-28s %6.2f ms/frame wall %6.2f cpu  (%lu frames drawn of %lu, %lu samples)\n",
	       strrchr(argv[1], '/') ? strrchr(argv[1], '/') + 1 : argv[1],
	       (w1 - w0) * 1000 / frames, (c1 - c0) * 1000 / frames,
	       frames_seen, frames, samples_seen);
	retro_unload_game();
	retro_deinit();
	free(buf);
	return 0;
}
