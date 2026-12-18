#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# download.sh
# Download Buildroot LTS (2025.02.x) and the Raspberry Pi prebuilt kernel / firmware into out/
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${SCRIPT_DIR}/out"
BUILDROOT_DIR="${OUT_DIR}/buildroot"
RPI_FW_DIR="${OUT_DIR}/rpi-firmware"

mkdir -p "${OUT_DIR}"

BUILDROOT_REPO="${BUILDROOT_REPO:-https://gitlab.com/buildroot.org/buildroot.git}"
BUILDROOT_BRANCH="${BUILDROOT_BRANCH:-2025.02.x}"

RPI_FW_REPO="${RPI_FW_REPO:-https://github.com/raspberrypi/firmware.git}"
RPI_FW_BRANCH="${RPI_FW_BRANCH:-master}"

echo "============================================================"
echo "[1/2] Fetching Buildroot LTS (${BUILDROOT_BRANCH})..."
echo "============================================================"
if [ -d "${BUILDROOT_DIR}/.git" ]; then
    echo "Existing Buildroot directory found, updating..."
    git -C "${BUILDROOT_DIR}" fetch --depth 1 origin "${BUILDROOT_BRANCH}"
    git -C "${BUILDROOT_DIR}" checkout -f FETCH_HEAD
else
    git clone --depth 1 --branch "${BUILDROOT_BRANCH}" "${BUILDROOT_REPO}" "${BUILDROOT_DIR}"
fi

echo ""
echo "============================================================"
echo "[2/2] Fetching the Raspberry Pi prebuilt kernel and firmware (${RPI_FW_BRANCH})..."
echo "      (sparse-checkout: only boot/ and modules/ are downloaded)"
echo "============================================================"
if [ -d "${RPI_FW_DIR}/.git" ]; then
    echo "Existing rpi-firmware directory found, updating..."
    git -C "${RPI_FW_DIR}" fetch --depth 1 origin "${RPI_FW_BRANCH}"
    git -C "${RPI_FW_DIR}" checkout -f FETCH_HEAD
else
    git clone \
        --depth 1 \
        --filter=blob:none \
        --sparse \
        --branch "${RPI_FW_BRANCH}" \
        "${RPI_FW_REPO}" \
        "${RPI_FW_DIR}"
    git -C "${RPI_FW_DIR}" sparse-checkout set boot modules
fi

echo ""
echo "============================================================"
echo "Download finished!"
echo "  - Buildroot LTS : ${BUILDROOT_DIR}"
echo "  - RPi Firmware  : ${RPI_FW_DIR}"
echo "Next, run: ./build.sh"
echo "============================================================"
