/* SPDX-License-Identifier: MIT */
/*
 * Quality of the sinc resampler's 16-bit path against the float path
 * (+ RetroArch's float-to-16 conversion), quality NORMAL, 32040 -> 44100 Hz,
 * 534-frame chunks:
 *   1. THD+N of pure tones (100 Hz .. 12 kHz, -1 and -40 dBFS): a sine of
 *      the tone's frequency is fitted to each path's output (least squares,
 *      after the filter has settled); THD+N = residual power / tone power.
 *   2. A log sweep 20 Hz .. 15.5 kHz at -3 dBFS: the two paths' outputs
 *      against each other (aliasing or imaging in one would show here).
 * Exit status 0 when the 16-bit path is never worse than the float path
 * by more than 0.5 dB in (1), and stays within 1 LSB of it in (2).
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <audio/audio_resampler.h>

#define RIN 32040.0
#define ROUT 44100.0
#define CH 534
#define SECS 4

static int16_t *run(int s16, const int16_t *in, size_t frames, size_t *outn)
{
	void *r = sinc_resampler.init(NULL, ROUT / RIN, RESAMPLER_QUALITY_NORMAL, 0);
	int16_t *out = malloc(sizeof(int16_t) * 2 * (frames * 2 + 64));
	float *inf = malloc(sizeof(float) * 2 * CH), *outf = malloc(sizeof(float) * 2 * CH * 4);
	size_t pos = 0, n = 0, i;

	while (pos + CH <= frames) {
		if (s16) {
			n += resampler_sinc_process_s16(r, in + 2 * pos, CH, out + 2 * n, ROUT / RIN);
		} else {
			struct resampler_data d;
			for (i = 0; i < 2 * CH; i++)
				inf[i] = in[2 * pos + i] * (1.0f / 0x8000);
			d.data_in = inf; d.data_out = outf; d.input_frames = CH;
			d.output_frames = 0; d.ratio = ROUT / RIN;
			sinc_resampler.process(r, &d);
			for (i = 0; i < d.output_frames * 2; i++) {
				int32_t v = (int32_t)(outf[i] * 0x8000);
				out[2 * n + i] = v > 0x7fff ? 0x7fff : v < -0x8000 ? -0x8000 : (int16_t)v;
			}
			n += d.output_frames;
		}
		pos += CH;
	}
	sinc_resampler.free(r);
	free(inf); free(outf);
	*outn = n;
	return out;
}

/* THD+N in dB of channel 0, fitting a sine at f (skip the first 2000 frames) */
static double thdn(const int16_t *o, size_t n, double f)
{
	double ss = 0, sc = 0, cc = 0, ys = 0, yc = 0, a, b, res = 0, sig = 0;
	size_t i;
	for (i = 2000; i < n; i++) {
		double w = 2 * M_PI * f * i / ROUT, s = sin(w), c = cos(w), y = o[2 * i];
		ss += s * s; cc += c * c; sc += s * c; ys += y * s; yc += y * c;
	}
	{
		double det = ss * cc - sc * sc;
		a = (ys * cc - yc * sc) / det;
		b = (yc * ss - ys * sc) / det;
	}
	for (i = 2000; i < n; i++) {
		double w = 2 * M_PI * f * i / ROUT, fit = a * sin(w) + b * cos(w), e = o[2 * i] - fit;
		res += e * e; sig += fit * fit;
	}
	return 10 * log10(res / sig);
}

int main(void)
{
	static const double tones[] = { 100, 1000, 5000, 12000 };
	static const double levels[] = { -1, -40 };
	size_t frames = (size_t)(RIN * SECS), nf, ns, i;
	int16_t *in = malloc(sizeof(int16_t) * 2 * frames);
	int ok = 1, t, l, maxd = 0;

	printf("tone      level   THD+N float   THD+N 16-bit\n");
	for (t = 0; t < 4; t++)
		for (l = 0; l < 2; l++) {
			double amp = pow(10, levels[l] / 20) * 32767, df, ds;
			int16_t *of, *os;
			for (i = 0; i < frames; i++)
				in[2 * i] = in[2 * i + 1] = (int16_t)lrint(amp * sin(2 * M_PI * tones[t] * i / RIN));
			of = run(0, in, frames, &nf);
			os = run(1, in, frames, &ns);
			df = thdn(of, nf, tones[t]);
			ds = thdn(os, ns, tones[t]);
			printf("%6.0f Hz %4.0f dB  %8.1f dB   %8.1f dB%s\n", tones[t], levels[l], df, ds,
			       ds > df + 0.5 ? "   <- worse" : "");
			if (ds > df + 0.5)
				ok = 0;
			free(of); free(os);
		}
	{
		double amp = pow(10, -3 / 20.0) * 32767, ph = 0;
		int16_t *of, *os;
		for (i = 0; i < frames; i++) {
			double f = 20 * pow(15500 / 20.0, (double)i / frames);
			ph += 2 * M_PI * f / RIN;
			in[2 * i] = in[2 * i + 1] = (int16_t)lrint(amp * sin(ph));
		}
		of = run(0, in, frames, &nf);
		os = run(1, in, frames, &ns);
		for (i = 0; i < 2 * (nf < ns ? nf : ns); i++) {
			int d = abs(of[i] - os[i]);
			if (d > maxd)
				maxd = d;
		}
		printf("sweep 20 Hz..15.5 kHz, -3 dBFS: paths differ by at most %d LSB\n", maxd);
		if (maxd > 1)
			ok = 0;
		free(of); free(os);
	}
	printf("%s\n", ok ? "16-bit path: no worse than the float path" : "16-bit path: WORSE");
	return !ok;
}
