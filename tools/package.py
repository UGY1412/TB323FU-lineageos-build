#!/usr/bin/env python3
"""把镜像目录打成 TB323FU 卡刷包（23 项），生成 install-config.sh 并可选用 signapk 签名。

设计要点（与 installer5.sh 的契约一致）：
  * LOGICAL_SPARSE_ROWS = 包内 sparse 文件的实际大小与 sha256（installer 用它算暂存空间）
  * LOGICAL_ROWS        = 展开后的 raw 大小与 sha256（installer 用 simg2img 展开后校验）
  * CHAIN_ROWS          = boot/vendor_boot/dtbo/vbmeta/vbmeta_system/init_boot 的大小与 sha256
  * META_BYTES/META_SHA = images/super-metadata.bin

用法:
  python3 tools/package.py --images <dir> --version 24.0-20261201-UNOFFICIAL-TB323FU \
      --out release [--keydir <keys>] [--signapk <path>] [--busybox <path>] [--readme <txt>]

<dir> 需要这些文件（本项目 v1.0 包内的 14 个镜像 + 元数据）:
  system.img system_ext.img product.img vendor.img odm.img vendor_dlkm.img system_dlkm.img
  boot.img vendor_boot.img dtbo.img vbmeta.img vbmeta_system.img init_boot.img super-metadata.bin
"""
import argparse
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

SPARSE_MAGIC = 0xED26FF3A
LOGICAL_PARTS = ["system", "system_ext", "product", "vendor", "odm", "vendor_dlkm", "system_dlkm"]
CHAIN_PARTS = ["boot", "vendor_boot", "dtbo", "vbmeta", "vbmeta_system", "init_boot"]


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(8 << 20), b""):
            h.update(c)
    return h.hexdigest()


def is_sparse(p: Path) -> bool:
    with open(p, "rb") as f:
        head = f.read(4)
    return len(head) == 4 and struct.unpack("<I", head)[0] == SPARSE_MAGIC


def sparse_raw_info(p: Path):
    """返回 (raw_bytes, raw_sha256) —— 流式展开，不落盘。"""
    h = hashlib.sha256()
    with open(p, "rb") as f:
        magic, major, minor, fhsz, chsz, blk, total_blks, total_chunks, csum = struct.unpack("<I4H4I", f.read(28))
        if magic != SPARSE_MAGIC:
            raise ValueError(f"{p} 不是 sparse 镜像")
        f.seek(fhsz)
        written = 0
        for _ in range(total_chunks):
            ctype, _, csz, tsz = struct.unpack("<2H2I", f.read(12))
            if ctype == 0xCAC1:  # raw
                data = f.read(csz * blk)
                h.update(data); written += len(data)
            elif ctype == 0xCAC2:  # fill
                val = f.read(4)
                chunk = val * (csz * blk // 4)
                h.update(chunk); written += len(chunk)
            elif ctype == 0xCAC3:  # don't care
                chunk = b"\x00" * (csz * blk)
                h.update(chunk); written += len(chunk)
            else:  # 0xCAC4 crc32 等：只跳过其 payload
                f.read(max(0, tsz - 12))
                continue
        if written != blk * total_blks:
            raise ValueError(f"{p} 展开长度 {written} != {blk * total_blks}")
    return written, h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--images", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--out", default="release")
    ap.add_argument("--keydir")
    ap.add_argument("--signapk")
    ap.add_argument("--busybox")
    ap.add_argument("--readme")
    ap.add_argument("--installer", default=str(Path(__file__).resolve().parent / "installer5.sh"))
    args = ap.parse_args()

    images = Path(args.images)
    outdir = Path(args.out); outdir.mkdir(parents=True, exist_ok=True)
    required = [f"{n}.img" for n in LOGICAL_PARTS + CHAIN_PARTS] + ["super-metadata.bin"]
    missing = [n for n in required if not (images / n).is_file()]
    if missing:
        print("缺少镜像: " + ", ".join(missing), file=sys.stderr)
        print("提示: 构建产物在 out/target/product/TB323FU/；vendor/odm 等原厂件需自行从固件提取。", file=sys.stderr)
        return 2

    sparse_rows, logical_rows = [], []
    for n in LOGICAL_PARTS:
        img = images / f"{n}.img"
        sparse_size = img.stat().st_size
        sparse_sha = sha256_file(img)
        if is_sparse(img):
            raw_size, raw_sha = sparse_raw_info(img)
        else:
            raw_size, raw_sha = sparse_size, sparse_sha
            print(f"  警告: {n}.img 不是 sparse；installer 会调用 simg2img，请先 img2simg", file=sys.stderr)
        logical_rows.append(f"{n},{raw_size},{raw_sha}")
        sparse_rows.append(f"{n},{sparse_size},{sparse_sha}")
        print(f"  {n:12s} sparse={sparse_size:>12d} raw={raw_size:>12d}")

    chain_rows = []
    for n in CHAIN_PARTS:
        img = images / f"{n}.img"
        chain_rows.append(f"{n},{img.stat().st_size},{sha256_file(img)}")

    meta = images / "super-metadata.bin"
    meta_bytes = meta.stat().st_size
    meta_sha = sha256_file(meta)

    cfg = (Path(__file__).resolve().parent.parent / "config" / "install-config.template.sh").read_text(encoding="utf-8")
    cfg = (cfg.replace("@PACKAGE_VERSION@", args.version)
              .replace("@RELEASE_ID@", "tb323fu-" + args.version.split("-")[1])
              .replace("@BUILD_UTC@", str(int(__import__("time").time())))
              .replace("@LOGICAL_ROWS@", " ".join(logical_rows))
              .replace("@LOGICAL_SPARSE_ROWS@", " ".join(sparse_rows))
              .replace("@CHAIN_ROWS@", " ".join(chain_rows))
              .replace("@META_BYTES@", str(meta_bytes))
              .replace("@META_SHA@", meta_sha))

    unsigned = Path(tempfile.mkdtemp()) / (args.version + ".zip")
    with zipfile.ZipFile(unsigned, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
        z.writestr("install-config.sh", cfg)
        for n in LOGICAL_PARTS + CHAIN_PARTS:
            z.write(images / f"{n}.img", f"images/{n}.img", compress_type=zipfile.ZIP_DEFLATED)
        z.write(meta, "images/super-metadata.bin", compress_type=zipfile.ZIP_DEFLATED)
        z.write(args.installer, "tools/installer5.sh", compress_type=zipfile.ZIP_DEFLATED)
        if args.busybox:
            z.write(args.busybox, "tools/busybox", compress_type=zipfile.ZIP_DEFLATED)
        if args.readme:
            z.write(args.readme, "README-FLASH-CN.txt", compress_type=zipfile.ZIP_DEFLATED)

    final = outdir / (args.version + ".zip")
    if args.keydir:
        cert = Path(args.keydir) / "release.x509.pem"
        key = Path(args.keydir) / "release.pk8"
        if not (cert.is_file() and key.is_file()):
            print(f"keydir 缺少 release.x509.pem / release.pk8: {args.keydir}", file=sys.stderr); return 2
        signapk = Path(args.signapk) if args.signapk else Path(os.environ.get("ANDROID_BUILD_TOP", ".")) / "out/host/linux-x86/bin/signapk"
        if not signapk.is_file():
            print(f"找不到 signapk: {signapk}（用 --signapk 指定）", file=sys.stderr); return 2
        env = dict(os.environ)
        r = subprocess.run([str(signapk), "-w", str(cert), str(key), str(unsigned), str(final)],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
        if r.returncode != 0:
            print(r.stdout.decode(errors="replace")[-400:], file=sys.stderr); return 3
        print("已签名")
    else:
        shutil.copyfile(unsigned, final)
        print("未签名（没有 --keydir）")

    print(f"输出: {final}")
    print(f"大小: {final.stat().st_size} B")
    print(f"sha256: {sha256_file(final)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
