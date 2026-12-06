#!/usr/bin/env bash
# 构建 system / system_ext / product 三个镜像。必须在源码树根、已应用补丁后运行。
set -euo pipefail

[ -f build/envsetup.sh ] || { echo "错误: 不在 LineageOS 源码树根目录" >&2; exit 2; }

# shellcheck disable=SC1091
source build/envsetup.sh
lunch lineage_TB323FU-cp2a-userdebug

LOG="build-$(date +%Y%m%d-%H%M%S).log"
echo "日志: $LOG"
# -j6 是硬性建议：metalava 的 4 个 JVM 各约 3 GB，-j12/-j18 会 OOM。
m -j6 systemimage systemextimage productimage 2>&1 | tee "$LOG"
echo
echo "产物: out/target/product/TB323FU/{system,system_ext,product}.img"
echo "下一步: scripts/40-package.sh（需要自己准备其余原厂件与密钥）"
