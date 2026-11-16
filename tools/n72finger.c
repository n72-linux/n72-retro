/* SPDX-License-Identifier: MIT */
/*
 * n72finger: a touch screen for tests that speaks as Zephyr2 does since
 * kernel #55: multitouch protocol B (input_mt_init_slots, DIRECT |
 * DROP_UNUSED) with the single-touch pointer emulation.
 *
 *   n72finger SRC    a uinput copy of touch screen SRC (its axes and
 *                    ranges), its node printed, then stdin:
 *                      d X Y   finger down at panel pixel X,Y (320x480)
 *                      m X Y   move
 *                      u       lift
 *                      s MS    wait
 *
 * SRC is grabbed (EVIOCGRAB) while it runs, as n72-ui grabs the real
 * screen: RetroArch skips grabbed pointers, so its pointer 0 is then
 * n72-ui's virtual device, as with a real finger. (Not grabbed, the real
 * screen was RetroArch's pointer 0 and the overlay never saw a test touch.)
 *
 * A frame: ABS_MT_SLOT 0, ABS_MT_TRACKING_ID (a new id at each touch, -1
 * at the lift), ABS_MT_POSITION_X/Y, BTN_TOUCH, ABS_X/Y, SYN_REPORT.
 * (n72touch fake speaks protocol A: through n72-ui's router, which
 * forwards a protocol-B device's slots, its frames carry no contact.)
 */
#include <dirent.h>
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#define SW 320
#define SH 480

static struct input_absinfo ax, ay;

static void emit(int u, int type, int code, int value)
{
	struct input_event e;

	memset(&e, 0, sizeof(e));
	e.type = type;
	e.code = code;
	e.value = value;
	if (write(u, &e, sizeof(e)) < 0)
		perror("n72finger: write");
}

static void frame(int u, int id, int x, int y)
{
	int rx = ax.minimum + x * (ax.maximum - ax.minimum) / (SW - 1);
	int ry = ay.minimum + y * (ay.maximum - ay.minimum) / (SH - 1);

	emit(u, EV_ABS, ABS_MT_SLOT, 0);
	emit(u, EV_ABS, ABS_MT_TRACKING_ID, id);
	if (id >= 0) {
		emit(u, EV_ABS, ABS_MT_POSITION_X, rx);
		emit(u, EV_ABS, ABS_MT_POSITION_Y, ry);
	}
	emit(u, EV_KEY, BTN_TOUCH, id >= 0);
	if (id >= 0) {
		emit(u, EV_ABS, ABS_X, rx);
		emit(u, EV_ABS, ABS_Y, ry);
	}
	emit(u, EV_SYN, SYN_REPORT, 0);
}

int main(int argc, char **argv)
{
	unsigned long bits[ABS_CNT / (8 * sizeof(long)) + 1] = { 0 };
	struct uinput_setup us;
	char sys[32], path[96], line[64];
	struct dirent *de;
	DIR *d;
	int s, u, c, x = 0, y = 0, id = -1, next_id = 1, ms;

	if (argc != 2) {
		fprintf(stderr, "usage: n72finger SRC\n");
		return 2;
	}
	s = open(argv[1], O_RDONLY);
	u = open("/dev/uinput", O_WRONLY);
	if (s < 0 || u < 0) {
		perror("n72finger: open");
		return 1;
	}
	ioctl(s, EVIOCGBIT(EV_ABS, sizeof(bits)), bits);
	ioctl(u, UI_SET_EVBIT, EV_SYN);
	ioctl(u, UI_SET_EVBIT, EV_KEY);
	ioctl(u, UI_SET_EVBIT, EV_ABS);
	ioctl(u, UI_SET_KEYBIT, BTN_TOUCH);
	ioctl(u, UI_SET_PROPBIT, INPUT_PROP_DIRECT);
	for (c = 0; c < ABS_CNT; c++) {
		struct uinput_abs_setup as;

		if (!(bits[c / (8 * sizeof(long))] & (1UL << (c % (8 * sizeof(long))))))
			continue;
		memset(&as, 0, sizeof(as));
		as.code = c;
		ioctl(s, EVIOCGABS(c), &as.absinfo);
		ioctl(u, UI_SET_ABSBIT, c);
		ioctl(u, UI_ABS_SETUP, &as);
	}
	if (!(bits[ABS_MT_SLOT / (8 * sizeof(long))] & (1UL << (ABS_MT_SLOT % (8 * sizeof(long))))))
		fprintf(stderr, "n72finger: %s has no slots (protocol A): use n72touch fake\n", argv[1]);
	ioctl(s, EVIOCGABS(ABS_X), &ax);
	ioctl(s, EVIOCGABS(ABS_Y), &ay);
	if (ioctl(s, EVIOCGRAB, 1))	/* (kept open: the grab lasts while we run) */
		perror("n72finger: grab");
	memset(&us, 0, sizeof(us));
	snprintf(us.name, sizeof(us.name), "n72finger");
	if (ioctl(u, UI_DEV_SETUP, &us) < 0 || ioctl(u, UI_DEV_CREATE) < 0) {
		perror("n72finger: uinput");
		return 1;
	}
	usleep(200000);
	if (ioctl(u, UI_GET_SYSNAME(sizeof(sys)), sys) >= 0) {
		snprintf(path, sizeof(path), "/sys/devices/virtual/input/%s", sys);
		if ((d = opendir(path))) {
			while ((de = readdir(d)))
				if (!strncmp(de->d_name, "event", 5))
					printf("/dev/input/%s\n", de->d_name);
			closedir(d);
		}
	}
	fflush(stdout);
	while (fgets(line, sizeof(line), stdin)) {
		if (sscanf(line, "d %d %d", &x, &y) == 2) {
			id = next_id++;
			frame(u, id, x, y);
		} else if (sscanf(line, "m %d %d", &x, &y) == 2) {
			if (id >= 0)
				frame(u, id, x, y);
		} else if (line[0] == 'u') {
			id = -1;
			frame(u, -1, x, y);
		} else if (sscanf(line, "s %d", &ms) == 1) {
			usleep(ms * 1000);
		}
	}
	ioctl(u, UI_DEV_DESTROY);
	return 0;
}
