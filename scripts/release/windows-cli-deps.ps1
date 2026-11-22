[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutDir)

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Expand-VerifiedPackage([string]$Name, [string]$Sha256, [string[]]$Entries) {
  $Archive = Join-Path $OutDir $Name
  $Url = "https://repo.msys2.org/mingw/ucrt64/$Name"
  if (-not (Test-Path $Archive)) {
    $Partial = "$Archive.part"
    try {
      Invoke-WebRequest -Uri $Url -OutFile $Partial
      Move-Item -Force $Partial $Archive
    } catch {
      Remove-Item $Partial -ErrorAction SilentlyContinue
      throw "Could not download $Name from the MSYS2 package repository"
    }
  }
  if ((Get-FileHash -Algorithm SHA256 -Path $Archive).Hash -ne $Sha256) {
    throw "Unexpected SHA-256 for $Name"
  }
  & "$env:SystemRoot/System32/tar.exe" -xf $Archive -C $OutDir @Entries
  if ($LASTEXITCODE -ne 0) { throw "Could not extract $Name" }
}

Expand-VerifiedPackage `
  "mingw-w64-ucrt-x86_64-headers-14.0.0.r598.ge3d18511f-1-any.pkg.tar.zst" `
  "b3cec87298555a7c6694bd4d421d586d08a1cb47bc5bc76e79602cbf4421d3c9" `
  @("ucrt64/include")
Expand-VerifiedPackage `
  "mingw-w64-ucrt-x86_64-winpthreads-14.0.0.r598.ge3d18511f-1-any.pkg.tar.zst" `
  "282485a1e453e972b86639cedcf43686e0000dfe5eff0421e47a4405ecdd85ce" `
  @("ucrt64/include", "ucrt64/lib/libpthread.a", "ucrt64/lib/libwinpthread.a")
Expand-VerifiedPackage `
  "mingw-w64-ucrt-x86_64-zlib-1.4-2-any.pkg.tar.zst" `
  "172541cf5e2391a402f092104988699b0163129d22be1d6b4b201bfb84af6fcf" `
  @("ucrt64/include/zlib.h", "ucrt64/include/zconf.h", "ucrt64/lib/libz.a")

$env:ZLIB_INCLUDE_DIR = (Resolve-Path (Join-Path $OutDir "ucrt64/include")).Path
$env:ZLIB_LIB_DIR = (Resolve-Path (Join-Path $OutDir "ucrt64/lib")).Path
if ($env:GITHUB_ENV) {
  "ZLIB_INCLUDE_DIR=$env:ZLIB_INCLUDE_DIR" | Add-Content -Path $env:GITHUB_ENV -Encoding utf8
  "ZLIB_LIB_DIR=$env:ZLIB_LIB_DIR" | Add-Content -Path $env:GITHUB_ENV -Encoding utf8
}
