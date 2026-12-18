/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Zenith Kernel - OPlus (ColorOS) compatibility glue for Xiaomi dash.
 */
#ifndef _ZENITH_OPLUS_H_
#define _ZENITH_OPLUS_H_

#include <linux/types.h>

/*
 * Returns true and sets *project when an OPlus project number is known:
 *  1. CONFIG_ZENITH_OPLUS_PROJECT, when it is not 0
 *  2. otherwise "hwid.project=" from the Xiaomi kernel command line
 */
bool zenith_project_fallback(unsigned int *project);

#endif /* _ZENITH_OPLUS_H_ */
