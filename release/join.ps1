# 重新拼接发布包分片并校验（PowerShell 版）
# 用法：把 .part1/.part2 与本脚本放同一目录，然后 powershell -File join.ps1
$ErrorActionPreference = 'Stop'
$Name   = 'lineage-24.0-20261201-UNOFFICIAL-TB323FU'
$ExpSha = 'd286565a779fa73dedceff3dc8cc8b4f6e5fdaba2c611208c268584cc2416256'
$ExpSize = 2696980773

$parts = @("$Name.zip.part1", "$Name.zip.part2")
foreach ($p in $parts) { if (-not (Test-Path $p)) { throw "缺少分片: $p" } }

$out = "$Name.zip"
$fs = [System.IO.File]::Create((Join-Path (Get-Location) $out))
try {
  foreach ($p in $parts) {
    $in = [System.IO.File]::OpenRead((Join-Path (Get-Location) $p))
    try { $in.CopyTo($fs) } finally { $in.Dispose() }
  }
} finally { $fs.Dispose() }

$size = (Get-Item $out).Length
if ($size -ne $ExpSize) { throw "大小不符: $size != $ExpSize" }
$sha = (Get-FileHash $out -Algorithm SHA256).Hash.ToLower()
if ($sha -ne $ExpSha) { throw "sha256 不符: $sha" }
Write-Host "OK: $out ($size B) sha256 $sha"
