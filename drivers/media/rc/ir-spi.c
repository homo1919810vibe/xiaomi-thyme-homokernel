// SPDX-License-Identifier: GPL-2.0
/*
 * SPI driven IR LED device driver
 *
 * Copyright (c) 2016 Samsung Electronics Co., Ltd.
 * Copyright (C) 2021 XiaoMi, Inc.
 * Author: Andi Shyti <andi.shyti@samsung.com>
 *
 * The HyperOS consumer IR HAL (consumerir.default.so) talks to the stock
 * Xiaomi misc device /dev/ir_spi rather than the mainline LIRC /dev/lirc0
 * interface.  Keep that ABI here so the vendor HAL can transmit.
 */

#include <linux/compat.h>
#include <linux/delay.h>
#include <linux/device.h>
#include <linux/errno.h>
#include <linux/fs.h>
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/slab.h>
#include <linux/spi/spi.h>
#include <linux/types.h>
#include <linux/uaccess.h>
#include <uapi/linux/lirc.h>

#define IR_SPI_DRIVER_NAME		"ir-spi"

#define IR_SPI_DEFAULT_FREQUENCY	1920000
#define IR_SPI_BIT_PER_WORD		32
#define IR_SPI_DATA_BUFFER		150000

struct ir_spi_data {
	u16 nusers;
	int buffer_size;
	u8 *buffer;
	struct spi_device *spi;
	struct spi_transfer xfer;
	struct mutex mutex;
};

static struct ir_spi_data *ir_spi_data_g;

static ssize_t ir_spi_chardev_write(struct file *file,
				    const char __user *buffer,
				    size_t length, loff_t *offset)
{
	struct ir_spi_data *idata = file->private_data;
	bool please_free = false;
	int ret = 0;

	if (!length)
		return 0;

	if (idata->xfer.len && idata->xfer.len != length)
		return -EINVAL;

	mutex_lock(&idata->mutex);

	if (!idata->buffer || length > idata->buffer_size) {
		ret = -EINVAL;
		goto out_unlock;
	}

	if (!idata->xfer.len) {
		idata->xfer.len = length;
		please_free = true;
	}

	if (copy_from_user(idata->buffer, buffer, length)) {
		ret = -EFAULT;
		goto out_free;
	}

	idata->xfer.tx_buf = idata->buffer;
	ret = spi_sync_transfer(idata->spi, &idata->xfer, 1);
	if (ret)
		dev_err(&idata->spi->dev, "unable to deliver the signal\n");

out_free:
	if (please_free) {
		idata->xfer.len = 0;
		idata->xfer.tx_buf = NULL;
	}

out_unlock:
	mutex_unlock(&idata->mutex);
	return ret ? ret : length;
}

static int ir_spi_chardev_open(struct inode *inode, struct file *file)
{
	struct ir_spi_data *idata = ir_spi_data_g;

	if (!idata)
		return -ENODEV;

	if (unlikely(idata->nusers >= SHRT_MAX)) {
		dev_err(&idata->spi->dev, "device busy\n");
		return -EBUSY;
	}

	file->private_data = idata;
	mutex_lock(&idata->mutex);
	idata->nusers++;
	mutex_unlock(&idata->mutex);

	return 0;
}

static int ir_spi_chardev_close(struct inode *inode, struct file *file)
{
	struct ir_spi_data *idata = file->private_data;

	mutex_lock(&idata->mutex);
	if (idata->nusers)
		idata->nusers--;
	if (!idata->nusers) {
		idata->xfer.len = 0;
		idata->xfer.speed_hz = IR_SPI_DEFAULT_FREQUENCY;
	}
	mutex_unlock(&idata->mutex);

	return 0;
}

static long ir_spi_chardev_ioctl(struct file *file, unsigned int cmd,
				 unsigned long arg)
{
	struct ir_spi_data *idata = file->private_data;
	void *new;
	__u32 p;
	s32 ret;

	switch (cmd) {
	case LIRC_SET_SEND_MODE:
		ret = get_user(p, (__u32 __user *)arg);
		if (ret)
			return ret;

		if (idata->xfer.len == p)
			return 0;

		mutex_lock(&idata->mutex);
		if (idata->nusers > 1) {
			mutex_unlock(&idata->mutex);
			return -EPERM;
		}

		if (p > idata->buffer_size) {
			new = kmalloc(p, GFP_KERNEL);
			if (!new) {
				mutex_unlock(&idata->mutex);
				return -ENOMEM;
			}
			kfree(idata->buffer);
			idata->buffer = new;
			idata->buffer_size = p;
		}
		idata->xfer.len = p;
		mutex_unlock(&idata->mutex);
		return 0;

	case LIRC_GET_FEATURES:
		return put_user(LIRC_CAN_SEND_RAW, (__u32 __user *)arg);

	case LIRC_GET_LENGTH:
		return put_user(idata->xfer.len, (__u32 __user *)arg);
	}

	return -EINVAL;
}

static const struct file_operations ir_spi_fops = {
	.owner		= THIS_MODULE,
	.write		= ir_spi_chardev_write,
	.open		= ir_spi_chardev_open,
	.release	= ir_spi_chardev_close,
	.llseek		= noop_llseek,
	.unlocked_ioctl = ir_spi_chardev_ioctl,
	.compat_ioctl	= ir_spi_chardev_ioctl,
};

static struct miscdevice ir_spi_dev_drv = {
	.minor		= MISC_DYNAMIC_MINOR,
	.name		= "ir_spi",
	.fops		= &ir_spi_fops,
	.nodename	= "ir_spi",
	.mode		= 0666,
};

static int ir_spi_probe(struct spi_device *spi)
{
	struct ir_spi_data *idata;
	int ret;

	idata = devm_kzalloc(&spi->dev, sizeof(*idata), GFP_KERNEL);
	if (!idata)
		return -ENOMEM;

	mutex_init(&idata->mutex);
	idata->spi = spi;
	idata->xfer.bits_per_word = IR_SPI_BIT_PER_WORD;
	idata->xfer.speed_hz = IR_SPI_DEFAULT_FREQUENCY;
	idata->buffer = kmalloc(IR_SPI_DATA_BUFFER, GFP_KERNEL);
	if (!idata->buffer)
		return -ENOMEM;
	idata->buffer_size = IR_SPI_DATA_BUFFER;

	ir_spi_data_g = idata;
	ret = misc_register(&ir_spi_dev_drv);
	if (ret) {
		ir_spi_data_g = NULL;
		kfree(idata->buffer);
		return ret;
	}

	spi_set_drvdata(spi, idata);
	return 0;
}

static int ir_spi_remove(struct spi_device *spi)
{
	struct ir_spi_data *idata = spi_get_drvdata(spi);

	if (!idata)
		return 0;

	misc_deregister(&ir_spi_dev_drv);
	ir_spi_data_g = NULL;
	kfree(idata->buffer);
	return 0;
}

static const struct of_device_id ir_spi_of_match[] = {
	{ .compatible = "ir-spi" },
	{ .compatible = "ir-spi-led" },
	{},
};
MODULE_DEVICE_TABLE(of, ir_spi_of_match);

static struct spi_driver ir_spi_driver = {
	.probe = ir_spi_probe,
	.remove = ir_spi_remove,
	.driver = {
		.name = IR_SPI_DRIVER_NAME,
		.of_match_table = ir_spi_of_match,
	},
};

module_spi_driver(ir_spi_driver);

MODULE_AUTHOR("Andi Shyti <andi.shyti@samsung.com>");
MODULE_DESCRIPTION("SPI IR LED");
MODULE_LICENSE("GPL v2");
