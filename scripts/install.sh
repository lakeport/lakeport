#!/usr/bin/env bash
set -euo pipefail

# Lakeport one-liner installer for macOS and Linux
# Usage:
#   curl -fsSL https://lakeport.dev/install.sh | sh
#   curl -fsSL https://lakeport.dev/install.sh | sh -s -- --version v1.0.0 --setup

LAKEPORT_VERSION="${LAKEPORT_VERSION:-latest}"
LAKEPORT_INSTALL_ROOT="${LAKEPORT_INSTALL_ROOT:-$HOME/.lakeport}"
LAKEPORT_INSTALL_DIR="${LAKEPORT_INSTALL_DIR:-$LAKEPORT_INSTALL_ROOT/bin}"
LAKEPORT_RELEASE_BASE_URL="${LAKEPORT_RELEASE_BASE_URL:-https://github.com/lakeport-dev/lakeport/releases/download}"
MODIFY_PATH=1
RUN_SETUP=0
DRY_RUN=0
SETUP_ARGS="--web"

usage() {
  cat <<'EOF'
Lakeport Installer (macOS & Linux)

Usage:
  install.sh [options]

Options:
  --version <ver>       Release tag to install (e.g. v1.0.0, default: latest)
  --dir <path>          Install root directory (default: ~/.lakeport, binaries in <dir>/bin)
  --base-url <url>      Override release download base URL (supports file:// for offline testing)
  --no-modify-path      Do not modify shell profile PATH
  --setup [flags]       Run `lakeport setup` after install (default: --web)
  --dry-run             Print detected platform, URLs, and actions without modifying disk
  --help, -h            Show this help message

Environment variables:
  LAKEPORT_VERSION, LAKEPORT_INSTALL_ROOT, LAKEPORT_INSTALL_DIR, LAKEPORT_RELEASE_BASE_URL
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) LAKEPORT_VERSION="${2:?missing version}"; shift 2 ;;
    --version=*) LAKEPORT_VERSION="${1#*=}"; shift ;;
    --dir) LAKEPORT_INSTALL_ROOT="${2:?missing dir}"; LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"; shift 2 ;;
    --dir=*) LAKEPORT_INSTALL_ROOT="${1#*=}"; LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"; shift ;;
    --base-url) LAKEPORT_RELEASE_BASE_URL="${2:?missing url}"; shift 2 ;;
    --base-url=*) LAKEPORT_RELEASE_BASE_URL="${1#*=}"; shift ;;
    --no-modify-path) MODIFY_PATH=0; shift ;;
    --setup|--bootstrap) RUN_SETUP=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "lakeport install: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

detect_platform() {
  local raw_os raw_arch os arch
  raw_os="$(uname -s)"
  raw_arch="$(uname -m)"

  case "$raw_os" in
    Linux) os="linux" ;;
    Darwin) os="darwin" ;;
    *)
      echo "lakeport install: unsupported OS '$raw_os' (use install.ps1 on Windows)" >&2
      exit 2
      ;;
  esac

  case "$raw_arch" in
    x86_64|amd64) arch="x64" ;;
    aarch64|arm64) arch="arm64" ;;
    *)
      echo "lakeport install: unsupported CPU architecture '$raw_arch'" >&2
      exit 2
      ;;
  esac

  # Detect macOS Rosetta 2 running x86_64 shell on Apple Silicon
  if [[ "$os" == "darwin" && "$arch" == "x64" ]]; then
    if [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == "1" ]]; then
      echo "Note: Rosetta 2 detected on Apple Silicon; selecting native darwin-arm64 binary." >&2
      arch="arm64"
    fi
  fi

  echo "${os}-${arch}"
}

sha256_file() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    echo "lakeport install: neither sha256sum nor shasum found; cannot verify checksum" >&2
    exit 1
  fi
}

fetch_file() {
  local url="$1"
  local dst="$2"
  if [[ "$url" == file://* ]]; then
    local src="${url#file://}"
    cp "$src" "$dst"
  elif [[ -f "$url" ]]; then
    cp "$url" "$dst"
  else
    curl -fsSL --retry 3 --connect-timeout 15 -o "$dst" "$url"
  fi
}

validate_tar_safe() {
  local archive="$1"
  local member
  while IFS= read -r member; do
    [[ -z "$member" ]] && continue
    if [[ "$member" == /* || "$member" == \\* || "$member" == *".."* ]]; then
      echo "lakeport install: unsafe tar entry rejected: $member" >&2
      exit 1
    fi
  done < <(tar -tzf "$archive")
}

TARGET="$(detect_platform)"
VERSION_SEG="$LAKEPORT_VERSION"
if [[ "$VERSION_SEG" == "latest" ]]; then
  BASE_URL="${LAKEPORT_RELEASE_BASE_URL%/}/latest"
  ARCHIVE_NAME="lakeport-${TARGET}.tar.gz"
else
  BASE_URL="${LAKEPORT_RELEASE_BASE_URL%/}/${VERSION_SEG}"
  ARCHIVE_NAME="lakeport-${VERSION_SEG}-${TARGET}.tar.gz"
fi
ARCHIVE_URL="${BASE_URL}/${ARCHIVE_NAME}"
CHECKSUMS_URL="${BASE_URL}/SHA256SUMS.txt"

echo "Lakeport Installer"
echo "  Platform:    $TARGET"
echo "  Version:     $LAKEPORT_VERSION"
echo "  Archive URL: $ARCHIVE_URL"
echo "  Install dir: $LAKEPORT_INSTALL_DIR"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "  Mode:        dry-run (no files downloaded or modified)"
  exit 0
fi

# Disk-backed staging directory (never /dev/shm)
CACHE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tmp"
STAGING_BASE="${TMPDIR:-$CACHE_BASE}"
if [[ "$STAGING_BASE" == /dev/shm* ]]; then
  STAGING_BASE="$CACHE_BASE"
fi
mkdir -p "$STAGING_BASE"
STAGING="$(mktemp -d "$STAGING_BASE/lakeport-install.XXXXXX")"
cleanup() { rm -rf "$STAGING"; }
trap cleanup EXIT

echo "Downloading checksums and release archive..."
fetch_file "$CHECKSUMS_URL" "$STAGING/SHA256SUMS.txt"
fetch_file "$ARCHIVE_URL" "$STAGING/$ARCHIVE_NAME"

EXPECTED_SHA="$(awk -v name="$ARCHIVE_NAME" '
  {
    f = $2
    sub(/^\*/, "", f)
    sub(/^.*\//, "", f)
    if (f == name) { print tolower($1); exit }
  }
' "$STAGING/SHA256SUMS.txt")"

if [[ -z "$EXPECTED_SHA" || ! "$EXPECTED_SHA" =~ ^[0-9a-f]{64}$ || "$EXPECTED_SHA" == "0000000000000000000000000000000000000000000000000000000000000000" ]]; then
  echo "lakeport install: missing or invalid SHA-256 entry for $ARCHIVE_NAME in SHA256SUMS.txt" >&2
  exit 1
fi

ACTUAL_SHA="$(sha256_file "$STAGING/$ARCHIVE_NAME" | tr '[:upper:]' '[:lower:]')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  echo "lakeport install: SHA-256 verification FAILED for $ARCHIVE_NAME" >&2
  echo "  expected: $EXPECTED_SHA" >&2
  echo "  actual:   $ACTUAL_SHA" >&2
  exit 1
fi
echo "SHA-256 verified: $ACTUAL_SHA"

validate_tar_safe "$STAGING/$ARCHIVE_NAME"
mkdir -p "$STAGING/extract"
tar -xzf "$STAGING/$ARCHIVE_NAME" -C "$STAGING/extract"

# Atomic promotion into $LAKEPORT_INSTALL_ROOT/{bin,lib}
LIB_DIR="$(dirname "$LAKEPORT_INSTALL_DIR")/lib"
mkdir -p "$LAKEPORT_INSTALL_DIR" "$LIB_DIR"

if [[ -d "$STAGING/extract/lib" ]]; then
  for f in "$STAGING/extract/lib/"*; do
    [[ -f "$f" ]] || continue
    cp -f "$f" "$LIB_DIR/$(basename "$f").tmp"
    mv -f "$LIB_DIR/$(basename "$f").tmp" "$LIB_DIR/$(basename "$f")"
  done
fi

for bin_name in lakeport lakeport-init; do
  if [[ -f "$STAGING/extract/bin/$bin_name" ]]; then
    cp -f "$STAGING/extract/bin/$bin_name" "$LAKEPORT_INSTALL_DIR/${bin_name}.tmp"
    chmod +x "$LAKEPORT_INSTALL_DIR/${bin_name}.tmp"
    mv -f "$LAKEPORT_INSTALL_DIR/${bin_name}.tmp" "$LAKEPORT_INSTALL_DIR/$bin_name"
  fi
done

if [[ ! -x "$LAKEPORT_INSTALL_DIR/lakeport" ]]; then
  echo "lakeport install: archive did not contain bin/lakeport" >&2
  exit 1
fi

if [[ "$MODIFY_PATH" == "1" ]]; then
  SHELL_NAME="$(basename "${SHELL:-sh}")"
  EXPORT_LINE="export PATH=\"$LAKEPORT_INSTALL_DIR:\$PATH\""
  PROFILE_FILE=""
  case "$SHELL_NAME" in
    zsh) PROFILE_FILE="$HOME/.zshrc" ;;
    bash) PROFILE_FILE="$HOME/.bashrc" ;;
    fish)
      PROFILE_FILE="$HOME/.config/fish/config.fish"
      EXPORT_LINE="fish_add_path \"$LAKEPORT_INSTALL_DIR\""
      ;;
    *) PROFILE_FILE="$HOME/.profile" ;;
  esac
  if [[ -n "$PROFILE_FILE" ]]; then
    mkdir -p "$(dirname "$PROFILE_FILE")"
    if [[ ! -f "$PROFILE_FILE" ]] || ! grep -Fq "$LAKEPORT_INSTALL_DIR" "$PROFILE_FILE"; then
      printf '\n# Lakeport CLI\n%s\n' "$EXPORT_LINE" >> "$PROFILE_FILE"
      echo "Updated PATH in $PROFILE_FILE"
    fi
  fi
fi

echo ""
echo "Installed: $("$LAKEPORT_INSTALL_DIR/lakeport" --version)"

if [[ "$RUN_SETUP" == "1" ]]; then
  echo "Running lakeport setup $SETUP_ARGS..."
  "$LAKEPORT_INSTALL_DIR/lakeport" setup $SETUP_ARGS
fi

echo ""
echo "Next steps:"
echo "  export PATH=\"$LAKEPORT_INSTALL_DIR:\$PATH\""
echo "  lakeport doctor"
echo "  lakeport setup --web"
echo "  lakeport init my-app --template default"
