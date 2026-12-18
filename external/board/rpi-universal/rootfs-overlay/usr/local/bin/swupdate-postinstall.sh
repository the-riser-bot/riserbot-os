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

# Switch root= to the A/B partition just written
sed -i "s|root=/dev/mmcblk0p[0-9]*|root=${TARGET_DEV}|g" "${CMDLINE_FILE}"
sync

echo "SWUpdate complete: next boot will switch to ${TARGET_DEV}"
