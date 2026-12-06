#!/usr/bin/env bash
# 从「你自己的原厂固件 dump」提取 blobs 到 vendor/lenovo/TB323FU。
# 用法: bash scripts/20-extract-blobs.sh /path/to/firmware-dump
# 说明: 本仓库不包含任何厂商 blob；extract-files.py 与 proprietary-files.txt 在设备树仓。
set -euo pipefail

DUMP="${1:-}"
if [ -z "$DUMP" ] || [ ! -d "$DUMP" ]; then
  echo "用法: $0 /path/to/firmware-dump（目录里要有 system/ vendor/ odm/ 等分区内容或解包后的镜像）" >&2
  exit 2
fi

DEV="$(pwd)/device/lenovo/TB323FU"
[ -f "$DEV/extract-files.py" ] || { echo "错误: 找不到 $DEV/extract-files.py（先 clone 设备树仓）" >&2; exit 2; }
[ -f "$DEV/proprietary-files.txt" ] || { echo "错误: 找不到 proprietary-files.txt" >&2; exit 2; }

cd "$DEV"
python3 extract-files.py "$DUMP"
echo "完成: $(cd "$(pwd)/../../.." && pwd)/vendor/lenovo/TB323FU"
