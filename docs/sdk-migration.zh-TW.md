# 改用 riserbot-os SDK 編譯：前後端修改指南

目標：讓 `riserbot-frontend`、`riserbot-backend` 都用 riserbot-os 產出的 Buildroot SDK 交叉編譯，
**不再需要實體 Pi 上的 sysroot**（`sync-sysroot.sh`）、不再依賴 Ubuntu 的 `gcc-aarch64-linux-gnu` / clang。
同一套 SDK 也能直接給 GitHub Actions 使用。

> 標示 **【待驗證】** 的項目是我從 Buildroot 慣例推論的，尚未在實際 SDK 上跑過，動手前請先確認。

---

## 0. 現況盤點

| | frontend（Slint） | backend（riserbotd / C） |
|---|---|---|
| 交叉編譯 | CMake + SDK 的 aarch64 g++；Slint runtime 由 Corrosion 用 Rust 編（需 `aarch64-unknown-linux-gnu` target） | Ubuntu `aarch64-linux-gnu-gcc`，**不需要 sysroot** |
| toolchain 檔 | `cmake/riserbot-sdk.cmake` | `cmake/aarch64-linux.cmake`（預設 `-static`） |
| 部署目標 | Raspberry Pi OS（`pi@riserbot.local`） | 同左 |
| 相依 | Slint（linuxkms backend）：libdrm / gbm、EGL/GLES、libinput、libudev、libxkbcommon、fontconfig | 靜態庫 mongoose + mbedTLS（FetchContent） |
| 前置腳本 | 舊流程的 sysroot 同步腳本（Slint 版不再需要） | 無 |

> 前端使用 Slint 的 **C++ API**（CMake 專案）。

riserbot-os 現況（`external/configs/rpi_universal_defconfig`）：

- Buildroot 2025.02.x、Bootlin AArch64 glibc 預編譯 toolchain
- **Qt 已全部移除**。圖形堆疊保留 Mesa3D（VC4/V3D，EGL/GLES）+ libinput，並補上 Slint linuxkms 需要的 `MESA3D_GBM`、`LIBXKBCOMMON`、`FONTCONFIG`
- 已有：NetworkManager、openssh（`/etc/ssh/sshd_config` 已允許 root 登入）、rsync、**gdbserver**
- `build.sh` 會產 `riserbot-os-sdk-<日期>-<commit>.tar.gz`，README 已有使用範例
- 登入帳號 `root` / `root`，主機名 `riserbot-os.local`

### 結論

- **frontend：** 不再需要 sysroot，也不需要 host 端 moc/rcc/lrelease。`.slint` 由 CMake 的 `slint_target_sources` 在編譯期轉成 C++；但 **build 主機需要 Rust 工具鏈**（Slint C++ runtime 從原始碼編譯，見 §3.1）。
- **backend：** 本來就沒有 sysroot，改 SDK 的好處是 toolchain 版本固定、能改成動態連結（解決 `getaddrinfo`/DNS 的靜態 glibc 問題），以及 CI 好做。
- **兩邊的部署目標都要從 Pi OS 改成 riserbot-os**。SDK 編出的執行檔連結的是 Buildroot 的 glibc，**不能**放到 Raspberry Pi OS 上跑。

---

## 1. riserbot-os 端（先做，其他都依賴它）

### 1.1 Slint 執行期函式庫（已完成）

Slint 的 linuxkms backend 直接走 DRM/KMS，不需要 Qt 或 X11/Wayland。defconfig 內對應項目：

```
BR2_PACKAGE_MESA3D_GBM=y          # DRM buffer 配置（EGL surface 用）
BR2_PACKAGE_LIBXKBCOMMON=y        # 鍵盤映射（libinput 之上）
BR2_PACKAGE_FONTCONFIG=y          # 系統字型查找
# 已有：MESA3D（EGL/GLES + VC4/V3D）、LIBINPUT、eudev、WQY_MICROHEI（繁中字型，自建套件 external/package/wqy-microhei）
```

這些套件的 header 與 `.pc` 會進 SDK 的 sysroot，Slint runtime 的 Rust `-sys` crate 用 `pkg-config` 交叉查找（見 §3.1）。
**【待驗證】** 第一次建置後確認 SDK sysroot 內有 `libinput.pc`、`libudev.pc`、`xkbcommon.pc`、`gbm.pc`、`fontconfig.pc`。

渲染器選擇（**【待驗證】** 實機比較效能）：

- `femtovg`（OpenGL ES，依賴最少，建議先用）
- `skia`（品質較好但 build 時間與體積大很多）
- `software`（無 GPU 的後備，不需要 Mesa）

字型：Slint 會用 fontconfig / 系統字型，也可以在 `.slint` 內用 `import "./fonts/xxx.ttf"` 把字型打包進執行檔，這樣不依賴 rootfs 字型。

### 1.2 確認 SDK 內容

`./build.sh` 後解開 SDK，確認以下路徑存在（**【待驗證】**）：

```
$SDK/relocate-sdk.sh
$SDK/environment-setup
$SDK/share/buildroot/toolchainfile.cmake
$SDK/bin/aarch64-buildroot-linux-gnu-gcc            # 前綴以實際為準
$SDK/aarch64-buildroot-linux-gnu/sysroot/usr/lib/pkgconfig/libinput.pc
$SDK/aarch64-buildroot-linux-gnu/sysroot/usr/include/gbm.h
```

### 1.3 SDK 要穩定可取得

目前 `build.yml` 只在 `v*` tag 才 release；SDK 需要以固定 tag 下載。
建議再把 SDK 固定檔名一份複製（例如 `riserbot-os-sdk-latest.tar.gz` 之類），或直接在 `gh release download` 用 `--pattern 'riserbot-os-sdk-*.tar.gz'`（本文件採後者，不用改 build）。

### 1.4 SSH 登入（部署腳本用）

已完成：rootfs overlay 內有 `/etc/ssh/sshd_config`（`PermitRootLogin yes`、允許密碼登入、含 sftp subsystem），開機後即可 `ssh root@riserbot-os.local`。
正式出貨前建議改成只允許公鑰（放 `rootfs-overlay/root/.ssh/authorized_keys`，並把 `PasswordAuthentication` 改 `no`）。

### 1.5 backend 的 udev / polkit 規則（選用）

backend 有 `system/udev/60-riserbot-backlight.rules` 與 `system/polkit/50-riserbot-network.rules`，是給 Pi OS（非 root 的 `pi` 使用者）用的。
riserbot-os 以 root 執行時通常不需要；若之後改非 root 執行，再把 udev 規則放進 overlay（Buildroot 用 eudev，語法相容），polkit 則需另外開 `BR2_PACKAGE_POLKIT`。

---

## 2. 共用：SDK 安裝腳本

兩個 repo 都需要「下載 → 解壓 → relocate」。把它抽成一支腳本，放在各 repo 的 `scripts/install-sdk.sh`（或放 riserbot-os 再讓兩邊引用）。

```bash
#!/usr/bin/env bash
# 下載並安裝 riserbot-os SDK。已安裝則略過。
# Usage: scripts/install-sdk.sh
#   RB_SDK_TAG   riserbot-os 的 release tag（必填，或寫死預設值，建議釘版本）
#   RB_SDK_DIR   安裝位置（default ~/riserbot-sdk）
#   RB_SDK_REPO  default the-riser-bot/riserbot-os
set -euo pipefail
tag="${RB_SDK_TAG:?set RB_SDK_TAG, e.g. v1.0.0}"
repo="${RB_SDK_REPO:-the-riser-bot/riserbot-os}"
dir="${RB_SDK_DIR:-$HOME/riserbot-sdk}"

if [ -f "$dir/.installed-$tag" ]; then echo "SDK $tag already at $dir"; exit 0; fi
command -v gh >/dev/null || { echo "need GitHub CLI (gh)" >&2; exit 1; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
gh release download "$tag" --repo "$repo" --pattern 'riserbot-os-sdk-*.tar.gz' --dir "$tmp"
rm -rf "$dir"; mkdir -p "$dir"
tar -xf "$tmp"/riserbot-os-sdk-*.tar.gz -C "$dir" --strip-components=1
"$dir/relocate-sdk.sh"
touch "$dir/.installed-$tag"
echo "SDK ready: $dir"
```

SDK 是 x86_64 Linux 執行檔，**只能在 Linux / WSL2 用**（Windows 原生 PowerShell 不行）。

---

## 3. riserbot-frontend 修改

### 3.1 交叉編譯設定

#### 重點：Slint C++ 需要 Rust 工具鏈

Slint 沒有提供 aarch64 的預編譯 C++ 套件，所以要用 CMake `FetchContent` 取原始碼，由 Corrosion 呼叫 cargo 編 runtime。
**Build 主機（PC / CI）需要 Rust**（`rustup`，並加 `aarch64-unknown-linux-gnu` target）；**C++ 程式本身仍由 SDK 的 g++ 編譯與連結**。
Slint 的 `.slint` compiler 會以 host 目標編譯並在 PC 上執行，不會進裝置。**【待驗證】** 交叉編譯時 compiler 的建置方式（版本不同略有差異，必要時 `cargo install slint-compiler` 並指定給 CMake）。

#### 3.1.1 新增 `cmake/riserbot-sdk.cmake`

直接包 SDK 提供的 toolchain 檔，另外告訴 Corrosion 目標 Rust triple：

```cmake
# Cross-compile riserbot-frontend with the riserbot-os Buildroot SDK.
if(NOT DEFINED ENV{RB_SDK} AND NOT DEFINED RB_SDK)
  message(FATAL_ERROR "RB_SDK is not set; run scripts/install-sdk.sh and export RB_SDK")
endif()
if(NOT DEFINED RB_SDK)
  set(RB_SDK "$ENV{RB_SDK}")
endif()

include("${RB_SDK}/share/buildroot/toolchainfile.cmake")

# Corrosion 要編 Slint runtime 的 Rust target（C/C++ linker 由 SDK 的 gcc 提供）
set(Rust_CARGO_TARGET aarch64-unknown-linux-gnu CACHE STRING "")
```

#### 3.1.2 `CMakeLists.txt` 的 Slint 設定

只開 linuxkms + femtovg，關掉預設的 winit / Qt backend（省下 X11 / Wayland / Qt 相依）：

```cmake
cmake_minimum_required(VERSION 3.21)
project(riserbot-frontend LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)

include(FetchContent)
FetchContent_Declare(Slint
  GIT_REPOSITORY https://github.com/slint-ui/slint.git
  GIT_TAG        v1.x.y          # 釘版本；【待驗證】選定實際版本
  SOURCE_SUBDIR  api/cpp)

# 在 FetchContent_MakeAvailable 之前設定
set(SLINT_FEATURE_BACKEND_LINUXKMS ON  CACHE BOOL "")
set(SLINT_FEATURE_BACKEND_WINIT    OFF CACHE BOOL "")
set(SLINT_FEATURE_BACKEND_QT       OFF CACHE BOOL "")
set(SLINT_FEATURE_RENDERER_FEMTOVG ON  CACHE BOOL "")
set(SLINT_FEATURE_RENDERER_SKIA    OFF CACHE BOOL "")
set(SLINT_FEATURE_RENDERER_SOFTWARE OFF CACHE BOOL "")
set(SLINT_FEATURE_GETTEXT          ON  CACHE BOOL "")
FetchContent_MakeAvailable(Slint)

add_executable(riserbot-frontend src/main.cpp)
slint_target_sources(riserbot-frontend ui/app-window.slint)
target_link_libraries(riserbot-frontend PRIVATE Slint::Slint)
```

> `SLINT_FEATURE_*` 名稱依版本而異，**【待驗證】** 對照該版本 `api/cpp/docs` 的 CMake 說明。
> Slint 的 linuxkms backend 依賴 libinput / libudev / libxkbcommon / gbm / fontconfig，Rust 端的 `-sys` crate 會用 `pkg-config` 找。
> 交叉編譯時需讓 pkg-config 指向 SDK sysroot；Buildroot 的 toolchainfile 通常已設好，若找不到，在 `riserbot-sdk.cmake` 補：
> `set(ENV{PKG_CONFIG_SYSROOT_DIR} "${RB_SDK}/aarch64-buildroot-linux-gnu/sysroot")` 與 `set(ENV{PKG_CONFIG_LIBDIR} "…/usr/lib/pkgconfig:…/usr/share/pkgconfig")`、`set(ENV{PKG_CONFIG_ALLOW_CROSS} 1)`。**【待驗證】**

### 3.2 修改 `scripts/deploy.sh`

`--cross` 區塊改用 SDK。差異重點：

```diff
-#   --cross: 改在 PC 交叉編譯（aarch64），只把執行檔 rsync 到 Pi；需先跑 scripts/sync-sysroot.sh。預設仍是在 Pi 上原生建置
+#   --cross: 用 riserbot-os SDK 在 PC 交叉編譯，只把執行檔 rsync 到裝置；需先跑 scripts/install-sdk.sh 並設 RB_SDK
-#   RB_SYSROOT (default ~/sysroot-pi)  RB_HOST_QT（...）
+#   RB_SDK (default ~/riserbot-sdk)
-ask PI_HOST "Pi host/IP" riserbot.local; ask PI_USER "Pi user" pi
+ask PI_HOST "Device host/IP" riserbot-os.local; ask PI_USER "Device user" root
```

`--cross` 區塊（原 step 2、3）改為：

```bash
if [ $cross = 1 ]; then
  sdk="${RB_SDK:-$HOME/riserbot-sdk}"
  export RB_SDK="$sdk"   # toolchain 檔的 try_compile 只看得到環境變數
  step 2 "Checking riserbot-os SDK"
  [ -f "$sdk/share/buildroot/toolchainfile.cmake" ] || { echo "no SDK at $sdk: run scripts/install-sdk.sh" >&2; exit 1; }
  command -v cargo >/dev/null || { echo "need Rust (rustup) to build the Slint runtime" >&2; exit 1; }
  rustup target list --installed | grep -q aarch64-unknown-linux-gnu \
    || rustup target add aarch64-unknown-linux-gnu
  if [ $build = 1 ]; then
    step 3 "Cross-compiling with the SDK"
    cmake -S "$src" -B "$cross_out" -G Ninja -DCMAKE_BUILD_TYPE="$type" -DCMAKE_CXX_FLAGS=-g \
          -DCMAKE_TOOLCHAIN_FILE="$src/cmake/riserbot-sdk.cmake"
    cmake --build "$cross_out" --target riserbot-frontend
  else
    step 3 "Skipped build (--no-build)"
  fi
  # step 4（rsync 執行檔與選用的 fonts/）不變
fi
```

被移除的檢查：`clang++`/`ld.lld`、`RB_HOST_QT`、`sysroot/usr/include`。

### 3.3 其他

- **刪除** `scripts/sync-sysroot.sh`、`cmake/aarch64-linux.cmake`（或確定還要在 Pi OS 上開發才保留，見 §6）。
- **原生模式**（無 `--cross`，rsync 原始碼到 Pi 上建）：riserbot-os 沒有編譯器與開發標頭，**不能用**，建議移除或直接報錯。
- `--debug` 區塊的 gdbserver 檢查訊息 `run setup-pi.sh from riserbot-device` 改成 `riserbot-os 已內建 gdbserver，確認 defconfig 的 BR2_PACKAGE_GDB_SERVER=y`。
- **執行時平台設定**：Qt 的 `QT_QPA_PLATFORM=eglfs` 全部移除，改用 Slint 的環境變數（**【待驗證】** 名稱依版本）：
  - `SLINT_BACKEND=linuxkms`（或編譯時只開 linuxkms，就不用設）
  - `SLINT_KMS_ROTATION=0|90|180|270`（螢幕旋轉）
  - 指定 DRM 裝置若有多個（HDMI / DSI），確認實機的 `/dev/dri/card*`
  - 觸控由 libinput 處理，確認 `/dev/input/event*` 權限（root 執行無問題）
- **i18n**：Qt 的 `lrelease` / `.ts` 改為 gettext（`@tr("…")` + `.po`）。用 `slint-tr-extractor` 抽字串；在 CMake 用 `slint_target_sources(... )` 的 `BUNDLE_TRANSLATIONS`／`slint_target_translations`（【待驗證】名稱依版本）把 `.po` 打包進執行檔，rootfs 不需要 gettext。
- **網路 / 與 backend 通訊**：Qt Network 沒了。C++ 端可用 libcurl（`BR2_PACKAGE_LIBCURL` + mbedTLS 或 openssl）、或與 backend 同樣的 mongoose（FetchContent）當 HTTP/WebSocket client。**【待驗證】** 依 frontend 實際用到的 API 選擇，並補對應 `BR2_PACKAGE_*`。
- **事件迴圈與執行緒**：`QTimer` / `QThread` / signals-slots 沒有直接對應。Slint 的 UI 只能在主執行緒操作：背景執行緒完成後用 `slint::invoke_from_event_loop()` 回主執行緒更新；週期任務用 `slint::Timer`。
- `README` 的 Cross-compile 段落與 `AGENTS.md` 內提到 sysroot / Pi OS / Qt 的地方一併更新。

---

## 4. riserbot-backend 修改

### 4.1 新增 `cmake/riserbot-sdk.cmake`

```cmake
# Cross-compile riserbotd with the riserbot-os Buildroot SDK (dynamic link against the SDK's glibc).
if(NOT DEFINED ENV{RB_SDK} AND NOT DEFINED RB_SDK)
  message(FATAL_ERROR "RB_SDK is not set; run scripts/install-sdk.sh and export RB_SDK")
endif()
if(NOT DEFINED RB_SDK)
  set(RB_SDK "$ENV{RB_SDK}")
endif()
include("${RB_SDK}/share/buildroot/toolchainfile.cmake")
```

不要在這裡加 `-static`。SDK 的 glibc 與裝置上的完全一致，動態連結沒有版本落差問題，
原本 `aarch64-linux.cmake` 註解擔心的「`getaddrinfo`/DNS 在靜態 glibc 下有問題（天氣、行事曆用得到）」也一併解決。

### 4.2 修改 `scripts/deploy.sh`

```diff
-#   PI_HOST (default riserbot.local ...)  PI_USER (default pi)  PI_DIR (default ~/riserbot)
-#   BUILD_TYPE (default Debug)  RB_STATIC (default ON; OFF = dynamic link, needs Pi glibc >= PC glibc)
+#   PI_HOST (default riserbot-os.local ...)  PI_USER (default root)  PI_DIR (default ~/riserbot)
+#   BUILD_TYPE (default Debug)  RB_SDK (default ~/riserbot-sdk)
-ask PI_HOST "Pi host/IP" riserbot.local; ask PI_USER "Pi user" pi
+ask PI_HOST "Device host/IP" riserbot-os.local; ask PI_USER "Device user" root
```

建置步驟：

```diff
-  command -v aarch64-linux-gnu-gcc >/dev/null || { echo "missing: sudo apt install gcc-aarch64-linux-gnu" >&2; exit 1; }
-  cmake -S "$src" -B "$out" -G Ninja -DCMAKE_BUILD_TYPE="$type" -DCMAKE_C_FLAGS="-g" -DRB_STATIC="${RB_STATIC:-ON}" \
-        -DCMAKE_TOOLCHAIN_FILE="$src/cmake/aarch64-linux.cmake"
+  sdk="${RB_SDK:-$HOME/riserbot-sdk}"; export RB_SDK="$sdk"
+  [ -f "$sdk/share/buildroot/toolchainfile.cmake" ] || { echo "no SDK at $sdk: run scripts/install-sdk.sh" >&2; exit 1; }
+  cmake -S "$src" -B "$out" -G Ninja -DCMAKE_BUILD_TYPE="$type" -DCMAKE_C_FLAGS="-g" \
+        -DCMAKE_TOOLCHAIN_FILE="$src/cmake/riserbot-sdk.cmake"
   cmake --build "$out" --target riserbotd
```

`gdbserver` 的提示訊息 `Pi: sudo apt install gdbserver` 改為「riserbot-os 已內建」。

### 4.3 其他

- `scripts/setup-debug.sh`、`launch.json.example`：預設主機改 `riserbot-os.local`；`miDebuggerPath` 若用 `gdb-multiarch`，改指向 SDK 的 `$RB_SDK/bin/aarch64-buildroot-linux-gnu-gdb`（需 `BR2_PACKAGE_HOST_GDB=y`，**【待驗證】**，否則 `gdb-multiarch` 也能連 gdbserver）。
- `RB_STATIC` 選項在 SDK 流程下無用，可移除；`cmake/aarch64-linux.cmake` 保留給 Pi OS 開發（見 §6）。
- 測試：`tests/*.py` 在 PC 上跑本機版（`cmake -B build && ctest`），與 SDK 無關，不用改。
- FetchContent 抓 mbedTLS 在交叉編譯下正常運作，無需調整；CI 環境要能連外網。

---

## 5. GitHub Actions

### 5.1 可重用的 SDK 安裝步驟

兩個 repo 的 workflow 都可以用同樣的前置步驟（下載 token：`riserbot-os` 若是 private，需建 PAT / GitHub App token 存成 secret `SDK_REPO_TOKEN`；public 則用 `${{ github.token }}`）：

```yaml
      - name: Cache SDK
        id: sdk-cache
        uses: actions/cache@v4
        with:
          path: ~/riserbot-sdk
          key: riserbot-sdk-${{ env.RB_SDK_TAG }}

      - name: Install SDK
        if: steps.sdk-cache.outputs.cache-hit != 'true'
        env:
          GH_TOKEN: ${{ secrets.SDK_REPO_TOKEN }}
        run: scripts/install-sdk.sh
```

並在 job 層設：

```yaml
    env:
      RB_SDK_TAG: v1.0.0          # 釘版本，升級 SDK 時才改
      RB_SDK: /home/runner/riserbot-sdk
```

### 5.2 backend `.github/workflows/build.yml`（範例）

```yaml
name: Build riserbotd
on: [push, pull_request, workflow_dispatch]
jobs:
  build:
    runs-on: ubuntu-24.04
    env:
      RB_SDK_TAG: v1.0.0
      RB_SDK: /home/runner/riserbot-sdk
    steps:
      - uses: actions/checkout@v4
        with: { submodules: recursive }
      # …Cache SDK / Install SDK（見 5.1）…
      - name: Configure and build
        run: |
          cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
                -DCMAKE_TOOLCHAIN_FILE=cmake/riserbot-sdk.cmake
          cmake --build build --target riserbotd
      - uses: actions/upload-artifact@v4
        with: { name: riserbotd-aarch64, path: build/riserbotd }
```

### 5.3 frontend `.github/workflows/build.yml`（範例）

```yaml
name: Build riserbot-frontend
on: [push, pull_request, workflow_dispatch]
jobs:
  build:
    runs-on: ubuntu-24.04
    env:
      RB_SDK_TAG: v1.0.0
      RB_SDK: /home/runner/riserbot-sdk
    steps:
      - uses: actions/checkout@v4
        with: { submodules: recursive }      # external/ui-common、contracts
      # …Cache SDK / Install SDK（見 5.1）…
      # Slint C++ runtime 需從原始碼用 Rust 編譯（Corrosion），host 要有 Rust 與 aarch64 target
      - uses: dtolnay/rust-toolchain@stable
        with: { targets: aarch64-unknown-linux-gnu }
      - uses: Swatinem/rust-cache@v2
        with: { workspaces: build }
      - name: Configure and build
        run: |
          cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
                -DCMAKE_TOOLCHAIN_FILE=cmake/riserbot-sdk.cmake
          cmake --build build --target riserbot-frontend
      - uses: actions/upload-artifact@v4
        with:
          name: riserbot-frontend-aarch64
          path: build/riserbot-frontend
```

若字型沒有用 `import` 打包進執行檔，Release 要把 `fonts/` 一起帶走。

---

## 6. 開發情境：還要不要保留 Pi OS 路徑？

| 情境 | 建議 |
|---|---|
| 所有裝置最終都跑 riserbot-os | 全面改用 SDK，刪掉 `sync-sysroot.sh` 與舊 toolchain 檔 |
| 開發機仍在 Pi OS 上測 | 保留舊腳本當 `--cross-piOS`（或 `RB_TARGET=pios`），預設改 SDK |

建議策略：先**新增** SDK 路徑、與舊路徑並存跑通，確認 frontend / backend 在 riserbot-os 實機正常後，再刪除舊腳本。

---

## 7. 建議的實作順序

1. riserbot-os：（Qt 移除、Slint 函式庫、SSH 設定已完成）重編並發 release（含 SDK）。
2. 在本機（WSL2）手動走一遍：`install-sdk.sh` → `cmake -DCMAKE_TOOLCHAIN_FILE=…` 編 backend（C，最簡單），確認 `file riserbotd` 是 aarch64 動態執行檔。
3. 編 frontend：先跑通最小的 Slint hello-world 在實機 linuxkms 上顯示，再移植完整 UI。
4. `deploy.sh --run` 部署到裝置驗證。
5. 加兩個 repo 的 Actions workflow，讓 SDK 快取生效。
6. 清理舊腳本與文件（README / AGENTS.md）。

## 8. 風險與待確認

- SDK 的實際目錄結構、toolchain 前綴、sysroot 內 `.pc` 檔是否齊全（§1.2、§3.1）。
- Slint linuxkms 在 Pi（VC4/V3D）上的渲染器選擇與效能、DRM 裝置編號、觸控校正，需實機驗證。
- 原本 QML 的 UI 與 `ui-common` 共用元件要整個重寫成 `.slint`，這是最大的工作量，與 SDK 無關。
- 兩個 frontend submodule（`external/ui-common`、`external/contracts`）在 CI 需 `submodules: recursive`；若是 private repo 需要額外的存取權。
- SDK 體積大（通常數百 MB），Actions 快取上限 10 GB / repo，通常夠用。
- 前後端與 riserbot-os 三個 repo 版本需對得上；SDK 升級時，先在 CI 把 `RB_SDK_TAG` 改一個 PR 驗證再合併。
