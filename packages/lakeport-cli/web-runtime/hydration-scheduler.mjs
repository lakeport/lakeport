// Lakeport Progressive Hydration Scheduler & Streaming Wasm Instantiation Helper
// Implements groundwork per docs/implementation/page-load-progressive-hydration.md:
// - WebAssembly.instantiateStreaming with clean MIME/Node/file:// fallback
// - Viewport-aware priority scheduling (interaction > visible > nearby > below-fold > idle)
// - Owner/epoch staleness cancellation, bounded-yield proactive draining, pre-hydration input preservation
// - Checked hydration-manifest.json structural validator

export const HYDRATION_PRIORITY = Object.freeze({
  interaction: 0,
  eager: 0,
  visible: 1,
  nearby: 2,
  'below-fold': 3,
  idle: 4,
  'on-demand': 5,
});

function normalizeAbortError(reason) {
  if (reason instanceof Error) return reason;
  const msg = reason === undefined
    ? 'Wasm instantiation aborted'
    : `Wasm instantiation aborted: ${String(reason)}`;
  const err = new Error(msg);
  err.name = 'AbortError';
  return err;
}

function cancelResponseBody(resp) {
  try {
    const body = resp?.body;
    if (body && typeof body.cancel === 'function' && !body.locked) {
      Promise.resolve(body.cancel()).catch(() => {});
    }
  } catch { /* best-effort stream cleanup */ }
}

/**
 * Create an Emscripten `instantiateWasm` hook that uses `WebAssembly.instantiateStreaming`
 * over HTTP(S) so browser compilation overlaps network transfer, falling back cleanly to
 * buffered compiled-Wasm `WebAssembly.instantiate` on non-`application/wasm` MIME or streaming
 * failure, and returning `undefined` when running in Node.js or `file://`.
 *
 * Emscripten's `Module.instantiateWasm(imports, receiveInstance)` callback does not provide
 * an async reject/abort callback; returning `{}` leaves `Module.ready` pending unless either
 * `receiveInstance` runs or the caller settles via an external rejection/abort channel. The
 * returned function therefore exposes:
 *   - `hook.onFailure(listener)` — subscribes to terminal failure or abort (returns unsubscribe fn)
 *   - `hook.settled` — lazy Promise resolving `{ instance, module, mode }` or rejecting on failure/abort
 *   - `hook.abort(reason)` / `hook.dispose(reason)` — idempotent cancellation preventing late delivery
 *   - `hook.state`, `hook.mode`, `hook.error`, `hook.deliverCount` — read-only lifecycle inspection
 *
 * Use `instantiateWasmModule(factory, factoryOpts, { streamingHook: hook, signal })` so
 * Emscripten's `factory(factoryOpts)` settles immediately on async hook failure or abort.
 */
export function createStreamingWasmHook(wasmUrl, options = {}) {
  const opts = options && typeof options === 'object' ? options : {};
  const win = 'window' in opts ? opts.window : (typeof window !== 'undefined' ? window : undefined);
  const loc = 'location' in opts ? opts.location : win?.location;
  const fetchImpl = 'fetch' in opts ? opts.fetch : (typeof fetch === 'function' ? fetch : undefined);
  const wasmApi = 'WebAssembly' in opts ? opts.WebAssembly : (typeof WebAssembly !== 'undefined' ? WebAssembly : undefined);

  const canStream =
    Boolean(loc) &&
    typeof fetchImpl === 'function' &&
    Boolean(wasmApi) &&
    typeof wasmApi.instantiateStreaming === 'function' &&
    (loc.protocol === 'http:' || loc.protocol === 'https:');

  if (!canStream || !wasmUrl || typeof wasmUrl !== 'string') {
    return undefined;
  }

  const baseUrl = typeof opts.baseUrl === 'string' && opts.baseUrl.length > 0 ? opts.baseUrl : loc.href;
  try {
    const parsed = new URL(wasmUrl, baseUrl);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      return undefined;
    }
  } catch {
    // Malformed URL: retain hook so instantiation fails explicitly through the rejection channel.
  }

  let state = 'idle'; // 'idle' | 'pending' | 'ready' | 'failed' | 'aborted'
  let mode = null; // null | 'streaming' | 'buffered'
  let terminalError = null;
  let readyValue = null;
  let deliverCount = 0;
  let fetchController = null;
  let abortListenerCleanup = null;
  const failureListeners = new Set();
  const settleListeners = new Set();

  const cleanupAbortListener = () => {
    if (!abortListenerCleanup) return;
    const fn = abortListenerCleanup;
    abortListenerCleanup = null;
    try { fn(); } catch {}
  };

  const notifyFailure = (err) => {
    for (const fn of [...failureListeners]) {
      failureListeners.delete(fn);
      try { fn(err); } catch {}
    }
    for (const entry of [...settleListeners]) {
      settleListeners.delete(entry);
      try { entry.reject(err); } catch {}
    }
  };

  const notifyReady = (value) => {
    failureListeners.clear();
    for (const entry of [...settleListeners]) {
      settleListeners.delete(entry);
      try { entry.resolve(value); } catch {}
    }
  };

  const failHook = (err) => {
    if (state !== 'idle' && state !== 'pending') return false;
    const normalized = err instanceof Error ? err : new Error(String(err));
    state = 'failed';
    terminalError = normalized;
    cleanupAbortListener();
    try { fetchController?.abort?.(normalized); } catch {}
    if (opts.logError !== false && typeof console !== 'undefined' && console.error) {
      console.error('[lakeport] Wasm instantiation failed:', normalized);
    }
    if (typeof opts.onError === 'function') {
      try { opts.onError(normalized); } catch {}
    }
    notifyFailure(normalized);
    return true;
  };

  const abortHook = (reason) => {
    if (state !== 'idle' && state !== 'pending') return false;
    const err = normalizeAbortError(reason);
    state = 'aborted';
    terminalError = err;
    cleanupAbortListener();
    try { fetchController?.abort?.(err); } catch {}
    if (typeof opts.onAbort === 'function') {
      try { opts.onAbort(err); } catch {}
    }
    notifyFailure(err);
    return true;
  };

  if (opts.signal) {
    if (opts.signal.aborted) {
      abortHook(opts.signal.reason);
    } else if (typeof opts.signal.addEventListener === 'function') {
      const onExternalAbort = () => abortHook(opts.signal.reason);
      opts.signal.addEventListener('abort', onExternalAbort, { once: true });
      abortListenerCleanup = () => {
        try { opts.signal.removeEventListener('abort', onExternalAbort); } catch {}
      };
    }
  }

  function instantiateWasm(imports, receiveInstance) {
    if (state !== 'idle') {
      // Never allow a second instantiation or double readiness delivery on the same hook.
      // Returning `{}` synchronously prevents Emscripten from falling through to instantiateAsync.
      return {};
    }
    if (opts.signal?.aborted) {
      abortHook(opts.signal.reason);
      return {};
    }
    if (typeof receiveInstance !== 'function') {
      failHook(new TypeError('Emscripten instantiateWasm requires a receiveInstance callback'));
      return {};
    }

    state = 'pending';
    fetchController = typeof AbortController === 'function' ? new AbortController() : null;

    const instantiate = async () => {
      const resolvedUrl = new URL(wasmUrl, baseUrl).href;
      const fetchInit = fetchController
        ? { credentials: 'same-origin', signal: fetchController.signal }
        : { credentials: 'same-origin' };
      const resp = await fetchImpl(resolvedUrl, fetchInit);
      if (state !== 'pending') {
        cancelResponseBody(resp);
        return;
      }
      if (!resp || !resp.ok) {
        cancelResponseBody(resp);
        const statusInfo = resp
          ? `${resp.status}${resp.statusText ? ` ${resp.statusText}` : ''}`
          : 'no response';
        throw new Error(`Failed to fetch Wasm module (${statusInfo}): ${resolvedUrl}`);
      }

      const ct = (resp.headers && typeof resp.headers.get === 'function' ? resp.headers.get('content-type') : '') || '';
      let result = null;
      let usedMode = null;
      let streamErr = null;

      if (ct.toLowerCase().includes('application/wasm') && typeof resp.clone === 'function') {
        try {
          const streamResp = resp.clone();
          result = await wasmApi.instantiateStreaming(Promise.resolve(streamResp), imports);
          usedMode = 'streaming';
          cancelResponseBody(resp);
        } catch (err) {
          streamErr = err;
          if (state !== 'pending' || fetchController?.signal?.aborted) {
            cancelResponseBody(resp);
            throw err;
          }
          // Fall through to buffered compiled-Wasm instantiation on streaming failure
        }
      }

      if (!result) {
        if (state !== 'pending') {
          cancelResponseBody(resp);
          return;
        }
        const buf = await resp.arrayBuffer();
        if (state !== 'pending') return;
        try {
          result = await wasmApi.instantiate(buf, imports);
          usedMode = 'buffered';
        } catch (bufErr) {
          if (streamErr && bufErr && typeof bufErr === 'object' && !('cause' in bufErr)) {
            try { bufErr.cause = streamErr; } catch {}
          }
          throw bufErr;
        }
      }

      if (state !== 'pending') return;
      if (!result || !result.instance) {
        throw new Error(`Wasm instantiation returned no instance: ${resolvedUrl}`);
      }
      if (deliverCount > 0) return;

      // Keep receiveInstance outside the streaming fallback try/catch so a delivery
      // or initRuntime failure never triggers a second instantiation or double readiness.
      deliverCount = 1;
      mode = usedMode;
      receiveInstance(result.instance, result.module);

      if (state !== 'pending') return;
      state = 'ready';
      readyValue = { instance: result.instance, module: result.module, mode: usedMode };
      cleanupAbortListener();
      notifyReady(readyValue);
    };

    instantiate().catch((err) => {
      if (state !== 'pending') return;
      if (fetchController?.signal?.aborted || opts.signal?.aborted) {
        abortHook(opts.signal?.reason ?? fetchController?.signal?.reason ?? err);
      } else {
        failHook(err);
      }
    });

    return {};
  }

  instantiateWasm.abort = abortHook;
  instantiateWasm.dispose = (reason = 'disposed') => abortHook(reason);
  instantiateWasm.onFailure = (fn) => {
    if (typeof fn !== 'function') return () => {};
    if (state === 'failed' || state === 'aborted') {
      fn(terminalError);
      return () => {};
    }
    if (state === 'ready') return () => {};
    failureListeners.add(fn);
    return () => { failureListeners.delete(fn); };
  };
  Object.defineProperties(instantiateWasm, {
    state: { enumerable: true, get: () => state },
    mode: { enumerable: true, get: () => mode },
    error: { enumerable: true, get: () => terminalError },
    deliverCount: { enumerable: true, get: () => deliverCount },
    settled: {
      enumerable: true,
      get: () => {
        if (state === 'ready') return Promise.resolve(readyValue);
        if (state === 'failed' || state === 'aborted') return Promise.reject(terminalError);
        return new Promise((resolve, reject) => {
          settleListeners.add({ resolve, reject });
        });
      },
    },
  });

  return instantiateWasm;
}

/**
 * Invoke an Emscripten module factory with an optional `createStreamingWasmHook` and
 * `AbortSignal`, guaranteeing single terminal settlement:
 *   - Resolves only when `factory(opts)` resolves to the initialized module;
 *   - Rejects immediately if the streaming hook fails/aborts, Emscripten calls `onAbort`,
 *     `factory(opts)` rejects/throws, or `signal` aborts;
 *   - Aborts the hook on external failure/cancellation and passes any late module to `onLateModule`.
 */
export async function instantiateWasmModule(factory, factoryOpts = {}, options = {}) {
  const { streamingHook = null, signal = null, onLateModule = null } = options;

  if (signal?.aborted) {
    const err = normalizeAbortError(signal.reason);
    try { streamingHook?.abort?.(err); } catch {}
    throw err;
  }
  if (streamingHook) {
    if (streamingHook.state === 'failed' || streamingHook.state === 'aborted') {
      throw streamingHook.error ?? normalizeAbortError();
    }
    if (streamingHook.state && streamingHook.state !== 'idle') {
      throw new Error(`streamingHook already in state '${streamingHook.state}' and cannot be reused`);
    }
  }

  const opts = { ...factoryOpts };
  const prevOnAbort = typeof opts.onAbort === 'function' ? opts.onAbort : null;

  let settled = false;
  let resolveOuter;
  let rejectOuter;
  const outerPromise = new Promise((resolve, reject) => {
    resolveOuter = resolve;
    rejectOuter = reject;
  });

  let unsubHookFailure = null;
  let onSignalAbort = null;

  const cleanup = () => {
    if (unsubHookFailure) {
      const fn = unsubHookFailure;
      unsubHookFailure = null;
      try { fn(); } catch {}
    }
    if (signal && onSignalAbort && typeof signal.removeEventListener === 'function') {
      try { signal.removeEventListener('abort', onSignalAbort); } catch {}
      onSignalAbort = null;
    }
  };

  const finishResolve = (mod) => {
    if (settled) {
      if (typeof onLateModule === 'function') {
        try { onLateModule(mod); } catch {}
      }
      return;
    }
    settled = true;
    cleanup();
    resolveOuter(mod);
  };

  const finishReject = (err, abortHookFlag = true) => {
    if (settled) return;
    settled = true;
    cleanup();
    if (abortHookFlag) {
      try { streamingHook?.abort?.(err); } catch {}
    }
    rejectOuter(err);
  };

  if (signal && typeof signal.addEventListener === 'function') {
    onSignalAbort = () => finishReject(normalizeAbortError(signal.reason), true);
    signal.addEventListener('abort', onSignalAbort, { once: true });
  }

  if (streamingHook) {
    opts.instantiateWasm = streamingHook;
    if (typeof streamingHook.onFailure === 'function') {
      unsubHookFailure = streamingHook.onFailure((err) => {
        finishReject(err, false);
      });
    }
  }

  opts.onAbort = (what) => {
    if (prevOnAbort) {
      try { prevOnAbort(what); } catch {}
    }
    const err = what instanceof Error ? what : new Error(`Wasm runtime aborted: ${String(what)}`);
    finishReject(err, true);
  };

  let factoryPromise;
  try {
    factoryPromise = Promise.resolve(factory(opts));
  } catch (syncErr) {
    finishReject(syncErr, true);
    return outerPromise;
  }

  factoryPromise.then(
    (mod) => finishResolve(mod),
    (err) => finishReject(err, true),
  );

  return outerPromise;
}


/**
 * Validate a parsed `hydration-manifest.json` object before trusting its chunk/route plan.
 */
export function validateHydrationPlan(manifest) {
  const errors = [];
  if (!manifest || typeof manifest !== 'object') {
    return { ok: false, errors: ['manifest must be a JSON object'] };
  }
  if (manifest.schema !== 'lakeport-hydration-manifest/1') {
    errors.push(`unsupported schema: ${String(manifest.schema)}`);
  }
  if (!manifest.core_chunk || typeof manifest.core_chunk.wasm !== 'string' || !manifest.core_chunk.wasm) {
    errors.push('missing core_chunk.wasm');
  }
  const knownChunks = new Set(['core']);
  if (Array.isArray(manifest.deferred_chunks)) {
    for (const c of manifest.deferred_chunks) {
      if (c && typeof c.id === 'string') knownChunks.add(c.id);
    }
  }
  if (Array.isArray(manifest.routes)) {
    for (const r of manifest.routes) {
      if (!r || typeof r.route !== 'string') {
        errors.push('route entry missing route path');
        continue;
      }
      if (Array.isArray(r.chunks)) {
        for (const cid of r.chunks) {
          if (!knownChunks.has(cid)) {
            errors.push(`route ${r.route} references unknown chunk ${cid}`);
          }
        }
      }
    }
  }
  return { ok: errors.length === 0, errors };
}

/**
 * Snapshot form control values under `rootEl` before hydration replaces or reconciles DOM nodes.
 */
export function capturePendingInputs(rootEl) {
  const captured = [];
  if (!rootEl || typeof rootEl.querySelectorAll !== 'function') return captured;
  const controls = rootEl.querySelectorAll('input, textarea, select');
  for (let i = 0; i < controls.length; i++) {
    const el = controls[i];
    const key = el.getAttribute('data-lp-key') || el.id || el.name || `idx:${i}`;
    const tag = (el.tagName || '').toLowerCase();
    const type = (el.type || '').toLowerCase();
    if (tag === 'input' && (type === 'checkbox' || type === 'radio')) {
      captured.push({ key, kind: 'checked', checked: !!el.checked });
    } else {
      captured.push({
        key,
        kind: 'value',
        value: el.value,
        selectionStart: typeof el.selectionStart === 'number' ? el.selectionStart : null,
        selectionEnd: typeof el.selectionEnd === 'number' ? el.selectionEnd : null,
      });
    }
  }
  return captured;
}

/**
 * Reapply captured pre-hydration input state if matching controls exist after hydration.
 */
export function restorePendingInputs(rootEl, captured) {
  if (!rootEl || !Array.isArray(captured) || captured.length === 0) return 0;
  const controls = rootEl.querySelectorAll('input, textarea, select');
  const byKey = new Map();
  for (let i = 0; i < controls.length; i++) {
    const el = controls[i];
    const key = el.getAttribute('data-lp-key') || el.id || el.name || `idx:${i}`;
    byKey.set(key, el);
  }
  let restored = 0;
  for (const item of captured) {
    const el = byKey.get(item.key);
    if (!el) continue;
    if (item.kind === 'checked') {
      if (el.checked !== item.checked) {
        el.checked = item.checked;
        restored++;
      }
    } else if (item.kind === 'value' && typeof item.value === 'string') {
      if (el.value !== item.value) {
        el.value = item.value;
        restored++;
        if (item.selectionStart !== null && typeof el.setSelectionRange === 'function') {
          try { el.setSelectionRange(item.selectionStart, item.selectionEnd ?? item.selectionStart); } catch (_) {}
        }
      }
    }
  }
  return restored;
}

/**
 * Viewport-aware progressive hydration scheduler with owner/epoch staleness cancellation,
 * interaction promotion, and bounded-yield proactive draining.
 */
export class HydrationScheduler {
  constructor(options = {}) {
    this.rootMargin = options.rootMargin || '200px 0px';
    this.proactiveBudgetMs = typeof options.proactiveBudgetMs === 'number' ? options.proactiveBudgetMs : 8;
    this.now = options.now || (() => (typeof performance !== 'undefined' && performance.now ? performance.now() : Date.now()));
    this.epoch = 1;
    this.entries = new Map(); // id -> entry
    this.completed = new Set();
    this.draining = false;
    this.disposed = false;
    this._deferredLoader = typeof options.loadDeferredChunk === 'function' ? options.loadDeferredChunk : null;
    this._deferredLoaded = Boolean(options.deferredLoaded);
    this._deferredPromise = null;
    this._deferredError = null;
    this._onDeferredError = typeof options.onDeferredError === 'function' ? options.onDeferredError : null;
    this.stats = {
      registered: 0,
      hydrated: 0,
      promotedByInteraction: 0,
      promotedByViewport: 0,
      droppedStale: 0,
      deferredChunkLoads: 0,
      deferredChunkFailures: 0,
    };
    this._observer = null;
    this._elToId = new WeakMap();
    this._interactionCleanup = [];

    if (typeof IntersectionObserver !== 'undefined') {
      this._observer = new IntersectionObserver(
        (ioEntries) => {
          let promoted = false;
          for (const ioe of ioEntries) {
            if (!ioe.isIntersecting) continue;
            const id = this._elToId.get(ioe.target);
            if (!id) continue;
            const entry = this.entries.get(id);
            if (entry && entry.priority > HYDRATION_PRIORITY.visible) {
              entry.priority = HYDRATION_PRIORITY.visible;
              this.stats.promotedByViewport++;
              promoted = true;
            }
          }
          if (promoted) this._scheduleDrain();
        },
        { rootMargin: this.rootMargin }
      );
    }
  }

  /** Bind a verified deferred Wasm chunk loader (e.g. `splitStartup.loadDeferredChunk`). */
  bindDeferredLoader(loadFn, options = {}) {
    this._deferredLoader = typeof loadFn === 'function' ? loadFn : null;
    this._deferredLoaded = Boolean(options.loaded);
    this._deferredPromise = null;
    this._deferredError = null;
    if (typeof options.onError === 'function') {
      this._onDeferredError = options.onError;
    }
  }

  /** Ensure the deferred Wasm chunk is fetched, verified, and patched before hydrating deferred roots. */
  ensureDeferredLoaded(reason = 'hydration') {
    if (!this._deferredLoader || this._deferredLoaded) {
      return Promise.resolve({ loaded: true, alreadyLoaded: true });
    }
    if (this._deferredError) {
      return Promise.reject(this._deferredError);
    }
    if (this._deferredPromise) {
      return this._deferredPromise;
    }
    let rawPromise;
    try {
      rawPromise = Promise.resolve(this._deferredLoader({ reason }));
    } catch (syncErr) {
      rawPromise = Promise.reject(syncErr);
    }
    this._deferredPromise = rawPromise
      .then((res) => {
        this._deferredLoaded = true;
        this._deferredPromise = null;
        this.stats.deferredChunkLoads++;
        return res ?? { loaded: true };
      })
      .catch((err) => {
        const normalized = err instanceof Error ? err : new Error(String(err));
        this._deferredError = normalized;
        this._deferredPromise = null;
        this.stats.deferredChunkFailures++;
        if (this._onDeferredError) {
          try { this._onDeferredError(normalized); } catch (_) {}
        }
        throw normalized;
      });
    return this._deferredPromise;
  }

  /** Advance owner epoch (e.g. on route navigation) so stale queued work is dropped safely. */
  advanceEpoch() {
    this.epoch++;
    for (const [id, entry] of this.entries.entries()) {
      if (entry.epoch !== this.epoch) {
        this._unobserve(entry);
        this.entries.delete(id);
        this.stats.droppedStale++;
      }
    }
    return this.epoch;
  }

  /** Register a hydration root with an explicit strategy (`eager`, `visible`, `interaction`, `idle`, `on-demand`). */
  registerRoot(id, el, hydrateFn, options = {}) {
    if (this.disposed) return;
    const attrStrategy =
      el && typeof el.getAttribute === 'function' ? el.getAttribute('data-lp-hydrate') : null;
    const attrChunk =
      el && typeof el.getAttribute === 'function' ? el.getAttribute('data-lp-chunk') : null;
    const strategy = options.strategy || attrStrategy || 'eager';
    const requiresDeferred = Boolean(options.requiresDeferred || attrChunk === 'deferred');
    const priority =
      HYDRATION_PRIORITY[strategy] !== undefined ? HYDRATION_PRIORITY[strategy] : HYDRATION_PRIORITY['below-fold'];

    const entry = {
      id,
      el: el || null,
      hydrateFn,
      strategy,
      requiresDeferred,
      pendingDeferred: false,
      priority,
      epoch: this.epoch,
      order: this.stats.registered++,
    };
    this.entries.set(id, entry);

    if (el) {
      this._elToId.set(el, id);
      if (this._observer && priority > HYDRATION_PRIORITY.eager && strategy !== 'on-demand') {
        try { this._observer.observe(el); } catch (_) {}
      }
      if (typeof el.addEventListener === 'function' && priority > HYDRATION_PRIORITY.eager) {
        const promote = () => this.promote(id, 'interaction');
        for (const ev of ['pointerdown', 'click', 'keydown', 'focusin', 'input', 'submit']) {
          el.addEventListener(ev, promote, { capture: true, once: true, passive: true });
          this._interactionCleanup.push(() => {
            try { el.removeEventListener(ev, promote, { capture: true }); } catch (_) {}
          });
        }
      }
    }

    if (strategy === 'eager' || (!this._observer && strategy === 'visible')) {
      this._hydrateNow(entry);
    } else if (strategy !== 'on-demand') {
      this._scheduleDrain();
    }
  }

  /** Immediately promote a registered root (e.g., on user interaction) and hydrate it.
   *  When the root requires an unloaded deferred Wasm chunk, initiates verified async loading
   *  and completes hydration once patched; use `promoteAsync` to await settlement. */
  promote(id, reason = 'interaction') {
    const entry = this.entries.get(id);
    if (!entry) return false;
    if (entry.epoch !== this.epoch) {
      this._unobserve(entry);
      this.entries.delete(id);
      this.stats.droppedStale++;
      return false;
    }
    entry.priority = HYDRATION_PRIORITY.interaction;
    if (reason === 'interaction') this.stats.promotedByInteraction++;
    return this._hydrateNow(entry, reason);
  }

  /** Promote a registered root and await deferred Wasm chunk loading + patching if required. */
  async promoteAsync(id, reason = 'interaction') {
    const entry = this.entries.get(id);
    if (!entry) return false;
    if (entry.epoch !== this.epoch) {
      this._unobserve(entry);
      this.entries.delete(id);
      this.stats.droppedStale++;
      return false;
    }
    if (entry.requiresDeferred && this._deferredLoader && !this._deferredLoaded) {
      try {
        await this.ensureDeferredLoaded(reason);
      } catch (err) {
        this._unobserve(entry);
        this.entries.delete(id);
        throw err;
      }
      if (this.disposed || entry.epoch !== this.epoch || !this.entries.has(id)) {
        return false;
      }
    }
    entry.priority = HYDRATION_PRIORITY.interaction;
    if (reason === 'interaction') this.stats.promotedByInteraction++;
    return this._hydrateNow(entry, reason);
  }

  /** Drain queued roots in strict priority order within `budgetMs`. */
  drainSync(budgetMs = this.proactiveBudgetMs) {
    if (this.disposed || this.entries.size === 0) return 0;
    const t0 = this.now();
    let count = 0;
    const sorted = Array.from(this.entries.values())
      .filter((e) => e.strategy !== 'on-demand')
      .sort((a, b) => a.priority - b.priority || a.order - b.order);
    for (const entry of sorted) {
      if (!this.entries.has(entry.id) || entry.pendingDeferred) continue;
      if (count > 0 && budgetMs > 0 && this.now() - t0 >= budgetMs) {
        break;
      }
      if (this._hydrateNow(entry, entry.strategy)) count++;
    }
    const remainingAuto = Array.from(this.entries.values()).some(
      (e) => e.strategy !== 'on-demand' && !e.pendingDeferred
    );
    if (remainingAuto) {
      this._scheduleDrain();
    }
    return count;
  }

  _hydrateNow(entry, reason = entry.strategy) {
    if (entry.epoch !== this.epoch) {
      this._unobserve(entry);
      this.entries.delete(entry.id);
      this.stats.droppedStale++;
      return false;
    }
    if (entry.requiresDeferred && this._deferredLoader && !this._deferredLoaded) {
      if (!entry.pendingDeferred) {
        entry.pendingDeferred = true;
        this.ensureDeferredLoaded(reason).then(
          () => {
            entry.pendingDeferred = false;
            if (!this.disposed && entry.epoch === this.epoch && this.entries.has(entry.id)) {
              this._hydrateNow(entry, reason);
            }
          },
          () => {
            entry.pendingDeferred = false;
            this._unobserve(entry);
            this.entries.delete(entry.id);
          }
        );
      }
      return false;
    }
    this._unobserve(entry);
    this.entries.delete(entry.id);
    const savedInputs = entry.el ? capturePendingInputs(entry.el) : [];
    entry.hydrateFn({ id: entry.id, el: entry.el, epoch: entry.epoch, strategy: entry.strategy });
    if (entry.el && savedInputs.length > 0) {
      restorePendingInputs(entry.el, savedInputs);
    }
    this.completed.add(entry.id);
    this.stats.hydrated++;
    return true;
  }

  _unobserve(entry) {
    if (this._observer && entry.el) {
      try { this._observer.unobserve(entry.el); } catch (_) {}
    }
  }

  _scheduleDrain() {
    if (this.draining || this.disposed || this.entries.size === 0) return;
    const hasAuto = Array.from(this.entries.values()).some(
      (e) => e.strategy !== 'on-demand' && !e.pendingDeferred
    );
    if (!hasAuto) return;
    this.draining = true;
    const run = () => {
      this.draining = false;
      this.drainSync(this.proactiveBudgetMs);
    };
    if (typeof requestIdleCallback === 'function') {
      requestIdleCallback(run, { timeout: 100 });
    } else {
      setTimeout(run, 0);
    }
  }

  dispose() {
    this.disposed = true;
    if (this._observer) {
      try { this._observer.disconnect(); } catch (_) {}
      this._observer = null;
    }
    for (const fn of this._interactionCleanup) fn();
    this._interactionCleanup = [];
    this.entries.clear();
  }
}
