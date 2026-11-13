/* SPDX-License-Identifier: MIT */
/* n72rot [VALUE]: show, and with VALUE set, the "rotation" of card0's
 * primary plane, printing what the kernel answers (raw ioctls, static).
 * Needs DRM master: nobody else may drive card0 (layer 0) meanwhile. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>

static int prop(int fd, uint32_t id, char *name)
{
	struct drm_mode_get_property gp = { .prop_id = id };
	if (ioctl(fd, DRM_IOCTL_MODE_GETPROPERTY, &gp))
		return -1;
	strcpy(name, gp.name);
	return 0;
}

int main(int argc, char **argv)
{
	int fd = open("/dev/dri/card0", O_RDWR), i, k;
	struct drm_set_client_cap cap = { DRM_CLIENT_CAP_UNIVERSAL_PLANES, 1 };
	struct drm_mode_get_plane_res pr = { 0 };
	uint32_t planes[8];

	if (fd < 0) { perror("open"); return 1; }
	printf("master: %s\n", ioctl(fd, DRM_IOCTL_SET_MASTER, 0) ? strerror(errno) : "ok");
	ioctl(fd, DRM_IOCTL_SET_CLIENT_CAP, &cap);
	pr.plane_id_ptr = (uintptr_t)planes;
	pr.count_planes = 8;
	if (ioctl(fd, DRM_IOCTL_MODE_GETPLANERESOURCES, &pr)) { perror("planes"); return 1; }
	for (i = 0; i < (int)pr.count_planes && i < 8; i++) {
		struct drm_mode_obj_get_properties op = { .obj_id = planes[i], .obj_type = DRM_MODE_OBJECT_PLANE };
		uint32_t ids[32], rot = 0;
		uint64_t vals[32], type = 9, val = 0;
		char name[DRM_PROP_NAME_LEN + 1];

		op.props_ptr = (uintptr_t)ids;
		op.prop_values_ptr = (uintptr_t)vals;
		op.count_props = 32;
		if (ioctl(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, &op))
			continue;
		for (k = 0; k < (int)op.count_props && k < 32; k++) {
			if (prop(fd, ids[k], name))
				continue;
			if (!strcmp(name, "type")) type = vals[k];
			if (!strcmp(name, "rotation")) { rot = ids[k]; val = vals[k]; }
		}
		printf("plane %u type %llu rotation(prop %u) = %llu\n", planes[i],
		       (unsigned long long)type, rot, (unsigned long long)val);
		if (argc > 1 && type == 1 && rot) {
			struct drm_mode_obj_set_property sp = {
				.value = strtoull(argv[1], 0, 0), .prop_id = rot,
				.obj_id = planes[i], .obj_type = DRM_MODE_OBJECT_PLANE };
			printf("set %s: %s\n", argv[1],
			       ioctl(fd, DRM_IOCTL_MODE_OBJ_SETPROPERTY, &sp) ? strerror(errno) : "ok");
		}
	}
	return 0;
}
