#!/usr/bin/env bash
# Copy the Raspberry Pi firmware, kernels, device trees and overlays from the pinned firmware checkout into a directory.
# Used by post-build.sh (boot-files.tar.gz inside the rootfs, for OTA) and post-image.sh (the boot partition of the image).
set -euo pipefail
RPI_FW_DIR="$1"
DEST="$2"

rm -rf "${DEST}"
mkdir -p "${DEST}/overlays"
cp -f "${RPI_FW_DIR}/boot/bootcode.bin" "${DEST}/"
# Standard firmware only (start.elf = RPi 3/Zero2W, start4.elf = RPi 4/400/CM4); no _x / _db / _cd variants
for f in start.elf start4.elf fixup.dat fixup4.dat; do
    cp -f "${RPI_FW_DIR}/boot/${f}" "${DEST}/"
done
# 64-bit kernel (kernel8.img for RPi 3/4/Zero2W, kernel_2712.img for RPi 5)
cp -f "${RPI_FW_DIR}/boot/kernel8.img" "${RPI_FW_DIR}/boot/kernel_2712.img" "${DEST}/"
# Device Tree Blobs (BCM2710=RPi3/Zero2W, BCM2711=RPi4/400/CM4, BCM2712=RPi5)
cp -f "${RPI_FW_DIR}/boot/bcm2710-"*.dtb "${RPI_FW_DIR}/boot/bcm2711-"*.dtb "${RPI_FW_DIR}/boot/bcm2712-"*.dtb "${DEST}/"
cp -a "${RPI_FW_DIR}/boot/overlays/"* "${DEST}/overlays/"
