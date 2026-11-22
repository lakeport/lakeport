#Requires -Version 5.1
<#
.SYNOPSIS
  Lakeport one-liner installer for Windows x64.
.EXAMPLE
  irm https://lakeport.dev/install.ps1 | iex
  .\install.ps1 -Version v1.0.0 -Setup
#>
[CmdletBinding()]
param(
  [string]$Version = $(if ($env:LAKEPORT_VERSION) { $env:LAKEPORT_VERSION } else { "latest" }),
  [string]$InstallRoot = $(if ($env:LAKEPORT_INSTALL_ROOT) { $env:LAKEPORT_INSTALL_ROOT } else { Join-Path $env:LOCALAPPDATA "lakeport" }),
  [string]$ReleaseBaseUrl = $(if ($env:LAKEPORT_RELEASE_BASE_URL) { $env:LAKEPORT_RELEASE_BASE_URL } else { "https://github.com/lakeport-dev/lakeport/releases/download" }),
  [switch]$NoModifyPath,
  [switch]$Setup,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Get-LakeportTarget {
  $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
  if ($arch -eq "x64" -or $env:PROCESSOR_ARCHITECTURE -eq "AMD64") {
    return "win32-x64"
  }
  throw "Lakeport: unsupported Windows architecture '$arch'. Prebuilt Windows binaries currently target win32-x64."
}

function Fetch-Asset {
  param([string]$Url, [string]$Destination)
  if ($Url.StartsWith("file://")) {
    $localPath = [System.Uri]::new($Url).LocalPath
    Copy-Item -Path $localPath -Destination $Destination -Force
  } elseif (Test-Path -LiteralPath $Url) {
    Copy-Item -Path $Url -Destination $Destination -Force
  } else {
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
  }
}

$target = Get-LakeportTarget
$installBin = Join-Path $InstallRoot "bin"
$baseTrimmed = $ReleaseBaseUrl.TrimEnd("/")

if ($Version -eq "latest") {
  $baseUrl = "$baseTrimmed/latest"
  $archiveName = "lakeport-$target.zip"
} else {
  $baseUrl = "$baseTrimmed/$Version"
  $archiveName = "lakeport-$Version-$target.zip"
}

$archiveUrl = "$baseUrl/$archiveName"
$checksumsUrl = "$baseUrl/SHA256SUMS.txt"

Write-Host "Lakeport Installer (Windows)"
Write-Host "  Platform:    $target"
Write-Host "  Version:     $Version"
Write-Host "  Archive URL: $archiveUrl"
Write-Host "  Install dir: $installBin"

if ($DryRun) {
  Write-Host "  Mode:        dry-run (no files downloaded or modified)"
  exit 0
}

$staging = Join-Path ([System.IO.Path]::GetTempPath()) ("lakeport-install-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $staging -Force | Out-Null

try {
  $checksumsPath = Join-Path $staging "SHA256SUMS.txt"
  $archivePath = Join-Path $staging $archiveName

  Write-Host "Downloading checksums and release archive..."
  Fetch-Asset -Url $checksumsUrl -Destination $checksumsPath
  Fetch-Asset -Url $archiveUrl -Destination $archivePath

  $expectedSha = $null
  foreach ($line in (Get-Content -Path $checksumsPath)) {
    if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
      $hash = $Matches[1].ToLowerInvariant()
      $entryName = [System.IO.Path]::GetFileName($Matches[2])
      if ($entryName -eq $archiveName) {
        $expectedSha = $hash
        break
      }
    }
  }

  if (-not $expectedSha -or $expectedSha -eq ("0" * 64)) {
    throw "Lakeport install: missing or invalid SHA-256 entry for $archiveName in SHA256SUMS.txt"
  }

  $actualSha = (Get-FileHash -Path $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actualSha -ne $expectedSha) {
    throw "Lakeport install: SHA-256 verification FAILED for $archiveName`n  expected: $expectedSha`n  actual:   $actualSha"
  }
  Write-Host "SHA-256 verified: $actualSha"

  # Validate zip entries against Zip Slip before extraction
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($archivePath)
  try {
    foreach ($entry in $zip.Entries) {
      $norm = $entry.FullName.Replace("\", "/")
      if ($norm.StartsWith("/") -or $norm.Contains("..") -or ($norm -match '^[A-Za-z]:')) {
        throw "Lakeport install: unsafe zip entry rejected: $($entry.FullName)"
      }
    }
  } finally {
    $zip.Dispose()
  }

  $extractDir = Join-Path $staging "extract"
  Expand-Archive -Path $archivePath -DestinationPath $extractDir -Force

  New-Item -ItemType Directory -Path $installBin -Force | Out-Null
  $installLib = Join-Path $InstallRoot "lib"
  New-Item -ItemType Directory -Path $installLib -Force | Out-Null

  $srcLib = Join-Path $extractDir "lib"
  if (Test-Path $srcLib) {
    Get-ChildItem -Path $srcLib -File | ForEach-Object {
      Copy-Item -Path $_.FullName -Destination (Join-Path $installLib $_.Name) -Force
    }
  }

  foreach ($exe in @("lakeport.exe", "lakeport-init.exe")) {
    $srcExe = Join-Path (Join-Path $extractDir "bin") $exe
    if (Test-Path $srcExe) {
      Copy-Item -Path $srcExe -Destination (Join-Path $installBin $exe) -Force
    }
  }

  $lakeportExe = Join-Path $installBin "lakeport.exe"
  if (-not (Test-Path $lakeportExe)) {
    throw "Lakeport install: archive did not contain bin/lakeport.exe"
  }

  if (-not $NoModifyPath) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $segments = if ($userPath) { $userPath.Split(";") } else { @() }
    if ($segments -notcontains $installBin) {
      $newPath = if ($userPath) { "$userPath;$installBin" } else { $installBin }
      [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
      Write-Host "Added $installBin to User PATH (restart terminal to take effect)"
    }
  }

  $ver = & $lakeportExe --version
  Write-Host ""
  Write-Host "Installed: $ver"

  if ($Setup) {
    & $lakeportExe setup --web
  }

  Write-Host ""
  Write-Host "Next steps:"
  Write-Host "  lakeport doctor"
  Write-Host "  lakeport setup --web"
  Write-Host "  lakeport init my-app --template default"
} finally {
  if (Test-Path $staging) {
    Remove-Item -Path $staging -Recurse -Force -ErrorAction SilentlyContinue
  }
}
