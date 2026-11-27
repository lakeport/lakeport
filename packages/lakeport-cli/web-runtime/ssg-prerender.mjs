#!/usr/bin/env node
/**
 * Lakeport build-time multi-entry pre-renderer (Gatsby-style SSG; Doc 145). NOT server-side rendering:
 * it runs once at build time, never per request, and nothing it produces executes on a server.
 *
 *   node packages/lakeport-cli/web-runtime/ssg-prerender.mjs --dist-dir <abs dist/web> \
 *     --routes '["/","/motion"]' --static-only-routes '["/about"]' [--shell <pristine index.html>]
 *
 * For every route it instantiates the shipped `dist/web/wasm/app_lp2.wasm` through its Emscripten glue
 * (`wasm/app_lp2.js`, exactly as boot.mjs does), runs a fresh LP2 session (`initialize`, then the initial
 * route sync `NAMED_NAVIGATE = 3` / `encodeNavigate(route)` under the same rule boot.mjs applies), and
 * commits the resulting Lean view with the real DomRenderer into a deterministic virtual DOM. The markup
 * is injected into `<div id="lakeport-root" data-lp-ssg-route="/route">` of the base index.html (asset URLs
 * made absolute so nested slices resolve), and written to `index.html` (route `/`) or
 * `<route>/index.html`, plus `ssg-manifest.json`. `--static-only-routes` pages drop every script,
 * module preload and Wasm preload: they ship CSS + HTML only and are never hydrated.
 *
 * The compiled Lean program is the only source of the markup: there is no JavaScript re-implementation
 * of the view and no fallback. Host effects requested during initialize are not run (no network, KV,
 * clipboard or timers at build time); the hydrating client runs them. Any failure (missing Wasm, an
 * init/navigate that does not install, a trap, an invalid attribute name, a route collision) exits
 * non-zero with stderr diagnostics and writes nothing. Output is byte-deterministic for the same inputs.
 *
 * On success stdout carries exactly one line, the JSON summary:
 *   {"ok":true,"routes":[{"route":"/","file":"index.html","staticOnly":false,"bytes":N,"nodes":N}],
 *    "manifest":"ssg-manifest.json"}
 */
import { readFileSync, writeFileSync, mkdirSync, existsSync, statSync, realpathSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, resolve, dirname, relative, isAbsolute, sep } from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { attachRuntime } from './runtime-abi.mjs';
import { LakeportSession } from './boot.mjs';
import { SVG_NS, SSG_ROUTE_ATTR } from './dom-renderer.mjs';

export const HTML_NS = 'http://www.w3.org/1999/xhtml';
export const MANIFEST_FILE = 'ssg-manifest.json';
export const STATIC_ATTR = 'data-lp-static';

export class SsgError extends Error {
  constructor(code, message) { super(message); this.name = 'SsgError'; this.code = code; }
}

/* =============================================================================== virtual DOM */

const ATTR_NAME = /^[A-Za-z_:][A-Za-z0-9_:.\-]*$/;
const cmp = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/** A plain event object usable with the virtual DOM's `dispatchEvent`. */
export function createEvent(type, init = {}) {
  return {
    type, bubbles: true, cancelable: true, defaultPrevented: false, isComposing: false, ...init,
    preventDefault() { this.defaultPrevented = true; },
    stopPropagation() { this._stop = true; },
    stopImmediatePropagation() { this._stop = true; this._stopNow = true; },
  };
}

class VEventTarget {
  #l = new Map();
  addEventListener(type, fn, opts) {
    if (typeof fn !== 'function') return;
    const capture = typeof opts === 'boolean' ? opts : Boolean(opts?.capture);
    let a = this.#l.get(type);
    if (!a) this.#l.set(type, (a = []));
    if (!a.some(x => x.fn === fn && x.capture === capture)) a.push({ fn, capture, once: Boolean(opts?.once) });
  }
  removeEventListener(type, fn, opts) {
    const capture = typeof opts === 'boolean' ? opts : Boolean(opts?.capture);
    const a = this.#l.get(type);
    if (!a) return;
    const i = a.findIndex(x => x.fn === fn && x.capture === capture);
    if (i >= 0) a.splice(i, 1);
  }
  listenerCount(type) { return this.#l.get(type)?.length ?? 0; }
  dispatchEvent(ev) { if (!ev.target) ev.target = this; this._fire(ev); return !ev.defaultPrevented; }
  _fire(ev) {
    const a = this.#l.get(ev.type);
    if (!a) return;
    for (const x of [...a]) {
      if (x.once) this.removeEventListener(ev.type, x.fn, x.capture);
      ev.currentTarget = this;
      x.fn.call(this, ev);
      if (ev._stopNow) break;
    }
  }
}

class VNode extends VEventTarget {
  constructor(doc) { super(); this.ownerDocument = doc; this.parentNode = null; this.childNodes = []; }
  get parentElement() { const p = this.parentNode; return p && p.nodeType === 1 ? p : null; }
  get firstChild() { return this.childNodes[0] ?? null; }
  get lastChild() { return this.childNodes[this.childNodes.length - 1] ?? null; }
  get nextSibling() { const p = this.parentNode; return p ? p.childNodes[p.childNodes.indexOf(this) + 1] ?? null : null; }
  get isConnected() { let n = this; while (n.parentNode) n = n.parentNode; return n.nodeType === 9; }
  get children() { return this.childNodes.filter(c => c.nodeType === 1); }
  get childElementCount() { return this.children.length; }
  appendChild(c) { return this.insertBefore(c, null); }
  insertBefore(c, ref) {
    for (let p = this; p; p = p.parentNode) if (p === c) throw new Error('HierarchyRequestError');
    if (ref === c) ref = c.nextSibling;
    if (ref && ref.parentNode !== this) throw new Error('NotFoundError: reference node is not a child');
    c._detach();
    const i = ref ? this.childNodes.indexOf(ref) : this.childNodes.length;
    this.childNodes.splice(i, 0, c);
    c.parentNode = this;
    return c;
  }
  removeChild(c) {
    if (c.parentNode !== this) throw new Error('NotFoundError: not a child');
    c._detach();
    return c;
  }
  _detach() {
    const p = this.parentNode;
    if (!p) return;
    const doc = this.ownerDocument;
    p.childNodes.splice(p.childNodes.indexOf(this), 1);
    this.parentNode = null;
    if (doc && doc._active && this.contains(doc._active)) doc._active = null; // removal blurs, as in browsers
  }
  remove() { this._detach(); }
  replaceWith(n) { const p = this.parentNode; if (!p) return; if (n !== this) { p.insertBefore(n, this); this._detach(); } }
  replaceChildren(...nodes) { while (this.childNodes.length) this.childNodes[0]._detach(); for (const n of nodes) this.appendChild(n); }
  contains(o) { for (let n = o; n; n = n.parentNode) if (n === this) return true; return false; }
  get textContent() { return this.childNodes.map(c => (c.nodeType === 8 ? '' : c.textContent)).join(''); }
  set textContent(v) {
    while (this.childNodes.length) this.childNodes[0]._detach();
    const s = String(v ?? '');
    if (s) this.appendChild(this.ownerDocument.createTextNode(s));
  }
  dispatchEvent(ev) {
    if (!ev.target) ev.target = this;
    const path = [];
    for (let n = this; n; n = n.parentNode) path.push(n);
    const top = path[path.length - 1];
    if (top?.nodeType === 9 && top.defaultView) path.push(top.defaultView);
    for (const n of ev.bubbles === false ? [this] : path) { n._fire(ev); if (ev._stop) break; }
    return !ev.defaultPrevented;
  }
  querySelectorAll(selector) {
    const tests = String(selector).split(',').map(s => compileSelector(s.trim()));
    const out = [];
    const walk = n => {
      for (const c of n.childNodes) {
        if (c.nodeType !== 1) continue;
        if (tests.some(t => t(c))) out.push(c);
        walk(c);
      }
    };
    walk(this);
    return out;
  }
  querySelector(selector) { return this.querySelectorAll(selector)[0] ?? null; }
}

/** Only the selector forms the runtime uses: `tag`, `#id`, `[attr]`, `[attr="v"]`; anything else throws. */
function compileSelector(s) {
  let m;
  if ((m = /^\[([^\]=\s]+)\]$/.exec(s))) { const a = m[1]; return el => el.hasAttribute(a); }
  if ((m = /^\[([^\]=\s]+)="([^"]*)"\]$/.exec(s))) { const [, a, v] = m; return el => el.getAttribute(a) === v; }
  if ((m = /^#([A-Za-z0-9_-]+)$/.exec(s))) { const id = m[1]; return el => el.getAttribute('id') === id; }
  if ((m = /^([A-Za-z][A-Za-z0-9-]*)$/.exec(s))) { const t = m[1].toLowerCase(); return el => el.localName.toLowerCase() === t; }
  throw new Error(`virtual DOM: unsupported selector ${JSON.stringify(s)}`);
}

class VText extends VNode {
  constructor(doc, data) { super(doc); this.nodeType = 3; this.nodeName = '#text'; this.data = String(data); }
  get textContent() { return this.data; }
  set textContent(v) { this.data = String(v ?? ''); }
  get nodeValue() { return this.data; }
  cloneNode() { return new VText(this.ownerDocument, this.data); }
}

class VStyle {
  #m = new Map();
  setProperty(k, v) { const s = String(v ?? ''); if (s === '') this.#m.delete(String(k)); else this.#m.set(String(k), s); }
  getPropertyValue(k) { return this.#m.get(String(k)) ?? ''; }
  removeProperty(k) { const v = this.getPropertyValue(k); this.#m.delete(String(k)); return v; }
  get objectFit() { return this.getPropertyValue('object-fit'); }
  set objectFit(v) { this.setProperty('object-fit', v); }
  get width() { return this.getPropertyValue('width'); }
  set width(v) { this.setProperty('width', v); }
  get height() { return this.getPropertyValue('height'); }
  set height(v) { this.setProperty('height', v); }
  get length() { return this.#m.size; }
  item(i) { return [...this.#m.keys()][i] ?? ''; }
  /** Canonical: properties sorted by name, `name: value;` joined by one space. */
  get cssText() { return [...this.#m.entries()].sort(([a], [b]) => cmp(a, b)).map(([k, v]) => `${k}: ${v};`).join(' '); }
  set cssText(t) {
    this.#m.clear();
    for (const decl of splitDeclarations(String(t ?? ''))) {
      const i = decl.indexOf(':');
      if (i <= 0) continue;
      const k = decl.slice(0, i).trim();
      const v = decl.slice(i + 1).trim();
      if (k && v) this.#m.set(k, v);
    }
  }
}

function splitDeclarations(t) {
  const out = [];
  let depth = 0, quote = null, cur = '';
  for (const ch of t) {
    if (quote) { cur += ch; if (ch === quote) quote = null; continue; }
    if (ch === '"' || ch === "'") { quote = ch; cur += ch; continue; }
    if (ch === '(') depth++;
    else if (ch === ')') depth = Math.max(0, depth - 1);
    if (ch === ';' && depth === 0) { out.push(cur); cur = ''; continue; }
    cur += ch;
  }
  if (cur.trim()) out.push(cur);
  return out;
}

const TEXT_CONTROLS = new Set(['input', 'textarea']);

class VElement extends VNode {
  constructor(doc, localName, ns) {
    super(doc);
    this.nodeType = 1;
    this.namespaceURI = ns;
    this.localName = localName;
    this.tagName = ns === HTML_NS ? localName.toUpperCase() : localName;
    this._attrs = [];
    this.style = new VStyle();
    this._value = null;
    this._checked = null;
    this._indeterminate = false;
    this._selected = null;
    this._sel = [0, 0, 'none'];
    this._rect = null;
    const self = this;
    this.classList = {
      get value() { return self.getAttribute('class') ?? ''; },
      contains: c => (self.getAttribute('class') ?? '').split(/\s+/).includes(c),
      add: (...cs) => { const s = new Set((self.getAttribute('class') ?? '').split(/\s+/).filter(Boolean)); for (const c of cs) s.add(c); self.setAttribute('class', [...s].join(' ')); },
      remove: (...cs) => { const s = (self.getAttribute('class') ?? '').split(/\s+/).filter(c => c && !cs.includes(c)); if (s.length) self.setAttribute('class', s.join(' ')); else self.removeAttribute('class'); },
      toggle: (c, force) => { const has = self.classList.contains(c); const want = force ?? !has; if (want) self.classList.add(c); else self.classList.remove(c); return want; },
    };
  }
  get nodeName() { return this.tagName; }
  #norm(n) { return this.namespaceURI === HTML_NS ? String(n).toLowerCase() : String(n); }
  get attributes() {
    const out = this._attrs.map(a => ({ name: a.name, value: a.value }));
    if (this.style.length) out.push({ name: 'style', value: this.style.cssText });
    return out;
  }
  getAttribute(n) {
    n = this.#norm(n);
    if (n === 'style') return this.style.length ? this.style.cssText : null;
    const a = this._attrs.find(x => x.name === n);
    return a ? a.value : null;
  }
  hasAttribute(n) { return this.getAttribute(n) !== null; }
  setAttribute(n, v) {
    if (!ATTR_NAME.test(String(n))) throw new Error(`InvalidCharacterError: attribute name ${JSON.stringify(n)}`);
    n = this.#norm(n);
    v = String(v);
    if (n === 'style') { this.style.cssText = v; return; }
    const a = this._attrs.find(x => x.name === n);
    if (a) a.value = v; else this._attrs.push({ name: n, value: v });
  }
  removeAttribute(n) {
    n = this.#norm(n);
    if (n === 'style') { this.style.cssText = ''; return; }
    const i = this._attrs.findIndex(x => x.name === n);
    if (i >= 0) this._attrs.splice(i, 1);
  }
  toggleAttribute(n, force) {
    const want = force ?? !this.hasAttribute(n);
    if (want) { if (!this.hasAttribute(n)) this.setAttribute(n, ''); } else this.removeAttribute(n);
    return want;
  }
  get id() { return this.getAttribute('id') ?? ''; }
  set id(v) { this.setAttribute('id', v); }
  get className() { return this.getAttribute('class') ?? ''; }
  set className(v) { this.setAttribute('class', v); }
  get hidden() { return this.hasAttribute('hidden'); }
  set hidden(v) { this.toggleAttribute('hidden', Boolean(v)); }
  get disabled() { return this.hasAttribute('disabled'); }
  set disabled(v) { this.toggleAttribute('disabled', Boolean(v)); }
  get type() { return this.getAttribute('type') ?? ''; }
  set type(v) { this.setAttribute('type', v); }
  get checked() { return this._checked !== null ? this._checked : this.hasAttribute('checked'); }
  set checked(v) { this._checked = Boolean(v); }
  get indeterminate() { return this._indeterminate; }
  set indeterminate(v) { this._indeterminate = Boolean(v); }
  get selected() { return this._selected !== null ? this._selected : this.hasAttribute('selected'); }
  set selected(v) { this._selected = Boolean(v); }
  get multiple() { return this.hasAttribute('multiple'); }
  set multiple(v) { this.toggleAttribute('multiple', Boolean(v)); }
  get required() { return this.hasAttribute('required'); }
  set required(v) { this.toggleAttribute('required', Boolean(v)); }
  get readOnly() { return this.hasAttribute('readonly'); }
  set readOnly(v) { this.toggleAttribute('readonly', Boolean(v)); }
  get noValidate() { return this.hasAttribute('novalidate'); }
  set noValidate(v) { this.toggleAttribute('novalidate', Boolean(v)); }
  get open() { return this.hasAttribute('open'); }
  set open(v) { this.toggleAttribute('open', Boolean(v)); }
  showModal() { this.setAttribute('open', ''); }
  show() { this.setAttribute('open', ''); }
  close() {
    if (!this.open) return;
    this.removeAttribute('open');
    this.dispatchEvent(createEvent('close', { bubbles: false, cancelable: false }));
  }
  get isContentEditable() { return false; }
  get defaultValue() {
    if (this.localName === 'textarea') return this.textContent;
    return this.getAttribute('value') ?? '';
  }
  get value() {
    if (this._value !== null) return this._value;
    return this.localName === 'textarea' ? this.textContent : (this.getAttribute('value') ?? '');
  }
  set value(v) { this._value = String(v ?? ''); const l = this._value.length; this._sel = [l, l, 'none']; }
  get selectionStart() { return TEXT_CONTROLS.has(this.localName) ? this._sel[0] : null; }
  get selectionEnd() { return TEXT_CONTROLS.has(this.localName) ? this._sel[1] : null; }
  get selectionDirection() { return TEXT_CONTROLS.has(this.localName) ? this._sel[2] : null; }
  setSelectionRange(a, b, dir = 'none') {
    if (!TEXT_CONTROLS.has(this.localName)) throw new Error('InvalidStateError: not a text control');
    const l = this.value.length;
    const s = Math.min(Math.max(0, a), l), e = Math.min(Math.max(s, b), l);
    this._sel = [s, e, dir];
  }
  dispatchEvent(ev) {
    const ok = super.dispatchEvent(ev);
    if (ok && ev.type === 'keydown' && ev.key === 'Enter' && this.localName === 'input' && !this.disabled && !ev.defaultPrevented) {
      let p = this.parentElement;
      while (p && p.localName !== 'form') p = p.parentElement;
      if (p) p.dispatchEvent(createEvent('submit', { bubbles: true, cancelable: true }));
    }
    return ok;
  }
  focus() {
    if (!this.isConnected) return;
    const doc = this.ownerDocument;
    const prev = doc._active;
    if (prev === this) return;
    doc._active = this;
    if (prev && prev.isConnected) prev.dispatchEvent(createEvent('blur', { bubbles: false, cancelable: false }));
    this.dispatchEvent(createEvent('focus', { bubbles: false, cancelable: false }));
  }
  blur() {
    const doc = this.ownerDocument;
    if (doc._active !== this) return;
    doc._active = null;
    this.dispatchEvent(createEvent('blur', { bubbles: false, cancelable: false }));
  }
  click() { this.dispatchEvent(createEvent('click')); }
  getBoundingClientRect() {
    const r = this._rect ?? { left: 0, top: 0, width: 0, height: 0 };
    return { ...r, x: r.left, y: r.top, right: r.left + r.width, bottom: r.top + r.height };
  }
  cloneNode(deep = false) {
    const c = new VElement(this.ownerDocument, this.localName, this.namespaceURI);
    c._attrs = this._attrs.map(a => ({ ...a }));
    c.style.cssText = this.style.cssText;
    c._value = this._value;
    c._checked = this._checked;
    c._indeterminate = this._indeterminate;
    c._selected = this._selected;
    if (deep) for (const k of this.childNodes) c.appendChild(k.cloneNode(true));
    return c;
  }
}

class VComment extends VNode {
  constructor(doc, data) { super(doc); this.nodeType = 8; this.nodeName = '#comment'; this.data = String(data); }
  get textContent() { return this.data; }
  cloneNode() { return new VComment(this.ownerDocument, this.data); }
}

class VWindow extends VEventTarget {
  constructor(doc, url) {
    super();
    this.document = doc;
    this._now = 0;
    this.performance = { now: () => this._now };
    const set = u => { const x = new URL(u, this.location?.href ?? url); this.location = { href: x.href, origin: x.origin, protocol: x.protocol, host: x.host, pathname: x.pathname, search: x.search, hash: x.hash }; };
    set(url);
    const entries = [];
    this.history = {
      entries,
      get length() { return entries.length; },
      pushState: (state, _t, u) => { entries.push({ kind: 'push', state, url: String(u) }); if (u !== undefined) set(String(u)); },
      replaceState: (state, _t, u) => { entries.push({ kind: 'replace', state, url: String(u) }); if (u !== undefined) set(String(u)); },
    };
  }
  getComputedStyle(el) {
    return { touchAction: el.style.getPropertyValue('touch-action'), getPropertyValue: k => el.style.getPropertyValue(k) };
  }
}

class VDocument extends VNode {
  constructor(url) {
    super(null);
    this.ownerDocument = null;
    this.nodeType = 9;
    this.nodeName = '#document';
    this._active = null;
    this._hit = null;
    this.defaultView = new VWindow(this, url);
    this.documentElement = this.createElement('html');
    this.head = this.createElement('head');
    this.body = this.createElement('body');
    this.documentElement.appendChild(this.head);
    this.documentElement.appendChild(this.body);
    this.appendChild(this.documentElement);
  }
  get title() {
    const el = this.head.querySelector('title');
    return el ? el.textContent : '';
  }
  set title(v) {
    let el = this.head.querySelector('title');
    if (!el) { el = this.createElement('title'); this.head.appendChild(el); }
    el.textContent = String(v ?? '');
  }
  get baseURI() { return this.defaultView.location.href; }
  get activeElement() { return this._active && this._active.isConnected ? this._active : this.body; }
  createElement(t) { return new VElement(this, String(t).toLowerCase(), HTML_NS); }
  createElementNS(ns, t) { return new VElement(this, String(t), ns === null ? null : String(ns)); }
  createTextNode(d) { return new VText(this, d); }
  createComment(d) { return new VComment(this, d); }
  getElementById(id) { return this.querySelector(`#${id}`); }
  /** Hit testing has no layout; tests install `document._hit = (x, y) => element`. */
  elementFromPoint(x, y) { return typeof this._hit === 'function' ? this._hit(x, y) : null; }
}

/** A deterministic, layout-free DOM with exactly the surface DomRenderer and boot.mjs use. */
export function createDocument({ url = 'http://lakeport.invalid/' } = {}) { return new VDocument(url); }

/* =============================================================================== serializer */

const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);
/** Tags DomRenderer can produce; the serializer refuses anything else (strict, no raw-text elements). */
export const SERIALIZABLE_HTML = new Set([
  'div', 'span', 'header', 'section', 'main', 'aside', 'footer', 'nav', 'article',
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'p', 'code', 'pre',
  'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td',
  'fieldset', 'legend', 'form', 'label', 'select', 'option', 'optgroup',
  'a', 'button', 'input', 'textarea', 'img', 'dialog', 'hr',
]);
export const SERIALIZABLE_SVG = new Set(['svg', 'g', 'defs', 'linearGradient', 'radialGradient', 'clipPath',
  'path', 'circle', 'ellipse', 'rect', 'line', 'polyline', 'polygon', 'stop']);

const checkChars = s => {
  if (/[\u0000]/.test(s)) throw new SsgError('serialize', 'U+0000 cannot be represented in HTML');
  return s;
};
export function escapeText(s) {
  return checkChars(String(s)).replace(/[&<>\r]/g, c => (c === '&' ? '&amp;' : c === '<' ? '&lt;' : c === '\r' ? '&#13;' : '&gt;'));
}
export function escapeAttr(s) {
  return checkChars(String(s)).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

/**
 * Serialize a rendered subtree as HTML. Attribute order is canonical (`data-node` first, then by name);
 * `style` is the canonical cssText; an input's current `value` and a textarea's current value are written
 * as the markup default. HTML-namespace nodes inside `<svg>` (a text node under an icon, say) are omitted,
 * because the HTML parser would break out of foreign content on them; `stats.svgHtmlOmitted` counts them
 * and the hydrating client creates them.
 */
export function serializeNode(node, stats = { svgHtmlOmitted: 0 }, inSvg = false, textIdentity = () => null) {
  if (node.nodeType === 3) {
    if (inSvg) return '';
    const id = textIdentity(node), text = escapeText(node.data);
    return id === null ? text : `<!--lp-text:${id}:start-->${text}<!--lp-text:${id}:end-->`;
  }
  if (node.nodeType === 8) return '';
  if (node.nodeType !== 1) throw new SsgError('serialize', `unexpected node type ${node.nodeType}`);
  const svg = node.namespaceURI === SVG_NS;
  const name = node.localName;
  if (inSvg && !svg) { stats.svgHtmlOmitted++; return ''; }
  if (svg ? !SERIALIZABLE_SVG.has(name) : (node.namespaceURI !== HTML_NS || !SERIALIZABLE_HTML.has(name)))
    throw new SsgError('serialize', `refusing to serialize <${name}> (${node.namespaceURI})`);
  const attrs = node.attributes.filter(a => !(name === 'input' && a.name === 'value'));
  if (name === 'input' && node.value !== '') attrs.push({ name: 'value', value: node.value });
  attrs.sort((a, b) => (a.name === 'data-node' ? -1 : b.name === 'data-node' ? 1 : cmp(a.name, b.name)));
  let out = `<${name}`;
  for (const a of attrs) {
    if (!ATTR_NAME.test(a.name)) throw new SsgError('serialize', `invalid attribute name ${JSON.stringify(a.name)}`);
    out += ` ${a.name}="${escapeAttr(a.value)}"`;
  }
  out += '>';
  if (!svg && VOID.has(name)) return out;
  if (name === 'textarea') {
    const v = node.value;
    return `${out}${v.startsWith('\n') ? '\n' : ''}${escapeText(v)}</textarea>`;
  }
  for (const c of node.childNodes) out += serializeNode(c, stats, inSvg || svg, textIdentity);
  return `${out}</${name}>`;
}

export function serializeChildren(el, stats = { svgHtmlOmitted: 0 }, textIdentity = () => null) {
  let out = '';
  for (const c of el.childNodes) out += serializeNode(c, stats, el.namespaceURI === SVG_NS, textIdentity);
  return out;
}

/* =============================================================================== parser */

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };
export function decodeEntities(s) {
  return s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[A-Za-z]+);/g, (m, e) => {
    if (e[0] === '#') {
      const cp = e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(cp) && cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : m;
    }
    return ENTITIES[e] ?? m;
  });
}
const RAW_TEXT = new Set(['script', 'style', 'noscript', 'textarea', 'title']);
const ATTR_RE = /\s*([^\s"'>\/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/y;
const SVG_TAG_CASE = Object.freeze({
  svg: 'svg',
  lineargradient: 'linearGradient',
  radialgradient: 'radialGradient',
  clippath: 'clipPath',
});
const SVG_ATTR_CASE = Object.freeze({
  viewbox: 'viewBox',
  gradientunits: 'gradientUnits',
  clippathunits: 'clipPathUnits',
  gradienttransform: 'gradientTransform',
});

/**
 * Parse HTML into `parent` (a virtual element), enough for the pages this tool writes and for tests that
 * play the browser's part when loading them: elements, attributes, text, entities, comments, void and raw
 * text elements, and the SVG namespace for `<svg>` subtrees. Not a general HTML5 parser.
 */
export function parseHtmlInto(parent, html) {
  const doc = parent.ownerDocument;
  const stack = [parent];
  let i = 0;
  const top = () => stack[stack.length - 1];
  while (i < html.length) {
    const lt = html.indexOf('<', i);
    const end = lt < 0 ? html.length : lt;
    if (end > i) {
      const text = decodeEntities(html.slice(i, end));
      if (text) top().appendChild(doc.createTextNode(text));
      i = end;
      continue;
    }
    if (html.startsWith('<!--', i)) { const j = html.indexOf('-->', i + 4); top().appendChild(doc.createComment(html.slice(i + 4, j < 0 ? html.length : j))); i = j < 0 ? html.length : j + 3; continue; }
    if (html.startsWith('<!', i)) { const j = html.indexOf('>', i); i = j < 0 ? html.length : j + 1; continue; }
    if (html[i + 1] === '/') {
      const j = html.indexOf('>', i);
      const name = html.slice(i + 2, j).trim();
      for (let k = stack.length - 1; k > 0; k--) {
        if (stack[k].localName.toLowerCase() === name.toLowerCase()) { stack.length = k; break; }
      }
      i = j + 1;
      continue;
    }
    const m = /^<([A-Za-z][A-Za-z0-9-]*)/.exec(html.slice(i, i + 64));
    if (!m) { top().appendChild(doc.createTextNode('<')); i++; continue; }
    const name = m[1];
    i += m[0].length;
    const parentNs = top().namespaceURI;
    const lname = name.toLowerCase();
    const svg = lname === 'svg' || parentNs === SVG_NS;
    const svgTag = SVG_TAG_CASE[lname] ?? name;
    const el = svg ? doc.createElementNS(SVG_NS, svgTag) : doc.createElement(name);
    let selfClose = false;
    for (;;) {
      while (/\s/.test(html[i] ?? '')) i++;
      if (html[i] === '>') { i++; break; }
      if (html.startsWith('/>', i)) { selfClose = true; i += 2; break; }
      ATTR_RE.lastIndex = i;
      const a = ATTR_RE.exec(html);
      if (!a || a[0].length === 0) throw new SsgError('parse', `bad attribute at ${i}`);
      const attrName = svg ? (SVG_ATTR_CASE[a[1].toLowerCase()] ?? a[1]) : a[1];
      el.setAttribute(attrName, decodeEntities(a[2] ?? a[3] ?? a[4] ?? ''));
      i = ATTR_RE.lastIndex;
    }
    top().appendChild(el);
    if (!svg && RAW_TEXT.has(lname)) {
      const close = html.toLowerCase().indexOf(`</${lname}`, i);
      let raw = html.slice(i, close < 0 ? html.length : close);
      if (lname === 'textarea' || lname === 'title') raw = decodeEntities(raw);
      if (lname === 'textarea' && raw.startsWith('\n')) raw = raw.slice(1);
      if (raw) el.appendChild(doc.createTextNode(raw));
      i = close < 0 ? html.length : html.indexOf('>', close) + 1;
      continue;
    }
    if (selfClose || (!svg && VOID.has(lname))) continue;
    stack.push(el);
  }
  return parent;
}

/** Load a full page into a fresh virtual document (head and body children), as a browser would. */
export function loadPage(html, { url = 'http://lakeport.invalid/' } = {}) {
  const doc = createDocument({ url });
  const head = /<head[^>]*>([\s\S]*?)<\/head>/i.exec(html);
  const body = /<body[^>]*>([\s\S]*?)<\/body>/i.exec(html);
  if (head) parseHtmlInto(doc.head, head[1]);
  if (body) parseHtmlInto(doc.body, body[1]);
  return doc;
}

/* =============================================================================== routes */

/** Mirror of `Project.validateSsgRoute` (Lean): `/`-rooted, [A-Za-z0-9/-_.~], no `..`, `//` or `.` segments. */
export function normalizeRoute(r) {
  if (typeof r !== 'string') throw new SsgError('route', `route ${JSON.stringify(r)} is not a string`);
  if (!r.startsWith('/')) throw new SsgError('route', `route '${r}' must start with '/'`);
  if (r.includes('..')) throw new SsgError('route', `route '${r}' must not contain '..'`);
  if (r.includes('//')) throw new SsgError('route', `route '${r}' must not contain '//'`);
  const bad = /[^A-Za-z0-9/\-_.~]/.exec(r);
  if (bad) throw new SsgError('route', `route '${r}' contains unsupported character '${bad[0]}' (allowed: A-Z a-z 0-9 / - _ . ~)`);
  const norm = r !== '/' && r.endsWith('/') ? r.slice(0, -1) : r;
  if (norm.split('/').includes('.')) throw new SsgError('route', `route '${r}' must not contain '.' segments`);
  return norm;
}

export function routeFile(route) { return route === '/' ? 'index.html' : `${route.slice(1)}/index.html`; }

function parseRouteList(name, raw) {
  if (raw === undefined || raw === null) return [];
  let v = raw;
  if (typeof raw === 'string') {
    try { v = JSON.parse(raw); } catch (e) { throw new SsgError('usage', `${name} is not JSON: ${e.message}`); }
  }
  if (!Array.isArray(v)) throw new SsgError('usage', `${name} must be a JSON array of strings`);
  const out = [];
  for (const r of v) { const n = normalizeRoute(r); if (!out.includes(n)) out.push(n); }
  return out;
}

/* =============================================================================== page assembly */

const sha256 = b => createHash('sha256').update(b).digest('hex');
const ROOT_RE = /<div id="lakeport-root"([^>]*)>\s*<\/div>/g;
const CONFIG_RE = /(<script type="application\/json" id="lakeport-config"[^>]*>)([\s\S]*?)(<\/script>)/;

export function readShellConfig(shell) {
  const m = CONFIG_RE.exec(shell);
  if (!m) throw new SsgError('shell', 'index.html has no <script type="application/json" id="lakeport-config">');
  try { return JSON.parse(m[2]); } catch (e) { throw new SsgError('shell', `lakeport-config is not JSON: ${e.message}`); }
}

const absolutize = v => (typeof v === 'string' && v.startsWith('./') ? v.slice(1)
  : Array.isArray(v) ? v.map(absolutize)
  : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, absolutize(x)])) : v);

/** Make `./x` asset references absolute (`/x`) so slices in nested directories resolve them. */
export function absolutizeShell(shell) {
  let html = shell
    .replace(/(\b(?:href|src)\s*=\s*["'])\.\//g, '$1/')
    .replace(/(\bfrom\s*["'])\.\//g, '$1/')
    .replace(/(\bimport\s*\(\s*["'])\.\//g, '$1/');
  html = html.replace(CONFIG_RE, (_m, open, json, close) => {
    const cfg = absolutize(JSON.parse(json));
    return open + JSON.stringify(cfg).replace(/</g, '\\u003c') + close;
  });
  return html;
}

const dropLines = (html, re) => html
  .replace(new RegExp(`^[ \\t]*(?:${re.source})[ \\t]*\\r?\\n?`, 'gim'), '')
  .replace(new RegExp(re.source, 'gi'), '');

/** Remove everything that would load or run JS/Wasm; the page keeps HTML + CSS only. */
export function stripToStatic(html) {
  let out = html;
  out = dropLines(out, /<script\b[^>]*>[\s\S]*?<\/script>/i);
  out = dropLines(out, /<link\b[^>]*\brel="modulepreload"[^>]*>/i);
  out = dropLines(out, /<link\b[^>]*\brel="preload"[^>]*\.(?:wasm|m?js)"[^>]*>/i);
  out = dropLines(out, /<link\b[^>]*\bas="fetch"[^>]*application\/wasm[^>]*>/i);
  out = dropLines(out, /<noscript\b[^>]*>[\s\S]*?<\/noscript>/i);
  out = dropLines(out, /<div id="lakeport-status"[^>]*>[\s\S]*?<\/div>/i);
  return out;
}

/**
 * Zero-JS gate for static-only pages, over tags only (page text may mention ".wasm" freely): no
 * script/iframe/object/embed element, no modulepreload or preload of JS/Wasm, no src/href/data/action URL
 * ending in .js/.mjs/.wasm, no inline on* handler, no javascript: URL. Returns the offending tags.
 */
export function staticViolations(html) {
  const out = [];
  const exec = /\.(?:m?js|wasm)(?:[?#].*)?$/i;
  for (const m of html.matchAll(/<([A-Za-z][A-Za-z0-9-]*)\b((?:[^>"']|"[^"]*"|'[^']*')*)>/g)) {
    const tag = m[1].toLowerCase();
    const attrs = new Map();
    const re = new RegExp(ATTR_RE.source, 'y');
    let i = 0;
    const src = m[2];
    while (i < src.length) {
      while (/[\s/]/.test(src[i] ?? '')) i++;
      if (i >= src.length) break;
      re.lastIndex = i;
      const a = re.exec(src);
      if (!a || !a[0].length) break;
      attrs.set(a[1].toLowerCase(), a[2] ?? a[3] ?? a[4] ?? '');
      i = re.lastIndex;
    }
    let bad = ['script', 'iframe', 'object', 'embed', 'frame', 'applet'].includes(tag);
    for (const [k, v] of attrs) {
      if (k.startsWith('on')) bad = true;
      if (['src', 'href', 'data', 'action', 'formaction'].includes(k) && (exec.test(v.trim()) || /^\s*javascript:/i.test(v))) bad = true;
      if (k === 'rel' && /\bmodulepreload\b/i.test(v)) bad = true;
      if (k === 'type' && /application\/wasm/i.test(v)) bad = true;
    }
    if (bad) out.push(m[0].slice(0, 120));
  }
  return out;
}

const HEAD_RE = /(<head\b[^>]*>)([\s\S]*?)(<\/head>)/i;
const TITLE_RE = /<title\b[^>]*>[\s\S]*?<\/title>/i;
const TITLE_ALL_RE = /<title\b[^>]*>[\s\S]*?<\/title>/gi;

function applyHeadTitle(html, title) {
  if (typeof title !== 'string') return html;
  const tag = `<title>${escapeText(title)}</title>`;
  if (HEAD_RE.test(html)) {
    return html.replace(HEAD_RE, (_m, open, inner, close) => {
      if (TITLE_RE.test(inner)) {
        let replaced = false;
        const nextInner = inner.replace(TITLE_ALL_RE, () => {
          if (replaced) return '';
          replaced = true;
          return tag;
        });
        return `${open}${nextInner}${close}`;
      }
      return `${open}${inner}${tag}${close}`;
    });
  }
  return html;
}

export function composePage(shell, route, markup, staticOnly, title = null) {
  let html = absolutizeShell(shell);
  html = applyHeadTitle(html, title);
  const roots = [...html.matchAll(ROOT_RE)];
  if (roots.length !== 1) throw new SsgError('shell', `index.html must contain exactly one empty <div id="lakeport-root"></div> (found ${roots.length})`);
  if (roots[0][1].includes(SSG_ROUTE_ATTR)) throw new SsgError('shell', 'the shell root is already pre-rendered');
  html = html.replace(ROOT_RE, (_m, attrs) =>
    `<div id="lakeport-root"${attrs} ${SSG_ROUTE_ATTR}="${escapeAttr(route)}"${staticOnly ? ` ${STATIC_ATTR}="true"` : ''}>${markup}</div>`);
  if (staticOnly) {
    html = stripToStatic(html);
    const bad = staticViolations(html);
    if (bad.length) throw new SsgError('staticOnly', `static-only page ${route} still references JS/Wasm: ${JSON.stringify(bad.slice(0, 3))}`);
  } else {
    html = html.replace(/<div id="lakeport-status"(?![^>]*\bhidden\b)/, '<div id="lakeport-status" hidden');
  }
  return html;
}

/* =============================================================================== rendering */

const isClient = m => m && typeof m.dispatch === 'function' && typeof m.init === 'function' &&
  typeof m.dispose === 'function' && !m._lp_dispatch && !m.lp_dispatch;
const never = () => new Promise(() => {});

/**
 * Render one route with a fresh Wasm instance and session. The navigate rule is boot.mjs's: after
 * initialize, a routed app (one exposing a typed router location) is sent `NAMED_NAVIGATE(route)` unless the
 * route is `/` or already the current URL. Host effects are captured but never run.
 */
export async function renderRoute(factory, config, route, { log = () => {} } = {}) {
  const raw = await factory({ print: s => log(`[wasm] ${s}`), printErr: s => log(`[wasm] ${s}`) });
  const client = isClient(raw) ? raw : attachRuntime(raw);
  const cfg = { ...config, hmr: false, maxActionLog: 0, kvStore: new Map(), fetchImpl: never, clipboardImpl: never, hapticImpl: () => {} };
  const session = new LakeportSession({ client, container: null, document: null, config: { ...cfg, ssgOffline: true }, schedule: () => {} });
  try {
    const r = session.start();
    if (r.class !== 'installed' || session.terminal)
      throw new SsgError('init', `${route}: initialize did not install (${session.terminal?.reason ?? r.class})`);
    const initialUrl = session.currentUrl();
    let navigated = false;
    if (route !== '/') {
      if (initialUrl === null)
        throw new SsgError('router', `${route}: the app reflects no typed router location (no LakeportRouter shell), so only "/" can be pre-rendered`);
      if (route !== initialUrl) {
        client.activateDeferred?.(1);
        const n = session.navigate(route);
        navigated = true;
        if (n.class !== 'installed' || session.terminal) {
          const why = session.terminal?.reason ?? n.class;
          const detail = n.result?.error?.message ?? (n.reject ? JSON.stringify(n.reject) : '');
          throw new SsgError('navigate', `${route}: NAMED_NAVIGATE (3) did not install (${why}${detail ? `; ${detail}` : ''})`);
        }
      }
    }
    const doc = createDocument({ url: `http://lakeport.invalid${route}` });
    const container = doc.createElement('div');
    container.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(container);
    session.attachRenderer(container, { replayEdits: false });
    if (session.terminal) throw new SsgError('render', `${route}: render failed (${session.terminal.reason})`);
    const stats = { svgHtmlOmitted: 0 };
    const markup = serializeChildren(container, stats, node => session.renderer.textIdentity(node));
    return { markup, nodes: session.renderer.nodes.size, initialUrl, resolvedUrl: session.currentUrl(), title: session.currentTitle(), navigated,
      effectsDeferred: session.stats.commands, svgHtmlOmitted: stats.svgHtmlOmitted,
      mount: session.mirror.roots().flatMap(root=>session.mirror.preorder(root.id)).map(n=>({id:n.id,type:n.type,parent:n.parent,children:n.children,props:n.props?.wire??null,physicalValue:n.value??null})) };
  } finally {
    try { session.dispose('ssg'); } catch { /* instance already retired */ }
  }
}

function insideDir(root, rel) {
  const abs = resolve(root, rel);
  const r = relative(root, abs);
  return r && !r.startsWith('..') && !isAbsolute(r) ? abs : null;
}

/**
 * Pre-render `routes` ∪ `staticOnlyRoutes` into `distDir`. Renders every route before writing anything.
 * Returns the summary object printed by the CLI.
 */
export async function prerender({ distDir, routes = [], staticOnlyRoutes = [], shellPath = null, log = () => {} }) {
  if (!distDir) throw new SsgError('usage', '--dist-dir is required');
  const dist = resolve(distDir);
  if (!existsSync(dist) || !statSync(dist).isDirectory()) throw new SsgError('dist', `${dist} is not a directory`);
  const main = parseRouteList('--routes', routes);
  const statics = parseRouteList('--static-only-routes', staticOnlyRoutes);
  const all = [...main];
  for (const r of statics) if (!all.includes(r)) all.push(r);
  if (all.length === 0) all.push('/');
  const shellFile = shellPath ? resolve(shellPath) : join(dist, 'index.html');
  if (!existsSync(shellFile)) throw new SsgError('shell', `${shellFile} does not exist`);
  const shell = readFileSync(shellFile, 'utf8');
  if (shell.includes(SSG_ROUTE_ATTR) || shell.includes(STATIC_ATTR))
    throw new SsgError('shell', `${shellFile} is already a pre-rendered page; rebuild dist/web or pass --shell <pristine index.html>`);
  const config = readShellConfig(shell);
  const wasmJs = join(dist, 'wasm/app_lp2.js');
  const wasmBin = join(dist, 'wasm/app_lp2.wasm');
  for (const f of [wasmJs, wasmBin]) if (!existsSync(f)) throw new SsgError('wasm', `${f} is missing; SSG renders only from the compiled Lean Wasm`);
  const wasmBytes = readFileSync(wasmBin);
  const mod = await import(pathToFileURL(wasmJs).href);
  const factory = mod.default ?? mod.createLakeportRuntime;
  if (typeof factory !== 'function') throw new SsgError('wasm', `${wasmJs} does not export a module factory`);

  const pages = [];
  for (const route of all) {
    const staticOnly = statics.includes(route);
    const file = routeFile(route);
    const target = insideDir(dist, file);
    if (!target) throw new SsgError('route', `${route}: output ${file} escapes ${dist}`);
    for (let d = dirname(target); d !== dist && d.startsWith(dist + sep); d = dirname(d)) {
      if (existsSync(d) && !statSync(d).isDirectory()) throw new SsgError('route', `${route}: ${relative(dist, d)} exists and is not a directory`);
    }
    const r = await renderRoute(factory, config, route, { log });
    const html = composePage(shell, route, r.markup, staticOnly, r.title);
    pages.push({ route, file, staticOnly, html, ...r });
  }

  const entries = pages.map(p => ({ route: p.route, file: p.file, staticOnly: p.staticOnly, bytes: Buffer.byteLength(p.html), nodes: p.nodes }));
  const manifest = {
    version: 2, wireSchema: 3,
    mode: 'ssg',
    routes: entries,
    wasm: { file: 'wasm/app_lp2.wasm', bytes: wasmBytes.length, sha256: sha256(wasmBytes) },
    shell: { sha256: sha256(shell) },
    pages: pages.map(p => ({ route: p.route, sha256: sha256(p.html), initialUrl: p.initialUrl, resolvedUrl: p.resolvedUrl,
      title: p.title, mount:p.mount, navigated: p.navigated, effectsDeferred: p.effectsDeferred, svgHtmlOmitted: p.svgHtmlOmitted,
      js: p.staticOnly ? 'none' : 'hydrate' })),
  };
  for (const p of pages) {
    const target = join(dist, p.file);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, p.html);
  }
  writeFileSync(join(dist, MANIFEST_FILE), JSON.stringify(manifest, null, 1) + '\n');
  return { ok: true, routes: entries, manifest: MANIFEST_FILE };
}

/* =============================================================================== CLI */

const USAGE = `usage: ssg-prerender.mjs --dist-dir <dist/web> [--routes '<JSON array>'] [--static-only-routes '<JSON array>'] [--shell <index.html>]`;

export function parseArgs(argv) {
  const opts = {};
  const keys = { '--dist-dir': 'distDir', '--routes': 'routes', '--static-only-routes': 'staticOnlyRoutes', '--shell': 'shellPath' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--help' || a === '-h') { opts.help = true; continue; }
    const eq = a.indexOf('=');
    const k = eq > 0 ? a.slice(0, eq) : a;
    if (!(k in keys)) throw new SsgError('usage', `unknown argument ${a}\n${USAGE}`);
    const v = eq > 0 ? a.slice(eq + 1) : argv[++i];
    if (v === undefined) throw new SsgError('usage', `${k} needs a value\n${USAGE}`);
    opts[keys[k]] = v;
  }
  return opts;
}

async function cli() {
  let opts;
  try { opts = parseArgs(process.argv.slice(2)); }
  catch (e) { process.stderr.write(`ssg-prerender: ${e.message}\n`); process.exitCode = 2; return; }
  if (opts.help) { process.stderr.write(USAGE + '\n'); return; }
  try {
    const summary = await prerender({ ...opts, log: s => process.stderr.write(s + '\n') });
    process.stdout.write(JSON.stringify(summary) + '\n');
  } catch (e) {
    process.stderr.write(`ssg-prerender: ${e.code ?? e.name ?? 'error'}: ${e.message}\n`);
    if (!(e instanceof SsgError) && e?.stack) process.stderr.write(e.stack + '\n');
    process.exitCode = e?.code === 'usage' ? 2 : 1;
  }
}

// Node resolves module URLs through symlinks. Compare actual files so a linked
// CLI resource still runs its entry point instead of exiting successfully empty.
if (process.argv[1]) {
  let main = false;
  try { main = realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url)); }
  catch { /* Imported module with a non-file argv[1] is not a CLI invocation. */ }
  if (main) await cli();
}
