# Renderer disk-only environment successor. Historical counter env is preserved.
# Source only for an explicitly resumed task; this file performs no build.
export LP_WORK=/home/ubuntu/.cache/lakeport/shared/lakeport-web-runtime
export LEAN_TC=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
export EMSDK=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44
export EM_CONFIG="$EMSDK/.emscripten"
export EM_CACHE="$LP_WORK/em-cache"
export LP_RENDERER_TASK_DIR="${LP_RENDERER_TASK_DIR:-/home/ubuntu/.cache/lakeport/tasks/renderer/shim-check}"
case "$LP_RENDERER_TASK_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/renderer/*) ;;
  *) echo 'Renderer task directory must be under the disk-backed renderer task root' >&2; return 2 ;;
esac
export TMPDIR="$LP_RENDERER_TASK_DIR/tmp"
export EM_TMPDIR="$TMPDIR"
export PATH="$EMSDK/upstream/emscripten:$EMSDK/upstream/bin:$PATH"
export JOBS=1 EMCC_CORES=1 CMAKE_BUILD_PARALLEL_LEVEL=1 MAKEFLAGS=-j1
mkdir -p "$TMPDIR"
