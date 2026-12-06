#!/usr/bin/env bash
# 同步 LineageOS 24.0 源码树（约 280 GB）。在仓库根目录执行。
set -euo pipefail

BRANCH="${LINEAGE_BRANCH:-lineage-24.0}"
JOBS="${JOBS:-4}"

command -v repo >/dev/null 2>&1 || { echo "错误: 找不到 repo（安装 android-repo 或 aosp repo）" >&2; exit 2; }

avail=$(df -BG --output=avail . 2>/dev/null | tail -1 | tr -d 'G ')
if [ -n "${avail:-}" ] && [ "$avail" -lt 320 ]; then
  echo "警告: 当前目录可用空间 ${avail}G，小于建议的 320G；sync 可能中途失败。" >&2
fi

repo init -u https://github.com/LineageOS/android.git -b "$BRANCH" --git-lfs
repo sync -c -j"$JOBS" --force-sync
echo "sync 完成。下一步: git clone <device tree> device/lenovo/TB323FU"
