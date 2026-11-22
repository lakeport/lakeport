/**
 * Streaming Wasm startup failure propagation, buffered compiled-Wasm fallback,
 * single-readiness, cancellation/disposal, and Emscripten loader contract tests.
 *
 * Evidence classes (explicitly distinguished in every suite/test):
 *   [unit]                            createStreamingWasmHook / instantiateWasmModule contract
 *                                     with real WebAssembly APIs and exact Emscripten 3.1.44
 *                                     createWasm/readyPromise semantics.
 *   [real HTTP + virtual DOM]         boot.mjs mount() over real local HTTP (node:http + fetch)
 *                                     using ssg-prerender's virtual DOM (NOT browser evidence).
 *   [real Emscripten probe + HTTP]    freshly emcc-compiled MODULARIZE+EXPORT_ES6 loader + .wasm
 *                                     over real local HTTP (when LAKEPORT_TEST_EMSCRIPTEN_PROBE is set).
 *   [real compiled Lean wasm + HTTP]  actual compiled Lean app_lp2.js + app_lp2.wasm through
 *                                     boot.mjs mount() + attachRuntime() + LakeportSession over
 *                                     real local HTTP (set LAKEPORT_REAL_WASM_DIR or build
 *                                     examples/workspace-board/dist/web; fails explicitly when
 *                                     LAKEPORT_REQUIRE_REAL_WASM=1 and absent).
 *
 * Virtual DOM tests do NOT establish browser networking, CSP, Service Worker, or layout behavior.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { existsSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import {
  createStreamingWasmHook,
  instantiateWasmModule,
} from '../web-runtime/hydration-scheduler.mjs';
import {
  boot,
  mount,
  unmount,
  getSession,
  listSessions,
} from '../web-runtime/boot.mjs';
import { loadPage } from '../web-runtime/ssg-prerender.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');

// Minimal valid WebAssembly binary: magic (\0asm) + version (1).
const EMPTY_VALID_WASM = Uint8Array.of(0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00);
// Corrupt WebAssembly binary: valid magic, invalid version bytes.
const CORRUPT_WASM = Uint8Array.of(0x00, 0x61, 0x73, 0x6d, 0xff, 0xff, 0xff, 0xff);
// Valid WebAssembly module that imports a single function env.missing() -> () so
// WebAssembly.instantiate* fails with LinkError when imports are empty.
const MISSING_IMPORT_WASM = Uint8Array.of(
  0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
  0x01, 0x04, 0x01, 0x60, 0x00, 0x00,             // type section: () -> ()
  0x02, 0x0f, 0x01, 0x03, 0x65, 0x6e, 0x76,       // import section: "env"
  0x07, 0x6d, 0x69, 0x73, 0x73, 0x69, 0x6e, 0x67, //   "missing"
  0x00, 0x00,                                     //   func type 0
);

function withTimeout(promise, ms, label) {
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(`Timed out after ${ms}ms (${label}) — startup hung`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

/**
 * Emulates the exact Emscripten 3.1.44 `createWasm` + `Module.ready` contract observed in
 * generated `app_lp2.js`:
 *   - `Module.ready` only settles when `receiveInstance` runs or `abort` is called;
 *   - `Module.instantiateWasm(imports, receiveInstance)` receives NO reject/abort callback;
 *   - returning `{}` synchronously skips Emscripten's fallback `instantiateAsync`;
 *   - throwing synchronously would reject AND fall through to `instantiateAsync` (tracked via `fallbackCount`).
 */
function makeEmscriptenContractFactory({ onReceive = null, onFallback = null } = {}) {
  const stats = { receiveCount: 0, fallbackCount: 0, resolvedCount: 0 };
  const factory = async function emscriptenFactory(moduleArg = {}) {
    const Module = moduleArg;
    let readyResolve;
    let readyReject;
    Module.ready = new Promise((resolve, reject) => {
      readyResolve = resolve;
      readyReject = reject;
    });

    function receiveInstance(instance, mod) {
      stats.receiveCount += 1;
      if (onReceive) onReceive(instance, mod, Module, { abort });
      Module.wasmInstance = instance;
      Module.wasmModule = mod;
      stats.resolvedCount += 1;
      readyResolve(Module);
      return instance.exports;
    }

    function abort(what) {
      if (Module.onAbort) Module.onAbort(what);
      const err = new WebAssembly.RuntimeError(`Aborted(${what})`);
      readyReject(err);
      throw err;
    }

    if (Module.instantiateWasm) {
      try {
        return Module.instantiateWasm({}, receiveInstance), Module.ready;
      } catch (e) {
        readyReject(e);
        // Emscripten 3.1.44 falls through to instantiateAsync when instantiateWasm throws synchronously!
        stats.fallbackCount += 1;
        if (onFallback) onFallback(e);
      }
    } else {
      stats.fallbackCount += 1;
      if (onFallback) onFallback(null);
    }

    return Module.ready;
  };
  factory.stats = stats;
  return factory;
}

function makeShellDoc({ url, wasm = '/wasm/app_lp2.js', failure = 'Custom startup failure banner.' }) {
  const cfg = {
    app: 'startup-test',
    title: 'Startup Test',
    wasm,
    hmr: false,
    hostEpoch: { owner: 42, lifetime: 1, reload: 1 },
    loading: 'Loading…',
  };
  if (failure !== undefined) cfg.failure = failure;
  const html = [
    '<!doctype html><html><head><meta charset="utf-8"><title>Startup Test</title>',
    `<script type="application/json" id="lakeport-config" data-manual-mount>${JSON.stringify(cfg)}</script>`,
    '</head><body>',
    '<div id="lakeport-root"><p id="stale-child">Pre-existing</p></div>',
    '<div id="lakeport-status" role="status">Loading…</div>',
    '</body></html>',
  ].join('');
  return loadPage(html, { url });
}

const unhandledRejections = [];
const onUnhandledRejection = (reason) => unhandledRejections.push(reason);
process.on('unhandledRejection', onUnhandledRejection);

after(() => {
  process.off('unhandledRejection', onUnhandledRejection);
  for (const s of listSessions()) {
    try { s.dispose('test-cleanup'); } catch {}
  }
  delete globalThis.__LAKEPORT__;
  delete globalThis.__LAKEPORT_HYDRATION__;
  assert.equal(
    unhandledRejections.length,
    0,
    `Expected zero unhandled rejections, got: ${unhandledRejections.map(String).join('; ')}`,
  );
});

/* ========================================================================= *
 * 1. Unit / Emscripten loader contract tests                                *
 * ========================================================================= */

describe('[unit] createStreamingWasmHook and instantiateWasmModule contract', () => {
  test('returns undefined when streaming environment or HTTP(S) protocol is unavailable', () => {
    assert.equal(createStreamingWasmHook('/wasm/app.wasm', { window: undefined }), undefined);
    assert.equal(
      createStreamingWasmHook('/wasm/app.wasm', { location: { protocol: 'file:', href: 'file:///index.html' } }),
      undefined,
    );
    assert.equal(
      createStreamingWasmHook('file:///tmp/app.wasm', { location: { protocol: 'http:', href: 'http://127.0.0.1/' } }),
      undefined,
    );
    assert.equal(
      createStreamingWasmHook('data:application/wasm;base64,AGFzbQEAAAA=', {
        location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      }),
      undefined,
    );
    assert.equal(
      createStreamingWasmHook('', { location: { protocol: 'http:', href: 'http://127.0.0.1/' } }),
      undefined,
    );
    assert.equal(
      createStreamingWasmHook('/wasm/app.wasm', {
        location: { protocol: 'https:', href: 'https://example.invalid/' },
        WebAssembly: { instantiate: WebAssembly.instantiate }, // missing instantiateStreaming
      }),
      undefined,
    );
  });

  test('propagates network fetch rejection without hanging Emscripten factory', async () => {
    const errors = [];
    const hook = createStreamingWasmHook('/wasm/netfail.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => { throw new TypeError('network down'); },
      onError: (e) => errors.push(e),
      logError: false,
    });
    assert.equal(typeof hook, 'function');
    const factory = makeEmscriptenContractFactory();

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'network fetch rejection'),
      /network down/,
    );
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
    assert.equal(factory.stats.receiveCount, 0);
    assert.equal(factory.stats.fallbackCount, 0, 'must not trigger Emscripten instantiateAsync fallback');
    assert.equal(errors.length, 1);
    await assert.rejects(hook.settled, /network down/);
  });

  test('propagates malformed URL asynchronously without synchronous throw into Emscripten fallback', async () => {
    const hook = createStreamingWasmHook('http://[invalid', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      logError: false,
    });
    assert.equal(typeof hook, 'function');
    const factory = makeEmscriptenContractFactory();

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'malformed URL'),
      TypeError,
    );
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
    assert.equal(factory.stats.fallbackCount, 0);
  });

  test('propagates HTTP non-OK status, cancels response body, and never instantiates', async () => {
    let cancelled = false;
    let wasmCalls = 0;
    const hook = createStreamingWasmHook('/wasm/missing.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => ({
        ok: false,
        status: 404,
        statusText: 'Not Found',
        headers: new Headers({ 'content-type': 'text/html' }),
        body: { locked: false, cancel: () => { cancelled = true; return Promise.resolve(); } },
        arrayBuffer: async () => { throw new Error('must not read error body'); },
      }),
      WebAssembly: {
        instantiateStreaming: async () => { wasmCalls++; throw new Error('must not stream'); },
        instantiate: async () => { wasmCalls++; throw new Error('must not buffer'); },
      },
      logError: false,
    });
    const factory = makeEmscriptenContractFactory();

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'HTTP 404'),
      /Failed to fetch Wasm module \(404 Not Found\)/,
    );
    assert.equal(cancelled, true);
    assert.equal(wasmCalls, 0);
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
  });

  test('streaming failure falls back to buffered compiled Wasm; both failing rejects without hang', async () => {
    const calls = [];
    const hook = createStreamingWasmHook('/wasm/corrupt.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(CORRUPT_WASM, {
        status: 200,
        headers: { 'content-type': 'application/wasm' },
      }),
      WebAssembly: {
        instantiateStreaming: async (respP, imports) => {
          calls.push('streaming');
          return WebAssembly.instantiateStreaming(respP, imports);
        },
        instantiate: async (buf, imports) => {
          calls.push('buffered');
          return WebAssembly.instantiate(buf, imports);
        },
      },
      logError: false,
    });
    const factory = makeEmscriptenContractFactory();

    let caught;
    try {
      await withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'corrupt wasm');
    } catch (e) {
      caught = e;
    }
    assert.ok(caught instanceof WebAssembly.CompileError, `expected CompileError, got ${caught}`);
    assert.ok(caught.cause instanceof WebAssembly.CompileError, 'preserves streaming error as cause');
    assert.deepEqual(calls, ['streaming', 'buffered']);
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
  });

  test('streaming LinkError + buffered LinkError rejects cleanly without hang', async () => {
    const hook = createStreamingWasmHook('/wasm/linkerr.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(MISSING_IMPORT_WASM, {
        status: 200,
        headers: { 'content-type': 'application/wasm' },
      }),
      logError: false,
    });
    const factory = makeEmscriptenContractFactory();

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'LinkError'),
      (err) => err instanceof TypeError || err instanceof WebAssembly.LinkError,
    );
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
  });

  test('arrayBuffer() read failure after streaming fallback rejects without hang', async () => {
    const hook = createStreamingWasmHook('/wasm/truncated.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => ({
        ok: true,
        status: 200,
        headers: new Headers({ 'content-type': 'application/octet-stream' }),
        arrayBuffer: async () => { throw new Error('stream reset mid-body'); },
      }),
      logError: false,
    });
    const factory = makeEmscriptenContractFactory();

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'arrayBuffer fail'),
      /stream reset mid-body/,
    );
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 0);
  });

  test('receiveInstance throw NEVER falls back to buffered Wasm or causes double readiness', async () => {
    const calls = [];
    const hook = createStreamingWasmHook('/wasm/bad-exports.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(EMPTY_VALID_WASM, {
        status: 200,
        headers: { 'content-type': 'application/wasm' },
      }),
      WebAssembly: {
        instantiateStreaming: async (respP, imports) => {
          calls.push('streaming');
          return WebAssembly.instantiateStreaming(respP, imports);
        },
        instantiate: async (buf, imports) => {
          calls.push('buffered');
          return WebAssembly.instantiate(buf, imports);
        },
      },
      logError: false,
    });
    const factory = makeEmscriptenContractFactory({
      onReceive: () => { throw new Error('missing wasmMemory export'); },
    });

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'receiveInstance throw'),
      /missing wasmMemory export/,
    );
    assert.deepEqual(calls, ['streaming'], 'must not fall back to buffered instantiate after streaming succeeded');
    assert.equal(factory.stats.receiveCount, 1, 'receiveInstance invoked at most once');
    assert.equal(hook.deliverCount, 1);
    assert.equal(hook.state, 'failed');
  });

  test('second invocation on the same hook never triggers double readiness', async () => {
    let fetchCount = 0;
    const hook = createStreamingWasmHook('/wasm/once.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => {
        fetchCount++;
        return new Response(EMPTY_VALID_WASM, {
          status: 200,
          headers: { 'content-type': 'application/wasm' },
        });
      },
      logError: false,
    });
    let delivered = 0;
    hook({}, () => { delivered++; });
    // Second call while pending must be ignored cleanly
    hook({}, () => { delivered++; });
    const settled = await withTimeout(hook.settled, 1000, 'single settle');
    assert.equal(settled.mode, 'streaming');
    // Third call after ready must also be ignored cleanly
    hook({}, () => { delivered++; });
    assert.equal(fetchCount, 1);
    assert.equal(delivered, 1);
    assert.equal(hook.deliverCount, 1);
    assert.equal(hook.state, 'ready');
  });

  test('buffered Wasm fallback succeeds on non-application/wasm MIME and on streaming rejection', async () => {
    // Case A: non-application/wasm MIME
    const hookMime = createStreamingWasmHook('/wasm/mime.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(EMPTY_VALID_WASM, {
        status: 200,
        headers: { 'content-type': 'application/octet-stream' },
      }),
      logError: false,
    });
    const f1 = makeEmscriptenContractFactory();
    const m1 = await withTimeout(instantiateWasmModule(f1, {}, { streamingHook: hookMime }), 1000, 'mime fallback');
    assert.ok(m1.wasmInstance instanceof WebAssembly.Instance);
    assert.equal(hookMime.state, 'ready');
    assert.equal(hookMime.mode, 'buffered');
    assert.equal(hookMime.deliverCount, 1);
    assert.equal(f1.stats.receiveCount, 1);

    // Case B: application/wasm MIME, instantiateStreaming rejects -> buffered compiled Wasm succeeds
    const hookStreamFallback = createStreamingWasmHook('/wasm/stream-fallback.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(EMPTY_VALID_WASM, {
        status: 200,
        headers: { 'content-type': 'application/wasm' },
      }),
      WebAssembly: {
        instantiateStreaming: async () => { throw new TypeError('simulated streaming failure'); },
        instantiate: WebAssembly.instantiate,
      },
      logError: false,
    });
    const f2 = makeEmscriptenContractFactory();
    const m2 = await withTimeout(
      instantiateWasmModule(f2, {}, { streamingHook: hookStreamFallback }),
      1000,
      'streaming->buffered fallback',
    );
    assert.ok(m2.wasmInstance instanceof WebAssembly.Instance);
    assert.equal(hookStreamFallback.state, 'ready');
    assert.equal(hookStreamFallback.mode, 'buffered');
    assert.equal(hookStreamFallback.deliverCount, 1);
    assert.equal(f2.stats.receiveCount, 1);
  });

  test('abort/dispose during streaming prevents buffered fallback and suppresses late receiveInstance', async () => {
    let bufferedCalled = false;
    let fetchSignal = null;
    let releaseStream;
    const ac = new AbortController();

    const hook = createStreamingWasmHook('/wasm/abort-stream.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      signal: ac.signal,
      fetch: async (_url, init) => {
        fetchSignal = init?.signal;
        return new Response(EMPTY_VALID_WASM, {
          status: 200,
          headers: { 'content-type': 'application/wasm' },
        });
      },
      WebAssembly: {
        instantiateStreaming: () => new Promise((_, reject) => { releaseStream = reject; }),
        instantiate: async () => { bufferedCalled = true; throw new Error('must not run buffered after abort'); },
      },
      logError: false,
    });

    const factory = makeEmscriptenContractFactory();
    const p = instantiateWasmModule(factory, {}, { streamingHook: hook, signal: ac.signal });
    // Yield so fetch resolves and instantiateStreaming is entered
    await new Promise((r) => setTimeout(r, 15));
    ac.abort(new Error('user navigated away'));
    releaseStream(new Error('stream aborted'));

    await assert.rejects(withTimeout(p, 1000, 'abort during streaming'), /user navigated away/);
    assert.equal(fetchSignal?.aborted, true);
    assert.equal(bufferedCalled, false);
    assert.equal(hook.state, 'aborted');
    assert.equal(hook.deliverCount, 0);
    assert.equal(factory.stats.receiveCount, 0);
    assert.equal(hook.abort('second'), false, 'abort is idempotent');
  });

  test('Emscripten onAbort settles instantiateWasmModule and aborts in-flight hook', async () => {
    let fetchSignal = null;
    const hook = createStreamingWasmHook('/wasm/onabort.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: (_url, init) => {
        fetchSignal = init?.signal;
        return new Promise(() => {}); // never resolves unless aborted
      },
      logError: false,
    });

    const factory = async (opts) => {
      opts.instantiateWasm({}, () => {});
      setTimeout(() => opts.onAbort?.('OOM'), 10);
      return new Promise(() => {});
    };

    await assert.rejects(
      withTimeout(instantiateWasmModule(factory, {}, { streamingHook: hook }), 1000, 'onAbort'),
      /Wasm runtime aborted: OOM/,
    );
    assert.equal(hook.state, 'aborted');
    assert.equal(fetchSignal?.aborted, true);
  });

  test('reusing an already-pending or ready streamingHook rejects immediately instead of hanging', async () => {
    let releaseFetch;
    const pendingHook = createStreamingWasmHook('/wasm/slow.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: () => new Promise((r) => { releaseFetch = r; }),
      logError: false,
    });
    const first = instantiateWasmModule(makeEmscriptenContractFactory(), {}, { streamingHook: pendingHook });
    assert.equal(pendingHook.state, 'pending');

    await assert.rejects(
      withTimeout(instantiateWasmModule(makeEmscriptenContractFactory(), {}, { streamingHook: pendingHook }), 500, 'reuse pending hook'),
      /already in state 'pending'/,
    );
    pendingHook.abort('cleanup');
    await assert.rejects(first);
    releaseFetch?.(new Response(EMPTY_VALID_WASM, { status: 200, headers: { 'content-type': 'application/wasm' } }));

    const readyHook = createStreamingWasmHook('/wasm/ok.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(EMPTY_VALID_WASM, { status: 200, headers: { 'content-type': 'application/wasm' } }),
      logError: false,
    });
    await withTimeout(instantiateWasmModule(makeEmscriptenContractFactory(), {}, { streamingHook: readyHook }), 1000, 'first ready');
    assert.equal(readyHook.state, 'ready');
    await assert.rejects(
      withTimeout(instantiateWasmModule(makeEmscriptenContractFactory(), {}, { streamingHook: readyHook }), 500, 'reuse ready hook'),
      /already in state 'ready'/,
    );
  });

  test('abort after receiveInstance before factory resolves settles aborted and invokes onLateModule', async () => {
    const ac = new AbortController();
    let resolveFactory;
    let receivedInstance = false;
    const lateModules = [];
    const hook = createStreamingWasmHook('/wasm/ok.wasm', {
      location: { protocol: 'http:', href: 'http://127.0.0.1/' },
      fetch: async () => new Response(EMPTY_VALID_WASM, { status: 200, headers: { 'content-type': 'application/wasm' } }),
      logError: false,
    });

    const factory = (opts) => new Promise((resolve) => {
      resolveFactory = resolve;
      opts.instantiateWasm({}, (inst) => {
        receivedInstance = !!inst;
      });
    });

    const p = instantiateWasmModule(factory, {}, {
      streamingHook: hook,
      signal: ac.signal,
      onLateModule: (m) => lateModules.push(m),
    });

    // Wait until receiveInstance has fired (hook becomes ready) while factory stays pending.
    await withTimeout(hook.settled, 1000, 'hook ready before abort');
    assert.equal(receivedInstance, true);
    assert.equal(hook.state, 'ready');
    assert.equal(hook.deliverCount, 1);

    ac.abort(new Error('cancelled after receiveInstance'));
    await assert.rejects(withTimeout(p, 500, 'abort after receiveInstance'), /cancelled after receiveInstance/);

    const fakeLate = { id: 'late-mod', disposed: false, dispose() { this.disposed = true; } };
    resolveFactory(fakeLate);
    await new Promise((r) => setTimeout(r, 15));
    assert.equal(lateModules.length, 1);
    assert.equal(lateModules[0], fakeLate);
  });
});

/* ========================================================================= *
 * 2. Real local HTTP server + real Emscripten 3.1.44 probe tests            *
 * ========================================================================= */

describe('[real Emscripten probe + HTTP] actual emcc MODULARIZE+EXPORT_ES6 loader contract', () => {
  const probePath = process.env.LAKEPORT_TEST_EMSCRIPTEN_PROBE;
  let server;
  let baseUrl;
  let probeWasmBytes;
  let probeFactory;

  before(async () => {
    if (!probePath || !existsSync(probePath)) return;
    probeWasmBytes = readFileSync(probePath.replace(/\.mjs$/, '.wasm'));
    probeFactory = (await import(pathToFileURL(probePath).href)).default;
    server = createServer((req, res) => {
      if (req.url === '/ok.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(probeWasmBytes);
      } else if (req.url === '/octet.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/octet-stream' });
        res.end(probeWasmBytes);
      } else if (req.url === '/corrupt.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(CORRUPT_WASM);
      } else if (req.url === '/missing.wasm') {
        res.writeHead(404, { 'Content-Type': 'text/plain' });
        res.end('not found');
      } else if (req.url === '/wrong-module.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(EMPTY_VALID_WASM);
      } else {
        res.writeHead(500);
        res.end('err');
      }
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
  });

  after(() => {
    server?.close();
  });

  test('streaming and buffered Wasm paths instantiate real emcc loader and execute exported C function', async (t) => {
    if (!probeFactory) return t.skip('LAKEPORT_TEST_EMSCRIPTEN_PROBE not set (run via run_web_fixture_units.sh)');

    const hookStream = createStreamingWasmHook('/ok.wasm', {
      location: { protocol: 'http:', href: `${baseUrl}/` },
      logError: false,
    });
    const mStream = await withTimeout(
      instantiateWasmModule(probeFactory, { print: () => {}, printErr: () => {} }, { streamingHook: hookStream }),
      2000,
      'emcc streaming',
    );
    assert.equal(hookStream.mode, 'streaming');
    assert.equal(hookStream.deliverCount, 1);
    assert.equal(mStream._lp_probe_ping(41), 42);

    const hookBuf = createStreamingWasmHook('/octet.wasm', {
      location: { protocol: 'http:', href: `${baseUrl}/` },
      logError: false,
    });
    const mBuf = await withTimeout(
      instantiateWasmModule(probeFactory, { print: () => {}, printErr: () => {} }, { streamingHook: hookBuf }),
      2000,
      'emcc buffered fallback',
    );
    assert.equal(hookBuf.mode, 'buffered');
    assert.equal(hookBuf.deliverCount, 1);
    assert.equal(mBuf._lp_probe_ping(99), 100);
  });

  test('404 and corrupt Wasm settle as rejected on real emcc loader without hanging', async (t) => {
    if (!probeFactory) return t.skip('LAKEPORT_TEST_EMSCRIPTEN_PROBE not set (run via run_web_fixture_units.sh)');

    const hook404 = createStreamingWasmHook('/missing.wasm', {
      location: { protocol: 'http:', href: `${baseUrl}/` },
      logError: false,
    });
    await assert.rejects(
      withTimeout(
        instantiateWasmModule(probeFactory, { print: () => {}, printErr: () => {} }, { streamingHook: hook404 }),
        2000,
        'emcc 404',
      ),
      /Failed to fetch Wasm module \(404/,
    );
    assert.equal(hook404.state, 'failed');
    assert.equal(hook404.deliverCount, 0);

    const hookCorrupt = createStreamingWasmHook('/corrupt.wasm', {
      location: { protocol: 'http:', href: `${baseUrl}/` },
      logError: false,
    });
    await assert.rejects(
      withTimeout(
        instantiateWasmModule(probeFactory, { print: () => {}, printErr: () => {} }, { streamingHook: hookCorrupt }),
        2000,
        'emcc corrupt',
      ),
      WebAssembly.CompileError,
    );
    assert.equal(hookCorrupt.state, 'failed');
    assert.equal(hookCorrupt.deliverCount, 0);
  });
});

/* ========================================================================= *
 * 3. Real compiled Lean Wasm + real local HTTP + boot.mjs mount()           *
 * ========================================================================= */

function findRealCompiledLeanWasmDir() {
  const candidates = [
    process.env.LAKEPORT_REAL_WASM_DIR,
    join(REPO, 'examples/workspace-board/dist/web/wasm'),
  ].filter(Boolean);
  for (const dir of candidates) {
    if (existsSync(join(dir, 'app_lp2.js')) && existsSync(join(dir, 'app_lp2.wasm'))) {
      return dir;
    }
  }
  return null;
}

describe('[real compiled Lean wasm + HTTP + virtual DOM] boot.mjs mount() startup failure, fallback and cancellation', () => {
  const realWasmDir = findRealCompiledLeanWasmDir();
  const requireReal = process.env.LAKEPORT_REQUIRE_REAL_WASM === '1';

  let server;
  let baseUrl;
  let leanWasmBytes;
  let leanFactory;
  let slowResponses = [];
  let slowAbortedCount = 0;

  before(async () => {
    if (!realWasmDir) return;
    leanWasmBytes = readFileSync(join(realWasmDir, 'app_lp2.wasm'));
    leanFactory = (await import(pathToFileURL(join(realWasmDir, 'app_lp2.js')).href)).default;

    server = createServer((req, res) => {
      if (req.url === '/wasm/app_lp2.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(leanWasmBytes);
      } else if (req.url === '/wasm/app_lp2_octet.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/octet-stream' });
        res.end(leanWasmBytes);
      } else if (req.url === '/wasm/missing.wasm') {
        res.writeHead(404, { 'Content-Type': 'text/plain' });
        res.end('Not Found');
      } else if (req.url === '/wasm/corrupt.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(CORRUPT_WASM);
      } else if (req.url === '/wasm/wrong-exports.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        res.end(EMPTY_VALID_WASM);
      } else if (req.url === '/wasm/slow.wasm') {
        res.writeHead(200, { 'Content-Type': 'application/wasm' });
        // Send partial header/bytes and stall until aborted or test releases it.
        res.write(Buffer.from([0x00, 0x61, 0x73, 0x6d]));
        req.on('close', () => {
          if (!res.writableEnded) slowAbortedCount++;
        });
        slowResponses.push(res);
      } else {
        res.writeHead(500);
        res.end('error');
      }
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
  });

  after(() => {
    for (const res of slowResponses) {
      try { res.destroy(); } catch {}
    }
    slowResponses = [];
    server?.close();
  });

  function guardReal(t) {
    if (leanFactory) return true;
    if (requireReal) {
      assert.fail('LAKEPORT_REQUIRE_REAL_WASM=1 set but no compiled Lean app_lp2.{js,wasm} found');
    }
    t.skip('no compiled Lean app_lp2.{js,wasm}; set LAKEPORT_REAL_WASM_DIR to run');
    return false;
  }

  test('HTTP 404 Wasm fetch settles mount() visibly in error state without hanging', async (t) => {
    if (!guardReal(t)) return;
    const doc = makeShellDoc({ url: `${baseUrl}/`, failure: 'App binary unavailable.' });
    const seenErrors = [];

    const session = await withTimeout(
      mount({
        document: doc,
        wasmFactory: leanFactory,
        wasmBinaryUrl: '/wasm/missing.wasm',
        hmr: false,
        logError: false,
        onError: (e) => seenErrors.push(e),
      }),
      3000,
      'mount 404',
    );

    assert.equal(session, null);
    assert.equal(seenErrors.length, 1);
    assert.match(seenErrors[0].message, /404/);
    const status = doc.getElementById('lakeport-status');
    assert.equal(status.hidden, false, 'error status must be visible');
    assert.equal(status.getAttribute('data-state'), 'error');
    assert.equal(status.textContent, 'App binary unavailable.');
    assert.equal(doc.getElementById('lakeport-root').childNodes.length, 0, 'root cleared on failure');
    assert.equal(getSession(doc.getElementById('lakeport-root')), null);
    assert.equal(globalThis.__LAKEPORT__, undefined);
  });

  test('omitted cfg.failure still produces a visible non-empty error status on startup failure', async (t) => {
    if (!guardReal(t)) return;
    const doc = makeShellDoc({ url: `${baseUrl}/`, failure: undefined });

    const session = await withTimeout(
      mount({
        document: doc,
        wasmFactory: leanFactory,
        wasmBinaryUrl: '/wasm/missing.wasm',
        hmr: false,
        logError: false,
      }),
      3000,
      'mount default failure message',
    );

    assert.equal(session, null);
    const status = doc.getElementById('lakeport-status');
    assert.equal(status.hidden, false);
    assert.equal(status.getAttribute('data-state'), 'error');
    assert.ok(status.textContent.length > 0, 'default error message must be non-empty');
  });

  test('corrupt Wasm (streaming + buffered both fail) settles mount() visibly without hanging', async (t) => {
    if (!guardReal(t)) return;
    const doc = makeShellDoc({ url: `${baseUrl}/`, failure: 'Corrupt Wasm binary.' });
    const seenErrors = [];

    const session = await withTimeout(
      mount({
        document: doc,
        wasmFactory: leanFactory,
        wasmBinaryUrl: '/wasm/corrupt.wasm',
        hmr: false,
        logError: false,
        onError: (e) => seenErrors.push(e),
      }),
      3000,
      'mount corrupt wasm',
    );

    assert.equal(session, null);
    assert.equal(seenErrors.length, 1);
    assert.ok(seenErrors[0] instanceof WebAssembly.CompileError);
    const status = doc.getElementById('lakeport-status');
    assert.equal(status.hidden, false);
    assert.equal(status.getAttribute('data-state'), 'error');
    assert.equal(status.textContent, 'Corrupt Wasm binary.');
  });

  test('valid Wasm missing Emscripten exports (receiveInstance throws) fails once without buffered retry or hang', async (t) => {
    if (!guardReal(t)) return;
    const doc = makeShellDoc({ url: `${baseUrl}/`, failure: 'Incompatible Wasm module.' });
    const hook = createStreamingWasmHook('/wasm/wrong-exports.wasm', {
      window: doc.defaultView,
      baseUrl: `${baseUrl}/`,
      logError: false,
    });

    const session = await withTimeout(
      mount({
        document: doc,
        wasmFactory: leanFactory,
        instantiateWasm: hook,
        hmr: false,
      }),
      3000,
      'mount wrong-exports wasm',
    );

    assert.equal(session, null);
    assert.equal(hook.state, 'failed');
    assert.equal(hook.deliverCount, 1, 'receiveInstance must not be called twice');
    const status = doc.getElementById('lakeport-status');
    assert.equal(status.hidden, false);
    assert.equal(status.getAttribute('data-state'), 'error');
    assert.equal(status.textContent, 'Incompatible Wasm module.');
  });

  test('streaming and buffered compiled-Lean Wasm both mount live session and dispose hydrationScheduler', async (t) => {
    if (!guardReal(t)) return;

    // 1. Streaming instantiation with application/wasm MIME
    const docStream = makeShellDoc({ url: `${baseUrl}/` });
    const hookStream = createStreamingWasmHook('/wasm/app_lp2.wasm', {
      window: docStream.defaultView,
      baseUrl: `${baseUrl}/`,
      logError: false,
    });
    const sStream = await withTimeout(
      mount({
        document: docStream,
        wasmFactory: leanFactory,
        instantiateWasm: hookStream,
        hmr: false,
      }),
      5000,
      'real Lean Wasm streaming mount',
    );
    assert.ok(sStream, 'streaming mount produced live Lean session');
    try {
      assert.equal(hookStream.state, 'ready');
      assert.equal(hookStream.mode, 'streaming');
      assert.equal(hookStream.deliverCount, 1);
      assert.equal(docStream.getElementById('lakeport-status').hidden, true);
      assert.ok(sStream.mirror.roots().length > 0, 'compiled Lean Wasm initialized non-empty view mirror');
      assert.ok(docStream.getElementById('lakeport-root').childNodes.length > 0, 'rendered DOM nodes into root');
    } finally {
      sStream.dispose('test');
      assert.equal(sStream.hydrationScheduler.disposed, true, 'session.dispose() disposes hydrationScheduler');
    }

    // 2. Buffered compiled-Lean Wasm fallback with application/octet-stream MIME
    const docBuf = makeShellDoc({ url: `${baseUrl}/` });
    const hookBuf = createStreamingWasmHook('/wasm/app_lp2_octet.wasm', {
      window: docBuf.defaultView,
      baseUrl: `${baseUrl}/`,
      logError: false,
    });
    const sBuf = await withTimeout(
      mount({
        document: docBuf,
        wasmFactory: leanFactory,
        instantiateWasm: hookBuf,
        hmr: false,
      }),
      5000,
      'real Lean Wasm buffered fallback mount',
    );
    assert.ok(sBuf, 'buffered fallback mount produced live compiled Lean session');
    try {
      assert.equal(hookBuf.state, 'ready');
      assert.equal(hookBuf.mode, 'buffered');
      assert.equal(hookBuf.deliverCount, 1);
      assert.equal(docBuf.getElementById('lakeport-status').hidden, true);
      assert.ok(sBuf.mirror.roots().length > 0, 'buffered compiled Lean Wasm initialized non-empty view mirror');
    } finally {
      sBuf.dispose('test');
    }

    // 3. Streaming error -> buffered compiled-Lean Wasm fallback
    const docStreamErr = makeShellDoc({ url: `${baseUrl}/` });
    const hookStreamErr = createStreamingWasmHook('/wasm/app_lp2.wasm', {
      window: docStreamErr.defaultView,
      baseUrl: `${baseUrl}/`,
      WebAssembly: {
        instantiateStreaming: async () => { throw new TypeError('simulated streaming decode failure'); },
        instantiate: WebAssembly.instantiate,
      },
      logError: false,
    });
    const sFallback = await withTimeout(
      mount({
        document: docStreamErr,
        wasmFactory: leanFactory,
        instantiateWasm: hookStreamErr,
        hmr: false,
      }),
      5000,
      'real Lean Wasm streaming->buffered fallback mount',
    );
    assert.ok(sFallback, 'streaming-error buffered fallback produced live compiled Lean session');
    try {
      assert.equal(hookStreamErr.state, 'ready');
      assert.equal(hookStreamErr.mode, 'buffered');
      assert.equal(hookStreamErr.deliverCount, 1);
      assert.ok(sFallback.mirror.roots().length > 0);
    } finally {
      sFallback.dispose('test');
    }
  });

  test('network connection-refused and failed loader import settle mount() visibly without hanging', async (t) => {
    if (!guardReal(t)) return;

    // Acquire and immediately close an ephemeral TCP port so fetch() hits real ECONNREFUSED.
    const tmpSrv = createServer();
    await new Promise((r) => tmpSrv.listen(0, '127.0.0.1', r));
    const deadPort = tmpSrv.address().port;
    await new Promise((r) => tmpSrv.close(r));

    const docNet = makeShellDoc({ url: `http://127.0.0.1:${deadPort}/`, failure: 'Offline binary failure.' });
    const netErrors = [];
    const sNet = await withTimeout(
      mount({
        document: docNet,
        wasmFactory: leanFactory,
        wasmBinaryUrl: '/wasm/app_lp2.wasm',
        hmr: false,
        logError: false,
        onError: (e) => netErrors.push(e),
      }),
      3000,
      'mount ECONNREFUSED',
    );
    assert.equal(sNet, null);
    assert.equal(netErrors.length, 1);
    assert.equal(docNet.getElementById('lakeport-status').hidden, false);
    assert.equal(docNet.getElementById('lakeport-status').getAttribute('data-state'), 'error');
    assert.equal(docNet.getElementById('lakeport-status').textContent, 'Offline binary failure.');

    // Failed dynamic import of JS loader module (no wasmFactory passed)
    const docImport = makeShellDoc({
      url: `${baseUrl}/`,
      wasm: 'file:///nonexistent-lakeport-startup-test-module.mjs',
      failure: 'Loader import failed.',
    });
    const importErrors = [];
    const sImp = await withTimeout(
      mount({
        document: docImport,
        hmr: false,
        logError: false,
        onError: (e) => importErrors.push(e),
      }),
      3000,
      'mount import failure',
    );
    assert.equal(sImp, null);
    assert.equal(importErrors.length, 1);
    assert.equal(docImport.getElementById('lakeport-status').hidden, false);
    assert.equal(docImport.getElementById('lakeport-status').getAttribute('data-state'), 'error');
    assert.equal(docImport.getElementById('lakeport-status').textContent, 'Loader import failed.');
  });

  test('concurrent remount supersedes stalled startup without clobbering the winning session', async (t) => {
    if (!guardReal(t)) return;
    const doc = makeShellDoc({ url: `${baseUrl}/` });
    const root = doc.getElementById('lakeport-root');
    const beforeAbortCount = slowAbortedCount;

    const p1 = mount({
      document: doc,
      wasmFactory: leanFactory,
      wasmBinaryUrl: '/wasm/slow.wasm',
      hmr: false,
      logError: false,
    });
    await new Promise((r) => setTimeout(r, 25));

    const p2 = mount({
      document: doc,
      wasmFactory: leanFactory,
      wasmBinaryUrl: '/wasm/app_lp2.wasm',
      hmr: false,
      logError: false,
    });

    const [s1, s2] = await withTimeout(Promise.all([p1, p2]), 5000, 'concurrent remount');
    assert.equal(s1, null, 'superseded mount settles to null');
    assert.ok(s2, 'superseding mount succeeds');
    try {
      assert.equal(getSession(root), s2, 'winning session owns container');
      assert.equal(doc.getElementById('lakeport-status').hidden, true, 'superseded mount did not clobber status with error');
      assert.ok(root.childNodes.length > 0, 'superseded mount did not clear winning DOM');
      await new Promise((r) => setTimeout(r, 25));
      assert.ok(slowAbortedCount > beforeAbortCount, 'stalled HTTP request was aborted on supersede');
    } finally {
      s2.dispose('test');
    }
  });

  test('unmount(root) and caller AbortSignal cancel stalled startup cleanly', async (t) => {
    if (!guardReal(t)) return;

    // A: unmount(root) during in-flight fetch
    const docA = makeShellDoc({ url: `${baseUrl}/` });
    const rootA = docA.getElementById('lakeport-root');
    const pA = mount({
      document: docA,
      wasmFactory: leanFactory,
      wasmBinaryUrl: '/wasm/slow.wasm',
      hmr: false,
      logError: false,
    });
    await new Promise((r) => setTimeout(r, 25));
    unmount(rootA, 'test-unmount');
    const sA = await withTimeout(pA, 2000, 'unmount during startup');
    assert.equal(sA, null);
    assert.equal(getSession(rootA), null);

    // B: caller AbortSignal during in-flight fetch
    const docB = makeShellDoc({ url: `${baseUrl}/` });
    const rootB = docB.getElementById('lakeport-root');
    const ac = new AbortController();
    const pB = mount({
      document: docB,
      wasmFactory: leanFactory,
      wasmBinaryUrl: '/wasm/slow.wasm',
      signal: ac.signal,
      hmr: false,
      logError: false,
    });
    await new Promise((r) => setTimeout(r, 25));
    ac.abort('cancelled-by-caller');
    const sB = await withTimeout(pB, 2000, 'AbortSignal during startup');
    assert.equal(sB, null);
    assert.equal(getSession(rootB), null);
  });

  test('independent mounts with explicit containers do not supersede each other or touch #lakeport-status', async (t) => {
    if (!guardReal(t)) return;
    const html = [
      '<!doctype html><html><head><meta charset="utf-8">',
      '<script type="application/json" id="lakeport-config" data-manual-mount>{"wasm":"/wasm/app_lp2.js","hmr":false}</script>',
      '</head><body>',
      '<div id="slot-a"></div>',
      '<div id="slot-b"></div>',
      '<div id="lakeport-status" role="status">Shared shell status</div>',
      '</body></html>',
    ].join('');
    const doc = loadPage(html, { url: `${baseUrl}/` });
    const elA = doc.getElementById('slot-a');
    const elB = doc.getElementById('slot-b');
    const status = doc.getElementById('lakeport-status');

    const [sA, sB] = await withTimeout(
      Promise.all([
        mount({
          document: doc,
          container: elA,
          wasmFactory: leanFactory,
          wasmBinaryUrl: '/wasm/app_lp2.wasm',
          hmr: false,
          logError: false,
        }),
        mount({
          document: doc,
          container: elB,
          wasmFactory: leanFactory,
          wasmBinaryUrl: '/wasm/app_lp2_octet.wasm',
          hmr: false,
          logError: false,
        }),
      ]),
      5000,
      'independent mounts',
    );

    assert.ok(sA, 'first independent mount succeeded');
    assert.ok(sB, 'second independent mount succeeded');
    try {
      assert.equal(getSession(elA), sA);
      assert.equal(getSession(elB), sB);
      assert.notEqual(sA, sB);
      assert.equal(status.textContent, 'Shared shell status', 'independent mounts must not clobber #lakeport-status');
      assert.equal(status.hidden, false);

      // A failing mount on a third container must also not clobber #lakeport-status or live sessions.
      const elC = doc.createElement('div');
      doc.body.appendChild(elC);
      const errs = [];
      const sC = await withTimeout(
        mount({
          document: doc,
          container: elC,
          wasmFactory: leanFactory,
          wasmBinaryUrl: '/wasm/missing.wasm',
          hmr: false,
          logError: false,
          onError: (e) => errs.push(e),
        }),
        3000,
        'independent failing mount',
      );
      assert.equal(sC, null);
      assert.equal(errs.length, 1);
      assert.equal(status.textContent, 'Shared shell status');
      assert.equal(getSession(elA), sA);
      assert.equal(getSession(elB), sB);
    } finally {
      sA.dispose('test');
      sB.dispose('test');
    }
  });
});

/* ========================================================================= *
 * 4. Virtual DOM boot.mjs config, plugin-cancel, SSG cleanup & init fail    *
 * ========================================================================= */

describe('[virtual DOM] boot.mjs config parse, plugin cancellation, SSG cleanup and init failure isolation', () => {
  function makeStubClient({ initOk = false, initStatusName = 'bad_init' } = {}) {
    let disposed = false;
    return {
      get disposed() { return disposed; },
      codec: {
        encodeRawFrame() { return new Uint8Array(); },
        decodeRawFrame() { return { ops: [] }; },
        encodeDataPayload() { return new Uint8Array(); },
        decodeDataPayload() { return null; },
      },
      init() {
        return { ok: initOk, statusName: initStatusName };
      },
      dispatch() {
        return { ok: false, statusName: 'disposed' };
      },
      dispose() {
        disposed = true;
      },
    };
  }

  test('malformed JSON, non-object JSON, and missing cfg.wasm fail visibly without unhandled rejections', async () => {
    const cases = [
      { label: 'malformed JSON', raw: '{not-json', match: SyntaxError },
      { label: 'JSON null', raw: 'null', match: TypeError },
      { label: 'JSON array', raw: '[1,2,3]', match: TypeError },
      { label: 'missing cfg.wasm', raw: '{"app":"x","hmr":false,"failure":"No wasm configured."}', match: /missing wasm bundle/ },
    ];
    for (const c of cases) {
      const html = [
        '<!doctype html><html><head><meta charset="utf-8">',
        `<script type="application/json" id="lakeport-config" data-manual-mount>${c.raw}</script>`,
        '</head><body>',
        '<div id="lakeport-root"><p>stale</p></div>',
        '<div id="lakeport-status" role="status">Loading…</div>',
        '</body></html>',
      ].join('');
      const doc = loadPage(html, { url: 'http://127.0.0.1/' });
      const seen = [];
      const res = await withTimeout(
        boot({ document: doc, logError: false, onError: (e) => seen.push(e) }),
        1000,
        c.label,
      );
      assert.equal(res, null, `${c.label}: boot returns null`);
      assert.equal(seen.length, 1, `${c.label}: onError called once`);
      if (typeof c.match === 'function') assert.ok(seen[0] instanceof c.match, `${c.label}: error type`);
      else assert.match(seen[0].message, c.match, `${c.label}: error message`);
      const status = doc.getElementById('lakeport-status');
      assert.equal(status.hidden, false, `${c.label}: error banner visible`);
      assert.equal(status.getAttribute('data-state'), 'error', `${c.label}: data-state=error`);
      assert.ok(status.textContent.length > 0, `${c.label}: non-empty banner text`);
      assert.equal(doc.getElementById('lakeport-root').childNodes.length, 0, `${c.label}: root cleared`);
    }
  });

  test('unmount() cancels stalled loadConfiguredPlugins() cleanly in SSG mode without leaking sessionsByContainer', async () => {
    // Use a data: URL with top-level await on a never-resolving promise so import() stays pending.
    const stalledPluginSpec = 'data:text/javascript,export default await new Promise(() => {});';
    const html = [
      '<!doctype html><html><head><meta charset="utf-8">',
      `<script type="application/json" id="lakeport-config" data-manual-mount>${JSON.stringify({
        wasm: '/wasm/app_lp2.js',
        hmr: false,
        plugins: [{ id: 'stalled-plugin', module: stalledPluginSpec }],
      })}</script>`,
      '</head><body>',
      '<div id="lakeport-root" data-lp-ssg-route="/demo"><p>SSG markup</p></div>',
      '<div id="lakeport-status" role="status">Loading…</div>',
      '</body></html>',
    ].join('');
    const doc = loadPage(html, { url: 'http://127.0.0.1/demo' });
    const root = doc.getElementById('lakeport-root');
    const stubClient = makeStubClient();

    const p = mount({
      document: doc,
      wasmFactory: async () => stubClient,
      hmr: false,
      logError: false,
    });
    await new Promise((r) => setTimeout(r, 25));
    unmount(root, 'cancel-during-plugins');
    const res = await withTimeout(p, 1000, 'cancel stalled plugin loading');
    assert.equal(res, null);
    assert.equal(getSession(root), null, 'SSG container must not retain disposed session');
    assert.equal(stubClient.disposed, true, 'underlying client disposed on cancel');
    assert.equal(root.childNodes.length, 1, 'cancelled SSG mount must not wipe SSR markup');
  });

  test('startup session.start() failure reports onError once and constructor failure disposes client', async () => {
    const doc = makeShellDoc({ url: 'http://127.0.0.1/', failure: 'Init refused.' });
    const errs = [];
    const failingClient = makeStubClient({ initOk: false, initStatusName: 'bad_init' });
    const s = await withTimeout(
      mount({
        document: doc,
        wasmFactory: async () => failingClient,
        hmr: false,
        logError: false,
        onError: (e) => errs.push(e),
      }),
      1000,
      'init failure',
    );
    assert.equal(s, null);
    assert.equal(errs.length, 1, 'fail()/onError must fire exactly once on startup init failure');
    assert.equal(failingClient.disposed, true);
    const status = doc.getElementById('lakeport-status');
    assert.equal(status.hidden, false);
    assert.equal(status.getAttribute('data-state'), 'error');
    assert.equal(status.textContent, 'Init refused.');

    // If LakeportSession constructor throws (e.g. bad codec), client must still be disposed.
    const docBad = makeShellDoc({ url: 'http://127.0.0.1/', failure: 'Codec bad.' });
    let badDisposed = false;
    const badClient = {
      codec: {},
      init() { return { ok: true }; },
      dispatch() { return { ok: true }; },
      dispose() { badDisposed = true; },
    };
    const sBad = await withTimeout(
      mount({
        document: docBad,
        wasmFactory: async () => badClient,
        hmr: false,
        logError: false,
      }),
      1000,
      'constructor failure disposes client',
    );
    assert.equal(sBad, null);
    assert.equal(badDisposed, true, 'client must be disposed if LakeportSession constructor throws');
  });
});

