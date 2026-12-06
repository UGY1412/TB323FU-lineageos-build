# PITFALLS — 用真机尝试换来的经验（脱敏版）

> 这些条目每条都在本项目里真实付出过时间/变砖代价。**先读，能省几小时。**
> 原始证据路径在本项目私有文档里；公开版只保留可复现的操作结论。

## 构建

1. **`m -j6`**：`-j12`/`-j18` 会让 4 个 metalava JVM（各约 3 GB）互相挤爆 → `exit 137` + 20 min 内存停顿。改 `core/java/**` 时尤其。
2. **改 `core/res` overlay** 会牵连 framework-res 全量重编（首次约 40 min）。备份文件**不能放 `res/`**（`aapt2` 报 `multiple rules generates … .arsc.flat`）。
3. **不要用 PowerShell 改中文文档**：PS5.1 的 `Get-Content`/`Set-Content` 会按 GBK 读 UTF-8 → 双重编码 + 行数丢失（已毁过一次一整份状态文档）。用 `edit`/`write` 或 Python `io.open(encoding='utf-8')`。
4. **不要用 `wsl bash -lc "…$var…"`** 从 PowerShell 调 bash：`$`、`$(...)`、`|` 会被 PowerShell 吃掉，命令静默失败/空输出。复杂命令写成 `.sh` 文件再 `bash file.sh`。
5. **构建前查磁盘**：任一盘为 0 会让编译在 97% 崩掉（`fopen(/etc/default/locale)`、`CreateProcess failed`）。

## 镜像与刷写

6. **`*.img` 首 4 字节 `3aff 26ed` = 已经是 sparse，直接刷，禁止再 `img2simg`**。二次转换曾直接导致 bootloop（2026-12-01）。
7. **刷逻辑分区必须进 fastbootd**：`adb reboot fastboot` → `fastboot getvar is-userspace` 必须是 `yes`；bootloader 里刷 system_b 会失败。
8. **`fastboot` 读不了 `\\wsl.localhost\…`**：镜像先 `cp` 到 Windows 盘再刷。
9. **本设备只写 `_b`**：A 槽是原厂旧链、没有本项目逻辑分区，切到 A 必失败（曾出现 900E 崩溃转储循环）。
10. **AB 类型包（`metadata.pb` 里 `type=1`）绝不能丢进 Updater**：会走 `update_engine` 切槽，风险高。
11. 大文件打包/签名/解压只在 **WSL ext4 `/root`** 做，最后 `cp` 一次到 Windows 盘：9p 小随机 I/O 慢 8–13 倍（签名 34 分钟 vs 255 秒）。

## 版本 / OTA / 信任链

12. **版本号在 `/product/etc/build.prop`**（`ro.lineage.version`），product 后加载覆盖 system ⇒ 改版本号必须同时构建并刷 `product`。
13. **otacerts 两条都要加**：`PRODUCT_EXTRA_OTA_KEYS`（system）+ `PRODUCT_EXTRA_RECOVERY_KEYS`（recovery），路径**不带 `.x509.pem`**。只加一条 → system otacerts 仍只有 testkey，本地 OTA 导入 `Verification failed`。
14. **首装必须先清 data/metadata**：旧 `/metadata` 的 FBE 密钥与 LOS 不兼容 → `init_user0_failed` / 卡开机动画。安装器 v5.1 已把这条做成门禁。
15. **不要用 `screenrecord` 判动画时长/旋转黑块**：它是变帧率（静止 11 fps、动时 40–48 fps），会误判。用 `logcat` 时间戳。

## 图形（本项目特有）

16. **不要用 `setAlpha` 淡出 letterbox plane 来"平滑消失模糊"**：模糊恒按 `blurAlpha=1.0` 绘制，`layer.alpha` 只作用于纯色 ⇒ 淡出过程两侧**变白**（最高 +54%），末帧才清晰。正确做法是移除/替换 plane。
17. **不要靠托管 SSG 帧交接（`FRAME_PREPARE`/`SurfaceSyncGroup`）消除收尾闪屏**：本机当日 4/4 都是 `FRAME_NON_ATOMIC … FAILURE_STALE|FAILURE_ROOT`，非原子回退会重新应用 plane 反而更闪。同 owner 时**跳过**该交接。
18. **`config_letterboxBackgroundType` 之类的行为开关走 overlay/RRO**；改 `androidx.window.extensions`/`SplitController` 是**静态链接进 system framework** 的，必须刷 `system_b`，只刷 `system_ext` 无效。
19. **WMShell/Launcher3 在 `SystemUI.apk`/`Launcher3QuickStep.apk`（`system_ext`）** ⇒ 只刷 `system_ext_b` 即可验证这类改动。

## 安全边界

20. 不动 GPT / `efisp` / `devinfo` / `uefivarstore` / RPMB；GPT 必须按 **4096 B 逻辑扇区**读。
21. `init` 里不能写 `exec -u root --`（`init: cannot setexeccon('-u')`，脚本 exit 6、静默不执行），要写 `exec -- /system/bin/sh …`。
22. `PRODUCT_SYSTEM_PROPERTIES +=` 追加新属性要**独立成块**，否则属性静默丢失。
23. `adb shell` 读 `/system/build.prop` 需要 root（`su -c`），否则静默空输出。
