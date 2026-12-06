RELEASE_ID='@RELEASE_ID@'
TARGET_BUILD_UTC='@BUILD_UTC@'
LOGICAL_PARTS="system system_ext product vendor odm vendor_dlkm system_dlkm"
CHAIN_PARTS="boot vendor_boot dtbo vbmeta vbmeta_system init_boot"
# 行格式: name,raw_bytes,raw_sha256 （由 tools/package.py 生成，勿手改）
LOGICAL_ROWS="@LOGICAL_ROWS@"
# 行格式: name,sparse_bytes,sparse_sha256
LOGICAL_SPARSE_ROWS="@LOGICAL_SPARSE_ROWS@"
# 行格式: name,bytes,sha256
CHAIN_ROWS="@CHAIN_ROWS@"
META_BYTES=@META_BYTES@
META_SHA='@META_SHA@'
PACKAGE_VERSION='@PACKAGE_VERSION@'
