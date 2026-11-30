#Requires -Version 5.1
<#
.SYNOPSIS
  Lakeport transactional installer for Windows x64 (PowerShell 5.1+ and PowerShell 7+).
.DESCRIPTION
  Downloads and verifies Lakeport CLI release archives (SHA-256 download integrity),
  validates archive safety, complete bin/lib inventory, PE x64 format, and candidate
  smoke execution BEFORE modifying any installed generation, then promotes using
  versioned generation directories under <InstallRoot>\releases\<gen-id> with lock
  protection, transaction journal recovery, and explicit -Rollback support.

  Trust & atomicity note:
  - SHA256SUMS.txt fetched from the same release authority verifies archive byte
    integrity only; Authenticode / independent publisher signature verification is
    not performed by this script.
  - NTFS does not provide a single-syscall atomic replacement of directory junctions;
    activation uses staged immutable generations, a transaction journal, and automatic
    rollback/recovery on failure or interruption.
.EXAMPLE
  irm https://lakeport.dev/install.ps1 | iex
  .\install.ps1 -Version v1.0.0 -Setup
  .\install.ps1 -Rollback -InstallRoot "$env:LOCALAPPDATA\lakeport"
#>
[CmdletBinding()]
param(
  [string]$Version = $(if ($env:LAKEPORT_VERSION) { $env:LAKEPORT_VERSION } else { "latest" }),
  [string]$Archive = "",
  [string]$InstallRoot = $(if ($env:LAKEPORT_INSTALL_ROOT) { $env:LAKEPORT_INSTALL_ROOT } else { Join-Path $env:LOCALAPPDATA "lakeport" }),
  [string]$InstallDir = $(if ($env:LAKEPORT_INSTALL_DIR) { $env:LAKEPORT_INSTALL_DIR } else { "" }),
  [string]$ReleaseBaseUrl = $(if ($env:LAKEPORT_RELEASE_BASE_URL) { $env:LAKEPORT_RELEASE_BASE_URL } else { "https://github.com/lakeport/lakeport/releases" }),
  [switch]$NoModifyPath,
  [switch]$Setup,
  [string[]]$SetupArgs = @("--web"),
  [switch]$Rollback,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ($PSVersionTable.PSVersion.Major -lt 6) {
  try {
    [System.Net.ServicePointManager]::SecurityProtocol = `
      [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
  } catch {
    # Ignore if OS default already enforces TLS 1.2+
  }
}

function Test-ValidSha256 {
  param([string]$Value)
  if (-not $Value) { return $false }
  if ($Value -notmatch '^[0-9a-fA-F]{64}$') { return $false }
  if ($Value -eq ("0" * 64)) { return $false }
  return $true
}

function Assert-ValidVersion {
  param([string]$Ver)
  if ([string]::IsNullOrWhiteSpace($Ver)) {
    throw "Lakeport install: version cannot be empty"
  }
  if ($Ver -eq "latest") { return }
  if ($Ver.Contains("/") -or $Ver.Contains("\") -or $Ver.Contains("..") -or ($Ver -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$')) {
    throw "Lakeport install: invalid version '$Ver'"
  }
}

function Get-LakeportTarget {
  $arch = ""
  try {
    $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
  } catch {
    $arch = ""
  }
  if ($arch -eq "x64" -or $env:PROCESSOR_ARCHITECTURE -eq "AMD64") {
    return "win32-x64"
  }
  throw "Lakeport install: unsupported Windows architecture '$arch'. Prebuilt Windows binaries currently target win32-x64."
}

function Resolve-ReleaseUrls {
  param(
    [string]$Target,
    [string]$Ver,
    [string]$RawBase
  )

  $archiveName = if ($Ver -eq "latest") { "lakeport-$Target.zip" } else { "lakeport-$Ver-$Target.zip" }
  $trimmed = $RawBase.TrimEnd("/", "\")
  $localDir = $null
  $isFileUri = $false

  if ($trimmed.StartsWith("file://", [System.StringComparison]::OrdinalIgnoreCase)) {
    $isFileUri = $true
    $localDir = [System.Uri]::new($trimmed).LocalPath.TrimEnd("\", "/")
  } elseif ($trimmed -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*://') {
    if (Test-Path -LiteralPath $trimmed -PathType Container) {
      $localDir = (Resolve-Path -LiteralPath $trimmed).Path.TrimEnd("\", "/")
    }
  }

  if ($null -ne $localDir) {
    $candidates = if ($Ver -eq "latest") {
      @(
        (Join-Path (Join-Path $localDir "latest") "download"),
        (Join-Path $localDir "latest"),
        $localDir
      )
    } else {
      @(
        (Join-Path (Join-Path $localDir "download") $Ver),
        (Join-Path $localDir $Ver),
        $localDir
      )
    }
    $resolvedDir = $candidates[1]
    foreach ($cand in $candidates) {
      if (Test-Path -LiteralPath (Join-Path $cand $archiveName) -PathType Leaf) {
        $resolvedDir = $cand
        break
      }
    }
    if ($isFileUri) {
      $baseUrl = ([System.Uri]::new($resolvedDir)).AbsoluteUri.TrimEnd("/")
      return @{
        ArchiveName  = $archiveName
        BaseUrl      = $baseUrl
        ArchiveUrl   = "$baseUrl/$archiveName"
        ChecksumsUrl = "$baseUrl/SHA256SUMS.txt"
      }
    }
    return @{
      ArchiveName  = $archiveName
      BaseUrl      = $resolvedDir
      ArchiveUrl   = (Join-Path $resolvedDir $archiveName)
      ChecksumsUrl = (Join-Path $resolvedDir "SHA256SUMS.txt")
    }
  }

  if ($trimmed -notmatch '^https?://') {
    throw "Lakeport install: unsupported release base URL '$RawBase' (expected https://, http://, file://, or local directory)"
  }

  if ($trimmed.EndsWith("/releases", [System.StringComparison]::OrdinalIgnoreCase)) {
    $baseUrl = if ($Ver -eq "latest") { "$trimmed/latest/download" } else { "$trimmed/download/$Ver" }
  } elseif ($trimmed.EndsWith("/releases/download", [System.StringComparison]::OrdinalIgnoreCase)) {
    $baseUrl = if ($Ver -eq "latest") {
      $trimmed.Substring(0, $trimmed.Length - "/download".Length) + "/latest/download"
    } else {
      "$trimmed/$Ver"
    }
  } else {
    $baseUrl = if ($Ver -eq "latest") { "$trimmed/latest" } else { "$trimmed/$Ver" }
  }

  return @{
    ArchiveName  = $archiveName
    BaseUrl      = $baseUrl
    ArchiveUrl   = "$baseUrl/$archiveName"
    ChecksumsUrl = "$baseUrl/SHA256SUMS.txt"
  }
}

function Fetch-Asset {
  param([string]$Url, [string]$Destination)
  if ($Url.StartsWith("file://", [System.StringComparison]::OrdinalIgnoreCase)) {
    $localPath = [System.Uri]::new($Url).LocalPath
    if (-not (Test-Path -LiteralPath $localPath -PathType Leaf)) {
      throw "Lakeport install: local file not found: $localPath"
    }
    Copy-Item -LiteralPath $localPath -Destination $Destination -Force
  } elseif ($Url -match '^https?://') {
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -MaximumRedirection 5
  } elseif (Test-Path -LiteralPath $Url -PathType Leaf) {
    Copy-Item -LiteralPath $Url -Destination $Destination -Force
  } else {
    throw "Lakeport install: source asset not found or unsupported URL scheme: $Url"
  }

  if (-not (Test-Path -LiteralPath $Destination -PathType Leaf) -or (Get-Item -LiteralPath $Destination).Length -eq 0) {
    throw "Lakeport install: downloaded asset is empty: $Url"
  }
}

function Get-ExpectedSha256 {
  param([string]$ChecksumsPath, [string]$ArchiveName)
  $matchesFound = New-Object System.Collections.Generic.List[string]
  foreach ($line in (Get-Content -LiteralPath $ChecksumsPath)) {
    $trimmed = $line.Trim()
    if (-not $trimmed -or $trimmed.StartsWith("#")) { continue }
    if ($trimmed -match '^([0-9a-fA-F]{64})\s+\*?(.+?)$') {
      $hash = $Matches[1].ToLowerInvariant()
      $rawPath = $Matches[2].Trim()
      $normPath = $rawPath.Replace("\", "/")
      if ($normPath.StartsWith("./")) { $normPath = $normPath.Substring(2) }
      $entryBase = [System.IO.Path]::GetFileName($normPath)
      if ($normPath -eq $ArchiveName -or $entryBase -eq $ArchiveName) {
        $matchesFound.Add($hash)
      }
    }
  }

  if ($matchesFound.Count -eq 0) {
    throw "Lakeport install: missing SHA-256 entry for $ArchiveName in SHA256SUMS.txt"
  }
  $unique = @($matchesFound | Select-Object -Unique)
  if ($unique.Count -ne 1) {
    throw "Lakeport install: conflicting duplicate SHA-256 entries for $ArchiveName in SHA256SUMS.txt"
  }
  $expected = $unique[0]
  if (-not (Test-ValidSha256 $expected)) {
    throw "Lakeport install: invalid SHA-256 entry '$expected' for $ArchiveName in SHA256SUMS.txt"
  }
  return $expected
}

function Expand-VerifiedZip {
  param([string]$ArchivePath, [string]$ExtractDir)
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  New-Item -ItemType Directory -Path $ExtractDir -Force | Out-Null
  $fullExtractRoot = [System.IO.Path]::GetFullPath($ExtractDir)
  if (-not $fullExtractRoot.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
    $fullExtractRoot = $fullExtractRoot + [System.IO.Path]::DirectorySeparatorChar
  }

  $zip = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
  try {
    if ($zip.Entries.Count -eq 0) {
      throw "Lakeport install: zip archive is empty"
    }

    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    # Pass 1: validate every entry BEFORE extracting any byte to disk
    foreach ($entry in $zip.Entries) {
      $rawName = $entry.FullName
      if ([string]::IsNullOrEmpty($rawName)) {
        throw "Lakeport install: zip archive contains an empty entry name"
      }
      if ($rawName -match '[\x00-\x1F\x7F]') {
        throw "Lakeport install: unsafe control character in zip entry rejected"
      }
      $norm = $rawName.Replace("\", "/")
      if ($norm.StartsWith("/") -or $norm.StartsWith("//") -or ($norm -match '^[A-Za-z]:')) {
        throw "Lakeport install: unsafe zip path rejected: $rawName"
      }
      if ($norm.Contains("//") -or $norm.Contains("/./") -or $norm.EndsWith("/.")) {
        throw "Lakeport install: unsafe zip path rejected: $rawName"
      }

      # Reject Unix symlink / special file types and Windows ReparsePoint bit in ZIP ExternalAttributes
      $unixType = ($entry.ExternalAttributes -shr 16) -band 0xF000
      if ($unixType -ne 0 -and $unixType -ne 0x8000 -and $unixType -ne 0x4000) {
        throw ("Lakeport install: unsafe zip symlink or special file entry rejected (mode=0x{0:X4}): {1}" -f $unixType, $rawName)
      }
      if (($entry.ExternalAttributes -band 0x0400) -ne 0) {
        throw ("Lakeport install: unsafe zip Windows reparse point entry rejected (attr=0x{0:X8}): {1}" -f $entry.ExternalAttributes, $rawName)
      }

      while ($norm.StartsWith("./")) { $norm = $norm.Substring(2) }
      $trimmedNorm = $norm.TrimEnd("/")
      if ([string]::IsNullOrEmpty($trimmedNorm) -or $trimmedNorm -eq ".") {
        continue
      }

      $segments = $trimmedNorm.Split("/")
      foreach ($seg in $segments) {
        if ($seg -eq ".." -or $seg -eq "." -or [string]::IsNullOrEmpty($seg)) {
          throw "Lakeport install: unsafe zip traversal entry rejected: $rawName"
        }
      }

      $allowed = (
        $trimmedNorm -eq "bin" -or $trimmedNorm.StartsWith("bin/", [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedNorm -eq "lib" -or $trimmedNorm.StartsWith("lib/", [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedNorm -eq "share" -or $trimmedNorm.StartsWith("share/", [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmedNorm -eq "checksums.json" -or $trimmedNorm -eq "manifest.json" -or
        $trimmedNorm -eq "MANIFEST.sha256" -or $trimmedNorm -eq "LICENSE" -or $trimmedNorm -eq "README.md"
      )
      if (-not $allowed) {
        throw "Lakeport install: unexpected zip entry outside bin/, lib/, and share/ rejected: $rawName"
      }

      if (-not $seen.Add($trimmedNorm)) {
        throw "Lakeport install: duplicate or case-colliding zip entry rejected: $rawName"
      }
    }

    # Pass 2: entry-by-entry canonical extraction strictly confined to $ExtractDir
    foreach ($entry in $zip.Entries) {
      $norm = $entry.FullName.Replace("\", "/")
      while ($norm.StartsWith("./")) { $norm = $norm.Substring(2) }
      $isDir = $norm.EndsWith("/")
      $rel = $norm.TrimEnd("/")
      if ([string]::IsNullOrEmpty($rel) -or $rel -eq ".") { continue }

      $destPath = [System.IO.Path]::GetFullPath((Join-Path $ExtractDir $rel))
      if (-not $destPath.StartsWith($fullExtractRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Lakeport install: zip entry resolves outside staging directory: $($entry.FullName)"
      }

      if ($isDir) {
        New-Item -ItemType Directory -Path $destPath -Force | Out-Null
      } else {
        $parent = Split-Path -Parent $destPath
        if ($parent) {
          New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        $inStream = $entry.Open()
        try {
          $outStream = [System.IO.File]::Open($destPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
          try {
            $inStream.CopyTo($outStream)
          } finally {
            $outStream.Dispose()
          }
        } finally {
          $inStream.Dispose()
        }
      }
    }
  } finally {
    $zip.Dispose()
  }
}

function Assert-PeX64Binary {
  param([string]$Path)
  $fs = [System.IO.File]::OpenRead($Path)
  try {
    if ($fs.Length -lt 64) {
      throw "Lakeport install: binary '$Path' is too small to be a valid Windows PE executable"
    }
    $dos = New-Object byte[] 64
    $readDos = $fs.Read($dos, 0, 64)
    if ($readDos -lt 64) {
      throw "Lakeport install: binary '$Path' is too small to be a valid Windows PE executable"
    }
    if ($dos[0] -ne 0x4D -or $dos[1] -ne 0x5A) {
      throw "Lakeport install: binary '$Path' is not a Windows PE executable (missing MZ header)"
    }
    $peOffset = [System.BitConverter]::ToInt32($dos, 60)
    if ($peOffset -lt 64 -or ([int64]$peOffset + 6) -gt $fs.Length) {
      throw "Lakeport install: binary '$Path' has invalid PE header offset"
    }
    [void]$fs.Seek([int64]$peOffset, [System.IO.SeekOrigin]::Begin)
    $peHdr = New-Object byte[] 6
    $readPe = $fs.Read($peHdr, 0, 6)
    if ($readPe -lt 6) {
      throw "Lakeport install: binary '$Path' is truncated before PE header"
    }
    if ($peHdr[0] -ne 0x50 -or $peHdr[1] -ne 0x45 -or $peHdr[2] -ne 0x00 -or $peHdr[3] -ne 0x00) {
      throw "Lakeport install: binary '$Path' is missing PE signature"
    }
    $machine = [System.BitConverter]::ToUInt16($peHdr, 4)
    if ($machine -ne 0x8664) {
      throw ("Lakeport install: binary '{0}' PE machine 0x{1:X4} does not match win32-x64 (expected 0x8664)" -f $Path, $machine)
    }
  } finally {
    $fs.Dispose()
  }
}

function Test-InArchiveManifests {
  param([string]$ExtractDir, [string]$Target, [string]$Ver)

  $manifestSha = Join-Path $ExtractDir "MANIFEST.sha256"
  if (Test-Path -LiteralPath $manifestSha -PathType Leaf) {
    $count = 0
    foreach ($line in (Get-Content -LiteralPath $manifestSha)) {
      $t = $line.Trim()
      if (-not $t -or $t.StartsWith("#")) { continue }
      if ($t -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+?)$') {
        throw "Lakeport install: invalid line in archive MANIFEST.sha256: $line"
      }
      $msha = $Matches[1].ToLowerInvariant()
      $mrel = $Matches[2].Trim().Replace("\", "/")
      if ($mrel.StartsWith("./")) { $mrel = $mrel.Substring(2) }
      if (-not (Test-ValidSha256 $msha)) {
        throw "Lakeport install: invalid SHA-256 in archive MANIFEST.sha256: $line"
      }
      if ($mrel.StartsWith("/") -or $mrel.Contains("..")) {
        throw "Lakeport install: unsafe path in archive MANIFEST.sha256: $mrel"
      }
      $full = Join-Path $ExtractDir $mrel
      if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw "Lakeport install: missing required artifact declared in MANIFEST.sha256: $mrel"
      }
      $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($actual -ne $msha) {
        throw "Lakeport install: SHA-256 mismatch for $mrel against archive MANIFEST.sha256"
      }
      $count++
    }
    if ($count -eq 0) {
      throw "Lakeport install: archive MANIFEST.sha256 is empty"
    }
  }

  $checksumsJson = Join-Path $ExtractDir "checksums.json"
  if (Test-Path -LiteralPath $checksumsJson -PathType Leaf) {
    $doc = Get-Content -LiteralPath $checksumsJson -Raw | ConvertFrom-Json
    if ($doc.PSObject.Properties["target"] -and $doc.target -and $doc.target -ne $Target) {
      throw "Lakeport install: archive checksums.json target '$($doc.target)' does not match host target '$Target'"
    }
    if ($doc.PSObject.Properties["status"] -and $doc.status -and $doc.status -ne "built") {
      throw "Lakeport install: archive checksums.json status is '$($doc.status)' (refusing unbuilt artifact)"
    }
    if ($Ver -ne "latest" -and $doc.PSObject.Properties["version"] -and $doc.version -and $doc.version -ne $Ver) {
      throw "Lakeport install: archive checksums.json version '$($doc.version)' does not match requested version '$Ver'"
    }
    if (-not $doc.PSObject.Properties["files"] -or -not $doc.files) {
      throw "Lakeport install: archive checksums.json is missing 'files' inventory"
    }
    $props = @($doc.files.PSObject.Properties)
    if ($props.Count -eq 0) {
      throw "Lakeport install: archive checksums.json declares no files"
    }
    foreach ($p in $props) {
      $rel = $p.Name.Replace("\", "/")
      $expected = [string]$p.Value
      if ($rel.StartsWith("/") -or $rel.Contains("..")) {
        throw "Lakeport install: unsafe path in checksums.json: $rel"
      }
      if (-not (Test-ValidSha256 $expected)) {
        throw "Lakeport install: invalid SHA-256 for $rel in checksums.json"
      }
      $full = Join-Path $ExtractDir $rel
      if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw "Lakeport install: missing required artifact declared in checksums.json: $rel"
      }
      $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($actual -ne $expected.ToLowerInvariant()) {
        throw "Lakeport install: SHA-256 mismatch for $rel against archive checksums.json"
      }
    }
  }
}

function Invoke-SmokeVersion {
  param(
    [string]$ExePath,
    [switch]$CleanPath
  )
  $prevPref = $ErrorActionPreference
  $prevPath = $env:PATH
  $ErrorActionPreference = "Continue"
  try {
    if ($CleanPath -and $env:SystemRoot) {
      $env:PATH = "$(Join-Path $env:SystemRoot 'System32');$env:SystemRoot"
    }
    $out = (& $ExePath --version 2>&1 | Out-String).Trim()
    $rc = $LASTEXITCODE
  } finally {
    $env:PATH = $prevPath
    $ErrorActionPreference = $prevPref
  }
  if ($rc -ne 0) {
    throw "Lakeport install: smoke test failed ('$ExePath --version' exited $rc): $out"
  }
  if ([string]::IsNullOrWhiteSpace($out)) {
    throw "Lakeport install: smoke test failed ('$ExePath --version' produced empty output)"
  }
  return $out
}

function Invoke-SmokeInitHelp {
  param(
    [string]$InitPath,
    [switch]$CleanPath
  )
  $prevPref = $ErrorActionPreference
  $prevPath = $env:PATH
  $ErrorActionPreference = "Continue"
  try {
    if ($CleanPath -and $env:SystemRoot) {
      $env:PATH = "$(Join-Path $env:SystemRoot 'System32');$env:SystemRoot"
    }
    & $InitPath --help *> $null
    $initRc = $LASTEXITCODE
  } finally {
    $env:PATH = $prevPath
    $ErrorActionPreference = $prevPref
  }
  if ($initRc -ne 0) {
    throw "Lakeport install: candidate smoke test failed ('$InitPath --help' exited $initRc)"
  }
}

function Test-CandidateInventoryAndSmoke {
  param([string]$ExtractDir, [string]$Target, [string]$Ver)

  $candExe = Join-Path (Join-Path $ExtractDir "bin") "lakeport.exe"
  if (-not (Test-Path -LiteralPath $candExe -PathType Leaf)) {
    throw "Lakeport install: archive did not contain bin/lakeport.exe"
  }
  $exeItem = Get-Item -LiteralPath $candExe
  if ($exeItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
    throw "Lakeport install: bin/lakeport.exe must not be a symlink or reparse point"
  }
  if ($exeItem.Length -eq 0) {
    throw "Lakeport install: bin/lakeport.exe is empty"
  }

  $candInit = Join-Path (Join-Path $ExtractDir "bin") "lakeport-init.exe"
  if (Test-Path -LiteralPath $candInit) {
    $initItem = Get-Item -LiteralPath $candInit
    if ($initItem.PSIsContainer -or ($initItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or $initItem.Length -eq 0) {
      throw "Lakeport install: archive contains invalid bin/lakeport-init.exe entry"
    }
  }

  $candLib = Join-Path $ExtractDir "lib"
  if (Test-Path -LiteralPath $candLib) {
    if (-not (Test-Path -LiteralPath $candLib -PathType Container)) {
      throw "Lakeport install: archive lib entry must be a directory"
    }
    if ((Get-Item -LiteralPath $candLib).Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
      throw "Lakeport install: lib/ must not be a symlink or reparse point"
    }
  }

  Test-InArchiveManifests -ExtractDir $ExtractDir -Target $Target -Ver $Ver

  Assert-PeX64Binary -Path $candExe
  if (Test-Path -LiteralPath $candInit -PathType Leaf) {
    Assert-PeX64Binary -Path $candInit
  }

  # Windows PE loader enforces required DLL dependencies at launch; clean PATH
  # prevents stale DLLs from an older installed prefix masking missing deps.
  $verOut = Invoke-SmokeVersion -ExePath $candExe -CleanPath
  if (Test-Path -LiteralPath $candInit -PathType Leaf) {
    Invoke-SmokeInitHelp -InitPath $candInit -CleanPath
  }
  return $verOut
}

function Test-IsReparseDir {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $false }
  $item = Get-Item -LiteralPath $Path -Force
  return [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function Get-ReparseTarget {
  param([string]$Path)
  if (-not (Test-IsReparseDir $Path)) { return $null }
  $item = Get-Item -LiteralPath $Path -Force
  if ($item.Target) {
    if ($item.Target -is [System.Array]) { return [string]$item.Target[0] }
    return [string]$item.Target
  }
  return $null
}

function Remove-ReparseDir {
  param([string]$Path)
  if (Test-Path -LiteralPath $Path) {
    if (Test-IsReparseDir $Path) {
      [System.IO.Directory]::Delete($Path, $false)
    } else {
      throw "Lakeport install: refusing to remove non-junction directory via Remove-ReparseDir: $Path"
    }
  }
}

function Set-JunctionPoint {
  param([string]$LinkPath, [string]$TargetPath)
  if (Test-Path -LiteralPath $LinkPath) {
    if (Test-IsReparseDir $LinkPath) {
      [System.IO.Directory]::Delete($LinkPath, $false)
    } else {
      throw "Lakeport install: cannot replace non-junction path with junction: $LinkPath"
    }
  }
  New-Item -ItemType Junction -Path $LinkPath -Target $TargetPath | Out-Null
}

function Test-HasForeignBinFiles {
  param([string]$BinPath)
  if (-not (Test-Path -LiteralPath $BinPath -PathType Container)) { return $false }
  foreach ($entry in (Get-ChildItem -LiteralPath $BinPath -Force)) {
    if ($entry.Name -notin @("lakeport.exe", "lakeport-init.exe")) {
      return $true
    }
  }
  return $false
}

function Get-JsonProp {
  param($Obj, [string]$Name)
  if ($null -eq $Obj) { return $null }
  $prop = $Obj.PSObject.Properties[$Name]
  if ($null -eq $prop) { return $null }
  return $prop.Value
}

function Restore-PreviousPointer {
  param([string]$PrevPath, [string]$OldPrevTarget)
  if ($OldPrevTarget -and (Test-Path -LiteralPath $OldPrevTarget -PathType Container)) {
    Set-JunctionPoint -LinkPath $PrevPath -TargetPath $OldPrevTarget
  } elseif (Test-IsReparseDir $PrevPath) {
    Remove-ReparseDir $PrevPath
  }
}

function Restore-InterruptedTransaction {
  param([string]$Root)
  $relRoot = Join-Path $Root "releases"
  if (Test-Path -LiteralPath $relRoot -PathType Container) {
    Get-ChildItem -LiteralPath $relRoot -Force -Filter ".staging.*" | ForEach-Object {
      Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
  }

  $journalPath = Join-Path $Root ".tx-journal.json"
  if (-not (Test-Path -LiteralPath $journalPath -PathType Leaf)) { return }

  Write-Warning "Lakeport install: recovering interrupted prior transaction from $journalPath"
  $j = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
  $mode = [string](Get-JsonProp $j "mode")
  $genDir = [string](Get-JsonProp $j "genDir")
  $prevTarget = [string](Get-JsonProp $j "prevTarget")
  $oldPrevTarget = [string](Get-JsonProp $j "oldPrevTarget")
  $curPath = Join-Path $Root "current"
  $prevPath = Join-Path $Root "previous"
  $binPath = Join-Path $Root "bin"
  $libPath = Join-Path $Root "lib"
  $sharePath = Join-Path $Root "share"

  if ($mode -eq "legacy-migration") {
    $backupBin = [string](Get-JsonProp $j "backupBin")
    $backupLib = [string](Get-JsonProp $j "backupLib")
    $legacySnap = [string](Get-JsonProp $j "legacySnap")
    if ($backupBin -and (Test-Path -LiteralPath $backupBin -PathType Container)) {
      if (Test-IsReparseDir $binPath) { Remove-ReparseDir $binPath }
      if (-not (Test-Path -LiteralPath $binPath)) {
        Move-Item -LiteralPath $backupBin -Destination $binPath -Force
      }
    }
    if ($backupLib -and (Test-Path -LiteralPath $backupLib -PathType Container)) {
      if (Test-IsReparseDir $libPath) { Remove-ReparseDir $libPath }
      if (-not (Test-Path -LiteralPath $libPath)) {
        Move-Item -LiteralPath $backupLib -Destination $libPath -Force
      }
    }
    if (Test-IsReparseDir $sharePath) { Remove-ReparseDir $sharePath }
    if (Test-IsReparseDir $curPath) { Remove-ReparseDir $curPath }
    if (Test-IsReparseDir $prevPath) { Remove-ReparseDir $prevPath }
    if ($genDir -and (Test-Path -LiteralPath $genDir)) {
      Remove-Item -LiteralPath $genDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($legacySnap -and (Test-Path -LiteralPath $legacySnap)) {
      Remove-Item -LiteralPath $legacySnap -Recurse -Force -ErrorAction SilentlyContinue
    }
  } elseif ($mode -eq "steady-swap" -and $prevTarget -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
    Set-JunctionPoint -LinkPath $curPath -TargetPath $prevTarget
    Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $prevTarget "bin")
    Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $prevTarget "lib")
    $prevShare = Join-Path $prevTarget "share"
    if (Test-Path -LiteralPath $prevShare -PathType Container) {
      Set-JunctionPoint -LinkPath $sharePath -TargetPath $prevShare
    } elseif (Test-IsReparseDir $sharePath) {
      Remove-ReparseDir $sharePath
    }
    Restore-PreviousPointer -PrevPath $prevPath -OldPrevTarget $oldPrevTarget
    $curAfter = Get-ReparseTarget $curPath
    if ($genDir -and ($genDir -ne $prevTarget) -and ($curAfter -ne $genDir) -and (Test-Path -LiteralPath $genDir)) {
      Remove-Item -LiteralPath $genDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  } elseif ($mode -eq "custom-dir") {
    $jInstallDir = [string](Get-JsonProp $j "installDir")
    $bakExe = [string](Get-JsonProp $j "bakExe")
    $bakInit = [string](Get-JsonProp $j "bakInit")
    $hadInit = [bool](Get-JsonProp $j "hadInit")
    if ($jInstallDir) {
      $dstExe = Join-Path $jInstallDir "lakeport.exe"
      $dstInit = Join-Path $jInstallDir "lakeport-init.exe"
      if ($bakExe -and (Test-Path -LiteralPath $bakExe -PathType Leaf)) {
        Move-Item -LiteralPath $bakExe -Destination $dstExe -Force
      } elseif (-not $prevTarget -and (Test-Path -LiteralPath $dstExe -PathType Leaf)) {
        Remove-Item -LiteralPath $dstExe -Force -ErrorAction SilentlyContinue
      }
      if ($bakInit -and (Test-Path -LiteralPath $bakInit -PathType Leaf)) {
        Move-Item -LiteralPath $bakInit -Destination $dstInit -Force
      } elseif (-not $hadInit -and (Test-Path -LiteralPath $dstInit -PathType Leaf)) {
        Remove-Item -LiteralPath $dstInit -Force -ErrorAction SilentlyContinue
      }
    }
    if ($prevTarget -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
      Set-JunctionPoint -LinkPath $curPath -TargetPath $prevTarget
    } elseif (Test-IsReparseDir $curPath) {
      Remove-ReparseDir $curPath
    }
    Restore-PreviousPointer -PrevPath $prevPath -OldPrevTarget $oldPrevTarget
    $curAfter = Get-ReparseTarget $curPath
    if ($genDir -and ($genDir -ne $prevTarget) -and ($curAfter -ne $genDir) -and (Test-Path -LiteralPath $genDir)) {
      Remove-Item -LiteralPath $genDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  } elseif ($mode -eq "fresh") {
    if (Test-IsReparseDir $binPath) { Remove-ReparseDir $binPath }
    if (Test-IsReparseDir $libPath) { Remove-ReparseDir $libPath }
    if (Test-IsReparseDir $sharePath) { Remove-ReparseDir $sharePath }
    if (Test-IsReparseDir $curPath) { Remove-ReparseDir $curPath }
    if (Test-IsReparseDir $prevPath) { Remove-ReparseDir $prevPath }
    if ($genDir -and (Test-Path -LiteralPath $genDir)) {
      Remove-Item -LiteralPath $genDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  }

  # Only remove the journal once recovery has completed without throwing.
  Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
}

function Remove-OldGenerations {
  param([string]$Root)
  $relRoot = Join-Path $Root "releases"
  if (-not (Test-Path -LiteralPath $relRoot -PathType Container)) { return }
  $curT = Get-ReparseTarget (Join-Path $Root "current")
  $prevT = Get-ReparseTarget (Join-Path $Root "previous")
  $keep = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
  if ($curT) { [void]$keep.Add([System.IO.Path]::GetFullPath($curT)) }
  if ($prevT) { [void]$keep.Add([System.IO.Path]::GetFullPath($prevT)) }
  foreach ($d in (Get-ChildItem -LiteralPath $relRoot -Directory -Force)) {
    $full = [System.IO.Path]::GetFullPath($d.FullName)
    if (-not $keep.Contains($full)) {
      Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}

function Acquire-InstallLock {
  param([string]$Root)
  New-Item -ItemType Directory -Path $Root -Force | Out-Null
  $lockPath = Join-Path $Root ".install.lock"
  try {
    $stream = [System.IO.File]::Open(
      $lockPath,
      [System.IO.FileMode]::OpenOrCreate,
      [System.IO.FileAccess]::ReadWrite,
      [System.IO.FileShare]::None
    )
    $pidBytes = [System.Text.Encoding]::UTF8.GetBytes("$PID`n")
    $stream.SetLength(0)
    $stream.Write($pidBytes, 0, $pidBytes.Length)
    $stream.Flush()
    return $stream
  } catch [System.IO.IOException] {
    throw "Lakeport install: another installation is in progress for $Root (exclusive lock held on $lockPath)"
  }
}

Assert-ValidVersion -Ver $Version
if ([string]::IsNullOrWhiteSpace($InstallRoot)) {
  throw "Lakeport install: InstallRoot cannot be empty"
}
$InstallRoot = [System.IO.Path]::GetFullPath($InstallRoot).TrimEnd("\", "/")
$rootPath = [System.IO.Path]::GetPathRoot($InstallRoot).TrimEnd("\", "/")
if ($InstallRoot.Equals($rootPath, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw "Lakeport install: refusing filesystem root '$InstallRoot' as InstallRoot"
}
$installDirWasCustom = -not [string]::IsNullOrWhiteSpace($InstallDir)
if (-not $installDirWasCustom) {
  $InstallDir = Join-Path $InstallRoot "bin"
} else {
  $InstallDir = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd("\", "/")
}

if ($Rollback) {
  $curT = Get-ReparseTarget (Join-Path $InstallRoot "current")
  $prevT = Get-ReparseTarget (Join-Path $InstallRoot "previous")
  if ($DryRun) {
    Write-Host "Lakeport Installer (Windows Rollback)"
    Write-Host "  Install root: $InstallRoot"
    Write-Host "  Current gen:  $(if ($curT) { $curT } else { '<none>' })"
    Write-Host "  Previous gen: $(if ($prevT) { $prevT } else { '<none>' })"
    Write-Host "  Mode:         dry-run (no files modified)"
    exit 0
  }

  if (-not (Test-Path -LiteralPath $InstallRoot -PathType Container)) {
    throw "Lakeport install: install root does not exist: $InstallRoot"
  }
  $lockStream = Acquire-InstallLock -Root $InstallRoot
  try {
    Restore-InterruptedTransaction -Root $InstallRoot
    $prevTarget = Get-ReparseTarget (Join-Path $InstallRoot "previous")
    if (-not $prevTarget -or -not (Test-Path -LiteralPath $prevTarget -PathType Container)) {
      throw "Lakeport install: no valid previous generation recorded at $(Join-Path $InstallRoot 'previous')"
    }
    $prevExe = Join-Path (Join-Path $prevTarget "bin") "lakeport.exe"
    if (-not (Test-Path -LiteralPath $prevExe -PathType Leaf)) {
      throw "Lakeport install: previous generation is missing bin\lakeport.exe: $prevTarget"
    }
    Assert-PeX64Binary -Path $prevExe
    $null = Invoke-SmokeVersion -ExePath $prevExe -CleanPath
    $prevInit = Join-Path (Join-Path $prevTarget "bin") "lakeport-init.exe"
    if (Test-Path -LiteralPath $prevInit -PathType Leaf) {
      Assert-PeX64Binary -Path $prevInit
      Invoke-SmokeInitHelp -InitPath $prevInit -CleanPath
    }

    $curTarget = Get-ReparseTarget (Join-Path $InstallRoot "current")
    $binPath = Join-Path $InstallRoot "bin"
    $libPath = Join-Path $InstallRoot "lib"
    $sharePath = Join-Path $InstallRoot "share"

    Set-JunctionPoint -LinkPath (Join-Path $InstallRoot "current") -TargetPath $prevTarget
    if ((Test-IsReparseDir $binPath) -and (Test-IsReparseDir $libPath)) {
      Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $prevTarget "bin")
      Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $prevTarget "lib")
      $prevShare = Join-Path $prevTarget "share"
      if (Test-Path -LiteralPath $prevShare -PathType Container) {
        Set-JunctionPoint -LinkPath $sharePath -TargetPath $prevShare
      } elseif (Test-IsReparseDir $sharePath) {
        Remove-ReparseDir $sharePath
      }
    } elseif ($InstallDir -ne $binPath -or -not (Test-IsReparseDir $binPath)) {
      Copy-Item -LiteralPath $prevExe -Destination (Join-Path $InstallDir "lakeport.exe") -Force
      $dstInit = Join-Path $InstallDir "lakeport-init.exe"
      if (Test-Path -LiteralPath $prevInit -PathType Leaf) {
        Copy-Item -LiteralPath $prevInit -Destination $dstInit -Force
      } elseif (Test-Path -LiteralPath $dstInit -PathType Leaf) {
        Remove-Item -LiteralPath $dstInit -Force
      }
    }
    if ($curTarget -and ($curTarget -ne $prevTarget) -and (Test-Path -LiteralPath $curTarget -PathType Container)) {
      Set-JunctionPoint -LinkPath (Join-Path $InstallRoot "previous") -TargetPath $curTarget
    }

    $restoredVer = Invoke-SmokeVersion -ExePath (Join-Path $InstallDir "lakeport.exe")
    Write-Host "Rolled back to: $restoredVer ($prevTarget)"
  } finally {
    $lockStream.Dispose()
  }
  exit 0
}

$target = Get-LakeportTarget
$useLocalArchive = -not [string]::IsNullOrWhiteSpace($Archive)
if ($useLocalArchive) {
  $Archive = [System.IO.Path]::GetFullPath($Archive)
  if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
    throw "Lakeport install: local archive not found: $Archive"
  }
  $arcDir = Split-Path -Parent $Archive
  $arcName = Split-Path -Leaf $Archive
  $sibSums = Join-Path $arcDir "SHA256SUMS.txt"
  $urls = @{
    ArchiveName  = $arcName
    BaseUrl      = $arcDir
    ArchiveUrl   = $Archive
    ChecksumsUrl = $(if (Test-Path -LiteralPath $sibSums -PathType Leaf) { $sibSums } else { "" })
  }
} else {
  $urls = Resolve-ReleaseUrls -Target $target -Ver $Version -RawBase $ReleaseBaseUrl
}

Write-Host "Lakeport Installer (Windows)"
Write-Host "  Platform:      $target"
Write-Host "  Version:       $Version"
Write-Host "  Checksums URL: $($urls.ChecksumsUrl)"
Write-Host "  Archive URL:   $($urls.ArchiveUrl)"
Write-Host "  Install root:  $InstallRoot"
Write-Host "  Install dir:   $InstallDir"

if ($DryRun) {
  Write-Host "  Modify PATH:   $(if ($NoModifyPath) { 'no' } else { 'yes' })"
  if ($Setup) {
    Write-Host "  Post-install:  lakeport setup $($SetupArgs -join ' ')"
  }
  Write-Host "  Mode:          dry-run (no files downloaded or modified)"
  exit 0
}

$staging = Join-Path ([System.IO.Path]::GetTempPath()) ("lakeport-install-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $staging -Force | Out-Null

$lockStream = $null
try {
  $checksumsPath = Join-Path $staging "SHA256SUMS.txt"
  $archivePath = Join-Path $staging $urls.ArchiveName

  Write-Host "Downloading checksums and release archive..."
  Fetch-Asset -Url $urls.ArchiveUrl -Destination $archivePath
  $actualSha = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
  if (-not [string]::IsNullOrWhiteSpace($urls.ChecksumsUrl)) {
    Fetch-Asset -Url $urls.ChecksumsUrl -Destination $checksumsPath
    $expectedSha = Get-ExpectedSha256 -ChecksumsPath $checksumsPath -ArchiveName $urls.ArchiveName
    if ($actualSha -ne $expectedSha) {
      throw "Lakeport install: SHA-256 verification FAILED for $($urls.ArchiveName)`n  expected: $expectedSha`n  actual:   $actualSha"
    }
    Write-Host "SHA-256 verified (download integrity against release SHA256SUMS.txt; Authenticode/publisher signature not verified): $actualSha"
  } elseif ($useLocalArchive) {
    Write-Host "Local archive SHA-256 (no sibling SHA256SUMS.txt): $actualSha"
  } else {
    throw "Lakeport install: missing ChecksumsUrl for remote install"
  }

  $extractDir = Join-Path $staging "extract"
  Expand-VerifiedZip -ArchivePath $archivePath -ExtractDir $extractDir
  $candVersionOut = Test-CandidateInventoryAndSmoke -ExtractDir $extractDir -Target $target -Ver $Version

  # Candidate fully validated and smoke-tested; now acquire lock and promote.
  $lockStream = Acquire-InstallLock -Root $InstallRoot
  Restore-InterruptedTransaction -Root $InstallRoot

  $relRoot = Join-Path $InstallRoot "releases"
  New-Item -ItemType Directory -Path $relRoot -Force | Out-Null

  $shortSha = $actualSha.Substring(0, 12)
  $genId = "$Version-$target-$shortSha-$PID"
  $stageGen = Join-Path $relRoot ".staging.$genId"
  $finalGen = Join-Path $relRoot $genId
  if (Test-Path -LiteralPath $stageGen) { Remove-Item -LiteralPath $stageGen -Recurse -Force }
  if (Test-Path -LiteralPath $finalGen) { Remove-Item -LiteralPath $finalGen -Recurse -Force }

  New-Item -ItemType Directory -Path (Join-Path $stageGen "bin") -Force | Out-Null
  New-Item -ItemType Directory -Path (Join-Path $stageGen "lib") -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path (Join-Path $extractDir "bin") "lakeport.exe") -Destination (Join-Path (Join-Path $stageGen "bin") "lakeport.exe") -Force
  $srcInit = Join-Path (Join-Path $extractDir "bin") "lakeport-init.exe"
  if (Test-Path -LiteralPath $srcInit -PathType Leaf) {
    Copy-Item -LiteralPath $srcInit -Destination (Join-Path (Join-Path $stageGen "bin") "lakeport-init.exe") -Force
  }
  $srcLib = Join-Path $extractDir "lib"
  if (Test-Path -LiteralPath $srcLib -PathType Container) {
    Get-ChildItem -LiteralPath $srcLib -File | ForEach-Object {
      Copy-Item -LiteralPath $_.FullName -Destination (Join-Path (Join-Path $stageGen "lib") $_.Name) -Force
    }
  }
  $srcShare = Join-Path $extractDir "share"
  if (Test-Path -LiteralPath $srcShare -PathType Container) {
    Copy-Item -LiteralPath $srcShare -Destination (Join-Path $stageGen "share") -Recurse -Force
  }
  $cliSha = (Get-FileHash -LiteralPath (Join-Path (Join-Path $stageGen "bin") "lakeport.exe") -Algorithm SHA256).Hash.ToLowerInvariant()
  @{
    version        = $Version
    target         = $target
    archive_sha256 = $actualSha
    cli_sha256     = $cliSha
    generation_id  = $genId
  } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $stageGen ".lakeport-gen.json") -Encoding UTF8

  Move-Item -LiteralPath $stageGen -Destination $finalGen -Force
  $null = Invoke-SmokeVersion -ExePath (Join-Path (Join-Path $finalGen "bin") "lakeport.exe") -CleanPath

  $binPath = Join-Path $InstallRoot "bin"
  $libPath = Join-Path $InstallRoot "lib"
  $sharePath = Join-Path $InstallRoot "share"
  $finalShare = Join-Path $finalGen "share"
  $hasFinalShare = Test-Path -LiteralPath $finalShare -PathType Container
  $curPath = Join-Path $InstallRoot "current"
  $prevPath = Join-Path $InstallRoot "previous"
  $journalPath = Join-Path $InstallRoot ".tx-journal.json"
  $prevTarget = Get-ReparseTarget $curPath
  $oldPrevTarget = Get-ReparseTarget $prevPath

  $useCustomMode = $false
  if (-not $InstallDir.Equals($binPath, [System.StringComparison]::OrdinalIgnoreCase)) {
    $useCustomMode = $true
  } elseif ((Test-Path -LiteralPath $binPath -PathType Container) -and (-not (Test-IsReparseDir $binPath))) {
    if (Test-HasForeignBinFiles -BinPath $binPath) {
      $useCustomMode = $true
    }
  }

  $installedVer = $null
  if ($useCustomMode) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    $bakExe = Join-Path $InstallDir ".lakeport.exe.bak.$PID"
    $bakInit = Join-Path $InstallDir ".lakeport-init.exe.bak.$PID"
    $dstExe = Join-Path $InstallDir "lakeport.exe"
    $dstInit = Join-Path $InstallDir "lakeport-init.exe"
    $hadInit = Test-Path -LiteralPath $dstInit -PathType Leaf
    @{
      mode          = "custom-dir"
      installDir    = $InstallDir
      genDir        = $finalGen
      prevTarget    = $prevTarget
      oldPrevTarget = $oldPrevTarget
      bakExe        = $bakExe
      bakInit       = $bakInit
      hadInit       = $hadInit
    } | ConvertTo-Json | Set-Content -LiteralPath $journalPath -Encoding UTF8
    try {
      if (Test-Path -LiteralPath $dstExe -PathType Leaf) { Move-Item -LiteralPath $dstExe -Destination $bakExe -Force }
      if ($hadInit) { Move-Item -LiteralPath $dstInit -Destination $bakInit -Force }
      Set-JunctionPoint -LinkPath $curPath -TargetPath $finalGen
      if ($prevTarget -and ($prevTarget -ne $finalGen) -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
        Set-JunctionPoint -LinkPath $prevPath -TargetPath $prevTarget
      }
      Copy-Item -LiteralPath (Join-Path (Join-Path $finalGen "bin") "lakeport.exe") -Destination $dstExe -Force
      $genInit = Join-Path (Join-Path $finalGen "bin") "lakeport-init.exe"
      if (Test-Path -LiteralPath $genInit -PathType Leaf) {
        Copy-Item -LiteralPath $genInit -Destination $dstInit -Force
      }
      $installedVer = Invoke-SmokeVersion -ExePath $dstExe
      Remove-Item -LiteralPath $bakExe, $bakInit, $journalPath -Force -ErrorAction SilentlyContinue
    } catch {
      $rbOk = $true
      try {
        if (Test-Path -LiteralPath $bakExe -PathType Leaf) {
          Move-Item -LiteralPath $bakExe -Destination $dstExe -Force
        } elseif (-not $prevTarget -and (Test-Path -LiteralPath $dstExe -PathType Leaf)) {
          Remove-Item -LiteralPath $dstExe -Force
        }
        if (Test-Path -LiteralPath $bakInit -PathType Leaf) {
          Move-Item -LiteralPath $bakInit -Destination $dstInit -Force
        } elseif (-not $hadInit -and (Test-Path -LiteralPath $dstInit -PathType Leaf)) {
          Remove-Item -LiteralPath $dstInit -Force
        }
        if ($prevTarget -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
          Set-JunctionPoint -LinkPath $curPath -TargetPath $prevTarget
        } elseif (Test-IsReparseDir $curPath) {
          Remove-ReparseDir $curPath
        }
        Restore-PreviousPointer -PrevPath $prevPath -OldPrevTarget $oldPrevTarget
      } catch {
        $rbOk = $false
        Write-Warning "Lakeport install: rollback encountered an error; preserving $journalPath for recovery on next run: $_"
      }
      if ($rbOk) {
        $curAfter = Get-ReparseTarget $curPath
        if ($curAfter -ne $finalGen -and (Test-Path -LiteralPath $finalGen)) {
          Remove-Item -LiteralPath $finalGen -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
      }
      throw
    }
  } elseif ((Test-IsReparseDir $curPath) -and (Test-IsReparseDir $binPath) -and (Test-IsReparseDir $libPath)) {
    # Steady-state managed junction swap with journal + rollback on error
    @{
      mode          = "steady-swap"
      genDir        = $finalGen
      prevTarget    = $prevTarget
      oldPrevTarget = $oldPrevTarget
    } | ConvertTo-Json | Set-Content -LiteralPath $journalPath -Encoding UTF8
    try {
      Set-JunctionPoint -LinkPath $curPath -TargetPath $finalGen
      Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $finalGen "bin")
      Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $finalGen "lib")
      if ($hasFinalShare) {
        Set-JunctionPoint -LinkPath $sharePath -TargetPath $finalShare
      } elseif (Test-IsReparseDir $sharePath) {
        Remove-ReparseDir $sharePath
      }
      if ($prevTarget -and ($prevTarget -ne $finalGen) -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
        Set-JunctionPoint -LinkPath $prevPath -TargetPath $prevTarget
      }
      $installedVer = Invoke-SmokeVersion -ExePath (Join-Path $InstallDir "lakeport.exe")
      Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
    } catch {
      $rbOk = $true
      try {
        if ($prevTarget -and (Test-Path -LiteralPath $prevTarget -PathType Container)) {
          Set-JunctionPoint -LinkPath $curPath -TargetPath $prevTarget
          Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $prevTarget "bin")
          Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $prevTarget "lib")
          $prevShare = Join-Path $prevTarget "share"
          if (Test-Path -LiteralPath $prevShare -PathType Container) {
            Set-JunctionPoint -LinkPath $sharePath -TargetPath $prevShare
          } elseif (Test-IsReparseDir $sharePath) {
            Remove-ReparseDir $sharePath
          }
        }
        Restore-PreviousPointer -PrevPath $prevPath -OldPrevTarget $oldPrevTarget
      } catch {
        $rbOk = $false
        Write-Warning "Lakeport install: rollback encountered an error; preserving $journalPath for recovery on next run: $_"
      }
      if ($rbOk) {
        $curAfter = Get-ReparseTarget $curPath
        if ($curAfter -ne $finalGen -and (Test-Path -LiteralPath $finalGen)) {
          Remove-Item -LiteralPath $finalGen -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
      }
      throw
    }
  } elseif ((-not (Test-Path -LiteralPath $binPath)) -and (-not (Test-Path -LiteralPath $libPath))) {
    # Fresh managed install with journal so SIGKILL/interruption cleans up cleanly
    @{
      mode   = "fresh"
      genDir = $finalGen
    } | ConvertTo-Json | Set-Content -LiteralPath $journalPath -Encoding UTF8
    try {
      Set-JunctionPoint -LinkPath $curPath -TargetPath $finalGen
      Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $finalGen "bin")
      Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $finalGen "lib")
      if ($hasFinalShare) {
        Set-JunctionPoint -LinkPath $sharePath -TargetPath $finalShare
      }
      $installedVer = Invoke-SmokeVersion -ExePath (Join-Path $InstallDir "lakeport.exe")
      Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
    } catch {
      $rbOk = $true
      try {
        if (Test-IsReparseDir $binPath) { Remove-ReparseDir $binPath }
        if (Test-IsReparseDir $libPath) { Remove-ReparseDir $libPath }
        if (Test-IsReparseDir $sharePath) { Remove-ReparseDir $sharePath }
        if (Test-IsReparseDir $curPath) { Remove-ReparseDir $curPath }
      } catch {
        $rbOk = $false
        Write-Warning "Lakeport install: rollback encountered an error; preserving $journalPath for recovery on next run: $_"
      }
      if ($rbOk) {
        if (Test-Path -LiteralPath $finalGen) {
          Remove-Item -LiteralPath $finalGen -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $journalPath -Force -ErrorAction SilentlyContinue
      }
      throw
    }
  } else {
    # First-time migration from legacy real bin\ and lib\ directories with snapshot + journal + rollback
    $legId = "legacy-$PID"
    $legacySnap = Join-Path $relRoot $legId
    New-Item -ItemType Directory -Path (Join-Path $legacySnap "bin") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $legacySnap "lib") -Force | Out-Null
    if (Test-Path -LiteralPath $binPath -PathType Container) {
      Get-ChildItem -LiteralPath $binPath -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path (Join-Path $legacySnap "bin") $_.Name) -Force
      }
    }
    if (Test-Path -LiteralPath $libPath -PathType Container) {
      Get-ChildItem -LiteralPath $libPath -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path (Join-Path $legacySnap "lib") $_.Name) -Force
      }
    }

    $backupBin = Join-Path $InstallRoot ".legacy-backup.bin.$PID"
    $backupLib = Join-Path $InstallRoot ".legacy-backup.lib.$PID"
    @{
      mode       = "legacy-migration"
      backupBin  = $backupBin
      backupLib  = $backupLib
      genDir     = $finalGen
      legacySnap = $legacySnap
    } | ConvertTo-Json | Set-Content -LiteralPath $journalPath -Encoding UTF8

    try {
      if (Test-Path -LiteralPath $binPath) { Move-Item -LiteralPath $binPath -Destination $backupBin -Force }
      if (Test-Path -LiteralPath $libPath) { Move-Item -LiteralPath $libPath -Destination $backupLib -Force }
      Set-JunctionPoint -LinkPath $curPath -TargetPath $finalGen
      Set-JunctionPoint -LinkPath $prevPath -TargetPath $legacySnap
      Set-JunctionPoint -LinkPath $binPath -TargetPath (Join-Path $finalGen "bin")
      Set-JunctionPoint -LinkPath $libPath -TargetPath (Join-Path $finalGen "lib")
      if ($hasFinalShare) {
        Set-JunctionPoint -LinkPath $sharePath -TargetPath $finalShare
      }
      $installedVer = Invoke-SmokeVersion -ExePath (Join-Path $InstallDir "lakeport.exe")
      Remove-Item -LiteralPath $backupBin, $backupLib, $journalPath -Recurse -Force -ErrorAction SilentlyContinue
    } catch {
      $rbOk = $true
      try {
        if (Test-IsReparseDir $binPath) { Remove-ReparseDir $binPath }
        if (Test-IsReparseDir $libPath) { Remove-ReparseDir $libPath }
        if (Test-IsReparseDir $sharePath) { Remove-ReparseDir $sharePath }
        if (Test-IsReparseDir $curPath) { Remove-ReparseDir $curPath }
        if (Test-IsReparseDir $prevPath) { Remove-ReparseDir $prevPath }
        if (Test-Path -LiteralPath $backupBin) { Move-Item -LiteralPath $backupBin -Destination $binPath -Force }
        if (Test-Path -LiteralPath $backupLib) { Move-Item -LiteralPath $backupLib -Destination $libPath -Force }
      } catch {
        $rbOk = $false
        Write-Warning "Lakeport install: rollback encountered an error; preserving $journalPath for recovery on next run: $_"
      }
      if ($rbOk) {
        Remove-Item -LiteralPath $finalGen, $legacySnap, $journalPath -Recurse -Force -ErrorAction SilentlyContinue
      }
      throw
    }
  }

  Remove-OldGenerations -Root $InstallRoot
  $lockStream.Dispose()
  $lockStream = $null

  # Update User PATH ONLY after verified activation succeeded
  if (-not $NoModifyPath) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $segments = if ($userPath) { $userPath.Split(";") } else { @() }
    if ($segments -notcontains $InstallDir) {
      $newPath = if ($userPath) { "$userPath;$InstallDir" } else { $InstallDir }
      [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
      Write-Host "Added $InstallDir to User PATH (restart terminal to take effect)"
    }
  }

  Write-Host ""
  Write-Host "Installed: $installedVer"
  Write-Host "Generation: $genId"

  # Run optional post-install setup ONLY after verified activation.
  # If setup fails, CLI remains installed and active; propagate exit code explicitly.
  if ($Setup) {
    Write-Host "Running lakeport setup $($SetupArgs -join ' ')..."
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
      & (Join-Path $InstallDir "lakeport.exe") setup @SetupArgs
      $setupRc = $LASTEXITCODE
    } finally {
      $ErrorActionPreference = $prevPref
    }
    if ($setupRc -ne 0) {
      Write-Error "Lakeport install: CLI installation succeeded and remains active at $(Join-Path $InstallDir 'lakeport.exe'), but 'lakeport setup $($SetupArgs -join ' ')' failed (exit $setupRc)."
      exit $setupRc
    }
  }

  Write-Host ""
  Write-Host "Next steps:"
  Write-Host "  lakeport doctor"
  Write-Host "  lakeport setup --web"
  Write-Host "  lakeport init my-app --template default"
} finally {
  if ($null -ne $lockStream) {
    $lockStream.Dispose()
  }
  if (Test-Path -LiteralPath $staging) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
  }
}
