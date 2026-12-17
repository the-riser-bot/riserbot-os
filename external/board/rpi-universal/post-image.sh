#!/usr/bin/env bash
set -euo pipefail

BINARIES_DIR="$1"
BOARD_DIR="$(dirname "$0")"
RPI_FW_DIR="${RPI_PREBUILT_FW_DIR:-${BR2_EXTERNAL_RPI_UNIVERSAL_PATH}/../out/rpi-firmware}"
BOOT_STAGE_DIR="${BINARIES_DIR}/rpi-boot"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

echo ">>> [post-image] 整理 Raspberry Pi 3/4/5 64-bit Boot 檔案..."
rm -rf "${BOOT_STAGE_DIR}"
mkdir -p "${BOOT_STAGE_DIR}/overlays"

# Bootloader / Firmware
cp -f "${RPI_FW_DIR}/boot/bootcode.bin" "${BOOT_STAGE_DIR}/"
# 只放標準韌體 (start.elf = RPi 3/Zero2W, start4.elf = RPi 4/400/CM4)，不含 _x / _db / _cd 變體
for f in start.elf start4.elf fixup.dat fixup4.dat; do
    cp -f "${RPI_FW_DIR}/boot/${f}" "${BOOT_STAGE_DIR}/"
done

# 64-bit Kernel (kernel8.img 給 RPi 3/4/Zero2W, kernel_2712.img 給 RPi 5)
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

echo ">>> [post-image] 產生動態 genimage.cfg (包含所有 DTB 與 Overlays)..."
# 使用 genimage 搭配完整 rpi-boot 目錄建立 boot.vfat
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
}
EOF

rm -rf "${GENIMAGE_TMP}"
genimage \
    --rootpath "${BOOT_STAGE_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"

echo ">>> [post-image] 壓縮 riserbot-os.img -> riserbot-os.img.xz..."
xz -T0 -9 -f -k "${BINARIES_DIR}/riserbot-os.img"

echo ">>> [post-image] 打包 SWUpdate 映像檔 (riserbot-os.swu)..."
SWU_STAGE_DIR="${BINARIES_DIR}/swu-stage"
rm -rf "${SWU_STAGE_DIR}"
mkdir -p "${SWU_STAGE_DIR}"

gzip -c -9 "${BINARIES_DIR}/rootfs.ext4" > "${SWU_STAGE_DIR}/rootfs.ext4.gz"
cp -f "${BOARD_DIR}/sw-description" "${SWU_STAGE_DIR}/sw-description"
cp -f "${BOARD_DIR}/rootfs-overlay/usr/local/bin/swupdate-postinstall.sh" "${SWU_STAGE_DIR}/swupdate-postinstall.sh"

(
    cd "${SWU_STAGE_DIR}"
    printf "sw-description\nrootfs.ext4.gz\nswupdate-postinstall.sh\n" | cpio -ov -H crc > "${BINARIES_DIR}/riserbot-os.swu"
)

echo ">>> [post-image] 完成！"
