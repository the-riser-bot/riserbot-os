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

# Must match the Slint version pinned in riserbot-frontend's CMakeLists.txt (FetchContent GIT_TAG)
SLINT_VERSION="${SLINT_VERSION:-1.18.1}"
SLINT_SDK_DIR="${OUT_DIR}/slint-sdk/${SLINT_VERSION}/arm64"

BUILDROOT_REPO="${BUILDROOT_REPO:-https://gitlab.com/buildroot.org/buildroot.git}"
BUILDROOT_BRANCH="${BUILDROOT_BRANCH:-2025.02.x}"

RPI_FW_REPO="${RPI_FW_REPO:-https://github.com/raspberrypi/firmware.git}"
# Pinned to a commit (kernel 6.18.70). The kernel, modules and dtbs all come from this one commit; following master
# would change the kernel on every build. To upgrade: change RPI_FW_REV to a commit of the firmware repo.
RPI_FW_REV="${RPI_FW_REV:-9e4cd2592a1012a79b70e1abe6ed71953c4a0c37}"

echo "============================================================"
echo "[1/3] Fetching Buildroot LTS (${BUILDROOT_BRANCH})..."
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
echo "[2/3] Fetching the Raspberry Pi prebuilt kernel and firmware (${RPI_FW_REV:0:7})..."
echo "      (sparse-checkout: only boot/ and modules/ are downloaded)"
echo "============================================================"
if [ ! -d "${RPI_FW_DIR}/.git" ]; then
    rm -rf "${RPI_FW_DIR}"
    git init -q "${RPI_FW_DIR}"
    git -C "${RPI_FW_DIR}" remote add origin "${RPI_FW_REPO}"
    git -C "${RPI_FW_DIR}" sparse-checkout set boot modules
else
    echo "Existing rpi-firmware directory found, moving it to ${RPI_FW_REV:0:7}..."
fi
git -C "${RPI_FW_DIR}" fetch --depth 1 --filter=blob:none origin "${RPI_FW_REV}"
git -C "${RPI_FW_DIR}" checkout -f FETCH_HEAD
echo "rpi-firmware: $(git -C "${RPI_FW_DIR}" rev-parse HEAD)"

echo ""
echo "============================================================"
echo "[3/3] Fetching the prebuilt arm64 Slint C++ SDK (${SLINT_VERSION})..."
echo "      (riserbot-frontend is built against it; building Slint from source takes hours)"
echo "============================================================"
if [ -f "${SLINT_SDK_DIR}/lib/cmake/Slint/SlintConfig.cmake" ]; then
    echo "Slint SDK already present: ${SLINT_SDK_DIR}"
else
    sdk_url="https://github.com/slint-ui/slint/releases/download/v${SLINT_VERSION}/Slint-cpp-${SLINT_VERSION}-Linux-arm64.tar.gz"
    sdk_tmp="$(mktemp -d)"
    curl -fL --retry 3 -o "${sdk_tmp}/sdk.tar.gz" "${sdk_url}" || { echo "ERROR: download failed: ${sdk_url}"; exit 1; }
    mkdir -p "${SLINT_SDK_DIR}"
    # The archive may have one wrapper directory; strip it unless it is lib/include/bin/share itself
    sdk_top="$(tar -tzf "${sdk_tmp}/sdk.tar.gz" | sed 's#^\./##' | cut -d/ -f1 | grep -v '^$' | sort -u)"
    if [ "$(echo "${sdk_top}" | wc -l)" -eq 1 ] && ! echo "${sdk_top}" | grep -qxE 'lib|lib64|include|bin|share'; then
        tar -xzf "${sdk_tmp}/sdk.tar.gz" -C "${SLINT_SDK_DIR}" --strip-components=1
    else
        tar -xzf "${sdk_tmp}/sdk.tar.gz" -C "${SLINT_SDK_DIR}"
    fi
    rm -f "${sdk_tmp}/sdk.tar.gz"; rmdir "${sdk_tmp}"
    [ -f "${SLINT_SDK_DIR}/lib/cmake/Slint/SlintConfig.cmake" ] || { echo "ERROR: no SlintConfig.cmake in ${SLINT_SDK_DIR}; the archive layout changed?"; exit 1; }
    echo "Slint SDK installed: ${SLINT_SDK_DIR}"
fi

echo ""
echo "============================================================"
echo "Download finished!"
echo "  - Buildroot LTS : ${BUILDROOT_DIR}"
echo "  - RPi Firmware  : ${RPI_FW_DIR}"
echo "Next, run: ./build.sh"
echo "============================================================"
