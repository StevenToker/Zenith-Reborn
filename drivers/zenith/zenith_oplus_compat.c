// SPDX-License-Identifier: GPL-2.0-only
/*
 * Zenith Kernel - OPlus (ColorOS) compatibility glue for Xiaomi dash.
 *
 * OPlus kernels get "buildvariant" and "serialno" from their own
 * cmdline_parser driver, and the project number from an "oplus_project"
 * device-tree node. Xiaomi dash has none of these, so this file provides
 * them from what the Xiaomi bootloader does pass.
 *
 * Nothing here is marked __init: oplus_project.c reads these values lazily,
 * when /proc/oplusVersion is read, long after init memory is freed.
 */
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/string.h>

#include "zenith_oplus.h"

/* Used by oplus_project.c (oplus_daily_build / get_serialID) */
char build_variant[32] = "user";
char serial_no[64];

/*
 * Copy the value of "key" (which must end with '=') from the saved kernel
 * command line into out. Returns 0 on success, -ENOENT if not present.
 */
static int zenith_cmdline_get(const char *key, char *out, size_t len)
{
	const char *p = saved_command_line;
	size_t klen = strlen(key);

	if (!p || !len)
		return -ENOENT;

	while (*p) {
		size_t n;

		while (*p == ' ')
			p++;

		if (!strncmp(p, key, klen)) {
			p += klen;
			n = strcspn(p, " ");
			if (n >= len)
				n = len - 1;
			memcpy(out, p, n);
			out[n] = '\0';
			return 0;
		}

		p += strcspn(p, " ");
	}

	return -ENOENT;
}

bool zenith_project_fallback(unsigned int *project)
{
	char buf[32];
	unsigned int val;

	if (CONFIG_ZENITH_OPLUS_PROJECT != 0) {
		*project = CONFIG_ZENITH_OPLUS_PROJECT;
		return true;
	}

	if (!zenith_cmdline_get("hwid.project=", buf, sizeof(buf)) &&
	    !kstrtouint(buf, 0, &val) && val != 0) {
		*project = val;
		return true;
	}

	return false;
}

static int zenith_oplus_early(void)
{
	char buf[32];

	/* Older bootloaders pass the serial on the cmdline; newer use bootconfig. */
	zenith_cmdline_get("androidboot.serialno=", serial_no, sizeof(serial_no));

	if (!zenith_cmdline_get("androidboot.build.type=", buf, sizeof(buf)))
		strscpy(build_variant, buf, sizeof(build_variant));

	pr_info("Zenith: OPlus compat ready (build_variant=%s)\n", build_variant);
	return 0;
}
core_initcall(zenith_oplus_early);

MODULE_DESCRIPTION("Zenith Kernel OPlus compatibility glue");
MODULE_LICENSE("GPL v2");
