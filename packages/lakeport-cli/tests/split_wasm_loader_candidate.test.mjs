import {test} from 'node:test';
import assert from 'node:assert/strict';
import {webcrypto, createHash} from 'node:crypto';
import {createCandidateSplitHook, admitCandidateSplitManifest, parseCandidatePlaceholderMap} from './split_wasm_loader_candidate.mjs';
import {instantiateWasmModule} from '../web-runtime/hydration-scheduler.mjs';

const sha = bytes => createHash('sha256').update(bytes).digest('hex');
const text = x => new TextEncoder().encode(x);
function fixture(change = () => {}) {
  const primary = Uint8Array.of(1, 2), secondary = Uint8Array.of(3, 4), map = text('0:10\n1:20\n');
  const manifest = {schema: 'lakeport-hydration-manifest/1', splitting_mode: 'wasm-split-deferred',
    core_chunk: {id: 'core', wasm: '/wasm/core.wasm', wasm_sha256: sha(primary), wasm_raw_bytes: primary.length},
    deferred_chunks: [{id: 'deferred', wasm: '/wasm/chunk-deferred.wasm', wasm_sha256: sha(secondary), wasm_raw_bytes: secondary.length,
      placeholder_map: '/wasm/core.wasm.placeholders', placeholder_map_sha256: sha(map), placeholder_count: 2,
      split_function_count: 2, placeholder_namespace: 'lakeport_placeholders', import_namespace: 'lakeport_primary', export_prefix: 'lp_split_'}],
    routes: [{route: '/', static_only: false, chunks: ['core']}]};
  change(manifest);
  const manifestBytes = text(JSON.stringify(manifest));
  const files = new Map([['/hydration-manifest.json', manifestBytes], ['/wasm/core.wasm', primary],
    ['/wasm/chunk-deferred.wasm', secondary], ['/wasm/core.wasm.placeholders', map]]);
  const descriptor = {url: '/hydration-manifest.json', sha256: sha(manifestBytes)};
  const calls = [], stages = [], before = [() => 0, () => 1], after = [() => 10, () => 20];
  const table = {length: 2, get: i => before[i]};
  let receiveCount = 0, compileCount = 0;
  const options = {baseUrl: 'https://app.example/', crypto: webcrypto, logError: false,
    fetch: async (url, init) => {
      calls.push({url, init}); const bytes = files.get(new URL(url).pathname);
      return bytes ? new Response(bytes) : new Response('missing', {status: 404});
    },
    WebAssembly: {
      compile: async bytes => { compileCount++; stages.push('compile'); return {primary: bytes[0] === 1}; },
      Module: {imports: module => module.primary
        ? [{module: 'lakeport_placeholders', name: 'a', kind: 'function'}, {module: 'lakeport_placeholders', name: 'b', kind: 'function'}]
        : [{module: 'lakeport_primary', name: 'table', kind: 'table'}, {module: 'lakeport_primary', name: 'memory', kind: 'memory'}]},
      instantiate: async (module, imports) => {
        if (module.primary) { stages.push('primary'); assert.equal(typeof imports.lakeport_placeholders.a, 'function'); return {exports: {table, memory: {}}}; }
        stages.push('secondary'); assert.equal(imports.lakeport_primary.table, table); table.get = i => after[i]; return {exports: {}};
      },
    }};
  const factory = opts => new Promise(resolve => { opts.instantiateWasm({}, () => {
    receiveCount++; stages.push('receive'); resolve({initialized: true});
  }); });
  const hook = () => createCandidateSplitHook(descriptor, options);
  const run = () => { const h = hook(); return {h, result: instantiateWasmModule(factory, {}, {streamingHook: h})}; };
  return {manifest, descriptor, files, options, calls, stages, table, factory, hook, run,
    receiveCount: () => receiveCount, compileCount: () => compileCount};
}

await test('candidate eagerly patches every mapped slot before delivering; no monolithic request', async () => {
  const f = fixture(), {h, result} = f.run();
  assert.deepEqual(await result, {initialized: true}); await h.settled;
  assert.deepEqual(f.stages, ['compile', 'compile', 'primary', 'secondary', 'receive']);
  assert.equal(h.patches, 2); assert.equal(h.placeholderCalls, 0); assert.equal(h.deliverCount, 1);
  assert.equal(h.candidateMode, 'verified-eager-split-research');
  assert.deepEqual(f.calls.map(x => new URL(x.url).pathname).sort(), [...f.files.keys()].sort());
  assert(f.calls.every(x => x.init.redirect === 'error' && x.init.credentials === 'same-origin'));
  assert.equal(h({}, () => assert.fail('double receive')) instanceof Object, true);
  assert.equal(f.receiveCount(), 1);
});

await test('manifest digest pin is immutable across caller mutation', async () => {
  const f = fixture(), h = f.hook(); f.descriptor.sha256 = '0'.repeat(64);
  const result = await instantiateWasmModule(f.factory, {}, {streamingHook: h});
  assert(result.initialized);
});

await test('manifest and artifact digest/length, map and HTTP failures never fall back', async t => {
  const cases = [
    ['manifest hash', f => { f.descriptor.sha256 = '0'.repeat(64); }],
    ['core digest', f => f.files.set('/wasm/core.wasm', Uint8Array.of(9, 9))],
    ['secondary digest', f => f.files.set('/wasm/chunk-deferred.wasm', Uint8Array.of(8, 8))],
    ['secondary truncated', f => f.files.set('/wasm/chunk-deferred.wasm', Uint8Array.of(3))],
    ['core oversized', f => f.files.set('/wasm/core.wasm', Uint8Array.of(1, 2, 3))],
    ['missing secondary', f => f.files.delete('/wasm/chunk-deferred.wasm')],
    ['map digest', f => f.files.set('/wasm/core.wasm.placeholders', text('1:10\n0:20\n'))],
  ];
  for (const [name, alter] of cases) await t.test(name, async () => {
    const f = fixture(); alter(f); const {h, result} = f.run();
    await assert.rejects(result); assert.equal(h.state, 'failed'); assert.equal(f.receiveCount(), 0);
    assert.equal(f.compileCount(), 0); assert(!f.calls.some(x => x.url.includes('app_lp2.wasm')));
  });
});

await test('schema, paths, sizes, namespace, duplicate routes and unsupported partitions refuse', async t => {
  const cases = [
    x => { x.schema = 'next'; }, x => { x.splitting_mode = 'eager-core'; },
    x => { x.deferred_chunks.push(x.deferred_chunks[0]); },
    x => { x.core_chunk.wasm = '//evil.example/a'; }, x => { x.core_chunk.wasm = '/wasm/../core.wasm'; },
    x => { x.core_chunk.wasm = '/wasm/%2e%2e/core.wasm'; }, x => { x.core_chunk.wasm = '/wasm/core.wasm?q=1'; },
    x => { x.core_chunk.wasm_raw_bytes = 2 ** 32; }, x => { x.core_chunk.wasm_raw_bytes = 1.5; },
    x => { x.deferred_chunks[0].placeholder_namespace = 'env'; },
    x => { x.deferred_chunks[0].placeholder_count = 0; },
    x => { x.deferred_chunks[0].split_function_count = 1; },
    x => { x.routes.push(x.routes[0]); }, x => { x.routes[0].chunks = ['unknown']; },
    x => { x.routes[0].chunks = ['core', 'core']; }, x => { x.routes[0].chunks = ['deferred']; },
    x => { x.routes[0].static_only = true; },
  ];
  for (const [index, alter] of cases.entries()) await t.test(String(index), async () => {
    const f = fixture(alter), {result} = f.run(); await assert.rejects(result);
    assert.equal(f.compileCount(), 0); assert.equal(f.receiveCount(), 0);
  });
  assert.throws(() => createCandidateSplitHook({url: 'https://evil.example/a', sha256: '0'.repeat(64)}, fixture().options));
  assert.throws(() => createCandidateSplitHook({sha256: '0'.repeat(64)}, fixture().options));
  assert.throws(() => createCandidateSplitHook({url: '/a', sha256: 'bad'}, fixture().options));
  assert.throws(() => createCandidateSplitHook({url: '/a', sha256: '0'.repeat(64)}, {...fixture().options, baseUrl: 'file:///tmp/'}));
});

await test('placeholder maps reject truncation, duplicate identities and noncanonical integers', () => {
  for (const map of ['0:10\n1:20', '0:10\n0:20\n', '0:10\n1:10\n', '00:10\n1:20\n', '0:10\r\n1:20\n', '0:10\n4294967296:20\n']) {
    assert.throws(() => parseCandidatePlaceholderMap(map, 2));
  }
  const f = fixture(), plan = admitCandidateSplitManifest(f.manifest, f.options.baseUrl);
  f.manifest.core_chunk.wasm = '/changed'; assert.equal(plan.core.url, 'https://app.example/wasm/core.wasm');
  assert(Object.isFrozen(plan) && Object.isFrozen(plan.core));
});

await test('foreign imports and incomplete table patching refuse delivery', async t => {
  for (const mode of ['foreign', 'wrong-placeholder-kind', 'missing-export', 'unpatched']) await t.test(mode, async () => {
    const f = fixture();
    const originalImports = f.options.WebAssembly.Module.imports;
    f.options.WebAssembly.Module.imports = module => {
      const rows = originalImports(module);
      if (!module.primary && mode === 'foreign') rows[0].module = 'env';
      if (module.primary && mode === 'wrong-placeholder-kind') rows[0].kind = 'memory';
      if (!module.primary && mode === 'missing-export') rows[1].name = 'missing';
      return rows;
    };
    if (mode === 'unpatched') {
      const original = f.options.WebAssembly.instantiate;
      f.options.WebAssembly.instantiate = (module, imports) => module.primary ? original(module, imports) : {exports: {}};
    }
    const {result, h} = f.run(); await assert.rejects(result); assert.equal(f.receiveCount(), 0); assert.equal(h.state, 'failed');
  });
});

await test('abort during secondary compilation never instantiates or delivers a late result', async () => {
  const f = fixture(), controller = new AbortController(); f.options.signal = controller.signal;
  let release, entered;
  const waiting = new Promise(resolve => { entered = resolve; });
  f.options.WebAssembly.compile = bytes => bytes[0] === 1 ? Promise.resolve({primary: true}) : new Promise(resolve => {
    release = () => resolve({primary: false}); entered();
  });
  const {h, result} = f.run(); await waiting;
  controller.abort(new Error('cancel test')); await assert.rejects(result, /cancel test/);
  release(); await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.state, 'aborted'); assert.equal(f.receiveCount(), 0); assert(!f.stages.includes('primary'));
});

await test('a primary start calling an unpatched placeholder fails instead of executing a fallback', async () => {
  const f = fixture();
  f.options.WebAssembly.instantiate = async (_module, imports) => imports.lakeport_placeholders.a();
  const {h, result} = f.run(); await assert.rejects(result, /unpatched split placeholder/);
  assert.equal(h.placeholderCalls, 1); assert.equal(h.deliverCount, 0); assert.equal(f.receiveCount(), 0);
});

await test('pre-aborted hooks perform no fetch', async () => {
  const f = fixture(); f.options.signal = AbortSignal.abort(new Error('already cancelled'));
  const {h, result} = f.run(); await assert.rejects(result, /already cancelled/);
  assert.equal(h.state, 'aborted'); assert.equal(f.calls.length, 0);
});

await test('a late fetch body is cancelled after abort, without parsing or compilation', async () => {
  const f = fixture(), controller = new AbortController(); f.options.signal = controller.signal;
  let release, cancelled = 0;
  f.options.fetch = () => new Promise(resolve => { release = resolve; });
  const {h, result} = f.run(); controller.abort(new Error('cancel fetch'));
  await assert.rejects(result, /cancel fetch/);
  release(new Response(new ReadableStream({cancel() { cancelled++; }})));
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(cancelled, 1); assert.equal(h.state, 'aborted'); assert.equal(f.compileCount(), 0);
});

await test('oversized manifest streams are refused before JSON parsing or compilation', async () => {
  const f = fixture(); f.files.set('/hydration-manifest.json', new Uint8Array(512 * 1024 + 1));
  const {result} = f.run(); await assert.rejects(result, /exceeds declared bound/); assert.equal(f.compileCount(), 0);
});

await test('observable redirects are refused and their bodies cancelled', async () => {
  const f = fixture(); let cancelled = 0;
  f.options.fetch = async () => ({ok: true, redirected: true, url: 'https://evil.example/manifest',
    body: new ReadableStream({cancel() { cancelled++; }})});
  const {result} = f.run(); await assert.rejects(result, /redirect refused/);
  assert.equal(cancelled, 1); assert.equal(f.compileCount(), 0);
});

await test('abort cancels a stalled response reader even when fetch ignores its signal', async () => {
  const f = fixture(), controller = new AbortController(); f.options.signal = controller.signal;
  let entered, cancelled = 0, body;
  const reading = new Promise(resolve => { entered = resolve; });
  f.options.fetch = async () => {
    body = new ReadableStream({
      pull() { entered(); },
      // A transport's cleanup may itself never settle. Startup must still reject,
      // and the pending read must be cancelled and its lock released.
      cancel() { cancelled++; return new Promise(() => {}); },
    });
    return new Response(body);
  };
  const {h, result} = f.run(); await reading;
  controller.abort(new Error('cancel stalled reader'));
  await assert.rejects(result, /cancel stalled reader/);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(cancelled, 1);
  assert.equal(body.locked, false);
  assert.equal(h.state, 'aborted'); assert.equal(h.deliverCount, 0);
  assert.equal(f.compileCount(), 0);
});

await test('failed secondary cancels an already-reading sibling without late delivery', async () => {
  const f = fixture(), originalFetch = f.options.fetch;
  let entered, cancelled = 0, body;
  const reading = new Promise(resolve => { entered = resolve; });
  f.options.fetch = async (url, init) => {
    const path = new URL(url).pathname;
    if (path === '/wasm/core.wasm') {
      body = new ReadableStream({pull() { entered(); }, cancel() { cancelled++; }});
      return new Response(body);
    }
    if (path === '/wasm/chunk-deferred.wasm') {
      await reading;
      return new Response('missing', {status: 404});
    }
    return originalFetch(url, init);
  };
  const {h, result} = f.run();
  await assert.rejects(result, /fetch failed/);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(cancelled, 1); assert.equal(body.locked, false);
  assert.equal(h.state, 'failed'); assert.equal(h.deliverCount, 0);
  assert.equal(f.compileCount(), 0);
});

// Production startup additionally verifies factory bytes before executing them.
const {prepareSplitStartup} = await import('../web-runtime/split-wasm-loader.mjs');
function startupFixture() {
  const js = text('export default function verifiedFactory() {}');
  const f = fixture(m => Object.assign(m.core_chunk, {
    js: '/wasm/app_lp2.js', js_sha256: sha(js), js_raw_bytes: js.length,
  }));
  f.files.set('/wasm/app_lp2.js', js);
  const descriptor = {...f.descriptor, schema: 'lakeport-split-startup/1', mode: 'verified-eager', initializationChunks: ['core','deferred'], progressive: false};
  let imports = 0, revokes = 0;
  const options = {...f.options,
    URL: {createObjectURL: value => URL.createObjectURL(value), revokeObjectURL: url => { revokes++; URL.revokeObjectURL(url); }},
    importModule: async url => {
      imports++;
      assert.equal(await (await fetch(url)).text(), new TextDecoder().decode(js));
      return {default: f.factory};
    }};
  return {...f, js, descriptor, options, imports: () => imports, revokes: () => revokes};
}
await test('production split startup imports only verified factory bytes and fetches manifest once', async () => {
  const f = startupFixture(), ready = await prepareSplitStartup(f.descriptor, f.options);
  assert.equal(f.imports(), 1); assert.equal(f.revokes(), 1); assert.equal(f.compileCount(), 0);
  assert.deepEqual(await instantiateWasmModule(ready.factory, {}, {streamingHook: ready.streamingHook}), {initialized: true});
  assert.equal(ready.streamingHook.loadingMode, 'verified-eager-split');
  assert.equal(ready.streamingHook.patches, 2);
  assert.equal(f.calls.filter(x => new URL(x.url).pathname === '/hydration-manifest.json').length, 1);
  assert.equal(f.calls.length, 5); assert(!f.calls.some(x => x.url.endsWith('.wasm') && x.url.includes('app_lp2')));
});
await test('production factory tamper or truncation is refused before any module import or Wasm compile', async t => {
  for (const mode of ['tamper', 'missing', 'short']) await t.test(mode, async () => {
    const f = startupFixture();
    if (mode === 'missing') f.files.delete('/wasm/app_lp2.js');
    else if (mode === 'short') f.files.set('/wasm/app_lp2.js', f.js.slice(1));
    else { const changed = f.js.slice(); changed[0] ^= 1; f.files.set('/wasm/app_lp2.js', changed); }
    await assert.rejects(prepareSplitStartup(f.descriptor, f.options));
    assert.equal(f.imports(), 0); assert.equal(f.revokes(), 0); assert.equal(f.compileCount(), 0);
  });
});
await test('production descriptor and factory export refusals do not select monolithic loading', async t => {
  for (const mode of ['schema', 'mode', 'digest', 'initialization-closure', 'progressive', 'export', 'csp']) await t.test(mode, async () => {
    const f = startupFixture();
    if (mode === 'schema') f.descriptor.schema = 'future';
    if (mode === 'mode') f.descriptor.mode = 'progressive';
    if (mode === 'digest') f.descriptor.sha256 = '0'.repeat(64);
    if (mode === 'initialization-closure') f.descriptor.initializationChunks = ['core'];
    if (mode === 'progressive') f.descriptor.progressive = true;
    if (mode === 'export') f.options.importModule = async () => ({default: {}});
    if (mode === 'csp') f.options.importModule = async () => { throw new Error('CSP refused blob module'); };
    await assert.rejects(prepareSplitStartup(f.descriptor, f.options));
    assert.equal(f.compileCount(), 0);
    assert.equal(f.revokes(), ['export', 'csp'].includes(mode) ? 1 : 0);
  });
});
await test('abort during verified factory import revokes its URL and prevents factory delivery', async () => {
  const f = startupFixture(), ac = new AbortController(); let finishImport, started;
  const importStarted = new Promise(resolve => { started = resolve; });
  f.options.signal = ac.signal;
  f.options.importModule = async () => new Promise(resolve => { finishImport = resolve; started(); });
  const pending = prepareSplitStartup(f.descriptor, f.options);
  await importStarted;
  ac.abort(new Error('factory startup cancelled'));
  finishImport({default: f.factory});
  await assert.rejects(pending, /factory startup cancelled/);
  assert.equal(f.revokes(), 1); assert.equal(f.compileCount(), 0); assert.equal(f.receiveCount(), 0);
});
