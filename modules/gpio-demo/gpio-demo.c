// SPDX-License-Identifier: GPL-2.0
/*
 * gpio-demo: example platform driver bound from the device tree.
 *
 * DT node (see overlays/gpio-demo-overlay.dts):
 *   compatible = "cm5kd,gpio-demo";
 *   led-gpios          output, blinked by the driver
 *   button-gpios       input, an interrupt on both edges counts events
 *   blink-interval-ms  optional, default 500; 0 means no blinking
 *
 * sysfs, in /sys/bus/platform/devices/<node>/:
 *   blink_interval_ms  rw  blink period half-cycle in ms, 0 stops blinking
 *   led                rw  LED state (writes stop blinking)
 *   button             ro  logical button state (1 = pressed)
 *   button_events      ro  number of button edges seen (poll()-able)
 */
#include <linux/atomic.h>
#include <linux/device.h>
#include <linux/gpio/consumer.h>
#include <linux/interrupt.h>
#include <linux/jiffies.h>
#include <linux/mod_devicetable.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/property.h>
#include <linux/sysfs.h>
#include <linux/workqueue.h>

#define GPIO_DEMO_DEFAULT_BLINK_MS	500
#define GPIO_DEMO_MAX_BLINK_MS		60000

struct gpio_demo {
	struct device *dev;
	struct gpio_desc *led;
	struct gpio_desc *button;
	int button_irq;

	struct mutex lock;		/* protects blink_ms and led_on */
	unsigned int blink_ms;
	bool led_on;
	struct delayed_work blink_work;

	atomic_t button_events;
};

static void gpio_demo_set_led(struct gpio_demo *gd, bool on)
{
	gd->led_on = on;
	gpiod_set_value_cansleep(gd->led, on);
}

static void gpio_demo_blink_work(struct work_struct *work)
{
	struct gpio_demo *gd = container_of(to_delayed_work(work),
					    struct gpio_demo, blink_work);

	mutex_lock(&gd->lock);
	if (gd->blink_ms) {
		gpio_demo_set_led(gd, !gd->led_on);
		schedule_delayed_work(&gd->blink_work,
				      msecs_to_jiffies(gd->blink_ms));
	}
	mutex_unlock(&gd->lock);
}

static irqreturn_t gpio_demo_button_irq(int irq, void *data)
{
	struct gpio_demo *gd = data;
	int events = atomic_inc_return(&gd->button_events);

	dev_dbg(gd->dev, "button %s, event %d\n",
		gpiod_get_value_cansleep(gd->button) ? "pressed" : "released",
		events);
	sysfs_notify(&gd->dev->kobj, NULL, "button_events");
	return IRQ_HANDLED;
}

static ssize_t blink_interval_ms_show(struct device *dev,
				      struct device_attribute *attr, char *buf)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%u\n", READ_ONCE(gd->blink_ms));
}

static ssize_t blink_interval_ms_store(struct device *dev,
				       struct device_attribute *attr,
				       const char *buf, size_t count)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);
	unsigned int ms;
	int ret;

	ret = kstrtouint(buf, 0, &ms);
	if (ret)
		return ret;
	if (ms > GPIO_DEMO_MAX_BLINK_MS)
		return -ERANGE;

	mutex_lock(&gd->lock);
	gd->blink_ms = ms;
	if (ms)
		mod_delayed_work(system_wq, &gd->blink_work, 0);
	mutex_unlock(&gd->lock);

	return count;
}
static DEVICE_ATTR_RW(blink_interval_ms);

static ssize_t led_show(struct device *dev, struct device_attribute *attr,
			char *buf)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%d\n", READ_ONCE(gd->led_on));
}

static ssize_t led_store(struct device *dev, struct device_attribute *attr,
			 const char *buf, size_t count)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);
	bool on;
	int ret;

	ret = kstrtobool(buf, &on);
	if (ret)
		return ret;

	mutex_lock(&gd->lock);
	gd->blink_ms = 0;	/* manual control stops blinking */
	gpio_demo_set_led(gd, on);
	mutex_unlock(&gd->lock);

	return count;
}
static DEVICE_ATTR_RW(led);

static ssize_t button_show(struct device *dev, struct device_attribute *attr,
			   char *buf)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);
	int val = gpiod_get_value_cansleep(gd->button);

	if (val < 0)
		return val;
	return sysfs_emit(buf, "%d\n", val);
}
static DEVICE_ATTR_RO(button);

static ssize_t button_events_show(struct device *dev,
				  struct device_attribute *attr, char *buf)
{
	struct gpio_demo *gd = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%d\n", atomic_read(&gd->button_events));
}
static DEVICE_ATTR_RO(button_events);

static struct attribute *gpio_demo_attrs[] = {
	&dev_attr_blink_interval_ms.attr,
	&dev_attr_led.attr,
	&dev_attr_button.attr,
	&dev_attr_button_events.attr,
	NULL
};
ATTRIBUTE_GROUPS(gpio_demo);

static void gpio_demo_stop(void *data)
{
	struct gpio_demo *gd = data;

	mutex_lock(&gd->lock);
	gd->blink_ms = 0;
	mutex_unlock(&gd->lock);
	cancel_delayed_work_sync(&gd->blink_work);
	gpio_demo_set_led(gd, false);
}

static int gpio_demo_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct gpio_demo *gd;
	u32 blink_ms = GPIO_DEMO_DEFAULT_BLINK_MS;
	int ret;

	gd = devm_kzalloc(dev, sizeof(*gd), GFP_KERNEL);
	if (!gd)
		return -ENOMEM;
	gd->dev = dev;
	atomic_set(&gd->button_events, 0);
	INIT_DELAYED_WORK(&gd->blink_work, gpio_demo_blink_work);

	ret = devm_mutex_init(dev, &gd->lock);
	if (ret)
		return ret;

	gd->led = devm_gpiod_get(dev, "led", GPIOD_OUT_LOW);
	if (IS_ERR(gd->led))
		return dev_err_probe(dev, PTR_ERR(gd->led),
				     "failed to get led-gpios\n");

	gd->button = devm_gpiod_get(dev, "button", GPIOD_IN);
	if (IS_ERR(gd->button))
		return dev_err_probe(dev, PTR_ERR(gd->button),
				     "failed to get button-gpios\n");

	device_property_read_u32(dev, "blink-interval-ms", &blink_ms);
	if (blink_ms > GPIO_DEMO_MAX_BLINK_MS)
		blink_ms = GPIO_DEMO_MAX_BLINK_MS;

	gd->button_irq = gpiod_to_irq(gd->button);
	if (gd->button_irq < 0)
		return dev_err_probe(dev, gd->button_irq,
				     "button GPIO has no IRQ\n");

	ret = devm_request_threaded_irq(dev, gd->button_irq, NULL,
					gpio_demo_button_irq,
					IRQF_TRIGGER_RISING |
					IRQF_TRIGGER_FALLING | IRQF_ONESHOT,
					dev_name(dev), gd);
	if (ret)
		return dev_err_probe(dev, ret, "failed to request IRQ %d\n",
				     gd->button_irq);

	platform_set_drvdata(pdev, gd);

	/* Runs before the GPIOs are released: stop the work, LED off. */
	ret = devm_add_action_or_reset(dev, gpio_demo_stop, gd);
	if (ret)
		return ret;

	mutex_lock(&gd->lock);
	gd->blink_ms = blink_ms;
	if (blink_ms)
		schedule_delayed_work(&gd->blink_work, 0);
	mutex_unlock(&gd->lock);

	dev_info(dev, "probed: led GPIO %d, button GPIO %d (IRQ %d), blink %u ms\n",
		 desc_to_gpio(gd->led), desc_to_gpio(gd->button),
		 gd->button_irq, blink_ms);
	return 0;
}

static const struct of_device_id gpio_demo_of_match[] = {
	{ .compatible = "cm5kd,gpio-demo" },
	{ }
};
MODULE_DEVICE_TABLE(of, gpio_demo_of_match);

static struct platform_driver gpio_demo_driver = {
	.probe = gpio_demo_probe,
	.driver = {
		.name = "gpio-demo",
		.of_match_table = gpio_demo_of_match,
		.dev_groups = gpio_demo_groups,
	},
};
module_platform_driver(gpio_demo_driver);

MODULE_DESCRIPTION("Example DT-bound GPIO driver: blinking LED and button IRQ");
MODULE_LICENSE("GPL");
