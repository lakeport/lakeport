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
});

/**
 * Create an Emscripten `instantiateWasm` hook that uses `WebAssembly.instantiateStreaming`
 * over HTTP(S) so browser compilation overlaps network transfer, falling back cleanly when
 * running in Node.js, `file://`, or behind a static server with a non-`application/wasm` MIME.
 */
export function createStreamingWasmHook(wasmUrl) {
  const canStream =
    typeof window !== 'undefined' &&
    typeof fetch === 'function' &&
    typeof WebAssembly !== 'undefined' &&
    typeof WebAssembly.instantiateStreaming === 'function' &&
    window.location &&
    (window.location.protocol === 'http:' || window.location.protocol === 'https:');

  if (!canStream || !wasmUrl) {
    return undefined;
  }

  return function instantiateWasm(imports, receiveInstance) {
    const resolvedUrl = new URL(wasmUrl, window.location.href).href;
    const responsePromise = fetch(resolvedUrl, { credentials: 'same-origin' });

    const instantiate = async () => {
      const resp = await responsePromise;
      if (!resp.ok) {
        throw new Error(`Failed to fetch Wasm module (${resp.status} ${resp.statusText}): ${resolvedUrl}`);
      }
      const ct = (resp.headers && resp.headers.get('content-type')) || '';
      if (ct.toLowerCase().includes('application/wasm')) {
        try {
          const result = await WebAssembly.instantiateStreaming(Promise.resolve(resp.clone()), imports);
          receiveInstance(result.instance, result.module);
          return;
        } catch (_streamErr) {
          // Fall through to arrayBuffer instantiation on streaming failure
        }
      }
      const buf = await resp.arrayBuffer();
      const result = await WebAssembly.instantiate(buf, imports);
      receiveInstance(result.instance, result.module);
    };

    instantiate().catch((err) => {
      if (typeof console !== 'undefined' && console.error) {
        console.error('[lakeport] Wasm instantiation failed:', err);
      }
    });

    return {};
  };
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
    this.stats = {
      registered: 0,
      hydrated: 0,
      promotedByInteraction: 0,
      promotedByViewport: 0,
      droppedStale: 0,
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

  /** Register a hydration root with an explicit strategy (`eager`, `visible`, `interaction`, `idle`). */
  registerRoot(id, el, hydrateFn, options = {}) {
    if (this.disposed) return;
    const attrStrategy =
      el && typeof el.getAttribute === 'function' ? el.getAttribute('data-lp-hydrate') : null;
    const strategy = options.strategy || attrStrategy || 'eager';
    const priority =
      HYDRATION_PRIORITY[strategy] !== undefined ? HYDRATION_PRIORITY[strategy] : HYDRATION_PRIORITY['below-fold'];

    const entry = {
      id,
      el: el || null,
      hydrateFn,
      strategy,
      priority,
      epoch: this.epoch,
      order: this.stats.registered++,
    };
    this.entries.set(id, entry);

    if (el) {
      this._elToId.set(el, id);
      if (this._observer && priority > HYDRATION_PRIORITY.eager) {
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
    } else {
      this._scheduleDrain();
    }
  }

  /** Immediately promote a registered root (e.g., on user interaction) and hydrate it synchronously. */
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
    return this._hydrateNow(entry);
  }

  /** Drain queued roots in strict priority order within `budgetMs`. */
  drainSync(budgetMs = this.proactiveBudgetMs) {
    if (this.disposed || this.entries.size === 0) return 0;
    const t0 = this.now();
    let count = 0;
    const sorted = Array.from(this.entries.values()).sort(
      (a, b) => a.priority - b.priority || a.order - b.order
    );
    for (const entry of sorted) {
      if (!this.entries.has(entry.id)) continue;
      if (count > 0 && budgetMs > 0 && this.now() - t0 >= budgetMs) {
        break;
      }
      if (this._hydrateNow(entry)) count++;
    }
    if (this.entries.size > 0) {
      this._scheduleDrain();
    }
    return count;
  }

  _hydrateNow(entry) {
    if (entry.epoch !== this.epoch) {
      this._unobserve(entry);
      this.entries.delete(entry.id);
      this.stats.droppedStale++;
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
