/*
 * Copyright (c) 2018-2019 The Linux Foundation. All rights reserved.
 *
 * Permission to use, copy, modify, and/or distribute this software for
 * any purpose with or without fee is hereby granted, provided that the
 * above copyright notice and this permission notice appear in all
 * copies.
 *
 * THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL
 * WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED
 * WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE
 * AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL
 * DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR
 * PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
 * TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
 * PERFORMANCE OF THIS SOFTWARE.
 */

#include <linux/firmware.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include "qdf_file.h"
#include "qdf_mem.h"
#include "qdf_module.h"
#include "qdf_status.h"
#include "qdf_trace.h"
#include "qdf_types.h"

/*
 * qdf_file_read_fs() - read a file straight through the VFS.
 *
 * Android keeps firmware below /vendor/firmware, which is not part of
 * the firmware loader's search path.  The loader would fall back to the
 * sysfs interface and rely on ueventd, and that path does not resolve
 * the symlinks some vendor images use for the chip ini files.  A plain
 * filp_open() follows them and works from any context.
 */
static QDF_STATUS qdf_file_read_fs(const char *path, char **out_buf)
{
	struct file *filp;
	struct inode *inode;
	mm_segment_t oldfs;
	loff_t pos = 0;
	ssize_t n;
	ssize_t total = 0;
	char *buf;
	char full[256];
	int size;
	int path_len;

	*out_buf = NULL;

	/* The caller passes a path relative to the firmware root. */
	path_len = snprintf(full, sizeof(full), "/vendor/firmware/%s", path);
	if (path_len < 0 || path_len >= sizeof(full)) {
		qdf_err("Firmware path is too long: %s", path);
		return QDF_STATUS_E_INVAL;
	}

	filp = filp_open(full, O_RDONLY, 0);
	if (IS_ERR(filp)) {
		qdf_err("Failed to open %s: %ld", full, PTR_ERR(filp));
		return QDF_STATUS_E_FAILURE;
	}

	inode = file_inode(filp);
	if (!S_ISREG(inode->i_mode)) {
		qdf_err("Not a regular file: %s", full);
		filp_close(filp, NULL);
		return QDF_STATUS_E_FAILURE;
	}

	size = i_size_read(inode);
	if (size <= 0 || size > 1024 * 1024) {
		qdf_err("Bad size %d for %s", size, full);
		filp_close(filp, NULL);
		return QDF_STATUS_E_FAILURE;
	}

	buf = qdf_mem_malloc(size + 1);
	if (!buf) {
		filp_close(filp, NULL);
		return QDF_STATUS_E_NOMEM;
	}

	oldfs = get_fs();
	set_fs(KERNEL_DS);
	while (total < size) {
		n = kernel_read(filp, buf + total, size - total, &pos);
		if (n <= 0)
			break;
		total += n;
	}
	set_fs(oldfs);
	filp_close(filp, NULL);

	if (total != size) {
		qdf_err("Short read for %s: %zd/%d (last rc %zd)",
			full, total, size, n);
		qdf_mem_free(buf);
		return QDF_STATUS_E_FAILURE;
	}

	buf[size] = '\0';
	*out_buf = buf;

	return QDF_STATUS_SUCCESS;
}

QDF_STATUS qdf_file_read(const char *path, char **out_buf)
{
	int errno;
	const struct firmware *fw;
	char *buf;

	*out_buf = NULL;

	errno = request_firmware(&fw, path, NULL);
	if (errno) {
		/* fall back to a direct read; see qdf_file_read_fs() below */
		qdf_err("request_firmware(%s) failed: %d, trying filesystem",
			path, errno);
		return qdf_file_read_fs(path, out_buf);
	}

	/* qdf_mem_malloc zeros new memory; +1 size ensures null-termination */
	buf = qdf_mem_malloc(fw->size + 1);
	if (!buf) {
		release_firmware(fw);
		return QDF_STATUS_E_NOMEM;
	}

	qdf_mem_copy(buf, fw->data, fw->size);
	release_firmware(fw);
	*out_buf = buf;

	return QDF_STATUS_SUCCESS;
}
qdf_export_symbol(qdf_file_read);

void qdf_file_buf_free(char *file_buf)
{
	QDF_BUG(file_buf);
	if (!file_buf)
		return;

	qdf_mem_free(file_buf);
}
qdf_export_symbol(qdf_file_buf_free);

