/*
 * Both paths of the sinc resampler (quality NORMAL, 32040 -> 44100 Hz)
 * against an ideal reference: the same filter (its own tables) run in
 * double precision with no output quantization. Each path's error is then
 * only its own numeric noise. SNR = reference power / error power.
 * Inputs: 1 kHz and 10 kHz tones (-1 dBFS), a log sweep 20 Hz..15.5 kHz
 * (-3 dBFS), and MUSIC (s16 stereo raw at 32040 Hz, argv[1], if given).
 * Built with the resampler's source included, to reach its tables.
 */
#include "../../build/alpine/src/retro/RetroArch-n72/libretro-common/audio/resampler/drivers/sinc_resampler.c"
#include <stdio.h>

#define RIN 32040.0
#define ROUT 44100.0
#define CH 534

/* the reference: resampler_sinc_process_c_kaiser in double, own state */
static size_t ref_run(const int16_t *in, size_t frames, double *out)
{
	rarch_sinc_resampler_t *r = resampler_sinc_new(NULL, ROUT / RIN, RESAMPLER_QUALITY_NORMAL, 0);
	unsigned phases = 1 << (r->phase_bits + r->subphase_bits), taps = r->taps;
	uint32_t ratio = phases / (ROUT / RIN);
	double *bl = calloc(2 * taps, sizeof(double)), *br = calloc(2 * taps, sizeof(double));
	unsigned ptr = 0;
	uint32_t time = 0;
	size_t n = 0, pos = 0;

	while (pos < frames) {
		while (pos < frames && time >= phases) {
			if (!ptr) ptr = taps;
			ptr--;
			bl[ptr + taps] = bl[ptr] = in[2 * pos] / 32768.0;
			br[ptr + taps] = br[ptr] = in[2 * pos + 1] / 32768.0;
			time -= phases;
			pos++;
		}
		while (time < phases) {
			unsigned i, phase = time >> r->subphase_bits;
			const float *pt = r->phase_table + phase * taps * 2, *dt = pt + taps;
			double d = (double)(time & r->subphase_mask) / (1 << r->subphase_bits), sl = 0, sr = 0;
			for (i = 0; i < taps; i++) {
				double c = (double)pt[i] + (double)dt[i] * d;
				sl += bl[ptr + i] * c;
				sr += br[ptr + i] * c;
			}
			out[2 * n] = sl * 32768.0;
			out[2 * n + 1] = sr * 32768.0;
			n++;
			time += ratio;
		}
	}
	return n;
}

static size_t path_run(int s16, const int16_t *in, size_t frames, int16_t *out)
{
	void *r = resampler_sinc_new(NULL, ROUT / RIN, RESAMPLER_QUALITY_NORMAL, 0);
	static float inf[2 * CH], outf[8 * CH];
	size_t pos = 0, n = 0, i;

	while (pos + CH <= frames) {
		if (s16)
			n += resampler_sinc_process_s16(r, in + 2 * pos, CH, out + 2 * n, ROUT / RIN);
		else {
			struct resampler_data d;
			for (i = 0; i < 2 * CH; i++)
				inf[i] = in[2 * pos + i] * (1.0f / 0x8000);
			d.data_in = inf; d.data_out = outf; d.input_frames = CH; d.output_frames = 0;
			d.ratio = ROUT / RIN;
			resampler_sinc_process_c_kaiser(r, &d);
			for (i = 0; i < 2 * d.output_frames; i++) {
				int32_t v = (int32_t)(outf[i] * 0x8000);
				out[2 * n + i] = v > 0x7fff ? 0x7fff : v < -0x8000 ? -0x8000 : (int16_t)v;
			}
			n += d.output_frames;
		}
		pos += CH;
	}
	return n;
}

static void measure(const char *name, const int16_t *in, size_t frames)
{
	double *ref = malloc(sizeof(double) * 2 * (2 * frames + 64));
	int16_t *of = malloc(sizeof(int16_t) * 2 * (2 * frames + 64));
	int16_t *os = malloc(sizeof(int16_t) * 2 * (2 * frames + 64));
	size_t nr = ref_run(in, frames, ref), nf = path_run(0, in, frames, of);
	size_t ns = path_run(1, in, frames, os), n = nf < ns ? nf : ns, i;
	double sig = 0, ef = 0, es = 0;

	if (nr < n)
		n = nr;
	for (i = 2 * 1000; i < 2 * n; i++) {
		sig += ref[i] * ref[i];
		ef += (of[i] - ref[i]) * (of[i] - ref[i]);
		es += (os[i] - ref[i]) * (os[i] - ref[i]);
	}
	printf("%-30s SNR float path %6.1f dB, 16-bit path %6.1f dB\n", name,
	       10 * log10(sig / ef), 10 * log10(sig / es));
	free(ref); free(of); free(os);
}

int main(int argc, char **argv)
{
	size_t frames = (size_t)(RIN * 4), i;
	int16_t *in = malloc(sizeof(int16_t) * 2 * frames);
	double a = pow(10, -1 / 20.0) * 32767, ph = 0;

	for (i = 0; i < frames; i++)
		in[2 * i] = in[2 * i + 1] = (int16_t)lrint(a * sin(2 * M_PI * 1000 * i / RIN));
	measure("1 kHz tone, -1 dBFS", in, frames);
	for (i = 0; i < frames; i++)
		in[2 * i] = in[2 * i + 1] = (int16_t)lrint(a * sin(2 * M_PI * 10000 * i / RIN));
	measure("10 kHz tone, -1 dBFS", in, frames);
	a = pow(10, -3 / 20.0) * 32767;
	for (i = 0; i < frames; i++) {
		ph += 2 * M_PI * (20 * pow(15500 / 20.0, (double)i / frames)) / RIN;
		in[2 * i] = in[2 * i + 1] = (int16_t)lrint(a * sin(ph));
	}
	measure("sweep 20 Hz..15.5 kHz, -3 dBFS", in, frames);
	if (argc > 1) {
		FILE *f = fopen(argv[1], "rb");
		long len;
		int16_t *m;
		if (!f) return 1;
		fseek(f, 0, SEEK_END); len = ftell(f); rewind(f);
		m = malloc(len);
		if (fread(m, 1, len, f) != (size_t)len) return 1;
		fclose(f);
		measure("music (SNES Gothicvania, 15 s)", m, len / 4);
	}
	return 0;
}
