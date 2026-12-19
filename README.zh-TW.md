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

## 使用
- 燒錄：`xzcat <image>.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync`
- 登入：`root` / `root`，hostname `riserbot-os.local`
- Wi-Fi：`nmcli device wifi connect "<SSID>" password "<PASSWORD>"`
- OTA：開啟 `http://riserbot-os.local:8080`，上傳 `.swu` 後重新開機
- 服務控制：`:8080` 的 System Info 頁有後端／前端的 Start / Stop / Restart 按鈕（透過 8081 埠的小服務執行 `/root/riserbot.sh`，只接受來自該頁面的請求；沒有登入機制）
- Log：存放在大空間的 `/data` 分區 `/data/log`（`riserbotd-`、`frontend-`、`ipc-` 加日期 `.log`），只保留最近 14 天；IPC log 會遮掉 token／密碼。可在 `http://riserbot-os.local:8080` 的 **Logs** 頁調閱與下載
