// Site plugin: registers the WebGL2 water surface native view (`dev.lakeport.site.water`)
// before mounting the Lakeport WebAssembly app, handles docs section anchor hashes,
// and replays pre-hydration clicks on SSG routes.

const WATER_VIEW = "dev.lakeport.site.water";
const EXTLINK_VIEW = "dev.lakeport.site.extlink";
let waterModule = null;
const loadWater = () => (waterModule ??= import("./water.mjs"));

const waterView = {
  mount(host, props) {
    loadWater().then((m) => m.mount(host, props)).catch(() => {});
  },
  update(host, props) {
    loadWater().then((m) => m.update(host, props)).catch(() => {});
  },
  dispose(host) {
    loadWater().then((m) => m.dispose(host)).catch(() => {});
  },
};

function renderExtLink(host, props) {
  const map = Array.isArray(props) ? Object.fromEntries(props) : (props || {});
  const a = document.createElement("a");
  a.href = String(map.href || "#");
  a.target = "_blank";
  a.rel = "noopener noreferrer";
  a.className = String(map.cls || "");
  a.textContent = String(map.label || "");
  host.replaceChildren(a);
}

const extLinkView = {
  mount: renderExtLink,
  update: renderExtLink,
  dispose(host) {
    host.replaceChildren();
  },
};

const existing = Array.isArray(globalThis.__LAKEPORT_PLUGINS__)
  ? globalThis.__LAKEPORT_PLUGINS__
  : [];
globalThis.__LAKEPORT_PLUGINS__ = [
  ...existing,
  {
    id: "dev.lakeport.site",
    views: { [WATER_VIEW]: waterView, [EXTLINK_VIEW]: extLinkView },
  },
];

// Docs section anchors (`/docs/page#heading`) use `data-anchor`.
function scrollToHash() {
  const slug = decodeURIComponent(location.hash.slice(1));
  if (!slug) return;
  const el = document.querySelector(`[data-anchor="${CSS.escape(slug)}"]`);
  if (el) el.scrollIntoView({ block: "start" });
}
scrollToHash();
window.addEventListener("hashchange", scrollToHash);

// Reset scroll position on SPA route transitions when navigating without a hash.
let lastPath = location.pathname;
const origPushState = history.pushState.bind(history);
history.pushState = function (...args) {
  origPushState(...args);
  if (location.pathname !== lastPath) {
    lastPath = location.pathname;
    if (!location.hash) window.scrollTo(0, 0);
  }
};
window.addEventListener("popstate", () => {
  if (location.pathname !== lastPath) {
    lastPath = location.pathname;
    if (!location.hash) window.scrollTo(0, 0);
  }
});

let bootPromise = null;
let hydratedSession = null;
let pendingPressId = null;

function startHydration() {
  if (bootPromise) return bootPromise;
  cleanupTriggers();
  bootPromise = import("/runtime/boot.mjs")
    .then((mod) => mod.mount({ hmr: false }))
    .then((session) => {
      hydratedSession = session;
      if (session && pendingPressId !== null) {
        const id = pendingPressId;
        pendingPressId = null;
        try {
          session.press(id);
        } catch {}
      }
      return session;
    })
    .catch((err) => {
      console.error("Lakeport boot failed:", err);
    });
  return bootPromise;
}

function onPreHydrationClick(ev) {
  if (hydratedSession) return;
  const target =
    ev.target && typeof ev.target.closest === "function"
      ? ev.target.closest("button[data-node]")
      : null;
  if (!target) return;
  const rawId = target.getAttribute("data-node");
  if (rawId === null) return;
  const parsed = Number(rawId);
  if (!Number.isFinite(parsed)) return;
  ev.preventDefault();
  ev.stopPropagation();
  pendingPressId = parsed;
  startHydration();
}

const INTENT_EVENTS = ["pointerdown", "touchstart", "keydown", "focusin", "input"];

function cleanupTriggers() {
  for (const name of INTENT_EVENTS) {
    window.removeEventListener(name, startHydration, { capture: true });
  }
}

for (const name of INTENT_EVENTS) {
  window.addEventListener(name, startHydration, { capture: true, passive: true, once: true });
}
document.addEventListener("click", onPreHydrationClick, true);

// Hydrate promptly so the WebGL2 water stage and instant navigation are ready quickly.
if (document.readyState === "complete") {
  startHydration();
} else {
  window.addEventListener("DOMContentLoaded", () => startHydration(), { once: true });
}
