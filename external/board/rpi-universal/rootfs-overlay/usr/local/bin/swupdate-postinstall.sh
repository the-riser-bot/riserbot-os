#!/bin/sh
set -eu

# SWUpdate shellscript hook:
# sw-description 會以 `swupdate-postinstall.sh postinst <target_dev>` 呼叫
ACTION="${1:-}"
TARGET_DEV="${2:-}"

if [ "${ACTION}" != "postinst" ]; then
    exit 0
fi

if [ -z "${TARGET_DEV}" ]; then
    echo "錯誤：未指定目標 rootfs 分割區"
    exit 1
fi

BOOT_MNT="/boot"
if ! mountpoint -q "${BOOT_MNT}"; then
    mount /dev/mmcblk0p1 "${BOOT_MNT}"
fi

CMDLINE_FILE="${BOOT_MNT}/cmdline.txt"
if [ ! -f "${CMDLINE_FILE}" ]; then
    echo "錯誤：找不到 ${CMDLINE_FILE}"
    exit 1
fi

# 切換 root= 至剛寫入的 A/B 分割區
sed -i "s|root=/dev/mmcblk0p[0-9]*|root=${TARGET_DEV}|g" "${CMDLINE_FILE}"
sync

echo "SWUpdate 完成：下次開機將切換至 ${TARGET_DEV}"
