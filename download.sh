#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# download.sh
# 下載 Buildroot LTS (2025.02.x) 與 Raspberry Pi 預編譯 Kernel / Firmware 至 out/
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
echo "[1/2] 拉取 Buildroot LTS (${BUILDROOT_BRANCH})..."
echo "============================================================"
if [ -d "${BUILDROOT_DIR}/.git" ]; then
    echo "偵測到既有的 Buildroot 目錄，正在更新..."
    git -C "${BUILDROOT_DIR}" fetch --depth 1 origin "${BUILDROOT_BRANCH}"
    git -C "${BUILDROOT_DIR}" checkout -f FETCH_HEAD
else
    git clone --depth 1 --branch "${BUILDROOT_BRANCH}" "${BUILDROOT_REPO}" "${BUILDROOT_DIR}"
fi

echo ""
echo "============================================================"
echo "[2/2] 拉取 Raspberry Pi 預編譯 Kernel 與 Firmware (${RPI_FW_BRANCH})..."
echo "      (使用 sparse-checkout 僅下載 boot/ 與 modules/)"
echo "============================================================"
if [ -d "${RPI_FW_DIR}/.git" ]; then
    echo "偵測到既有的 rpi-firmware 目錄，正在更新..."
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
echo "下載完成！"
echo "  - Buildroot LTS : ${BUILDROOT_DIR}"
echo "  - RPi Firmware  : ${RPI_FW_DIR}"
echo "下一步請執行: ./build.sh"
echo "============================================================"
