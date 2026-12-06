# 15 — 发布包验收与回退

## 1. 下载后先做（不刷机）

```bash
sha256sum lineage-24.0-20261201-UNOFFICIAL-TB323FU.zip
# 对照 SHA256SUMS.txt（分片发布时先 join 再校验整包）
bash scripts/50-verify.sh lineage-24.0-20261201-UNOFFICIAL-TB323FU.zip
```

`50-verify.sh` 会：
- 打印整包 sha256 与条目数（期望 23）；
- 解出 `install-config.sh`，把 `LOGICAL_SPARSE_ROWS`/`CHAIN_ROWS` 的 sha 与 zip 内 `images/*` 逐个比对；
- 打印 `PACKAGE_VERSION`、`META_BYTES`、`META_SHA`。

## 2. 刷机后断言（必须全部满足）

| 断言 | 命令 | 期望 |
|---|---|---|
| 安装成功 | 安装器输出 | `INSTALL_SUCCESS` |
| 进系统 | `adb shell getprop sys.boot_completed` | `1` |
| 槽位 | `adb shell getprop ro.boot.slot_suffix` | `_b` |
| 版本 | `adb shell getprop ro.lineage.version` | 包内 `PACKAGE_VERSION` |
| 项目版本串 | `adb shell getprop ro.tb323fu.release` | 如 `20261201` |
| 加密 | `adb shell getprop ro.crypto.state` | `encrypted` |
| 无崩溃循环 | `adb shell dumpsys activity | grep -c ANR`（或 logcat） | 无持续 crash |

> 若卡在开机动画：优先怀疑「首装未清 data/metadata」（安装器门禁本应拦住）；
> 其次检查 `init_user0_failed` / FBE。**不要**反复切槽或盲刷。

## 3. 回退锚点（本机实测有效）

- 原厂全量回读：`refs/readback-full/`（164 文件，25.30 GiB，SHA 已核）——不在 GitHub。
- 单点回退（虚化/动画相关）：把 `system_ext_b` 刷回上一个已验证 sparse 镜像（**原样直刷**，不要转换）。
- 整包回退：刷回上一版 zip（本项目 v17 包 sha `d286565a…`，20261201 已验证）。
- 行为级回退（不刷机）：
  ```bash
  settings put global tb323fu_parallel_apps "tv.danmaku.bili,io.legado.app.refgd"
  settings delete global tb323fu_fullscreen_viewers
  ```
- EDL 救援前提：原厂 firehose loader + 全量 XML；本设备曾有"设备失联但非刷机损坏"的案例，
  救援链见设备树仓 `docs/en/03-FLASH.md` 与 `10-DEBUG-CHANNELS.md`。

## 4. 失败模式对照

| 现象 | 常见原因 | 处置 |
|---|---|---|
| `staging space too small` | recovery `/sdcard` 是约 5 GiB RAM disk | 用 v5.1 安装器（空间感知回退），或把包放 `/data/media/0` |
| 写分区前被拒 | 本机已是别的 ROM/原厂且未清数据 | Factory data reset 后重刷 |
| 卡开机动画 | FBE 密钥不兼容 | 清 data + metadata 后重刷 |
| 刷完进 fastboot/recovery | 启动链不匹配或 A 槽被切 | `fastboot --set-active=b`，检查 6 件启动链 sha |
| 分区不可见 | LP 元数据被写坏 | 写回 `super-metadata.bin`（本项目 sha `59d7e955…`） |
