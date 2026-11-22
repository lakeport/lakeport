/**
 * Lakeport Web Plugin — `dev.lakeport.motion` (+ `dev.lakeport.motion.surface` native view)
 *
 * Auto-linked by `lakeport build web` via `[lakeport.plugin].webModule`.
 * Drives 60/120Hz GPU-composited gestures & springs on the UI thread with zero per-frame
 * Lean Wasm round-trips, and installs prepend scroll anchoring for virtual viewports.
 */
import { MotionDriver, readWebSystemChrome } from './motion.js';
import { installVirtualAnchoring } from './virtual.js';

const subscribers = new Set();
const chromeSubscribers = new Set();

const driver = new MotionDriver({
  reducedMotion: readWebSystemChrome().reducedMotion,
  onDiscreteEvent(ev) {
    const payload = JSON.stringify(ev);
    for (const emit of subscribers) {
      try { emit(payload); } catch {}
    }
  },
});

if (typeof globalThis.document !== 'undefined') {
  installVirtualAnchoring(globalThis.document);
}

function propsToObj(entries) {
  const out = {};
  if (!Array.isArray(entries)) return out;
  for (const pair of entries) {
    if (!Array.isArray(pair) || pair.length !== 2) continue;
    const [k, v] = pair;
    if (typeof v === 'bigint') out[k] = Number(v);
    else if (Array.isArray(v)) out[k] = v.map(x => (typeof x === 'bigint' ? Number(x) : x));
    else out[k] = v;
  }
  return out;
}

const nativeViews = {
  'dev.lakeport.motion.surface': {
    mount(el, rawProps) {
      const cfg = propsToObj(rawProps);
      if (typeof cfg.reducedMotion === 'boolean') {
        driver.setReducedMotion(cfg.reducedMotion);
      }
      const handle = driver.attachSurface(el, cfg);
      return {
        update(nextRawProps) {
          const nextCfg = propsToObj(nextRawProps);
          if (typeof nextCfg.reducedMotion === 'boolean') {
            driver.setReducedMotion(nextCfg.reducedMotion);
          }
          handle.update(nextCfg);
        },
        dispose() {
          handle.dispose();
        },
      };
    },
  },
};

const methods = {
  'capabilities.v1'() {
    return JSON.stringify({
      version: 1,
      driver: 'web-raf-rk4',
      targetHz: 120,
      reducedMotionSupported: true,
    });
  },
  'setReducedMotion.v1'(raw) {
    let parsed;
    try { parsed = JSON.parse(raw); } catch {
      return JSON.stringify({ ok: false, error: 'INVALID_JSON', message: 'setReducedMotion.v1 expects JSON' });
    }
    if (!parsed || typeof parsed.reducedMotion !== 'boolean') {
      return JSON.stringify({ ok: false, error: 'INVALID_ARGS', message: 'reducedMotion boolean required' });
    }
    driver.setReducedMotion(parsed.reducedMotion);
    return JSON.stringify({ ok: true, reducedMotion: driver.reducedMotion });
  },
  'stats.v1'() {
    return JSON.stringify({
      frames: driver.frameCount,
      discreteEvents: driver.discreteEventCount,
      reducedMotion: driver.reducedMotion,
    });
  },
  'preferences.v1'() {
    return JSON.stringify(readWebSystemChrome());
  },
  'setStatusBar.v1'(raw) {
    let cfg;
    try { cfg = JSON.parse(raw); } catch {
      return JSON.stringify({ applied: false, error: 'INVALID_JSON', platform: 'web' });
    }
    if (!globalThis.document || !globalThis.document.head) {
      return JSON.stringify({ applied: false, error: 'UNAVAILABLE', message: 'DOM document.head unavailable', platform: 'web' });
    }
    let meta = globalThis.document.querySelector('meta[name="theme-color"]');
    if (!meta) {
      meta = globalThis.document.createElement('meta');
      meta.setAttribute('name', 'theme-color');
      globalThis.document.head.appendChild(meta);
    }
    meta.setAttribute('content', cfg?.style === 'dark-content' ? '#f8fafc' : '#0b0e17');
    return JSON.stringify({ applied: true, platform: 'web' });
  },
  'setTitlebar.v1'(raw) {
    let cfg;
    try { cfg = JSON.parse(raw); } catch {
      return JSON.stringify({ applied: false, error: 'INVALID_JSON', platform: 'web' });
    }
    if (!globalThis.document || typeof cfg?.title !== 'string') {
      return JSON.stringify({ applied: false, error: 'UNAVAILABLE', message: 'DOM document or title string unavailable', platform: 'web' });
    }
    globalThis.document.title = cfg.title;
    return JSON.stringify({ applied: true, platform: 'web' });
  },
  'setMenuBar.v1'() {
    return JSON.stringify({
      applied: false,
      error: 'UNSUPPORTED_PLATFORM',
      message: 'Native OS menu bar is unavailable in the browser runtime',
      platform: 'web',
    });
  },
};

const streams = {
  'events.v1'(_raw, emit) {
    subscribers.add(emit);
    return () => subscribers.delete(emit);
  },
  'preferences.v1'(_raw, emit) {
    chromeSubscribers.add(emit);
    const send = () => {
      try { emit(JSON.stringify(readWebSystemChrome())); } catch {}
    };
    send();
    const cleanups = [];
    if (typeof globalThis.matchMedia === 'function') {
      for (const query of [
        '(prefers-color-scheme: dark)',
        '(prefers-reduced-motion: reduce)',
        '(prefers-contrast: more)',
      ]) {
        const mql = globalThis.matchMedia(query);
        if (mql && typeof mql.addEventListener === 'function') {
          mql.addEventListener('change', send);
          cleanups.push(() => mql.removeEventListener('change', send));
        }
      }
    }
    return () => {
      chromeSubscribers.delete(emit);
      for (const fn of cleanups) { try { fn(); } catch {} }
    };
  },
};

const plugin = {
  id: 'dev.lakeport.motion',
  methods,
  streams,
  events: streams,
  nativeViews,
};

export default plugin;
export { driver, nativeViews, methods, streams };
