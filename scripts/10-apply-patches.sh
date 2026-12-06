#!/usr/bin/env bash
# 应用 8 个项目的框架补丁；先 check 再 apply，失败即停。
set -euo pipefail

ROOT="${ANDROID_BUILD_TOP:-$(pwd)}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCHES="$(cd "$HERE/../patches" && pwd)"

if [ ! -d "$ROOT/.repo" ]; then
  echo "错误: 当前不是 LineageOS 源码树根目录（请 source build/envsetup.sh 或在树根运行）" >&2
  exit 2
fi

echo "== 基线固定（patch 必须钉在这些提交上）=="
sed 's/^/   /' "$PATCHES/BASELINE.txt"
echo

fail=0
while IFS= read -r -d '' p; do
  rel="${p#"$PATCHES"/}"
  rel="${rel%/*}"
  echo "== $rel"
  if [ ! -d "$ROOT/$rel" ]; then
    echo "   跳过：目录不存在（源码树不完整？）" >&2
    fail=1; continue
  fi
  if ! git -C "$ROOT/$rel" apply --check --whitespace=nowarn "$p"; then
    echo "   CHECK 失败：上游可能已变更。见 patches/BASELINE.txt 与 docs 的 rebase 说明。" >&2
    fail=1; break
  fi
  git -C "$ROOT/$rel" apply --whitespace=nowarn "$p"
  echo "   applied"
done < <(find "$PATCHES" -name '*.patch' -print0 | sort -z)

if [ "$fail" -ne 0 ]; then
  echo "结果：失败（已应用的部分可能是半完成状态；可用 git -C <repo> checkout -- . 回退）" >&2
  exit 1
fi
echo "结果：8 个补丁全部应用成功。下一步 scripts/30-build.sh"
