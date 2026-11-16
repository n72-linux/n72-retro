/* SPDX-License-Identifier: MIT */
/*
 * n72key: the iPod's buttons for tests, without a finger.
 *   n72key    a uinput key device ("n72key"), its node printed, then stdin:
 *               h       Home pressed and let go
 *               H MS    Home held MS ms
 *               p       Power pressed and let go
 *               s MS    wait
 * Give its node to a test n72-ui as N72_KEYS.
 */
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>
#include <dirent.h>

static void emit(int u, int type, int code, int value)
{
	struct input_event e;

	memset(&e, 0, sizeof(e));
	e.type = type;
	e.code = code;
	e.value = value;
	if (write(u, &e, sizeof(e)) < 0)
		perror("n72key: write");
}

static void key(int u, int code, int value)
{
	emit(u, EV_KEY, code, value);
	emit(u, EV_SYN, SYN_REPORT, 0);
}

static void wait_ms(int ms)
{
	struct timespec t = { ms / 1000, (ms % 1000) * 1000000L };

	nanosleep(&t, NULL);
}

int main(void)
{
	struct uinput_setup us;
	char line[64], sys[64], path[300];
	int u = open("/dev/uinput", O_WRONLY | O_NONBLOCK), ms;
	DIR *d;
	struct dirent *de;

	if (u < 0) {
		perror("n72key: /dev/uinput");
		return 1;
	}
	ioctl(u, UI_SET_EVBIT, EV_KEY);
	ioctl(u, UI_SET_KEYBIT, KEY_HOMEPAGE);
	ioctl(u, UI_SET_KEYBIT, KEY_POWER);
	memset(&us, 0, sizeof(us));
	us.id.bustype = BUS_VIRTUAL;
	strcpy(us.name, "n72key");
	if (ioctl(u, UI_DEV_SETUP, &us) || ioctl(u, UI_DEV_CREATE)) {
		perror("n72key: create");
		return 1;
	}
	/* its node: /sys/devices/virtual/input/<sys>/eventN */
	if (!ioctl(u, UI_GET_SYSNAME(sizeof(sys)), sys)) {
		snprintf(path, sizeof(path), "/sys/devices/virtual/input/%s", sys);
		wait_ms(200);
		if ((d = opendir(path))) {
			while ((de = readdir(d)))
				if (!strncmp(de->d_name, "event", 5))
					printf("/dev/input/%s\n", de->d_name);
			closedir(d);
		}
	}
	fflush(stdout);
	while (fgets(line, sizeof(line), stdin)) {
		if (line[0] == 'h') {
			key(u, KEY_HOMEPAGE, 1);
			wait_ms(80);
			key(u, KEY_HOMEPAGE, 0);
		} else if (line[0] == 'H' && sscanf(line + 1, "%d", &ms) == 1) {
			key(u, KEY_HOMEPAGE, 1);
			wait_ms(ms);
			key(u, KEY_HOMEPAGE, 0);
		} else if (line[0] == 'p') {
			key(u, KEY_POWER, 1);
			wait_ms(80);
			key(u, KEY_POWER, 0);
		} else if (line[0] == 's' && sscanf(line + 1, "%d", &ms) == 1) {
			wait_ms(ms);
		}
	}
	ioctl(u, UI_DEV_DESTROY);
	close(u);
	return 0;
}
