# riserbot-os

English | [繁體中文](README.zh-TW.md)

Buildroot-based OS for [RiserBot](https://github.com/the-riser-bot/riserbot), for Raspberry Pi 3 / 4 / CM4 / 5 (64-bit).

## Build
On x86_64 Ubuntu / Debian / WSL2:
```bash
sudo apt-get install -y git build-essential bc bison flex libssl-dev cpio unzip rsync wget file xz-utils
./download.sh
./build.sh
```

Output in `out/artifacts/`:
| File | Use |
|---|---|
| `riserbot-os-<date>-<commit>.img.xz` | SD card image |
| `riserbot-os-<date>-<commit>.swu` | OTA update |
| `riserbot-os-sdk-<date>-<commit>.tar.gz` | Cross-compile SDK |

## Use
- Flash: `xzcat <image>.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync`
- Login: `root` / `root`, hostname `riserbot-os.local`
- Wi-Fi: `nmcli device wifi connect "<SSID>" password "<PASSWORD>"`
- OTA: open `http://riserbot-os.local:8080`, upload the `.swu`, reboot

## SDK
```bash
tar xf riserbot-os-sdk-<date>-<commit>.tar.gz -C /opt/
export SDK=/opt/riserbot-os-sdk-<date>-<commit>
$SDK/relocate-sdk.sh
source $SDK/environment-setup

cmake -S <project> -B build -DCMAKE_TOOLCHAIN_FILE=$SDK/share/buildroot/toolchainfile.cmake
cmake --build build -j$(nproc)
```
