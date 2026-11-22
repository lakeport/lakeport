#!/usr/bin/env bash
# The singleton link harness is retired. Build a real production root via the
# app builder; canonical decoder/mirror and translation-unit evidence is separate.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
exec "$HERE/../build_windows_app.sh" "$@"
