<#
.SYNOPSIS
  Build the standalone native Windows x64 Lakeport CLI (`packages/lakeport-cli/bin/lakeport.exe`).
.DESCRIPTION
  Compiles all LakeportCli Lean 4.35 modules -> C -> object files + `c/cli_ffi.c` using the
  active Lean toolchain (`$env:LAKEPORT_LEAN_TC` or `lean --print-prefix`) and links via `leanc`.
#>
[CmdletBinding()]
param(
  [switch]$KeepBuildDir
)

$ErrorActionPreference = "Stop"

$CliDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = (Resolve-Path (Join-Path $CliDir "..\..")).Path
$Config = if ($env:LAKEPORT_TOOLCHAIN_CONFIG) { $env:LAKEPORT_TOOLCHAIN_CONFIG } else { Join-Path $RepoRoot ".lakeport\toolchain.json" }

$Tc = $env:LAKEPORT_LEAN_TC
if (-not $Tc -and (Test-Path $Config)) {
  try {
    $cfgJson = Get-Content -Raw -Path $Config | ConvertFrom-Json
    if ($cfgJson.leanTcDir) { $Tc = [string]$cfgJson.leanTcDir }
  } catch { }
}
if (-not $Tc) {
  $Tc = (& lean --print-prefix).Trim()
}
if (-not $Tc -or -not (Test-Path (Join-Path $Tc "bin\lean.exe"))) {
  throw "Could not locate Lean 4.35 toolchain (set LAKEPORT_LEAN_TC or add lean.exe to PATH)."
}

$CacheBase = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } elseif ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $env:USERPROFILE ".cache" }
$BuildDir = if ($env:LAKEPORT_CLI_BUILD_DIR) { $env:LAKEPORT_CLI_BUILD_DIR } else { Join-Path $CacheBase "lakeport\tasks\lean-cli-v1\host-build" }
$TmpDir = if ($env:LAKEPORT_CLI_TMPDIR) { $env:LAKEPORT_CLI_TMPDIR } else { Join-Path $CacheBase "lakeport\tasks\lean-cli-v1\tmp" }

$env:TMPDIR = $TmpDir
$env:TEMP = $TmpDir
$env:TMP = $TmpDir
Remove-Item Env:LEAN_SYSROOT -ErrorAction SilentlyContinue

New-Item -ItemType Directory -Force -Path (Join-Path $BuildDir "olean\LakeportCli"), (Join-Path $BuildDir "c"), (Join-Path $BuildDir "obj"), $TmpDir, (Join-Path $CliDir "bin") | Out-Null

$LeanExe = Join-Path $Tc "bin\lean.exe"
$LeancExe = Join-Path $Tc "bin\leanc.exe"
# leanc supplies Lean's MinGW sysroot and Clang headers on Windows.
if ($env:CC) { $env:LEAN_CC = $env:CC }

$Modules = @(
  "Ffi",
  "Init",
  "Types",
  "Toolchain",
  "Build/LeanScheduler",
  "InitSemanticSpec",
  "InitCParser",
  "InitObjectAudit",
  "InitArtifactBridge",
  "InitSemanticPlanner",
  "WasmCache",
  "NativeOpt",
  "SizeReport",
  "WasmSplit",
  "Doctor",
  "Setup",
  "SelfUpdate",
  "CssParser",
  "LpCss",
  "Utilities",
  "Toml",
  "Project",
  "Config",
  "Assets",
  "Tailwind",
  "PluginHooks",
  "Progress",
  "Pipeline",
  "LpTsx",
  "WasmNatLit",
  "ApiCheck",
  "NativeDeps/XmlMerge",
  "NativeDeps/AppleMerge",
  "NativeDeps/Schema",
  "NativeDeps/Lockfile",
  "NativeDeps/MavenResolver",
  "NativeDeps/AppleResolver",
  "NativeDeps/DesktopResolver",
  "NativeInputs",
  "ApkPackager",
  "IosPackager",
  "DesktopPackager",
  "VerifyStage3b",
  "Build/Common",
  "Build/ProofAudit",
  "Build/LeanCompile",
  "Build/WebBuild",
  "Build/NativeBuild",
  "Build",
  "Reachability",
  "CheckDaemon",
  "Mcp/Protocol",
  "Mcp/Registry",
  "Mcp/Inspect",
  "Mcp/Docs",
  "Mcp/DevEndpoint",
  "Mcp/Gateway",
  "Mcp",
  "NativeDev",
  "NativeAndroidDev",
  "DevServer",
  "TestMcp",
  "TestNativeInputs",
  "TestPipeline",
  "TestCompiler",
  "Cli"
)

$SrcRoot = Join-Path $CliDir "src"
$OleanRoot = Join-Path $BuildDir "olean"
$env:LEAN_PATH = $OleanRoot

foreach ($Mod in $Modules) {
  $ModRel = $Mod -replace '/', '\'
  $OleanOut = Join-Path $OleanRoot "LakeportCli\$ModRel.olean"
  $COut = Join-Path $BuildDir "c\$ModRel.c"
  $SrcIn = Join-Path $SrcRoot "LakeportCli\$ModRel.lean"
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OleanOut), (Split-Path -Parent $COut), (Split-Path -Parent (Join-Path $BuildDir "obj\$ModRel.o")) | Out-Null
  & $LeanExe -j1 "--root=$SrcRoot" -o $OleanOut -c $COut $SrcIn
  if ($LASTEXITCODE -ne 0) { throw "lean failed compiling $Mod" }
}

& $LeanExe -j1 "--root=$SrcRoot" -o (Join-Path $OleanRoot "Main.olean") -c (Join-Path $BuildDir "c\Main.c") (Join-Path $SrcRoot "Main.lean")
if ($LASTEXITCODE -ne 0) { throw "lean failed compiling Main" }

$ObjFiles = New-Object System.Collections.Generic.List[string]

foreach ($Mod in ($Modules + @("Main"))) {
  $ModRel = $Mod -replace '/', '\'
  $CPath = Join-Path $BuildDir "c\$ModRel.c"
  $OPath = Join-Path $BuildDir "obj\$ModRel.o"
  $StampPath = Join-Path $BuildDir "obj\$ModRel.sha"
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OPath) | Out-Null
  $Sha = (Get-FileHash -Algorithm SHA256 -Path $CPath).Hash.ToLowerInvariant()
  $PrevSha = if (Test-Path $StampPath) { (Get-Content -Raw -Path $StampPath).Trim() } else { "" }
  if (-not (Test-Path $OPath) -or ($PrevSha -ne $Sha)) {
    & $LeancExe -O2 -ffunction-sections -fdata-sections -c $CPath -o $OPath
    if ($LASTEXITCODE -ne 0) { throw "C compiler failed on $CPath" }
    Set-Content -Path $StampPath -Value $Sha -NoNewline
  }
  $ObjFiles.Add($OPath)
}

$FfiObj = Join-Path $BuildDir "obj\cli_ffi.o"
$FfiSrc = Join-Path $CliDir "c\cli_ffi.c"
# The standalone Clang supplies its matching intrinsics and C11 headers for Win32 APIs.
$FfiCc = if ($env:CC) { $env:CC } else { (Get-Command clang -ErrorAction Stop).Source }
$FfiFlags = @("--target=x86_64-w64-windows-gnu", "-I", (Join-Path $Tc "include"))
if ($env:ZLIB_INCLUDE_DIR) { $FfiFlags += @("-isystem", $env:ZLIB_INCLUDE_DIR) }
& $FfiCc -O2 -ffunction-sections -fdata-sections @FfiFlags -c $FfiSrc -o $FfiObj
if ($LASTEXITCODE -ne 0) { throw "C compiler failed on $FfiSrc" }
$ObjFiles.Add($FfiObj)

$OutExeNew = Join-Path $CliDir "bin\lakeport.exe.new"
$OutExe = Join-Path $CliDir "bin\lakeport.exe"
$ZlibLink = if ($env:ZLIB_LIB_DIR) {
  $archive = Join-Path $env:ZLIB_LIB_DIR "libz.a"
  if (-not (Test-Path $archive)) { throw "Missing static zlib archive: $archive" }
  $archive
} else {
  "-lz"
}
$LinkExtra = @($ZlibLink, "-lws2_32")
if ($env:ZLIB_LIB_DIR) { $LinkExtra = @("-L$($env:ZLIB_LIB_DIR)") + $LinkExtra }
$LinkArgs = @("-O2", "-Wl,--gc-sections") + $ObjFiles.ToArray() + $LinkExtra + @("-o", $OutExeNew)
& $LeancExe @LinkArgs
if ($LASTEXITCODE -ne 0) { throw "leanc failed linking $OutExeNew" }

Move-Item -Force $OutExeNew $OutExe
Write-Host "Built $OutExe"

if (-not $KeepBuildDir -and $env:KEEP_BUILD_DIR -ne "1") {
  Remove-Item -Recurse -Force $BuildDir -ErrorAction SilentlyContinue
}
