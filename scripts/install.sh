#!/bin/sh
set -eu

# Lakeport one-liner installer for macOS and Linux (POSIX sh compatible: sh, dash, bash)
# Usage:
#   curl -fsSL https://lakeport.dev/install.sh | sh
#   curl -fsSL https://lakeport.dev/install.sh | sh -s -- --version v1.0.0 --setup
#   sh scripts/install.sh --rollback --dir ~/.lakeport
#
# Trust note:
#   SHA256SUMS.txt downloaded from the same release authority verifies archive
#   byte integrity (detecting corruption/truncation), not independent publisher
#   cryptographic authenticity (detached signature verification is not yet active).

DEFAULT_RELEASE_BASE_URL="https://github.com/lakeport/lakeport/releases"

LAKEPORT_VERSION="${LAKEPORT_VERSION:-latest}"
LAKEPORT_INSTALL_ROOT="${LAKEPORT_INSTALL_ROOT:-$HOME/.lakeport}"
LAKEPORT_INSTALL_DIR_WAS_SET=0
if [ -n "${LAKEPORT_INSTALL_DIR:-}" ]; then
  LAKEPORT_INSTALL_DIR_WAS_SET=1
else
  LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"
fi
LAKEPORT_RELEASE_BASE_URL="${LAKEPORT_RELEASE_BASE_URL:-$DEFAULT_RELEASE_BASE_URL}"
MODIFY_PATH=1
RUN_SETUP=0
DRY_RUN=0
ROLLBACK_MODE=0
SETUP_ARGS="--web"

STAGING=""
LOCK_DIR=""
LOCK_HELD=0
TX_JOURNAL=""
TX_ACTIVE=0
TX_GEN_DIR=""
TX_LEGACY_SNAPSHOT=""
TX_BACKUP_BIN=""
TX_BACKUP_LIB=""
TX_PREV_TARGET=""
TX_MODE=""
TX_MODEB_BACKUPS=""
CLEANUP_DONE=0

usage() {
  cat <<'EOF'
Lakeport Installer (macOS & Linux, POSIX sh compatible)

Usage:
  install.sh [options]
  curl -fsSL https://lakeport.dev/install.sh | sh
  curl -fsSL https://lakeport.dev/install.sh | sh -s -- [options]

Options:
  --version <ver>        Release tag to install (e.g. v1.0.0, default: latest)
  --dir <path>           Install root directory (default: ~/.lakeport, binaries in <dir>/bin)
  --base-url <url>       Override release base URL (supports https://, http://, and file://)
  --no-modify-path       Do not modify shell profile PATH
  --setup                Run `lakeport setup --web` after verified activation
  --setup=<flags>        Run `lakeport setup <flags>` after verified activation
  --setup-args <flags>   Set flags for `lakeport setup` (implies --setup)
  --bootstrap            Alias for --setup
  --rollback             Atomically switch back to the recorded previous generation
  --dry-run              Print detected platform, URLs, and actions without modifying disk
  --help, -h             Show this help message

Environment variables:
  LAKEPORT_VERSION, LAKEPORT_INSTALL_ROOT, LAKEPORT_INSTALL_DIR, LAKEPORT_RELEASE_BASE_URL

Trust boundary:
  SHA256SUMS.txt from the release host verifies download byte integrity only;
  independent publisher signature verification is not performed by this script.
EOF
}

die() {
  printf 'lakeport install: %s\n' "$*" >&2
  exit 1
}

die_usage() {
  printf 'lakeport install: %s\n' "$*" >&2
  usage >&2
  exit 2
}

strip_trailing_slashes() {
  _sts_val="$1"
  while [ "$_sts_val" != "/" ]; do
    case "$_sts_val" in
      */) _sts_val="${_sts_val%/}" ;;
      *) break ;;
    esac
  done
  printf '%s' "$_sts_val"
}

validate_version_token() {
  _v="$1"
  [ -n "$_v" ] || die_usage "version cannot be empty"
  if [ "$_v" = "latest" ]; then
    return 0
  fi
  case "$_v" in
    *"/"*|*"\\"*|*".."*|*" "*|*"	"*|*"
"*)
      die_usage "invalid version '$_v'"
      ;;
  esac
  case "$_v" in
    [A-Za-z0-9]*)
      case "$_v" in
        *[!A-Za-z0-9._+-]*)
          die_usage "invalid version '$_v'"
          ;;
      esac
      ;;
    *)
      die_usage "invalid version '$_v'"
      ;;
  esac
}

is_valid_sha256() {
  _s="$1"
  [ "${#_s}" -eq 64 ] || return 1
  case "$_s" in
    *[!0-9a-fA-F]*) return 1 ;;
    0000000000000000000000000000000000000000000000000000000000000000) return 1 ;;
  esac
  return 0
}

to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --version)
        [ $# -ge 2 ] || die_usage "missing value for --version"
        LAKEPORT_VERSION="$2"
        shift 2
        ;;
      --version=*)
        LAKEPORT_VERSION="${1#*=}"
        shift
        ;;
      --dir)
        [ $# -ge 2 ] || die_usage "missing value for --dir"
        LAKEPORT_INSTALL_ROOT="$2"
        LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"
        LAKEPORT_INSTALL_DIR_WAS_SET=0
        shift 2
        ;;
      --dir=*)
        LAKEPORT_INSTALL_ROOT="${1#*=}"
        LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"
        LAKEPORT_INSTALL_DIR_WAS_SET=0
        shift
        ;;
      --base-url)
        [ $# -ge 2 ] || die_usage "missing value for --base-url"
        LAKEPORT_RELEASE_BASE_URL="$2"
        shift 2
        ;;
      --base-url=*)
        LAKEPORT_RELEASE_BASE_URL="${1#*=}"
        shift
        ;;
      --no-modify-path)
        MODIFY_PATH=0
        shift
        ;;
      --setup|--bootstrap)
        RUN_SETUP=1
        shift
        ;;
      --setup=*)
        RUN_SETUP=1
        SETUP_ARGS="${1#*=}"
        shift
        ;;
      --setup-args)
        [ $# -ge 2 ] || die_usage "missing value for --setup-args"
        RUN_SETUP=1
        SETUP_ARGS="$2"
        shift 2
        ;;
      --setup-args=*)
        RUN_SETUP=1
        SETUP_ARGS="${1#*=}"
        shift
        ;;
      --rollback)
        ROLLBACK_MODE=1
        shift
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      --help|-h)
        usage
        exit 0
        ;;
      *)
        die_usage "unknown option '$1'"
        ;;
    esac
  done

  validate_version_token "$LAKEPORT_VERSION"
  [ -n "$LAKEPORT_INSTALL_ROOT" ] || die_usage "install root cannot be empty"
  LAKEPORT_INSTALL_ROOT="$(strip_trailing_slashes "$LAKEPORT_INSTALL_ROOT")"
  [ "$LAKEPORT_INSTALL_ROOT" != "/" ] || die_usage "refusing '/' as install root"
  if [ "$LAKEPORT_INSTALL_DIR_WAS_SET" -eq 0 ]; then
    LAKEPORT_INSTALL_DIR="$LAKEPORT_INSTALL_ROOT/bin"
  else
    LAKEPORT_INSTALL_DIR="$(strip_trailing_slashes "$LAKEPORT_INSTALL_DIR")"
  fi
  [ -n "$LAKEPORT_INSTALL_DIR" ] && [ "$LAKEPORT_INSTALL_DIR" != "/" ] || die_usage "invalid install dir"
}

detect_platform() {
  _raw_os="$(uname -s)"
  _raw_arch="$(uname -m)"

  case "$_raw_os" in
    Linux) _os="linux" ;;
    Darwin) _os="darwin" ;;
    *)
      printf "lakeport install: unsupported OS '%s' (use install.ps1 on Windows)\n" "$_raw_os" >&2
      exit 2
      ;;
  esac

  case "$_raw_arch" in
    x86_64|amd64) _arch="x64" ;;
    aarch64|arm64) _arch="arm64" ;;
    *)
      printf "lakeport install: unsupported CPU architecture '%s'\n" "$_raw_arch" >&2
      exit 2
      ;;
  esac

  # Detect macOS Rosetta 2 running x86_64 shell on Apple Silicon
  if [ "$_os" = "darwin" ] && [ "$_arch" = "x64" ]; then
    _translated="$(sysctl -n sysctl.proc_translated 2>/dev/null || printf '0')"
    if [ "$_translated" = "1" ]; then
      printf '%s\n' "Note: Rosetta 2 detected on Apple Silicon; selecting native darwin-arm64 binary." >&2
      _arch="arm64"
    fi
  fi

  printf '%s-%s\n' "$_os" "$_arch"
}

sha256_file() {
  _file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$_file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$_file" | awk '{print $1}'
  else
    die "neither sha256sum nor shasum found; cannot verify checksum"
  fi
}

resolve_release_urls() {
  _target="$1"
  _ver="$2"
  _raw_base="$(strip_trailing_slashes "$3")"

  if [ "$_ver" = "latest" ]; then
    ARCHIVE_NAME="lakeport-${_target}.tar.gz"
  else
    ARCHIVE_NAME="lakeport-${_ver}-${_target}.tar.gz"
  fi

  # Check local file:// or local directory paths first so both versioned and flat
  # package-cli.sh output directories work reliably offline.
  _local_dir=""
  case "$_raw_base" in
    file://*)
      _local_dir="${_raw_base#file://}"
      _local_dir="$(strip_trailing_slashes "$_local_dir")"
      ;;
    http://*|https://*)
      _local_dir=""
      ;;
    *)
      if [ -d "$_raw_base" ]; then
        _local_dir="$_raw_base"
      fi
      ;;
  esac

  if [ -n "$_local_dir" ]; then
    _resolved_local=""
    if [ "$_ver" = "latest" ]; then
      if [ -f "$_local_dir/latest/download/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir/latest/download"
      elif [ -f "$_local_dir/latest/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir/latest"
      elif [ -f "$_local_dir/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir"
      else
        _resolved_local="$_local_dir/latest"
      fi
    else
      if [ -f "$_local_dir/download/$_ver/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir/download/$_ver"
      elif [ -f "$_local_dir/$_ver/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir/$_ver"
      elif [ -f "$_local_dir/$ARCHIVE_NAME" ]; then
        _resolved_local="$_local_dir"
      else
        _resolved_local="$_local_dir/$_ver"
      fi
    fi
    case "$_raw_base" in
      file://*)
        BASE_URL="file://${_resolved_local}"
        ;;
      *)
        BASE_URL="$_resolved_local"
        ;;
    esac
  else
    # Remote HTTP/HTTPS URL construction:
    # - GitHub Releases root (.../releases):
    #     latest  -> .../releases/latest/download/<archive>
    #     explicit -> .../releases/download/<ver>/<archive>
    # - Legacy .../releases/download base:
    #     latest  -> normalized to .../releases/latest/download/<archive>
    #     explicit -> .../releases/download/<ver>/<archive>
    # - Generic custom mirror:
    #     latest  -> <base>/latest/<archive>
    #     explicit -> <base>/<ver>/<archive>
    case "$_raw_base" in
      */releases)
        if [ "$_ver" = "latest" ]; then
          BASE_URL="${_raw_base}/latest/download"
        else
          BASE_URL="${_raw_base}/download/${_ver}"
        fi
        ;;
      */releases/download)
        if [ "$_ver" = "latest" ]; then
          BASE_URL="${_raw_base%/download}/latest/download"
        else
          BASE_URL="${_raw_base}/${_ver}"
        fi
        ;;
      *)
        if [ "$_ver" = "latest" ]; then
          BASE_URL="${_raw_base}/latest"
        else
          BASE_URL="${_raw_base}/${_ver}"
        fi
        ;;
    esac
  fi

  ARCHIVE_URL="${BASE_URL}/${ARCHIVE_NAME}"
  CHECKSUMS_URL="${BASE_URL}/SHA256SUMS.txt"
}

fetch_file() {
  _url="$1"
  _dst="$2"
  case "$_url" in
    file://*)
      _src="${_url#file://}"
      [ -f "$_src" ] || die "local file not found: $_src"
      cp -f "$_src" "$_dst"
      ;;
    http://*|https://*)
      command -v curl >/dev/null 2>&1 || die "curl is required for remote downloads"
      curl -fsSL --proto '=https,http' --proto-redir '=https,http' \
        --retry 3 --connect-timeout 15 -o "$_dst" "$_url" \
        || die "failed to download $_url"
      ;;
    *)
      [ -f "$_url" ] || die "source file not found: $_url"
      cp -f "$_url" "$_dst"
      ;;
  esac
  [ -s "$_dst" ] || die "downloaded file is empty: $_url"
}

parse_expected_sha256() {
  _sums_file="$1"
  _target_name="$2"
  _matches_file="$STAGING/sha-matches.txt"

  awk -v name="$_target_name" '
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    {
      sha = tolower($1)
      f = $2
      sub(/^\*/, "", f)
      sub(/^\.\//, "", f)
      if (f == name) {
        print sha
      } else {
        base = f
        sub(/^.*\//, "", base)
        if (base == name) {
          print sha
        }
      }
    }
  ' "$_sums_file" > "$_matches_file"

  _match_count="$(wc -l < "$_matches_file" | tr -d '[:space:]')"
  if [ "$_match_count" -eq 0 ]; then
    die "missing SHA-256 entry for $_target_name in SHA256SUMS.txt"
  fi

  _unique_count="$(sort -u "$_matches_file" | wc -l | tr -d '[:space:]')"
  if [ "$_unique_count" -ne 1 ]; then
    die "conflicting duplicate SHA-256 entries for $_target_name in SHA256SUMS.txt"
  fi

  _sha="$(head -n 1 "$_matches_file")"
  is_valid_sha256 "$_sha" || die "invalid SHA-256 entry '$_sha' for $_target_name in SHA256SUMS.txt"
  printf '%s' "$_sha"
}

validate_tar_safe() {
  _archive="$1"
  _names_file="$STAGING/tar-names.txt"
  _verbose_file="$STAGING/tar-verbose.txt"
  _norm_file="$STAGING/tar-norm.txt"

  if ! tar -tzf "$_archive" > "$_names_file" 2>"$STAGING/tar-err.txt"; then
    die "corrupt or truncated tar.gz archive: $(cat "$STAGING/tar-err.txt")"
  fi
  if ! tar -tvzf "$_archive" > "$_verbose_file" 2>"$STAGING/tar-err.txt"; then
    die "failed to inspect tar.gz archive entries: $(cat "$STAGING/tar-err.txt")"
  fi

  _n_names="$(wc -l < "$_names_file" | tr -d '[:space:]')"
  _n_verbose="$(wc -l < "$_verbose_file" | tr -d '[:space:]')"
  if [ "$_n_names" -eq 0 ]; then
    die "archive is empty"
  fi
  if [ "$_n_names" -ne "$_n_verbose" ]; then
    die "archive contains malformed entry names (line-count mismatch; possible embedded newline)"
  fi

  # 1. Inspect entry types and mode bits from verbose listing BEFORE extracting any bytes.
  #    Only regular files ('-') and directories ('d') without setuid/setgid/sticky bits are allowed.
  #    Symlinks ('l'), hardlinks ('h'), FIFOs ('p'), devices ('b'/'c'), sockets ('s') are rejected.
  while IFS= read -r _vline; do
    [ -n "$_vline" ] || continue
    _mode="$(printf '%s' "$_vline" | awk '{print $1}')"
    [ "${#_mode}" -ge 10 ] || die "unrecognized tar entry mode: $_vline"
    _tchar="$(printf '%s' "$_mode" | cut -c1)"
    case "$_tchar" in
      -|d) ;;
      l) die "unsafe tar symlink entry rejected: $_vline" ;;
      h) die "unsafe tar hardlink entry rejected: $_vline" ;;
      b|c|p|s) die "unsafe tar special-file entry rejected: $_vline" ;;
      *) die "unsupported tar entry type '$_tchar' rejected: $_vline" ;;
    esac
    _perms="$(printf '%s' "$_mode" | cut -c2-10)"
    case "$_perms" in
      *[sStT]*)
        die "unsafe setuid/setgid/sticky tar entry rejected: $_vline"
        ;;
      *[!rwx-]*)
        die "unexpected tar permission bits '$_perms' rejected: $_vline"
        ;;
    esac
    # Extra defense against BSD/GNU tar hardlink lines even if mode char varied
    case "$_vline" in
      *" link to "*)
        die "unsafe tar hardlink entry rejected: $_vline"
        ;;
    esac
  done < "$_verbose_file"

  # 2. Inspect entry paths for traversal, absolute paths, drive letters, backslashes,
  #    duplicates, and unexpected top-level destinations.
  : > "$_norm_file"
  while IFS= read -r _member; do
    [ -n "$_member" ] || continue
    if printf '%s' "$_member" | LC_ALL=C grep -q '[[:cntrl:]]'; then
      die "unsafe control character in tar path rejected"
    fi
    case "$_member" in
      /*|\\*|*"\\"*|*"//"*|*"/./"*|*"/.")
        die "unsafe tar path rejected: $_member"
        ;;
      [A-Za-z]:*)
        die "unsafe tar drive-prefixed path rejected: $_member"
        ;;
      ".."|"../"*|*"/.."|*"/../"*)
        die "unsafe tar traversal entry rejected: $_member"
        ;;
    esac

    # Normalize optional leading ./ and trailing /
    _norm="$_member"
    while :; do
      case "$_norm" in
        ./*) _norm="${_norm#./}" ;;
        *) break ;;
      esac
    done
    while :; do
      case "$_norm" in
        */) _norm="${_norm%/}" ;;
        *) break ;;
      esac
    done

    if [ -z "$_norm" ] || [ "$_norm" = "." ]; then
      continue
    fi

    # Re-check traversal after normalization
    case "$_norm" in
      /*|".."|"../"*|*"/.."|*"/../"*)
        die "unsafe normalized tar path rejected: $_member"
        ;;
    esac

    # Restrict archive contents to expected release layout (bin/, lib/, and root metadata)
    case "$_norm" in
      bin|bin/*|lib|lib/*|checksums.json|manifest.json|MANIFEST.sha256|LICENSE|README.md)
        ;;
      *)
        die "unexpected archive entry outside bin/ and lib/ rejected: $_member"
        ;;
    esac

    printf '%s\n' "$_norm" >> "$_norm_file"
  done < "$_names_file"

  _dup="$(sort "$_norm_file" | uniq -d | head -n 1)"
  if [ -n "$_dup" ]; then
    die "duplicate tar archive entry rejected: $_dup"
  fi
}

extract_tar_safely() {
  _archive="$1"
  _extract_dir="$2"
  mkdir -p "$_extract_dir"

  _tar_extra=""
  if tar --help 2>&1 | grep -q -- '--no-same-owner'; then
    _tar_extra="--no-same-owner"
  fi
  if tar --help 2>&1 | grep -q -- '--no-same-permissions'; then
    _tar_extra="$_tar_extra --no-same-permissions"
  fi

  # shellcheck disable=SC2086
  (umask 022 && tar -xzf "$_archive" $_tar_extra -C "$_extract_dir") \
    || die "failed to extract archive into staging directory"

  # Post-extraction audit: verify zero symlinks, zero special files, and zero multi-linked hardlinks.
  _bad_entry="$(find "$_extract_dir" \( -type l -o \( ! -type f ! -type d \) \) -print | head -n 1)"
  if [ -n "$_bad_entry" ]; then
    die "post-extraction check rejected symlink or special file: $_bad_entry"
  fi
  _hard_entry="$(find "$_extract_dir" -type f -links +1 -print | head -n 1)"
  if [ -n "$_hard_entry" ]; then
    die "post-extraction check rejected hardlinked file: $_hard_entry"
  fi
}

validate_binary_format() {
  _bin="$1"
  _target="$2"

  _hdr="$(head -c 20 "$_bin" | od -An -tx1 | tr '\n' ' ' | awk '{
    for (i = 1; i <= NF; i++) {
      printf "%s%s", (i > 1 ? " " : ""), tolower($i)
    }
  }')"

  _b14="$(printf '%s' "$_hdr" | awk '{print $1" "$2" "$3" "$4}')"
  _b12="$(printf '%s' "$_hdr" | awk '{print $1" "$2}')"

  if [ "$_b14" = "7f 45 4c 46" ]; then
    case "$_target" in
      linux-*) ;;
      *) die "ELF binary in archive does not match target platform '$_target'" ;;
    esac
    _em18="$(printf '%s' "$_hdr" | awk '{print $19}')"
    _em19="$(printf '%s' "$_hdr" | awk '{print $20}')"
    _em_pair="${_em18} ${_em19}"
    case "$_target" in
      linux-x64)
        [ "$_em_pair" = "3e 00" ] || die "ELF machine ($_em_pair) does not match target linux-x64"
        ;;
      linux-arm64)
        [ "$_em_pair" = "b7 00" ] || die "ELF machine ($_em_pair) does not match target linux-arm64"
        ;;
    esac
    if command -v ldd >/dev/null 2>&1; then
      _ldd_out="$(ldd "$_bin" 2>&1 || true)"
      if printf '%s\n' "$_ldd_out" | grep -q 'not found'; then
        die "staged binary '$_bin' has unresolved shared library dependencies: $(printf '%s\n' "$_ldd_out" | grep 'not found' | tr '\n' '; ')"
      fi
    fi
    return 0
  fi

  case "$_b14" in
    "cf fa ed fe"|"fe ed fa cf"|"ce fa ed fe"|"fe ed fa ce"|"ca fe ba be"|"be ba fe ca")
      case "$_target" in
        darwin-*) ;;
        *) die "Mach-O binary in archive does not match target platform '$_target'" ;;
      esac
      if command -v lipo >/dev/null 2>&1; then
        _archs="$(lipo -archs "$_bin" 2>/dev/null || true)"
        if [ -n "$_archs" ]; then
          case "$_target" in
            darwin-arm64)
              case " $_archs " in
                *" arm64 "*) ;;
                *) die "Mach-O architectures '$_archs' do not include arm64 for target darwin-arm64" ;;
              esac
              ;;
            darwin-x64)
              case " $_archs " in
                *" x86_64 "*) ;;
                *) die "Mach-O architectures '$_archs' do not include x86_64 for target darwin-x64" ;;
              esac
              ;;
          esac
        fi
      fi
      return 0
      ;;
  esac

  if [ "$_b12" = "4d 5a" ]; then
    die "Windows PE binary in archive cannot be installed on '$_target'"
  fi
}

validate_in_archive_manifests() {
  _extract_dir="$1"
  _target="$2"
  _ver="$3"
  MANIFEST_ALLOWS_EMPTY_LIB=0

  # 1. Optional MANIFEST.sha256 inside archive: "<64-hex>  <relpath>"
  if [ -f "$_extract_dir/MANIFEST.sha256" ]; then
    _m_count=0
    while IFS= read -r _mline; do
      case "$_mline" in
        ""|"#"*) continue ;;
      esac
      _msha="$(printf '%s' "$_mline" | awk '{print tolower($1)}')"
      _mpath="$(printf '%s' "$_mline" | awk '{print $2}')"
      _mpath="${_mpath#\*}"
      _mpath="${_mpath#./}"
      is_valid_sha256 "$_msha" || die "invalid SHA-256 in archive MANIFEST.sha256: $_mline"
      case "$_mpath" in
        ""|/*|*".."*|*"\\"*) die "unsafe path in archive MANIFEST.sha256: $_mpath" ;;
      esac
      [ -f "$_extract_dir/$_mpath" ] && [ ! -L "$_extract_dir/$_mpath" ] \
        || die "missing required artifact declared in MANIFEST.sha256: $_mpath"
      _mactual="$(to_lower "$(sha256_file "$_extract_dir/$_mpath")")"
      [ "$_mactual" = "$_msha" ] \
        || die "SHA-256 mismatch for $_mpath against archive MANIFEST.sha256"
      _m_count=$((_m_count + 1))
    done < "$_extract_dir/MANIFEST.sha256"
    [ "$_m_count" -gt 0 ] || die "archive MANIFEST.sha256 is empty"
  fi

  # 2. Optional checksums.json inside archive (lakeport.cli-checksums/1 format)
  if [ -f "$_extract_dir/checksums.json" ]; then
    _c_target="$(awk -F'"' '/"target"[[:space:]]*:/ { print $4; exit }' "$_extract_dir/checksums.json")"
    if [ -n "$_c_target" ] && [ "$_c_target" != "$_target" ]; then
      die "archive checksums.json target '$_c_target' does not match host target '$_target'"
    fi
    _c_status="$(awk -F'"' '/"status"[[:space:]]*:/ { print $4; exit }' "$_extract_dir/checksums.json")"
    if [ -n "$_c_status" ] && [ "$_c_status" != "built" ]; then
      die "archive checksums.json status is '$_c_status' (refusing unbuilt artifact)"
    fi
    _c_version="$(awk -F'"' '/"version"[[:space:]]*:/ { print $4; exit }' "$_extract_dir/checksums.json")"
    if [ "$_ver" != "latest" ] && [ -n "$_c_version" ] && [ "$_c_version" != "$_ver" ]; then
      die "archive checksums.json version '$_c_version' does not match requested version '$_ver'"
    fi

    _c_entries="$STAGING/checksums-json-entries.txt"
    awk -F'"' '
      /"files"[[:space:]]*:/ { in_files = 1; next }
      in_files && /\}/ { in_files = 0; next }
      in_files && NF >= 4 {
        print $2 " " tolower($4)
      }
    ' "$_extract_dir/checksums.json" > "$_c_entries"

    _c_file_count=0
    _c_lib_count=0
    while IFS=' ' read -r _cpath _csha; do
      [ -n "$_cpath" ] || continue
      case "$_cpath" in
        /*|*".."*|*"\\"*) die "unsafe path in checksums.json: $_cpath" ;;
      esac
      is_valid_sha256 "$_csha" || die "invalid SHA-256 for $_cpath in checksums.json"
      [ -f "$_extract_dir/$_cpath" ] && [ ! -L "$_extract_dir/$_cpath" ] \
        || die "missing required artifact declared in checksums.json: $_cpath"
      _cactual="$(to_lower "$(sha256_file "$_extract_dir/$_cpath")")"
      [ "$_cactual" = "$_csha" ] \
        || die "SHA-256 mismatch for $_cpath against archive checksums.json"
      _c_file_count=$((_c_file_count + 1))
      case "$_cpath" in
        lib/*) _c_lib_count=$((_c_lib_count + 1)) ;;
      esac
    done < "$_c_entries"
    [ "$_c_file_count" -gt 0 ] || die "archive checksums.json declares no files"
    if [ "$_c_lib_count" -eq 0 ]; then
      MANIFEST_ALLOWS_EMPTY_LIB=1
    fi
  fi
}

validate_candidate_inventory_and_smoke() {
  _extract_dir="$1"
  _target="$2"
  _ver="$3"

  # Required bin/lakeport regular non-empty file
  if [ ! -f "$_extract_dir/bin/lakeport" ] || [ -L "$_extract_dir/bin/lakeport" ] || [ ! -s "$_extract_dir/bin/lakeport" ]; then
    die "archive did not contain a valid non-empty bin/lakeport executable"
  fi
  chmod 755 "$_extract_dir/bin/lakeport"

  # Optional bin/lakeport-init must be a valid non-empty regular file if present
  if [ -e "$_extract_dir/bin/lakeport-init" ] || [ -L "$_extract_dir/bin/lakeport-init" ]; then
    if [ ! -f "$_extract_dir/bin/lakeport-init" ] || [ -L "$_extract_dir/bin/lakeport-init" ] || [ ! -s "$_extract_dir/bin/lakeport-init" ]; then
      die "archive contains invalid bin/lakeport-init entry"
    fi
    chmod 755 "$_extract_dir/bin/lakeport-init"
  fi

  # Required lib/ directory inventory
  if [ ! -d "$_extract_dir/lib" ] || [ -L "$_extract_dir/lib" ]; then
    die "archive is missing required lib/ directory inventory"
  fi

  validate_in_archive_manifests "$_extract_dir" "$_target" "$_ver"

  # On Linux, package-cli.sh bundles runtime shared libraries into lib/ (e.g. libz.so.1, libgcc_s.so.1).
  # Reject archives with an empty Linux lib/ directory unless a verified in-archive checksums.json
  # explicitly declares zero library files.
  case "$_target" in
    linux-*)
      if [ "$MANIFEST_ALLOWS_EMPTY_LIB" -eq 0 ]; then
        _so_found="$(find "$_extract_dir/lib" -maxdepth 1 -type f \( -name '*.so' -o -name '*.so.*' \) -size +0c -print | head -n 1)"
        if [ -z "$_so_found" ]; then
          die "archive is missing required Linux shared library inventory in lib/ (no non-empty *.so* found)"
        fi
      fi
      ;;
  esac

  # Ensure all lib/ files are regular, non-empty, readable files
  _bad_lib="$(find "$_extract_dir/lib" -mindepth 1 \( -type l -o \( ! -type f ! -type d \) \) -print | head -n 1)"
  if [ -n "$_bad_lib" ]; then
    die "archive lib/ contains unsupported entry: $_bad_lib"
  fi
  find "$_extract_dir/lib" -type f -exec chmod 644 {} +

  # Platform / binary format & dynamic linker checks BEFORE executing
  validate_binary_format "$_extract_dir/bin/lakeport" "$_target"
  if [ -f "$_extract_dir/bin/lakeport-init" ]; then
    validate_binary_format "$_extract_dir/bin/lakeport-init" "$_target"
  fi

  # Candidate smoke verification inside isolated staging BEFORE touching installed prefix
  _smoke_err="$STAGING/smoke-err.txt"
  if ! CAND_VERSION_OUT="$("$_extract_dir/bin/lakeport" --version 2>"$_smoke_err")"; then
    die "candidate smoke test failed ('bin/lakeport --version' exited non-zero): $(cat "$_smoke_err")"
  fi
  if [ -z "$CAND_VERSION_OUT" ]; then
    die "candidate smoke test failed ('bin/lakeport --version' produced empty output)"
  fi

  if [ -f "$_extract_dir/bin/lakeport-init" ]; then
    if ! "$_extract_dir/bin/lakeport-init" --help >/dev/null 2>"$_smoke_err"; then
      die "candidate smoke test failed ('bin/lakeport-init --help' exited non-zero): $(cat "$_smoke_err")"
    fi
  fi
}

atomic_replace_symlink() {
  _src_link="$1"
  _dst_link="$2"

  if [ "$(uname -s)" = "Linux" ] && mv --help 2>&1 | grep -q -- '--no-target-directory'; then
    mv -Tf "$_src_link" "$_dst_link"
    return $?
  fi

  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os, sys; os.replace(sys.argv[1], sys.argv[2])' "$_src_link" "$_dst_link"
    return $?
  fi

  if command -v perl >/dev/null 2>&1; then
    perl -e 'rename($ARGV[0], $ARGV[1]) or exit 1' "$_src_link" "$_dst_link"
    return $?
  fi

  # Fallback when neither GNU mv -T, python3, nor perl is available:
  # ln -sfn is non-atomic on some platforms (brief unlink/symlink window).
  _target_val="$(readlink "$_src_link")" || return 1
  ln -sfn "$_target_val" "$_dst_link" || return 1
  rm -f "$_src_link"
  return 0
}

pid_is_alive() {
  _pid="$1"
  case "$_pid" in
    ""|*[!0-9]*) return 1 ;;
  esac
  if kill -0 "$_pid" 2>/dev/null; then
    return 0
  fi
  if ps -p "$_pid" >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

acquire_lock() {
  mkdir -p "$LAKEPORT_INSTALL_ROOT" || die "cannot create install root: $LAKEPORT_INSTALL_ROOT"
  LOCK_DIR="$LAKEPORT_INSTALL_ROOT/.install.lock"

  if mkdir "$LOCK_DIR" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCK_DIR/pid"
    LOCK_HELD=1
    return 0
  fi

  # Brief grace period in case a concurrent process just created LOCK_DIR and is writing pid
  _tries=0
  _lock_pid=""
  while [ "$_tries" -lt 5 ]; do
    if [ -f "$LOCK_DIR/pid" ]; then
      _lock_pid="$(head -n 1 "$LOCK_DIR/pid" 2>/dev/null || true)"
      [ -n "$_lock_pid" ] && break
    fi
    sleep 0.05 2>/dev/null || sleep 1
    _tries=$((_tries + 1))
  done

  if [ -n "$_lock_pid" ]; then
    if pid_is_alive "$_lock_pid"; then
      die "another installation is in progress for $LAKEPORT_INSTALL_ROOT (lock held by PID $_lock_pid)"
    fi
    printf 'lakeport install: recovering stale lock from dead PID %s\n' "$_lock_pid" >&2
    rm -rf "$LOCK_DIR"
    if mkdir "$LOCK_DIR" 2>/dev/null; then
      printf '%s\n' "$$" > "$LOCK_DIR/pid"
      LOCK_HELD=1
      return 0
    fi
  fi

  die "another installation is in progress (lock directory exists: $LOCK_DIR)"
}

release_lock() {
  if [ "$LOCK_HELD" -eq 1 ] && [ -n "$LOCK_DIR" ] && [ -d "$LOCK_DIR" ]; then
    rm -rf "$LOCK_DIR"
    LOCK_HELD=0
  fi
}

recover_interrupted_transaction() {
  _journal="$LAKEPORT_INSTALL_ROOT/.tx-journal"
  # Remove any leftover staging directories or temp symlinks from crashed runs
  rm -rf "$LAKEPORT_INSTALL_ROOT"/releases/.staging.* \
         "$LAKEPORT_INSTALL_ROOT"/.current.next.* \
         "$LAKEPORT_INSTALL_ROOT"/.previous.next.* \
         "$LAKEPORT_INSTALL_ROOT"/.bin.next.* \
         "$LAKEPORT_INSTALL_ROOT"/.lib.next.* 2>/dev/null || true

  [ -f "$_journal" ] || return 0

  printf 'lakeport install: recovering interrupted prior transaction from %s\n' "$_journal" >&2
  _j_mode=""
  _j_backup_bin=""
  _j_backup_lib=""
  _j_gen_dir=""
  _j_legacy_snap=""
  _j_prev_target=""
  while IFS='=' read -r _jk _jv; do
    case "$_jk" in
      MODE) _j_mode="$_jv" ;;
      BACKUP_BIN) _j_backup_bin="$_jv" ;;
      BACKUP_LIB) _j_backup_lib="$_jv" ;;
      GEN_DIR) _j_gen_dir="$_jv" ;;
      LEGACY_SNAP) _j_legacy_snap="$_jv" ;;
      PREV_TARGET) _j_prev_target="$_jv" ;;
    esac
  done < "$_journal"

  if [ "$_j_mode" = "legacy-migration" ]; then
    # Restore legacy real directories if backups are still present
    if [ -n "$_j_backup_bin" ] && [ -d "$_j_backup_bin" ]; then
      if [ -L "$LAKEPORT_INSTALL_ROOT/bin" ] || [ ! -e "$LAKEPORT_INSTALL_ROOT/bin" ]; then
        rm -f "$LAKEPORT_INSTALL_ROOT/bin"
        mv "$_j_backup_bin" "$LAKEPORT_INSTALL_ROOT/bin"
      fi
    fi
    if [ -n "$_j_backup_lib" ] && [ -d "$_j_backup_lib" ]; then
      if [ -L "$LAKEPORT_INSTALL_ROOT/lib" ] || [ ! -e "$LAKEPORT_INSTALL_ROOT/lib" ]; then
        rm -f "$LAKEPORT_INSTALL_ROOT/lib"
        mv "$_j_backup_lib" "$LAKEPORT_INSTALL_ROOT/lib"
      fi
    fi
    if [ -z "$_j_prev_target" ]; then
      rm -f "$LAKEPORT_INSTALL_ROOT/current" "$LAKEPORT_INSTALL_ROOT/previous"
    fi
    if [ -n "$_j_gen_dir" ] && [ -d "$_j_gen_dir" ]; then
      rm -rf "$_j_gen_dir"
    fi
    if [ -n "$_j_legacy_snap" ] && [ -d "$_j_legacy_snap" ]; then
      rm -rf "$_j_legacy_snap"
    fi
  elif [ "$_j_mode" = "steady-swap" ]; then
    if [ -n "$_j_prev_target" ] && [ -d "$LAKEPORT_INSTALL_ROOT/$_j_prev_target" ]; then
      _tmp_cur="$LAKEPORT_INSTALL_ROOT/.current.recover.$$"
      rm -f "$_tmp_cur"
      ln -s "$_j_prev_target" "$_tmp_cur"
      atomic_replace_symlink "$_tmp_cur" "$LAKEPORT_INSTALL_ROOT/current" || rm -f "$_tmp_cur"
    fi
    if [ -n "$_j_gen_dir" ] && [ -d "$_j_gen_dir" ]; then
      _cur_now="$(readlink "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || true)"
      if [ "$LAKEPORT_INSTALL_ROOT/$_cur_now" != "$_j_gen_dir" ]; then
        rm -rf "$_j_gen_dir"
      fi
    fi
  fi

  rm -f "$_journal"
}

rollback_active_transaction() {
  if [ "$TX_ACTIVE" -ne 1 ]; then
    return 0
  fi
  TX_ACTIVE=0
  printf 'lakeport install: rolling back failed activation...\n' >&2

  if [ "$TX_MODE" = "legacy-migration" ]; then
    if [ -L "$LAKEPORT_INSTALL_ROOT/bin" ]; then rm -f "$LAKEPORT_INSTALL_ROOT/bin"; fi
    if [ -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then rm -f "$LAKEPORT_INSTALL_ROOT/lib"; fi
    if [ -n "$TX_BACKUP_BIN" ] && [ -d "$TX_BACKUP_BIN" ] && [ ! -e "$LAKEPORT_INSTALL_ROOT/bin" ]; then
      mv "$TX_BACKUP_BIN" "$LAKEPORT_INSTALL_ROOT/bin" || true
    fi
    if [ -n "$TX_BACKUP_LIB" ] && [ -d "$TX_BACKUP_LIB" ] && [ ! -e "$LAKEPORT_INSTALL_ROOT/lib" ]; then
      mv "$TX_BACKUP_LIB" "$LAKEPORT_INSTALL_ROOT/lib" || true
    fi
    rm -f "$LAKEPORT_INSTALL_ROOT/current" "$LAKEPORT_INSTALL_ROOT/previous"
    if [ -n "$TX_LEGACY_SNAPSHOT" ] && [ -d "$TX_LEGACY_SNAPSHOT" ]; then
      rm -rf "$TX_LEGACY_SNAPSHOT" || true
    fi
  elif [ "$TX_MODE" = "fresh" ]; then
    rm -f "$LAKEPORT_INSTALL_ROOT/bin" "$LAKEPORT_INSTALL_ROOT/lib" "$LAKEPORT_INSTALL_ROOT/current"
  elif [ "$TX_MODE" = "steady-swap" ]; then
    if [ -n "$TX_PREV_TARGET" ] && [ -d "$LAKEPORT_INSTALL_ROOT/$TX_PREV_TARGET" ]; then
      _tmp_rb="$LAKEPORT_INSTALL_ROOT/.current.rollback.$$"
      rm -f "$_tmp_rb"
      if ln -s "$TX_PREV_TARGET" "$_tmp_rb" 2>/dev/null; then
        atomic_replace_symlink "$_tmp_rb" "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || rm -f "$_tmp_rb"
      fi
    fi
  elif [ "$TX_MODE" = "custom-dir" ]; then
    if [ -n "$TX_PREV_TARGET" ] && [ -d "$LAKEPORT_INSTALL_ROOT/$TX_PREV_TARGET" ]; then
      _tmp_rb="$LAKEPORT_INSTALL_ROOT/.current.rollback.$$"
      rm -f "$_tmp_rb"
      if ln -s "$TX_PREV_TARGET" "$_tmp_rb" 2>/dev/null; then
        atomic_replace_symlink "$_tmp_rb" "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || rm -f "$_tmp_rb"
      fi
    else
      rm -f "$LAKEPORT_INSTALL_ROOT/current"
    fi
    for _bname in lakeport lakeport-init; do
      _bak="$LAKEPORT_INSTALL_DIR/.${_bname}.lakeport-bak.$$"
      if [ -e "$_bak" ] || [ -L "$_bak" ]; then
        rm -f "$LAKEPORT_INSTALL_DIR/$_bname"
        mv "$_bak" "$LAKEPORT_INSTALL_DIR/$_bname" || true
      fi
    done
  fi

  if [ -n "$TX_GEN_DIR" ] && [ -d "$TX_GEN_DIR" ]; then
    rm -rf "$TX_GEN_DIR" || true
  fi
  rm -f "$LAKEPORT_INSTALL_ROOT"/.current.next.* \
        "$LAKEPORT_INSTALL_ROOT"/.previous.next.* \
        "$LAKEPORT_INSTALL_ROOT"/.bin.next.* \
        "$LAKEPORT_INSTALL_ROOT"/.lib.next.* 2>/dev/null || true
  if [ -n "$TX_JOURNAL" ] && [ -f "$TX_JOURNAL" ]; then
    rm -f "$TX_JOURNAL" || true
  fi
}

cleanup() {
  _rc=$?
  if [ "$CLEANUP_DONE" -eq 1 ]; then
    return "$_rc"
  fi
  CLEANUP_DONE=1

  if [ "$TX_ACTIVE" -eq 1 ]; then
    rollback_active_transaction
  fi
  if [ -n "$STAGING" ] && [ -d "$STAGING" ]; then
    rm -rf "$STAGING" || true
  fi
  release_lock
  exit "$_rc"
}

on_signal() {
  _sig_rc=130
  trap - EXIT INT TERM HUP
  if [ "$CLEANUP_DONE" -eq 0 ]; then
    CLEANUP_DONE=1
    if [ "$TX_ACTIVE" -eq 1 ]; then
      rollback_active_transaction
    fi
    if [ -n "$STAGING" ] && [ -d "$STAGING" ]; then
      rm -rf "$STAGING" || true
    fi
    release_lock
  fi
  exit "$_sig_rc"
}

has_foreign_files_in_bin() {
  _bdir="$1"
  [ -d "$_bdir" ] || return 1
  for _item in "$_bdir"/* "$_bdir"/.*; do
    [ -e "$_item" ] || [ -L "$_item" ] || continue
    _base="$(basename "$_item")"
    case "$_base" in
      .|..|lakeport|lakeport-init) ;;
      *) return 0 ;;
    esac
  done
  return 1
}

prune_old_generations() {
  _rel_root="$LAKEPORT_INSTALL_ROOT/releases"
  [ -d "$_rel_root" ] || return 0
  _cur_t="$(readlink "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || true)"
  _prev_t="$(readlink "$LAKEPORT_INSTALL_ROOT/previous" 2>/dev/null || true)"
  _cur_base=""
  _prev_base=""
  [ -n "$_cur_t" ] && _cur_base="$(basename "$_cur_t")"
  [ -n "$_prev_t" ] && _prev_base="$(basename "$_prev_t")"

  for _g in "$_rel_root"/*; do
    [ -d "$_g" ] || continue
    _gb="$(basename "$_g")"
    if [ "$_gb" != "$_cur_base" ] && [ "$_gb" != "$_prev_base" ]; then
      rm -rf "$_g"
    fi
  done
}

run_rollback() {
  if [ "$DRY_RUN" -eq 1 ]; then
    _cur_d="$(readlink "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || printf '<none>')"
    _prev_d="$(readlink "$LAKEPORT_INSTALL_ROOT/previous" 2>/dev/null || printf '<none>')"
    printf '%s\n' "Lakeport Installer (Rollback)"
    printf '  Install root: %s\n' "$LAKEPORT_INSTALL_ROOT"
    printf '  Current gen:  %s\n' "$_cur_d"
    printf '  Previous gen: %s\n' "$_prev_d"
    printf '%s\n' "  Mode:         dry-run (no files modified)"
    exit 0
  fi

  trap cleanup EXIT
  trap on_signal INT TERM HUP

  [ -d "$LAKEPORT_INSTALL_ROOT" ] || die "install root does not exist: $LAKEPORT_INSTALL_ROOT"
  acquire_lock
  recover_interrupted_transaction

  if [ ! -L "$LAKEPORT_INSTALL_ROOT/previous" ]; then
    die "no previous generation recorded at $LAKEPORT_INSTALL_ROOT/previous; cannot roll back"
  fi

  _prev_rel="$(readlink "$LAKEPORT_INSTALL_ROOT/previous")"
  _prev_abs="$LAKEPORT_INSTALL_ROOT/$_prev_rel"
  if [ ! -d "$_prev_abs" ] || [ ! -x "$_prev_abs/bin/lakeport" ]; then
    die "previous generation is missing or incomplete: $_prev_abs"
  fi

  # Verify previous generation passes smoke test BEFORE swapping back
  if ! _prev_ver="$("$_prev_abs/bin/lakeport" --version 2>/dev/null)" || [ -z "$_prev_ver" ]; then
    die "previous generation failed smoke check: $_prev_abs/bin/lakeport --version"
  fi

  _cur_rel="$(readlink "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || true)"
  _tmp_cur="$LAKEPORT_INSTALL_ROOT/.current.next.$$"
  rm -f "$_tmp_cur"
  ln -s "$_prev_rel" "$_tmp_cur" || die "failed to stage rollback symlink"
  atomic_replace_symlink "$_tmp_cur" "$LAKEPORT_INSTALL_ROOT/current" \
    || { rm -f "$_tmp_cur"; die "failed to switch current symlink during rollback"; }

  if [ -n "$_cur_rel" ] && [ "$_cur_rel" != "$_prev_rel" ]; then
    _tmp_prev="$LAKEPORT_INSTALL_ROOT/.previous.next.$$"
    rm -f "$_tmp_prev"
    ln -s "$_cur_rel" "$_tmp_prev" || true
    atomic_replace_symlink "$_tmp_prev" "$LAKEPORT_INSTALL_ROOT/previous" || rm -f "$_tmp_prev"
  fi

  # Refresh Mode B per-binary symlinks if bin is a shared directory
  if [ -d "$LAKEPORT_INSTALL_DIR" ] && [ ! -L "$LAKEPORT_INSTALL_DIR" ]; then
    _tmp_b="$LAKEPORT_INSTALL_DIR/.lakeport.next.$$"
    rm -f "$_tmp_b"
    ln -s "$LAKEPORT_INSTALL_ROOT/current/bin/lakeport" "$_tmp_b"
    atomic_replace_symlink "$_tmp_b" "$LAKEPORT_INSTALL_DIR/lakeport"
    if [ -x "$_prev_abs/bin/lakeport-init" ]; then
      _tmp_bi="$LAKEPORT_INSTALL_DIR/.lakeport-init.next.$$"
      rm -f "$_tmp_bi"
      ln -s "$LAKEPORT_INSTALL_ROOT/current/bin/lakeport-init" "$_tmp_bi"
      atomic_replace_symlink "$_tmp_bi" "$LAKEPORT_INSTALL_DIR/lakeport-init"
    elif [ -L "$LAKEPORT_INSTALL_DIR/lakeport-init" ]; then
      rm -f "$LAKEPORT_INSTALL_DIR/lakeport-init"
    fi
  fi

  _restored_ver="$("$LAKEPORT_INSTALL_DIR/lakeport" --version)" \
    || die "post-rollback verification failed"
  release_lock

  printf 'Rolled back to: %s (%s)\n' "$_restored_ver" "$_prev_rel"
  exit 0
}

update_shell_profile() {
  _shell_name="$(basename "${SHELL:-sh}")"
  _export_line="export PATH=\"$LAKEPORT_INSTALL_DIR:\$PATH\""
  _profile_file=""
  case "$_shell_name" in
    zsh) _profile_file="$HOME/.zshrc" ;;
    bash) _profile_file="$HOME/.bashrc" ;;
    fish)
      _profile_file="$HOME/.config/fish/config.fish"
      _export_line="fish_add_path \"$LAKEPORT_INSTALL_DIR\""
      ;;
    *) _profile_file="$HOME/.profile" ;;
  esac
  if [ -n "$_profile_file" ]; then
    mkdir -p "$(dirname "$_profile_file")"
    if [ ! -f "$_profile_file" ] || ! grep -Fq "$LAKEPORT_INSTALL_DIR" "$_profile_file"; then
      printf '\n# Lakeport CLI\n%s\n' "$_export_line" >> "$_profile_file"
      printf 'Updated PATH in %s\n' "$_profile_file"
    fi
  fi
}

main() {
  parse_args "$@"

  if [ "$ROLLBACK_MODE" -eq 1 ]; then
    run_rollback
  fi

  TARGET="$(detect_platform)"
  resolve_release_urls "$TARGET" "$LAKEPORT_VERSION" "$LAKEPORT_RELEASE_BASE_URL"

  printf '%s\n' "Lakeport Installer"
  printf '  Platform:      %s\n' "$TARGET"
  printf '  Version:       %s\n' "$LAKEPORT_VERSION"
  printf '  Checksums URL: %s\n' "$CHECKSUMS_URL"
  printf '  Archive URL:   %s\n' "$ARCHIVE_URL"
  printf '  Install root:  %s\n' "$LAKEPORT_INSTALL_ROOT"
  printf '  Install dir:   %s\n' "$LAKEPORT_INSTALL_DIR"

  if [ "$DRY_RUN" -eq 1 ]; then
    printf '  Modify PATH:   %s\n' "$([ "$MODIFY_PATH" -eq 1 ] && printf 'yes' || printf 'no')"
    if [ "$RUN_SETUP" -eq 1 ]; then
      printf '  Post-install:  lakeport setup %s\n' "$SETUP_ARGS"
    fi
    printf '%s\n' "  Mode:          dry-run (no files downloaded or modified)"
    exit 0
  fi

  trap cleanup EXIT
  trap on_signal INT TERM HUP

  # Disk-backed staging directory (never /dev/shm)
  CACHE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tmp"
  STAGING_BASE="${TMPDIR:-$CACHE_BASE}"
  case "$STAGING_BASE" in
    /dev/shm*) STAGING_BASE="$CACHE_BASE" ;;
  esac
  mkdir -p "$STAGING_BASE"
  STAGING="$(mktemp -d "$STAGING_BASE/lakeport-install.XXXXXX")"

  printf '%s\n' "Downloading checksums and release archive..."
  fetch_file "$CHECKSUMS_URL" "$STAGING/SHA256SUMS.txt"
  fetch_file "$ARCHIVE_URL" "$STAGING/$ARCHIVE_NAME"

  EXPECTED_SHA="$(parse_expected_sha256 "$STAGING/SHA256SUMS.txt" "$ARCHIVE_NAME")"
  ACTUAL_SHA="$(to_lower "$(sha256_file "$STAGING/$ARCHIVE_NAME")")"
  if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    printf 'lakeport install: SHA-256 verification FAILED for %s\n' "$ARCHIVE_NAME" >&2
    printf '  expected: %s\n' "$EXPECTED_SHA" >&2
    printf '  actual:   %s\n' "$ACTUAL_SHA" >&2
    exit 1
  fi
  printf 'SHA-256 verified (download integrity against release SHA256SUMS.txt; publisher signature not verified): %s\n' "$ACTUAL_SHA"

  validate_tar_safe "$STAGING/$ARCHIVE_NAME"
  extract_tar_safely "$STAGING/$ARCHIVE_NAME" "$STAGING/extract"
  validate_candidate_inventory_and_smoke "$STAGING/extract" "$TARGET" "$LAKEPORT_VERSION"

  # All validation and candidate smoke checks passed; now acquire prefix lock and promote.
  acquire_lock
  recover_interrupted_transaction

  mkdir -p "$LAKEPORT_INSTALL_ROOT/releases"
  SHORT_SHA="$(printf '%s' "$ACTUAL_SHA" | cut -c1-12)"
  GEN_ID="${LAKEPORT_VERSION}-${TARGET}-${SHORT_SHA}-$$"
  REL_GEN="releases/${GEN_ID}"
  STAGE_GEN="$LAKEPORT_INSTALL_ROOT/releases/.staging.${GEN_ID}"
  FINAL_GEN="$LAKEPORT_INSTALL_ROOT/${REL_GEN}"

  rm -rf "$STAGE_GEN" "$FINAL_GEN"
  mkdir -p "$STAGE_GEN/bin" "$STAGE_GEN/lib"
  cp -p "$STAGING/extract/bin/lakeport" "$STAGE_GEN/bin/lakeport"
  chmod 755 "$STAGE_GEN/bin/lakeport"
  if [ -f "$STAGING/extract/bin/lakeport-init" ]; then
    cp -p "$STAGING/extract/bin/lakeport-init" "$STAGE_GEN/bin/lakeport-init"
    chmod 755 "$STAGE_GEN/bin/lakeport-init"
  fi
  for _lf in "$STAGING/extract/lib"/*; do
    [ -f "$_lf" ] || continue
    cp -p "$_lf" "$STAGE_GEN/lib/$(basename "$_lf")"
  done
  CLI_SHA="$(to_lower "$(sha256_file "$STAGE_GEN/bin/lakeport")")"
  {
    printf 'version=%s\n' "$LAKEPORT_VERSION"
    printf 'target=%s\n' "$TARGET"
    printf 'archive_sha256=%s\n' "$ACTUAL_SHA"
    printf 'cli_sha256=%s\n' "$CLI_SHA"
  } > "$STAGE_GEN/.lakeport-gen.meta"

  mv "$STAGE_GEN" "$FINAL_GEN" || die "failed to commit immutable generation directory"
  TX_GEN_DIR="$FINAL_GEN"

  # Re-verify smoke from the committed immutable generation directory on the target filesystem
  if ! "$FINAL_GEN/bin/lakeport" --version >/dev/null 2>&1; then
    rm -rf "$FINAL_GEN"
    TX_GEN_DIR=""
    die "immutable generation smoke check failed after staging into $FINAL_GEN"
  fi

  TX_JOURNAL="$LAKEPORT_INSTALL_ROOT/.tx-journal"
  TX_PREV_TARGET="$(readlink "$LAKEPORT_INSTALL_ROOT/current" 2>/dev/null || true)"

  # Decide activation mode:
  # - Standard managed root (bin -> current/bin, lib -> current/lib) when install dir is <root>/bin
  #   and <root>/bin does not hold unrelated foreign executables.
  # - Custom/shared bin directory mode (per-binary symlinks pointing through <root>/current/bin/*)
  #   otherwise, preserving all foreign files untouched.
  USE_CUSTOM_MODE=0
  if [ "$LAKEPORT_INSTALL_DIR" != "$LAKEPORT_INSTALL_ROOT/bin" ]; then
    USE_CUSTOM_MODE=1
  elif [ -d "$LAKEPORT_INSTALL_DIR" ] && [ ! -L "$LAKEPORT_INSTALL_DIR" ]; then
    if has_foreign_files_in_bin "$LAKEPORT_INSTALL_DIR"; then
      USE_CUSTOM_MODE=1
    fi
  fi

  if [ "$USE_CUSTOM_MODE" -eq 1 ]; then
    TX_MODE="custom-dir"
    TX_ACTIVE=1
    mkdir -p "$LAKEPORT_INSTALL_DIR"

    # Snapshot legacy binaries if no current symlink exists yet
    if [ -z "$TX_PREV_TARGET" ] && [ -f "$LAKEPORT_INSTALL_DIR/lakeport" ] && [ ! -L "$LAKEPORT_INSTALL_DIR/lakeport" ]; then
      _leg_id="legacy-$$"
      _leg_dir="$LAKEPORT_INSTALL_ROOT/releases/$_leg_id"
      mkdir -p "$_leg_dir/bin" "$_leg_dir/lib"
      cp -p "$LAKEPORT_INSTALL_DIR/lakeport" "$_leg_dir/bin/lakeport"
      if [ -f "$LAKEPORT_INSTALL_DIR/lakeport-init" ] && [ ! -L "$LAKEPORT_INSTALL_DIR/lakeport-init" ]; then
        cp -p "$LAKEPORT_INSTALL_DIR/lakeport-init" "$_leg_dir/bin/lakeport-init"
      fi
      if [ -d "$LAKEPORT_INSTALL_ROOT/lib" ] && [ ! -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then
        for _olf in "$LAKEPORT_INSTALL_ROOT/lib"/*; do
          [ -f "$_olf" ] || continue
          cp -p "$_olf" "$_leg_dir/lib/$(basename "$_olf")"
        done
      fi
      TX_PREV_TARGET="releases/$_leg_id"
    fi

    _tmp_cur="$LAKEPORT_INSTALL_ROOT/.current.next.$$"
    rm -f "$_tmp_cur"
    ln -s "$REL_GEN" "$_tmp_cur"
    atomic_replace_symlink "$_tmp_cur" "$LAKEPORT_INSTALL_ROOT/current"

    if [ "$LAKEPORT_INSTALL_DIR" = "$LAKEPORT_INSTALL_ROOT/bin" ] \
      && [ ! -e "$LAKEPORT_INSTALL_ROOT/lib" ] && [ ! -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then
      ln -s "current/lib" "$LAKEPORT_INSTALL_ROOT/lib"
    fi

    for _bname in lakeport lakeport-init; do
      if [ -e "$LAKEPORT_INSTALL_DIR/$_bname" ] || [ -L "$LAKEPORT_INSTALL_DIR/$_bname" ]; then
        mv "$LAKEPORT_INSTALL_DIR/$_bname" "$LAKEPORT_INSTALL_DIR/.${_bname}.lakeport-bak.$$"
      fi
      if [ -x "$FINAL_GEN/bin/$_bname" ]; then
        ln -s "$LAKEPORT_INSTALL_ROOT/current/bin/$_bname" "$LAKEPORT_INSTALL_DIR/$_bname"
      fi
    done

    if [ -n "$TX_PREV_TARGET" ] && [ "$TX_PREV_TARGET" != "$REL_GEN" ]; then
      _tmp_prev="$LAKEPORT_INSTALL_ROOT/.previous.next.$$"
      rm -f "$_tmp_prev"
      ln -s "$TX_PREV_TARGET" "$_tmp_prev"
      atomic_replace_symlink "$_tmp_prev" "$LAKEPORT_INSTALL_ROOT/previous"
    fi

    INSTALLED_VERSION="$("$LAKEPORT_INSTALL_DIR/lakeport" --version)" \
      || die "post-activation verification failed"

    for _bname in lakeport lakeport-init; do
      rm -f "$LAKEPORT_INSTALL_DIR/.${_bname}.lakeport-bak.$$"
    done
    TX_ACTIVE=0
    TX_GEN_DIR=""

  elif [ -L "$LAKEPORT_INSTALL_ROOT/current" ] && [ -L "$LAKEPORT_INSTALL_ROOT/bin" ] && [ -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then
    # Steady-state single-rename atomic swap of `current` symlink (flips bin and lib together)
    TX_MODE="steady-swap"
    TX_ACTIVE=1
    {
      printf 'MODE=steady-swap\n'
      printf 'GEN_DIR=%s\n' "$FINAL_GEN"
      printf 'PREV_TARGET=%s\n' "$TX_PREV_TARGET"
    } > "$TX_JOURNAL"

    _tmp_cur="$LAKEPORT_INSTALL_ROOT/.current.next.$$"
    rm -f "$_tmp_cur"
    ln -s "$REL_GEN" "$_tmp_cur"
    atomic_replace_symlink "$_tmp_cur" "$LAKEPORT_INSTALL_ROOT/current"

    if [ -n "$TX_PREV_TARGET" ] && [ "$TX_PREV_TARGET" != "$REL_GEN" ]; then
      _tmp_prev="$LAKEPORT_INSTALL_ROOT/.previous.next.$$"
      rm -f "$_tmp_prev"
      ln -s "$TX_PREV_TARGET" "$_tmp_prev"
      atomic_replace_symlink "$_tmp_prev" "$LAKEPORT_INSTALL_ROOT/previous"
    fi

    INSTALLED_VERSION="$("$LAKEPORT_INSTALL_DIR/lakeport" --version)" \
      || die "post-activation verification failed"

    rm -f "$TX_JOURNAL"
    TX_ACTIVE=0
    TX_GEN_DIR=""

  elif [ ! -e "$LAKEPORT_INSTALL_ROOT/bin" ] && [ ! -L "$LAKEPORT_INSTALL_ROOT/bin" ] \
    && [ ! -e "$LAKEPORT_INSTALL_ROOT/lib" ] && [ ! -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then
    # Fresh managed install
    TX_MODE="fresh"
    TX_ACTIVE=1
    ln -s "$REL_GEN" "$LAKEPORT_INSTALL_ROOT/current"
    ln -s "current/bin" "$LAKEPORT_INSTALL_ROOT/bin"
    ln -s "current/lib" "$LAKEPORT_INSTALL_ROOT/lib"

    INSTALLED_VERSION="$("$LAKEPORT_INSTALL_DIR/lakeport" --version)" \
      || die "post-activation verification failed"

    TX_ACTIVE=0
    TX_GEN_DIR=""

  else
    # First-time migration from legacy real-directory layout (staged with journal + rollback on error;
    # note: replacing existing real bin/ and lib/ directories with symlinks is multi-step with rollback,
    # while subsequent upgrades use single-rename steady-swap).
    TX_MODE="legacy-migration"
    TX_ACTIVE=1
    _leg_id="legacy-$$"
    TX_LEGACY_SNAPSHOT="$LAKEPORT_INSTALL_ROOT/releases/$_leg_id"
    mkdir -p "$TX_LEGACY_SNAPSHOT/bin" "$TX_LEGACY_SNAPSHOT/lib"
    if [ -d "$LAKEPORT_INSTALL_ROOT/bin" ]; then
      for _ob in "$LAKEPORT_INSTALL_ROOT/bin"/*; do
        [ -e "$_ob" ] || continue
        cp -p "$_ob" "$TX_LEGACY_SNAPSHOT/bin/$(basename "$_ob")"
      done
    fi
    if [ -d "$LAKEPORT_INSTALL_ROOT/lib" ]; then
      for _ol in "$LAKEPORT_INSTALL_ROOT/lib"/*; do
        [ -e "$_ol" ] || continue
        cp -p "$_ol" "$TX_LEGACY_SNAPSHOT/lib/$(basename "$_ol")"
      done
    fi

    TX_BACKUP_BIN="$LAKEPORT_INSTALL_ROOT/.legacy-backup.bin.$$"
    TX_BACKUP_LIB="$LAKEPORT_INSTALL_ROOT/.legacy-backup.lib.$$"
    {
      printf 'MODE=legacy-migration\n'
      printf 'BACKUP_BIN=%s\n' "$TX_BACKUP_BIN"
      printf 'BACKUP_LIB=%s\n' "$TX_BACKUP_LIB"
      printf 'GEN_DIR=%s\n' "$FINAL_GEN"
      printf 'LEGACY_SNAP=%s\n' "$TX_LEGACY_SNAPSHOT"
      printf 'PREV_TARGET=%s\n' "$TX_PREV_TARGET"
    } > "$TX_JOURNAL"

    if [ -e "$LAKEPORT_INSTALL_ROOT/bin" ] || [ -L "$LAKEPORT_INSTALL_ROOT/bin" ]; then
      mv "$LAKEPORT_INSTALL_ROOT/bin" "$TX_BACKUP_BIN"
    fi
    if [ -e "$LAKEPORT_INSTALL_ROOT/lib" ] || [ -L "$LAKEPORT_INSTALL_ROOT/lib" ]; then
      mv "$LAKEPORT_INSTALL_ROOT/lib" "$TX_BACKUP_LIB"
    fi

    _tmp_cur="$LAKEPORT_INSTALL_ROOT/.current.next.$$"
    rm -f "$_tmp_cur"
    ln -s "$REL_GEN" "$_tmp_cur"
    atomic_replace_symlink "$_tmp_cur" "$LAKEPORT_INSTALL_ROOT/current"

    _tmp_prev="$LAKEPORT_INSTALL_ROOT/.previous.next.$$"
    rm -f "$_tmp_prev"
    ln -s "releases/$_leg_id" "$_tmp_prev"
    atomic_replace_symlink "$_tmp_prev" "$LAKEPORT_INSTALL_ROOT/previous"

    ln -s "current/bin" "$LAKEPORT_INSTALL_ROOT/bin"
    ln -s "current/lib" "$LAKEPORT_INSTALL_ROOT/lib"

    INSTALLED_VERSION="$("$LAKEPORT_INSTALL_DIR/lakeport" --version)" \
      || die "post-activation verification failed"

    rm -rf "$TX_BACKUP_BIN" "$TX_BACKUP_LIB" "$TX_JOURNAL"
    TX_BACKUP_BIN=""
    TX_BACKUP_LIB=""
    TX_LEGACY_SNAPSHOT=""
    TX_ACTIVE=0
    TX_GEN_DIR=""
  fi

  prune_old_generations
  release_lock

  # Update shell profile ONLY after verified activation succeeded
  if [ "$MODIFY_PATH" -eq 1 ]; then
    update_shell_profile
  fi

  printf '\n'
  printf 'Installed: %s\n' "$INSTALLED_VERSION"
  printf 'Generation: %s\n' "$GEN_ID"

  # Run optional post-install setup ONLY after verified activation.
  # If setup fails, CLI remains installed and active; propagate setup's exit code explicitly.
  if [ "$RUN_SETUP" -eq 1 ]; then
    printf 'Running lakeport setup %s...\n' "$SETUP_ARGS"
    _setup_rc=0
    # shellcheck disable=SC2086
    "$LAKEPORT_INSTALL_DIR/lakeport" setup $SETUP_ARGS || _setup_rc=$?
    if [ "$_setup_rc" -ne 0 ]; then
      printf "lakeport install: CLI installation succeeded and remains active at %s/lakeport, but 'lakeport setup %s' failed (exit %s).\n" \
        "$LAKEPORT_INSTALL_DIR" "$SETUP_ARGS" "$_setup_rc" >&2
      printf "lakeport install: Re-run '%s/lakeport setup %s' after resolving the setup error.\n" \
        "$LAKEPORT_INSTALL_DIR" "$SETUP_ARGS" >&2
      exit "$_setup_rc"
    fi
  fi

  printf '\n'
  printf '%s\n' "Next steps:"
  printf '  export PATH="%s:$PATH"\n' "$LAKEPORT_INSTALL_DIR"
  printf '%s\n' "  lakeport doctor"
  printf '%s\n' "  lakeport setup --web"
  printf '%s\n' "  lakeport init my-app --template default"
}

main "$@"
