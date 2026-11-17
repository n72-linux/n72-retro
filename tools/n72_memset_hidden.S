/* SPDX-License-Identifier: MIT */
/* test only: n72-string's memset as the core's own memset (hidden, so the
 * core's calls bind to it, not to musl's) */
#define N72_STRING_LIBC 1
#include "memset.S"
	.hidden	memset
