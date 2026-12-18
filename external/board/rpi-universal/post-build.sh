#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
RPI_FW_DIR="${RPI_PREBUILT_FW_DIR:-${BR2_EXTERNAL_RPI_UNIVERSAL_PATH}/../out/rpi-firmware}"

echo ">>> [post-build] 安裝 Raspberry Pi 預編譯 Kernel Modules..."
if [ -d "${RPI_FW_DIR}/modules" ]; then
    mkdir -p "${TARGET_DIR}/lib/modules"
    # 僅複製 64-bit (v8 / v8-16k) 核心模組，節省空間
    for mod_dir in "${RPI_FW_DIR}/modules"/*-v8*; do
        if [ -d "${mod_dir}" ]; then
            cp -a "${mod_dir}" "${TARGET_DIR}/lib/modules/"
        fi
    done
else
    echo "錯誤：找不到 ${RPI_FW_DIR}/modules"
    exit 1
fi

echo ">>> [post-build] 寫入版本字串 /etc/riserbot-version (${BUILD_ID:-unknown})..."
printf '%s\n' "${BUILD_ID:-unknown}" > "${TARGET_DIR}/etc/riserbot-version"

echo ">>> [post-build] 設定 /boot 掛載點與 /etc/fstab..."
mkdir -p "${TARGET_DIR}/boot"
if ! grep -q "/dev/mmcblk0p1" "${TARGET_DIR}/etc/fstab" 2>/dev/null; then
    echo "/dev/mmcblk0p1  /boot  vfat  defaults,noatime  0  2" >> "${TARGET_DIR}/etc/fstab"
fi

echo ">>> [post-build] 設定 init.d 與腳本執行權限..."
# swupdate 套件自帶的 S80swupdate 會與 S90swupdate (帶 A/B selection) 搶 8080，只保留 S90
rm -f "${TARGET_DIR}/etc/init.d/S80swupdate"
chmod +x "${TARGET_DIR}/etc/init.d/S90swupdate" \
         "${TARGET_DIR}/usr/local/bin/swupdate-postinstall.sh"

echo ">>> [post-build] 設定裝置資訊 (S85deviceinfo -> /tmp/info.json)..."
chmod +x "${TARGET_DIR}/etc/init.d/S85deviceinfo"
mkdir -p "${TARGET_DIR}/var/www/swupdate"
ln -sf /tmp/info.json "${TARGET_DIR}/var/www/swupdate/info.json"
