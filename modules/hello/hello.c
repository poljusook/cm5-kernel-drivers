// SPDX-License-Identifier: GPL-2.0
/* Smoke test for the cross-build toolchain. */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/utsname.h>

static int __init hello_init(void)
{
	pr_info("hello: loaded on %s, PAGE_SIZE=%lu\n",
		init_utsname()->release, PAGE_SIZE);
	return 0;
}

static void __exit hello_exit(void)
{
	pr_info("hello: unloaded\n");
}

module_init(hello_init);
module_exit(hello_exit);

MODULE_DESCRIPTION("Toolchain smoke-test module");
MODULE_LICENSE("GPL");
