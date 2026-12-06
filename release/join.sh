#!/usr/bin/env bash
# 重新拼接发布包分片并校验。
# 用法: 把 .part1 / .part2 / SHA256SUMS.txt 与本脚本放同一目录，然后 bash join.sh
set -euo pipefail

NAME="lineage-24.0-20261201-UNOFFICIAL-TB323FU"
EXPECT_WHOLE="d286565a779fa73dedceff3dc8cc8b4f6e5fdaba2c611208c268584cc2416256"
EXPECT_SIZE=2696980773

need=("$NAME.zip.part1" "$NAME.zip.part2")
for f in "${need[@]}"; do
  [ -f "$f" ] || { echo "缺少分片: $f" >&2; exit 2; }
done

echo "== 校验分片 =="
if [ -f SHA256SUMS.txt ]; then
  sha256sum -c SHA256SUMS.txt --ignore-missing || { echo "分片校验失败" >&2; exit 3; }
else
  echo "（没有 SHA256SUMS.txt，跳过分片校验）"
fi

echo "== 拼接 =="
cat "$NAME.zip.part1" "$NAME.zip.part2" > "$NAME.zip"

echo "== 校验整包 =="
size=$(stat -c%s "$NAME.zip")
[ "$size" = "$EXPECT_SIZE" ] || { echo "大小不符: $size != $EXPECT_SIZE" >&2; exit 4; }
got=$(sha256sum "$NAME.zip" | cut -d' ' -f1)
[ "$got" = "$EXPECT_WHOLE" ] || { echo "sha256 不符: $got" >&2; exit 5; }
echo "OK: $NAME.zip ($size B) sha256 $got"
echo "下一步: 用 recovery 刷入，或先 bash scripts/50-verify.sh $NAME.zip（需要本仓库）"
