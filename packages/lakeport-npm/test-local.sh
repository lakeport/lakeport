#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../" && pwd)"
TASK="${1:?supply a new disk-backed task directory}"
mkdir "$TASK"
TASK=$(realpath "$TASK")
mkdir "$TASK/home" "$TASK/project" "$TASK/tmp"
export HOME="$TASK/home" TMPDIR="$TASK/tmp"
unset LAKEPORT_REPO LAKEPORT_TOOLCHAIN_CONFIG
"$ROOT/packages/lakeport-npm/pack-linux.sh" "$TASK/packs"
cd "$TASK/project"
npm install --offline --ignore-scripts --no-audit --no-fund "$TASK"/packs/*.tgz
npx --offline lakeport init npx-app
npm create --offline lakeport@0.0.0-starter.1 create-app
cmp npx-app/src/App.lp create-app/src/App.lp
# Explicitly uses checkout resources; this is not the portable bootstrap gate.
LAKEPORT_REPO="$ROOT" npx --offline lakeport check npx-app
