#!/usr/bin/env bash
# Riserbot OS - QEMU (raspi3b) launch script (Ubuntu)
#
# Usage:
#   ./run-qemu.sh path/to/riserbot-os-xxxx.img.xz   # or .img / .zip; it is unpacked and prepared again
#   ./run-qemu.sh                                    # reuse the already prepared ./qemu-work
#
# Options (environment variables):
#   NET=1          attach USB networking (SSH:2222 / web:8080; QEMU prints a lot of usbnet noise, so it is off by default)
#   GUI=1          open a QEMU window (kernel messages go to both the window and the serial port)
#   WORK_DIR       working directory (default ./qemu-work)
#   EXTRA_CMDLINE  extra kernel arguments (e.g. init=/bin/sh)
#
# Quit QEMU: Ctrl+A, then X
set -euo pipefail

WORK_DIR="${WORK_DIR:-$(pwd)/qemu-work}"
INPUT="${1:-}"

# ---- Dependencies ----
need=()
command -v qemu-system-aarch64 >/dev/null || need+=(qemu-system-arm)
command -v qemu-img            >/dev/null || need+=(qemu-utils)
command -v mcopy               >/dev/null || need+=(mtools)
command -v sfdisk              >/dev/null || need+=(fdisk)
command -v xz                  >/dev/null || need+=(xz-utils)
command -v unzip               >/dev/null || need+=(unzip)
command -v fdtget              >/dev/null || need+=(device-tree-compiler)
if [ "${#need[@]}" -gt 0 ]; then
    echo "Missing packages, install them first:"
    echo "  sudo apt install ${need[*]}"
    exit 1
fi

mkdir -p "${WORK_DIR}"

# ---- Prepare the image (only when an input file is given) ----
if [ -n "${INPUT}" ]; then
    [ -f "${INPUT}" ] || { echo "${INPUT} not found"; exit 1; }
    echo ">>> Unpacking ${INPUT} (about 1.7GB, please wait, do not press Ctrl+C)"
    rm -f "${WORK_DIR}/src.img"
    case "${INPUT}" in
        *.zip)
            tmpdir="$(mktemp -d)"
            unzip -o -q "${INPUT}" -d "${tmpdir}"
            inner="$(find "${tmpdir}" -maxdepth 2 \( -name '*.img.xz' -o -name '*.img' \) | head -1)"
            [ -n "${inner}" ] || { echo "no .img / .img.xz found in the zip"; exit 1; }
            case "${inner}" in
                *.xz) xz -dc "${inner}" > "${WORK_DIR}/src.img" ;;
                *)    cp "${inner}" "${WORK_DIR}/src.img" ;;
            esac
            rm -rf "${tmpdir}"
            ;;
        *.xz)  xz -dc "${INPUT}" > "${WORK_DIR}/src.img" ;;
        *.img) cp "${INPUT}" "${WORK_DIR}/src.img" ;;
        *)     echo "unsupported file type: ${INPUT}"; exit 1 ;;
    esac

    echo ">>> Extracting the kernel / dtb from the boot partition"
    start_sector="$(sfdisk -d "${WORK_DIR}/src.img" | sed -n 's/.*start= *\([0-9]\+\),.*/\1/p' | head -1)"
    [ -n "${start_sector}" ] || { echo "cannot read the partition table"; exit 1; }
    offset=$((start_sector * 512))
    for f in kernel8.img bcm2710-rpi-3-b.dtb; do
        mcopy -n -i "${WORK_DIR}/src.img@@${offset}" "::${f}" "${WORK_DIR}/${f}"
    done

    echo ">>> Padding to a 2G SD card image (QEMU needs a power-of-two size)"
    mv -f "${WORK_DIR}/src.img" "${WORK_DIR}/sd.img"
    qemu-img resize -f raw "${WORK_DIR}/sd.img" 2G
fi

for f in kernel8.img bcm2710-rpi-3-b.dtb sd.img; do
    [ -f "${WORK_DIR}/${f}" ] || {
        echo "missing ${WORK_DIR}/${f}; give an image first: ./run-qemu.sh <riserbot-os-*.img.xz>"
        exit 1
    }
done

# ---- Serial port (only the temporary DTB is changed; the image and the original DTB are untouched, so real hardware is not affected) ----
# With the original DTB, QEMU's PL011 is serial1 (ttyAMA1) and has a bluetooth child node, so serdev takes over the port and no tty device is created.
# The rootfs getty runs on ttyAMA0, so: 1) swap the serial0/serial1 aliases  2) disable the bluetooth node under PL011
DTB="${WORK_DIR}/bcm2710-rpi-3-b.dtb"
SERIAL_TTY="${SERIAL_TTY:-ttyAMA1}"
a0="$(fdtget -t s "${DTB}" /aliases serial0 2>/dev/null || true)"
a1="$(fdtget -t s "${DTB}" /aliases serial1 2>/dev/null || true)"
if [ -n "${a0}" ] && [ -n "${a1}" ]; then
    cp "${DTB}" "${WORK_DIR}/qemu.dtb"
    fdtput -t s "${WORK_DIR}/qemu.dtb" /aliases serial0 "${a1}"
    fdtput -t s "${WORK_DIR}/qemu.dtb" /aliases serial1 "${a0}"
    fdtput -t s "${WORK_DIR}/qemu.dtb" "${a1}/bluetooth" status disabled 2>/dev/null || \
        echo "!!! cannot disable ${a1}/bluetooth (the DTB may not have this node)"
    DTB="${WORK_DIR}/qemu.dtb"
    SERIAL_TTY="ttyAMA0"
    echo ">>> DTB aliases swapped: serial0=$(fdtget -t s "${DTB}" /aliases serial0) serial1=$(fdtget -t s "${DTB}" /aliases serial1)"
    echo ">>> PL011 bluetooth status: $(fdtget -t s "${DTB}" "${a1}/bluetooth" status 2>/dev/null || echo no such node)"
else
    echo "!!! cannot read /aliases serial0/serial1 of the DTB (a0='${a0}' a1='${a1}'); not swapped"
fi

# ---- Start ----
# GUI mode also prints kernel messages in the window (tty1); the serial port is always kept
if [ "${GUI:-0}" = "1" ]; then
    cmdline="console=tty1 console=${SERIAL_TTY},115200"
else
    cmdline="console=${SERIAL_TTY},115200"
fi
cmdline="${cmdline} earlycon=pl011,0x3f201000 loglevel=7 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait ${EXTRA_CMDLINE:-}"

args=(
    -M raspi3b -m 1G -smp 4
    -kernel "${WORK_DIR}/kernel8.img"
    -dtb "${DTB}"
    -drive "file=${WORK_DIR}/sd.img,if=sd,format=raw"
    -append "${cmdline}"
    -serial stdio
)

if [ "${GUI:-0}" = "1" ]; then
    args+=(-display gtk)
else
    args+=(-display none)
fi

if [ "${NET:-0}" = "1" ]; then
    args+=(
        -device usb-net,netdev=n0
        -netdev "user,id=n0,hostfwd=tcp::2222-:22,hostfwd=tcp::8080-:8080"
    )
else
    # Without an explicit network, QEMU adds a default USB NIC for raspi3b, which keeps printing usbnet noise
    args+=(-nic none)
fi

echo ">>> Using DTB: ${DTB}"
echo ">>> kernel cmdline: ${cmdline}"
echo ">>> Starting QEMU (quit: Ctrl+A, then X; log in as root / root; TCG emulation is slow, booting takes a few minutes)"
exec qemu-system-aarch64 "${args[@]}"
