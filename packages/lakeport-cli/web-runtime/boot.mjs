// Typed refusal categories. Success attests platform API acceptance only.
function effectErrorStatus(error) {
  if (error?.name === 'NotSupportedError') return 1;
  if (['NotAllowedError', 'SecurityError'].includes(error?.name)) return 2;
  if (['QuotaExceededError', 'NS_ERROR_DOM_QUOTA_REACHED'].includes(error?.name)) return 3;
  return 4;
}
import { LegacyWebSockets } from './legacy-websockets.mjs';
/**
 * Generic Lakeport web host: instance runtime (glue ABI 5 / Wire2) session coordinator.
 *
 * Authority split: the compiled Lean root owns all application state, validation and the styled view.
 * This module only
 *   - encodes requests with the transport values Lean last reported (generation, commit, sequence);
 *   - copies outputs through runtime-abi.mjs, accepts schema3 through the canonical C decoder;
 *   - queries the canonical mirror and applies complete semantic ops to the DOM;
 *   - forwards presses, text edits and drops (`named` id 2, Doc 136 §1.2);
 *   - runs Ack/drain plumbing and capacity grow-and-retry (exact `needPublic`/`needHeld` from RejectX);
 *   - runs the configured command effect: `commandAck` echoes every released command image back as a
 *     `named` message after a delay (the host acknowledges; nothing is persisted).
 * It never synthesizes a reply or substitutes application logic, and it fails closed: a decoded frame
 * that breaks a host invariant stops the session and disposes the instance.
 */
import { attachRuntime, LIFECYCLE } from './runtime-abi.mjs';
import * as W from './wire2.mjs';
import { ViewMirror, canonicalOp } from './view-mirror.mjs';

function disposeClient(client) {
  try { return client.dispose(); }
  finally { client.release?.(); }
}
import {
  createMessages,
  DRAG_DROP_ID,
  NAVIGATE_ID,
  BACK_ID,
  EFFECT_RESPONSE_ID,
  EFFECT_OP,
  EFFECT_RESP,
  PLUGIN_ERROR_CODE,
  escSeg,
  unescSeg,
  packPair,
  unpackPair,
  encodeHeaders,
  decodeHeaders,
  WirePack,
} from './messages.mjs';
import {
  DomRenderer,
  SSG_ROUTE_ATTR,
  NativeViewRegistry,
  createNativeViewRegistry,
  globalNativeViewRegistry,
  registerNativeView,
  unregisterNativeView,
} from './dom-renderer.mjs';

import {
  createStreamingWasmHook,
  instantiateWasmModule,
  HydrationScheduler,
  validateHydrationPlan,
} from './hydration-scheduler.mjs';

export {
  PLUGIN_ERROR_CODE,
  escSeg,
  unescSeg,
  packPair,
  unpackPair,
  encodeHeaders,
  decodeHeaders,
  WirePack,
  NativeViewRegistry,
  createNativeViewRegistry,
  globalNativeViewRegistry,
  registerNativeView,
  unregisterNativeView,
  createStreamingWasmHook,
  instantiateWasmModule,
  HydrationScheduler,
  validateHydrationPlan,
};

const sameEpoch = (a, b) => a.owner === b.owner && a.lifetime === b.lifetime && a.reload === b.reload;
const MAX_RETRIES = 3;
// Cancellation is best effort: a failed underlying stream cleanup must not
// become an unhandled rejection after local response admission has stopped.
function cancelReader(reader) {
  try { Promise.resolve(reader?.cancel?.()).catch(() => {}); } catch { /* synchronous cleanup failure */ }
}
const HAPTIC_PATTERNS = Object.freeze({
  light: 10,
  medium: 20,
  heavy: 35,
  success: [12, 40, 12],
  warning: [20, 50, 20],
  error: [30, 40, 30, 40, 30],
});

function bytesToBase64(bytes) {
  const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let bin = '';
  const chunk = 0x8000;
  for (let i = 0; i < u8.length; i += chunk) {
    bin += String.fromCharCode(...u8.subarray(i, i + chunk));
  }
  return btoa(bin);
}

function base64ToBytes(b64) {
  const clean = String(b64 ?? '').replace(/\s+/g, '');
  if (!clean) return new Uint8Array(0);
  const bin = atob(clean);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i) & 0xff;
  return out;
}

function buildFetchHeaders(pairs) {
  const out = {};
  for (const [k, v] of pairs) {
    if (!k) continue;
    if (Object.prototype.hasOwnProperty.call(out, k)) out[k] = `${out[k]}, ${v}`;
    else out[k] = v;
  }
  return out;
}

function extractResponseHeaders(h) {
  if (!h) return [];
  if (Array.isArray(h)) return h.map(([k, v]) => [String(k), String(v)]);
  if (typeof h.entries === 'function') return [...h.entries()].map(([k, v]) => [String(k), String(v)]);
  if (typeof h[Symbol.iterator] === 'function') return [...h].map(([k, v]) => [String(k), String(v)]);
  if (typeof h === 'object') return Object.entries(h).map(([k, v]) => [String(k), String(v)]);
  return [];
}

function findHeader(pairs, name) {
  const needle = String(name).toLowerCase();
  for (const [k, v] of pairs) {
    if (String(k).toLowerCase() === needle) return String(v);
  }
  return '';
}

function normalizePluginErrorCode(code) {
  return Number.isInteger(code) && code >= 0 && code <= 6 ? code : PLUGIN_ERROR_CODE.RUNTIME_ERROR;
}

function unwrapPlugin(mod) {
  const p = mod?.default ?? mod;
  return p && typeof p === 'object' ? p : null;
}

export class PluginRegistry {
  #plugins = new Map();
  #viewCleanups = new Map();

  constructor({ nativeViews = null } = {}) {
    this.nativeViews = nativeViews instanceof NativeViewRegistry ? nativeViews : new NativeViewRegistry();
  }

  register(plugin) {
    const p = unwrapPlugin(plugin);
    if (!p || typeof p.id !== 'string' || !p.id.length) {
      throw new TypeError('PluginRegistry.register expects a plugin object with a non-empty string `id`');
    }
    this.unregister(p.id);
    this.#plugins.set(p.id, p);
    const cleanups = [];
    if (p.views && typeof p.views === 'object') {
      for (const [viewType, viewDef] of Object.entries(p.views)) {
        if (viewDef && typeof viewDef.mount === 'function') {
          cleanups.push(this.nativeViews.register(viewType, viewDef));
        }
      }
    }
    this.#viewCleanups.set(p.id, cleanups);
    return () => {
      if (this.#plugins.get(p.id) === p) this.unregister(p.id);
    };
  }

  unregister(pluginId) {
    const key = String(pluginId ?? '');
    const cleanups = this.#viewCleanups.get(key);
    if (cleanups) {
      for (const fn of cleanups) {
        try { fn(); } catch { /* ignore */ }
      }
      this.#viewCleanups.delete(key);
    }
    return this.#plugins.delete(key);
  }

  get(pluginId) {
    return this.#plugins.get(String(pluginId ?? '')) ?? null;
  }

  has(pluginId) {
    return this.#plugins.has(String(pluginId ?? ''));
  }

  clear() {
    for (const cleanups of this.#viewCleanups.values()) {
      for (const fn of cleanups) {
        try { fn(); } catch { /* ignore */ }
      }
    }
    this.#viewCleanups.clear();
    this.#plugins.clear();
  }

  entries() {
    return this.#plugins.entries();
  }
}

export function createPluginRegistry(options = {}) {
  return new PluginRegistry(options);
}

export const globalPluginRegistry = (() => {
  const existing = globalThis.__LAKEPORT_PLUGINS__;
  if (existing instanceof PluginRegistry) return existing;
  const reg = new PluginRegistry({ nativeViews: globalNativeViewRegistry });
  if (Array.isArray(existing)) {
    for (const p of existing) {
      const u = unwrapPlugin(p);
      if (u?.id) reg.register(u);
    }
  } else if (existing instanceof Map) {
    for (const [id, p] of existing.entries()) {
      const u = unwrapPlugin(p);
      if (u) reg.register(u.id ? u : { ...u, id: String(id) });
    }
  } else if (existing && typeof existing === 'object') {
    for (const [id, p] of Object.entries(existing)) {
      const u = unwrapPlugin(p);
      if (u && (u.methods || u.streams || u.views || u.id)) {
        reg.register(u.id ? u : { ...u, id: String(id) });
      }
    }
  }
  globalThis.__LAKEPORT_PLUGINS__ = reg;
  return reg;
})();

export function registerLakeportPlugin(plugin) {
  return globalPluginRegistry.register(plugin);
}

export function unregisterLakeportPlugin(pluginId) {
  return globalPluginRegistry.unregister(pluginId);
}

/** A full mount frame (creates, places, upserts) reproducing `mirror` + `styles` from scratch, preorder. */
export function buildMountCommit(mirror) {
  const applied = [];
  const roots = mirror.roots();
  for (const r of roots) {
    for (const n of mirror.preorder(r.id)) {
      if (n.type === 'element') applied.push({ op: { type: 'createElement', id: n.id, props: n.props, physicalValue: n.value }, removed: null });
      else if (n.type === 'text') applied.push({ op: { type: 'createText', id: n.id, value: n.value }, removed: null });
      else throw new Error('unsupported canonical node kind');
    }
  }
  roots.forEach((r, idx) => {
    applied.push({ op: { type: 'place', id: r.id, parent: null, index: idx }, removed: null });
  });
  for (const r of roots) {
    for (const n of mirror.preorder(r.id)) {
      if (n.type === 'element') {
        n.children.forEach((cid, idx) => {
          applied.push({ op: { type: 'place', id: cid, parent: n.id, index: idx }, removed: null });
        });
      }
    }
  }
  return { applied, patches: [] };
}

let nextInstanceSeq = 0;
const sessionsByContainer = new WeakMap();
const pendingMountsByContainer = new WeakMap();
const sessionsById = new Map();
const activeSessions = new Set();

function syncPrimaryGlobals() {
  let latest = null;
  for (const s of activeSessions) latest = s;
  if (latest) {
    globalThis.__LAKEPORT__ = latest;
    if (latest.hydrationScheduler) globalThis.__LAKEPORT_HYDRATION__ = latest.hydrationScheduler;
  } else {
    delete globalThis.__LAKEPORT__;
    delete globalThis.__LAKEPORT_HYDRATION__;
  }
  globalThis.__LAKEPORT_INSTANCES__ = sessionsById;
}

export function getSession(target) {
  if (!target) return null;
  if (typeof target === 'string') return sessionsById.get(target) ?? null;
  if (typeof target === 'object') return sessionsByContainer.get(target) ?? null;
  return null;
}

export function listSessions() {
  return [...activeSessions];
}

export function unmount(target, reason = 'unmount') {
  if (target && typeof target === 'object' && !(target instanceof LakeportSession)) {
    const pending = pendingMountsByContainer.get(target);
    if (pending) {
      pendingMountsByContainer.delete(target);
      pending.abort('unmount', reason);
    }
  }
  const session = target instanceof LakeportSession ? target : getSession(target);
  if (!session) return null;
  return session.dispose(reason);
}

export class LakeportSession {
  #hmrAttempt = 0;
  #stagingCommands = false;
  #stagedCommands = [];
  #disposed = false;
  #customSchedule = false;
  #timers = new Set();
  #abortControllers = new Set();
  #httpControllers = new Map();
  #pluginSubscriptions = new Map();
  #localPlugins = null;
  #pluginModuleSpecs = new Map();
  #pluginLoadPromises = new Map();
  #inFlightEffects = new Set();
  #effectGeneration = 0;
  #deferredEffectReplies = [];
  #webSockets = new Map();
  #hmrPublishing = false;
  #pendingDeferredHmr = null;
  #legacyWebSockets = null;
  #hmrEventSource = null;
  #defaultTitle = '';
  #titleOverridden = false;
  #cleanups = [];
  #styleEl = null;
  #adoptedSheet = null;
  #adoptedTarget = null;
  #registeredContainer = null;

  constructor({ client, container = null, document, config = {}, pluginRegistry = null, plugins = null,
    nativeViews = null, schedule = null, onChange = () => {}, maxPlumbing = 16, keepFrames = false } = {}) {
    if (!client) throw new TypeError('LakeportSession needs a RuntimeClient');
    this.client = client;
    this.wire = W.createWireCodec(client.codec);
    this.messages = createMessages(client.codec);
    this.config = config;
    this.instanceId = (typeof config.instanceId === 'string' && config.instanceId.length > 0)
      ? config.instanceId
      : `lp-${++nextInstanceSeq}`;
    this.document = document ?? container?.ownerDocument ?? globalThis.document ?? null;
    this.#defaultTitle = typeof config.defaultTitle === 'string'
      ? config.defaultTitle
      : (typeof this.document?.title === 'string' ? this.document.title : '');
    this.pluginRegistry = pluginRegistry ?? config.pluginRegistry ?? null;
    const explicitNativeViews = nativeViews ?? config.nativeViews ?? null;
    this.#localPlugins = new PluginRegistry({
      nativeViews: explicitNativeViews instanceof NativeViewRegistry ? explicitNativeViews : new NativeViewRegistry(),
    });
    this.#explicitNativeViews = explicitNativeViews && !(explicitNativeViews instanceof NativeViewRegistry)
      ? explicitNativeViews
      : null;
    this.#ingestPluginSources(config.plugins);
    if (plugins && plugins !== config.plugins) this.#ingestPluginSources(plugins);
    this.hostEpoch = Object.freeze({ owner: 42, lifetime: 1, reload: 1, ...(config.hostEpoch ?? {}) });
    this.caps = Object.freeze({ publicCap: 262144, heldCap: 262144, ...(config.caps ?? {}) });
    this.#customSchedule = typeof schedule === 'function';
    this.schedule = schedule ?? ((fn, ms) => setTimeout(fn, ms));
    this.onChange = onChange;
    this.maxPlumbing = maxPlumbing;
    this.keepFrames = keepFrames;
    this.mirror = new ViewMirror(client);
    this.renderer = container ? this.#makeRenderer(container) : null;
    if (container) {
      container.setAttribute?.('data-lp-instance', this.instanceId);
      this.#registeredContainer = container;
    }
    this.hydration = null;
    this.hydrationReplayed = [];
    this.session = { started: false, generation: 0, commit: 0, nextSeq: 0, phase: null, readiness: null, outcome: null };
    this.terminal = null;
    this.busy = false;
    this.lastRefusal = null;
    this.frames = [];
    this.hmrCssSwaps = 0;
    this.hmrWasmSwaps = 0;
    this._managesHistory = false;
    this.effects = { pending: [], scheduled: false, acked: 0 };
    this.stats = { dispatches: 0, installed: 0, refused: 0, retries: 0, commands: 0, acks: 0, drops: 0,
      styleBytes: 0, replyBytes: 0, upserts: 0, removes: 0, effectRequests: 0, effectResponses: 0,
      hmrCssSwaps: 0, hmrWasmSwaps: 0 };
    if (typeof config.styles === 'string' && config.styles.length > 0 && (container || this.document)) {
      this.setStyleSheet(config.styles);
    }
  }

  #explicitNativeViews = null;

  addCleanup(fn) {
    if (typeof fn === 'function') this.#cleanups.push(fn);
  }

  #shadowRootOfContainer() {
    const c = this.renderer?.container ?? this.#registeredContainer;
    const rootNode = typeof c?.getRootNode === 'function' ? c.getRootNode() : null;
    if (rootNode && rootNode !== this.document && rootNode.host) return rootNode;
    return null;
  }

  setStyleSheet(cssText) {
    if (typeof cssText !== 'string' || cssText.length === 0) {
      this.#removeStyleSheet();
      return null;
    }
    const shadowRoot = this.#shadowRootOfContainer();
    if (shadowRoot && Array.isArray(shadowRoot.adoptedStyleSheets) && typeof CSSStyleSheet === 'function') {
      if (this.#styleEl) {
        try { this.#styleEl.remove?.(); } catch {}
        this.#styleEl = null;
      }
      if (!this.#adoptedSheet) {
        this.#adoptedSheet = new CSSStyleSheet();
      }
      this.#adoptedSheet.replaceSync(cssText);
      if (this.#adoptedTarget !== shadowRoot) {
        if (this.#adoptedTarget && Array.isArray(this.#adoptedTarget.adoptedStyleSheets)) {
          this.#adoptedTarget.adoptedStyleSheets = this.#adoptedTarget.adoptedStyleSheets.filter(s => s !== this.#adoptedSheet);
        }
        shadowRoot.adoptedStyleSheets = [...shadowRoot.adoptedStyleSheets, this.#adoptedSheet];
        this.#adoptedTarget = shadowRoot;
      }
      return this.#adoptedSheet;
    }
    const doc = this.document ?? globalThis.document;
    if (!doc || typeof doc.createElement !== 'function') return null;
    if (!this.#styleEl) {
      const el = doc.createElement('style');
      el.setAttribute?.('data-lp-instance', this.instanceId);
      const host = shadowRoot ?? doc.head ?? this.renderer?.container ?? this.#registeredContainer;
      if (!host || typeof host.appendChild !== 'function') return null;
      host.appendChild(el);
      this.#styleEl = el;
    }
    this.#styleEl.textContent = cssText;
    return this.#styleEl;
  }

  #removeStyleSheet() {
    if (this.#adoptedSheet && this.#adoptedTarget && Array.isArray(this.#adoptedTarget.adoptedStyleSheets)) {
      this.#adoptedTarget.adoptedStyleSheets = this.#adoptedTarget.adoptedStyleSheets.filter(s => s !== this.#adoptedSheet);
    }
    this.#adoptedSheet = null;
    this.#adoptedTarget = null;
    if (this.#styleEl) {
      try { this.#styleEl.remove?.(); } catch {}
      this.#styleEl = null;
    }
  }

  #ingestPluginSources(src) {
    if (!src) return;
    if (src instanceof PluginRegistry) {
      for (const [, p] of src.entries()) this.#localPlugins.register(p);
      return;
    }
    const items = Array.isArray(src)
      ? src
      : (src instanceof Map ? [...src.entries()].map(([id, v]) => (typeof v === 'string' ? { id, module: v } : (v?.id ? v : { ...v, id })))
        : (typeof src === 'object' ? Object.entries(src).map(([id, v]) => (typeof v === 'string' ? { id, module: v } : (v?.id ? v : { ...v, id }))) : []));
    for (const item of items) {
      if (!item || typeof item !== 'object') continue;
      const unwrapped = unwrapPlugin(item.plugin ?? item);
      const modSpec = typeof item.module === 'string' ? item.module : (typeof item.webModule === 'string' ? item.webModule : null);
      if (modSpec) {
        if (typeof item.id === 'string' && item.id.length) this.#pluginModuleSpecs.set(item.id, modSpec);
      } else if (unwrapped && typeof unwrapped.id === 'string' && unwrapped.id.length) {
        this.#localPlugins.register(unwrapped);
      }
    }
  }

  async #importPluginModule(pluginId, rawSpec) {
    let spec = rawSpec;
    const base = this.document?.baseURI;
    if (base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(rawSpec)) {
      try { spec = new URL(rawSpec, base).href; } catch { spec = rawSpec; }
    }
    const mod = await import(spec);
    if (this.#disposed) return null;
    const p = unwrapPlugin(mod);
    if (!p || typeof p !== 'object') return null;
    const normalized = p.id ? p : { ...p, id: pluginId };
    this.#localPlugins.register(normalized);
    return normalized;
  }

  async loadConfiguredPlugins({ signal = null } = {}) {
    if (this.#disposed || signal?.aborted || this.config.ssgOffline || this.#pluginModuleSpecs.size === 0) return;
    const tasks = [];
    for (const [id, spec] of this.#pluginModuleSpecs.entries()) {
      if (this.#localPlugins.has(id)) continue;
      let p = this.#pluginLoadPromises.get(id);
      if (!p) {
        p = this.#importPluginModule(id, spec).catch(() => null).finally(() => {
          this.#pluginLoadPromises.delete(id);
        });
        this.#pluginLoadPromises.set(id, p);
      }
      tasks.push(p);
    }
    if (!tasks.length) return;
    const all = Promise.all(tasks);
    if (!signal || typeof signal.addEventListener !== 'function') {
      await all;
      return;
    }
    let onAbort = null;
    try {
      await Promise.race([
        all,
        new Promise((resolve) => {
          if (signal.aborted) { resolve(); return; }
          onAbort = () => resolve();
          signal.addEventListener('abort', onAbort, { once: true });
        }),
      ]);
    } finally {
      if (onAbort) {
        try { signal.removeEventListener('abort', onAbort); } catch {}
      }
    }
  }

  #lookupExternalPlugin(source, pluginId) {
    if (!source) return null;
    if (typeof source.get === 'function') return unwrapPlugin(source.get(pluginId));
    if (Array.isArray(source)) {
      for (const entry of source) {
        const u = unwrapPlugin(entry);
        if (u?.id === pluginId) return u;
      }
      return null;
    }
    if (typeof source === 'object' && Object.prototype.hasOwnProperty.call(source, pluginId)) {
      const u = unwrapPlugin(source[pluginId]);
      return u ? (u.id ? u : { ...u, id: pluginId }) : null;
    }
    return null;
  }

  #resolvePluginSync(pluginId) {
    const local = this.#localPlugins.get(pluginId);
    if (local) return local;
    const fromReg = this.#lookupExternalPlugin(this.pluginRegistry, pluginId);
    if (fromReg) return fromReg;
    const fromGlobalReg = globalPluginRegistry.get(pluginId);
    if (fromGlobalReg) return fromGlobalReg;
    const rawGlobal = globalThis.__LAKEPORT_PLUGINS__;
    if (rawGlobal && rawGlobal !== globalPluginRegistry) {
      const ext = this.#lookupExternalPlugin(rawGlobal, pluginId);
      if (ext) return ext;
    }
    return null;
  }

  async #resolvePlugin(pluginId) {
    const syncHit = this.#resolvePluginSync(pluginId);
    if (syncHit) return syncHit;
    const spec = this.#pluginModuleSpecs.get(pluginId);
    if (!spec) return null;
    let p = this.#pluginLoadPromises.get(pluginId);
    if (!p) {
      p = this.#importPluginModule(pluginId, spec).catch(() => null).finally(() => {
        this.#pluginLoadPromises.delete(pluginId);
      });
      this.#pluginLoadPromises.set(pluginId, p);
    }
    return p;
  }

  #resolveNativeView(viewType) {
    const local = this.#localPlugins.nativeViews.get(viewType);
    if (local) return local;
    if (this.#explicitNativeViews) {
      const exp = typeof this.#explicitNativeViews.get === 'function'
        ? this.#explicitNativeViews.get(viewType)
        : this.#explicitNativeViews[viewType];
      if (exp && typeof exp.mount === 'function') return exp;
    }
    const regView = this.pluginRegistry?.nativeViews?.get?.(viewType);
    if (regView) return regView;
    const globalView = globalNativeViewRegistry.get(viewType);
    if (globalView) return globalView;
    const rawGlobal = globalThis.__LAKEPORT_PLUGINS__;
    if (rawGlobal && rawGlobal !== globalPluginRegistry) {
      const list = Array.isArray(rawGlobal)
        ? rawGlobal
        : (rawGlobal instanceof Map ? [...rawGlobal.values()] : (typeof rawGlobal === 'object' ? Object.values(rawGlobal) : []));
      for (const item of list) {
        const u = unwrapPlugin(item);
        const v = u?.views?.[viewType];
        if (v && typeof v.mount === 'function') return v;
      }
    }
    return null;
  }

  #makeRenderer(container, { staging = false } = {}) {
    const renderer = new DomRenderer(container, {
      document: this.document ?? container.ownerDocument ?? undefined,
      nativeViews: { get: viewType => this.#resolveNativeView(viewType) },
      ssgMode: Boolean(this.config.ssgOffline || this.config.ssgMode),
      staging: Boolean(staging),
      documentKeyPriority: () => (this._managesHistory ? 1 : 0),
      onPress: id => { if(this.renderer===renderer) return this.#safe(() => this.press(id)); },
      onElementEvent: (id, kind, data) => { if(this.renderer===renderer) return this.#safe(() => this.elementEvent(id, kind, data)); },
      onInput: (id, text) => { if(this.renderer === renderer && !this.terminal) return this.#safe(() => this.input(id, text)); },
      onCompositionEnd: () => { if (this.renderer === renderer && !this.terminal && !this.#disposed) this.#flushDeferredHmr(); },
      onDrop: (payload, zone) => { if(this.renderer===renderer) return this.#safe(() => this.drop(payload, zone)); },
    });
    return renderer;
  }

  #flushDeferredHmr() {
    if (!this.#pendingDeferredHmr || this.#disposed || this.terminal) return;
    if (this.renderer?.isComposing?.()) return;
    const pending = this.#pendingDeferredHmr;
    this.#pendingDeferredHmr = null;
    try { pending.options?.onFlushStart?.(); } catch { /* scheduler callback errors never abort flush */ }
    this.hotSwapWasm(pending.wasmSource, pending.options).then(pending.resolve, error => pending.resolve({ ok: false, error }));
  }

  get disposed() {
    return this.#disposed;
  }

  supersedePendingHmr() {
    ++this.#hmrAttempt;
    if (this.#pendingDeferredHmr) {
      const pending = this.#pendingDeferredHmr;
      this.#pendingDeferredHmr = null;
      pending.resolve({ ok: false, superseded: true, error: new Error('superseded deferred HMR candidate') });
    }
  }

  /**
   * Attach a DOM container to a session that has so far run headless (`container: null`) and commit the
   * current Lean view into it as ONE frame. Over pre-rendered SSG markup (`data-lp-ssg-route` on the
   * container) that frame hydrates in place (Doc 145 §4); `preHydrationEdits` are then forwarded into the
   * session as ordinary input events, in document order. Returns `{ hydration, replayed }`.
   */
  attachRenderer(container, { replayEdits = true } = {}) {
    if (this.renderer) throw new Error('renderer already attached');
    if (!container) throw new TypeError('attachRenderer needs a container element');
    if (this.terminal) return { hydration: null, replayed: [] };
    if (!this.document && container.ownerDocument) {
      this.document = container.ownerDocument;
      if (!this.#titleOverridden && typeof this.config.defaultTitle !== 'string' && typeof this.document.title === 'string') {
        this.#defaultTitle = this.document.title;
      }
    }
    this.renderer = this.#makeRenderer(container);
    container.setAttribute?.('data-lp-instance', this.instanceId);
    this.#registeredContainer = container;
    if (activeSessions.has(this)) sessionsByContainer.set(container, this);
    if (typeof this.config.styles === 'string' && this.config.styles.length > 0 && !this.#styleEl && !this.#adoptedSheet) {
      this.setStyleSheet(this.config.styles);
    }
    const { applied, patches } = buildMountCommit(this.mirror);
    let hydration;
    try { hydration = this.renderer.commit(applied, patches); }
    catch (e) { this.#invariant('dom', e); this.#changed(); return { hydration: null, replayed: [] }; }
    this.hydration = hydration ?? null;
    this.#syncTitle();
    const replayed = [];
    if (replayEdits) {
      for (const edit of this.hydration?.preHydrationEdits ?? []) {
        if (this.terminal) break;
        const node = this.mirror.get(edit.id);
        const isInput = node?.type === 'element' && node.props.content.kind === 'input';
        if (!isInput || node.value === edit.value) continue;
        const r = this.#safe(() => this.input(edit.id, edit.value));
        replayed.push({ id: edit.id, class: r?.class ?? 'error' });
      }
    }
    this.hydrationReplayed = replayed;
    this.#changed();
    return { hydration: this.hydration, replayed };
  }

  /* ------------------------------------------------------------------ lifecycle */
  start(checkpoint = null) {
    if (this.session.started) throw new Error('already started');
    const r = this.client.init();
    if (!r.ok) { this.#stop(`init:${r.statusName}`); this.#changed(); return { class: 'initFailed', result: r }; }
    if (checkpoint !== null) this.client.restore(checkpoint, this.hostEpoch.reload);
    this.session.started = true;
    return this.send({ type: 'initialize' });
  }

  dispose(reason = 'host') {
    if(this.#hmrPublishing)return {ok:false,reason:'HMR publication in progress'};
    this.#disposed = true;
    if (this.#pendingDeferredHmr) {
      const pending = this.#pendingDeferredHmr;
      this.#pendingDeferredHmr = null;
      pending.resolve({ ok: false, disposed: true, error: new Error(`session disposed:${reason}`) });
    }
    this.#closeHmrEventSource();
    this.#cancelPendingEffects();
    try { this.hydrationScheduler?.dispose?.(); } catch { /* ignore scheduler dispose errors */ }
    const cleanups = this.#cleanups.splice(0);
    for (const fn of cleanups) {
      try { fn(); } catch { /* ignore cleanup errors */ }
    }
    this.#removeStyleSheet();
    const wasRegistered = activeSessions.delete(this);
    if (sessionsById.get(this.instanceId) === this) sessionsById.delete(this.instanceId);
    if (this.#registeredContainer && sessionsByContainer.get(this.#registeredContainer) === this) {
      sessionsByContainer.delete(this.#registeredContainer);
    }
    if (this.#registeredContainer?.getAttribute?.('data-lp-instance') === this.instanceId) {
      this.#registeredContainer.removeAttribute?.('data-lp-instance');
    }
    this._managesHistory = false;
    if (wasRegistered) syncPrimaryGlobals();
    if (this.#disposedResult) return this.#disposedResult;
    const r = disposeClient(this.client);
    this.#disposedResult = r;
    if (!this.terminal) this.terminal = { reason: `disposed:${reason}` };
    this.renderer?.dispose();
    this.#changed();
    return r;
  }
  #disposedResult = null;

  metrics() {
    return Object.freeze({
      ...this.stats,
      hmrCssSwaps: this.hmrCssSwaps,
      hmrWasmSwaps: this.hmrWasmSwaps,
    });
  }

  attachHmrEventSource(es) {
    this.#closeHmrEventSource();
    this.#hmrEventSource = es;
  }

  #closeHmrEventSource() {
    if (!this.#hmrEventSource) return;
    const es = this.#hmrEventSource;
    this.#hmrEventSource = null;
    try { es.close?.(); } catch { /* ignore close errors */ }
  }

  #cancelPendingEffects() {
    this.#effectGeneration++;
    this.#legacyWebSockets?.dispose();
    this.#legacyWebSockets = null;
    for (const entry of this.#webSockets.values()) {
      entry.closed = true;
      try { entry.ws.close(); } catch { /* already closed */ }
    }
    this.#webSockets.clear();
    for (const t of this.#timers) {
      try { t.cancel(); } catch { /* ignore timer cancel errors */ }
    }
    this.#timers.clear();
    for (const ctrl of this.#httpControllers.values()) {
      ctrl.cancelled = true;
      cancelReader(ctrl.reader);
      try { ctrl.ac?.abort(); } catch { /* ignore abort errors */ }
    }
    this.#httpControllers.clear();
    for (const sub of this.#pluginSubscriptions.values()) {
      sub.cancelled = true;
      try { sub.unsub?.(); } catch { /* ignore plugin unsub errors */ }
    }
    this.#pluginSubscriptions.clear();
    for (const ac of this.#abortControllers) {
      try { ac.abort(); } catch { /* ignore abort errors */ }
    }
    this.#abortControllers.clear();
    this.#inFlightEffects.clear();
    this.#deferredEffectReplies.length = 0;
    this.effects.pending.length = 0;
  }

  /* ------------------------------------------------------------------ user & host actions */
  request(payload) { return { epoch: this.hostEpoch, transportSeq: this.session.nextSeq, payload }; }

  press(serial) {
    return this.elementEvent(serial, 'click', null);
  }

  elementEvent(serial, kind, data) {
    const event = { kind, data };
    const r = this.send({ type: 'elementCapture', serial, capturedGen: this.session.generation, event });
    return r;
  }

  input(serial, text) {
    const str = String(text ?? '');
    try { this.client.canonicalObserveInput(serial,this.session.generation,str); }
    catch(e) { return this.#invariant('inputObservation',e); }
    const r = this.send({ type: 'capture', serial, capturedGen: this.session.generation, kind: 'input', compSeq: 0,
      text: str, origin: 'captured' });
    return r;
  }

  setInput(serial, text) {
    return this.input(serial, text);
  }

  drop(dragPayloadId, dropZoneId) {
    this.stats.drops++;
    const id = this.config.dragDrop?.messageId ?? DRAG_DROP_ID;
    const r = this.send({ type: 'named', messageId: id, bytes: this.messages.encodeDragDrop(dragPayloadId, dropZoneId) });
    return r;
  }

  dropOn(sourceId, targetId) {
    return this.drop(sourceId, targetId);
  }

  navigate(url) {
    const id = this.config.router?.navigateId ?? NAVIGATE_ID;
    const path = String(url ?? '/');
    if (!this.splitStartup || this.splitStartup.isDeferredLoaded?.()) {
      this.client.activateDeferred?.(1);
    }
    const r = this.send({ type: 'named', messageId: id, bytes: this.messages.encodeNavigate(path) });
    return r;
  }

  async ensureRouteReady(url) {
    const path = String(url ?? '/');
    if (this.splitStartup?.loadingMode === 'progressive-deferred' &&
        this.splitStartup.routeRequiresDeferred?.(path) &&
        !this.splitStartup.isDeferredLoaded?.()) {
      if (this.hydrationScheduler) {
        await this.hydrationScheduler.ensureDeferredLoaded(`route:${path}`);
      } else {
        await this.splitStartup.loadDeferredChunk({ reason: `route:${path}` });
      }
    }
    if (!this.splitStartup || this.splitStartup.isDeferredLoaded?.()) {
      this.client.activateDeferred?.(1);
    }
  }

  async navigateAsync(url) {
    const path = String(url ?? '/');
    await this.ensureRouteReady(path);
    if (this.terminal || this.#disposed) return { class: 'terminal', terminal: this.terminal };
    return this.navigate(path);
  }

  back() {
    const id = this.config.router?.backId ?? BACK_ID;
    const r = this.send({ type: 'named', messageId: id, bytes: this.messages.encodeBack() });
    return r;
  }

  #resolveRouterOwner() {
    const routers = [...this.mirror.routerNodes.values()];
    if (routers.length > 1) {
      throw new Error(`ambiguous competing router owners (${routers.length} active router nodes)`);
    }
    return routers[0] ?? null;
  }

  #lookupRouteTitle(url) {
    const map = this.config?.routeTitles;
    if (!map || typeof map !== 'object' || typeof url !== 'string') return null;
    const base = url.split(/[?#]/, 1)[0] || '/';
    const norm = base.length > 1 ? base.replace(/\/+$/, '') : base;
    const hit = map[norm] ?? map[base];
    return typeof hit === 'string' ? hit : null;
  }

  #syncTitle() {
    if (this.#stagingCommands || !this.document || typeof this.document.title !== 'string') return;
    const router = this.#resolveRouterOwner();
    const routeTitle = router ? this.#lookupRouteTitle(router.url) : null;
    if (router && typeof router.title === 'string') {
      this.document.title = router.title;
      this.#titleOverridden = true;
    } else if (routeTitle !== null) {
      this.document.title = routeTitle;
      this.#titleOverridden = true;
    } else if (this.#titleOverridden) {
      this.document.title = this.#defaultTitle;
      this.#titleOverridden = false;
    }
  }

  currentUrl() {
    return this.mirror.routerNodes.values().next().value?.url ?? null;
  }

  currentTitle() {
    const r = this.mirror.routerNodes.values().next().value;
    if (!r) return null;
    if (typeof r.title === 'string') return r.title;
    return this.#lookupRouteTitle(r.url);
  }

  canGoBack() {
    return this.mirror.routerNodes.values().next().value?.canGoBack ?? false;
  }

  focus(domId) {
    return this.renderer?.focus(domId) ?? false;
  }

  blur(domId) {
    return this.renderer?.blur(domId) ?? false;
  }

  named(messageId, bytes) {
    const buf = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    const r = this.send({ type: 'named', messageId, bytes: buf });
    return r;
  }

  sendNamed(id, payload) {
    return this.named(id, payload);
  }

  #safe(fn) {
    try { return fn(); } catch (e) { this.#stop(`host:${e?.message ?? e}`); this.#changed(); return null; }
  }

  /* ------------------------------------------------------------------ Persistent-Session HMR */
  hotSwapCss(href) {
    const doc = this.document ?? globalThis.document;
    const shadowRoot = this.#shadowRootOfContainer();
    const safeQuery = (root, sel) => {
      try { return root?.querySelector?.(sel) ?? null; } catch { return null; }
    };
    const safeQueryAll = (root, sel) => {
      try { return root?.querySelectorAll?.(sel) ?? null; } catch { return null; }
    };
    let link = safeQuery(shadowRoot, 'link[rel="stylesheet"][data-lakeport-css], link[data-lakeport-css]');
    const links = safeQueryAll(doc, 'link[rel="stylesheet"]')
      ?? doc?.getElementsByTagName?.('link')
      ?? doc?.head?.children
      ?? [];
    if (!link) {
      for (const el of links) {
        if (el.getAttribute?.('data-lakeport-css-instance') === this.instanceId) { link = el; break; }
      }
    }
    if (!link) {
      link = safeQuery(doc, 'link[rel="stylesheet"][data-lakeport-css], link[data-lakeport-css]');
    }
    if (!link) {
      for (const el of links) {
        const rel = el.getAttribute?.('rel') ?? el.rel ?? '';
        const h = el.getAttribute?.('href') ?? el.href ?? '';
        const hasAttr = el.hasAttribute?.('data-lakeport-css') ?? false;
        if (hasAttr || (rel === 'stylesheet' && h.includes('bundle.css'))) { link = el; break; }
      }
      if (!link) {
        for (const el of links) {
          if ((el.getAttribute?.('rel') ?? el.rel) === 'stylesheet') { link = el; break; }
        }
      }
    }
    const rawHref = href || link?.getAttribute?.('href') || link?.href || './bundle.css';
    const nextHref = rawHref.includes('?') ? rawHref : `${rawHref}?v=${Date.now()}`;
    if (link) {
      link.setAttribute?.('data-lakeport-css', '');
      if (typeof link.setAttribute === 'function') link.setAttribute('href', nextHref);
      else link.href = nextHref;
    }
    this.hmrCssSwaps++;
    this.stats.hmrCssSwaps = this.hmrCssSwaps;
    this.#changed();
    return { ok: true, href: nextHref, swaps: this.hmrCssSwaps };
  }

  async #resolveWasmFactory(wasmSource) {
    if (typeof wasmSource === 'function') return wasmSource;
    if (typeof wasmSource === 'string' && wasmSource.length > 0) {
      let spec = wasmSource;
      const base = this.document?.baseURI;
      if (base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(wasmSource)) {
        try { spec = new URL(wasmSource, base).href; } catch { spec = wasmSource; }
      }
      const mod = await import(spec);
      const fn = mod?.default ?? mod?.createLakeportRuntime ?? mod;
      if (typeof fn !== 'function') throw new Error('Wasm module did not export a factory function');
      return fn;
    }
    throw new TypeError('hotSwapWasm expects a URL string or factory function');
  }

  async #instantiateClient(factory) {
    const raw = await factory({ print: () => {}, printErr: () => {} });
    if (raw && typeof raw.dispatch === 'function' && typeof raw.init === 'function' &&
      typeof raw.dispose === 'function' && !raw._lp_dispatch && !raw.lp_dispatch) {
      return raw;
    }
    return attachRuntime(raw);
  }

  #createCandidateSession(candidateClient) {
    const c = new LakeportSession({
      client: candidateClient,
      container: null,
      document: this.document,
      config: this.config,
      pluginRegistry: this.pluginRegistry,
      plugins: this.#localPlugins,
      schedule: this.schedule,
      maxPlumbing: this.maxPlumbing,
    });
    c.#stagingCommands = true;
    return c;
  }

  async hotSwapWasm(wasmSource, options = {}) {
    if (this.#disposed || this.terminal || this.#hmrPublishing) {
      return {
        ok: false,
        ...(this.#disposed ? { disposed: true } : {}),
        ...(this.terminal ? { terminal: true } : {}),
        error: new Error('session disposed, terminal, or publishing HMR'),
      };
    }
    const deferOnComposition = Boolean(options?.deferOnComposition);
    const reconcileEffects = options?.reconcileEffects === 'cancel-and-rebind' || options?.reconcileEffects === true;
    const migrateDrafts = Boolean(options?.migrateDrafts);
    if (deferOnComposition && this.renderer?.isComposing?.()) {
      ++this.#hmrAttempt;
      return new Promise(resolve => {
        if (this.#pendingDeferredHmr) {
          this.#pendingDeferredHmr.resolve({ ok: false, superseded: true, error: new Error('superseded deferred HMR candidate') });
        }
        this.#pendingDeferredHmr = { wasmSource, options, resolve };
        try { options?.onDeferred?.(); } catch { /* scheduler callback errors never abort deferral */ }
      });
    }
    const attempt = ++this.#hmrAttempt;
    let factory;
    let candidateClient;
    try {
      factory = await this.#resolveWasmFactory(wasmSource);
      candidateClient = await this.#instantiateClient(factory);
    } catch (error) {
      if (this.#disposed || this.terminal) {
        return {
          ok: false,
          ...(this.#disposed ? { disposed: true } : {}),
          ...(this.terminal ? { terminal: true } : {}),
          error,
        };
      }
      if (attempt !== this.#hmrAttempt) return { ok: false, superseded: true, error };
      return { ok: false, error };
    }

    if (this.#disposed || this.terminal) {
      try { disposeClient(candidateClient); } catch { /* ignore */ }
      return {
        ok: false,
        ...(this.#disposed ? { disposed: true } : {}),
        ...(this.terminal ? { terminal: true } : {}),
        error: new Error('session disposed or terminal during HMR'),
      };
    }
    if (attempt !== this.#hmrAttempt) {
      try { disposeClient(candidateClient); } catch { /* ignore */ }
      return { ok: false, superseded: true, error: new Error('superseded HMR candidate') };
    }

    const candidate = this.#createCandidateSession(candidateClient);
    const reload = this.hostEpoch.reload + 1;
    if (!Number.isSafeInteger(reload) || reload > 0xffffffff) {
      disposeClient(candidateClient);
      return {ok:false,error:new Error('HMR epoch exhausted')};
    }
    candidate.hostEpoch = Object.freeze({...this.hostEpoch, reload});
    let initRes, cut;
    let draftSnapshot = null;
    try {
      if (this.#disposed || this.terminal) {
        try { disposeClient(candidateClient); } catch { /* ignore */ }
        return {
          ok: false,
          ...(this.#disposed ? { disposed: true } : {}),
          ...(this.terminal ? { terminal: true } : {}),
          error: new Error('session disposed or terminal during HMR'),
        };
      }
      if (attempt !== this.#hmrAttempt) {
        try { disposeClient(candidateClient); } catch { /* ignore */ }
        return { ok: false, superseded: true, error: new Error('superseded HMR candidate') };
      }
      if (deferOnComposition && this.renderer?.isComposing?.()) {
        try { disposeClient(candidateClient); } catch {}
        return new Promise(resolve => {
          if (this.#pendingDeferredHmr) {
            this.#pendingDeferredHmr.resolve({ ok: false, superseded: true, error: new Error('superseded deferred HMR candidate') });
          }
          this.#pendingDeferredHmr = { wasmSource, options, resolve };
          try { options?.onDeferred?.(); } catch { /* scheduler callback errors never abort deferral */ }
        });
      }
      // Checkpoint at the synchronous cut after compilation/instantiation. No
      // event or host effect is replayed; only app-decoded domain data moves.
      if (!reconcileEffects && (this.#inFlightEffects.size || this.#httpControllers.size || this.#pluginSubscriptions.size ||
          this.#webSockets.size || this.effects.pending.length || this.#deferredEffectReplies.length))
        throw new Error('HMR requires quiescent effects; reconcile pending operations before replacement');
      if (this.renderer?.hasUnmigratedInputState()) {
        if (!migrateDrafts) {
          throw new Error('HMR input state needs a supported handoff; finish the active composition or input first');
        }
        draftSnapshot = this.renderer.captureUnmigratedDrafts();
        if (!draftSnapshot.ok) {
          throw new Error(`HMR input state needs a supported handoff; ${draftSnapshot.reason}`);
        }
      } else if (migrateDrafts && this.renderer) {
        draftSnapshot = this.renderer.captureUnmigratedDrafts();
      }
      const checkpoint = this.client.checkpoint();
      cut={client:this.client,token:this.client.callToken(),nextSeq:this.session.nextSeq,epoch:this.hostEpoch,renderer:this.renderer};
      initRes = candidate.start(checkpoint);
    } catch (error) {
      try { disposeClient(candidateClient); } catch { /* ignore */ }
      return { ok: false, error };
    }
    if (initRes.class !== 'installed' || candidate.terminal) {
      try { disposeClient(candidateClient); } catch { /* ignore */ }
      return { ok: false, error: initRes.result?.error ?? new Error(candidate.terminal?.reason ?? initRes.class) };
    }

    const previousRenderer=cut.renderer;
    const container=previousRenderer?.container;
    let stagedRenderer=null;
    let resolvedDrafts=null;
    let stagedAllowedDraftIds=null;
    const prevInputStillAtCut=()=>draftSnapshot
      ? Boolean(previousRenderer?.matchesDraftSnapshot(draftSnapshot))
      : !previousRenderer?.hasUnmigratedInputState();
    const stillAtCut=()=>!this.#disposed&&!this.terminal&&attempt===this.#hmrAttempt&&
      this.client===cut.client&&this.client.callToken()===cut.token&&this.session.nextSeq===cut.nextSeq&&this.hostEpoch===cut.epoch&&
      this.renderer===previousRenderer&&prevInputStillAtCut()&&!stagedRenderer?.hasUnexpectedUnmigratedInputState(stagedAllowedDraftIds);
    try {
      if(container){
        const staging=this.document.createElement(container.localName??'div');
        stagedRenderer=this.#makeRenderer(staging, { staging: true });
        stagedRenderer.commit(buildMountCommit(candidate.mirror).applied);
      }
      if (draftSnapshot && draftSnapshot.entries.length > 0) {
        if (!stagedRenderer) {
          throw new Error('HMR draft handoff requires an attached DOM container');
        }
        const resolution = stagedRenderer.resolveDraftTargets(draftSnapshot);
        if (!resolution.ok) {
          throw new Error(`HMR input state handoff refused: ${resolution.reason}`);
        }
        resolvedDrafts = resolution.resolved;
        candidate.renderer = stagedRenderer;
        try {
          for (const { entry, targetId } of resolvedDrafts) {
            if (entry.draftKind === 'checkable') {
              const targetNode = stagedRenderer.node(targetId);
              if (!targetNode?.el) throw new Error('HMR draft target disappeared during staging');
              targetNode.el.checked = entry.checked;
            }
          }
          for (const { entry, targetId } of resolvedDrafts) {
            const targetNode = stagedRenderer.node(targetId);
            if (!targetNode?.el) throw new Error('HMR draft target disappeared during staging');
            if (entry.draftKind === 'text') {
              targetNode.el.value = entry.rawValue;
              const r = candidate.input(targetId, entry.rawValue);
              if (!r || (r.class !== 'installed' && r.class !== 'refused') || candidate.terminal) {
                throw new Error('HMR candidate rejected migrated text draft');
              }
              const afterNode = stagedRenderer.node(targetId);
              if (!afterNode?.el || String(afterNode.el.value ?? '') !== entry.rawValue) {
                throw new Error('HMR candidate altered or dropped half-typed draft text');
              }
            } else if (entry.draftKind === 'checkable') {
              const shouldDispatchChange = targetNode.props?.events?.includes('change') &&
                (entry.signature.inputType !== 'radio' || entry.checked);
              if (shouldDispatchChange) {
                const r = candidate.elementEvent(targetId, 'change', String(entry.checked));
                if (!r || candidate.terminal) {
                  throw new Error('HMR candidate rejected migrated checkable draft');
                }
              }
              const afterNode = stagedRenderer.node(targetId);
              if (!afterNode?.el || Boolean(afterNode.el.checked) !== entry.checked) {
                throw new Error('HMR candidate rejected migrated checkable state');
              }
            } else if (entry.draftKind === 'select') {
              stagedRenderer.applySelectDraft(targetId, entry);
              if (targetNode.props?.events?.includes('change')) {
                const r = candidate.elementEvent(targetId, 'change', String(targetNode.el.value ?? ''));
                if (!r || candidate.terminal) {
                  throw new Error('HMR candidate rejected migrated select draft');
                }
              }
              if (!stagedRenderer.verifySelectDraft(targetId, entry)) {
                throw new Error('HMR candidate rejected migrated select state');
              }
            }
          }
        } finally {
          candidate.renderer = null;
        }
        stagedAllowedDraftIds = new Set(resolvedDrafts.map(d => d.targetId));
      }
      if(!reconcileEffects && candidate.#stagedCommands.length)
        throw new Error('HMR candidate effects require explicit reconciliation');
      // Trusted mount callbacks may reenter the live session. A candidate whose
      // checkpoint cut changed is discarded instead of overwriting newer state.
      if(!stillAtCut())throw new Error('HMR checkpoint cut changed during candidate staging');
    } catch (error) {
      try { stagedRenderer?.dispose(); } catch {}
      try { disposeClient(candidateClient); } catch {}
      return {
        ok: false,
        ...(attempt !== this.#hmrAttempt ? { superseded: true } : {}),
        ...(this.#disposed ? { disposed: true } : {}),
        ...(this.terminal ? { terminal: true } : {}),
        error,
      };
    }
    const interactiveState = previousRenderer?.captureInteractiveState?.() ?? null;
    const oldNodes=container?Array.from(container.childNodes):[];
    this.#hmrPublishing=true;
    try {
      if(stagedRenderer){
        const roots=Array.from(stagedRenderer.container.childNodes);
        stagedRenderer.rebindContainer(container);
        container.replaceChildren(...roots);
      }
      if(!stillAtCut())throw new Error('HMR checkpoint or input state changed during DOM publication');
    } catch(error){
      // The active client/mirror/renderer have not changed. DOM primitives are
      // trusted; restore the original children before retiring private widgets.
      try { container?.replaceChildren(...oldNodes); } catch {}
      try { stagedRenderer?.dispose(); } catch {}
      try { disposeClient(candidateClient); } catch {}
      this.#hmrPublishing=false;
      return {
        ok: false,
        ...(attempt !== this.#hmrAttempt ? { superseded: true } : {}),
        ...(this.#disposed ? { disposed: true } : {}),
        ...(this.terminal ? { terminal: true } : {}),
        error,
      };
    }
    // All fallible native mounts/DOM construction passed. Cancel superseded-generation
    // timers/HTTP/WebSockets/plugin subscriptions at this publication cut, adopt the
    // new generation, restore interactive UI state, and rebind candidate init commands.
    this.#cancelPendingEffects();
    const prevClient=this.client;
    this.client=candidateClient;
    this.wire=W.createWireCodec(candidateClient.codec);
    this.messages=createMessages(candidateClient.codec);
    this.hostEpoch=candidate.hostEpoch;
    this.session={...candidate.session};
    this.terminal=null;this.lastRefusal=null;
    this.renderer=stagedRenderer;
    this.mirror=candidate.mirror;
    try { previousRenderer?.dispose(); } catch {}
    try { disposeClient(prevClient); } catch {}
    this.#hmrPublishing=false;
    try { this.renderer?.restoreDraftSelections?.(resolvedDrafts); } catch {}
    try { this.renderer?.restoreInteractiveState?.(interactiveState); } catch {}
    this.hmrWasmSwaps++;
    this.stats.hmrWasmSwaps = this.hmrWasmSwaps;
    try { this.renderer?.container?.removeAttribute?.('data-lakeport-hmr-notice'); } catch {}
    if (reconcileEffects && candidate.#stagedCommands.length) {
      for (const cmd of candidate.#stagedCommands) {
        if (this.terminal || this.#disposed) break;
        this.#queueCommand(cmd);
      }
    }
    this.#syncTitle();
    this.#changed();
    return { ok: true, state: 'retained', migration: 'application-decoder' };
  }

  /* ------------------------------------------------------------------ command & typed host effects */
  #queueCommand(bytes) {
    this.stats.commands++;
    if (this.#stagingCommands) {
      this.#stagedCommands.push(bytes.slice());
      return;
    }

    const navCmd = this.messages.decodeNavCmd(bytes);
    if (navCmd) {
      this.#scheduleTask(() => {
        if (this.terminal || this.#disposed) return;
        if (navCmd.kind === 'back') {
          this.#safe(() => this.back());
        } else if (this.splitStartup?.loadingMode === 'progressive-deferred' &&
            this.splitStartup.routeRequiresDeferred?.(navCmd.url) &&
            !this.splitStartup.isDeferredLoaded?.()) {
          this.navigateAsync(navCmd.url).catch(e => {
            this.#stop(`deferred:${e?.message ?? e}`);
            this.#changed();
          });
        } else {
          this.#safe(() => this.navigate(navCmd.url));
        }
      }, 0);
      return;
    }

    const eff = this.messages.decodeEffectRequest(bytes);
    if (eff) {
      this.stats.effectRequests++;
      this.#dispatchHostEffect(eff);
      return;
    }

    if (!this.config.commandAck) return;
    this.effects.pending.push(bytes);
    this.#scheduleEffects();
  }

  #scheduleTask(fn, ms = 0) {
    let cancelled = false;
    let handle = null;
    const entry = {
      cancel() {
        cancelled = true;
        if (handle !== null) clearTimeout(handle);
      },
    };
    this.#timers.add(entry);
    const run = () => {
      this.#timers.delete(entry);
      if (cancelled || this.#disposed || this.terminal) return;
      fn();
    };
    if (ms === 0 && !this.#customSchedule) {
      queueMicrotask(run);
    } else if (this.#customSchedule) {
      this.schedule(run, ms);
    } else {
      handle = setTimeout(run, ms);
    }
    return entry;
  }

  #kvRead(key) {
    const custom = this.config.kvStore;
    if (custom) {
      if (typeof custom.getItem === 'function') return custom.getItem(key);
      if (typeof custom.get === 'function') return custom.has?.(key) === false ? null : (custom.get(key) ?? null);
      if (typeof custom === 'object') return Object.prototype.hasOwnProperty.call(custom, key) ? custom[key] : null;
    }
    const storage = globalThis.localStorage;
    if (!storage || typeof storage.getItem !== 'function') throw Object.assign(new Error('Storage unavailable'), { name: 'NotSupportedError' });
    return storage.getItem(key);
  }

  #kvWrite(key, value) {
    const custom = this.config.kvStore;
    if (custom) {
      if (typeof custom.setItem === 'function') { custom.setItem(key, value); return; }
      if (typeof custom.set === 'function') { custom.set(key, value); return; }
      if (typeof custom === 'object') { custom[key] = value; return; }
    }
    const storage = globalThis.localStorage;
    if (!storage || typeof storage.setItem !== 'function') throw Object.assign(new Error('Storage unavailable'), { name: 'NotSupportedError' });
    return storage.setItem(key, value);
  }

  #kvRemove(key) {
    const custom = this.config.kvStore;
    if (custom) {
      if (typeof custom.removeItem === 'function') { custom.removeItem(key); return; }
      if (typeof custom.delete === 'function') { custom.delete(key); return; }
      if (typeof custom === 'object') { delete custom[key]; return; }
    }
    const storage = globalThis.localStorage;
    if (!storage || typeof storage.removeItem !== 'function') throw Object.assign(new Error('Storage unavailable'), { name: 'NotSupportedError' });
    return storage.removeItem(key);
  }

  #deliverEffectResponse(respTag, reqId, statusOrFound, payload = '') {
    if (this.#disposed || this.terminal) return;
    if (this.busy || this.#stagingCommands) {
      this.#deferredEffectReplies.push({ respTag, reqId, statusOrFound, payload });
      return;
    }
    this.#safe(() => {
      const bytes = this.messages.encodeEffectResponse(respTag, reqId, statusOrFound, payload);
      const r = this.sendNamed(EFFECT_RESPONSE_ID, bytes);
      if (r.class === 'installed') this.stats.effectResponses++;
      else throw new Error('Terminal effect result admission failed');
    });
  }

  #flushDeferredEffectReplies() {
    while (!this.busy && !this.#stagingCommands && !this.terminal && !this.#disposed && this.#deferredEffectReplies.length > 0) {
      const next = this.#deferredEffectReplies.shift();
      this.#deliverEffectResponse(next.respTag, next.reqId, next.statusOrFound, next.payload);
    }
    this.#legacyWebSockets?.drain();
  }

  #dispatchHostEffect(eff) {
    const { opTag, reqId, arg1, arg2 } = eff;
    const generation = this.#effectGeneration;
    this.#inFlightEffects.add(reqId);
    const done = () => {
      if (generation === this.#effectGeneration) this.#inFlightEffects.delete(reqId);
    };

    switch (opTag) {
      case EFFECT_OP.WS_CONNECT:
      case EFFECT_OP.WS_SEND:
      case EFFECT_OP.WS_SEND_BYTES:
      case EFFECT_OP.WS_CLOSE: {
        done();
        if (opTag === EFFECT_OP.WS_CONNECT && (this.config.ssgOffline ||
          (!this.config.wsFactory && typeof globalThis.WebSocket !== 'function'))) {
          this.#deliverEffectResponse(EFFECT_RESP.WS_CLOSED, Number(reqId), 1001, 'ssg_offline');
          return;
        }
        if (!this.#legacyWebSockets) this.#legacyWebSockets = new LegacyWebSockets({
          encodeEffectResponse: (...args) => this.messages.encodeEffectResponse(...args),
          entries: this.#webSockets,
          createSocket: (url, protocol) => this.config.wsFactory
            ? this.config.wsFactory(url, protocol)
            : (protocol ? new globalThis.WebSocket(url, protocol) : new globalThis.WebSocket(url)),
          encodeBinary: bytesToBase64,
          decodeBinary: base64ToBytes,
          baseUrl: () => globalThis.location?.href,
          canDeliver: () => !this.#stagingCommands,
          isActive: () => !this.#disposed && !this.terminal && generation === this.#effectGeneration,
          emit: (tag, id, code, payload) => this.#deliverEffectResponse(tag, id, code, payload),
          fatal: error => { this.#stop(`websocket:${error.message}`); this.#changed(); },
        });
        this.#legacyWebSockets.execute(opTag, reqId, arg1, arg2);
        return;
      }

      case EFFECT_OP.HTTP_GET:
      case EFFECT_OP.HTTP_POST: {
        if (this.config.ssgOffline) { done(); return; }
        const fetchFn = this.config.fetchImpl ?? globalThis.fetch;
        const ac = typeof AbortController !== 'undefined' ? new AbortController() : null;
        if (ac) this.#abortControllers.add(ac);
        const reqKey = BigInt(reqId);
        const ctrl = { ac, reader: null, cancelled: false, done };
        this.#httpControllers.set(reqKey, ctrl);
        (async () => {
          try {
            if (typeof fetchFn !== 'function') throw new Error('fetch is not available');
            const init = opTag === EFFECT_OP.HTTP_POST
              ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: arg2 }
              : { method: 'GET' };
            if (ac) init.signal = ac.signal;
            const res = await fetchFn(arg1, init);
            const body = await res.text();
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(EFFECT_RESP.HTTP_RESULT, reqId, res.status >>> 0, body);
          } catch (err) {
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(EFFECT_RESP.HTTP_RESULT, reqId, 0, String(err?.message ?? err));
          } finally {
            if (this.#httpControllers.get(reqKey) === ctrl) this.#httpControllers.delete(reqKey);
            if (ac) this.#abortControllers.delete(ac);
            done();
          }
        })();
        return;
      }

      case EFFECT_OP.HTTP_REQUEST: {
        if (this.config.ssgOffline) { done(); return; }
        const fetchFn = this.config.fetchImpl ?? globalThis.fetch;
        const [rawMethod, url] = unpackPair(arg1);
        const [hsStr, body] = unpackPair(arg2);
        const method = String(rawMethod || 'GET').toUpperCase();
        const reqHeaders = buildFetchHeaders(decodeHeaders(hsStr));
        const ac = typeof AbortController !== 'undefined' ? new AbortController() : null;
        if (ac) this.#abortControllers.add(ac);
        const reqKey = BigInt(reqId);
        const ctrl = { ac, reader: null, cancelled: false, done };
        this.#httpControllers.set(reqKey, ctrl);
        (async () => {
          try {
            if (typeof fetchFn !== 'function') throw new Error('fetch is not available');
            const init = {
              method,
              headers: reqHeaders,
              body: (method === 'GET' || method === 'HEAD') ? undefined : (body.length > 0 ? body : undefined),
            };
            if (ac) init.signal = ac.signal;
            const res = await fetchFn(url, init);
            const respText = await res.text();
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            const respHeaders = extractResponseHeaders(res.headers);
            done();
            this.#deliverEffectResponse(
              EFFECT_RESP.HTTP_RESPONSE,
              reqId,
              res.status >>> 0,
              packPair(encodeHeaders(respHeaders), respText),
            );
          } catch (err) {
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(
              EFFECT_RESP.HTTP_RESPONSE,
              reqId,
              0,
              packPair('', String(err?.message ?? err)),
            );
          } finally {
            if (this.#httpControllers.get(reqKey) === ctrl) this.#httpControllers.delete(reqKey);
            if (ac) this.#abortControllers.delete(ac);
            done();
          }
        })();
        return;
      }

      case EFFECT_OP.HTTP_STREAM: {
        if (this.config.ssgOffline) { done(); return; }
        const fetchFn = this.config.fetchImpl ?? globalThis.fetch;
        const [rawMethod, url] = unpackPair(arg1);
        const [hsStr, body] = unpackPair(arg2);
        const method = String(rawMethod || 'GET').toUpperCase();
        const reqHeaders = buildFetchHeaders(decodeHeaders(hsStr));
        const ac = typeof AbortController !== 'undefined' ? new AbortController() : null;
        if (ac) this.#abortControllers.add(ac);
        const reqKey = BigInt(reqId);
        const ctrl = { ac, reader: null, cancelled: false, done };
        this.#httpControllers.set(reqKey, ctrl);
        (async () => {
          let respStatus = 0;
          try {
            if (typeof fetchFn !== 'function') throw new Error('fetch is not available');
            const init = {
              method,
              headers: reqHeaders,
              body: (method === 'GET' || method === 'HEAD') ? undefined : (body.length > 0 ? body : undefined),
            };
            if (ac) init.signal = ac.signal;
            const res = await fetchFn(url, init);
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            respStatus = res.status >>> 0;
            const respHeaders = extractResponseHeaders(res.headers);
            const isSse = findHeader(respHeaders, 'content-type').toLowerCase().includes('text/event-stream');
            let seq = 0;
            let sseBuf = '';
            let pendingCr = false;
            const decoder = new TextDecoder('utf-8');

            const emitDecoded = (text, isFinal) => {
              if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
              if (isSse) {
                let s = text;
                if (pendingCr) {
                  pendingCr = false;
                  s = s.startsWith('\n') ? ('\n' + s.slice(1)) : ('\n' + s);
                }
                if (!isFinal && s.endsWith('\r')) {
                  pendingCr = true;
                  s = s.slice(0, -1);
                }
                if (s) sseBuf += s.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
                let sepIdx;
                while ((sepIdx = sseBuf.indexOf('\n\n')) !== -1) {
                  const block = sseBuf.slice(0, sepIdx);
                  sseBuf = sseBuf.slice(sepIdx + 2);
                  if (block.length > 0) {
                    this.#deliverEffectResponse(EFFECT_RESP.HTTP_STREAM_CHUNK, reqId, seq++, block);
                  }
                }
                if (isFinal && sseBuf.length > 0) {
                  const tail = sseBuf.replace(/\n+$/, '');
                  sseBuf = '';
                  if (tail.length > 0) {
                    this.#deliverEffectResponse(EFFECT_RESP.HTTP_STREAM_CHUNK, reqId, seq++, tail);
                  }
                }
              } else if (text.length > 0) {
                this.#deliverEffectResponse(EFFECT_RESP.HTTP_STREAM_CHUNK, reqId, seq++, text);
              }
            };

            if (res.body && typeof res.body.getReader === 'function') {
              const reader = res.body.getReader();
              ctrl.reader = reader;
              for (;;) {
                const { done: eof, value } = await reader.read();
                if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
                if (eof) break;
                if (value !== undefined && value !== null) {
                  const chunkText = typeof value === 'string'
                    ? value
                    : decoder.decode(value, { stream: true });
                  emitDecoded(chunkText, false);
                }
              }
              emitDecoded(decoder.decode(), true);
            } else if (res.body && typeof res.body[Symbol.asyncIterator] === 'function') {
              for await (const value of res.body) {
                if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
                if (value !== undefined && value !== null) {
                  const chunkText = typeof value === 'string'
                    ? value
                    : decoder.decode(value, { stream: true });
                  emitDecoded(chunkText, false);
                }
              }
              emitDecoded(decoder.decode(), true);
            } else if (typeof res.text === 'function') {
              const fullText = await res.text();
              if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
              emitDecoded(fullText, true);
            }

            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(EFFECT_RESP.HTTP_STREAM_END, reqId, respStatus, '');
          } catch (err) {
            if (ctrl.cancelled || ac?.signal?.aborted || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(EFFECT_RESP.HTTP_STREAM_END, reqId, respStatus, String(err?.message ?? err));
          } finally {
            if (this.#httpControllers.get(reqKey) === ctrl) this.#httpControllers.delete(reqKey);
            if (ac) this.#abortControllers.delete(ac);
            done();
          }
        })();
        return;
      }

      case EFFECT_OP.HTTP_CANCEL: {
        if (this.config.ssgOffline) { done(); return; }
        done();
        const targetKey = BigInt(arg1);
        const target = this.#httpControllers.get(targetKey);
        if (target) {
          target.cancelled = true;
          this.#httpControllers.delete(targetKey);
          cancelReader(target.reader);
          try { target.ac?.abort(); } catch { /* ignore */ }
          if (target.ac) this.#abortControllers.delete(target.ac);
          try { target.done?.(); } catch { /* ignore */ }
        }
        this.#deliverEffectResponse(EFFECT_RESP.HTTP_CANCELLED, reqId, targetKey, '');
        return;
      }

      case EFFECT_OP.PLUGIN_INVOKE: {
        if (this.config.ssgOffline) { done(); return; }
        const [pluginId, method] = unpackPair(arg1);
        const retired = () => generation !== this.#effectGeneration || this.#disposed || this.terminal;
        (async () => {
          try {
            const plugin = await this.#resolvePlugin(pluginId);
            if (retired()) return;
            if (!plugin) {
              done();
              this.#deliverEffectResponse(
                EFFECT_RESP.PLUGIN_ERROR,
                reqId,
                PLUGIN_ERROR_CODE.UNSUPPORTED_PLATFORM,
                `UNSUPPORTED_PLATFORM: ${pluginId}`,
              );
              return;
            }
            const fn = plugin.methods?.[method];
            if (typeof fn !== 'function') {
              done();
              this.#deliverEffectResponse(
                EFFECT_RESP.PLUGIN_ERROR,
                reqId,
                PLUGIN_ERROR_CODE.NOT_IMPLEMENTED,
                `NOT_IMPLEMENTED: ${pluginId}.${method}`,
              );
              return;
            }
            const res = await fn.call(plugin.methods, arg2);
            if (retired()) return;
            done();
            this.#deliverEffectResponse(EFFECT_RESP.PLUGIN_RESULT, reqId, 0, String(res ?? ''));
          } catch (err) {
            if (retired()) return;
            done();
            this.#deliverEffectResponse(
              EFFECT_RESP.PLUGIN_ERROR,
              reqId,
              normalizePluginErrorCode(err?.code),
              String(err?.message ?? err),
            );
          } finally {
            done();
          }
        })();
        return;
      }

      case EFFECT_OP.PLUGIN_SUBSCRIBE: {
        if (this.config.ssgOffline) { done(); return; }
        const [pluginId, event] = unpackPair(arg1);
        const subKey = BigInt(reqId);
        const subEntry = { cancelled: false, seq: 0, unsub: null };
        this.#pluginSubscriptions.set(subKey, subEntry);
        (async () => {
          try {
            const plugin = await this.#resolvePlugin(pluginId);
            if (subEntry.cancelled || this.#disposed || this.terminal) return;
            if (!plugin) {
              this.#pluginSubscriptions.delete(subKey);
              done();
              this.#deliverEffectResponse(
                EFFECT_RESP.PLUGIN_ERROR,
                reqId,
                PLUGIN_ERROR_CODE.UNSUPPORTED_PLATFORM,
                `UNSUPPORTED_PLATFORM: ${pluginId}`,
              );
              return;
            }
            const streamFn = plugin.streams?.[event];
            if (typeof streamFn !== 'function') {
              this.#pluginSubscriptions.delete(subKey);
              done();
              this.#deliverEffectResponse(
                EFFECT_RESP.PLUGIN_ERROR,
                reqId,
                PLUGIN_ERROR_CODE.NOT_IMPLEMENTED,
                `NOT_IMPLEMENTED: ${pluginId}.${event}`,
              );
              return;
            }
            done();
            const unsub = streamFn.call(
              plugin.streams,
              arg2,
              evPayload => {
                if (subEntry.cancelled || this.#disposed || this.terminal) return;
                this.#deliverEffectResponse(EFFECT_RESP.PLUGIN_EVENT, reqId, subEntry.seq++, String(evPayload ?? ''));
              },
              (code, msg) => {
                if (subEntry.cancelled || this.#disposed || this.terminal) return;
                this.#deliverEffectResponse(
                  EFFECT_RESP.PLUGIN_ERROR,
                  reqId,
                  normalizePluginErrorCode(code),
                  String(msg ?? ''),
                );
              },
            );
            if (subEntry.cancelled) {
              try { if (typeof unsub === 'function') unsub(); } catch { /* ignore */ }
            } else if (typeof unsub === 'function') {
              subEntry.unsub = unsub;
            }
          } catch (err) {
            this.#pluginSubscriptions.delete(subKey);
            if (subEntry.cancelled || this.#disposed || this.terminal) return;
            done();
            this.#deliverEffectResponse(
              EFFECT_RESP.PLUGIN_ERROR,
              reqId,
              normalizePluginErrorCode(err?.code),
              String(err?.message ?? err),
            );
          } finally {
            done();
          }
        })();
        return;
      }

      case EFFECT_OP.PLUGIN_UNSUBSCRIBE: {
        if (this.config.ssgOffline) { done(); return; }
        done();
        const subKey = BigInt(arg1);
        const subEntry = this.#pluginSubscriptions.get(subKey);
        if (subEntry) {
          subEntry.cancelled = true;
          this.#pluginSubscriptions.delete(subKey);
          try { subEntry.unsub?.(); } catch { /* ignore */ }
        }
        this.#deliverEffectResponse(EFFECT_RESP.PLUGIN_RESULT, reqId, 0, '');
        return;
      }

      case EFFECT_OP.KV_GET: {
        this.#scheduleTask(() => {
          try {
            const val = this.#kvRead(arg1);
            done();
            if (val !== null && val !== undefined) {
              this.#deliverEffectResponse(EFFECT_RESP.KV_VALUE, reqId, 1, String(val));
            } else {
              this.#deliverEffectResponse(EFFECT_RESP.KV_VALUE, reqId, 0, '');
            }
          } catch (error) {
            done();
            this.#deliverEffectResponse(EFFECT_RESP.KV_VALUE, reqId, effectErrorStatus(error) + 1, '');
          }
        }, 0);
        return;
      }

      case EFFECT_OP.KV_SET: {
        this.#scheduleTask(() => {
          let status = 0;
          try { this.#kvWrite(arg1, arg2); } catch (error) { status = effectErrorStatus(error); }
          done();
          this.#deliverEffectResponse(EFFECT_RESP.KV_ACK, reqId, status, arg1);
        }, 0);
        return;
      }

      case EFFECT_OP.KV_DELETE: {
        this.#scheduleTask(() => {
          let status = 0;
          try { this.#kvRemove(arg1); } catch (error) { status = effectErrorStatus(error); }
          done();
          this.#deliverEffectResponse(EFFECT_RESP.KV_ACK, reqId, status, arg1);
        }, 0);
        return;
      }

      case EFFECT_OP.SLEEP_MS: {
        if (!/^\d+$/.test(arg1)) throw new Error('invalid sleep duration');
        const schedule = remaining => {
          const chunk = remaining > 2147483647n ? 2147483647n : remaining;
          this.#scheduleTask(() => {
            if (remaining > chunk) schedule(remaining - chunk);
            else {
              done();
              this.#deliverEffectResponse(EFFECT_RESP.TIMER_FIRED, reqId, 0, '');
            }
          }, Number(chunk));
        };
        schedule(BigInt(arg1));
        return;
      }

      case EFFECT_OP.CLIPBOARD_WRITE: {
        (async () => {
          await Promise.resolve();
          if (this.#disposed || this.terminal) { done(); return; }
          let status = 0;
          try {
            const impl = this.config.clipboardImpl ?? globalThis.navigator?.clipboard;
            if (typeof impl === 'function') {
              await impl(arg1);
            } else if (impl && typeof impl.writeText === 'function') {
              await impl.writeText(arg1);
            } else throw Object.assign(new Error('Clipboard unavailable'), { name: 'NotSupportedError' });
          } catch (error) { status = effectErrorStatus(error); }
          if (this.#disposed || this.terminal) { done(); return; }
          done();
          this.#deliverEffectResponse(EFFECT_RESP.CLIPBOARD_ACK, reqId, status, '');
        })();
        return;
      }

      case EFFECT_OP.HAPTIC: {
        (async () => {
          let status = 0;
          try {
            const impl = this.config.hapticImpl ?? (typeof globalThis.navigator?.vibrate === 'function'
              ? () => globalThis.navigator.vibrate(HAPTIC_PATTERNS[arg1] ?? 15) : null);
            if (!impl) status = 1;
            else if (await impl(arg1) === false) status = 4;
          } catch (error) { status = effectErrorStatus(error); }
          done();
          this.#deliverEffectResponse(EFFECT_RESP.HAPTIC_ACK, reqId, status, '');
        })();
        return;
      }

      default:
        done();
    }
  }

  #scheduleEffects() {
    if (this.effects.scheduled) return;
    this.effects.scheduled = true;
    this.#scheduleTask(() => { this.effects.scheduled = false; this.#safe(() => this.#runEffects()); },
      this.config.commandAck?.delayMs ?? 120);
  }

  #runEffects() {
    const ack = this.config.commandAck;
    while (!this.terminal && this.effects.pending.length) {
      const r = this.send({ type: 'named', messageId: ack.messageId, bytes: this.effects.pending[0] }, { effect: true });
      if (r.class === 'installed') { this.effects.pending.shift(); this.stats.acks++; this.effects.acked++; continue; }
      if (r.class === 'refused') this.#scheduleEffects();
      return;
    }
  }

  get effectsInFlight() {
    return this.effects.scheduled || this.effects.pending.length > 0 ||
      this.#inFlightEffects.size > 0 || this.#deferredEffectReplies.length > 0;
  }

  /* ------------------------------------------------------------------ plumbing */
  pendingPlumbing() {
    if (this.terminal || !this.session.started) return null;
    const p = this.session.phase;
    if (p === 'awaitAck' || p === 'awaitRemountAck') return 'ack';
    if (p === 'idle' && this.session.readiness === 'drainObserver') return 'drain';
    return null;
  }
  #runPlumbing() {
    for (let i = 0; i < this.maxPlumbing; i++) {
      const p = this.pendingPlumbing();
      if (!p) return;
      const r = p === 'ack'
        ? this.send({ type: 'ack', generation: this.session.generation, hostDeliveryCommit: this.session.commit }, { plumbing: true })
        : this.send({ type: 'drain' }, { plumbing: true });
      if (r.class !== 'installed') return;
    }
  }

  /* ------------------------------------------------------------------ dispatch */
  send(payload, meta = {}) {
    if (this.#hmrPublishing) return {class:'refused',reason:'HMR publication in progress'};
    if (this.terminal) return { class: 'terminal', terminal: this.terminal };
    const request = this.wire.encodeRequest2(this.request(payload));
    const r = this.#dispatch(request, payload, { ...this.caps }, meta, 0);
    return r;
  }

  #dispatch(request, payload, caps, meta, attempt) {
    if (this.terminal) return { class: 'terminal', terminal: this.terminal };
    if (this.busy) throw new Error('dispatch is not reentrant');
    const seq = this.session.nextSeq;
    this.busy = true;
    let result;
    try {
      this.stats.dispatches++;
      const r = this.client.dispatch(request, caps);
      if (r.class === 'installed') result = this.#installed(r, seq, payload);
      else if (r.class === 'refused') result = this.#refused(r, payload, seq);
      else { this.#stop(`dispatch:${r.statusName}`); result = { class: r.class ?? 'error', result: r }; }
    } finally { this.busy = false; }
    if (result.class === 'refused' && result.reject?.kind === 'capacity' && attempt < MAX_RETRIES && !this.terminal) {
      this.stats.retries++;
      const need = { publicCap: Math.max(caps.publicCap, result.reject.needPublic),
        heldCap: Math.max(caps.heldCap, result.reject.needHeld) };
      if ((need.publicCap !== caps.publicCap || need.heldCap !== caps.heldCap) &&
          need.publicCap <= W.RAW_MAX_BYTES && need.heldCap <= W.RAW_MAX_BYTES) {
        const status = this.client.reserve(Math.max(request.length, this.client.info.caps.input), need.publicCap, need.heldCap);
        if (status === 0) {
          this.caps = Object.freeze(need);
          return this.#dispatch(request, payload, need, meta, attempt + 1);
        }
        result = { ...result, reserveStatus: status };
      }
    }
    if (result.class === 'installed' && !meta.plumbing && !this.terminal) this.#runPlumbing();
    if (!meta.plumbing && !this.busy && !this.#stagingCommands && this.#deferredEffectReplies.length > 0) {
      this.#flushDeferredEffectReplies();
    }
    if (!meta.plumbing) this.#changed();
    return result;
  }

  #installed(r, seq, payload) {
    let message;
    try { message=this.client.acceptCanonical(r.token); }
    catch(e) { return this.#invariant('canonical',e); }
    if(message.status!=='installed') return this.#invariant('canonical',new Error('expected installed packet'));
    const h=message.header, snapshot=message.snapshot;
    const applied=message.ops.map(op=>({op:canonicalOp(op)}));
    this.mirror.accepted(h.generation);
    try { this.#resolveRouterOwner(); }
    catch(e) { return this.#invariant('router',e); }
    let domMutationStarted=false;
    try {
      const remounting = h.outcome === 'remounting';
      this.renderer?.preflight(applied, { remounting });
      domMutationStarted=true;
      if(remounting) this.renderer?.reset();
      this.renderer?.commit(applied, remounting ? null : { preflighted: true });
    } catch(e) {
      this.canonicalDomFailure={
        canonicalGeneration:h.generation,
        acceptedSession:{...this.session},
        domMayBePartial:domMutationStarted,
        ...(e?.code ? { code: e.code, reason: e.reason ?? null } : {}),
      };
      return this.#invariant('dom',e);
    }
    this.#syncTitle();
    Object.assign(this.session,{generation:h.generation,commit:h.hostDeliveryCommit,nextSeq:h.nextTransportSeq,phase:h.phase,readiness:h.readiness,outcome:h.outcome});
    const patches=[];
    this.stats.replyBytes+=r.publicBytes.length;
    if(this.keepFrames) this.frames.push({payload,ops:applied.map(x=>x.op),header:h,presented:message.presented.length,publicBytes:r.publicBytes.length});
    for (const img of message.presented) this.#queueCommand(Uint8Array.from(img.bytes));
    this.stats.installed++;
    if (h.outcome === 'retired' || h.phase === 'retired') { this.#stop('retired'); this.dispose('retired'); }
    return { class: 'installed', message, snapshot, patches };
  }

  #refused(r, payload, seq) {
    let decoded;
    try { decoded = {reason: W.rejectReasonFromFields(...this.client.acceptCanonical(r.token).rejectDTO)}; } catch (e) { return this.#invariant('rejectDecode', e); }
    this.stats.refused++;
    const text = W.describeReject(decoded.reason, { payloadType: payload?.type });
    this.lastRefusal = { seq, payload: payload.type, reason: decoded.reason, text };
    if (decoded.reason?.kind === 'commandTooMany' || decoded.reason?.kind === 'commandTotalTooLarge') {
      if (typeof console !== 'undefined' && typeof console.error === 'function') {
        console.error(`[lakeport] ${text}`);
      }
      try { this._onDevRefusal?.(this.lastRefusal); } catch { /* ignore dev telemetry errors */ }
    }
    return { class: 'refused', reject: decoded.reason };
  }

  #invariant(kind, error) {
    this.#stop(`hostInvariant:${kind}:${error?.message ?? error}`);
    if (this.client.lifecycle() === LIFECYCLE.READY) this.dispose(`hostInvariant:${kind}`);
    return { class: 'hostInvariant', kind, error };
  }
  #stop(reason) {
    if (!this.terminal) {
      this.terminal = { reason };
      if (this.#pendingDeferredHmr) {
        const pending = this.#pendingDeferredHmr;
        this.#pendingDeferredHmr = null;
        pending.resolve({ ok: false, terminal: true, error: new Error(`session terminal:${reason}`) });
      }
      this.renderer?.releaseNativeViews();
    }
  }
  #changed() { try { this.onChange(this); } catch { /* UI callbacks never affect session state */ } }
}

export function wireHmrEventSource(session, cfg = {}, options = {}) {
  const ES = options.EventSourceImpl ?? cfg.EventSourceImpl ?? globalThis.EventSource;
  const hmrEnabled = Boolean(
    cfg.hmr === true ||
    (cfg.hmr !== false && globalThis.__LAKEPORT_HMR__ === true)
  );
  if (!hmrEnabled || typeof ES !== 'function') return null;

  const hmrUrl = cfg.hmrUrl || '/__lakeport_hmr';
  let es;
  try {
    es = new ES(hmrUrl);
  } catch {
    return null;
  }
  session.attachHmrEventSource(es);

  let opened = false;
  let listenersAttached = false;
  let activeRun = null;
  let pendingNext = null;
  let lastReload = null;
  const isClosed = () => Boolean(session.terminal || session.disposed);

  const canReportErrors = () => Boolean(
    cfg.reportClientErrors === true ||
    (opened && cfg.reportClientErrors !== false &&
      typeof globalThis.window !== 'undefined' &&
      /^https?:$/.test(globalThis.location?.protocol ?? ''))
  );
  const reportClientError = payload => {
    if (!canReportErrors() || typeof globalThis.fetch !== 'function') return;
    const endpoint = cfg.clientErrorUrl || '/_lakeport/client-error';
    try {
      globalThis.fetch(endpoint, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      }).catch(() => {});
    } catch { /* ignore dev telemetry errors */ }
  };
  session._onDevRefusal = ref => {
    reportClientError({
      kind: 'refusal',
      message: ref?.text ?? 'Lakeport runtime refusal',
      url: globalThis.location?.href ?? undefined,
    });
  };
  session.addCleanup(() => { session._onDevRefusal = null; });

  const attachWindowErrorHooks = () => {
    if (listenersAttached || !canReportErrors()) return;
    const win = globalThis.window;
    if (!win || typeof win.addEventListener !== 'function') return;
    listenersAttached = true;
    win.addEventListener('error', ev => {
      reportClientError({
        kind: 'runtime',
        message: String(ev?.message ?? ev?.error?.message ?? 'Uncaught browser error'),
        url: ev?.filename ? String(ev.filename) : (globalThis.location?.href ?? null),
        line: typeof ev?.lineno === 'number' ? ev.lineno : undefined,
        col: typeof ev?.colno === 'number' ? ev.colno : undefined,
        stack: ev?.error?.stack ? String(ev.error.stack) : undefined,
      });
    });
    win.addEventListener('unhandledrejection', ev => {
      const reason = ev?.reason;
      reportClientError({
        kind: 'unhandledrejection',
        message: String(reason?.message ?? reason ?? 'Unhandled promise rejection'),
        url: globalThis.location?.href ?? undefined,
        stack: reason?.stack ? String(reason.stack) : undefined,
      });
    });
  };

  const pumpPending = () => {
    if (activeRun !== null || !pendingNext || isClosed()) return;
    const next = pendingNext;
    pendingNext = null;
    launchCandidate(next);
  };

  const launchCandidate = (candidate) => {
    if (isClosed()) return;
    const run = { candidate };
    activeRun = run;
    let settled = false;
    const releaseRun = () => {
      if (activeRun === run) {
        activeRun = null;
        pumpPending();
      }
    };
    let swapPromise;
    try {
      swapPromise = session.hotSwapWasm(candidate.url, {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
        migrateDrafts: cfg.migrateDrafts !== false && options.migrateDrafts !== false,
        onDeferred: () => {
          if (activeRun === run) {
            activeRun = null;
            pumpPending();
          }
        },
        onFlushStart: () => {
          if (!settled) activeRun = run;
        },
      });
    } catch (err) {
      settled = true;
      if (!isClosed()) {
        reportClientError({
          kind: 'hmr',
          message: String(err?.message ?? err ?? 'HMR Wasm hot-swap failed'),
          stack: err?.stack ? String(err.stack) : undefined,
        });
      }
      releaseRun();
      return;
    }
    Promise.resolve(swapPromise).then(result => {
      if (!result) return;
      if (result.ok && candidate.cssUrl && !isClosed()) session.hotSwapCss(candidate.cssUrl);
      if (!result.ok && !result.superseded && !result.disposed && !result.terminal && !isClosed()) {
        reportClientError({ kind: 'hmr', message: String(result.error?.message ?? 'candidate refused') });
      }
    }, err => {
      if (!isClosed()) {
        reportClientError({
          kind: 'hmr',
          message: String(err?.message ?? err ?? 'HMR Wasm hot-swap failed'),
          stack: err?.stack ? String(err.stack) : undefined,
        });
      }
    }).finally(() => {
      settled = true;
      releaseRun();
    });
  };

  const onOpen = () => {
    opened = true;
    attachWindowErrorHooks();
  };
  const onMessage = ev => {
    opened = true;
    attachWindowErrorHooks();
    if (isClosed()) return;
    const raw = ev?.data;
    if (typeof raw !== 'string' || !raw.length) return;
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!msg || typeof msg !== 'object') return;
    if (msg.type === 'css') {
      const ver = typeof msg.sha256 === 'string' && msg.sha256.length ? msg.sha256.slice(0, 12) : String(Date.now());
      session.hotSwapCss(`./bundle.css?v=${ver}`);
    } else if (msg.type === 'wasm') {
      if (msg.url !== undefined && (typeof msg.url !== 'string' || !msg.url.trim().length)) return;
      if (msg.cssUrl !== undefined && msg.cssUrl !== null && (typeof msg.cssUrl !== 'string' || !msg.cssUrl.trim().length)) return;
      let reloadNum = null;
      if (msg.reload !== undefined && msg.reload !== null) {
        if (typeof msg.reload !== 'number' || !Number.isSafeInteger(msg.reload) || msg.reload < 0) return;
        if (lastReload !== null && msg.reload <= lastReload) return;
        reloadNum = msg.reload;
      }
      const rel = reloadNum ?? (session.hmrWasmSwaps + 1);
      const sha = typeof msg.sha256 === 'string' && msg.sha256.length ? msg.sha256.slice(0, 8) : String(Date.now());
      const baseWasm = typeof cfg.wasm === 'string' ? cfg.wasm.split('?')[0] : './wasm/app_lp2.js';
      const url = typeof msg.url === 'string' ? msg.url.trim() : `${baseWasm}?v=${rel}-${sha}`;
      const cssUrl = typeof msg.cssUrl === 'string' ? msg.cssUrl.trim() : null;
      if (reloadNum !== null) lastReload = reloadNum;
      const candidate = { url, cssUrl, reload: reloadNum };
      if (activeRun !== null) {
        pendingNext = candidate;
        session.supersedePendingHmr?.();
      } else {
        launchCandidate(candidate);
      }
    }
  };
  const onError = () => {
    if (!opened || isClosed()) {
      try { es.close?.(); } catch { /* silent close on static HTTP servers without /__lakeport_hmr */ }
    }
  };

  if (typeof es.addEventListener === 'function') {
    es.addEventListener('open', onOpen);
    es.addEventListener('message', onMessage);
    es.addEventListener('error', onError);
  } else {
    es.onopen = onOpen;
    es.onmessage = onMessage;
    es.onerror = onError;
  }
  return es;
}

/** Path form of a browser URL as the SSG pre-renderer names routes: no trailing slash, no /index.html. */
export function normalizeSsgPath(path) {
  let p = String(path ?? '/');
  if (p.endsWith('/index.html')) p = p.slice(0, -'index.html'.length);
  if (p.length > 1 && p.endsWith('/')) p = p.slice(0, -1);
  return p || '/';
}

/**
 * The URL whose Lean view commit 0 must show on an SSG page. When the browser is at the slice's own path
 * (with or without a trailing slash / index.html, and without a query) it is exactly the route the
 * pre-renderer stepped, so the frame matches the markup and hydrates with zero creates. Any other URL
 * (a query string, a hash route, a slice served under another path) is forwarded as-is: Lean stays the
 * single source of truth and hydration reconciles the difference (creates/removes) in the same frame.
 */
export function ssgInitialUrl(ssgRoute, browserUrl) {
  const route = normalizeSsgPath(ssgRoute || '/');
  if (browserUrl === null || browserUrl === undefined) return route;
  const q = browserUrl.search(/[?#]/);
  const path = q < 0 ? browserUrl : browserUrl.slice(0, q);
  const rest = q < 0 ? '' : browserUrl.slice(q);
  if (rest === '' && normalizeSsgPath(path) === route) return route;
  return normalizeSsgPath(path) + rest;
}

export function browserLocationUrl(location) {
  if (!location) return null;
  // search/hash are empty for both absent and explicitly empty URL components.
  // href retains the delimiters, which are part of the Lean Location value.
  if (typeof location.href === 'string') {
    const query=location.href.indexOf('?'), hash=location.href.indexOf('#');
    const tail=query>=0 && (hash<0 || query<hash) ? query : hash;
    return (location.pathname || '/') + (tail>=0 ? location.href.slice(tail) : '');
  }
  return (location.pathname || '/') + (location.search || '') + (location.hash || '');
}

/**
 * Page bootstrap: reads #lakeport-config (merged with `options`), loads the compiled bundle, mounts into
 * #lakeport-root. SPA (no `data-lp-ssg-route` on the root) renders every frame from scratch as before. SSG
 * (Doc 145): the session runs headless through initialize and the initial route sync, then the current
 * view is committed once as commit 0, which hydrates the pre-rendered markup in place; user edits made
 * before that are replayed into Lean as input events, and client navigation (pushState/popstate) follows.
 */
export async function mount(options = {}) {
  const doc = options.document ?? globalThis.document;
  const {
    document: _d,
    container: optContainer,
    wasmFactory,
    EventSourceImpl,
    forceHmr,
    signal: externalSignal,
    wasmBinaryUrl: optWasmBinaryUrl,
    instantiateWasm: optInstantiateWasm,
    importWasmFactory: optImportWasmFactory,
    fetch: optFetch,
    WebAssembly: optWebAssembly,
    onError: optOnError,
    logError: optLogError,
    ...overrides
  } = options;
  const root = optContainer ?? doc?.getElementById?.('lakeport-root') ?? null;
  const status = optContainer ? null : (doc?.getElementById?.('lakeport-status') ?? null);
  const show = (text, state) => {
    if (!status) return;
    status.hidden = !text;
    status.textContent = text ?? '';
    if (state) status.setAttribute('data-state', state); else status.removeAttribute('data-state');
  };
  let cfg = { ...overrides };
  const failureMessage = () => (
    typeof cfg.failure === 'string' && cfg.failure.length > 0 ? cfg.failure : 'Failed to load application.'
  );
  const fail = (err) => {
    root?.replaceChildren?.();
    show(failureMessage(), 'error');
    if (typeof optOnError === 'function' && err) {
      try { optOnError(err); } catch {}
    }
  };

  if (externalSignal?.aborted) {
    return null;
  }

  let domCfg = {};
  try {
    const cfgEl = doc?.getElementById?.('lakeport-config');
    if (cfgEl?.textContent) {
      const parsed = JSON.parse(cfgEl.textContent);
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
        throw new TypeError('lakeport-config must be a JSON object');
      }
      domCfg = parsed;
    }
  } catch (err) {
    fail(err);
    return null;
  }
  cfg = { ...domCfg, ...overrides };
  if (domCfg.hmr === false && !forceHmr) cfg.hmr = false;

  const mountController = typeof AbortController === 'function' ? new AbortController() : null;
  let cancelKind = null; // null | 'superseded' | 'unmount' | 'aborted'
  const abortMount = (kind, reason) => {
    if (!cancelKind) cancelKind = kind;
    if (mountController && !mountController.signal.aborted) {
      const err = reason instanceof Error
        ? reason
        : new Error(`mount ${kind}${reason ? `: ${String(reason)}` : ''}`);
      if (!err.name || err.name === 'Error') err.name = 'AbortError';
      err.code = kind === 'superseded' ? 'LAKEPORT_MOUNT_SUPERSEDED' : 'LAKEPORT_MOUNT_ABORTED';
      mountController.abort(err);
    }
  };

  let removeExternalAbort = null;
  if (externalSignal && typeof externalSignal.addEventListener === 'function') {
    const onExtAbort = () => abortMount('aborted', externalSignal.reason);
    externalSignal.addEventListener('abort', onExtAbort, { once: true });
    removeExternalAbort = () => {
      try { externalSignal.removeEventListener('abort', onExtAbort); } catch {}
    };
  }

  const pendingKey = root ?? status;
  const mountEntry = { abort: abortMount };
  if (pendingKey) {
    const priorPending = pendingMountsByContainer.get(pendingKey);
    if (priorPending) priorPending.abort('superseded', 'remount');
    pendingMountsByContainer.set(pendingKey, mountEntry);
  }

  let client = null;
  let session;
  let mounted = false;
  let streamingHook = null;
  let lastSyncedUrl = null;
  let syncingPop = false;
  const win = doc?.defaultView ?? globalThis;
  const rawBrowserUrl = () => browserLocationUrl(win?.location);
  const browserUrl = () => {
    const raw = rawBrowserUrl();
    return raw === null ? null : ssgInitialUrl('/', raw);
  };
  const syncHistory = (s, replace = false) => {
    if (!s?._managesHistory) return;
    const u = s?.currentUrl?.();
    if (!u || syncingPop || u === lastSyncedUrl) return;
    lastSyncedUrl = u;
    try {
      if (replace) win?.history?.replaceState?.({ lpUrl: u }, '', u);
      else win?.history?.pushState?.({ lpUrl: u }, '', u);
    } catch { /* file:// or sandboxed origins ignore history URL rewrites */ }
  };
  const disposeLateRawModule = (mod) => {
    if (!mod || typeof mod !== 'object') return;
    if (typeof mod.dispose === 'function' && !mod._lp_dispatch && !mod.lp_dispatch) {
      try { disposeClient(mod); } catch {}
    }
  };
  const raceAbort = (promise) => {
    const sig = mountController?.signal;
    if (!sig || typeof sig.addEventListener !== 'function') return promise;
    if (sig.aborted) {
      promise.catch(() => {});
      return Promise.reject(sig.reason ?? new Error('mount aborted'));
    }
    let onAbort = null;
    const abortP = new Promise((_, reject) => {
      onAbort = () => {
        promise.catch(() => {});
        reject(sig.reason ?? new Error('mount aborted'));
      };
      sig.addEventListener('abort', onAbort, { once: true });
    });
    return Promise.race([promise, abortP]).finally(() => {
      if (onAbort) {
        try { sig.removeEventListener('abort', onAbort); } catch {}
      }
    });
  };
  const cleanupSession = (reason) => {
    if (!session) {
      if (client) {
        try { disposeClient(client); } catch {}
        client = null;
      }
      return;
    }
    try { session.dispose(reason); } catch {}
    if (root && sessionsByContainer.get(root) === session) {
      sessionsByContainer.delete(root);
    }
  };

  try {
    const baseUrl = doc?.baseURI ?? win?.location?.href;
    const hookOpts = {
      window: win,
      baseUrl,
      signal: mountController?.signal,
    };
    if (optFetch !== undefined) hookOpts.fetch = optFetch;
    if (optWebAssembly !== undefined) hookOpts.WebAssembly = optWebAssembly;
    if (optLogError !== undefined) hookOpts.logError = optLogError;
    let splitStartup = null;
    if (Object.hasOwn(cfg, 'splitStartup')) {
      if (wasmFactory || optInstantiateWasm || optWasmBinaryUrl || typeof cfg.wasm === 'function') {
        throw new Error('split startup cannot override verified factory or Wasm admission');
      }
      // Older CLIs stage only the original runtime file inventory. They do not
      // emit splitStartup, so keep their ordinary startup graph compatible.
      const {prepareSplitStartup} = await raceAbort(import('./split-wasm-loader.mjs'));
      if (cancelKind || mountController?.signal?.aborted) return null;
      splitStartup = await raceAbort(prepareSplitStartup(cfg.splitStartup, {
        ...hookOpts,
        ...(optImportWasmFactory === undefined ? {} : {importModule: optImportWasmFactory}),
      }));
    }
    let factory = splitStartup?.factory ?? wasmFactory ?? (typeof cfg.wasm === 'function' ? cfg.wasm : null);
    if (!factory) {
      if (typeof cfg.wasm !== 'string' || !cfg.wasm) throw new Error('missing wasm bundle');
      const href = doc?.baseURI ? new URL(cfg.wasm, doc.baseURI).href : cfg.wasm;
      factory = (await raceAbort(import(href))).default;
      if (cancelKind || mountController?.signal?.aborted) return null;
      if (typeof factory !== 'function') throw new Error('bad bundle');
    }
    if (cancelKind || mountController?.signal?.aborted) return null;
    if (root) {
      const previous = sessionsByContainer.get(root);
      if (previous) previous.dispose('remount');
    }

    const wasmBinaryUrl = optWasmBinaryUrl ?? (
      typeof cfg.wasm === 'string' && /\.m?js([?#].*)?$/i.test(cfg.wasm)
        ? cfg.wasm.replace(/\.m?js([?#].*)?$/i, '.wasm$1')
        : null
    );
    streamingHook = splitStartup?.streamingHook ?? optInstantiateWasm ?? (
      (!wasmFactory || optWasmBinaryUrl)
        ? createStreamingWasmHook(wasmBinaryUrl, hookOpts)
        : undefined
    );

    // A verified Blob module has no hierarchical import.meta.url. Use the
    // factory's supported resource hook; the split admission hook owns loading.
    const factoryOpts = { print: () => {}, printErr: () => {},
      ...(splitStartup ? {locateFile: splitStartup.locateFile} : {}) };
    const rawModule = await instantiateWasmModule(factory, factoryOpts, {
      streamingHook,
      signal: mountController?.signal,
      onLateModule: disposeLateRawModule,
    });
    if (cancelKind || mountController?.signal?.aborted) {
      disposeLateRawModule(rawModule);
      return null;
    }

    client = (rawModule && typeof rawModule.dispatch === 'function' && typeof rawModule.init === 'function' &&
      typeof rawModule.dispose === 'function' && !rawModule._lp_dispatch && !rawModule.lp_dispatch)
      ? rawModule
      : attachRuntime(rawModule);
    const ssgRoute = root?.hasAttribute?.(SSG_ROUTE_ATTR) ? (root.getAttribute(SSG_ROUTE_ATTR) || '/') : null;
    session = new LakeportSession({ client, container: ssgRoute === null ? root : null, document: doc, config: cfg,
      onChange: s => {
        if (!mounted || cancelKind || (root && sessionsByContainer.get(root) !== s)) return;
        if (s.terminal) {
          if (!String(s.terminal.reason ?? '').startsWith('disposed:')) fail();
        } else if (s.lastRefusal?.reason?.kind === 'resource') show('This session has reached its limit. Refresh the page to keep going.', 'error');
        else if (lastSyncedUrl !== null) syncHistory(s, false);
      } });
    session.hydrationScheduler = new HydrationScheduler(
      splitStartup?.loadingMode === 'progressive-deferred'
        ? {
            loadDeferredChunk: splitStartup.loadDeferredChunk,
            deferredLoaded: splitStartup.isDeferredLoaded?.() ?? false,
            onDeferredError: (err) => {
              if (!session.terminal) fail(err);
            },
          }
        : undefined
    );
    if (splitStartup) session.splitStartup = splitStartup;
    await session.loadConfiguredPlugins({ signal: mountController?.signal });
    if (cancelKind || mountController?.signal?.aborted) {
      cleanupSession(cancelKind === 'superseded' ? 'remount' : cancelKind);
      return null;
    }
    if (root) {
      const previous = sessionsByContainer.get(root);
      if (previous && previous !== session) previous.dispose('remount');
    }
    activeSessions.add(session);
    sessionsById.set(session.instanceId, session);
    if (root) sessionsByContainer.set(root, session);
    syncPrimaryGlobals();
    const r = session.start();
    if (r.class !== 'installed' || session.terminal) throw new Error(session.terminal?.reason ?? r.class);
    const routed = session.currentUrl() !== null;
    const managesHistory = routed && cfg.manageHistory !== false &&
      (cfg.manageHistory === true || ![...activeSessions].some(s => s !== session && s._managesHistory));
    session._managesHistory = managesHistory;
    if (routed) {
      const initUrl = managesHistory
        ? ((ssgRoute === null ? browserUrl() : ssgInitialUrl(ssgRoute, rawBrowserUrl())) || session.currentUrl() || '/')
        : ((typeof cfg.initialUrl === 'string' && cfg.initialUrl)
            ? cfg.initialUrl
            : (ssgRoute !== null ? normalizeSsgPath(ssgRoute || '/') : (session.currentUrl() || '/')));
      if (initUrl) {
        if (splitStartup?.loadingMode === 'progressive-deferred' &&
            splitStartup.routeRequiresDeferred?.(initUrl) &&
            !splitStartup.isDeferredLoaded?.()) {
          await raceAbort(session.ensureRouteReady(initUrl));
          if (cancelKind || mountController?.signal?.aborted) {
            cleanupSession(cancelKind === 'superseded' ? 'remount' : cancelKind);
            return null;
          }
        }
        syncingPop = true;
        try { session.navigate(initUrl); } finally { syncingPop = false; }
      }
    }
    if (ssgRoute !== null) {
      if (session.terminal) throw new Error(session.terminal.reason);
      if (root) {
        const { hydration } = session.attachRenderer(root);
        if (session.terminal || !hydration) throw new Error(session.terminal?.reason ?? 'hydration did not run');
      }
    }
    if (managesHistory) {
      syncHistory(session, true);
      const onPopState = () => {
        if (session.terminal) return;
        const nextUrl = browserUrl() || '/';
        lastSyncedUrl = nextUrl;
        if (splitStartup?.loadingMode === 'progressive-deferred' &&
            splitStartup.routeRequiresDeferred?.(nextUrl) &&
            !splitStartup.isDeferredLoaded?.()) {
          session.ensureRouteReady(nextUrl).then(() => {
            if (session.terminal || session.disposed) return;
            syncingPop = true;
            try { session.navigate(nextUrl); } finally { syncingPop = false; }
          }, err => {
            if (!session.terminal && !session.disposed) fail(err);
          });
          return;
        }
        syncingPop = true;
        try { session.navigate(nextUrl); } finally { syncingPop = false; }
      };
      win?.addEventListener?.('popstate', onPopState);
      session.addCleanup(() => win?.removeEventListener?.('popstate', onPopState));
    }
    wireHmrEventSource(session, cfg, { EventSourceImpl });
    if (cancelKind || mountController?.signal?.aborted) {
      cleanupSession(cancelKind === 'superseded' ? 'remount' : cancelKind);
      return null;
    }
    mounted = true;
  } catch (err) {
    try { streamingHook?.abort?.(err); } catch {}
    cleanupSession(cancelKind === 'superseded' ? 'remount' : (cancelKind || 'mountFailed'));
    if (cancelKind === 'superseded' || cancelKind === 'unmount' || cancelKind === 'aborted') {
      return null;
    }
    fail(err);
    return null;
  } finally {
    if (removeExternalAbort) removeExternalAbort();
    if (pendingKey && pendingMountsByContainer.get(pendingKey) === mountEntry) {
      pendingMountsByContainer.delete(pendingKey);
    }
  }
  show(null);
  return session;
}

export async function boot(options = {}) {
  return mount(options);
}

if (typeof document !== 'undefined') {
  const cfgEl = document.getElementById?.('lakeport-config');
  if (cfgEl && !cfgEl.hasAttribute?.('data-manual-mount')) boot();
}

