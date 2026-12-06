#!/usr/bin/env bash
# 打包 + 签名。需要: 14 个镜像（system 侧构建产物 + 原厂 vendor/odm/启动链）+ super-metadata.bin。
# 用法示例:
#   IMAGES_DIR=out/target/product/TB323FU KEYDIR=~/my-keys bash scripts/40-package.sh
# 说明见 docs/14-INSTALLER-PACKAGING.md
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGES_DIR="${IMAGES_DIR:-out/target/product/TB323FU}"
VERSION="${PACKAGE_VERSION:-24.0-$(date +%Y%m%d)-UNOFFICIAL-TB323FU}"
OUT="${OUT:-release}"

ARGS=(--images "$IMAGES_DIR" --version "$VERSION" --out "$OUT")
[ -n "${KEYDIR:-}" ] && ARGS+=(--keydir "$KEYDIR")
[ -n "${SIGNAPK:-}" ] && ARGS+=(--signapk "$SIGNAPK")
[ -n "${BUSYBOX:-}" ] && ARGS+=(--busybox "$BUSYBOX")
[ -n "${FLASH_README:-}" ] && ARGS+=(--readme "$FLASH_README")

python3 "$HERE/../tools/package.py" "${ARGS[@]}"
echo
echo "下一步: bash scripts/50-verify.sh $OUT/$VERSION.zip"
