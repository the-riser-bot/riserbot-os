# riserbot-os

[English](README.md) | 繁體中文

[RiserBot](https://github.com/the-riser-bot/riserbot) 用的 Buildroot 作業系統，支援 Raspberry Pi 3 / 4 / CM4 / 5（64-bit）。

## 建置
x86_64 Ubuntu / Debian / WSL2：
```bash
sudo apt-get install -y git build-essential bc bison flex libssl-dev cpio unzip rsync wget file xz-utils
./download.sh
./build.sh
```

產出在 `out/artifacts/`：
| 檔案 | 用途 |
|---|---|
| `riserbot-os-<date>-<commit>.img.xz` | SD 卡映像檔 |
| `riserbot-os-<date>-<commit>.swu` | OTA 更新檔 |
| `riserbot-os-sdk-<date>-<commit>.tar.gz` | 交叉編譯 SDK |

## 使用
- 燒錄：`xzcat <image>.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync`
- 登入：`root` / `root`，hostname `riserbot-os.local`
- Wi-Fi：`nmcli device wifi connect "<SSID>" password "<PASSWORD>"`
- OTA：開啟 `http://riserbot-os.local:8080`，上傳 `.swu` 後重新開機

## SDK
```bash
tar xf riserbot-os-sdk-<date>-<commit>.tar.gz -C /opt/
export SDK=/opt/riserbot-os-sdk-<date>-<commit>
$SDK/relocate-sdk.sh
source $SDK/environment-setup

cmake -S <project> -B build -DCMAKE_TOOLCHAIN_FILE=$SDK/share/buildroot/toolchainfile.cmake
cmake --build build -j$(nproc)
```
