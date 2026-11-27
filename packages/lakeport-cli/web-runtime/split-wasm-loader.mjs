/** Verified shared-table split execution supporting both `verified-eager` (both
 * partitions installed before init) and `progressive-deferred` (only `core.wasm`
 * boots initially; `chunk-deferred.wasm` is fetched, SHA-256 verified, and
 * patched into the shared table on demand when formally admitted by the manifest).
 * Hashes bind bytes to the page's trusted manifest pin. No monolithic fallback.
 */
import {createStreamingWasmHook} from './hydration-scheduler.mjs';
import startupContract from './split-startup-contract.mjs';
const initializationChunks = Object.freeze([...startupContract.initializationChunks]);

const SHA = /^[0-9a-f]{64}$/;
const MAX_MANIFEST = 512 * 1024;
const MAX_WASM = 64 * 1024 * 1024;
const MAX_MAP = 256 * 1024;
const MAX_FACTORY = 8 * 1024 * 1024;
const PROGRESSIVE_MODE = 'progressive-deferred';
const object = x => x !== null && typeof x === 'object' && !Array.isArray(x);
function requireThat(ok, message) { if (!ok) throw new Error(message); }
function assetUrl(path, base) {
  requireThat(typeof path === 'string' && /^\/[A-Za-z0-9._/-]+$/.test(path) &&
    !path.startsWith('//') && path.slice(1).split('/').every(x => x && x !== '.' && x !== '..'),
  'non-canonical split artifact path');
  return new URL(path, base).href;
}
function chunk(value, base) {
  requireThat(object(value) && SHA.test(value.wasm_sha256) &&
    Number.isSafeInteger(value.wasm_raw_bytes) && value.wasm_raw_bytes > 0 &&
    value.wasm_raw_bytes <= MAX_WASM, 'invalid split chunk size or digest');
  return Object.freeze({url: assetUrl(value.wasm, base), sha256: value.wasm_sha256,
    bytes: value.wasm_raw_bytes});
}
export function admitSplitManifest(value, base) {
  requireThat(object(value) && value.schema === startupContract.manifestSchema &&
    value.splitting_mode === 'wasm-split-deferred', 'unsupported split manifest');
  const loadingMode = value.loading_mode === undefined ? 'verified-eager-joint' : value.loading_mode;
  requireThat(loadingMode === PROGRESSIVE_MODE || loadingMode === 'verified-eager-joint',
    'unsupported split manifest loading mode');
  requireThat(object(value.core_chunk) && value.core_chunk.id === 'core' &&
    Array.isArray(value.deferred_chunks) && value.deferred_chunks.length === 1,
  'split loader requires exactly one secondary partition');
  const deferred = value.deferred_chunks[0];
  requireThat(object(deferred) && deferred.id === 'deferred' &&
    deferred.placeholder_namespace === 'lakeport_placeholders' &&
    deferred.import_namespace === 'lakeport_primary' && deferred.export_prefix === 'lp_split_' &&
    Number.isSafeInteger(deferred.placeholder_count) && deferred.placeholder_count > 0 &&
    deferred.placeholder_count <= 65536 &&
    Number.isSafeInteger(deferred.split_function_count) &&
    deferred.split_function_count >= deferred.placeholder_count &&
    deferred.split_function_count <= 65536 &&
    SHA.test(deferred.placeholder_map_sha256), 'invalid secondary partition contract');
  const core = chunk(value.core_chunk, base), secondary = chunk(deferred, base);
  const mapUrl = assetUrl(deferred.placeholder_map, base);
  requireThat(new Set([core.url, secondary.url, mapUrl]).size === 3, 'duplicate artifact URL');
  requireThat(Array.isArray(value.routes) && value.routes.length > 0, 'missing routes');
  const routes = new Set();
  const deferredRoutes = [];
  for (const route of value.routes) {
    requireThat(object(route) && typeof route.route === 'string' && route.route.startsWith('/') &&
      !routes.has(route.route) && typeof route.static_only === 'boolean' && Array.isArray(route.chunks),
    'invalid or duplicate route');
    routes.add(route.route);
    requireThat(new Set(route.chunks).size === route.chunks.length &&
      route.chunks.every(x => x === 'core' || x === 'deferred') &&
      (route.static_only ? route.chunks.length === 0 : route.chunks.includes('core')),
    'invalid route chunk references');
    if (!route.static_only && route.chunks.includes('deferred')) {
      deferredRoutes.push(route.route);
    }
  }
  return Object.freeze({core, secondary, mapUrl, mapSha256: deferred.placeholder_map_sha256,
    placeholderCount: deferred.placeholder_count, loadingMode,
    deferredRoutes: Object.freeze(deferredRoutes)});
}
export function parsePlaceholderMap(text, count) {
  requireThat(typeof text === 'string' && text.endsWith('\n'), 'truncated placeholder map');
  const rows = text.slice(0, -1).split('\n'), slots = new Set(), functions = new Set();
  requireThat(rows.length === count, 'placeholder map count mismatch');
  const result = rows.map(row => {
    const match = /^(0|[1-9][0-9]*):(0|[1-9][0-9]*)$/.exec(row);
    requireThat(match, 'malformed placeholder map');
    const slot = Number(match[1]), fn = Number(match[2]);
    requireThat(Number.isSafeInteger(slot) && slot <= 0xffffffff && Number.isSafeInteger(fn) &&
      fn <= 0xffffffff && !slots.has(slot) && !functions.has(fn), 'duplicate or oversized placeholder map entry');
    slots.add(slot); functions.add(fn); return slot;
  });
  return Object.freeze(result);
}
async function digest(crypto, bytes) {
  const result = await crypto.subtle.digest('SHA-256', bytes);
  return [...new Uint8Array(result)].map(x => x.toString(16).padStart(2, '0')).join('');
}
function checkAbort(signal) {
  if (signal?.aborted) throw signal.reason ?? new DOMException('Aborted', 'AbortError');
}
function cancelBody(response) {
  try { if (response?.body && !response.body.locked) Promise.resolve(response.body.cancel()).catch(() => {}); } catch {}
}
async function readBounded(response, limit, signal, exact = null) {
  if (!response?.ok || !response.body || typeof response.body.getReader !== 'function') cancelBody(response);
  requireThat(response?.ok, `split fetch failed: ${response?.status ?? 'no response'}`);
  requireThat(response.body && typeof response.body.getReader === 'function', 'split fetch requires a readable body');
  const reader = response.body.getReader(), chunks = [];
  let length = 0, cancelled = false;
  const cancelReader = reason => {
    if (cancelled) return;
    cancelled = true;
    // Cancellation closes pending reads synchronously, but transport cleanup
    // may return a promise that never settles. Do not retain our reader lock
    // or delay terminal settlement while waiting for that cleanup.
    try { Promise.resolve(reader.cancel(reason)).catch(() => {}); } catch {}
  };
  const onAbort = () => cancelReader(signal.reason);
  signal?.addEventListener('abort', onAbort, {once: true});
  try {
    while (true) {
      checkAbort(signal);
      const {done, value} = await reader.read();
      checkAbort(signal);
      if (done) break;
      requireThat(value instanceof Uint8Array, 'invalid split response stream');
      length += value.byteLength;
      requireThat(length <= limit, 'split response exceeds declared bound');
      chunks.push(value);
    }
    requireThat(exact === null || length === exact, 'split artifact length mismatch');
    const bytes = new Uint8Array(length);
    let offset = 0;
    for (const value of chunks) { bytes.set(value, offset); offset += value.byteLength; }
    return bytes;
  } catch (error) {
    cancelReader(error);
    throw error;
  } finally {
    signal?.removeEventListener('abort', onAbort);
    try { reader.releaseLock(); } catch {}
  }
}

/** Uses the existing single-terminal factory lifecycle. No monolithic fallback.
 * Browser HTTP(S) semantics are explicit even when a Node test supplies fetch.
 */
export function createSplitWasmHook(descriptor, options = {}) {
  requireThat(object(descriptor) && typeof descriptor.url === 'string' && descriptor.url.length > 0 && SHA.test(descriptor.sha256), 'a pinned manifest digest is required');
  const progressiveRequested = descriptor.progressive === true || options.progressive === true;
  if (progressiveRequested && descriptor.mode !== undefined) {
    requireThat(descriptor.mode === PROGRESSIVE_MODE, 'progressive split hook requires progressive-deferred mode');
  }
  const expectedManifestSha = descriptor.sha256;
  const base = new URL(options.baseUrl);
  requireThat(['http:', 'https:'].includes(base.protocol) && !base.username && !base.password,
    'split base must be HTTP(S)');
  const manifestUrl = new URL(descriptor.url, base);
  requireThat(manifestUrl.origin === base.origin && !manifestUrl.username && !manifestUrl.password &&
    !manifestUrl.hash, 'split manifest must be same-origin');
  const fetchImpl = options.fetch ?? globalThis.fetch;
  const crypto = options.crypto ?? globalThis.crypto;
  const wasm = options.WebAssembly ?? globalThis.WebAssembly;
  requireThat(typeof fetchImpl === 'function' && typeof crypto?.subtle?.digest === 'function' &&
    typeof wasm?.compile === 'function' && typeof wasm?.instantiate === 'function' &&
    typeof wasm?.Module?.imports === 'function', 'missing split loader capability');
  let fetchSignal, placeholderCalls = 0, patches = 0;
  let deferredLoaded = false;
  let deferredState = 'idle'; // 'idle' | 'pending' | 'loaded' | 'failed'
  let deferredError = null;
  let deferredPromise = null;
  let deferredContext = null;

  async function fetchBytes(url, limit, exact, signalOverride = fetchSignal) {
    checkAbort(signalOverride);
    const response = await fetchImpl(url, {credentials: 'same-origin', redirect: 'error', signal: signalOverride});
    if (signalOverride?.aborted) { cancelBody(response); checkAbort(signalOverride); }
    // A supplied fetch must obey redirect:error; enforce its observable result too.
    if (response?.redirected || (response?.url && response.url !== url)) {
      cancelBody(response); throw new Error('split redirect refused');
    }
    return readBounded(response, limit, signalOverride, exact);
  }

  async function installSecondaryChunk(ctx, signalOverride = null) {
    const sig = signalOverride ?? options.signal ?? null;
    checkAbort(sig);
    const secondaryBytes = await fetchBytes(ctx.plan.secondary.url, ctx.plan.secondary.bytes, ctx.plan.secondary.bytes, sig);
    const secondaryHash = await digest(crypto, secondaryBytes);
    requireThat(secondaryHash === ctx.plan.secondary.sha256, 'split artifact digest mismatch');
    checkAbort(sig);
    const secondaryModule = await wasm.compile(secondaryBytes);
    checkAbort(sig);
    const secondaryImports = wasm.Module.imports(secondaryModule);
    requireThat(secondaryImports.every(x => x.module === 'lakeport_primary'), 'foreign secondary import namespace');
    const tables = secondaryImports.filter(x => x.kind === 'table');
    requireThat(tables.length === 1, 'split loader requires one shared secondary table');
    for (const item of secondaryImports) {
      requireThat(Object.hasOwn(ctx.primary.exports, item.name), 'missing secondary dependency');
    }
    const table = ctx.primary.exports[tables[0].name];
    requireThat(table && typeof table.get === 'function' && ctx.slots.every(x => x < table.length),
      'placeholder table bound mismatch');
    const before = ctx.slots.map(x => table.get(x));
    await wasm.instantiate(secondaryModule, {lakeport_primary: ctx.primary.exports});
    checkAbort(sig);
    requireThat(ctx.slots.every((slot, index) => typeof table.get(slot) === 'function' && table.get(slot) !== before[index]),
      'secondary did not replace every mapped placeholder');
    patches = ctx.slots.length;
    deferredLoaded = true;
    deferredState = 'loaded';
    return Object.freeze({loaded: true, patches, chunkId: 'deferred'});
  }

  async function loadDeferredChunk(loadOpts = {}) {
    if (deferredLoaded) {
      return Object.freeze({loaded: true, patches, chunkId: 'deferred'});
    }
    if (deferredError) {
      throw deferredError;
    }
    if (deferredPromise) {
      return deferredPromise;
    }
    if (!deferredContext) {
      throw new Error('primary split chunk has not been instantiated yet');
    }
    deferredState = 'pending';
    const sig = loadOpts?.signal ?? options.signal ?? null;
    deferredPromise = installSecondaryChunk(deferredContext, sig).catch(err => {
      deferredState = 'failed';
      deferredError = err instanceof Error ? err : new Error(String(err));
      deferredPromise = null;
      throw deferredError;
    });
    return deferredPromise;
  }

  const hook = createStreamingWasmHook(manifestUrl.href, {
    ...options, location: {protocol: base.protocol, href: base.href}, baseUrl: base.href,
    fetch: async (url, init) => {
      fetchSignal = init.signal;
      const bytes = await fetchBytes(url, MAX_MANIFEST, null);
      requireThat(await digest(crypto, bytes) === expectedManifestSha, 'manifest digest mismatch');
      checkAbort(fetchSignal);
      return {ok: true, headers: {get: () => 'application/json'}, arrayBuffer: async () => bytes.buffer};
    },
    WebAssembly: {
      instantiateStreaming: () => { throw new Error('split loader requires verified buffered bytes'); },
      instantiate: async (bytes, imports) => {
        const manifest = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));
        const plan = admitSplitManifest(manifest, manifestUrl);
        if (progressiveRequested) {
          requireThat(plan.loadingMode === PROGRESSIVE_MODE, 'manifest does not admit progressive-deferred startup');
        }
        requireThat(object(imports) && !('lakeport_placeholders' in imports), 'placeholder namespace collision');
        if (progressiveRequested) {
          // True progressive startup: fetch and verify ONLY core.wasm and the placeholder map.
          // chunk-deferred.wasm is never fetched at boot; placeholders fail closed until patched.
          const [primaryBytes, mapBytes] = await Promise.all([
            fetchBytes(plan.core.url, plan.core.bytes, plan.core.bytes),
            fetchBytes(plan.mapUrl, MAX_MAP, null),
          ]);
          const hashes = await Promise.all([digest(crypto, primaryBytes), digest(crypto, mapBytes)]);
          requireThat(hashes[0] === plan.core.sha256 && hashes[1] === plan.mapSha256, 'split artifact digest mismatch');
          const slots = parsePlaceholderMap(new TextDecoder('utf-8', {fatal: true}).decode(mapBytes), plan.placeholderCount);
          checkAbort(fetchSignal);
          const primaryModule = await wasm.compile(primaryBytes);
          checkAbort(fetchSignal);
          const primaryImports = wasm.Module.imports(primaryModule);
          const placeholders = primaryImports.filter(x => x.module === 'lakeport_placeholders');
          requireThat(placeholders.length === plan.placeholderCount && placeholders.every(x => x.kind === 'function') &&
            new Set(placeholders.map(x => x.name)).size === placeholders.length, 'placeholder import mismatch');
          const bindings = Object.create(null);
          for (const item of placeholders) bindings[item.name] = () => {
            placeholderCalls++;
            const err = new Error(`unpatched split placeholder: ${item.name}`);
            err.code = 'LAKEPORT_UNPATCHED_PLACEHOLDER';
            throw err;
          };
          const primary = await wasm.instantiate(primaryModule, {...imports, lakeport_placeholders: bindings});
          checkAbort(fetchSignal);
          requireThat(primary?.exports, 'missing primary exports');
          const exportedTables = Object.values(primary.exports).filter(v => v && typeof v.get === 'function' && typeof v.length === 'number');
          requireThat(exportedTables.length >= 1 && exportedTables.some(t => slots.every(x => x < t.length)),
            'placeholder table bound mismatch');
          deferredContext = {plan, primary, slots};
          deferredState = 'idle';
          return {instance: primary, module: primaryModule};
        }

        const [primaryBytes, secondaryBytes, mapBytes] = await Promise.all([
          fetchBytes(plan.core.url, plan.core.bytes, plan.core.bytes),
          fetchBytes(plan.secondary.url, plan.secondary.bytes, plan.secondary.bytes),
          fetchBytes(plan.mapUrl, MAX_MAP, null),
        ]);
        const hashes = await Promise.all([digest(crypto, primaryBytes), digest(crypto, secondaryBytes), digest(crypto, mapBytes)]);
        requireThat(hashes[0] === plan.core.sha256 && hashes[1] === plan.secondary.sha256 &&
          hashes[2] === plan.mapSha256, 'split artifact digest mismatch');
        const slots = parsePlaceholderMap(new TextDecoder('utf-8', {fatal: true}).decode(mapBytes), plan.placeholderCount);
        checkAbort(fetchSignal);
        const [primaryModule, secondaryModule] = await Promise.all([wasm.compile(primaryBytes), wasm.compile(secondaryBytes)]);
        checkAbort(fetchSignal);
        const primaryImports = wasm.Module.imports(primaryModule);
        const placeholders = primaryImports.filter(x => x.module === 'lakeport_placeholders');
        requireThat(placeholders.length === plan.placeholderCount && placeholders.every(x => x.kind === 'function') &&
          new Set(placeholders.map(x => x.name)).size === placeholders.length, 'placeholder import mismatch');
        const secondaryImports = wasm.Module.imports(secondaryModule);
        requireThat(secondaryImports.every(x => x.module === 'lakeport_primary'), 'foreign secondary import namespace');
        const tables = secondaryImports.filter(x => x.kind === 'table');
        requireThat(tables.length === 1, 'split loader requires one shared secondary table');
        const bindings = Object.create(null);
        for (const item of placeholders) bindings[item.name] = () => {
          placeholderCalls++; throw new Error(`unpatched split placeholder: ${item.name}`);
        };
        const primary = await wasm.instantiate(primaryModule, {...imports, lakeport_placeholders: bindings});
        checkAbort(fetchSignal);
        requireThat(primary?.exports, 'missing primary exports');
        for (const item of secondaryImports) requireThat(Object.hasOwn(primary.exports, item.name), 'missing secondary dependency');
        const table = primary.exports[tables[0].name];
        requireThat(table && typeof table.get === 'function' && slots.every(x => x < table.length), 'placeholder table bound mismatch');
        const before = slots.map(x => table.get(x));
        await wasm.instantiate(secondaryModule, {lakeport_primary: primary.exports});
        checkAbort(fetchSignal);
        requireThat(slots.every((slot, index) => typeof table.get(slot) === 'function' && table.get(slot) !== before[index]),
          'secondary did not replace every mapped placeholder');
        patches = slots.length;
        deferredLoaded = true;
        deferredState = 'loaded';
        return {instance: primary, module: primaryModule};
      },
    },
  });
  requireThat(hook, 'split hook unavailable; fallback refused');
  Object.defineProperties(hook, {
    loadingMode: {value: progressiveRequested ? PROGRESSIVE_MODE : 'verified-eager-split'},
    placeholderCalls: {get: () => placeholderCalls},
    patches: {get: () => patches},
    deferredLoaded: {get: () => deferredLoaded},
    deferredState: {get: () => deferredState},
    loadDeferredChunk: {value: loadDeferredChunk},
  });
  return hook;
}

/** Fetch and verify executable factory bytes before importing them. The page pin
 * and its same-origin manifest bind the factory and Wasm partitions. Blob
 * module execution can be refused by CSP; that failure is terminal, never an
 * excuse to import an unverified URL or fetch the monolithic binary.
 * importModule is a trusted host/test capability, never a manifest property.
 */
export async function prepareSplitStartup(descriptor, options = {}) {
  const isEagerDescriptor = object(descriptor) &&
    descriptor.schema === startupContract.schema &&
    descriptor.mode === startupContract.mode &&
    descriptor.progressive === false &&
    Array.isArray(descriptor.initializationChunks) &&
    descriptor.initializationChunks.length === initializationChunks.length &&
    descriptor.initializationChunks.every((id, i) => id === initializationChunks[i]);
  const isProgressiveDescriptor = object(descriptor) &&
    descriptor.schema === startupContract.schema &&
    descriptor.mode === PROGRESSIVE_MODE &&
    descriptor.progressive === true &&
    Array.isArray(descriptor.initializationChunks) &&
    descriptor.initializationChunks.length === 1 &&
    descriptor.initializationChunks[0] === 'core';
  requireThat((isEagerDescriptor || isProgressiveDescriptor) &&
    typeof descriptor.url === 'string' && SHA.test(descriptor.sha256),
  'unsupported split startup descriptor');
  const pin = Object.freeze({
    url: descriptor.url,
    sha256: descriptor.sha256,
    mode: descriptor.mode,
    progressive: isProgressiveDescriptor,
  });
  const base = new URL(options.baseUrl);
  requireThat(['http:', 'https:'].includes(base.protocol) && !base.username && !base.password,
    'split base must be HTTP(S)');
  const manifestUrl = new URL(pin.url, base);
  requireThat(manifestUrl.origin === base.origin && !manifestUrl.username &&
    !manifestUrl.password && !manifestUrl.hash, 'split manifest must be same-origin');
  const fetchImpl = options.fetch ?? globalThis.fetch;
  const crypto = options.crypto ?? globalThis.crypto;
  requireThat(typeof fetchImpl === 'function' && typeof crypto?.subtle?.digest === 'function',
    'missing verified factory loading capability');
  const signal = options.signal;
  async function read(url, limit, exact = null) {
    checkAbort(signal);
    const response = await fetchImpl(url, {credentials: 'same-origin', redirect: 'error', signal});
    if (signal?.aborted) { cancelBody(response); checkAbort(signal); }
    if (response?.redirected || (response?.url && response.url !== url)) {
      cancelBody(response); throw new Error('split redirect refused');
    }
    return readBounded(response, limit, signal, exact);
  }
  const manifestBytes = await read(manifestUrl.href, MAX_MANIFEST);
  requireThat(await digest(crypto, manifestBytes) === pin.sha256, 'manifest digest mismatch');
  checkAbort(signal);
  const manifest = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(manifestBytes));
  const plan = admitSplitManifest(manifest, manifestUrl);
  if (isProgressiveDescriptor) {
    requireThat(plan.loadingMode === PROGRESSIVE_MODE, 'manifest does not admit progressive-deferred startup');
  }
  const entry = manifest.core_chunk;
  requireThat(SHA.test(entry.js_sha256) && Number.isSafeInteger(entry.js_raw_bytes) &&
    entry.js_raw_bytes > 0 && entry.js_raw_bytes <= MAX_FACTORY, 'invalid split factory size or digest');
  const factoryUrl = assetUrl(entry.js, manifestUrl);
  requireThat(![manifestUrl.href, plan.core.url, plan.secondary.url, plan.mapUrl].includes(factoryUrl),
    'duplicate factory artifact URL');
  const factoryBytes = await read(factoryUrl, entry.js_raw_bytes, entry.js_raw_bytes);
  requireThat(await digest(crypto, factoryBytes) === entry.js_sha256, 'factory digest mismatch');
  checkAbort(signal);
  const importModule = options.importModule ?? (url => import(url));
  const urlApi = options.URL ?? globalThis.URL;
  const BlobImpl = options.Blob ?? globalThis.Blob;
  requireThat(typeof importModule === 'function' && typeof urlApi?.createObjectURL === 'function' &&
    typeof urlApi?.revokeObjectURL === 'function' && typeof BlobImpl === 'function',
    'missing verified module import capability');
  const moduleUrl = urlApi.createObjectURL(new BlobImpl([factoryBytes], {type: 'text/javascript'}));
  let imported;
  try { imported = await importModule(moduleUrl); }
  finally { urlApi.revokeObjectURL(moduleUrl); }
  checkAbort(signal);
  requireThat(typeof imported?.default === 'function', 'invalid split factory export');
  const streamingHook = createSplitWasmHook(pin, {
    ...options,
    progressive: isProgressiveDescriptor,
    fetch: (url, init) => url === manifestUrl.href
      ? Promise.resolve(new Response(manifestBytes, {headers: {'Content-Type': 'application/json'}}))
      : fetchImpl(url, init),
  });
  const locateFile = path => {
    requireThat(path === 'app_lp2.wasm', 'undeclared split factory resource');
    return plan.core.url;
  };
  const normalizeRoutePath = rawUrl => {
    const raw = String(rawUrl ?? '/').split(/[?#]/, 1)[0] || '/';
    let p = raw.endsWith('/index.html') ? raw.slice(0, -'index.html'.length) : raw;
    if (p.length > 1 && p.endsWith('/')) p = p.slice(0, -1);
    return p || '/';
  };
  const routeRequiresDeferred = rawUrl => {
    const p = normalizeRoutePath(rawUrl);
    return plan.deferredRoutes.some(r => r === '/' ? p === '/' : (p === r || p.startsWith(r + '/')));
  };
  return Object.freeze({
    factory: imported.default,
    streamingHook,
    locateFile,
    loadingMode: isProgressiveDescriptor ? PROGRESSIVE_MODE : 'verified-eager-split',
    manifestSha256: pin.sha256,
    deferredRoutes: plan.deferredRoutes,
    routeRequiresDeferred,
    loadDeferredChunk: streamingHook.loadDeferredChunk,
    isDeferredLoaded: () => streamingHook.deferredLoaded,
  });
}
