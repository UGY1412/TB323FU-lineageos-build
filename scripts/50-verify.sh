#!/usr/bin/env bash
# 校验发布包：整包 sha、条目数、install-config 与实际镜像是否一致。
# 用法: bash scripts/50-verify.sh <zip>
set -euo pipefail

ZIP="${1:-}"
if [ -z "$ZIP" ] || [ ! -f "$ZIP" ]; then
  echo "用法: $0 <lineage-*.zip>" >&2
  exit 2
fi

echo "== 文件 =="
ls -l "$ZIP"
echo "sha256: $(sha256sum "$ZIP" | cut -d' ' -f1)"
echo

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
unzip -q "$ZIP" 'install-config.sh' 'META-INF/com/android/metadata' 'images/super-metadata.bin' -d "$TMP" 2>/dev/null || true

echo "== 条目数（期望 23）=="
unzip -l "$ZIP" | tail -1
echo

if [ -f "$TMP/install-config.sh" ]; then
  echo "== install-config 中的镜像 sha 与 zip 内文件比对 =="
  # shellcheck disable=SC1091
  . "$TMP/install-config.sh"
  fail=0
  for srow in $LOGICAL_SPARSE_ROWS; do
    part=${srow%%,*}; rest=${srow#*,}; size=${rest%%,*}; sha=${rest#*,}
    got=$(unzip -p "$ZIP" "images/$part.img" | sha256sum | cut -d' ' -f1)
    [ "$got" = "$sha" ] || { echo "  MISMATCH $part (sparse)"; fail=1; }
  done
  for row in $CHAIN_ROWS; do
    part=${row%%,*}; rest=${row#*,}; size=${rest%%,*}; sha=${rest#*,}
    got=$(unzip -p "$ZIP" "images/$part.img" | sha256sum | cut -d' ' -f1)
    [ "$got" = "$sha" ] || { echo "  MISMATCH $part (chain)"; fail=1; }
  done
  [ "$fail" -eq 0 ] && echo "  全部一致"
  echo "  PACKAGE_VERSION=$PACKAGE_VERSION  META_BYTES=$META_BYTES"
  echo "  META_SHA=$META_SHA"
  exit "$fail"
else
  echo "包内没有 install-config.sh" >&2
  exit 1
fi
