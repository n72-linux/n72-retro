/* SPDX-License-Identifier: MIT */
/*
 * Host test: RetroArch's sinc resampler (quality NORMAL, Kaiser), float
 * path vs the 16-bit path (resampler_sinc_process_s16), on the same input
 * at SNES's 32040 Hz -> 44100 Hz in 534-frame chunks (one SNES frame each).
 * Float output is converted to 16 bits as RetroArch does (truncation).
 *   cc -O2 -I<RetroArch>/libretro-common/include sinc_s16_test.c \
 *      <RetroArch>/libretro-common/audio/resampler/drivers/sinc_resampler.c \
 *      <RetroArch>/libretro-common/memmap/memalign.c -lm
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <audio/audio_resampler.h>

int main(void)
{
	const double ratio = 44100.0 / 32040.0;
	void *rf = sinc_resampler.init(NULL, ratio, RESAMPLER_QUALITY_NORMAL, 0);
	void *rs = sinc_resampler.init(NULL, ratio, RESAMPLER_QUALITY_NORMAL, 0);
	enum { CH = 534, CHUNKS = 600 };
	static int16_t in[CH * 2];
	static float inf[CH * 2], outf[CH * 4 * 2];
	static int16_t outs[CH * 4 * 2];
	long n = 0, diffs = 0;
	int maxd = 0, chunk, i;
	double se = 0, sig = 0;
	unsigned seed = 1;

	if (!rf || !rs || !resampler_sinc_s16_capable(rs)) {
		fprintf(stderr, "no resampler or no 16-bit path\n");
		return 1;
	}
	for (chunk = 0; chunk < CHUNKS; chunk++) {
		struct resampler_data d;
		size_t no;

		for (i = 0; i < CH; i++) {	/* two tones near full scale, plus noise */
			double t = (chunk * CH + i) / 32040.0;
			seed = seed * 1103515245u + 12345u;
			double v = 0.55 * sin(2 * M_PI * 440 * t) + 0.35 * sin(2 * M_PI * 9500 * t)
				 + 0.05 * ((int)(seed >> 16 & 0x7fff) / 16384.0 - 1.0);
			in[2 * i] = (int16_t)lrint(v * 32767);
			in[2 * i + 1] = (int16_t)lrint(-v * 0.8 * 32767);
		}
		for (i = 0; i < CH * 2; i++)
			inf[i] = in[i] * (1.0f / 0x8000);
		d.data_in = inf;
		d.data_out = outf;
		d.input_frames = CH;
		d.output_frames = 0;
		d.ratio = ratio;
		sinc_resampler.process(rf, &d);
		no = resampler_sinc_process_s16(rs, in, CH, outs, ratio);
		if (no != d.output_frames) {
			fprintf(stderr, "chunk %d: %zu vs %zu frames\n", chunk, no, (size_t)d.output_frames);
			return 1;
		}
		for (i = 0; i < (int)no * 2; i++) {
			int32_t v = (int32_t)(outf[i] * 0x8000);
			int16_t f = v > 0x7fff ? 0x7fff : v < -0x8000 ? -0x8000 : (int16_t)v;
			int dd = abs(f - outs[i]);
			if (dd > maxd)
				maxd = dd;
			diffs += dd > 1;
			se += (double)dd * dd;
			sig += (double)f * f;
			n++;
		}
	}
	printf("%ld samples: max difference %d LSB, %ld above 1 LSB, difference %.1f dB below the signal\n",
	       n, maxd, diffs, 10 * log10(sig / (se ? se : 1)));
	return maxd > 3;
}
