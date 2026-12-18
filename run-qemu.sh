#!/usr/bin/env bash
# Riserbot OS - QEMU (raspi3b) 啟動腳本 (Ubuntu)
#
# 用法:
#   ./run-qemu.sh path/to/riserbot-os-xxxx.img.xz   # 或 .img / .zip，會重新解壓並準備
#   ./run-qemu.sh                                    # 沿用已準備好的 ./qemu-work
#
# 選項 (環境變數):
#   NET=1          掛 USB 網路 (SSH:2222 / 網頁:8080；QEMU 會印很多 usbnet 雜訊，預設關閉)
#   GUI=1          開 QEMU 視窗 (kernel 訊息會同時印在視窗與 serial)
#   WORK_DIR       工作目錄 (預設 ./qemu-work)
#   EXTRA_CMDLINE  追加 kernel 參數 (例如 init=/bin/sh)
#
# 離開 QEMU: Ctrl+A 然後 X
set -euo pipefail

WORK_DIR="${WORK_DIR:-$(pwd)/qemu-work}"
INPUT="${1:-}"

# ---- 相依套件 ----
need=()
command -v qemu-system-aarch64 >/dev/null || need+=(qemu-system-arm)
command -v qemu-img            >/dev/null || need+=(qemu-utils)
command -v mcopy               >/dev/null || need+=(mtools)
command -v sfdisk              >/dev/null || need+=(fdisk)
command -v xz                  >/dev/null || need+=(xz-utils)
command -v unzip               >/dev/null || need+=(unzip)
command -v fdtget              >/dev/null || need+=(device-tree-compiler)
if [ "${#need[@]}" -gt 0 ]; then
    echo "缺少套件，請先安裝:"
    echo "  sudo apt install ${need[*]}"
    exit 1
fi

mkdir -p "${WORK_DIR}"

# ---- 準備映像 (只在有給輸入檔時做) ----
if [ -n "${INPUT}" ]; then
    [ -f "${INPUT}" ] || { echo "找不到 ${INPUT}"; exit 1; }
    echo ">>> 解壓縮 ${INPUT} (約 1.7GB，請稍候，不要按 Ctrl+C)"
    rm -f "${WORK_DIR}/src.img"
    case "${INPUT}" in
        *.zip)
            tmpdir="$(mktemp -d)"
            unzip -o -q "${INPUT}" -d "${tmpdir}"
            inner="$(find "${tmpdir}" -maxdepth 2 \( -name '*.img.xz' -o -name '*.img' \) | head -1)"
            [ -n "${inner}" ] || { echo "zip 內找不到 .img / .img.xz"; exit 1; }
            case "${inner}" in
                *.xz) xz -dc "${inner}" > "${WORK_DIR}/src.img" ;;
                *)    cp "${inner}" "${WORK_DIR}/src.img" ;;
            esac
            rm -rf "${tmpdir}"
            ;;
        *.xz)  xz -dc "${INPUT}" > "${WORK_DIR}/src.img" ;;
        *.img) cp "${INPUT}" "${WORK_DIR}/src.img" ;;
        *)     echo "不支援的檔案類型: ${INPUT}"; exit 1 ;;
    esac

    echo ">>> 從 boot 分割區取出 kernel / dtb"
    start_sector="$(sfdisk -d "${WORK_DIR}/src.img" | sed -n 's/.*start= *\([0-9]\+\),.*/\1/p' | head -1)"
    [ -n "${start_sector}" ] || { echo "讀不到分割表"; exit 1; }
    offset=$((start_sector * 512))
    for f in kernel8.img bcm2710-rpi-3-b.dtb; do
        mcopy -n -i "${WORK_DIR}/src.img@@${offset}" "::${f}" "${WORK_DIR}/${f}"
    done

    echo ">>> 補成 2G 的 SD 卡映像 (QEMU 要求大小為 2 的次方)"
    mv -f "${WORK_DIR}/src.img" "${WORK_DIR}/sd.img"
    qemu-img resize -f raw "${WORK_DIR}/sd.img" 2G
fi

for f in kernel8.img bcm2710-rpi-3-b.dtb sd.img; do
    [ -f "${WORK_DIR}/${f}" ] || {
        echo "缺少 ${WORK_DIR}/${f}，請先給映像檔: ./run-qemu.sh <riserbot-os-*.img.xz>"
        exit 1
    }
done

# ---- 序列埠 (只改暫存 DTB，不動映像與原 DTB，不影響實機) ----
# 原 DTB 下 QEMU 的 PL011 是 serial1 (ttyAMA1)，且底下掛藍牙子節點，serdev 會接管序列埠而不建立 tty 裝置。
# rootfs 的 getty 開在 ttyAMA0，所以: 1) 對調 serial0/serial1 alias  2) 停用 PL011 底下的藍牙節點
DTB="${WORK_DIR}/bcm2710-rpi-3-b.dtb"
SERIAL_TTY="${SERIAL_TTY:-ttyAMA1}"
a0="$(fdtget -t s "${DTB}" /aliases serial0 2>/dev/null || true)"
a1="$(fdtget -t s "${DTB}" /aliases serial1 2>/dev/null || true)"
if [ -n "${a0}" ] && [ -n "${a1}" ]; then
    cp "${DTB}" "${WORK_DIR}/qemu.dtb"
    fdtput -t s "${WORK_DIR}/qemu.dtb" /aliases serial0 "${a1}"
    fdtput -t s "${WORK_DIR}/qemu.dtb" /aliases serial1 "${a0}"
    fdtput -t s "${WORK_DIR}/qemu.dtb" "${a1}/bluetooth" status disabled 2>/dev/null || \
        echo "!!! 無法停用 ${a1}/bluetooth (DTB 可能沒有這個節點)"
    DTB="${WORK_DIR}/qemu.dtb"
    SERIAL_TTY="ttyAMA0"
    echo ">>> DTB alias 已對調: serial0=$(fdtget -t s "${DTB}" /aliases serial0) serial1=$(fdtget -t s "${DTB}" /aliases serial1)"
    echo ">>> PL011 bluetooth status: $(fdtget -t s "${DTB}" "${a1}/bluetooth" status 2>/dev/null || echo 無此節點)"
else
    echo "!!! 讀不到 DTB 的 /aliases serial0/serial1 (a0='${a0}' a1='${a1}')，未對調"
fi

# ---- 啟動 ----
# GUI 模式讓 kernel 訊息也印在視窗 (tty1)；serial 永遠保留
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
    # raspi3b 不指定網路時 QEMU 會自動加一張預設 USB 網卡，會一直印 usbnet 雜訊
    args+=(-nic none)
fi

echo ">>> 使用 DTB: ${DTB}"
echo ">>> kernel cmdline: ${cmdline}"
echo ">>> 啟動 QEMU (離開: Ctrl+A 然後 X；登入 root / root；TCG 模擬很慢，開機請等幾分鐘)"
exec qemu-system-aarch64 "${args[@]}"
