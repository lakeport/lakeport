#!/usr/bin/env bash
# Zero-Python Lakeport iOS Simulator `.app` packager.
#
# Compiles `Sources/CLakeportLP2` (verifying frozen SHA-256 hashes of `lp2_shim.c` and `lp2.h`)
# and `Sources/LakeportIOS` + `AppShell/LakeportSimAppMain.swift` into an iOS Simulator `.app`
# bundle (`arm64` / `x86_64`), copies `bundle.lpcss`, `lakeport-app.json` (with optional `hmrUrl`),
# and bundled `.ttf` / `.otf` fonts (`UIAppFonts` in `Info.plist`), validates `Info.plist`,
# ad-hoc codesigns (`codesign --force --sign -`), and writes `<out-app>.receipt.json`.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_DIR="$(cd "${PKG_DIR}/../.." && pwd)"
HOST_DIR="${REPO_DIR}/packages/lakeport-web/host"

EXPECTED_SHIM_SHA="149b64fa32d19fd26eb0b47c68cfb5ab73eb0803198d06d15679888061194e7c"
EXPECTED_HDR_SHA="6033d2db2af52c9db3ef46d9330ef7f3027194b12791836c0fde5e5fd205aa6d"

REMOTE_HOST=""
REMOTE_DIR="~/lakeport-ios-work"
LPCSS_PATH="${PKG_DIR}/Fixtures/ios-workspace-board.lpcss"
LEAN_RT_DIR=""
ROOT_INIT="initialize_LpstIosDemoRoot"
APP_NAME="Lakeport Board"
BUNDLE_ID="dev.lakeport.ios.board"
HOST_EPOCH="42,1,1"
HMR_URL=""
FONTS_DIR=""
ARCHS="arm64,x86_64"
OPT_LEVEL="-Onone"
MIN_IOS="17.0"
WORK_DIR="/tmp/lakeport-ios-sim-work"
OUT_APP="/tmp/lakeport-ios-dist/LakeportBoard.app"
PREBUILT_BIN=""
INSTALL_UDID=""
PLUGIN_SWIFT_DIR="${PLUGIN_SWIFT_DIR:-}"
PLUGIN_FRAMEWORK_FLAGS="${PLUGIN_FRAMEWORK_FLAGS:-}"
declare -a EXTRA_C_SOURCES=()
declare -a EXTRA_FONTS=()

fail() {
    echo "PACKAGE FAILED: $*" >&2
    exit 1
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

file_size_of() {
    wc -c < "$1" | tr -d '[:space:]'
}

json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\r'/\\r}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\n'/\\n}"
    printf '%s' "${s}"
}

xml_escape() {
    local s="$1"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    s="${s//\"/&quot;}"
    s="${s//\'/&apos;}"
    printf '%s' "${s}"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --remote) REMOTE_HOST="$2"; shift 2 ;;
        --remote-dir) REMOTE_DIR="$2"; shift 2 ;;
        --lpcss|--stylesheet) LPCSS_PATH="$2"; shift 2 ;;
        --lean-runtime-dir) LEAN_RT_DIR="$2"; shift 2 ;;
        --root-init) ROOT_INIT="$2"; shift 2 ;;
        --app-name) APP_NAME="$2"; shift 2 ;;
        --bundle-id) BUNDLE_ID="$2"; shift 2 ;;
        --host-epoch) HOST_EPOCH="$2"; shift 2 ;;
        --hmr-url) HMR_URL="$2"; shift 2 ;;
        --fonts-dir) FONTS_DIR="$2"; shift 2 ;;
        --font) EXTRA_FONTS+=("$2"); shift 2 ;;
        --archs) ARCHS="$2"; shift 2 ;;
        --opt) OPT_LEVEL="$2"; shift 2 ;;
        --opt=*) OPT_LEVEL="${1#--opt=}"; shift 1 ;;
        --min-ios) MIN_IOS="$2"; shift 2 ;;
        --work) WORK_DIR="$2"; shift 2 ;;
        --out-app|--out) OUT_APP="$2"; shift 2 ;;
        --binary|--executable) PREBUILT_BIN="$2"; shift 2 ;;
        --install-udid) INSTALL_UDID="$2"; shift 2 ;;
        --plugin-swift-dir) PLUGIN_SWIFT_DIR="$2"; shift 2 ;;
        --plugin-framework-flags) PLUGIN_FRAMEWORK_FLAGS="$2"; shift 2 ;;
        --c-sources)
            shift
            while [[ $# -gt 0 && ! "$1" =~ ^-- ]]; do
                EXTRA_C_SOURCES+=("$1")
                shift
            done
            ;;
        *)
            fail "unknown argument: $1"
            ;;
    esac
done

if [[ "${OPT_LEVEL}" != -* ]]; then
    OPT_LEVEL="-${OPT_LEVEL}"
fi

verify_frozen() {
    [[ -f "${HOST_DIR}/lp2_shim.c" ]] || fail "missing frozen ${HOST_DIR}/lp2_shim.c"
    [[ -f "${HOST_DIR}/lp2.h" ]] || fail "missing frozen ${HOST_DIR}/lp2.h"
    local actual_shim actual_hdr
    actual_shim="$(sha256_of "${HOST_DIR}/lp2_shim.c")"
    actual_hdr="$(sha256_of "${HOST_DIR}/lp2.h")"
    [[ "${actual_shim}" == "${EXPECTED_SHIM_SHA}" ]] || fail "frozen lp2_shim.c sha256 mismatch: expected ${EXPECTED_SHIM_SHA}, got ${actual_shim}"
    [[ "${actual_hdr}" == "${EXPECTED_HDR_SHA}" ]] || fail "frozen lp2.h sha256 mismatch: expected ${EXPECTED_HDR_SHA}, got ${actual_hdr}"
}

if [[ -n "${REMOTE_HOST}" || "$(uname -s)" != "Darwin" ]]; then
    verify_frozen
    TARGET_HOST="${REMOTE_HOST:-macos-vm}"
    [[ -f "${LPCSS_PATH}" ]] || fail "missing .lpcss bundle: ${LPCSS_PATH}"

    ssh -o BatchMode=yes "${TARGET_HOST}" "mkdir -p ${REMOTE_DIR}/packages/lakeport-ios ${REMOTE_DIR}/packages/lakeport-web/host ${REMOTE_DIR}/staging-fonts && rm -rf ${REMOTE_DIR}/staging-plugins-swift"
    rsync -az --delete --exclude '.build' --exclude 'dist' "${PKG_DIR}/" "${TARGET_HOST}:${REMOTE_DIR}/packages/lakeport-ios/"
    rsync -az "${HOST_DIR}/lp2.h" "${HOST_DIR}/lp2_shim.c" "${TARGET_HOST}:${REMOTE_DIR}/packages/lakeport-web/host/"

    ABS_LPCSS="$(cd "$(dirname "${LPCSS_PATH}")" && pwd)/$(basename "${LPCSS_PATH}")"
    if [[ "${ABS_LPCSS}" == "${PKG_DIR}/"* ]]; then
        REL_LPCSS="${ABS_LPCSS#${PKG_DIR}/}"
        REMOTE_LPCSS="${REMOTE_DIR}/packages/lakeport-ios/${REL_LPCSS}"
    else
        rsync -az "${ABS_LPCSS}" "${TARGET_HOST}:${REMOTE_DIR}/packages/lakeport-ios/Fixtures/custom-bundle.lpcss"
        REMOTE_LPCSS="${REMOTE_DIR}/packages/lakeport-ios/Fixtures/custom-bundle.lpcss"
    fi

    REMOTE_FONTS_ARG=""
    if [[ -n "${FONTS_DIR}" && -d "${FONTS_DIR}" ]]; then
        rsync -az --delete "${FONTS_DIR}/" "${TARGET_HOST}:${REMOTE_DIR}/staging-fonts/"
        REMOTE_FONTS_ARG="--fonts-dir ${REMOTE_DIR}/staging-fonts"
    fi
    if [[ ${#EXTRA_FONTS[@]} -gt 0 ]]; then
        for f in "${EXTRA_FONTS[@]}"; do
            if [[ -n "${f}" && -f "${f}" ]]; then
                rsync -az "${f}" "${TARGET_HOST}:${REMOTE_DIR}/staging-fonts/"
                REMOTE_FONTS_ARG="--fonts-dir ${REMOTE_DIR}/staging-fonts"
            fi
        done
    fi

    REMOTE_CMD="${REMOTE_DIR}/packages/lakeport-ios/tools/package_ios_sim_app.sh"
    REMOTE_ARGS=(
        "--lpcss" "${REMOTE_LPCSS}"
        "--root-init" "${ROOT_INIT}"
        "--app-name" "$(printf '%q' "${APP_NAME}")"
        "--bundle-id" "$(printf '%q' "${BUNDLE_ID}")"
        "--host-epoch" "${HOST_EPOCH}"
        "--archs" "${ARCHS}"
        "--opt=${OPT_LEVEL}"
        "--min-ios" "${MIN_IOS}"
        "--work" "${WORK_DIR}"
        "--out-app" "${OUT_APP}"
    )
    if [[ -n "${LEAN_RT_DIR}" ]]; then
        REMOTE_ARGS+=("--lean-runtime-dir" "${LEAN_RT_DIR}")
    fi
    if [[ -n "${HMR_URL}" ]]; then
        REMOTE_ARGS+=("--hmr-url" "$(printf '%q' "${HMR_URL}")")
    fi
    if [[ -n "${INSTALL_UDID}" ]]; then
        REMOTE_ARGS+=("--install-udid" "${INSTALL_UDID}")
    fi
    if [[ -n "${PLUGIN_SWIFT_DIR}" && -d "${PLUGIN_SWIFT_DIR}" ]]; then
        ssh -o BatchMode=yes "${TARGET_HOST}" "mkdir -p ${REMOTE_DIR}/staging-plugins-swift"
        rsync -az "${PLUGIN_SWIFT_DIR}/" "${TARGET_HOST}:${REMOTE_DIR}/staging-plugins-swift/"
        REMOTE_ARGS+=("--plugin-swift-dir" "${REMOTE_DIR}/staging-plugins-swift")
    fi
    if [[ -n "${PLUGIN_FRAMEWORK_FLAGS}" ]]; then
        REMOTE_ARGS+=("--plugin-framework-flags" "$(printf '%q' "${PLUGIN_FRAMEWORK_FLAGS}")")
    fi
    # shellcheck disable=SC2029
    ssh -o BatchMode=yes "${TARGET_HOST}" "bash ${REMOTE_CMD} ${REMOTE_ARGS[*]} ${REMOTE_FONTS_ARG}"
    exit 0
fi

verify_frozen
[[ -f "${LPCSS_PATH}" ]] || fail "missing .lpcss bundle: ${LPCSS_PATH}"

SDK_PATH="$(xcrun --sdk iphonesimulator --show-sdk-path)"
CLANG_BIN="$(xcrun --sdk iphonesimulator --find clang)"
SWIFTC_BIN="$(xcrun --sdk iphonesimulator --find swiftc)"
LIPO_BIN="$(xcrun --sdk iphonesimulator --find lipo)"
VTOOL_BIN="$(xcrun --sdk iphonesimulator --find vtool)"

WORK_DIR="${WORK_DIR/#\~/$HOME}"
OUT_APP="${OUT_APP/#\~/$HOME}"
rm -rf "${WORK_DIR}"
mkdir -p "${WORK_DIR}/modulemap"

C_DIR="${PKG_DIR}/Sources/CLakeportLP2"
HEADER_PATH="${C_DIR}/include/lp2_ios_adapter.h"
cat > "${WORK_DIR}/modulemap/module.modulemap" <<EOF
module CLakeportLP2 {
  header "${HEADER_PATH}"
  export *
}
EOF

declare -a C_SOURCES=()
while IFS= read -r f; do
    C_SOURCES+=("$f")
done < <(find "${C_DIR}" -maxdepth 1 -name '*.c' | sort)
if [[ ${#EXTRA_C_SOURCES[@]} -gt 0 ]]; then
    for ef in "${EXTRA_C_SOURCES[@]}"; do
        C_SOURCES+=("$ef")
    done
fi

[[ -f "${PKG_DIR}/Sources/LakeportIOS/Session/LakeportPluginRegistry.swift" ]] || fail "missing LakeportPluginRegistry.swift"
[[ -f "${PKG_DIR}/Sources/LakeportIOS/UI/LakeportImagePipeline.swift" ]] || fail "missing LakeportImagePipeline.swift"

declare -a SWIFT_SOURCES=()
while IFS= read -r f; do
    SWIFT_SOURCES+=("$f")
done < <(find "${PKG_DIR}/Sources/LakeportIOS" -name '*.swift' | sort)

if [[ -n "${PLUGIN_SWIFT_DIR}" ]]; then
    RESOLVED_PLUGIN_SWIFT_DIR="${PLUGIN_SWIFT_DIR/#\~/$HOME}"
    if [[ -d "${RESOLVED_PLUGIN_SWIFT_DIR}" ]]; then
        while IFS= read -r pf; do
            case "$(basename "${pf}")" in
                *LakeportPluginRegistry.swift) continue ;;
            esac
            SWIFT_SOURCES+=("${pf}")
        done < <(find "${RESOLVED_PLUGIN_SWIFT_DIR}" -maxdepth 2 -name '*.swift' | sort)
    fi
fi

declare -a PLUGIN_FW_ARGS=()
if [[ -n "${PLUGIN_FRAMEWORK_FLAGS}" ]]; then
    read -r -a PLUGIN_FW_ARGS <<< "${PLUGIN_FRAMEWORK_FLAGS}"
fi

APP_MAIN="${PKG_DIR}/AppShell/LakeportSimAppMain.swift"
[[ -f "${APP_MAIN}" ]] || fail "missing app entry point ${APP_MAIN}"
SWIFT_SOURCES+=("${APP_MAIN}")

EXEC_NAME="$(printf '%s' "${APP_NAME}" | tr -cd 'A-Za-z0-9_')"
[[ -n "${EXEC_NAME}" ]] || EXEC_NAME="LakeportApp"

declare -a SLICE_BINS=()

if [[ -n "${PREBUILT_BIN}" ]]; then
    RESOLVED_PREBUILT="${PREBUILT_BIN/#\~/$HOME}"
    [[ -f "${RESOLVED_PREBUILT}" ]] || fail "missing prebuilt binary: ${RESOLVED_PREBUILT}"
    SLICE_BINS+=("${RESOLVED_PREBUILT}")
else
    IFS=',' read -r -a ARCH_LIST <<< "${ARCHS}"
    [[ ${#ARCH_LIST[@]} -gt 0 ]] || fail "no target architectures specified"
    JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

    for raw_arch in "${ARCH_LIST[@]}"; do
        arch="$(printf '%s' "${raw_arch}" | tr -d '[:space:]')"
        [[ -n "${arch}" ]] || continue
        target="${arch}-apple-ios${MIN_IOS}-simulator"
        slice_dir="${WORK_DIR}/slice-${arch}"
        mkdir -p "${slice_dir}"

        declare -a c_flags=(
            "-target" "${target}"
            "-isysroot" "${SDK_PATH}"
            "-O2"
            "-Wall" "-Wextra" "-Wno-unused-function"
            "-I${C_DIR}/include"
            "-I${HOST_DIR}"
            "-DLP2_ROOT_INIT=${ROOT_INIT}"
        )
        if [[ -n "${LEAN_RT_DIR}" ]]; then
            rt_base="${LEAN_RT_DIR/#\~/$HOME}"
            if [[ -d "${rt_base}/${arch}" ]]; then
                rt="${rt_base}/${arch}"
            else
                rt="${rt_base}"
            fi
            c_flags+=("-DLP2_EXTERNAL_LEAN_RT=1" "-I${rt}/include" "-I$(dirname "${rt}")/include")
        else
            c_flags+=("-I${C_DIR}/internal_include")
        fi
        if [[ "${ROOT_INIT}" != "initialize_LpstIosDemoRoot" || ${#EXTRA_C_SOURCES[@]} -gt 0 ]]; then
            c_flags+=("-DLP2_EXTERNAL_ROOT=1")
        fi

        declare -a objs=()
        idx=0
        for src in "${C_SOURCES[@]}"; do
            base_name="$(basename "${src}")"
            if [[ -n "${LEAN_RT_DIR}" && "${base_name}" == "lean_mini_rt.c" ]]; then
                continue
            fi
            if [[ "${ROOT_INIT}" != "initialize_LpstIosDemoRoot" && "${base_name}" == "lpst_ios_demo_root.c" ]]; then
                continue
            fi
            obj="${slice_dir}/$(printf '%03d' "${idx}")_${base_name%.c}.o"
            idx=$((idx + 1))
            if [[ "$(cd "$(dirname "${src}")" && pwd)" != "${C_DIR}" ]]; then
                "${CLANG_BIN}" "${c_flags[@]}" -w -c "${src}" -o "${obj}"
            else
                "${CLANG_BIN}" "${c_flags[@]}" -c "${src}" -o "${obj}"
            fi
            objs+=("${obj}")
        done

        declare -a link_extra=()
        if [[ -n "${LEAN_RT_DIR}" ]]; then
            rt_base="${LEAN_RT_DIR/#\~/$HOME}"
            if [[ -d "${rt_base}/${arch}" ]]; then
                rt="${rt_base}/${arch}"
            else
                rt="${rt_base}"
            fi
            for lib in \
                "${rt}/libComponentEntry2Closure_ios.a" \
                "${rt}/libStd_ios.a" \
                "${rt}/libInit_ios.a" \
                "${rt}/libleanrt_ios.a" \
                "${rt}/libuv.a" \
                "${rt}/uv/libuv.a"
            do
                [[ -f "${lib}" ]] && link_extra+=("${lib}")
            done
            link_extra+=("-lc++" "-lpthread")
        fi

        declare -a opt_flags=("${OPT_LEVEL}" "-j" "${JOBS}")
        if [[ "${OPT_LEVEL}" == "-O" || "${OPT_LEVEL}" == "-Osize" ]]; then
            opt_flags+=("-whole-module-optimization" "-num-threads" "${JOBS}")
        fi

        slice_bin="${slice_dir}/${EXEC_NAME}"
        "${SWIFTC_BIN}" \
            -target "${target}" \
            -sdk "${SDK_PATH}" \
            "${opt_flags[@]}" \
            -module-name "${EXEC_NAME}" \
            -I "${WORK_DIR}/modulemap" \
            -framework UIKit \
            -framework QuartzCore \
            -framework CoreGraphics \
            -framework CoreText \
            -framework ImageIO \
            -framework Foundation \
            ${PLUGIN_FW_ARGS[@]+"${PLUGIN_FW_ARGS[@]}"} \
            "${SWIFT_SOURCES[@]}" \
            "${objs[@]}" \
            ${link_extra[@]+"${link_extra[@]}"} \
            -o "${slice_bin}"
        SLICE_BINS+=("${slice_bin}")
    done
fi

rm -rf "${OUT_APP}"
mkdir -p "${OUT_APP}"

FINAL_BIN="${OUT_APP}/${EXEC_NAME}"
if [[ ${#SLICE_BINS[@]} -eq 1 ]]; then
    cp "${SLICE_BINS[0]}" "${FINAL_BIN}"
else
    "${LIPO_BIN}" -create "${SLICE_BINS[@]}" -output "${FINAL_BIN}"
fi
chmod 0755 "${FINAL_BIN}"

cp "${LPCSS_PATH}" "${OUT_APP}/bundle.lpcss"

declare -a BUNDLED_FONT_FILES=()
if [[ -n "${FONTS_DIR}" && -d "${FONTS_DIR/#\~/$HOME}" ]]; then
    while IFS= read -r ff; do
        cp "${ff}" "${OUT_APP}/"
        BUNDLED_FONT_FILES+=("$(basename "${ff}")")
    done < <(find "${FONTS_DIR/#\~/$HOME}" -maxdepth 1 \( -name '*.ttf' -o -name '*.otf' \) | sort)
fi
if [[ ${#EXTRA_FONTS[@]} -gt 0 ]]; then
    for ff in "${EXTRA_FONTS[@]}"; do
        if [[ -n "${ff}" && -f "${ff/#\~/$HOME}" ]]; then
            cp "${ff/#\~/$HOME}" "${OUT_APP}/"
            BUNDLED_FONT_FILES+=("$(basename "${ff}")")
        fi
    done
fi

IFS=',' read -r E0 E1 E2 <<< "${HOST_EPOCH}"
E0="$(printf '%s' "${E0}" | tr -d '[:space:]')"
E1="$(printf '%s' "${E1}" | tr -d '[:space:]')"
E2="$(printf '%s' "${E2}" | tr -d '[:space:]')"
[[ -n "${E0}" && -n "${E1}" && -n "${E2}" ]] || fail "--host-epoch must have 3 comma-separated integers"

HMR_JSON_LINE=""
if [[ -n "${HMR_URL}" ]]; then
    HMR_JSON_LINE=",
  \"hmrUrl\": \"$(json_escape "${HMR_URL}")\""
fi

cat > "${OUT_APP}/lakeport-app.json" <<EOF
{
  "schema": "lakeport.ios-app/1",
  "appName": "$(json_escape "${APP_NAME}")",
  "bundleId": "$(json_escape "${BUNDLE_ID}")",
  "stylesheet": "bundle.lpcss",
  "hostEpoch": [${E0}, ${E1}, ${E2}]${HMR_JSON_LINE}
}
EOF

UI_APP_FONTS_XML=""
if [[ ${#BUNDLED_FONT_FILES[@]} -gt 0 ]]; then
    UI_APP_FONTS_XML="  <key>UIAppFonts</key>
  <array>"
    for bf in "${BUNDLED_FONT_FILES[@]}"; do
        UI_APP_FONTS_XML="${UI_APP_FONTS_XML}
    <string>$(xml_escape "${bf}")</string>"
    done
    UI_APP_FONTS_XML="${UI_APP_FONTS_XML}
  </array>
"
fi

REQ_CAPS_XML="  <key>UIRequiredDeviceCapabilities</key>
  <array/>"
if [[ "${ARCHS}" == "arm64" ]]; then
    REQ_CAPS_XML="  <key>UIRequiredDeviceCapabilities</key>
  <array>
    <string>arm64</string>
  </array>"
fi

cat > "${OUT_APP}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>$(xml_escape "${APP_NAME}")</string>
  <key>CFBundleExecutable</key>
  <string>$(xml_escape "${EXEC_NAME}")</string>
  <key>CFBundleIdentifier</key>
  <string>$(xml_escape "${BUNDLE_ID}")</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$(xml_escape "${APP_NAME}")</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSRequiresIPhoneOS</key>
  <true/>
  <key>MinimumOSVersion</key>
  <string>$(xml_escape "${MIN_IOS}")</string>
  <key>UIDeviceFamily</key>
  <array>
    <integer>1</integer>
    <integer>2</integer>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
${REQ_CAPS_XML}
  <key>UISupportedInterfaceOrientations</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
  </array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>$(xml_escape "${BUNDLE_ID}")</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>lakeport</string>
      </array>
    </dict>
  </array>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
${UI_APP_FONTS_XML}</dict>
</plist>
EOF

plutil -lint "${OUT_APP}/Info.plist" >/dev/null
codesign --force --sign - "${OUT_APP}"

BUILT_ARCHS="$("${LIPO_BIN}" -archs "${FINAL_BIN}")"
ARCHS_JSON="["
first_arch=1
for a in ${BUILT_ARCHS}; do
    if [[ ${first_arch} -eq 0 ]]; then ARCHS_JSON+=", "; fi
    ARCHS_JSON+="\"${a}\""
    first_arch=0
done
ARCHS_JSON+="]"

FONTS_JSON="["
first_font=1
if [[ ${#BUNDLED_FONT_FILES[@]} -gt 0 ]]; then
    for bf in "${BUNDLED_FONT_FILES[@]}"; do
        [[ -n "${bf}" ]] || continue
        if [[ ${first_font} -eq 0 ]]; then FONTS_JSON+=", "; fi
        FONTS_JSON+="\"$(json_escape "${bf}")\""
        first_font=0
    done
fi
FONTS_JSON+="]"

EXEC_SHA="$(sha256_of "${FINAL_BIN}")"
EXEC_BYTES="$(file_size_of "${FINAL_BIN}")"
LPCSS_SHA="$(sha256_of "${OUT_APP}/bundle.lpcss")"
LPCSS_BYTES="$(file_size_of "${OUT_APP}/bundle.lpcss")"
VTOOL_SUMMARY="$("${VTOOL_BIN}" -show-build "${FINAL_BIN}" | head -c 1800)"
UDID_JSON="null"
if [[ -n "${INSTALL_UDID}" ]]; then
    xcrun simctl install "${INSTALL_UDID}" "${OUT_APP}"
    UDID_JSON="\"$(json_escape "${INSTALL_UDID}")\""
fi

RECEIPT_PATH="${OUT_APP}.receipt.json"
cat > "${RECEIPT_PATH}" <<EOF
{
  "schema": "lakeport.ios-sim-app-receipt/1",
  "app_path": "$(json_escape "${OUT_APP}")",
  "executable": "$(json_escape "${EXEC_NAME}")",
  "executable_sha256": "${EXEC_SHA}",
  "executable_bytes": ${EXEC_BYTES},
  "archs": ${ARCHS_JSON},
  "bundle_id": "$(json_escape "${BUNDLE_ID}")",
  "lpcss_sha256": "${LPCSS_SHA}",
  "lpcss_bytes": ${LPCSS_BYTES},
  "bundled_fonts": ${FONTS_JSON},
  "frozen_hashes": {
    "lp2_shim.c": "${EXPECTED_SHIM_SHA}",
    "lp2.h": "${EXPECTED_HDR_SHA}"
  },
  "installed_udid": ${UDID_JSON},
  "vtool_summary": "$(json_escape "${VTOOL_SUMMARY}")"
}
EOF

cat "${RECEIPT_PATH}"
