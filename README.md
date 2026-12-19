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

## Use
- Flash: `xzcat <image>.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync`
- Login: `root` / `root`, hostname `riserbot-os.local`
- Wi-Fi: `nmcli device wifi connect "<SSID>" password "<PASSWORD>"`
- OTA: open `http://riserbot-os.local:8080`, upload the `.swu`, reboot
- Service control: the System Info page of `:8080` has Start / Stop / Restart buttons for the backend and frontend (they run `/root/riserbot.sh` through a small endpoint on port 8081, only for requests coming from that page; there is no login)
- Logs: kept on the large `/data` partition in `/data/log` (`riserbotd-`, `frontend-`, `ipc-` + date `.log`), last 14 days only; the IPC log masks tokens/passwords. Browse and download them from the **Logs** page at `http://riserbot-os.local:8080`
