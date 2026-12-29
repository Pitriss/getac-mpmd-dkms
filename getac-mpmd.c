// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * GETAC MPMD programmable button driver (out-of-tree build)
 *
 * Adapted from the patch "platform/x86: Add GETAC MPMD programmable button
 * driver" posted to platform-driver-x86 by chubukou <chubukou@gmail.com>.
 * Differences: added linux/device.h include (as requested in review) and
 * unknown notify events are logged with dev_info() so that the codes of
 * other buttons (e.g. P1 on a V110) can be discovered with dmesg.
 *
 * GETAC rugged laptops expose vendor events through an ACPI device named
 * "MPMD" with hardware ID MTC0303. The Embedded Controller raises query
 * methods that Notify(MPMD, <code>) on programmable / hotkey button
 * activity. Without a driver bound to MTC0303 these notifies are silently
 * dropped, so the buttons appear dead under Linux.
 *
 * Observed on GETAC S410 (BIOS R1.25.070520):
 *   0x97  P2 programmable button (repeats at ~3 Hz while held)
 */

#include <linux/acpi.h>
#include <linux/device.h>
#include <linux/input.h>
#include <linux/input/sparse-keymap.h>
#include <linux/module.h>

struct getac_mpmd_priv {
	struct input_dev *input;
};

static ssize_t tablet_mode_show(struct device *dev,
				struct device_attribute *attr,
				char *buf)
{
	u8 ec_value;
	int ret;

	ret = ec_read(0x20, &ec_value);
	if (ret)
		return ret;

	return sysfs_emit(buf, "%u\n", !!(ec_value & 0x40));
}
static DEVICE_ATTR_RO(tablet_mode);

static struct attribute *getac_mpmd_attrs[] = {
	&dev_attr_tablet_mode.attr,
	NULL,
};

static const struct attribute_group getac_mpmd_attr_group = {
	.attrs = getac_mpmd_attrs,
};

static const struct key_entry getac_mpmd_keymap[] = {
	{ KE_KEY, 0xa3, { KEY_PROG1 } },
	/* Add further codes seen in dmesg here, e.g.:
	 * { KE_KEY, 0xNN, { KEY_PROG2 } },
	 */
	{ KE_END, 0 }
};

static void getac_mpmd_notify(struct acpi_device *adev, u32 event)
{
	struct getac_mpmd_priv *priv = acpi_driver_data(adev);

	if (!sparse_keymap_report_event(priv->input, event, 1, true))
		dev_info(&adev->dev, "unknown notify event 0x%02x\n", event);
}

static int getac_mpmd_add(struct acpi_device *adev)
{
	struct getac_mpmd_priv *priv;
	struct input_dev *input;
	int ret;

	priv = devm_kzalloc(&adev->dev, sizeof(*priv), GFP_KERNEL);
	if (!priv)
		return -ENOMEM;

	input = devm_input_allocate_device(&adev->dev);
	if (!input)
		return -ENOMEM;

	input->name = "GETAC MPMD programmable buttons";
	input->phys = "getac-mpmd/input0";
	input->id.bustype = BUS_HOST;

	ret = sparse_keymap_setup(input, getac_mpmd_keymap, NULL);
	if (ret)
		return ret;

	ret = input_register_device(input);
	if (ret)
		return ret;

	priv->input = input;
	adev->driver_data = priv;

	ret = devm_device_add_group(&adev->dev, &getac_mpmd_attr_group);
	if (ret) {
		adev->driver_data = NULL;
		return ret;
	}

	return 0;
}

static const struct acpi_device_id getac_mpmd_ids[] = {
	{ "MTC0303" },
	{ }
};
MODULE_DEVICE_TABLE(acpi, getac_mpmd_ids);

static struct acpi_driver getac_mpmd_driver = {
	.name = "getac_mpmd",
	.class = "getac",
	.ids = getac_mpmd_ids,
	.ops = {
		.add = getac_mpmd_add,
		.notify = getac_mpmd_notify,
	},
};

module_acpi_driver(getac_mpmd_driver);

MODULE_AUTHOR("chubukou <chubukou@gmail.com>");
MODULE_DESCRIPTION("GETAC MPMD (MTC0303) programmable button driver");
MODULE_LICENSE("GPL");
