# TB323FU — LineageOS 24 构建 / 打包 / 发布

作者/维护者：自恋也是种美（krollv），@DeepSeek V4.1 Flash 1017
License: Apache-2.0（自有脚本与文档）；`patches/` 中的上游文件保留原许可证

本仓库把「TB323FU 能开机」变成「别人可以复刻同一套系统」：**8 个项目的框架补丁、构建脚本、
23 项卡刷包打包流程、刷写契约与验收清单**。

设备树与 12 篇 bring-up 文档在
[`UGY1412/android_device_lenovo_TB323FU`](https://github.com/UGY1412/android_device_lenovo_TB323FU)。

---

## 1. 现状（2026-12-05）

| 项 | 状态 |
|---|---|
| 构建 | `lineage_TB323FU-cp2a-userdebug`，`m -j6 systemimage systemextimage productimage` 通过 |
| 启动 | `_b` 槽进系统桌面，`sys.boot_completed=1`；连续 3 次重启通过 |
| 加密 | FBE `ro.crypto.state=encrypted`，`type=file` |
| 设备特性 | 平行世界虚化与 overview 交接、双 App 并行、能效/温控档位、触觉、双击唤醒、手电筒、任务栏/QS 调校（见 [docs/13-FEATURES.md](docs/13-FEATURES.md)） |
| 发布包 | v1.0 = `24.0-20261201-UNOFFICIAL-TB323FU.zip`（已真机验证）；`20261203` 修复包**未真机验收** |
| 已知问题 | 见 [docs/13-FEATURES.md §4](docs/13-FEATURES.md) 与设备树仓 `docs/04-HARDWARE-SUPPORT.md` |

> 这是 **UNOFFICIAL** 移植，不是 LineageOS 官方设备；当前不满足官方 charter
> （SELinux permissive、dm-verity off、test-keys 等），请勿按"稳定官方版"预期使用。

## 2. 下载（Release）

- **v1.0（20261201，真机已验证）**：
  https://github.com/UGY1412/TB323FU-lineageos-build/releases/tag/v1.0
  整包 2,696,980,773 B，sha256 `d286565a779fa73dedceff3dc8cc8b4f6e5fdaba2c611208c268584cc2416256`。
  GitHub 单附件上限 2 GiB，已拆成 `.part1`（1.90 GB）+ `.part2`（0.797 GB）；
  连同 `SHA256SUMS.txt`、`join.sh` / `join.ps1` 一起下载，同目录执行 join 脚本即可。
- 20261203 安装器修复包**未真机验收**，暂不发布。

## 3. 这套系统改了什么（补丁集）

| 项目 | 内容 |
|---|---|
| `frameworks/base`（含 SystemUI） | letterbox/平行世界虚化、Activity OPEN 空 bounds 回退、SnapshotSplash 侧带、手势/返回热区、状态栏与 QS、音量面板、动画倍率 |
| `packages/apps/Launcher3` | overview/Quickstep 过渡、任务栏 stash/translation、卡片圆角、桌面全屏绘制 |
| `packages/apps/Settings` | 设备调校入口、平行世界、动画倍率、任务栏模式、导航条提示、网络流量、关于设备面板 |
| `packages/apps/LineageParts` | 设备调校页（能效档/温控） |
| `packages/apps/Updater` | 本地 OTA 限制（AB 包不得进 Updater） |
| `lineage-sdk` | 平行世界相关设置键 |
| `vendor/lineage` | 版本串；aconfig flag 值 |
| `build/release` | aconfig flag 值（虚化/letterbox/embedding 等） |

补丁以 `patches/BASELINE.txt` 钉住的提交号为父生成；`scripts/10-apply-patches.sh` 会先
`git apply --check` 再应用，失败即停。

## 4. 快速开始

前置：Ubuntu 24.04（WSL2 可用）、≥16 核 / ≥32 GB RAM / ≥400 GB 空闲 SSD、`repo`、
原厂 TB323FU 固件（用于提取 blobs 与 `boot.img`）。

```bash
# 0) 取本仓库
git clone https://github.com/UGY1412/TB323FU-lineageos-build tb323fu-build
export PATH="$PWD/tb323fu-build/scripts:$PATH"

# 1) 同步 LineageOS 24.0（约 280 GB，数小时）
bash tb323fu-build/scripts/00-sync.sh

# 2) 放设备树
git clone https://github.com/UGY1412/android_device_lenovo_TB323FU device/lenovo/TB323FU

# 3) 提取原厂 blobs（用你自己的固件 dump）
bash tb323fu-build/scripts/20-extract-blobs.sh /path/to/firmware-dump

# 4) 提取构建所需原厂内核（仓库不含二进制）
bash device/lenovo/TB323FU/tools/extract-stock-images.sh /path/to/boot.img

# 5) 打补丁（8 个项目）
bash tb323fu-build/scripts/10-apply-patches.sh

# 6) 构建
bash tb323fu-build/scripts/30-build.sh

# 7) 打包 + 签名（用自己的密钥；见 docs/14）
KEYDIR=/path/to/your-keys bash tb323fu-build/scripts/40-package.sh

# 8) 校验产物
bash tb323fu-build/scripts/50-verify.sh release/lineage-24.0-*-UNOFFICIAL-TB323FU.zip
```

## 5. 关键约束（不遵守会浪费数小时或变砖）

- **`m -j6`**：`-j12/-j18` 会让 4 个 metalava JVM（各 ~3 GB）互相挤爆（exit 137 + 20 min stall）。
- **只刷 `_b`**：本设备 A 槽是原厂旧链、无本项目逻辑分区；安装器固定写 `_b`，装完切回 B。
- **首次从原厂转入必须先 Factory reset**：安装器的干净安装门禁按 `/data`、`/metadata` 状态判定，未清数据会在写分区前拒绝。
- **AB 类型包（`metadata.pb` 里 `type=1`）绝不能丢进 Updater**：会走 `update_engine` 切槽。
- **sparse 镜像首 4 字节 `3aff 26ed` 就是 sparse，直接刷，禁止再 `img2simg`**（本项目曾因此 bootloop）。
- **`fastboot flash` 逻辑分区必须进 fastbootd**（`getvar is-userspace=yes`）。
- 大文件只在 WSL ext4 上打包/签名，最后 `cp` 一次到 Windows 盘（9p 小 I/O 慢 8–13 倍）。
- 不要用 PowerShell 改中文文档（PS5.1 会按 GBK 读 UTF-8 → 双重编码）；用 `edit`/Python UTF-8。

## 6. 合规边界（必读）

- **仓库零二进制**：不含原厂 `Image`、`dtbo.img`、blobs、APK、镜像。
- 原厂内核/模块是 **GPLv2** 二进制，blobs 与 `GameHub`/`Via` 是**联想专有**；
  仓库只给提取脚本与清单，由使用者从**自己合法持有的固件**提取。
- 仓库内的 **Release 分片**（如启用）含原厂启动链与专有 `vendor/odm` 镜像：
  版权归联想/高通等原权利人；本项目不主张任何权利，仅作**互操作与个人使用**分发；
  不提供担保；如权利人异议，按 `docs/COMPLIANCE.md` 的 72h 下架流程处理。
- 签名：本项目不发布私钥。用自己的 `release.x509.pem`/`release.pk8`（testkey 或自签均可），
  并同步改设备树 `keys/release.x509.pem` 与 `device.mk` 的 otacerts 双变量，否则 OTA 校验会失败。

## 7. 链接

- 设备树 + 12 篇根因/刷写文档：`UGY1412/android_device_lenovo_TB323FU`
- Recovery：`-orangefox`、`-aera`
- 同设备 Linux 主线：`joonhoekim/tb323fu-linux`；Rust recovery：`kirklin/skyward`
- 上游：LineageOS 24.0（Apache-2.0）、AOSP

## 8. English summary

This repository is the reproducible build/flash/packaging companion to the
TB323FU LineageOS 24 device tree. It carries the framework patch series
(8 AOSP/LineageOS projects), build scripts (`m -j6 systemimage`,
`systemextimage`, `productimage`), the 23-entry flashable-package pipeline,
the installer contract (B-slot only, clean-data gate, space-aware staging),
and verification/rollback notes.

It is **UNOFFICIAL** and explicitly not charter-compliant (permissive SELinux,
verity off, test-keys). No binaries are stored in the repository; extract the
stock kernel, blobs and APKs from your own firmware. Flashable releases are
signed with the maintainer's key; rebuilds must use your own key.

Read `docs/13-FEATURES.md`, `docs/14-INSTALLER-PACKAGING.md`,
`docs/15-RELEASE-VERIFICATION.md` and `docs/PITFALLS.md` before flashing.
