/* SPDX-License-Identifier: MIT */
/*
 * n72prof.so: a sampling profiler for a program on the iPod, whose kernel
 * has no perf events. LD_PRELOAD it with N72PROF=FILE set:
 *   N72PROF=/root/p.bin LD_PRELOAD=/root/n72prof.so retroarch ...
 * Every ITIMER_PROF tick (the process's CPU time, the kernel's HZ) the
 * thread that ran is stopped and its pc, lr and thread id are recorded; at
 * exit FILE gets "N72Q", the count, then (pc, lr, tid) triples (32 bits
 * each), and
 * FILE.maps a copy of /proc/self/maps, so that the addresses can be put
 * to functions afterwards (tools/n72prof.py with the unstripped binaries).
 * N72PROF_SKIP=SECONDS: no samples for that long (start-up).
 */
#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>
#include <sys/syscall.h>

#define MAX_SAMPLES (1u << 20)

static uint32_t *samples;
static volatile unsigned n;
static char out[512];
static struct timespec start;
static double skip;

static void on_prof(int sig, siginfo_t *si, void *ctx)
{
	ucontext_t *uc = ctx;
	unsigned i;

	(void)sig;
	(void)si;
	if (skip > 0) {
		struct timespec now;

		clock_gettime(CLOCK_MONOTONIC, &now);
		if (now.tv_sec - start.tv_sec + (now.tv_nsec - start.tv_nsec) / 1e9 < skip)
			return;
	}
	i = n;
	if (i >= MAX_SAMPLES)
		return;
	samples[3 * i] = (uint32_t)uc->uc_mcontext.arm_pc;
	samples[3 * i + 1] = (uint32_t)uc->uc_mcontext.arm_lr;
	samples[3 * i + 2] = (uint32_t)syscall(SYS_gettid);	/* (async-signal-safe) */
	n = i + 1;
}

__attribute__((destructor)) static void n72prof_end(void)
{
	struct itimerval off = { { 0, 0 }, { 0, 0 } };
	char path[600], buf[4096];
	FILE *f, *m;
	size_t r;
	uint32_t cnt;

	if (!samples)
		return;
	setitimer(ITIMER_PROF, &off, NULL);
	cnt = n;
	if ((f = fopen(out, "wb"))) {
		fwrite("N72Q", 1, 4, f);
		fwrite(&cnt, 4, 1, f);
		fwrite(samples, 12, cnt, f);
		fclose(f);
	}
	snprintf(path, sizeof(path), "%s.maps", out);
	if ((m = fopen("/proc/self/maps", "r")) && (f = fopen(path, "w"))) {
		while ((r = fread(buf, 1, sizeof(buf), m)) > 0)
			fwrite(buf, 1, r, f);
		fclose(f);
	}
	if (m)
		fclose(m);
}

/* (RetroArch unloads its core before exit, so the maps written at exit
 * lack it: copy /proc/PID/maps from the shell while it runs) */
__attribute__((constructor)) static void n72prof_start(void)
{
	const char *o = getenv("N72PROF"), *s = getenv("N72PROF_SKIP");
	struct sigaction sa;
	struct itimerval it = { { 0, 1000 }, { 0, 1000 } };	/* (rounded up to a tick) */

	if (!o || !*o)
		return;
	unsetenv("LD_PRELOAD");		/* (not in the programs it starts) */
	snprintf(out, sizeof(out), "%s", o);
	skip = s ? atof(s) : 0;
	clock_gettime(CLOCK_MONOTONIC, &start);
	samples = malloc(MAX_SAMPLES * 12);
	if (!samples)
		return;
	memset(&sa, 0, sizeof(sa));
	sa.sa_sigaction = on_prof;
	sa.sa_flags = SA_SIGINFO | SA_RESTART;
	sigemptyset(&sa.sa_mask);
	sigaction(SIGPROF, &sa, NULL);
	setitimer(ITIMER_PROF, &it, NULL);
}
