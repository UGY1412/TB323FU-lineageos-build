# Credits / 三方来源

本仓库只包含**我们自己的**补丁、脚本与文档；下列上游内容以补丁形式引用，保留其原许可证。

| 来源 | 链接 | 许可证 | 用在哪 |
|---|---|---|---|
| AOSP | source.android.com | Apache-2.0 | 补丁目标文件（framework/SystemUI/Launcher3/Settings 等） |
| LineageOS 24.0 | github.com/LineageOS/android | Apache-2.0 | manifest、构建体系、设备树范式 |
| LineageOS device trees (sm8850/iceland 等) | github.com/LineageOS | Apache-2.0 | 仅参考写法，未复制 |
| TheMuppets | github.com/TheMuppets | 各仓自带 | blob 分发惯例参考（本项目不分发 blob） |
| joonhoekim/tb323fu-linux | github.com/joonhoekim/tb323fu-linux | GPL-2.0（内核补丁） | 同设备 Linux 侧，交叉链接 |
| kirklin/skyward | github.com/kirklin/skyward | 见上游 | 同设备 Rust recovery，交叉链接 |
| isrgish/TB323FU-TWRP | github.com/isrgish/TB323FU-TWRP | 无显式 LICENSE | recovery 树前身，设备树仓已说明派生关系 |
| OrangeFox / AERA Recovery | gitlab.com/OrangeFox、github.com/AERA-Recovery | 按上游 NOTICE | recovery 两仓基线（不在本仓） |
| Lenovo / Qualcomm 原厂 blobs、内核 | — | 专有 / GPLv2 | **不包含**；由使用者从自有固件提取 |

`patches/` 内每个补丁只含对上游文件的修改；上游文件头（SPDX/copyright）随补丁上下文保留。
如权利人认为某处归属有误，请按 `docs/COMPLIANCE.md`（设备树仓）联系，我们会在 72 小时内处理。
