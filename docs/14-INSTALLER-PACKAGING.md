# 14 — 安装器与打包契约（installer v5.1）

本文说明「包长什么样、安装器会做什么/不会做什么」。刷机前请读完。

## 1. 包结构（23 项）

```
META-INF/com/android/metadata(.pb)      # AB 类型包（type=1）—— 不能丢进 Updater
META-INF/com/google/android/update-binary   # 钉到 tools/installer5.sh 的 sha
META-INF/com/google/android/updater-script
META-INF/com/android/otacert            # 公共证书（不是私钥）
README-FLASH-CN.txt
install-config.sh                       # 分区清单与 sha（installer 读取并校验）
images/  boot dtbo init_boot odm product super-metadata.bin system system_dlkm
         system_ext vbmeta vbmeta_system vendor vendor_boot vendor_dlkm
tools/   busybox installer5.sh
```

`install-config.sh` 的三张表：

| 表 | 字段 | 用途 |
|---|---|---|
| `LOGICAL_SPARSE_ROWS` | name,sparse_bytes,sparse_sha | 算暂存空间；写入前校验包内文件 |
| `LOGICAL_ROWS` | name,raw_bytes,raw_sha | `simg2img` 展开后校验 raw |
| `CHAIN_ROWS` | name,bytes,sha | 启动链 6 件（boot/vendor_boot/dtbo/vbmeta/vbmeta_system/init_boot） |

`META_BYTES`/`META_SHA` 对应 `images/super-metadata.bin`。

## 2. 安装器行为（v5.1，2026-12-05）

1. **只写 `_b`**：所有逻辑分区写 `_b`（mapper `${p}_b`），启动链写 `<name>_b`。
   当前槽不是 B 时，安装完用 `bootctl set-active-boot-slot 1` 切回 B；失败只告警。
   **A 槽不会写、也不保证可启动**（A 槽是原厂旧链、无本项目逻辑分区）。
2. **空间感知暂存**：先解 `install-config.sh` 到 `/tmp`，算
   `need = Σ(sparse) + max(raw) + 64 MiB`，再按 `/data/media/0` → `/sdcard` → `/data/local/tmp`
   逐个做「可写 + df 预检」，不够就换下一个；全不够才中止并逐项列出缺口。
   （旧版先选目录再预检、不回退，在约 5 GiB 的 recovery RAM disk `/sdcard` 上会报
   "staging space too small: need 14431 MiB, have 4944 MiB"。）
3. **干净安装门禁**：写任何分区之前，先判断本机是否已在跑本 ROM
   （`system_b` 的 `build.prop` 含 `ro.tb323fu.release=`，或 6 件启动链 sha 全相同）。
   不是本 ROM 时，再看 `/metadata` 的 `vold/metadata_encryption/key` 与 `/data/system`：
   - 已被某个 Android 初始化 ⇒ **拒绝**，要求先 Factory data reset（同时格式化 `/data` 与 `/metadata`）；
   - 未初始化（刚清过） ⇒ 放行，所以原厂机清完数据可以首装。
   维护者可放行：`/data/media/0/.tb323fu-skip-clean-gate` 存在时只告警。
4. **校验**：写入前比对包内 sparse sha；展开后比对 raw sha；启动链逐件比对；
   `super-metadata.bin` 比对大小与 sha（它是 LP 元数据，写坏会导致分区不可见）。
5. **不碰**：GPT、`metadata` 分区本体、`userdata`（仅用暂存）、`efisp`、`devinfo`、`uefivarstore`。

## 3. 打包（复刻者）

```bash
# 1) 系统侧三个镜像来自构建产物
ls out/target/product/TB323FU/{system,system_ext,product}.img
# 2) vendor/odm/vendor_dlkm/system_dlkm + 启动链 6 件：从你自己的原厂固件提取
#    建议放同一目录，文件名必须是 system.img/system_ext.img/.../super-metadata.bin
# 3) 打包含签名
IMAGES_DIR=/path/to/all-14-images \
KEYDIR=/path/to/your-keys \
bash scripts/40-package.sh
```

- 镜像必须是 **sparse**（首 4 字节 `3aff 26ed`）；`m systemimage` 的产物通常已经是 sparse，
  **不要再 `img2simg`**（二次转换是本项目 2026-12-01 bootloop 的直接原因）。
- `super-metadata.bin` 是无损分区元数据；本项目的来自 `lptools` 导出，405,504 B，
  sha `59d7e955…`。换设备/换 super 布局后必须重新生成。
- 签名：`signapk -w release.x509.pem release.pk8`。**私钥永不入库**；换自己的密钥后，
  必须同时改设备树 `keys/release.x509.pem` 与 `device.mk` 里的
  `PRODUCT_EXTRA_OTA_KEYS` + `PRODUCT_EXTRA_RECOVERY_KEYS`（两条都要，路径不带 `.x509.pem`），
  否则本地 OTA 导入会 `Verification failed`。

## 4. 刷机前提与红线

- Bootloader 已解锁；用 OrangeFox/AERA recovery（`adb reboot recovery`）。
- **AB 类型包（`metadata.pb` 的 `type=1`）绝不能丢进系统 Updater**：会走 `update_engine` 切槽。
- 逻辑分区用 `fastboot flash` 时必须进 **fastbootd**（`getvar is-userspace=yes`）。
- 首次从原厂 ZUI 或其它 ROM 转入：必须先 Factory reset，否则 FBE 密钥不兼容 → 卡开机动画。
- 刷完首次启动较慢（dexopt），不要急着断电。
