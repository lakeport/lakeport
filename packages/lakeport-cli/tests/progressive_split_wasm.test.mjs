import {test} from 'node:test';
import assert from 'node:assert/strict';
import {webcrypto, createHash} from 'node:crypto';
import {
  admitSplitManifest,
  createSplitWasmHook,
  prepareSplitStartup,
} from '../web-runtime/split-wasm-loader.mjs';
import {
  HydrationScheduler,
  instantiateWasmModule,
} from '../web-runtime/hydration-scheduler.mjs';

const sha = (bytes) => createHash('sha256').update(bytes).digest('hex');
const utf8 = (s) => new TextEncoder().encode(s);

// ---------------------------------------------------------------------------
// Minimal real WebAssembly binary builder for real V8 shared-table split tests
// ---------------------------------------------------------------------------
function uleb(n) {
  const out = [];
  do {
    let b = n & 0x7f;
    n >>>= 7;
    if (n !== 0) b |= 0x80;
    out.push(b);
  } while (n !== 0);
  return out;
}

function sleb(n) {
  const out = [];
  let more = true;
  while (more) {
    let b = n & 0x7f;
    n >>= 7;
    if ((n === 0 && (b & 0x40) === 0) || (n === -1 && (b & 0x40) !== 0)) {
      more = false;
    } else {
      b |= 0x80;
    }
    out.push(b);
  }
  return out;
}

function wasmStr(s) {
  const bytes = [...utf8(s)];
  return [...uleb(bytes.length), ...bytes];
}

function section(id, payload) {
  return [id, ...uleb(payload.length), ...payload];
}

function vec(items) {
  const flat = items.flat();
  return [...uleb(items.length), ...flat];
}

/**
 * Build a real Wasm primary module (`core.wasm`):
 * - imports `lakeport_placeholders.ph_0 : () -> i32` (func 0)
 * - defines table 0 (funcref, min 2) initialized with `[func 0]` at slot 0
 * - defines `render_core() -> i32` returning 42 (func 1, exported)
 * - defines `invoke_deferred() -> i32` doing `call_indirect (type 0) (i32.const 0)` (func 2, exported)
 * - exports `table`, `render_core`, `invoke_deferred`
 */
function buildRealPrimaryWasm() {
  const typeSec = section(1, vec([
    [0x60, 0x00, 0x01, 0x7f], // type 0: () -> i32
  ]));
  const importSec = section(2, vec([
    [...wasmStr('lakeport_placeholders'), ...wasmStr('ph_0'), 0x00, 0x00],
  ]));
  const funcSec = section(3, vec([[0x00], [0x00]])); // func 1, func 2 both type 0
  const tableSec = section(4, vec([
    [0x70, 0x00, 0x02], // funcref, min=2
  ]));
  const exportSec = section(7, vec([
    [...wasmStr('table'), 0x01, 0x00],
    [...wasmStr('render_core'), 0x00, 0x01],
    [...wasmStr('invoke_deferred'), 0x00, 0x02],
  ]));
  const elemSec = section(9, vec([
    [0x00, 0x41, 0x00, 0x0b, ...vec([[0x00]])], // active table 0, offset 0, [func 0]
  ]));
  const bodyCore = [0x00, 0x41, ...sleb(42), 0x0b]; // i32.const 42; end
  const bodyCallDeferred = [0x00, 0x41, 0x00, 0x11, 0x00, 0x00, 0x0b]; // i32.const 0; call_indirect type 0 table 0; end
  const codeSec = section(10, vec([
    [...uleb(bodyCore.length), ...bodyCore],
    [...uleb(bodyCallDeferred.length), ...bodyCallDeferred],
  ]));
  return new Uint8Array([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    ...typeSec, ...importSec, ...funcSec, ...tableSec, ...exportSec, ...elemSec, ...codeSec,
  ]);
}

/**
 * Build a real Wasm secondary module (`chunk-deferred.wasm`):
 * - imports `lakeport_primary.table` (table 0, funcref, min 2)
 * - defines `deferred_impl() -> i32` returning 1337 (func 0)
 * - active elem segment patches slot 0 of `lakeport_primary.table` with func 0
 */
function buildRealSecondaryWasm() {
  const typeSec = section(1, vec([
    [0x60, 0x00, 0x01, 0x7f], // type 0: () -> i32
  ]));
  const importSec = section(2, vec([
    [...wasmStr('lakeport_primary'), ...wasmStr('table'), 0x01, 0x70, 0x00, 0x02],
  ]));
  const funcSec = section(3, vec([[0x00]]));
  const elemSec = section(9, vec([
    [0x00, 0x41, 0x00, 0x0b, ...vec([[0x00]])], // active table 0, offset 0, [func 0]
  ]));
  const bodyDeferred = [0x00, 0x41, ...sleb(1337), 0x0b]; // i32.const 1337; end
  const codeSec = section(10, vec([
    [...uleb(bodyDeferred.length), ...bodyDeferred],
  ]));
  return new Uint8Array([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    ...typeSec, ...importSec, ...funcSec, ...elemSec, ...codeSec,
  ]);
}

function makeRealProgressiveFixture({
  manifestMutator = () => {},
  descriptorMutator = () => {},
  tamperSecondaryAfterManifest = null,
} = {}) {
  const primary = buildRealPrimaryWasm();
  const secondary = buildRealSecondaryWasm();
  const map = utf8('0:2\n');
  const factoryBytes = utf8('export default function factory(opts){ return new Promise(r => opts.instantiateWasm({}, inst => r({ exports: inst.exports }))); }\n');

  const manifest = {
    schema: 'lakeport-hydration-manifest/1',
    splitting_mode: 'wasm-split-deferred',
    loading_mode: 'progressive-deferred',
    split_plan_admitted: true,
    core_chunk: {
      id: 'core',
      wasm: '/wasm/core.wasm',
      wasm_sha256: sha(primary),
      wasm_raw_bytes: primary.length,
      js: '/wasm/factory.mjs',
      js_sha256: sha(factoryBytes),
      js_raw_bytes: factoryBytes.length,
    },
    deferred_chunks: [{
      id: 'deferred',
      wasm: '/wasm/chunk-deferred.wasm',
      wasm_sha256: sha(secondary),
      wasm_raw_bytes: secondary.length,
      placeholder_map: '/wasm/core.wasm.placeholders',
      placeholder_map_sha256: sha(map),
      placeholder_count: 1,
      split_function_count: 1,
      placeholder_namespace: 'lakeport_placeholders',
      import_namespace: 'lakeport_primary',
      export_prefix: 'lp_split_',
    }],
    routes: [
      { route: '/', static_only: false, chunks: ['core'] },
      { route: '/settings', static_only: false, chunks: ['core', 'deferred'] },
    ],
  };
  manifestMutator(manifest);
  const manifestBytes = utf8(JSON.stringify(manifest));
  const manifestSha = sha(manifestBytes);
  const manifestPath = `/hydration-manifest-${manifestSha}.json`;

  const files = new Map([
    [manifestPath, manifestBytes],
    ['/wasm/core.wasm', primary],
    ['/wasm/chunk-deferred.wasm', tamperSecondaryAfterManifest ?? secondary],
    ['/wasm/core.wasm.placeholders', map],
    ['/wasm/factory.mjs', factoryBytes],
  ]);

  const descriptor = {
    schema: 'lakeport-split-startup/1',
    mode: 'progressive-deferred',
    url: manifestPath,
    sha256: manifestSha,
    initializationChunks: ['core'],
    progressive: true,
  };
  descriptorMutator(descriptor);

  const fetchedPaths = [];
  const fetchImpl = async (url, init) => {
    const pathname = new URL(url).pathname;
    fetchedPaths.push({ pathname, init });
    const bytes = files.get(pathname);
    if (!bytes) return new Response('not found', { status: 404 });
    return new Response(bytes, { status: 200 });
  };

  const createdBlobUrls = new Map();
  let urlSeq = 0;
  const URLImpl = {
    createObjectURL(blob) {
      const id = `blob:test-${++urlSeq}`;
      createdBlobUrls.set(id, blob);
      return id;
    },
    revokeObjectURL(id) {
      createdBlobUrls.delete(id);
    },
  };

  const importModule = async (blobUrl) => {
    assert.ok(createdBlobUrls.has(blobUrl), 'expected live verified Blob URL');
    return {
      default: (opts) => new Promise((resolve) => {
        opts.instantiateWasm({}, (instance) => {
          resolve({ exports: instance.exports });
        });
      }),
    };
  };

  return {
    manifest,
    descriptor,
    files,
    fetchedPaths,
    options: {
      baseUrl: 'https://app.example/',
      fetch: fetchImpl,
      crypto: webcrypto,
      WebAssembly,
      URL: URLImpl,
      Blob,
      importModule,
      logError: false,
    },
  };
}

// ---------------------------------------------------------------------------
// (a) Only core.wasm is fetched at boot; chunk-deferred.wasm is NOT fetched
// ---------------------------------------------------------------------------
await test('(a) progressive-deferred boot fetches only core.wasm + map, never chunk-deferred.wasm', async () => {
  const f = makeRealProgressiveFixture();
  const startup = await prepareSplitStartup(f.descriptor, f.options);
  assert.equal(startup.loadingMode, 'progressive-deferred');
  assert.equal(startup.isDeferredLoaded(), false);

  const mod = await instantiateWasmModule(startup.factory, { locateFile: startup.locateFile }, {
    streamingHook: startup.streamingHook,
  });
  await startup.streamingHook.settled;

  const paths = f.fetchedPaths.map((x) => x.pathname);
  assert.ok(paths.includes('/wasm/core.wasm'), 'core.wasm must be fetched at boot');
  assert.ok(paths.includes('/wasm/core.wasm.placeholders'), 'placeholder map must be fetched at boot');
  assert.ok(paths.includes('/wasm/factory.mjs'), 'verified factory must be fetched at boot');
  assert.ok(!paths.includes('/wasm/chunk-deferred.wasm'), 'chunk-deferred.wasm MUST NOT be fetched at boot');
  assert.ok(!paths.some((p) => p.includes('app_lp2.wasm')), 'monolithic fallback MUST NOT be fetched');
  assert.equal(startup.streamingHook.deferredLoaded, false);
  assert.equal(startup.streamingHook.deferredState, 'idle');
  assert.equal(startup.streamingHook.patches, 0);
  assert.equal(mod.exports.render_core(), 42);
});

// ---------------------------------------------------------------------------
// (b) Core executes without chunk-deferred.wasm; unpatched placeholder fails closed
// ---------------------------------------------------------------------------
await test('(b) core renders while unpatched deferred placeholder throws fail-closed without monolithic fallback', async () => {
  const f = makeRealProgressiveFixture();
  const startup = await prepareSplitStartup(f.descriptor, f.options);
  const mod = await instantiateWasmModule(startup.factory, { locateFile: startup.locateFile }, {
    streamingHook: startup.streamingHook,
  });

  // Core route logic succeeds cleanly without deferred chunk
  assert.equal(mod.exports.render_core(), 42);
  assert.equal(startup.streamingHook.placeholderCalls, 0);

  // Calling an unpatched deferred slot before promotion throws fail-closed
  assert.throws(
    () => mod.exports.invoke_deferred(),
    (err) => err instanceof Error && err.code === 'LAKEPORT_UNPATCHED_PLACEHOLDER' && /unpatched split placeholder/.test(err.message)
  );
  assert.equal(startup.streamingHook.placeholderCalls, 1);
  assert.ok(!f.fetchedPaths.some((x) => x.pathname === '/wasm/chunk-deferred.wasm'));
  assert.ok(!f.fetchedPaths.some((x) => x.pathname.includes('app_lp2.wasm')));
});

// ---------------------------------------------------------------------------
// (c) Deferred promotion via HydrationScheduler fetches, verifies SHA-256, patches table, and executes
// ---------------------------------------------------------------------------
await test('(c) HydrationScheduler promotion fetches chunk-deferred.wasm, verifies SHA-256, patches table, and runs deferred function', async () => {
  const f = makeRealProgressiveFixture();
  const startup = await prepareSplitStartup(f.descriptor, f.options);
  const mod = await instantiateWasmModule(startup.factory, { locateFile: startup.locateFile }, {
    streamingHook: startup.streamingHook,
  });

  const scheduler = new HydrationScheduler({
    loadDeferredChunk: startup.loadDeferredChunk,
    deferredLoaded: startup.isDeferredLoaded(),
  });

  const hydratedLog = [];
  // Register an eager core root (does NOT require deferred chunk)
  scheduler.registerRoot('core-nav', null, () => {
    hydratedLog.push({ root: 'core-nav', val: mod.exports.render_core() });
  }, { strategy: 'eager', requiresDeferred: false });

  // Register an on-demand deferred root (requires chunk-deferred.wasm)
  scheduler.registerRoot('settings-panel', null, () => {
    hydratedLog.push({ root: 'settings-panel', val: mod.exports.invoke_deferred() });
  }, { strategy: 'on-demand', requiresDeferred: true });

  // Core root hydrated immediately; deferred chunk still not fetched
  assert.deepEqual(hydratedLog, [{ root: 'core-nav', val: 42 }]);
  assert.ok(!f.fetchedPaths.some((x) => x.pathname === '/wasm/chunk-deferred.wasm'));

  // Trigger deferred promotion (e.g., user navigated to /settings or interacted with island)
  const promoted = await scheduler.promoteAsync('settings-panel', 'interaction');
  assert.equal(promoted, true);

  assert.equal(startup.isDeferredLoaded(), true);
  assert.equal(startup.streamingHook.deferredState, 'loaded');
  assert.equal(startup.streamingHook.patches, 1);
  assert.equal(scheduler.stats.deferredChunkLoads, 1);
  assert.equal(scheduler.stats.deferredChunkFailures, 0);

  // chunk-deferred.wasm fetched exactly once (idempotent on subsequent calls)
  const deferredFetches = f.fetchedPaths.filter((x) => x.pathname === '/wasm/chunk-deferred.wasm');
  assert.equal(deferredFetches.length, 1);
  await startup.loadDeferredChunk();
  assert.equal(f.fetchedPaths.filter((x) => x.pathname === '/wasm/chunk-deferred.wasm').length, 1);

  // Deferred function now runs cleanly through the patched indirect table slot
  assert.deepEqual(hydratedLog, [
    { root: 'core-nav', val: 42 },
    { root: 'settings-panel', val: 1337 },
  ]);
  assert.equal(mod.exports.invoke_deferred(), 1337);
  scheduler.dispose();
});

// ---------------------------------------------------------------------------
// (d) Tampered chunk-deferred.wasm hash fails closed without patching or monolithic fallback
// ---------------------------------------------------------------------------
await test('(d) tampered chunk-deferred.wasm fails closed on SHA-256 verification without patching or fallback', async () => {
  const realSecondary = buildRealSecondaryWasm();
  const tamperedSecondary = new Uint8Array(realSecondary);
  tamperedSecondary[tamperedSecondary.length - 2] ^= 0x01; // same byte length, different SHA-256

  const f = makeRealProgressiveFixture({ tamperSecondaryAfterManifest: tamperedSecondary });
  const startup = await prepareSplitStartup(f.descriptor, f.options);
  const mod = await instantiateWasmModule(startup.factory, { locateFile: startup.locateFile }, {
    streamingHook: startup.streamingHook,
  });

  // Boot succeeded with core only
  assert.equal(mod.exports.render_core(), 42);
  assert.equal(startup.isDeferredLoaded(), false);

  const deferredErrors = [];
  let deferredHydrateRan = false;
  const scheduler = new HydrationScheduler({
    loadDeferredChunk: startup.loadDeferredChunk,
    deferredLoaded: false,
    onDeferredError: (err) => deferredErrors.push(err),
  });

  scheduler.registerRoot('settings-panel', null, () => {
    deferredHydrateRan = true;
  }, { strategy: 'on-demand', requiresDeferred: true });

  await assert.rejects(
    scheduler.promoteAsync('settings-panel', 'interaction'),
    /split artifact digest mismatch/
  );

  // Fail-closed guarantees:
  assert.equal(deferredHydrateRan, false, 'deferred hydrateFn must never run on tampered chunk');
  assert.equal(startup.isDeferredLoaded(), false);
  assert.equal(startup.streamingHook.deferredState, 'failed');
  assert.equal(startup.streamingHook.patches, 0);
  assert.equal(deferredErrors.length, 1);
  assert.equal(scheduler.stats.deferredChunkFailures, 1);
  assert.ok(!f.fetchedPaths.some((x) => x.pathname.includes('app_lp2.wasm')), 'no monolithic fallback');

  // Table slot remains unpatched and still traps fail-closed
  assert.throws(
    () => mod.exports.invoke_deferred(),
    (err) => err instanceof Error && err.code === 'LAKEPORT_UNPATCHED_PLACEHOLDER'
  );

  // Subsequent loadDeferredChunk calls remain failed-closed (no silent recovery)
  await assert.rejects(startup.loadDeferredChunk(), /split artifact digest mismatch/);
  scheduler.dispose();
});

// ---------------------------------------------------------------------------
// (e) Negative / fail-closed admission tests: uncertified manifest & inconsistent descriptors
// ---------------------------------------------------------------------------
await test('(e) progressive-deferred descriptor refuses manifest that only admits verified-eager-joint', async () => {
  const f = makeRealProgressiveFixture({
    manifestMutator: (m) => {
      m.loading_mode = 'verified-eager-joint';
      m.split_plan_admitted = false;
    },
  });
  await assert.rejects(
    prepareSplitStartup(f.descriptor, f.options),
    /manifest does not admit progressive-deferred startup/
  );
  // Neither Wasm chunk nor factory should be fetched after manifest rejection
  assert.ok(!f.fetchedPaths.some((x) => x.pathname.endsWith('.wasm')));
  assert.ok(!f.fetchedPaths.some((x) => x.pathname.endsWith('.mjs')));
});

await test('(e) inconsistent progressive startup descriptors fail closed before any network fetch', async () => {
  const badDescriptors = [
    (d) => { d.mode = 'verified-eager'; d.progressive = true; d.initializationChunks = ['core']; },
    (d) => { d.mode = 'progressive-deferred'; d.progressive = false; d.initializationChunks = ['core']; },
    (d) => { d.mode = 'progressive-deferred'; d.progressive = true; d.initializationChunks = ['core', 'deferred']; },
    (d) => { d.mode = 'progressive-deferred'; d.progressive = true; d.initializationChunks = ['deferred']; },
  ];
  for (const mutate of badDescriptors) {
    const f = makeRealProgressiveFixture({ descriptorMutator: mutate });
    await assert.rejects(
      prepareSplitStartup(f.descriptor, f.options),
      /unsupported split startup descriptor/
    );
    assert.equal(f.fetchedPaths.length, 0, 'invalid descriptor must fail before any fetch');
  }

  // Unsupported loading_mode in manifest also fails closed
  const badManifest = makeRealProgressiveFixture({
    manifestMutator: (m) => { m.loading_mode = 'optimistic-unverified'; },
  });
  assert.throws(
    () => admitSplitManifest(badManifest.manifest, new URL('https://app.example/hydration-manifest.json')),
    /unsupported split manifest loading mode/
  );
});

await test('(e) HydrationScheduler deduplicates concurrent deferred loads and respects epoch cancellation', async () => {
  let loadCalls = 0;
  let releaseLoad;
  const loader = () => {
    loadCalls++;
    return new Promise((resolve) => {
      releaseLoad = () => resolve({ loaded: true, patches: 1, chunkId: 'deferred' });
    });
  };

  const scheduler = new HydrationScheduler({ loadDeferredChunk: loader, deferredLoaded: false });
  const hydrated = [];
  scheduler.registerRoot('r1', null, () => hydrated.push('r1'), { strategy: 'on-demand', requiresDeferred: true });
  scheduler.registerRoot('r2', null, () => hydrated.push('r2'), { strategy: 'on-demand', requiresDeferred: true });

  const p1 = scheduler.promoteAsync('r1', 'interaction');
  const p2 = scheduler.promoteAsync('r2', 'interaction');
  assert.equal(loadCalls, 1, 'concurrent deferred promotions must share a single in-flight fetch');

  // Navigate away (epoch advances) before deferred chunk finishes loading
  scheduler.advanceEpoch();
  releaseLoad();

  assert.equal(await p1, false, 'stale epoch root r1 must not hydrate');
  assert.equal(await p2, false, 'stale epoch root r2 must not hydrate');
  assert.deepEqual(hydrated, []);
  scheduler.dispose();
});
