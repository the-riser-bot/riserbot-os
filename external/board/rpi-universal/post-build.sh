#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
RPI_FW_DIR="${RPI_PREBUILT_FW_DIR:-${BR2_EXTERNAL_RPI_UNIVERSAL_PATH}/../out/rpi-firmware}"

echo ">>> [post-build] Installing Raspberry Pi prebuilt kernel modules..."
if [ -d "${RPI_FW_DIR}/modules" ]; then
    mkdir -p "${TARGET_DIR}/lib/modules"
    # Copy only 64-bit (v8 / v8-16k) kernel modules to save space
    for mod_dir in "${RPI_FW_DIR}/modules"/*-v8*; do
        if [ -d "${mod_dir}" ]; then
            cp -a "${mod_dir}" "${TARGET_DIR}/lib/modules/"
        fi
    done
else
    echo "Error: not found: ${RPI_FW_DIR}/modules"
    exit 1
fi

echo ">>> [post-build] Packing the kernel / boot files into the rootfs (OTA writes them to the boot partition)..."
# The boot partition is not A/B, so an OTA must update it together with the rootfs, or the kernel and the modules differ.
# cmdline.txt (root= of the active slot) and config.txt are not included. It is a file inside the rootfs so that even an
# older swupdate (shellscript handler only) can install it: swupdate-postinstall.sh unpacks it.
BOOT_PACK_DIR="${BUILD_DIR}/rpi-boot-pack"
"${BOARD_DIR}/stage-boot-files.sh" "${RPI_FW_DIR}" "${BOOT_PACK_DIR}"
mkdir -p "${TARGET_DIR}/usr/share/riserbot"
tar -C "${BOOT_PACK_DIR}" -czf "${TARGET_DIR}/usr/share/riserbot/boot-files.tar.gz" .
rm -rf "${BOOT_PACK_DIR}"

echo ">>> [post-build] Writing version string /etc/riserbot-version (${BUILD_ID:-unknown})..."
printf '%s\n' "${BUILD_ID:-unknown}" > "${TARGET_DIR}/etc/riserbot-version"

echo ">>> [post-build] Rewriting /etc/os-release (riserbot-os ${BUILD_ID:-unknown})..."
# Buildroot writes NAME=Buildroot by default; /etc/os-release may be a symlink to ../usr/lib/os-release, so write the real file and recreate the link
mkdir -p "${TARGET_DIR}/usr/lib"
cat > "${TARGET_DIR}/usr/lib/os-release" <<EOF
NAME=riserbot-os
ID=riserbot-os
VERSION=${BUILD_ID:-unknown}
VERSION_ID=${BUILD_ID:-unknown}
PRETTY_NAME="riserbot-os ${BUILD_ID:-unknown}"
EOF
rm -f "${TARGET_DIR}/etc/os-release"
ln -s ../usr/lib/os-release "${TARGET_DIR}/etc/os-release"

echo ">>> [post-build] Setting up /boot mount point and /etc/fstab..."
mkdir -p "${TARGET_DIR}/boot"
if ! grep -q "/dev/mmcblk0p1" "${TARGET_DIR}/etc/fstab" 2>/dev/null; then
    echo "/dev/mmcblk0p1  /boot  vfat  defaults,noatime  0  2" >> "${TARGET_DIR}/etc/fstab"
fi

echo ">>> [post-build] Setting up the persistent /data partition (mmcblk0p4)..."
# OTA only rewrites rootfs_a/rootfs_b; /data survives it. S02datapart grows it to the end of the card on first boot
# and bind-mounts the persistent directories (config.json, Wi-Fi connections) from it.
mkdir -p "${TARGET_DIR}/data" "${TARGET_DIR}/etc/riserbot" "${TARGET_DIR}/etc/NetworkManager/system-connections"
chmod 0700 "${TARGET_DIR}/etc/NetworkManager/system-connections"
if ! grep -q "/dev/mmcblk0p4" "${TARGET_DIR}/etc/fstab" 2>/dev/null; then
    echo "/dev/mmcblk0p4  /data  ext4  defaults,noatime  0  2" >> "${TARGET_DIR}/etc/fstab"
fi

echo ">>> [post-build] Setting init.d and script execute permissions..."
# The S80swupdate shipped by the swupdate package conflicts with S90swupdate (with A/B selection) over port 8080; keep only S90
rm -f "${TARGET_DIR}/etc/init.d/S80swupdate"
chmod +x "${TARGET_DIR}/etc/init.d/S90swupdate" \
         "${TARGET_DIR}/usr/local/bin/swupdate-postinstall.sh"

echo ">>> [post-build] Setting riserbotd (S95) and riserbot-frontend (S96) to start at boot, backend first..."
chmod +x "${TARGET_DIR}/etc/init.d/S95riserbotd" \
         "${TARGET_DIR}/etc/init.d/S96riserbot-frontend" \
         "${TARGET_DIR}/etc/init.d/S97logkeeper" \
         "${TARGET_DIR}/usr/local/bin/logkeeper.sh" \
         "${TARGET_DIR}/etc/init.d/S98svcctl" \
         "${TARGET_DIR}/usr/local/bin/svcctl-http.sh" \
         "${TARGET_DIR}/root/riserbot.sh"

echo ">>> [post-build] Pointing /etc/resolv.conf at NetworkManager's resolv.conf..."
# Buildroot's default link is ../tmp/resolv.conf, which nobody writes (NetworkManager keeps its copy under /run/NetworkManager),
# so name resolution failed ("bad address") even with a working link. See rootfs-overlay/etc/NetworkManager/conf.d/10-dns.conf.
rm -f "${TARGET_DIR}/etc/resolv.conf"
ln -s ../run/NetworkManager/resolv.conf "${TARGET_DIR}/etc/resolv.conf"

echo ">>> [post-build] Making /root/sync-time.sh (manual time sync) executable..."
chmod +x "${TARGET_DIR}/root/sync-time.sh"

echo ">>> [post-build] Setting up device info (S85deviceinfo -> /tmp/info.json)..."
chmod +x "${TARGET_DIR}/etc/init.d/S85deviceinfo"
mkdir -p "${TARGET_DIR}/var/www/swupdate"
ln -sf /tmp/info.json "${TARGET_DIR}/var/www/swupdate/info.json"
