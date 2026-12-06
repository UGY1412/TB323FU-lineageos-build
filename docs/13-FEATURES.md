# 13 — 设备特性与验证边界（2026-12-05）

> 状态标注：**已验证** = 真机复现；**仅编译** = 构建通过但未上机；**未验证** = 没有证据。
> 本项目原则：不把"编译通过"写成"真机可用"。

## 1. 系统行为

| 特性 | 说明 | 状态 | 证据 |
|---|---|---|---|
| letterbox 平行世界虚化 | 固定竖屏 App 两侧壁纸模糊；`config_letterboxBackgroundType=3` + 静态预糊壁纸，随原生动画缩放 | 已验证 | `out/2026-12-01-launch-blur/REPORT-parallel-overview-blur-v17.md` |
| overview 卡片交接 | Activity OPEN 空 bounds 回退实时 TaskInfo，背景 attach 由约 0.5 s 降到约 3 ms；SnapshotSplash 保留侧带模糊 | 已验证 | 同上 |
| 双 App 平行世界 | `Tb323fuParallelWorldController` + 设置项；`settings put global tb323fu_parallel_apps ...` | 已验证（酷安/哔哩哔哩） | `out/2026-11-25-pw-fix/` |
| 能效档位 / 温控 | 设置→系统→设备能效，三档 CPU + 两档温控进系统本体 | 已验证切换；长期热平衡未测 | `out/2026-12-01-builtin-tuner/` |
| 触觉 / 双击唤醒 / 手电筒 | `TbHaptics`、`Dt2wBootRestorer`、`Tb323fuCaptureTorchBackend` | 已验证 | `CURRENT-STATE.md §4` |
| 任务栏 / QS 调校 | stash/translation、面板宽度、圆角、动画倍率（1.227×） | 已验证 | `out/2026-11-25-pw-fix/`、`CURRENT-STATE.md §1` |
| 手势/返回热区 | `GestureNavigationSettingsObserver` 参数化 | 部分验证；偶发失效未修 | `CURRENT-STATE.md §4 #13` |

## 2. 硬件

| 项 | 状态 |
|---|---|
| 显示 1904×3040 120 Hz | 已验证 |
| 蓝牙 18 个 profile（A2DP/HFP/AVRCP/HID/MAP/PBAP…） | 已上机、服务齐全、crash 0；**缺真人听音/通话实测** |
| Wi-Fi / 相机 / 音频外放 | 未逐项复测 |
| 快速充电 / 电池 | 未验证 |

## 3. 构建

- 只构建 `system` / `system_ext` / `product`；`vendor`、`odm`、`vendor_dlkm`、`system_dlkm`、启动链、`dtbo`、recovery 保持原厂。
- `m -j6 systemimage systemextimage productimage`；`-j12/-j18` 会 OOM。
- 改 `core/java/**` 最吃内存；改 `core/res` overlay 会牵连 framework-res 全量重编（首次约 40 min）。

## 4. 已知问题（发布时必须保留）

1. 小窗最小尺寸与边缘抓取手感：`am task resize` 可绕过限制，adb 合成事件测不出拖拽手感，**需真人确认**。
2. 固定竖屏 App 的 letterbox 上限约 60% 屏宽（AOSP 机制），未改。
3. 模拟器性能：`walt` 不升频 + 原厂温控 43 ℃ 砍频；系统内档位可缓解，长期热平衡未测。
4. 「上滑回桌面/侧滑返回」偶发失效：未修，需 logcat 抓 `RecentsAnimation` / `EdgeBackGestureHandler`。
5. 蓝牙音频缺真人听音；橙狐 recovery 灰屏补丁未刷（需授权）。
6. `20261203` 安装器修复包**未真机验收**：只用于 beta，不建议刷主力机。
7. 当前为 debug 形态（SELinux permissive、dm-verity off、test-keys），不满足 LineageOS 官方 charter。
