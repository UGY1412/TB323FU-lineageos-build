# TB323FU LineageOS 24 — v1.0（20261201）

**状态：UNOFFICIAL / 真机已验证（2026-12-01）**

| 项 | 值 |
|---|---|
| 包名 | `lineage-24.0-20261201-UNOFFICIAL-TB323FU.zip` |
| 版本串 | `24.0-20261201-UNOFFICIAL-TB323FU` |
| 大小 | 2,696,980,773 B |
| sha256（整包） | `d286565a779fa73dedceff3dc8cc8b4f6e5fdaba2c611208c268584cc2416256` |
| 条目数 | 23 |
| 设备验证 | `sys.boot_completed=1`、slot `_b`、`ro.tb323fu.release=20261201`、连续 3 次重启通过 |

## 下载与拼接

GitHub 单附件上限 2 GiB，整包被拆成两片：

1. 下载 `lineage-24.0-20261201-UNOFFICIAL-TB323FU.zip.part1`、`.part2`、`SHA256SUMS.txt`、`join.sh`（或 `join.ps1`）。
2. 同一目录执行 `bash join.sh`（Windows 用 `powershell -File join.ps1`）。
3. 得到整包后校验 sha256：应等于上表整包值。
4. 可选（推荐）：用 [TB323FU-lineageos-build](https://github.com/UGY1412/TB323FU-lineageos-build) 的
   `scripts/50-verify.sh` 做包内镜像与 `install-config.sh` 的交叉校验。

## 刷写

前提：Bootloader 已解锁；OrangeFox/AERA recovery；**首次从原厂/其它 ROM 转入必须先 Factory data reset**。

1. `adb reboot recovery`
2. 安装本 zip（安装器只写 `_b`，装完切回 B 槽）
3. 断言 `INSTALL_SUCCESS` → 重启 → `sys.boot_completed=1`、`ro.boot.slot_suffix=_b`

**不要**把本包放进系统 Updater（AB 类型包 `type=1` 会走 `update_engine` 切槽）。
**不要**刷 A 槽（A 槽是原厂旧链，没有本项目逻辑分区）。

详细行为见 `docs/14-INSTALLER-PACKAGING.md`；验收与回退见 `docs/15-RELEASE-VERIFICATION.md`。

## 包含的改动（源码)

- 设备树：https://github.com/UGY1412/android_device_lenovo_TB323FU
- 框架补丁 + 构建/打包脚本：https://github.com/UGY1412/TB323FU-lineageos-build
  （8 个项目，补丁钉在 `patches/BASELINE.txt` 的提交号上）

功能：letterbox 平行世界虚化 + overview 交接、双 App 并行、能效/温控档位、触觉、双击唤醒、
手电筒、任务栏/QS 调校等。逐项验证状态见 `docs/13-FEATURES.md`。

## 已知问题（节选）

- 小窗拖拽手感、固定竖屏 letterbox 上限（约 60% 屏宽，AOSP 机制）未改；
- 手势偶发失效未修；蓝牙音频缺真人听音/通话实测；
- 当前为 debug 形态（SELinux permissive、dm-verity off、test-keys），不满足 LineageOS 官方 charter。

## 合规与免责

- 本包**包含原厂内核/模块二进制（GPLv2）**与**联想/高通的专有 `vendor`/`odm` 镜像**。
  这些内容的权利归各自权利人；本项目不主张任何权利，仅作**互操作与个人使用**分发，不提供担保。
- 本仓库/发布页不含任何私钥；包由维护者自签，重编者请使用自己的密钥。
- 若任何权利人认为本页内容不当，请通过仓库 Issue 联系，我们将在 72 小时内下架或调整。

## English

Unofficial LineageOS 24 build for Lenovo Legion Y700 Gen5 (TB323FU), verified on
device (boot completed, B slot, 3/3 reboots). Split into two <2 GiB parts; run
`join.sh` and verify the whole-file sha256 above. It ships stock GPL kernel
binaries and proprietary vendor/odm images — rights remain with their owners,
no warranty, interoperability/personal use only. Sources: device tree and
build/patch repos linked above.
