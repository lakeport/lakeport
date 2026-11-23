# npm delivery and compiler-lock coordination

The local [Linux npm pack helper](../../packages/lakeport-npm/pack-linux.sh)
previously compiled its standalone initializer under a separate
`lakeport-lean-build.lock`. It now uses the established `pure-compile.lock` then
`lean-build.lock` pair, exports its build function without constructing a command
from path values, and requires `flock`. Output and cache paths are canonicalized
before build storage is created, including symlinked paths into `/dev/shm`.
Compiler temporary files remain under the disk-backed output directory.

The [four fixture tests](../../packages/lakeport-npm/test-pack-locks.py) execute the
actual helper with a compiler shim and real advisory locks. They verify both
locks block the compiler in order, reject the old single-lock mutant, and check
symlinked `/dev/shm` output/cache refusal. No compiler, SDK download or shared
lock is used by these fixtures. The unconditional `npm_pack_safety` step in
[CI](../../.github/workflows/ci.yml) runs syntax validation and these fixtures.
Hosted execution is a separate gate from the local four-test pass.

Parent also staged an actual Linux npm package using CLI artifact
`53e267fe...` and the previously accepted standalone initializer `b95da661...`.
Only the task-owned CLI copy received the package RPATH; its resulting digest was
`fc584857...`. Twelve offline steps passed: package creation, local npm install
with scripts disabled, `npx lakeport --version`, both scaffold entrypoints,
missing/placeholder/corrupt checksum refusal and unsupported-platform refusal.
Both scaffold routes produced identical source and configuration when given the
same explicit app name. The initial comparison used different names and failed
because the generated title and descriptor intentionally differ; that test error
was corrected without changing the scaffolder.

This is Linux launcher/package/scaffold evidence using reused native artifacts,
not a fresh compiler build, SDK bootstrap, non-Linux package or publication
claim. No postinstall downloader was found in the npm launcher. Managed runtime
setup remains a distinct acceptance boundary. Exact command outputs and source
binary/package hashes remain in the task evidence directory under
`polish-orchestration-ixh7p28u/npm-actual-delivery-smoke.json`. Owned package copies,
node_modules and npm caches were removed; borrowed source binaries were unchanged.
