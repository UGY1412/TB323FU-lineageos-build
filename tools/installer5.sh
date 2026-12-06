#!/sbin/busybox ash
# TB323FU complete flashable package installer (v5, 2026-12-05)
#
# v5 = v4 + 三个修复（2026-12-05）：
#   A) staging 选择改为「空间感知」：先解出 install-config.sh 到 /tmp（小文件），
#      计算 need = sum(sparse) + max(raw) + 64 MiB；再按 /data/media/0 ->
#      /sdcard -> /data/local/tmp 逐个 mkdir + 1 MiB 写测试 + df -k 预检；
#      满足才采用，不满足删掉候选目录继续下一个；全失败时 die 并逐项列出 need/have。
#      （v3/v4 只在已经选定目录之后才做空间预检并 die，不会换候选；2026-12-05 真机
#       在 OrangeFox 约 5 GiB 的 /sdcard 上命中该缺陷：
#       "staging space too small: need 14431 MiB, have 4944 MiB at /sdcard/..."）
#   B) 当前槽无关：不再要求 ro.boot.slot_suffix=_b / bootctl get-current-slot=1；
#      两者只用于报告。写入仍固定 _b（mapper ${p}_b、chain ${name}_b）。
#      安装完成后若活动槽不是 B，再用 bootctl set-active-boot-slot 1 把活动槽指回 B，
#      并 ui_print 结果；切换失败或 bootctl 不可用只警告、不中断安装。
#      正常「当前就是 B」的路径完全不写 BCB。
#   C) 干净安装门禁（按 data/metadata 状态，而不是按 _b 里是不是本 ROM）：
#      先判定本机是否已经在跑本 ROM：能只读挂载现有 system_b 且 /system/build.prop 含
#      ro.tb323fu.release= ⇒ 是本 ROM；否则回退比较现有 6 件启动链 sha 与包内 6/6 相同。
#      不是本 ROM 时，再检查 /data 与 /metadata 是否已被某个 Android 初始化：
#        - /metadata 的 vold/metadata_encryption/key 里有文件（优先直接读 /metadata，
#          否则只读挂载 metadata 分区看）；或 /data/system 存在 ⇒ 已被初始化；
#        - 命中则要求在写任何分区前先 Factory data reset（同时格式化 /data 与 /metadata），
#          否则首启会因 FBE 密钥不兼容而卡开机动画 / init_user0_failed；
#        - 未命中（刚格式化过）则放行，所以「原厂/其它 ROM 机清完数据后」可以正常首装。
#      维护者可放行：/data/media/0/.tb323fu-skip-clean-gate 或 /sdcard/.tb323fu-skip-clean-gate
#      存在时仅告警继续（默认不建该文件）。
#
# 只写 B 槽镜像；不碰 GPT / metadata 分区 / userdata（仅 staging 临时文件）/
# efisp / devinfo / uefivarstore。A 槽仍是原厂旧代链且无本项目逻辑分区，本包不保证
# A 槽可启动；A 场景只保证「能装完并把活动槽指回 B」。
set -u

API=$1
OUTFD=$2
ZIP=$3
LOGF=/tmp/tb323fu-install.log
exec 9>&$2

# ---- ui helpers -------------------------------------------------------------
ui()  { echo "ui_print $*" >&9; echo "$*"; }
# 进度：AOSP 用 progress <frac> <sec>；TWRP/OrangeFox 另有 set_progress <frac>
# 两条都发，谁认谁生效（未知命令只会在日志里留一行，不影响刷写）。
prog() { # $1 = 0..1 的小数
  echo "progress $1 0" >&9
  echo "set_progress $1" >&9
}
blank() { echo "ui_print " >&9; echo ""; }

die() { ui "!! 安装失败：$*"; echo "INSTALL_FAILED: $*" | tee -a $LOGF; exit 1; }
run() { "$@" || die "command failed: $*"; }

T0=$(date +%s)
elapsed() { echo $(( $(date +%s) - T0 )); }
hr() { echo "------------------------------------------------------------"; }

[ "$#" = 3 ] || die "expected update-binary API, output-fd, zip path"
case "$2" in ''|*[!0-9]*) die "invalid output fd" ;; esac
[ "$(id -u)" = 0 ] || die "root recovery required"
for c in unzip sha256sum dd simg2img lptools blockdev awk grep cut stat readlink sync df date getprop; do
  command -v "$c" >/dev/null 2>&1 || die "missing tool: $c"
done

prog 0.00

# ---- banner ----------------------------------------------------------------
ui "============================================================"
ui "   _____ ____  ____  ____  ____  _   _ _   _ "
ui "  |_   _| __ )|___ \|___ \|  _ \| | | | | | |"
ui "    | | |  _ \  __) | __) | | | | | | | | | |"
ui "    | | | |_) |/ __/ / __/| |_| | |_| | |_| |"
ui "    |_| |____/|_____|_____|____/ \___/ \___/ "
ui "============================================================"
ui "  Lenovo Legion Y700 Gen5  (TB323FU)  -  Full flash package"
ui "  installer v5.1 / 2026-12-05：空间感知 staging + 干净安装门禁 + A 槽容忍"
ui "------------------------------------------------------------"
ui "  1. 设备与安装前提校验（含「首次安装必须先清数据」硬门禁）"
ui "  2. 选择有足够空间的暂存目录（不足则自动换下一个候选）"
ui "  3. 写入 B 槽逻辑分区（system / system_ext / product / vendor / odm / dlkm）"
ui "  4. 写入启动链（boot / vendor_boot / dtbo / vbmeta / init_boot）"
ui "  5. 逐分区回读 sha256 比对，确认落盘一致"
ui "============================================================"
blank

# ---- device identity -------------------------------------------------------
ui "[1/6] 设备与安装前提校验"
[ "$(getprop ro.product.device)" = TB323FU ] || die "not TB323FU"
ui "      device      = $(getprop ro.product.device)"
CUR_SLOT=$(getprop ro.boot.slot_suffix 2>/dev/null) || CUR_SLOT=""
CUR_SLOT_IDX=""
if command -v bootctl >/dev/null 2>&1; then
  CUR_SLOT_IDX=$(bootctl get-current-slot 2>/dev/null) || CUR_SLOT_IDX=""
fi
ui "      slot        = ${CUR_SLOT:-unknown}（仅报告；写入目标固定为 _b）"
ui "      bootctl     = ${CUR_SLOT_IDX:-unknown}"
case "$(getprop ro.boot.verifiedbootstate)" in
  green) die "bootloader locked (verifiedbootstate=green)" ;;
esac
[ "$(getprop ro.boot.flash.locked)" != 1 ] || die "bootloader locked"
ui "      引导状态    = 已解锁（可写）"
if [ -n "$CUR_SLOT" ] && [ "$CUR_SLOT" != _b ]; then
  ui "      注意：当前活动槽不是 _b；本包仍只写 _b 镜像，安装完成后尝试把活动槽切回 B。"
fi
prog 0.05

# ---- staging area (space-aware candidate selection) ------------------------
ui "[2/6] 准备分阶段空间与读取包清单"
# install-config.sh 很小，先落到 /tmp（tmpfs 足够）；先读它才能算出空间需求与门禁判据。
CFG=/tmp/tb323fu-cfg.$$
mkdir -p "$CFG" 2>/dev/null || { CFG=/dev/tb323fu-cfg.$$; mkdir -p "$CFG" 2>/dev/null; }
[ -d "$CFG" ] || die "no writable small temp dir for install-config.sh (/tmp, /dev)"
cleanup() {
  [ -n "${TMP:-}" ] && [ -d "${TMP:-}" ] && rm -rf "$TMP"
  [ -n "${CFG:-}" ] && [ -d "${CFG:-}" ] && rm -rf "$CFG"
  [ -n "${GD:-}" ] && [ -d "${GD:-}" ] && { umount "${GD}" 2>/dev/null; rm -rf "$GD"; }
}
trap cleanup EXIT INT TERM HUP
run unzip -p "$ZIP" install-config.sh >"$CFG/install-config.sh"
. "$CFG/install-config.sh" || die "cannot load config"
ui "      包版本      = ${PACKAGE_VERSION:-unknown}"
ui "      发布时间戳  = ${TARGET_BUILD_UTC:-unknown}"

# need = sum(sparse sizes) + largest raw expansion + 64 MiB headroom
need_kb=0
for srow in $LOGICAL_SPARSE_ROWS; do
  set -- $(echo "$srow" | tr ',' ' ')
  need_kb=$((need_kb + $2 / 1024))
done
largest_raw_kb=0
for row in $LOGICAL_ROWS; do
  set -- $(echo "$row" | tr ',' ' ')
  kb=$(( $2 / 1024 ))
  [ "$kb" -gt "$largest_raw_kb" ] && largest_raw_kb=$kb
done
req_kb=$((need_kb + largest_raw_kb + 65536))
REQ_MIB=$((req_kb / 1024))
ui "      空间需求    = 约 $REQ_MIB MiB（sum sparse + 最大 raw + 64 MiB）"

# ---- clean-install gate (before ANY write) --------------------------------
ui "[3/6] 干净安装门禁（是否已在运行本 ROM）"
CUR_IS_OURS=0
OURS_HOW=""
GATE_NOTE=""
GD=/tmp/tb323fu-gate.$$
mkdir -p "$GD" 2>/dev/null || GD=""
if [ -n "$GD" ] && [ -b /dev/block/mapper/system_b ] && command -v mount >/dev/null 2>&1; then
  if mount -t ext4 -o ro /dev/block/mapper/system_b "$GD" 2>/dev/null; then
    if grep -q 'ro.tb323fu.release=' "$GD/system/build.prop" 2>/dev/null; then
      CUR_IS_OURS=1
      OURS_HOW="system_b/build.prop"
    else
      GATE_NOTE="现有 system_b 可读，但没有本 ROM 标记（ro.tb323fu.release）"
    fi
    umount "$GD" 2>/dev/null
  else
    GATE_NOTE="现有 system_b 无法以只读 ext4 挂载（映射缺失或镜像已损坏）"
  fi
  rm -rf "$GD"; GD=""
fi

if [ "$CUR_IS_OURS" = 0 ]; then
  # 回退判据：现有 6 件启动链 sha 与包内逐项相同，也算「本 ROM 环境」
  CH_MATCH=0; CH_TOTAL=0; CH_DIFF=""
  for row in $CHAIN_ROWS; do
    set -- $(echo "$row" | tr ',' ' ')
    CH_TOTAL=$((CH_TOTAL + 1))
    chnode=/dev/block/by-name/${1}_b
    [ -b "$chnode" ] || { CH_DIFF="$CH_DIFF $1(缺失)"; continue; }
    chgot=$(sha256sum "$chnode" | cut -d' ' -f1)
    if [ "$chgot" = "$3" ]; then
      CH_MATCH=$((CH_MATCH + 1))
    else
      CH_DIFF="$CH_DIFF $1"
    fi
  done
  if [ "$CH_TOTAL" -gt 0 ] && [ "$CH_MATCH" = "$CH_TOTAL" ]; then
    CUR_IS_OURS=1
    OURS_HOW="启动链 ${CH_MATCH}/${CH_TOTAL} 与包内一致"
  else
    GATE_NOTE="${GATE_NOTE}${GATE_NOTE:+；}启动链仅 ${CH_MATCH}/${CH_TOTAL} 与包内一致${CH_DIFF:+（不一致：${CH_DIFF}）}"
  fi
fi

# ---- data/metadata 状态判定（决定是否需要先清数据） ------------------------
META_STATE="unknown"; META_NOTE=""
if [ -d /metadata/vold/metadata_encryption/key ]; then
  if [ -n "$(ls -A /metadata/vold/metadata_encryption/key 2>/dev/null)" ]; then
    META_STATE="keys"; META_NOTE="/metadata 已有密钥材料（已被某个 Android 初始化）"
  else
    META_STATE="empty"; META_NOTE="/metadata 密钥目录为空"
  fi
elif [ -b /dev/block/by-name/metadata ] && command -v mount >/dev/null 2>&1; then
  MD=/tmp/tb323fu-metachk.$$
  mkdir -p "$MD" 2>/dev/null || MD=""
  if [ -n "$MD" ] && mount -t f2fs -o ro /dev/block/by-name/metadata "$MD" 2>/dev/null; then
    if [ -n "$(ls -A "$MD/vold/metadata_encryption/key" 2>/dev/null)" ]; then
      META_STATE="keys"; META_NOTE="/metadata 已有密钥材料（已被某个 Android 初始化）"
    else
      META_STATE="empty"; META_NOTE="/metadata 为空（密钥目录不存在或为空）"
    fi
    umount "$MD" 2>/dev/null
  else
    META_STATE="unknown"; META_NOTE="/metadata 无法只读挂载（无法确认是否已清空）"
  fi
  [ -n "$MD" ] && rm -rf "$MD"
else
  META_STATE="unknown"; META_NOTE="没有可读的 /metadata 节点"
fi
if [ -d /data/system ]; then
  DATA_STATE="init"; DATA_NOTE="/data/system 存在（data 已被初始化）"
else
  DATA_STATE="empty"; DATA_NOTE="/data/system 不存在（data 看起来已清空或未挂载）"
fi

if [ "$CUR_IS_OURS" = 1 ]; then
  ui "      判定        = 本机装有本 ROM（${OURS_HOW}）；允许覆盖更新"
  ui "      提醒        = 若刚清过数据或从其它 ROM 转过来，仍请先做一次 Factory reset。"
else
  ui "      判定        = 未检测到本 ROM 标记（${GATE_NOTE:-无}）"
  ui "      metadata    = ${META_NOTE}"
  ui "      data        = ${DATA_NOTE}"
  if [ "$META_STATE" = keys ] || [ "$DATA_STATE" = init ]; then
    if [ -f /data/media/0/.tb323fu-skip-clean-gate ] || [ -f /sdcard/.tb323fu-skip-clean-gate ]; then
      ui "      !! 检测到 .tb323fu-skip-clean-gate：跳过干净安装门禁（维护者模式，风险自负）"
    else
      ui "  !! 本机 /data 或 /metadata 已被某个 Android 初始化过（原厂 ZUI / 其它 ROM / 旧系统）。"
      ui "  !! 从其它 ROM 首次刷本 ROM 必须先清数据，否则首启会卡开机动画或 init_user0_failed。"
      ui "  !! 步骤：①恢复里 Wipe -> Format Data（输入 yes），必须同时格式化 /data 与 /metadata；"
      ui "  !!       ②若恢复没有格式化 metadata 选项：在 PC 上执行 fastboot erase metadata；"
      ui "  !!       ③清完【不要重启进系统】，直接回到恢复再刷本包（清空后本门禁会自动放行）。"
      ui "  !! 仅供维护者：确认保留数据时，在 /data/media/0/ 放 .tb323fu-skip-clean-gate 后重试。"
      die "clean install required: factory reset (format /data and /metadata), then flash again"
    fi
  else
    ui "      ok          = 未检测到既有 data/metadata 密钥材料，视为已清空/首次安装，继续"
    if [ "$META_STATE" = unknown ] || [ "$DATA_STATE" = empty ]; then
      ui "      提醒        = 无法完全确认 /data 与 /metadata 已清空；若首启卡动画，请 Factory reset 后重刷。"
    fi
  fi
fi
prog 0.10

# ---- pick staging candidate (space-aware) --------------------------------
# 候选顺序：/data/media/0 在前，因为本机 OrangeFox 的 /sdcard 可能只有约 5 GiB
# （RAM disk / tmpfs），而 /data/media/0 是真正的 userdata（真机实测 211 GiB）。
# /sdcard 放第二，兼容「/sdcard 已被 bind 到 data」的 recovery；/data/local/tmp 第三。
TMP=""
STAGING_TRIED=""
for cand in /data/media/0 /sdcard /data/local/tmp; do
  if [ ! -d "$cand" ]; then
    STAGING_TRIED="$STAGING_TRIED $cand(不存在)"
    continue
  fi
  if ! mkdir -p "$cand/tb323fu-stage.$$" 2>/dev/null; then
    STAGING_TRIED="$STAGING_TRIED $cand(不可创建)"
    continue
  fi
  if ! dd if=/dev/zero of="$cand/tb323fu-stage.$$/.wtest" bs=1M count=1 2>/dev/null; then
    rm -rf "$cand/tb323fu-stage.$$"
    STAGING_TRIED="$STAGING_TRIED $cand(不可写)"
    continue
  fi
  rm -f "$cand/tb323fu-stage.$$/.wtest"
  avail_kb=$(df -k "$cand" 2>/dev/null | awk 'NR==2{print $4}')
  if [ -z "$avail_kb" ]; then
    rm -rf "$cand/tb323fu-stage.$$"
    STAGING_TRIED="$STAGING_TRIED $cand(df失败)"
    continue
  fi
  have_mib=$((avail_kb / 1024))
  if [ "$avail_kb" -ge "$req_kb" ]; then
    TMP="$cand/tb323fu-stage.$$"
    ui "      暂存目录    = $TMP（可用 $have_mib MiB ≥ 需要 $REQ_MIB MiB）"
    break
  fi
  rm -rf "$cand/tb323fu-stage.$$"
  STAGING_TRIED="$STAGING_TRIED $cand(需要 $REQ_MIB MiB, 可用 $have_mib MiB)"
  ui "      跳过 $cand：需要 $REQ_MIB MiB，可用 $have_mib MiB"
done
[ -n "$TMP" ] || die "no staging area with enough space: need $REQ_MIB MiB; tried:$STAGING_TRIED"

# install-config.sh 挪到工作目录旁（变量已 source，文件仅留档）
mv "$CFG/install-config.sh" "$TMP/install-config.sh" 2>/dev/null || cp "$CFG/install-config.sh" "$TMP/install-config.sh" || die "cannot keep install-config.sh"
rm -rf "$CFG"; CFG=""
ui "      /tmp 可用   = $(df -h /tmp 2>/dev/null | awk 'NR==2{print $4}')（tmpfs 只用于 config/校验小文件）"

# ---- member verification --------------------------------------------------
member_sha() {
  run unzip -p "$ZIP" "$1" >"$TMP/m.bin"
  sha256sum "$TMP/m.bin" | cut -d' ' -f1
}
check_member() { # $1=name $2=bytes $3=sha
  local name=$1 bytes=$2 sha=$3 got
  got=$(member_sha "$name")
  [ "$got" = "$sha" ] || die "sha mismatch: $name"
  [ "$(stat -c %s "$TMP/m.bin")" = "$bytes" ] || die "size mismatch: $name"
}

nchain=$(echo $CHAIN_ROWS | wc -w)
ui "      启动链镜像  = $nchain 个，逐个校验摘要…"
i=0
for row in $CHAIN_ROWS; do
  set -- $(echo "$row" | tr ',' ' ')
  check_member "images/$1.img" "$2" "$3"
  i=$((i+1))
  ui "        [ok] $1.img  $2 bytes"
done
rm -f "$TMP/m.bin"
prog 0.15

run unzip -p "$ZIP" images/super-metadata.bin >"$TMP/super-metadata.bin"
[ "$(stat -c %s "$TMP/super-metadata.bin")" = "$META_BYTES" ] || die "metadata size mismatch"
META_SHA_GOT=$(sha256sum "$TMP/super-metadata.bin" | cut -d' ' -f1)
[ "$META_SHA_GOT" = "$META_SHA" ] || die "metadata sha mismatch"
ui "      [ok] super-metadata.bin  $META_BYTES bytes（LP 元数据）"

# ---- destinations ----------------------------------------------------------
SUPER=$(readlink -f /dev/block/by-name/super) || die "no super"
[ -b "$SUPER" ] || die "super is not a block device"
node_of() { echo "/dev/block/mapper/${1}_b"; }

# ---- bootstrap decision ----------------------------------------------------
ui "[4/6] 检查逻辑分区映射（super / dm-linear）"
need_bootstrap=0
for p in $LOGICAL_PARTS; do
  [ -b "$(node_of "$p")" ] || { need_bootstrap=1; break; }
done
if [ "$need_bootstrap" = 0 ]; then
  dd if="$SUPER" of="$TMP/meta-cur.bin" bs=4096 count=99 2>/dev/null || die "cannot read super metadata"
  if [ "$(sha256sum "$TMP/meta-cur.bin" | cut -d' ' -f1)" != "$META_SHA" ]; then
    need_bootstrap=1
  fi
fi

if [ "$need_bootstrap" = 1 ]; then
  ui "      映射缺失或过期 -> 写入 LP 元数据并重建 dm-linear"
  for p in $LOGICAL_PARTS; do
    lptools unmap "${p}_b" >/dev/null 2>&1
    ui "        unmap ${p}_b"
  done
  run dd if="$TMP/super-metadata.bin" of="$SUPER" bs=4096 count=99 conv=fsync
  run sync
  for p in $LOGICAL_PARTS; do
    lptools map "${p}_b" >/dev/null 2>&1 || die "lptools map failed: ${p}_b"
    ui "        map   ${p}_b"
  done
  for p in $LOGICAL_PARTS; do
    [ -b "$(node_of "$p")" ] || die "mapper missing after bootstrap: ${p}_b"
  done
  ui "      映射重建完成"
else
  ui "      现有映射有效 -> 直接覆盖写入（不重建元数据）"
fi
prog 0.22

# ---- staging space already validated during candidate selection ------------
ui "      空间复核    = 已通过（$TMP 可用空间 ≥ 约 $REQ_MIB MiB）"
blank

# ---- write logical partitions + read-back ----------------------------------
nlog=$(echo $LOGICAL_ROWS | wc -w)
idx=0
total_written=0

write_sparse() { # $1=part $2=sha256(raw) $3=bytes $4=sparse_bytes $5=sparse_sha
  local part=$1 rawhash=$2 bytes=$3 sbytes=$4 ssha=$5 node t_part
  node=$(node_of "$part")
  t_part=$(date +%s)

  # 1) 取出 sparse 并校验摘要
  ui "        [1/4] 取出 $part.img.sparse（$((sbytes / 1048576)) MiB）"
  run unzip -p "$ZIP" "images/$part.img" >"$TMP/$part.sparse"
  [ "$(stat -c %s "$TMP/$part.sparse")" = "$sbytes" ] || die "sparse size mismatch: $part"
  [ "$(sha256sum "$TMP/$part.sparse" | cut -d' ' -f1)" = "$ssha" ] || die "sparse sha mismatch: $part"
  ui "        [2/4] sparse 摘要 OK  $(echo "$ssha" | cut -c1-16)…"

  # 2) 展开成 raw
  run simg2img "$TMP/$part.sparse" "$TMP/$part.raw"
  [ "$(stat -c %s "$TMP/$part.raw")" = "$bytes" ] || die "raw size mismatch: $part"
  [ "$(sha256sum "$TMP/$part.raw" | cut -d' ' -f1)" = "$rawhash" ] || die "raw sha mismatch: $part"
  ui "        [3/4] 展开为 raw（$((bytes / 1048576)) MiB）并校验 OK"

  # 3) 写分区
  blockdev --getsize64 "$node" >"$TMP/sz" || die "blockdev failed: $node"
  [ "$(cat "$TMP/sz")" = "$bytes" ] || die "partition capacity mismatch: $part"
  run dd if="$TMP/$part.raw" of="$node" bs=1M conv=fsync
  run sync

  # 4) 回读比对
  ui "        [4/4] 回读 $node 比对 sha256…"
  sha256sum "$node" >"$TMP/rh" || die "read-back failed: $part"
  [ "$(cut -d' ' -f1 "$TMP/rh")" = "$rawhash" ] || die "read-back sha mismatch: $part"

  rm -f "$TMP/$part.raw" "$TMP/$part.sparse"
  total_written=$((total_written + bytes))
  ui "        == $part 完成：写入并回读校验一致（$((bytes / 1048576)) MiB，$(( $(date +%s) - t_part )) 秒）"
}

ui "[5/6] 写入逻辑分区（共 $nlog 个）"
hr
for row in $LOGICAL_ROWS; do
  set -- $(echo "$row" | tr ',' ' ')
  part=$1; bytes=$2; rawhash=$3
  sbytes=0; ssha=""
  for srow in $LOGICAL_SPARSE_ROWS; do
    set -- $(echo "$srow" | tr ',' ' ')
    if [ "$1" = "$part" ]; then sbytes=$2; ssha=$3; break; fi
  done
  [ -n "$ssha" ] || die "no sparse digest for $part"
  idx=$((idx + 1))
  ui "  >>> ($idx/$nlog) $part  [$((bytes / 1048576)) MiB]"
  write_sparse "$part" "$rawhash" "$bytes" "$sbytes" "$ssha"
  # 0.22 -> 0.86 之间按分区数均分（注意：变量不要叫 prog，会遮蔽同名函数）
  frac=$(awk "BEGIN{printf \"%.2f\", 0.22 + 0.64 * $idx / $nlog}")
  prog "$frac"
  ui "  --- 总进度 $((idx * 100 / nlog))%（逻辑分区阶段）"
  hr
done

# ---- write boot chain ------------------------------------------------------
ui "      ---- 写入启动链（共 $nchain 个 / [6/6]）"
i=0
for row in $CHAIN_ROWS; do
  set -- $(echo "$row" | tr ',' ' ')
  name=$1; bytes=$2; sha=$3
  node=/dev/block/by-name/${name}_b
  [ -b "$node" ] || die "missing chain partition: $node"
  i=$((i+1))
  ui "  >>> ($i/$nchain) $name.img  [$((bytes / 1048576)) MiB]"
  run unzip -p "$ZIP" "images/$name.img" >"$TMP/$name.img"
  [ "$(stat -c %s "$TMP/$name.img")" = "$bytes" ] || die "chain size mismatch: $name"
  [ "$(sha256sum "$TMP/$name.img" | cut -d' ' -f1)" = "$sha" ] || die "chain sha mismatch: $name"
  ui "        摘要 OK -> 写入 $node"
  run dd if="$TMP/$name.img" of="$node" bs=1M conv=fsync
  run sync
  ui "        == $name 完成"
  p=$(awk "BEGIN{printf \"%.2f\", 0.86 + 0.13 * $i / $nchain}")
  prog "$p"
done
rm -f "$TMP"/*.img 2>/dev/null

# ---- summary + active slot ------------------------------------------------
prog 0.99
blank
ui "============================================================"
ui "  安装完成"
ui "------------------------------------------------------------"
ui "  逻辑分区写入   : $nlog 个，共 $((total_written / 1048576)) MiB（已逐个回读校验）"
ui "  启动链写入     : $nchain 个（已逐个摘要校验）"
ui "  总耗时         : $(( $(date +%s) - T0 )) 秒"
ui "  包版本         : ${PACKAGE_VERSION:-unknown}"
ui "  写入目标槽     : _b（逻辑分区 mapper 与启动链节点均为 _b）"
ui "  当前活动槽(前) : ${CUR_SLOT:-unknown}（仅报告）"
if [ "${CUR_SLOT:-}" = _b ] && [ "${CUR_SLOT_IDX:-}" = 1 ]; then
  ui "  活动槽         = 已是 B（未写 BCB，无需切换）"
else
  if command -v bootctl >/dev/null 2>&1; then
    if bootctl set-active-boot-slot 1 >/dev/null 2>&1; then
      active_now=$(bootctl get-current-slot 2>/dev/null) || active_now=""
      ui "  活动槽         = 已通过 bootctl set-active-boot-slot 1 设为 B（get-current-slot=${active_now:-unknown}）"
      [ "$active_now" = 1 ] || ui "  警告：set-active 返回成功但 get-current-slot 不是 1，请重启后核对 ro.boot.slot_suffix。"
    else
      ui "  警告：bootctl set-active-boot-slot 1 失败；未切换活动槽（不中断安装）。"
      ui "        若当前槽不是 B，请勿直接重启进系统；在 PC 上执行 fastboot --set-active=b 后再重启。"
    fi
  else
    ui "  警告：bootctl 不可用；未切换活动槽（不中断安装）。"
    ui "        若当前槽不是 B，请在 PC 上执行 fastboot --set-active=b。"
  fi
fi
ui "============================================================"
ui "  重启后若仍卡开机动画：多为未清 data/metadata，请在恢复里 Factory data reset 后重刷。"
ui "  A 槽仍不是本包的启动目标（原厂旧代链/无本项目逻辑分区），请勿切 A 槽启动。"
prog 1.00
echo "INSTALL_SUCCESS"
exit 0
