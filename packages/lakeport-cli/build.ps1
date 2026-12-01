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
  "Types",
  "Progress",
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
  "Init",
  "TestCompiler",
  "Cli"
)

$LockCacheBase = if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } elseif ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $env:USERPROFILE ".cache" }
$LockDir = Join-Path $LockCacheBase "lakeport\locks"
New-Item -ItemType Directory -Force -Path $LockDir | Out-Null

$LockPureDir = Join-Path $LockDir "pure-compile.lockdir"
$LockBuildDir = Join-Path $LockDir "lean-build.lockdir"
$LockWaitSec = 900
if ($env:LAKEPORT_COMPILE_LOCK_WAIT_SEC) {
  $parsedWait = 0
  if (-not [int]::TryParse($env:LAKEPORT_COMPILE_LOCK_WAIT_SEC, [ref]$parsedWait) -or $parsedWait -lt 0) {
    [Console]::Error.WriteLine("build.ps1: invalid LAKEPORT_COMPILE_LOCK_WAIT_SEC='$($env:LAKEPORT_COMPILE_LOCK_WAIT_SEC)'")
    exit 2
  }
  $LockWaitSec = $parsedWait
}
$LockReportSec = 10
if ($env:LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC) {
  $parsedRep = 0
  if ([int]::TryParse($env:LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC, [ref]$parsedRep) -and $parsedRep -ge 0) {
    $LockReportSec = $parsedRep
  }
}

function Get-LpProcStartTicks([int]$ProcId) {
  try {
    # GetProcessById throws ArgumentException for a PID that is not running. `Get-Process -Id`
    # throws ProcessCommandException instead on PS 5.1 and 7.x, which made dead owners look UNKNOWN.
    $p = [System.Diagnostics.Process]::GetProcessById($ProcId)
    return "OK:$($p.StartTime.ToFileTimeUtc())"
  } catch [System.ArgumentException] {
    return "DEAD"
  } catch [Microsoft.PowerShell.Commands.ProcessCommandException] {
    return "DEAD"
  } catch {
    return "UNKNOWN"
  }
}

function Get-LpStartTimeKind([string]$Value) {
  if ([string]::IsNullOrWhiteSpace($Value)) { return "unknown" }
  $norm = ($Value.Trim() -replace '\s+', ' ')
  if ($norm -match '^[0-9]+$') { return "digits" }
  if ($norm -match '^[0-9]+\.[0-9]+$') { return "sec_usec" }
  if ($norm -match '^[A-Za-z]{3} [A-Za-z]{3} [0-9]{1,2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}$') { return "lstart" }
  return "unknown"
}

function Test-LpStartTimeIndicatesReuse([string]$Recorded, [string]$Probed) {
  $rNorm = if ($null -eq $Recorded) { "" } else { ($Recorded.Trim() -replace '\s+', ' ') }
  $pNorm = if ($null -eq $Probed) { "" } else { ($Probed.Trim() -replace '\s+', ' ') }
  $kr = Get-LpStartTimeKind $rNorm
  $kp = Get-LpStartTimeKind $pNorm
  return ($kr -ne "unknown" -and $kr -eq $kp -and $rNorm -ne $pNorm)
}

function Read-LpLockOwner([string]$OwnerPath) {
  if (-not (Test-Path -LiteralPath $OwnerPath)) { return $null }
  try {
    $lines = Get-Content -LiteralPath $OwnerPath -ErrorAction Stop
  } catch {
    return $null
  }
  $ownerPid = 0
  $startTime = ""
  $token = ""
  $cmd = ""
  foreach ($line in $lines) {
    $t = $line.Trim()
    if ($t.StartsWith("pid=")) { [void][int]::TryParse($t.Substring(4), [ref]$ownerPid) }
    elseif ($t.StartsWith("start_time=")) { $startTime = $t.Substring(11).Trim() }
    elseif ($t.StartsWith("token=")) { $token = $t.Substring(6).Trim() }
    elseif ($t.StartsWith("cmd=")) { $cmd = $t.Substring(4).Trim() }
  }
  if ($ownerPid -le 0 -or [string]::IsNullOrEmpty($startTime) -or [string]::IsNullOrEmpty($token)) {
    return $null
  }
  return @{ Pid = $ownerPid; StartTime = $startTime; Token = $token; Cmd = $cmd }
}

function Test-LpOwnerVerifiedDead($Owner) {
  if ($null -eq $Owner) { return $false }
  $probe = Get-LpProcStartTicks $Owner.Pid
  if ($probe -eq "DEAD") { return $true }
  if ($probe.StartsWith("OK:")) {
    $curStart = $probe.Substring(3)
    if (Test-LpStartTimeIndicatesReuse $Owner.StartTime $curStart) {
      return $true
    }
  }
  return $false
}

function Remove-LpLockdirIfToken([string]$DirPath, [string]$ExpectedToken, [bool]$IsRelease) {
  $ownerPath = Join-Path $DirPath "owner"
  if ($IsRelease) {
    for ($i = 0; $i -lt 20; $i++) {
      if ((Test-Path -LiteralPath $ownerPath) -or (-not (Test-Path -LiteralPath $DirPath))) { break }
      Start-Sleep -Milliseconds 10
    }
  }
  $obs = Read-LpLockOwner $ownerPath
  if ($null -eq $obs -or $obs.Token -ne $ExpectedToken) { return $false }
  $cid = "$PID-$([Guid]::NewGuid().ToString('N'))"
  $claimPath = Join-Path $DirPath ".owner.claim.$cid"
  try {
    [System.IO.File]::Move($ownerPath, $claimPath)
  } catch {
    return $false
  }
  $claimed = Read-LpLockOwner $claimPath
  if ($null -eq $claimed -or $claimed.Token -ne $ExpectedToken) {
    try { [System.IO.File]::Move($claimPath, $ownerPath) } catch { }
    return $false
  }
  $tomb = "$DirPath.tombstone.$cid"
  try {
    [System.IO.Directory]::Move($DirPath, $tomb)
    Remove-Item -LiteralPath $tomb -Recurse -Force -ErrorAction SilentlyContinue
    return $true
  } catch {
    return $false
  }
}

function Try-LpAcquireLockdirOnce([string]$DirPath, [string]$Token, [string]$MyStart) {
  try {
    # New-Item without -Force fails atomically if the directory already exists.
    [void](New-Item -ItemType Directory -Path $DirPath -ErrorAction Stop)
  } catch {
    return $false
  }
  # Publish owner metadata atomically inside the newly created lockdir.
  $tmpOwner = Join-Path $DirPath ".owner.tmp.$Token"
  $ownerPath = Join-Path $DirPath "owner"
  try {
    $body = "pid=$PID`nstart_time=$MyStart`ntoken=$Token`ncmd=build.ps1`n"
    [System.IO.File]::WriteAllText($tmpOwner, $body, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($tmpOwner, $ownerPath)
    return $true
  } catch {
    Remove-Item -LiteralPath $DirPath -Recurse -Force -ErrorAction SilentlyContinue
    return $false
  }
}

$LpWatch = [System.Diagnostics.Stopwatch]::StartNew()
$LpDeadlineMs = [int64]$LockWaitSec * 1000
$LpMyStartProbe = Get-LpProcStartTicks $PID
$LpMyStart = if ($LpMyStartProbe.StartsWith("OK:")) { $LpMyStartProbe.Substring(3) } else { "ticks-$([DateTime]::UtcNow.Ticks)" }
$LpTok0 = "$PID-$([Guid]::NewGuid().ToString('N'))-0"
$LpTok1 = "$PID-$([Guid]::NewGuid().ToString('N'))-1"
$LpHeld0 = $false
$LpHeld1 = $false
$LpHolder = ""

function Acquire-LpLockdir([string]$DirPath, [string]$Token) {
  $sleepMs = 200
  while ($true) {
    if (Try-LpAcquireLockdirOnce $DirPath $Token $LpMyStart) { return $true }
    $owner = Read-LpLockOwner (Join-Path $DirPath "owner")
    if ($null -ne $owner) {
      $script:LpHolder = if ($owner.Cmd) { "$($owner.Pid) $($owner.Cmd)" } else { "$($owner.Pid)" }
      if (Test-LpOwnerVerifiedDead $owner) {
        if (Remove-LpLockdirIfToken $DirPath $owner.Token $false) {
          if (Try-LpAcquireLockdirOnce $DirPath $Token $LpMyStart) { return $true }
        }
      }
    }
    $remMs = $LpDeadlineMs - $LpWatch.ElapsedMilliseconds
    if ($remMs -le 0) {
      $waitedS = [int]($LpWatch.ElapsedMilliseconds / 1000)
      $hNote = if ($script:LpHolder) { "; holder: $($script:LpHolder)" } else { "" }
      [Console]::Error.WriteLine("build.ps1: blocked: compile lock timeout after ${waitedS}s ($DirPath$hNote)")
      return $false
    }
    $stepMs = [Math]::Min([int64]$sleepMs, $remMs)
    Start-Sleep -Milliseconds ([int][Math]::Max(1, $stepMs))
    if ($sleepMs -lt 1000) { $sleepMs += 100 }
  }
}

$SrcRoot = Join-Path $CliDir "src"
$OleanRoot = Join-Path $BuildDir "olean"
$env:LEAN_PATH = $OleanRoot

try {
  if (-not (Acquire-LpLockdir $LockPureDir $LpTok0)) { exit 75 }
  $LpHeld0 = $true
  if (-not (Acquire-LpLockdir $LockBuildDir $LpTok1)) { exit 75 }
  $LpHeld1 = $true

  if ($LpWatch.ElapsedMilliseconds -gt ([int64]$LockReportSec * 1000)) {
    $waitedS = [int]($LpWatch.ElapsedMilliseconds / 1000)
    if ($LpHolder) {
      [Console]::Error.WriteLine("waited ${waitedS}s for compile locks (holder: $LpHolder)")
    } else {
      [Console]::Error.WriteLine("waited ${waitedS}s for compile locks")
    }
  }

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
} finally {
  if ($LpHeld1) { [void](Remove-LpLockdirIfToken $LockBuildDir $LpTok1 $true); $LpHeld1 = $false }
  if ($LpHeld0) { [void](Remove-LpLockdirIfToken $LockPureDir $LpTok0 $true); $LpHeld0 = $false }
}
