#Requires -Version 5.1
<#
.SYNOPSIS
  End-to-end test suite for scripts/install.ps1 using synthetic local ZIP archives,
  built-in Windows x64 PE executables (zero compilation), local HTTP 302 redirects,
  and fault/lock injection inside an isolated temporary scratch directory.
#>
[CmdletBinding()]
param(
  [string]$ScriptPath = "",
  [string]$ScratchBase = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

if (-not $ScriptPath) {
  $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
  $ScriptPath = Join-Path (Join-Path $repoRoot "scripts") "install.ps1"
}
$ScriptPath = (Resolve-Path -LiteralPath $ScriptPath).Path

if (-not $ScratchBase) {
  $ScratchBase = Join-Path ([System.IO.Path]::GetTempPath()) ("lakeport-ps1-tests-" + [System.Guid]::NewGuid().ToString("N"))
}
New-Item -ItemType Directory -Path $ScratchBase -Force | Out-Null

# Locate real signed Windows x64 PE binaries built into Windows (zero compilation required):
# - tar.exe:   exits 0 on --version (v1 fixture)
# - curl.exe:  exits 0 on --version (v2 fixture, distinct SHA-256)
# - where.exe: exits non-zero on --version (failed smoke fixture)
$sys32 = Join-Path $env:SystemRoot "System32"
$peV1 = Join-Path $sys32 "tar.exe"
$peV2 = Join-Path $sys32 "curl.exe"
$peBadSmoke = Join-Path $sys32 "where.exe"
foreach ($p in @($peV1, $peV2, $peBadSmoke)) {
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
    throw "Required Windows System32 fixture binary missing: $p"
  }
}

function Get-Sha256 {
  param([string]$Path)
  return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function New-ZipFromSpec {
  param(
    [string]$ZipPath,
    [array]$Entries
  )
  $parent = Split-Path -Parent $ZipPath
  if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }

  $fs = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite)
  try {
    $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $true)
    try {
      foreach ($spec in $Entries) {
        $e = $za.CreateEntry($spec.Name)
        if ($spec.ContainsKey("ExternalAttributes")) {
          $e.ExternalAttributes = [int]$spec.ExternalAttributes
        }
        if ($spec.ContainsKey("Bytes") -and $null -ne $spec.Bytes) {
          $s = $e.Open()
          try {
            $s.Write($spec.Bytes, 0, $spec.Bytes.Length)
          } finally {
            $s.Dispose()
          }
        }
      }
    } finally {
      $za.Dispose()
    }
  } finally {
    $fs.Dispose()
  }
  return Get-Sha256 -Path $ZipPath
}

function New-ValidRelease {
  param(
    [string]$ReleaseDir,
    [string]$Version,
    [string]$ExeSource,
    [byte[]]$LibBytes,
    [switch]$AlsoLatestAlias
  )
  New-Item -ItemType Directory -Path $ReleaseDir -Force | Out-Null
  $exeBytes = [System.IO.File]::ReadAllBytes($ExeSource)
  $verName = "lakeport-$Version-win32-x64.zip"
  $verPath = Join-Path $ReleaseDir $verName
  $sha = New-ZipFromSpec -ZipPath $verPath -Entries @(
    @{ Name = "bin/"; Bytes = $null },
    @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
    @{ Name = "lib/"; Bytes = $null },
    @{ Name = "lib/libfixture.dll"; Bytes = $LibBytes }
  )
  $lines = @("$sha  $verName")
  if ($AlsoLatestAlias) {
    $latName = "lakeport-win32-x64.zip"
    Copy-Item -LiteralPath $verPath -Destination (Join-Path $ReleaseDir $latName) -Force
    $lines += "$sha  $latName"
  }
  Set-Content -LiteralPath (Join-Path $ReleaseDir "SHA256SUMS.txt") -Value ($lines -join "`n") -Encoding UTF8
  return @{
    ArchiveName = $verName
    ArchiveSha  = $sha
    CliSha      = (Get-Sha256 -Path $ExeSource)
    LibSha      = ([System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($LibBytes)).Replace("-", "").ToLowerInvariant())
  }
}

$script:HostPsExe = if ($PSVersionTable.PSEdition -eq "Core") {
  (Get-Process -Id $PID).Path
} else {
  Join-Path $PSHOME "powershell.exe"
}
Write-Host "Running install.ps1 test suite with engine: $script:HostPsExe (PS $($PSVersionTable.PSVersion))"

function Invoke-Installer {
  param([string[]]$ArgsList)
  $allArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $ScriptPath) + $ArgsList
  $prev = $ErrorActionPreference
  $ErrorActionPreference = "Continue"
  try {
    $output = (& $script:HostPsExe @allArgs 2>&1 | Out-String)
    $rc = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $prev
  }
  return @{ ExitCode = $rc; Output = $output }
}

function Assert-True {
  param([bool]$Cond, [string]$Message)
  if (-not $Cond) { throw "ASSERTION FAILED: $Message" }
}

function Assert-NoOrphans {
  param([string]$Prefix)
  if (-not (Test-Path -LiteralPath $Prefix)) { return }
  $bad = @()
  Get-ChildItem -LiteralPath $Prefix -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.Name -like ".staging.*" -or $_.Name -like ".legacy-backup.*" -or $_.Name -eq ".tx-journal.json") {
      $bad += $_.FullName
    }
  }
  Assert-True ($bad.Count -eq 0) "Orphan files remain in ${Prefix}: $($bad -join ', ')"
}

$passed = 0
function Run-Test {
  param([string]$Name, [scriptblock]$Body)
  Write-Host -NoNewline "TEST $Name ... "
  & $Body
  Write-Host "OK"
  $script:passed++
}

try {
  # 1. PowerShell AST parse check (0 syntax errors)
  Run-Test "ast_syntax_parse" {
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$errors)
    Assert-True ($errors.Count -eq 0) "Parse errors: $($errors | Out-String)"
  }

  # 2. DryRun no-mutation & URL construction
  Run-Test "dry_run_and_urls" {
    $prefix = Join-Path $ScratchBase "never-created"
    $r1 = Invoke-Installer @("-InstallRoot", $prefix, "-DryRun", "-NoModifyPath")
    Assert-True ($r1.ExitCode -eq 0) "dry-run latest failed: $($r1.Output)"
    Assert-True ($r1.Output -match "https://github\.com/lakeport/lakeport/releases/latest/download/lakeport-win32-x64\.zip") "Wrong latest URL: $($r1.Output)"
    Assert-True (-not (Test-Path -LiteralPath $prefix)) "DryRun created InstallRoot"

    $r2 = Invoke-Installer @("-Version", "v1.4.2", "-InstallRoot", $prefix, "-DryRun", "-NoModifyPath")
    Assert-True ($r2.ExitCode -eq 0) "dry-run explicit failed: $($r2.Output)"
    Assert-True ($r2.Output -match "https://github\.com/lakeport/lakeport/releases/download/v1\.4\.2/lakeport-v1\.4\.2-win32-x64\.zip") "Wrong explicit URL: $($r2.Output)"

    $r3 = Invoke-Installer @("-Version", "latest", "-ReleaseBaseUrl", "https://github.com/lakeport/lakeport/releases/download", "-InstallRoot", $prefix, "-DryRun", "-NoModifyPath")
    Assert-True ($r3.ExitCode -eq 0) "dry-run legacy base failed: $($r3.Output)"
    Assert-True ($r3.Output -match "https://github\.com/lakeport/lakeport/releases/latest/download/lakeport-win32-x64\.zip") "Legacy base not normalized: $($r3.Output)"
  }

  # 3. Fresh install, upgrade v1->v2, and explicit -Rollback restoring exact hashes
  Run-Test "fresh_upgrade_and_rollback" {
    $relRoot = Join-Path $ScratchBase "releases"
    $v1 = New-ValidRelease -ReleaseDir (Join-Path $relRoot "v1.0.0") -Version "v1.0.0" -ExeSource $peV1 -LibBytes ([Text.Encoding]::UTF8.GetBytes("WIN-LIB-v1`n"))
    $v2 = New-ValidRelease -ReleaseDir (Join-Path $relRoot "v2.0.0") -Version "v2.0.0" -ExeSource $peV2 -LibBytes ([Text.Encoding]::UTF8.GetBytes("WIN-LIB-v2`n"))
    $prefix = Join-Path $ScratchBase "prefix-main"
    $fileBase = ([System.Uri]::new($relRoot)).AbsoluteUri

    $r1 = Invoke-Installer @("-Version", "v1.0.0", "-InstallRoot", $prefix, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")
    Assert-True ($r1.ExitCode -eq 0) "v1 install failed: $($r1.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $v1.CliSha) "v1 CLI hash mismatch"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $v1.LibSha) "v1 lib hash mismatch"
    Assert-True ($r1.Output -match "Authenticode/publisher signature not verified") "Missing honest trust notice"
    Assert-NoOrphans $prefix

    $r2 = Invoke-Installer @("-Version", "v2.0.0", "-InstallRoot", $prefix, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")
    Assert-True ($r2.ExitCode -eq 0) "v2 upgrade failed: $($r2.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $v2.CliSha) "v2 CLI hash mismatch"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $v2.LibSha) "v2 lib hash mismatch"
    Assert-NoOrphans $prefix

    $rb = Invoke-Installer @("-Rollback", "-InstallRoot", $prefix, "-NoModifyPath")
    Assert-True ($rb.ExitCode -eq 0) "rollback failed: $($rb.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $v1.CliSha) "rollback CLI hash mismatch"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $v1.LibSha) "rollback lib hash mismatch"
    Assert-NoOrphans $prefix
  }

  # 4. Missing CLI (parent reproducer on Windows), missing lib/, bad PE, failed smoke, tampered hash, truncated zip
  Run-Test "negative_inventory_integrity_and_smoke" {
    $prefix = Join-Path $ScratchBase "prefix-legacy"
    New-Item -ItemType Directory -Path (Join-Path $prefix "bin") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $prefix "lib") -Force | Out-Null
    Copy-Item -LiteralPath $peV1 -Destination (Join-Path $prefix "bin\lakeport.exe") -Force
    [System.IO.File]::WriteAllBytes((Join-Path $prefix "lib\libfixture.dll"), [Text.Encoding]::UTF8.GetBytes("OLD-WIN-LIB`n"))
    $oldCli = Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")
    $oldLib = Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")

    # 4a. Missing bin/lakeport.exe (only new lib/libfixture.dll)
    $relMissingCli = Join-Path $ScratchBase "rel-missing-cli\vtest"
    $z1 = Join-Path $relMissingCli "lakeport-vtest-win32-x64.zip"
    $s1 = New-ZipFromSpec -ZipPath $z1 -Entries @(
      @{ Name = "lib/"; Bytes = $null },
      @{ Name = "lib/libfixture.dll"; Bytes = [Text.Encoding]::UTF8.GetBytes("NEW-ONLY-LIB`n") }
    )
    Set-Content -LiteralPath (Join-Path $relMissingCli "SHA256SUMS.txt") -Value "$s1  lakeport-vtest-win32-x64.zip" -Encoding UTF8
    $r1 = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relMissingCli))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r1.ExitCode -ne 0) "Missing CLI should fail"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $oldCli) "CLI mutated on missing CLI"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $oldLib) "Lib mutated on missing CLI"

    # 4b. Non-PE garbage binary rejected before execution
    $relBadPe = Join-Path $ScratchBase "rel-bad-pe\vtest"
    $z2 = Join-Path $relBadPe "lakeport-vtest-win32-x64.zip"
    $s2 = New-ZipFromSpec -ZipPath $z2 -Entries @(
      @{ Name = "bin/"; Bytes = $null },
      @{ Name = "bin/lakeport.exe"; Bytes = [Text.Encoding]::UTF8.GetBytes("NOT-A-PE-BINARY-AT-ALL-PADDING-PADDING-PADDING-PADDING-PADDING-PADDING") },
      @{ Name = "lib/"; Bytes = $null },
      @{ Name = "lib/libfixture.dll"; Bytes = [Text.Encoding]::UTF8.GetBytes("L`n") }
    )
    Set-Content -LiteralPath (Join-Path $relBadPe "SHA256SUMS.txt") -Value "$s2  lakeport-vtest-win32-x64.zip" -Encoding UTF8
    $r2 = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relBadPe))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r2.ExitCode -ne 0) "Non-PE should fail"
    Assert-True ($r2.Output -match "not a Windows PE") "Expected PE error: $($r2.Output)"

    # 4c. Failed candidate smoke test (where.exe --version exits non-zero)
    $relSmoke = Join-Path $ScratchBase "rel-smoke-fail\vtest"
    $null = New-ValidRelease -ReleaseDir $relSmoke -Version "vtest" -ExeSource $peBadSmoke -LibBytes ([Text.Encoding]::UTF8.GetBytes("NEW-SMOKE-LIB`n"))
    $r3 = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relSmoke))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r3.ExitCode -ne 0) "Failed smoke should fail"
    Assert-True ($r3.Output -match "smoke test failed") "Expected smoke error: $($r3.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $oldCli) "CLI mutated on smoke failure"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $oldLib) "Lib mutated on smoke failure"

    # 4d. Tampered hash
    Set-Content -LiteralPath (Join-Path $relSmoke "SHA256SUMS.txt") -Value ("f" * 64 + "  lakeport-vtest-win32-x64.zip") -Encoding UTF8
    $r4 = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relSmoke))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r4.ExitCode -ne 0) "Tampered hash should fail"
    Assert-True ($r4.Output -match "SHA-256 verification FAILED") "Expected hash error: $($r4.Output)"

    # 4e. Truncated zip with valid hash
    $relTrunc = Join-Path $ScratchBase "rel-trunc\vtest"
    New-Item -ItemType Directory -Path $relTrunc -Force | Out-Null
    $zTrunc = Join-Path $relTrunc "lakeport-vtest-win32-x64.zip"
    [System.IO.File]::WriteAllBytes($zTrunc, [byte[]](0x50, 0x4B, 0x03, 0x04, 0x00, 0x00))
    $sTrunc = Get-Sha256 $zTrunc
    Set-Content -LiteralPath (Join-Path $relTrunc "SHA256SUMS.txt") -Value "$sTrunc  lakeport-vtest-win32-x64.zip" -Encoding UTF8
    $r5 = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relTrunc))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r5.ExitCode -ne 0) "Truncated zip should fail"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $oldCli) "CLI mutated on truncated zip"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $oldLib) "Lib mutated on truncated zip"
  }

  # 5. Zip Slip, Unix symlink entry, and case-colliding duplicate entries rejected
  Run-Test "zip_escape_symlink_and_duplicates" {
    $prefix = Join-Path $ScratchBase "prefix-zipsec"
    $escapeCanary = Join-Path $ScratchBase "ZIP_ESCAPE_CANARY.txt"
    $exeBytes = [System.IO.File]::ReadAllBytes($peV1)
    $libBytes = [Text.Encoding]::UTF8.GetBytes("L`n")

    $cases = @(
      @{
        Name = "traversal"
        Entries = @(
          @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
          @{ Name = "lib/libfixture.dll"; Bytes = $libBytes },
          @{ Name = "bin/../../ZIP_ESCAPE_CANARY.txt"; Bytes = [Text.Encoding]::UTF8.GetBytes("pwn") }
        )
        Pattern = "traversal"
      },
      @{
        Name = "unix-symlink"
        Entries = @(
          @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
          @{ Name = "lib/libfixture.dll"; Bytes = $libBytes },
          @{ Name = "lib/evil-sym"; Bytes = [Text.Encoding]::UTF8.GetBytes($escapeCanary); ExternalAttributes = (0xA1FF -shl 16) }
        )
        Pattern = "symlink"
      },
      @{
        Name = "case-duplicate"
        Entries = @(
          @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
          @{ Name = "BIN/LAKEPORT.EXE"; Bytes = $exeBytes },
          @{ Name = "lib/libfixture.dll"; Bytes = $libBytes }
        )
        Pattern = "duplicate"
      }
    )

    foreach ($c in $cases) {
      $rel = Join-Path $ScratchBase ("rel-" + $c.Name + "\vtest")
      $z = Join-Path $rel "lakeport-vtest-win32-x64.zip"
      $s = New-ZipFromSpec -ZipPath $z -Entries $c.Entries
      Set-Content -LiteralPath (Join-Path $rel "SHA256SUMS.txt") -Value "$s  lakeport-vtest-win32-x64.zip" -Encoding UTF8
      $r = Invoke-Installer @("-Version", "vtest", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $rel))).AbsoluteUri, "-NoModifyPath")
      Assert-True ($r.ExitCode -ne 0) "$($c.Name) should fail"
      Assert-True ($r.Output -match $c.Pattern) "$($c.Name) expected '$($c.Pattern)' in: $($r.Output)"
      Assert-True (-not (Test-Path -LiteralPath $escapeCanary)) "$($c.Name) escaped!"
    }
  }

  # 6. Exclusive lock contention
  Run-Test "concurrent_lock_contention" {
    $prefix = Join-Path $ScratchBase "prefix-lock"
    New-Item -ItemType Directory -Path $prefix -Force | Out-Null
    $rel = Join-Path $ScratchBase "rel-lock\v1"
    $null = New-ValidRelease -ReleaseDir $rel -Version "v1" -ExeSource $peV1 -LibBytes ([Text.Encoding]::UTF8.GetBytes("L`n"))

    $lockFile = Join-Path $prefix ".install.lock"
    $holder = [System.IO.File]::Open($lockFile, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    try {
      $r = Invoke-Installer @("-Version", "v1", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $rel))).AbsoluteUri, "-NoModifyPath")
      Assert-True ($r.ExitCode -ne 0) "Lock contention should fail"
      Assert-True ($r.Output -match "another installation is in progress") "Expected lock error: $($r.Output)"
    } finally {
      $holder.Dispose()
    }
  }

  # 7. Legacy real-directory upgrade -> rollback (exact hashes) & crash-journal recovery
  Run-Test "legacy_upgrade_rollback_and_crash_recovery" {
    $relRoot = Join-Path $ScratchBase "releases-leg"
    $v2 = New-ValidRelease -ReleaseDir (Join-Path $relRoot "v2.0.0") -Version "v2.0.0" -ExeSource $peV2 -LibBytes ([Text.Encoding]::UTF8.GetBytes("WIN-LIB-v2-MIG`n"))
    $fileBase = ([System.Uri]::new($relRoot)).AbsoluteUri

    $prefix = Join-Path $ScratchBase "prefix-leg-mig"
    New-Item -ItemType Directory -Path (Join-Path $prefix "bin") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $prefix "lib") -Force | Out-Null
    Copy-Item -LiteralPath $peV1 -Destination (Join-Path $prefix "bin\lakeport.exe") -Force
    [System.IO.File]::WriteAllBytes((Join-Path $prefix "lib\libfixture.dll"), [Text.Encoding]::UTF8.GetBytes("LEGACY-WIN-LIB-v0`n"))
    $origCli = Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")
    $origLib = Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")

    # Simulate an interrupted prior legacy migration (.tx-journal.json + moved backupBin + orphan genDir)
    $bakBin = Join-Path $prefix ".legacy-backup.bin.99999"
    Move-Item -LiteralPath (Join-Path $prefix "bin") -Destination $bakBin -Force
    $orphanGen = Join-Path $prefix "releases\v2-orphan"
    New-Item -ItemType Directory -Path $orphanGen -Force | Out-Null
    @{
      mode       = "legacy-migration"
      backupBin  = $bakBin
      backupLib  = $null
      genDir     = $orphanGen
      legacySnap = $null
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $prefix ".tx-journal.json") -Encoding UTF8

    # Next install recovers legacy bin first, snapshots it, then activates v2
    $r = Invoke-Installer @("-Version", "v2.0.0", "-InstallRoot", $prefix, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")
    Assert-True ($r.ExitCode -eq 0) "Legacy crash-recovery + upgrade failed: $($r.Output)"
    Assert-True ($r.Output -match "recovering interrupted prior transaction") "Missing recovery warning: $($r.Output)"
    Assert-True (-not (Test-Path -LiteralPath $orphanGen)) "Orphan gen not cleaned"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $v2.CliSha) "Upgraded CLI hash mismatch"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $v2.LibSha) "Upgraded lib hash mismatch"
    Assert-NoOrphans $prefix

    # Rollback restores exact recovered legacy v0 hashes
    $rb = Invoke-Installer @("-Rollback", "-InstallRoot", $prefix, "-NoModifyPath")
    Assert-True ($rb.ExitCode -eq 0) "Legacy rollback failed: $($rb.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $origCli) "Legacy rollback CLI hash mismatch"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $origLib) "Legacy rollback lib hash mismatch"
    Assert-NoOrphans $prefix
  }

  # 8. Missing lib/ directory & missing MANIFEST.sha256 declared library
  Run-Test "missing_lib_dir_and_manifest_inventory" {
    $prefix = Join-Path $ScratchBase "prefix-inv"
    New-Item -ItemType Directory -Path (Join-Path $prefix "bin") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $prefix "lib") -Force | Out-Null
    Copy-Item -LiteralPath $peV1 -Destination (Join-Path $prefix "bin\lakeport.exe") -Force
    [System.IO.File]::WriteAllBytes((Join-Path $prefix "lib\libfixture.dll"), [Text.Encoding]::UTF8.GetBytes("ORIG-LIB`n"))
    $origCli = Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")
    $origLib = Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")

    $exeBytes = [System.IO.File]::ReadAllBytes($peV2)
    $relNoLib = Join-Path $ScratchBase "rel-no-lib\v2"
    $zNoLib = Join-Path $relNoLib "lakeport-v2-win32-x64.zip"
    $sNoLib = New-ZipFromSpec -ZipPath $zNoLib -Entries @(
      @{ Name = "bin/"; Bytes = $null },
      @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes }
    )
    Set-Content -LiteralPath (Join-Path $relNoLib "SHA256SUMS.txt") -Value "$sNoLib  lakeport-v2-win32-x64.zip" -Encoding UTF8
    # A statically linked CLI zip (bin/ only, no lib/) is a valid release layout since the win32-x64
    # hermetic pipeline links zlib statically (ab9a6865). Install it into a separate prefix.
    $prefixNoLib = Join-Path $ScratchBase "prefix-nolib"
    $r1 = Invoke-Installer @("-Version", "v2", "-InstallRoot", $prefixNoLib, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relNoLib))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r1.ExitCode -eq 0) "Static CLI zip without lib/ should install: $($r1.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefixNoLib "bin\lakeport.exe")) -eq (Get-Sha256 $peV2)) "Static CLI install hash mismatch"

    $relMan = Join-Path $ScratchBase "rel-manifest-missing\v2"
    $zMan = Join-Path $relMan "lakeport-v2-win32-x64.zip"
    $manText = ((Get-Sha256 $peV2) + "  bin/lakeport.exe`n" + ("a" * 64) + "  lib/librequired-missing.dll`n")
    $sMan = New-ZipFromSpec -ZipPath $zMan -Entries @(
      @{ Name = "bin/"; Bytes = $null },
      @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
      @{ Name = "lib/"; Bytes = $null },
      @{ Name = "lib/libfixture.dll"; Bytes = [Text.Encoding]::UTF8.GetBytes("L`n") },
      @{ Name = "MANIFEST.sha256"; Bytes = [Text.Encoding]::UTF8.GetBytes($manText) }
    )
    Set-Content -LiteralPath (Join-Path $relMan "SHA256SUMS.txt") -Value "$sMan  lakeport-v2-win32-x64.zip" -Encoding UTF8
    $r2 = Invoke-Installer @("-Version", "v2", "-InstallRoot", $prefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relMan))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($r2.ExitCode -ne 0) "Missing MANIFEST.sha256 library should fail"
    Assert-True ($r2.Output -match "lib/librequired-missing\.dll") "Expected missing manifest lib error: $($r2.Output)"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $origCli) "CLI mutated"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $origLib) "Lib mutated"
  }

  # 9. Empty lib/ directory accepted for self-contained PE + Windows ReparsePoint ZIP bit (0x0400) rejected
  Run-Test "empty_lib_and_win_reparse_zip_attr" {
    $exeBytes = [System.IO.File]::ReadAllBytes($peV1)
    $relEmpty = Join-Path $ScratchBase "rel-empty-lib\v1"
    $zEmpty = Join-Path $relEmpty "lakeport-v1-win32-x64.zip"
    $sEmpty = New-ZipFromSpec -ZipPath $zEmpty -Entries @(
      @{ Name = "bin/"; Bytes = $null },
      @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
      @{ Name = "lib/"; Bytes = $null }
    )
    Set-Content -LiteralPath (Join-Path $relEmpty "SHA256SUMS.txt") -Value "$sEmpty  lakeport-v1-win32-x64.zip" -Encoding UTF8
    $emptyPrefix = Join-Path $ScratchBase "prefix-empty-lib"
    $rOk = Invoke-Installer @("-Version", "v1", "-InstallRoot", $emptyPrefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relEmpty))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($rOk.ExitCode -eq 0) "Empty lib/ with self-contained PE should succeed: $($rOk.Output)"
    Assert-True ((Get-Sha256 (Join-Path $emptyPrefix "bin\lakeport.exe")) -eq (Get-Sha256 $peV1)) "Empty-lib CLI hash mismatch"
    Assert-NoOrphans $emptyPrefix

    $relReparse = Join-Path $ScratchBase "rel-win-reparse\v1"
    $zReparse = Join-Path $relReparse "lakeport-v1-win32-x64.zip"
    $sReparse = New-ZipFromSpec -ZipPath $zReparse -Entries @(
      @{ Name = "bin/"; Bytes = $null },
      @{ Name = "bin/lakeport.exe"; Bytes = $exeBytes },
      @{ Name = "lib/"; Bytes = $null },
      @{ Name = "lib/evil-reparse"; Bytes = [Text.Encoding]::UTF8.GetBytes("x"); ExternalAttributes = 0x0400 }
    )
    Set-Content -LiteralPath (Join-Path $relReparse "SHA256SUMS.txt") -Value "$sReparse  lakeport-v1-win32-x64.zip" -Encoding UTF8
    $rBad = Invoke-Installer @("-Version", "v1", "-InstallRoot", $emptyPrefix, "-ReleaseBaseUrl", ([System.Uri]::new((Split-Path -Parent $relReparse))).AbsoluteUri, "-NoModifyPath")
    Assert-True ($rBad.ExitCode -ne 0) "Windows reparse point ZIP entry should fail"
    Assert-True ($rBad.Output -match "reparse point") "Expected reparse point error: $($rBad.Output)"
  }

  # 10. Interrupted steady-swap preserves oldPrevTarget + custom InstallDir journal recovery & foreign file preservation
  Run-Test "steady_old_prev_and_custom_dir_recovery" {
    $relRoot = Join-Path $ScratchBase "releases-rec10"
    $v1 = New-ValidRelease -ReleaseDir (Join-Path $relRoot "v1.0.0") -Version "v1.0.0" -ExeSource $peV1 -LibBytes ([Text.Encoding]::UTF8.GetBytes("REC-v1`n"))
    $v2 = New-ValidRelease -ReleaseDir (Join-Path $relRoot "v2.0.0") -Version "v2.0.0" -ExeSource $peV2 -LibBytes ([Text.Encoding]::UTF8.GetBytes("REC-v2`n"))
    $fileBase = ([System.Uri]::new($relRoot)).AbsoluteUri

    $prefix = Join-Path $ScratchBase "prefix-steady-rec"
    Assert-True ((Invoke-Installer @("-Version", "v1.0.0", "-InstallRoot", $prefix, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")).ExitCode -eq 0) "v1 install failed"
    Assert-True ((Invoke-Installer @("-Version", "v2.0.0", "-InstallRoot", $prefix, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")).ExitCode -eq 0) "v2 upgrade failed"

    $curItem = Get-Item -LiteralPath (Join-Path $prefix "current") -Force
    $prevItem = Get-Item -LiteralPath (Join-Path $prefix "previous") -Force
    $v2Gen = if ($curItem.Target -is [System.Array]) { [string]$curItem.Target[0] } else { [string]$curItem.Target }
    $v1Gen = if ($prevItem.Target -is [System.Array]) { [string]$prevItem.Target[0] } else { [string]$prevItem.Target }

    # Simulate crash AFTER current flipped to v3-orphan AND previous overwritten to v2Gen
    $v3Orphan = Join-Path $prefix "releases\v3-orphan"
    New-Item -ItemType Directory -Path (Join-Path $v3Orphan "bin") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $v3Orphan "lib") -Force | Out-Null
    [System.IO.Directory]::Delete((Join-Path $prefix "current"), $false)
    New-Item -ItemType Junction -Path (Join-Path $prefix "current") -Target $v3Orphan | Out-Null
    [System.IO.Directory]::Delete((Join-Path $prefix "previous"), $false)
    New-Item -ItemType Junction -Path (Join-Path $prefix "previous") -Target $v2Gen | Out-Null
    @{
      mode          = "steady-swap"
      genDir        = $v3Orphan
      prevTarget    = $v2Gen
      oldPrevTarget = $v1Gen
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $prefix ".tx-journal.json") -Encoding UTF8

    # -Rollback recovers journal first (restoring current->v2, previous->v1, deleting v3-orphan), then rolls back to v1!
    $rb = Invoke-Installer @("-Rollback", "-InstallRoot", $prefix, "-NoModifyPath")
    Assert-True ($rb.ExitCode -eq 0) "Steady-swap crash recovery + rollback failed: $($rb.Output)"
    Assert-True ($rb.Output -match "recovering interrupted prior transaction") "Missing recovery warning"
    Assert-True (-not (Test-Path -LiteralPath $v3Orphan)) "Orphan v3 gen not removed"
    Assert-True ((Get-Sha256 (Join-Path $prefix "bin\lakeport.exe")) -eq $v1.CliSha) "Rollback CLI hash should be v1"
    Assert-True ((Get-Sha256 (Join-Path $prefix "lib\libfixture.dll")) -eq $v1.LibSha) "Rollback lib hash should be v1"
    Assert-NoOrphans $prefix

    # Custom InstallDir with foreign file + simulated custom-dir journal crash recovery
    $custRoot = Join-Path $ScratchBase "prefix-cust-root"
    $custBin = Join-Path $ScratchBase "shared-custom-bin"
    New-Item -ItemType Directory -Path $custBin -Force | Out-Null
    $foreign = Join-Path $custBin "foreign-tool.txt"
    Set-Content -LiteralPath $foreign -Value "keep-me-intact" -Encoding UTF8
    $foreignSha = Get-Sha256 $foreign

    $rc1 = Invoke-Installer @("-Version", "v1.0.0", "-InstallRoot", $custRoot, "-InstallDir", $custBin, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")
    Assert-True ($rc1.ExitCode -eq 0) "Custom-dir v1 failed: $($rc1.Output)"
    Assert-True ((Get-Sha256 $foreign) -eq $foreignSha) "Foreign file touched"

    $cCurItem = Get-Item -LiteralPath (Join-Path $custRoot "current") -Force
    $cV1Gen = if ($cCurItem.Target -is [System.Array]) { [string]$cCurItem.Target[0] } else { [string]$cCurItem.Target }
    $cOrphan = Join-Path $custRoot "releases\v2-custom-orphan"
    New-Item -ItemType Directory -Path $cOrphan -Force | Out-Null
    $bakExe = Join-Path $custBin ".lakeport.exe.bak.99999"
    Move-Item -LiteralPath (Join-Path $custBin "lakeport.exe") -Destination $bakExe -Force
    Copy-Item -LiteralPath $peV2 -Destination (Join-Path $custBin "lakeport-init.exe") -Force
    @{
      mode          = "custom-dir"
      installDir    = $custBin
      genDir        = $cOrphan
      prevTarget    = $cV1Gen
      oldPrevTarget = $null
      bakExe        = $bakExe
      bakInit       = $null
      hadInit       = $false
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $custRoot ".tx-journal.json") -Encoding UTF8

    $rc2 = Invoke-Installer @("-Version", "v2.0.0", "-InstallRoot", $custRoot, "-InstallDir", $custBin, "-ReleaseBaseUrl", $fileBase, "-NoModifyPath")
    Assert-True ($rc2.ExitCode -eq 0) "Custom-dir crash recovery + upgrade failed: $($rc2.Output)"
    Assert-True ($rc2.Output -match "recovering interrupted prior transaction") "Missing custom-dir recovery warning"
    Assert-True (-not (Test-Path -LiteralPath $cOrphan)) "Custom-dir orphan gen not removed"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $custBin "lakeport-init.exe"))) "Stale lakeport-init.exe not cleaned during custom-dir recovery"
    Assert-True ((Get-Sha256 $foreign) -eq $foreignSha) "Foreign file mutated during custom-dir recovery"
    Assert-True ((Get-Sha256 (Join-Path $custBin "lakeport.exe")) -eq $v2.CliSha) "Custom-dir v2 CLI mismatch"
    Assert-NoOrphans $custRoot
  }

  Write-Host ""
  Write-Host "ALL $passed PowerShell installer tests PASSED."
} finally {
  if (Test-Path -LiteralPath $ScratchBase) {
    Remove-Item -LiteralPath $ScratchBase -Recurse -Force -ErrorAction SilentlyContinue
  }
}
