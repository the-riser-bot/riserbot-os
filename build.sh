#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# build.sh
# 透過 Buildroot 打包客製化 RPi 映像檔 (.img / .img.xz / .swu) 並產生 SDK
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
    echo "錯誤：找不到 ${BUILDROOT_DIR} 或 ${RPI_FW_DIR}，請先執行 ./download.sh"
    exit 1
fi

# WSL2 會自動繼承 Windows PATH（如 /mnt/c/Program Files/...），Buildroot 不允許 PATH 含空白
if printf '%s' "${PATH}" | grep -q '[[:space:]]'; then
    echo "偵測到 PATH 含有空白字元（常見於 WSL2），自動過濾含空白的路徑..."
    export PATH="$(printf '%s' "${PATH}" | tr ':' '\n' | grep -v -E '(^$|[[:space:]])' | paste -sd ':' -)"
fi

export BR2_EXTERNAL="${EXTERNAL_DIR}"
export BR2_DL_DIR="${DL_DIR}"
export RPI_PREBUILT_FW_DIR="${RPI_FW_DIR}"
JOBS="${JOBS:-$(nproc)}"
# 編譯日期只取一次，避免跨午夜時三個產出物日期不一致；可用 BUILD_DATE=YYYYMMDD 覆寫
BUILD_DATE="${BUILD_DATE:-$(date +%Y%m%d)}"
# commit 前六碼；不是 git repo 或還沒有任何 commit 時用 nogit
if COMMIT_FULL="$(git -C "${SCRIPT_DIR}" rev-parse --verify HEAD 2>/dev/null)"; then
    COMMIT_ID="${COMMIT_FULL:0:6}"
else
    COMMIT_ID="nogit"
    echo "警告：無法取得 git commit，檔名將使用 nogit"
fi
BUILD_ID="${BUILD_DATE}-${COMMIT_ID}"
# 匯出給 post-build.sh，寫入 rootfs 的 /etc/riserbot-version (SWUpdate 網頁的 Version 欄位)
export BUILD_ID
SDK_NAME="riserbot-os-sdk-${BUILD_ID}"

mkdir -p "${BUILD_OUT_DIR}" "${DL_DIR}" "${ARTIFACTS_DIR}"

# SWUpdate 設定：以 Buildroot 預設檔為底，開啟 sw-description 需要的 shellscript handler
SWUPDATE_CONFIG_OUT="${BUILD_OUT_DIR}/swupdate.config"
sed 's/^# CONFIG_SHELLSCRIPTHANDLER is not set$/CONFIG_SHELLSCRIPTHANDLER=y/' \
    "${BUILDROOT_DIR}/package/swupdate/swupdate.config" > "${SWUPDATE_CONFIG_OUT}.tmp"
if ! grep -q '^CONFIG_SHELLSCRIPTHANDLER=y$' "${SWUPDATE_CONFIG_OUT}.tmp"; then
    echo "錯誤：無法在 Buildroot 的 swupdate.config 中開啟 CONFIG_SHELLSCRIPTHANDLER"
    exit 1
fi
# 內容沒變就保留原檔的 mtime，避免重跑時觸發 swupdate 重新設定
if cmp -s "${SWUPDATE_CONFIG_OUT}.tmp" "${SWUPDATE_CONFIG_OUT}"; then
    rm -f "${SWUPDATE_CONFIG_OUT}.tmp"
else
    mv -f "${SWUPDATE_CONFIG_OUT}.tmp" "${SWUPDATE_CONFIG_OUT}"
fi

echo "============================================================"
echo "[1/4] 套用客製化設定 (rpi_universal_defconfig)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" rpi_universal_defconfig

echo ""
echo "============================================================"
echo "[2/4] 開始編譯 Rootfs、Packages 與產生映像檔 (使用 ${JOBS} 核心)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" BR2_JLEVEL="${JOBS}" -j"${JOBS}"

echo ""
echo "============================================================"
echo "[3/4] 產生 Buildroot SDK (使用 ${JOBS} 核心)..."
echo "============================================================"
make -C "${BUILDROOT_DIR}" O="${BUILD_OUT_DIR}" BR2_JLEVEL="${JOBS}" BR2_SDK_PREFIX="${SDK_NAME}" -j"${JOBS}" sdk

echo ""
echo "============================================================"
echo "[4/4] 整理輸出檔案至 ${ARTIFACTS_DIR}..."
echo "============================================================"
IMAGES_DIR="${BUILD_OUT_DIR}/images"

cp -f "${IMAGES_DIR}/riserbot-os.img.xz" "${ARTIFACTS_DIR}/riserbot-os-${BUILD_ID}.img.xz"
cp -f "${IMAGES_DIR}/riserbot-os.swu" "${ARTIFACTS_DIR}/riserbot-os-${BUILD_ID}.swu"

cp -f "${IMAGES_DIR}/${SDK_NAME}.tar.gz" "${ARTIFACTS_DIR}/"

echo ""
echo "============================================================"
echo "建置完成！輸出檔案位於 ${ARTIFACTS_DIR}："
ls -lh "${ARTIFACTS_DIR}"
echo "============================================================"
