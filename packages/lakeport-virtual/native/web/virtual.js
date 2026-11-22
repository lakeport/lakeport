/**
 * Lakeport Web Virtualization Adapter — Variable-Height Measurement & Prepend Scroll Anchoring
 *
 * Works alongside `LakeportVirtual.VirtualList` (compiled Lean Wasm):
 *   - Observes mounted virtual rows via `ResizeObserver` and batches height measurements
 *   - Watches `data-lp-anchor-epoch` & `data-lp-anchor-delta` on virtual viewports to apply
 *     instant, zero-flicker scrollTop/scrollLeft anchoring whenever older chat items are prepended
 *   - Uses passive scroll listeners to keep scrolling silky at 60/120Hz
 */

export class VirtualViewportController {
  constructor(viewportEl, { orientation = 'vertical', onMeasure = null } = {}) {
    this.viewportEl = viewportEl;
    this.orientation = orientation;
    this.onMeasure = onMeasure;
    this.lastAnchorEpoch = Number(viewportEl?.dataset?.lpAnchorEpoch ?? 0);
    this.measuredHeights = new Map();
    this._ro = null;
    this._mo = null;
    this._pendingMeasures = new Map();
    this._flushScheduled = false;
  }

  start() {
    if (!this.viewportEl) return;
    if (typeof globalThis.MutationObserver === 'function') {
      this._mo = new MutationObserver(() => this.syncAnchor());
      this._mo.observe(this.viewportEl, {
        attributes: true,
        attributeFilter: ['data-lp-anchor-epoch', 'data-lp-anchor-delta'],
      });
    }
    if (typeof globalThis.ResizeObserver === 'function') {
      this._ro = new ResizeObserver((entries) => {
        for (const entry of entries) {
          const idxAttr = entry.target?.dataset?.lpVirtualIndex;
          if (idxAttr === undefined) continue;
          const idx = Number(idxAttr);
          if (!Number.isInteger(idx) || idx < 0) continue;
          const rect = entry.contentRect;
          const extent = Math.round(this.orientation === 'horizontal' ? rect.width : rect.height);
          if (extent > 0 && this.measuredHeights.get(idx) !== extent) {
            this.measuredHeights.set(idx, extent);
            this._pendingMeasures.set(idx, extent);
          }
        }
        this._scheduleFlush();
      });
    }
  }

  observeItem(el) {
    if (this._ro && el) this._ro.observe(el);
  }

  /** Apply exact scroll offset delta when Lean bumps `data-lp-anchor-epoch` on prepend. */
  syncAnchor() {
    if (!this.viewportEl) return false;
    const epoch = Number(this.viewportEl.dataset?.lpAnchorEpoch ?? 0);
    const delta = Number(this.viewportEl.dataset?.lpAnchorDelta ?? 0);
    if (epoch > this.lastAnchorEpoch && delta > 0) {
      this.lastAnchorEpoch = epoch;
      if (this.orientation === 'horizontal') {
        this.viewportEl.scrollLeft += delta;
      } else {
        this.viewportEl.scrollTop += delta;
      }
      return true;
    }
    return false;
  }

  _scheduleFlush() {
    if (this._flushScheduled || this._pendingMeasures.size === 0) return;
    this._flushScheduled = true;
    const flush = () => {
      this._flushScheduled = false;
      if (this._pendingMeasures.size === 0) return;
      const batch = Array.from(this._pendingMeasures.entries());
      this._pendingMeasures.clear();
      if (typeof this.onMeasure === 'function') {
        this.onMeasure(batch);
      }
    };
    if (typeof globalThis.requestAnimationFrame === 'function') {
      globalThis.requestAnimationFrame(flush);
    } else {
      queueMicrotask(flush);
    }
  }

  dispose() {
    this._ro?.disconnect();
    this._mo?.disconnect();
    this._ro = null;
    this._mo = null;
    this._pendingMeasures.clear();
  }
}

/** Attach prepend-anchoring observers to any `[data-lp-virtual-viewport]` in a document root. */
export function installVirtualAnchoring(root = globalThis.document) {
  if (!root || typeof globalThis.MutationObserver !== 'function') return () => {};
  const controllers = new WeakMap();
  const bindAll = () => {
    for (const el of root.querySelectorAll?.('[data-lp-virtual-viewport]') ?? []) {
      if (!controllers.has(el)) {
        const ctrl = new VirtualViewportController(el);
        ctrl.start();
        controllers.set(el, ctrl);
      } else {
        controllers.get(el).syncAnchor();
      }
    }
  };
  const mo = new MutationObserver(bindAll);
  if (root.body ?? root.documentElement) {
    mo.observe(root.body ?? root.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['data-lp-anchor-epoch'] });
  }
  bindAll();
  return () => mo.disconnect();
}
