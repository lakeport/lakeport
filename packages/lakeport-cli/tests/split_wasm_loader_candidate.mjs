/** Research candidate, not a production boot path or a progressive scheduler.
 * The caller trusts the Emscripten factory separately. Manifest pinning is artifact
 * integrity, not publisher authentication or proof that a factory matches Wasm.
 * Every executable partition is installed before factory runtime initialization.
 */
import {createStreamingWasmHook} from '../web-runtime/hydration-scheduler.mjs';

const SHA = /^[0-9a-f]{64}$/;
const MAX_MANIFEST = 512 * 1024;
const MAX_WASM = 64 * 1024 * 1024;
const MAX_MAP = 256 * 1024;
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
export function admitCandidateSplitManifest(value, base) {
  requireThat(object(value) && value.schema === 'lakeport-hydration-manifest/1' &&
    value.splitting_mode === 'wasm-split-deferred', 'unsupported split manifest');
  requireThat(object(value.core_chunk) && value.core_chunk.id === 'core' &&
    Array.isArray(value.deferred_chunks) && value.deferred_chunks.length === 1,
  'candidate requires exactly one secondary partition');
  const deferred = value.deferred_chunks[0];
  requireThat(object(deferred) && deferred.id === 'deferred' &&
    deferred.placeholder_namespace === 'lakeport_placeholders' &&
    deferred.import_namespace === 'lakeport_primary' && deferred.export_prefix === 'lp_split_' &&
    Number.isSafeInteger(deferred.placeholder_count) && deferred.placeholder_count > 0 &&
    deferred.placeholder_count <= 65536 && deferred.split_function_count === deferred.placeholder_count &&
    SHA.test(deferred.placeholder_map_sha256), 'invalid secondary partition contract');
  const core = chunk(value.core_chunk, base), secondary = chunk(deferred, base);
  const mapUrl = assetUrl(deferred.placeholder_map, base);
  requireThat(new Set([core.url, secondary.url, mapUrl]).size === 3, 'duplicate artifact URL');
  requireThat(Array.isArray(value.routes) && value.routes.length > 0, 'missing routes');
  const routes = new Set();
  for (const route of value.routes) {
    requireThat(object(route) && typeof route.route === 'string' && route.route.startsWith('/') &&
      !routes.has(route.route) && typeof route.static_only === 'boolean' && Array.isArray(route.chunks),
    'invalid or duplicate route');
    routes.add(route.route);
    requireThat(new Set(route.chunks).size === route.chunks.length &&
      route.chunks.every(x => x === 'core' || x === 'deferred') &&
      (route.static_only ? route.chunks.length === 0 : route.chunks.includes('core')),
    'invalid route chunk references');
  }
  // Route declarations do not prove initialization independence. Both partitions
  // are mandatory here, even if the route lists only core.
  return Object.freeze({core, secondary, mapUrl, mapSha256: deferred.placeholder_map_sha256,
    placeholderCount: deferred.placeholder_count});
}
export function parseCandidatePlaceholderMap(text, count) {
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
export function createCandidateSplitHook(descriptor, options = {}) {
  requireThat(object(descriptor) && typeof descriptor.url === 'string' && descriptor.url.length > 0 && SHA.test(descriptor.sha256), 'a pinned manifest digest is required');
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
  async function fetchBytes(url, limit, exact) {
    checkAbort(fetchSignal);
    const response = await fetchImpl(url, {credentials: 'same-origin', redirect: 'error', signal: fetchSignal});
    if (fetchSignal?.aborted) { cancelBody(response); checkAbort(fetchSignal); }
    // A supplied fetch must obey redirect:error; enforce its observable result too.
    if (response?.redirected || (response?.url && response.url !== url)) {
      cancelBody(response); throw new Error('split redirect refused');
    }
    return readBounded(response, limit, fetchSignal, exact);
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
      instantiateStreaming: () => { throw new Error('candidate requires verified buffered bytes'); },
      instantiate: async (bytes, imports) => {
        const manifest = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));
        const plan = admitCandidateSplitManifest(manifest, manifestUrl);
        const [primaryBytes, secondaryBytes, mapBytes] = await Promise.all([
          fetchBytes(plan.core.url, plan.core.bytes, plan.core.bytes),
          fetchBytes(plan.secondary.url, plan.secondary.bytes, plan.secondary.bytes),
          fetchBytes(plan.mapUrl, MAX_MAP, null),
        ]);
        const hashes = await Promise.all([digest(crypto, primaryBytes), digest(crypto, secondaryBytes), digest(crypto, mapBytes)]);
        requireThat(hashes[0] === plan.core.sha256 && hashes[1] === plan.secondary.sha256 &&
          hashes[2] === plan.mapSha256, 'split artifact digest mismatch');
        const slots = parseCandidatePlaceholderMap(new TextDecoder('utf-8', {fatal: true}).decode(mapBytes), plan.placeholderCount);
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
        requireThat(tables.length === 1, 'candidate requires one shared secondary table');
        requireThat(object(imports) && !('lakeport_placeholders' in imports), 'placeholder namespace collision');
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
        return {instance: primary, module: primaryModule};
      },
    },
  });
  requireThat(hook, 'candidate hook unavailable; fallback refused');
  Object.defineProperties(hook, {
    candidateMode: {value: 'verified-eager-split-research'},
    placeholderCalls: {get: () => placeholderCalls},
    patches: {get: () => patches},
  });
  return hook;
}
