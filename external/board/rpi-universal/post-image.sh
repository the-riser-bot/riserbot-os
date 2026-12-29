#!/usr/bin/env bash
set -euo pipefail

BINARIES_DIR="$1"
BOARD_DIR="$(dirname "$0")"
RPI_FW_DIR="${RPI_PREBUILT_FW_DIR:-${BR2_EXTERNAL_RPI_UNIVERSAL_PATH}/../out/rpi-firmware}"
BOOT_STAGE_DIR="${BINARIES_DIR}/rpi-boot"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

echo ">>> [post-image] Preparing Raspberry Pi 3/4/5 64-bit boot files..."
rm -rf "${BOOT_STAGE_DIR}"
mkdir -p "${BOOT_STAGE_DIR}/overlays"

# Bootloader / Firmware
cp -f "${RPI_FW_DIR}/boot/bootcode.bin" "${BOOT_STAGE_DIR}/"
# Standard firmware only (start.elf = RPi 3/Zero2W, start4.elf = RPi 4/400/CM4); no _x / _db / _cd variants
for f in start.elf start4.elf fixup.dat fixup4.dat; do
    cp -f "${RPI_FW_DIR}/boot/${f}" "${BOOT_STAGE_DIR}/"
done

# 64-bit kernel (kernel8.img for RPi 3/4/Zero2W, kernel_2712.img for RPi 5)
cp -f "${RPI_FW_DIR}/boot/kernel8.img" "${BOOT_STAGE_DIR}/"
cp -f "${RPI_FW_DIR}/boot/kernel_2712.img" "${BOOT_STAGE_DIR}/"

# Device Tree Blobs (BCM2710=RPi3/Zero2W, BCM2711=RPi4/400/CM4, BCM2712=RPi5)
cp -f "${RPI_FW_DIR}/boot/bcm2710-"*.dtb "${BOOT_STAGE_DIR}/"
cp -f "${RPI_FW_DIR}/boot/bcm2711-"*.dtb "${BOOT_STAGE_DIR}/"
cp -f "${RPI_FW_DIR}/boot/bcm2712-"*.dtb "${BOOT_STAGE_DIR}/"

# Overlays
cp -a "${RPI_FW_DIR}/boot/overlays/"* "${BOOT_STAGE_DIR}/overlays/"

# Custom config.txt & cmdline.txt
cp -f "${BOARD_DIR}/config.txt" "${BOOT_STAGE_DIR}/config.txt"
cp -f "${BOARD_DIR}/cmdline.txt" "${BOOT_STAGE_DIR}/cmdline.txt"

echo ">>> [post-image] Generating dynamic genimage.cfg (including all DTBs and overlays)..."
# Empty data partition image (/data, survives OTA). Small on purpose: S02datapart grows it to the end of the card on
# first boot. resize= reserves GDT blocks so the filesystem can later be grown online up to 4 TiB (4 KiB blocks).
rm -f "${BINARIES_DIR}/data.ext4"
mke2fs -q -t ext4 -L DATA -F -E root_owner=0:0,resize=1073741824 "${BINARIES_DIR}/data.ext4" 64M

# Build boot.vfat with genimage from the full rpi-boot directory
GENIMAGE_CFG="${BINARIES_DIR}/genimage-full.cfg"
cat > "${GENIMAGE_CFG}" <<EOF
image boot.vfat {
    vfat {
        label = "BOOT"
        extraargs = "-F 32"
    }
    size = 128M
    mountpoint = "/"
}

image riserbot-os.img {
    hdimage {
        partition-table-type = "mbr"
    }

    partition boot {
        partition-type = 0xC
        bootable = "true"
        image = "boot.vfat"
    }

    partition rootfs_a {
        partition-type = 0x83
        image = "rootfs.ext4"
    }

    partition rootfs_b {
        partition-type = 0x83
        image = "rootfs.ext4"
    }

    partition data {
        partition-type = 0x83
        image = "data.ext4"
    }
}
EOF

rm -rf "${GENIMAGE_TMP}"
genimage \
    --rootpath "${BOOT_STAGE_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"

echo ">>> [post-image] Compressing riserbot-os.img -> riserbot-os.img.xz..."
xz -T0 -9 -f -k "${BINARIES_DIR}/riserbot-os.img"

echo ">>> [post-image] Packaging SWUpdate image (riserbot-os.swu)..."
SWU_STAGE_DIR="${BINARIES_DIR}/swu-stage"
rm -rf "${SWU_STAGE_DIR}"
mkdir -p "${SWU_STAGE_DIR}"

gzip -c -9 "${BINARIES_DIR}/rootfs.ext4" > "${SWU_STAGE_DIR}/rootfs.ext4.gz"
# Kernel, dtbs, overlays and firmware go along, so the kernel always matches the modules in the new rootfs.
# cmdline.txt (root= of the active slot) and config.txt (may be edited on the card) are left alone.
tar -C "${BOOT_STAGE_DIR}" --exclude=./cmdline.txt --exclude=./config.txt -czf "${SWU_STAGE_DIR}/boot-files.tar.gz" .
cp -f "${BOARD_DIR}/sw-description" "${SWU_STAGE_DIR}/sw-description"
cp -f "${BOARD_DIR}/rootfs-overlay/usr/local/bin/swupdate-postinstall.sh" "${SWU_STAGE_DIR}/swupdate-postinstall.sh"

(
    cd "${SWU_STAGE_DIR}"
    printf "sw-description\nrootfs.ext4.gz\nboot-files.tar.gz\nswupdate-postinstall.sh\n" | cpio -ov -H crc > "${BINARIES_DIR}/riserbot-os.swu"
)

echo ">>> [post-image] Done!"
