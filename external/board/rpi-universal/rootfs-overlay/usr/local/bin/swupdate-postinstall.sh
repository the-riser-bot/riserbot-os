#!/bin/sh
set -eu

# SWUpdate shellscript hook:
# sw-description invokes it as `swupdate-postinstall.sh postinst <target_dev>`
ACTION="${1:-}"
TARGET_DEV="${2:-}"

if [ "${ACTION}" != "postinst" ]; then
    exit 0
fi

if [ -z "${TARGET_DEV}" ]; then
    echo "Error: target rootfs partition not specified"
    exit 1
fi

BOOT_MNT="/boot"
if ! mountpoint -q "${BOOT_MNT}"; then
    mount /dev/mmcblk0p1 "${BOOT_MNT}"
fi

CMDLINE_FILE="${BOOT_MNT}/cmdline.txt"
if [ ! -f "${CMDLINE_FILE}" ]; then
    echo "Error: not found: ${CMDLINE_FILE}"
    exit 1
fi

# Kernel, device trees, overlays and firmware travel inside the new rootfs; unpack them first, so the kernel matches the
# modules of the system we are about to boot. root= is switched last: if this fails the old system still boots.
NEWROOT="$(mktemp -d)"
mount -o ro "${TARGET_DEV}" "${NEWROOT}"
BOOT_PACK="${NEWROOT}/usr/share/riserbot/boot-files.tar.gz"
if [ -f "${BOOT_PACK}" ]; then
    echo "Updating the boot partition (kernel, dtb, overlays)..."
    if ! gzip -dc "${BOOT_PACK}" | tar -x -o -C "${BOOT_MNT}"; then
        umount "${NEWROOT}" || true
        echo "Error: cannot unpack the boot files"
        exit 1
    fi
    sync
else
    echo "No boot-files.tar.gz in the new rootfs; the boot partition is left as it is"
fi
umount "${NEWROOT}"
rmdir "${NEWROOT}"

# Switch root= to the A/B partition just written
sed -i "s|root=/dev/mmcblk0p[0-9]*|root=${TARGET_DEV}|g" "${CMDLINE_FILE}"
sync

echo "SWUpdate complete: next boot will switch to ${TARGET_DEV}"
