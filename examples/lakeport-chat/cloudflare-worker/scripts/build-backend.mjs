// Reproducible local Lean -> C -> Wasm build. Existing shared archives are read-only.
import { mkdir, readFile, writeFile, statfs } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';
const lockDir = '/home/ubuntu/.cache/lakeport/tasks/harbor-backend';
await mkdir(lockDir, { recursive: true });
if (!process.argv.includes('--locked')) {
  const r = spawnSync('flock', [lockDir + '/build.lock', process.execPath, import.meta.filename, '--locked'], { stdio: 'inherit', env: process.env });
  process.exit(r.status ?? 1);
}
const root = resolve(import.meta.dirname, '../../../..');
const task = '/home/ubuntu/.cache/lakeport/tasks/harbor-backend';
const tc = '/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux';
const em = '/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten';
const rt = '/home/ubuntu/.cache/lakeport/shared/lakeport-web-runtime';
const backend = root + '/examples/lakeport-chat/backend';
const out = root + '/examples/lakeport-chat/cloudflare-worker/src/compiled';
await mkdir(task + '/tmp', { recursive: true }); await mkdir(out, { recursive: true });
const disk = await statfs(task); if (disk.bavail * disk.bsize < 1024 ** 3) throw Error('Backend build requires 1 GiB available disk');
const run = (cmd, args, opts = {}) => { const r = spawnSync(cmd, args, { cwd: backend, env: { ...process.env, TMPDIR: task + '/tmp', LEAN_PATH: task }, stdio: 'inherit', ...opts }); if (r.status !== 0) throw Error(cmd + ' failed: ' + r.status + '\n' + (r.stdout ?? '') + (r.stderr ?? '')); return r; };
// The pre-existing zero-byte compile locks retain their identity.
const locked = (cmd, args) => run('flock', ['/dev/shm/lakeport-pure-compile.lock', 'flock', '/tmp/lakeport-lean-build.lock', cmd, ...args]);
const sha = async p => createHash('sha256').update(await readFile(p)).digest('hex');
const modules = [
  ['LakeportEffects.Types', root + '/packages/lakeport-effects/src/LakeportEffects/Types.lean'],
  ['LakeportEffects.Outbox', root + '/packages/lakeport-effects/src/LakeportEffects/Outbox.lean'],
  ...['Types', 'Wire', 'V1', 'Versions', 'Api', 'AttachmentsV1'].map(n => ['HarborContract.' + n, root + '/examples/lakeport-chat/shared/HarborContract/' + n + '.lean']),
  ['Harbor.AttachmentPolicy', backend + '/Harbor/AttachmentPolicy.lean'],
  ['Harbor.Backend', backend + '/Harbor/Backend.lean']
];
const subjects = [...modules.map(([, path]) => path), backend + '/abi.c', backend + '/Harbor/Audit.lean'];
const initialHashes = new Map(await Promise.all(subjects.map(async path => [path, await sha(path)])));
for (const [name, path] of modules) {
  const dest = task + '/' + name.replaceAll('.', '/'); await mkdir(dest.slice(0, dest.lastIndexOf('/')), { recursive: true });
  locked(tc + '/bin/lean', ['--root=' + (name.startsWith('HarborContract') ? root + '/examples/lakeport-chat/shared' : name.startsWith('LakeportEffects') ? root + '/packages/lakeport-effects/src' : backend), '-o', dest + '.olean', '-c', dest + '.c', path]);
}
const audit = run('flock', ['/dev/shm/lakeport-pure-compile.lock', 'flock', '/tmp/lakeport-lean-build.lock', tc + '/bin/lean', 'Harbor/Audit.lean'], { stdio: 'pipe', encoding: 'utf8' });
const auditText = audit.stdout + audit.stderr;
if (auditText.includes('sorryAx')) throw Error('Backend theorem depends on sorryAx');
await writeFile(task + '/axioms.log', auditText);
const c = await readFile(task + '/Harbor/Backend.c', 'utf8');
// This small module has no out-of-range scalar literals; reject rather than silently miscompile.
for (const m of c.matchAll(/lean_unsigned_to_nat\((\d+)u\)/g)) if (BigInt(m[1]) >= 2147483648n) throw Error('Requires CLI WasmNatLit lowering: ' + m[1]);
const flags = ['-Oz', '-DNDEBUG', '-ffp-contract=off', '-fdata-sections', '-ffunction-sections', '-fvisibility=hidden', '-fwasm-exceptions', '-DLEAN_EMSCRIPTEN', '-I' + rt + '/build/include'];
const objects = [];
for (const [name] of modules) {
  const dest = task + '/' + name.replaceAll('.', '/');
  const sourceC = await readFile(dest + '.c', 'utf8');
  for (const m of sourceC.matchAll(/lean_unsigned_to_nat\((\d+)u\)/g)) if (BigInt(m[1]) >= 2147483648n) throw Error('Requires CLI WasmNatLit lowering: ' + name + ':' + m[1]);
  locked(em + '/emcc', [...flags, '-c', dest + '.c', '-o', dest + '.o']); objects.push(dest + '.o');
}
locked(em + '/emcc', [...flags, '-c', backend + '/abi.c', '-o', task + '/abi.o']);
locked(em + '/em++', ['-Oz', '-fwasm-exceptions', '--no-entry', '-sMODULARIZE=1', '-sEXPORT_ES6=1', '-sEXPORT_NAME=createHarborBackend', '-sENVIRONMENT=web', '-sALLOW_MEMORY_GROWTH=1', '-sINITIAL_MEMORY=16777216', '-sSTACK_SIZE=1048576', '-sDYNAMIC_EXECUTION=0', '-sERROR_ON_UNDEFINED_SYMBOLS=1', '-Wl,--gc-sections', '-Wl,--wrap=lean_string_data', '-sEXPORTED_FUNCTIONS=_hb_init,_hb_begin,_hb_push,_hb_run,_hb_field,_hb_length,_malloc,_free', ...objects, task + '/abi.o', rt + '/build/init/libInit.a', rt + '/build/leanrt/libleanrt.a', rt + '/build/libuv/libuv.a', '-o', out + '/backend.js']);
for (const [path, initial] of initialHashes) if (await sha(path) !== initial) throw Error('Source changed during backend build: ' + path);

await writeFile(out + '/receipt.json', JSON.stringify({ schema: 1, compiler: tc + '/bin/lean', compilerSha256: await sha(tc + '/bin/lean'), leanSourceSha256: await sha(backend + '/Harbor/Backend.lean'), abiSha256: await sha(backend + '/abi.c'), wasmSha256: await sha(out + '/backend.wasm'), wasmBytes: (await readFile(out + '/backend.wasm')).length, runtime: { initSha256: await sha(rt + '/build/init/libInit.a'), leanrtSha256: await sha(rt + '/build/leanrt/libleanrt.a'), libuvSha256: await sha(rt + '/build/libuv/libuv.a') }, policyExecution: 'compiled Lean Wasm; no JS or remote fallback', sources: await Promise.all(modules.map(async ([module, path]) => ({ module, path, sha256: await sha(path) }))), checker: { exitCode: audit.status, axiomAudit: auditText, auditSha256: await sha(task + '/axioms.log'), auditSourceSha256: await sha(backend + '/Harbor/Audit.lean') }, exclusions: ['SQL atomicity and snapshot fidelity', 'authentication', 'compiler/runtime/ABI correctness', 'transport codec conformance'] }, null, 2) + '\n');
