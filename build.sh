#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# build.sh
# Build the customized RPi images (.img / .img.xz / .swu) and the SDK with Buildroot
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${SCRIPT_DIR}/out"
BUILDROOT_DIR="${OUT_DIR}/buildroot"
EXTERNAL_DIR="${SCRIPT_DIR}/external"
RPI_FW_DIR="${OUT_DIR}/rpi-firmware"
BUILD_OUT_DIR="${OUT_DIR}/build"
DL_DIR="${OUT_DIR}/dl"
ARTIFACTS_DIR="${OUT_DIR}/artifacts"

if [ ! -d "${BUILDROOT_DIR}" ] || [ ! -d "${RPI_FW_DIR}/boot" ]; then
    echo "ERROR: ${BUILDROOT_DIR} or ${RPI_FW_DIR} not found; run ./download.sh first"
    exit 1
fi

# WSL2 inherits the Windows PATH (e.g. /mnt/c/Program Files/...), and Buildroot does not allow spaces in PATH
if printf '%s' "${PATH}" | grep -q '[[:space:]]'; then
    echo "PATH contains spaces (common on WSL2); filtering out the entries with spaces..."
    export PATH="$(printf '%s' "${PATH}" | tr ':' '\n' | grep -v -E '(^$|[[:space:]])' | paste -sd ':' -)"
fi

export BR2_EXTERNAL="${EXTERNAL_DIR}"
export BR2_DL_DIR="${DL_DIR}"
export RPI_PREBUILT_FW_DIR="${RPI_FW_DIR}"
JOBS="${JOBS:-$(nproc)}"
# The build date is taken once so the three outputs do not get different dates across midnight; override with BUILD_DATE=YYYYMMDD
BUILD_DATE="${BUILD_DATE:-$(date +%Y%m%d)}"
# First six characters of the commit; "nogit" when this is not a git repo or has no commit yet
if COMMIT_FULL="$(git -C "${SCRIPT_DIR}" rev-parse --verify HEAD 2>/dev/null)"; then
    COMMIT_ID="${COMMIT_FULL:0:6}"
else
    COMMIT_ID="nogit"
    echo "WARNING: cannot get the git commit; file names will use nogit"
fi
BUILD_ID="${BUILD_DATE}-${COMMIT_ID}"
# Exported to post-build.sh, which writes it to /etc/riserbot-version in the rootfs (the Version field of the SWUpdate web page)
export BUILD_ID
SDK_NAME="riserbot-os-sdk-${BUILD_ID}"

mkdir -p "${BUILD_OUT_DIR}" "${DL_DIR}" "${ARTIFACTS_DIR}"

# SWUpdate config: start from the Buildroot default and enable the shellscript handler that sw-description needs
SWUPDATE_CONFIG_OUT="${BUILD_OUT_DIR}/swupdate.config"
sed 's/^# CONFIG_SHELLSCRIPTHANDLER is not set$/CONFIG_SHELLSCRIPTHANDLER=y/' \
    "${BUILDROOT_DIR}/package/swupdate/swupdate.config" > "${SWUPDATE_CONFIG_OUT}.tmp"
if ! grep -q '^CONFIG_SHELLSCRIPTHANDLER=y$' "${SWUPDATE_CONFIG_OUT}.tmp"; then
    echo "ERROR: cannot enable CONFIG_SHELLSCRIPTHANDLER in the Buildroot swupdate.config"
    exit 1
fi
# Keep the file's mtime when the content is unchanged, so a re-run does not make swupdate reconfigure
if cmp -s "${SWUPDATE_CONFIG_OUT}.tmp" "${SWUPDATE_CONFIG_OUT}"; then
    rm -f "${SWUPDATE_CONFIG_OUT}.tmp"
else
    mv -f "${SWUPDATE_CONFIG_OUT}.tmp" "${SWUPDATE_CONFIG_OUT}"
fi

echo "============================================================"
echo "[1/4] Applying the custom configuration (rpi_universal_defconfig)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" rpi_universal_defconfig

echo ""
echo "============================================================"
echo "[2/4] Building the rootfs and packages, and generating the images (${JOBS} cores)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" BR2_JLEVEL="${JOBS}" -j"${JOBS}"

echo ""
echo "============================================================"
echo "[3/4] Generating the Buildroot SDK (${JOBS} cores)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" BR2_JLEVEL="${JOBS}" BR2_SDK_PREFIX="${SDK_NAME}" -j"${JOBS}" sdk

echo ""
echo "============================================================"
echo "[4/4] Collecting the output files into ${ARTIFACTS_DIR}..."
echo "============================================================"
IMAGES_DIR="${BUILD_OUT_DIR}/images"

cp -f "${IMAGES_DIR}/riserbot-os.img.xz" "${ARTIFACTS_DIR}/riserbot-os-${BUILD_ID}.img.xz"
cp -f "${IMAGES_DIR}/riserbot-os.swu" "${ARTIFACTS_DIR}/riserbot-os-${BUILD_ID}.swu"

cp -f "${IMAGES_DIR}/${SDK_NAME}.tar.gz" "${ARTIFACTS_DIR}/"

echo ""
echo "============================================================"
echo "Build finished! Output files are in ${ARTIFACTS_DIR}:"
ls -lh "${ARTIFACTS_DIR}"
echo "============================================================"
