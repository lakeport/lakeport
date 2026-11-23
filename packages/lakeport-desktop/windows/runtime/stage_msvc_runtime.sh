#!/usr/bin/env bash
# Audit the complete PE import closure; stage only app-local VC redistributables.
# All arguments are build-owned paths. No library is taken from PATH/System32 as
# a substitute for the versioned redistributable input.
set -euo pipefail
[[ $# == 4 || $# == 5 ]] || exit 2
EXE=$1; DIST=$2; REDIST=$3; DUMPBIN=$4; LEAN_BIN=${5:-}
: > "${DIST}/runtime-dependencies.tsv"
queue=("${EXE}"); seen=(); index=0; nonsystem_count=0
while [[ ${index} -lt ${#queue[@]} ]]; do
  file=${queue[index]}; index=$((index + 1))
  dump=$("${DUMPBIN}" //dependents "${file}") || exit 1
  while IFS= read -r name; do
    name=${name//$'\r'/}
    [[ "${name}" =~ ^[A-Za-z0-9_.-]+\.[dD][lL][lL]$ ]] || { echo "FATAL unsafe PE dependency name: ${name}" >&2; exit 1; }
    lower=$(printf '%s' "${name}" | tr 'A-Z' 'a-z')
    if [[ " ${seen[*]:-} " == *" ${lower} "* ]]; then continue; fi
    seen+=("${lower}")
    case "${lower}" in
      msvcp*.dll|vcruntime*.dll|concrt*.dll|vccorlib*.dll)
        source="${REDIST}/${lower}"
        [[ -f "${source}" ]] || { echo "FATAL required redistributable missing: ${source}" >&2; exit 1; }
        hash=$(sha256sum "${source}" | awk '{print $1}')
        cp -p "${source}" "${DIST}/${lower}"
        [[ $(sha256sum "${DIST}/${lower}" | awk '{print $1}') == "${hash}" ]] || exit 1
        printf '%s\t%s\t%s\n' "${lower}" "${hash}" "${source}" >> "${DIST}/runtime-dependencies.tsv"
        echo "IMPORT ${name} app-local"
        nonsystem_count=$((nonsystem_count + 1))
        queue+=("${DIST}/${lower}")
        ;;
      libinit_shared.dll)
        [[ -n "${LEAN_BIN}" ]] || { echo "IMPORT ${name} NONSYSTEM"; echo "FATAL libInit_shared.dll not permitted without explicit pinned LEAN_BIN" >&2; exit 1; }
        source="${LEAN_BIN}/libInit_shared.dll"
        [[ -f "${source}" ]] || { echo "FATAL required pinned Lean shared runtime missing: ${source}" >&2; exit 1; }
        hash=$(sha256sum "${source}" | awk '{print $1}')
        cp -p "${source}" "${DIST}/libInit_shared.dll"
        [[ $(sha256sum "${DIST}/libInit_shared.dll" | awk '{print $1}') == "${hash}" ]] || exit 1
        printf '%s\t%s\t%s\n' "libInit_shared.dll" "${hash}" "${source}" >> "${DIST}/runtime-dependencies.tsv"
        echo "IMPORT ${name} app-local-lean-shared"
        nonsystem_count=$((nonsystem_count + 1))
        queue+=("${DIST}/libInit_shared.dll")
        ;;
      *)
        if [[ -f "/c/Windows/System32/${lower}" || -f "/c/Windows/System32/downlevel/${lower}" || "${lower}" == api-ms-win-* ]]; then
          echo "IMPORT ${name} system"
        else
          echo "IMPORT ${name} NONSYSTEM"
          echo "FATAL unsupported non-system dependency: ${name}" >&2
          exit 1
        fi
        ;;
    esac
  done < <(printf '%s\n' "${dump}" | awk '/^[[:space:]]+.*\.[dD][lL][lL][[:space:]]*$/ {sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, ""); print}')
done
echo "NONSYSTEM_IMPORTS ${nonsystem_count}"
echo 'UNRESOLVED_IMPORTS 0'
