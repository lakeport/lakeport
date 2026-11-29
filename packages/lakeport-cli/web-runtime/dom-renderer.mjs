import { elementNodeFields, elementAllowsChildren, semanticMountKey, SVG_ATTRIBUTE_NAMES, svgAttributeName } from './element.mjs';
/** Trusted DOM adapter for canonical schema3 semantic operations.
 * Browser CSS/layout is platform-owned. C owns acceptance and semantic state;
 * DOM capability refusal or hook exceptions can leave physical state partial.
 */
const CONTAINER_TAGS = new Set([
  'div', 'span', 'header', 'section', 'main', 'aside', 'footer', 'nav',
  'h1', 'h2', 'h3', 'p',
  'article', 'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td',
  'h4', 'h5', 'h6', 'code', 'pre', 'fieldset', 'legend'
]);
const NATIVE_INTERACTIVE_TAGS = new Set(['button', 'a', 'input', 'textarea', 'select', 'option', 'form', 'dialog']);
const RESERVED_DATA = new Set(['node', 'dragging', 'drag-over', 'lp-native-mounted', 'focus-visible']);
export const DRAG_MIME = 'application/x-lakeport-drag';
export const SVG_NS = 'http://www.w3.org/2000/svg';
export const SSG_ROUTE_ATTR = 'data-lp-ssg-route';
export const HYDRATED_ATTR = 'data-lp-hydrated';
export const DEFAULT_VIEWBOX = '0 0 24 24';
export const SVG_CONTAINER_SHAPES = Object.freeze(['g', 'defs', 'linearGradient', 'radialGradient', 'clipPath']);
export const SVG_LEAF_SHAPES = Object.freeze(['path', 'circle', 'ellipse', 'rect', 'line', 'polyline', 'polygon', 'stop']);
export const SVG_SHAPES = Object.freeze([...SVG_CONTAINER_SHAPES, ...SVG_LEAF_SHAPES]);
const SHAPE_SET = new Set(SVG_SHAPES);
const isSvgTag = t => t === 'svg' || SHAPE_SET.has(t);
const CREATE_KIND = Object.freeze({ createElement: 'element', createText: 'text' });
const LONG_PRESS_MS = 280;
const MOVE_SLOP_PX = 10;
export const DRAG_SLOP_PX = 5;

const activeRenderersByDoc = new WeakMap();
const handledDocumentKeyEvents = new WeakSet();

function registerDocumentRenderer(doc, renderer) {
  if (!doc || typeof doc !== 'object') return;
  let set = activeRenderersByDoc.get(doc);
  if (!set) {
    set = new Set();
    activeRenderersByDoc.set(doc, set);
  }
  set.add(renderer);
}

function unregisterDocumentRenderer(doc, renderer) {
  const set = doc && typeof doc === 'object' ? activeRenderersByDoc.get(doc) : null;
  if (!set) return;
  set.delete(renderer);
  if (set.size === 0) activeRenderersByDoc.delete(doc);
}

function isEditableKeyTarget(target) {
  if (!target || typeof target !== 'object') return false;
  const checkEl = el => {
    if (!el || typeof el !== 'object') return false;
    if (el.isContentEditable) return true;
    const ce = el.getAttribute?.('contenteditable');
    if (ce !== null && ce !== undefined && String(ce).toLowerCase() !== 'false') return true;
    const tag = String(el.localName ?? el.tagName ?? '').toLowerCase();
    return tag === 'input' || tag === 'textarea' || tag === 'select';
  };
  if (checkEl(target)) return true;
  for (let cur = target.parentNode; cur && cur.nodeType === 1; cur = cur.parentNode) {
    if (cur.isContentEditable) return true;
    const ce = cur.getAttribute?.('contenteditable');
    if (ce !== null && ce !== undefined && String(ce).toLowerCase() !== 'false') return true;
  }
  return false;
}

function keyEventAccepted(res) {
  if (res === true) return true;
  if (res && typeof res === 'object' && 'class' in res) {
    return res.class === 'installed' && res.message?.header?.outcome !== 'noCommit';
  }
  return false;
}

function keyEventPayload(e) {
  return {
    key: String(e.key ?? ''),
    code: String(e.code ?? ''),
    repeat: Boolean(e.repeat),
    modifiers: {
      shift: Boolean(e.shiftKey),
      control: Boolean(e.ctrlKey),
      alt: Boolean(e.altKey),
      meta: Boolean(e.metaKey),
    },
  };
}

export class NativeViewRegistry {
  #views = new Map();

  register(viewType, viewDef) {
    const key = String(viewType ?? '');
    if (!key || typeof viewDef?.mount !== 'function') {
      throw new TypeError('NativeViewRegistry.register expects (viewType, { mount(el, props), update?, dispose? (or legacy unmount?) })');
    }
    for (const hook of ['update', 'dispose', 'unmount']) {
      if (viewDef[hook] != null && typeof viewDef[hook] !== 'function') {
        throw new TypeError(`NativeViewRegistry ${hook} must be a function`);
      }
    }
    this.#views.set(key, viewDef);
    return () => {
      if (this.#views.get(key) === viewDef) this.#views.delete(key);
    };
  }

  unregister(viewType) {
    return this.#views.delete(String(viewType ?? ''));
  }

  get(viewType) {
    return this.#views.get(String(viewType ?? '')) ?? null;
  }

  has(viewType) {
    return this.#views.has(String(viewType ?? ''));
  }

  clear() {
    this.#views.clear();
  }

  entries() {
    return this.#views.entries();
  }
}

export function createNativeViewRegistry() {
  return new NativeViewRegistry();
}

export const globalNativeViewRegistry = (globalThis.__LAKEPORT_NATIVE_VIEWS__ instanceof NativeViewRegistry)
  ? globalThis.__LAKEPORT_NATIVE_VIEWS__
  : (globalThis.__LAKEPORT_NATIVE_VIEWS__ = new NativeViewRegistry());

export function registerNativeView(viewType, viewDef) {
  return globalNativeViewRegistry.register(viewType, viewDef);
}

export function unregisterNativeView(viewType) {
  return globalNativeViewRegistry.unregister(viewType);
}

export function resolveImgSrc(raw) {
  const s = String(raw ?? '');
  if (!s) return '';
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(s) || s.startsWith('/') || s.startsWith('./') || s.startsWith('../')) {
    return s;
  }
  return s.startsWith('assets/') ? '/' + s : '/assets/' + s;
}

function initOf(op) {
  switch (op.type) {
    case 'createElement': return {...elementNodeFields(op.props), ...(op.physicalValue === undefined ? {} : {value:op.physicalValue})};
    case 'createText': return { value: op.value };
    default: throw new Error('unsupported creation operation');
  }
}

// A detached physical-policy projection for select controls only. It receives
// canonical writes and moves, never copies live selectedness. Native option
// normalization remains browser-owned, just as it is for the published tree.
class SelectHandoffProjection {
  constructor(document) { this.document = document; this.nodes = new Map(); this.realByShadow = new WeakMap(); }
  clear() { this.nodes.clear(); this.realByShadow = new WeakMap(); }
  paint(node, forceValueWrite = false) {
    const c = node.props?.content;
    if (!['select', 'option', 'optgroup'].includes(c?.kind)) return;
    let entry = this.nodes.get(node.id);
    if (!entry) {
      const shadow = this.document.createElement(c.kind);
      entry = { shadow, real: node.el };
      this.nodes.set(node.id, entry); this.realByShadow.set(shadow, node.el);
    }
    const el = entry.shadow;
    if (c.kind === 'select') {
      if (Boolean(el.multiple) !== Boolean(c.multiple)) el.multiple = Boolean(c.multiple);
      el.disabled = !node.enabled;
      if (forceValueWrite || el.value !== c.value) el.value = c.value;
    } else if (c.kind === 'option') {
      if (el.getAttribute('value') !== c.value) el.setAttribute('value', c.value);
      el.value = c.value; el.selected = Boolean(c.selected);
      if (c.selected) el.setAttribute('selected', ''); else el.removeAttribute('selected');
      el.disabled = Boolean(c.disabled || !node.enabled);
    } else {
      el.setAttribute('label', c.label);
      el.disabled = Boolean(c.disabled || !node.enabled);
    }
  }
  flush(node, forceValueWrite = false) {
    const el = this.nodes.get(node.id)?.shadow;
    if (el && (forceValueWrite || el.value !== node.props.content.value)) el.value = node.props.content.value;
  }
  place(node, parent) {
    const child = this.nodes.get(node.id)?.shadow;
    if (!child) return;
    const container = parent && this.nodes.get(parent.id)?.shadow;
    if (!container) { child.remove(); return; }
    const pos = parent.lpChildren.indexOf(node.id);
    const next = parent.lpChildren.slice(pos + 1).map(id => this.nodes.get(id)?.shadow)
      .find(el => el?.parentNode === container) ?? null;
    // Match the renderer's no-op move; avoid inventing an option reinsertion.
    if (child.parentNode === container && child.nextSibling === next) return;
    container.insertBefore(child, next);
  }
  remove(id) { this.nodes.get(id)?.shadow.remove(); this.nodes.delete(id); }
  options(el) {
    if (el.options !== undefined) return Array.from(el.options);
    const out = [], stack = Array.from(el.childNodes ?? []).reverse();
    while (stack.length) {
      const n = stack.pop();
      if (n.localName === 'option') out.push(n);
      else stack.push(...Array.from(n.childNodes ?? []).reverse());
    }
    return out;
  }
  matches(node) {
    const shadow = this.nodes.get(node.id)?.shadow;
    if (!shadow || String(node.el.value ?? '') !== String(shadow.value ?? '')) return false;
    const actual = this.options(node.el), expected = this.options(shadow);
    return actual.length === expected.length && actual.every((el, i) =>
      el === this.realByShadow.get(expected[i]) &&
      Boolean(el.selected) === Boolean(expected[i].selected) &&
      String(el.value ?? '') === String(expected[i].value ?? ''));
  }
  canMigrateSelection(node) {
    const shadow = this.nodes.get(node.id)?.shadow;
    if (!shadow) return false;
    const actual = this.options(node.el), expected = this.options(shadow);
    return actual.length === expected.length && actual.every((el, i) =>
      el === this.realByShadow.get(expected[i]) &&
      String(el.value ?? '') === String(expected[i].value ?? ''));
  }
}

export class DomRenderer {
  #selectHandoff;
  #rootListeners = [];
  #lastModality = 'pointer';
  #pendingFocus = [];
  #pendingDialogs = [];
  #pendingSelects = [];
  #suppressMoveFocusEvents = false;
  #staging = false;
  #documentKeyPriority = null;
  constructor(container, { document = container?.ownerDocument ?? globalThis.document, onPress = () => {},
    onInput = () => {}, onDrop = () => {}, onElementEvent = null, onCompositionEnd = null, onWarning = () => {},
    nativeViews = null, ssgMode = false, staging = false, documentKeyPriority = null } = {}) {
    if (!container) throw new TypeError('DomRenderer needs a container element');
    this.container = container;
    this.document = document;
    this.#selectHandoff = new SelectHandoffProjection(document);
    this.window = document.defaultView ?? globalThis;
    this.onPress = onPress;
    this.onInput = onInput;
    this.onElementEvent = onElementEvent;
    this.onCompositionEnd = onCompositionEnd;
    this.onDrop = onDrop;
    this.onWarning = onWarning;
    this.nativeViews = nativeViews;
    this.ssgMode = Boolean(ssgMode);
    this.#staging = Boolean(staging);
    this.#documentKeyPriority = typeof documentKeyPriority === 'function' ? documentKeyPriority : null;
    this.nodes = new Map();
    this.byDomId = new Map();
    this.identities = new WeakMap();
    this.flipNodes = new Map();
    this.drag = null;
    this.gesture = null;
    this.over = null;
    this.suppressClickUntil = 0;
    this.lastHydration = null;
    this.stats = { commits: 0, created: 0, removed: 0, styled: 0, retagged: 0, moved: 0, movedAtomic: 0, movedFallback: 0, movedFallbackAnchored: 0, hydrated: 0, hydratedEmptyTextAnchors: 0, staleRemoved: 0,
      drops: 0, pointerDrags: 0 };
    this.#listen();
  }

  reset() {
    this.#cancelGesture();
    this.#endDrag();
    for (const n of this.nodes.values()) {
      this.#disposeNativeInstance(n);
      n.el.remove();
    }
    this.nodes.clear();
    this.#selectHandoff.clear();
    this.byDomId.clear();
    this.flipNodes.clear();
    this.#pendingFocus.length = 0;
    this.#pendingDialogs.length = 0;
    this.#pendingSelects.length = 0;
  }

  #unlisten() {
    unregisterDocumentRenderer(this.document, this);
    for (const [target,type,listener] of this.#rootListeners) target.removeEventListener(type,listener);
    this.#rootListeners.length=0;
  }

  /** Bind a privately built tree to its final container before publication.
   * No native view is reconstructed here; its captured ownership moves intact. */
  rebindContainer(container) {
    this.#unlisten(); this.#staging = false; this.container=container; this.#listen();
  }

  dispose() { this.#unlisten(); this.reset(); }

  /** Programmatically focus an element by its `a11y.id` / DOM `id`. */
  focus(id) {
    if (typeof id !== 'string' || !id) return false;
    const node = this.byDomId.get(id);
    const el = node?.el ?? this.document?.getElementById?.(id) ?? null;
    if (!el || typeof el.focus !== 'function') return false;
    try { el.focus(); return true; } catch { return false; }
  }

  /** Programmatically blur an element by its `a11y.id` / DOM `id`. */
  blur(id) {
    if (typeof id !== 'string' || !id) return false;
    const node = this.byDomId.get(id);
    const el = node?.el ?? this.document?.getElementById?.(id) ?? null;
    if (!el || typeof el.blur !== 'function') return false;
    try { el.blur(); return true; } catch { return false; }
  }

  #flushPostCommit() {
    const selects = this.#pendingSelects.splice(0);
    for (const n of selects) {
      if (this.nodes.get(n.id) === n && n.props?.content.kind === 'select') {
        const written = n.el.value !== n.props.content.value;
        if (written) n.el.value = n.props.content.value;
        this.#selectHandoff.flush(n, written);
      }
    }
    const dialogs = this.#pendingDialogs.splice(0);
    for (const n of dialogs) {
      if (this.nodes.get(n.id) === n && n.props?.content.kind === 'dialog') {
        this.#syncDialog(n);
      }
    }
    const cmds = this.#pendingFocus.splice(0);
    if (!this.ssgMode) {
      for (const cmd of cmds) {
        if (cmd.kind === 'focus') this.focus(cmd.targetId);
        else if (cmd.kind === 'blur') this.blur(cmd.targetId);
      }
    }
  }

  // Setting a detached clone invokes the same native value sanitizer without
  // changing the live control's value, selection, or dirty state.
  #sanitizedInputValue(el, raw) {
    const value = String(raw ?? '');
    if (typeof el?.cloneNode !== 'function') return value;
    const projected = el.cloneNode(false);
    projected.value = value;
    return String(projected.value ?? '');
  }

  // These are physical control observations, not application decisions. A full
  // code-generation tree replacement needs an explicit input-state handoff;
  // keep the live tree while composition or an unreported edit is outstanding.
  // Compare against the latest Lean-committed value (`node.props.content.value`)
  // rather than `node.value` alone: when Lean accepts an observed input edit,
  // canonical `setElement` uses `valueWrite = [0]` (preserve) so `node.value`
  // stays at the last renderer-written value even though `el.value` is already
  // committed in Lean state.
  #nodeHasUnmigratedInputState(node) {
    if (this.#contentKind(node) === 'input') {
      const content = node.props?.content;
      const type = node.tag === 'input' ? content?.inputType ?? 'text' : 'text';
      if (node.composing || node.el.validity?.badInput === true) return true;
      if (type === 'checkbox' || type === 'radio') {
        // The editable state is checkedness, not the submission value. The
        // absent submission value uses the same default/on policy as #paint.
        if (Boolean(node.el.checked) !== Boolean(content?.checked) ||
            (type === 'checkbox' && Boolean(node.el.indeterminate) !== Boolean(content?.indeterminate)) ||
            String(node.el.value ?? '') !== String(content?.value || 'on')) return true;
      } else if (type === 'file') {
        // A filename in Lean state cannot hand off the browser's File objects.
        if (Number(node.el.files?.length ?? 0) > 0 || String(node.el.value ?? '') !== '') return true;
      } else {
        const committed = content?.value ?? node.value ?? '';
        if (String(node.el.value ?? '') !== String(committed) &&
            String(node.el.value ?? '') !== this.#sanitizedInputValue(node.el, committed)) {
          return true;
        }
      }
    } else if (this.#contentKind(node) === 'select' && !this.#selectHandoff.matches(node)) {
      return true;
    }
    return false;
  }

  hasUnmigratedInputState() {
    for (const node of this.nodes.values()) {
      if (this.#nodeHasUnmigratedInputState(node)) return true;
    }
    return false;
  }

  hasUnexpectedUnmigratedInputState(allowedIds = null) {
    if (!allowedIds || allowedIds.size === 0) return this.hasUnmigratedInputState();
    for (const node of this.nodes.values()) {
      if (allowedIds.has(node.id)) {
        if (node.composing || node.el?.validity?.badInput === true) return true;
        continue;
      }
      if (this.#nodeHasUnmigratedInputState(node)) return true;
    }
    return false;
  }

  isComposing() {
    for (const node of this.nodes.values()) {
      if (this.#contentKind(node) === 'input' && node.composing) return true;
    }
    return false;
  }

  #nodeStableKey(node) {
    if (typeof node?.props?.lifecycle?.key === 'string' && node.props.lifecycle.key.length > 0) {
      return `lifecycle:${node.props.lifecycle.key}`;
    }
    const el = node?.el;
    if (!el || typeof el.getAttribute !== 'function') return null;
    for (const attr of ['id', 'data-key', 'name', 'aria-label']) {
      const v = el.getAttribute(attr);
      if (typeof v === 'string' && v.length > 0) {
        if (attr === 'name' && node?.tag === 'input' && (node.props?.content?.inputType ?? 'text') === 'radio') {
          return `name:${v}:value:${String(node.props?.content?.value || 'on')}`;
        }
        return `${attr}:${v}`;
      }
    }
    return null;
  }

  #controlSignature(node) {
    const kind = this.#contentKind(node);
    if (kind === 'input') {
      const inputType = node.tag === 'input' ? (node.props?.content?.inputType ?? 'text') : 'textarea';
      return { kind: 'input', tag: node.tag, inputType, multiple: false };
    }
    if (kind === 'select') {
      return { kind: 'select', tag: 'select', inputType: null, multiple: Boolean(node.props?.content?.multiple) };
    }
    return null;
  }

  #signatureKey(sig) {
    return `${sig.kind}:${sig.tag}:${sig.inputType ?? ''}:${sig.multiple ? '1' : '0'}`;
  }

  #readSelection(el) {
    try {
      if (typeof el?.selectionStart === 'number' && typeof el?.selectionEnd === 'number') {
        return {
          selectionStart: el.selectionStart,
          selectionEnd: el.selectionEnd,
          selectionDirection: typeof el.selectionDirection === 'string' ? el.selectionDirection : 'none',
        };
      }
    } catch { /* input types like checkbox/radio/number/email throw on selectionStart */ }
    return { selectionStart: null, selectionEnd: null, selectionDirection: 'none' };
  }

  #physicalControlSnapshot(node) {
    const kind = this.#contentKind(node);
    const el = node.el;
    if (kind === 'input') {
      const type = node.tag === 'input' ? (node.props?.content?.inputType ?? 'text') : 'textarea';
      return {
        kind,
        type,
        composing: Boolean(node.composing),
        badInput: Boolean(el?.validity?.badInput),
        value: String(el?.value ?? ''),
        checked: Boolean(el?.checked),
        indeterminate: Boolean(el?.indeterminate),
        filesLen: Number(el?.files?.length ?? 0),
      };
    }
    if (kind === 'select') {
      const opts = this.#selectHandoff.options(el);
      return {
        kind,
        composing: false,
        badInput: false,
        value: String(el?.value ?? ''),
        options: opts.map(o => `${Boolean(o.selected) ? '1' : '0'}:${String(o.value ?? '')}`),
      };
    }
    return null;
  }

  #inspectControlDraft(node) {
    const kind = this.#contentKind(node);
    if (kind === 'input') {
      const content = node.props?.content;
      const type = node.tag === 'input' ? (content?.inputType ?? 'text') : 'text';
      if (node.composing) {
        return { unmigrated: true, migratable: false, reason: 'active IME composition in progress' };
      }
      if (node.el?.validity?.badInput === true) {
        return { unmigrated: true, migratable: false, reason: 'incomplete native badInput state cannot be migrated' };
      }
      const signature = this.#controlSignature(node);
      if (type === 'checkbox' || type === 'radio') {
        const subChanged = String(node.el.value ?? '') !== String(content?.value || 'on');
        const indetChanged = type === 'checkbox' && Boolean(node.el.indeterminate) !== Boolean(content?.indeterminate);
        const checkedChanged = Boolean(node.el.checked) !== Boolean(content?.checked);
        if (!subChanged && !indetChanged && !checkedChanged) return { unmigrated: false };
        if (subChanged || indetChanged || !node.enabled) {
          return { unmigrated: true, migratable: false, reason: 'non-migratable checkbox/radio attribute state' };
        }
        return {
          unmigrated: true,
          migratable: true,
          draftKind: 'checkable',
          checked: Boolean(node.el.checked),
          signature,
        };
      }
      if (type === 'file') {
        if (Number(node.el.files?.length ?? 0) > 0 || String(node.el.value ?? '') !== '') {
          return { unmigrated: true, migratable: false, reason: 'file input selection cannot be migrated' };
        }
        return { unmigrated: false };
      }
      const committed = content?.value ?? node.value ?? '';
      const rawValue = String(node.el.value ?? '');
      if (rawValue === String(committed) || rawValue === this.#sanitizedInputValue(node.el, committed)) {
        return { unmigrated: false };
      }
      if (!node.enabled || Boolean(content?.readOnly)) {
        return { unmigrated: true, migratable: false, reason: 'disabled or readOnly input has unmigrated state' };
      }
      return {
        unmigrated: true,
        migratable: true,
        draftKind: 'text',
        rawValue,
        ...this.#readSelection(node.el),
        signature,
      };
    }
    if (kind === 'select') {
      if (this.#selectHandoff.matches(node)) return { unmigrated: false };
      if (!node.enabled || !this.#selectHandoff.canMigrateSelection(node)) {
        return { unmigrated: true, migratable: false, reason: 'foreign or mutated select options cannot be migrated' };
      }
      const opts = this.#selectHandoff.options(node.el);
      const selectedValues = opts.filter(o => Boolean(o.selected)).map(o => String(o.value ?? ''));
      return {
        unmigrated: true,
        migratable: true,
        draftKind: 'select',
        rawValue: String(node.el.value ?? ''),
        selectedValues,
        signature: this.#controlSignature(node),
      };
    }
    return { unmigrated: false };
  }

  /** Snapshot keyed unmigrated drafts prior to HMR candidate activation. */
  captureUnmigratedDrafts() {
    const active = this.document?.activeElement ?? null;
    const keyCounts = new Map();
    const unkeyedSigCounts = new Map();
    const controlBaseline = new Map();
    for (const node of this.nodes.values()) {
      const sig = this.#controlSignature(node);
      if (!sig) continue;
      controlBaseline.set(node.id, this.#physicalControlSnapshot(node));
      const key = this.#nodeStableKey(node);
      if (key !== null) {
        keyCounts.set(key, (keyCounts.get(key) ?? 0) + 1);
      } else {
        const sigStr = this.#signatureKey(sig);
        unkeyedSigCounts.set(sigStr, (unkeyedSigCounts.get(sigStr) ?? 0) + 1);
      }
    }
    const entries = [];
    for (const node of this.nodes.values()) {
      const info = this.#inspectControlDraft(node);
      if (!info.unmigrated) continue;
      if (!info.migratable) {
        return { ok: false, reason: info.reason };
      }
      const key = this.#nodeStableKey(node);
      const sigStr = this.#signatureKey(info.signature);
      if (key !== null) {
        if ((keyCounts.get(key) ?? 0) !== 1) {
          return { ok: false, reason: `ambiguous duplicate control key (${key})` };
        }
      } else if ((unkeyedSigCounts.get(sigStr) ?? 0) !== 1) {
        return { ok: false, reason: 'ambiguous unkeyed draft-bearing control' };
      }
      const parentNode = (node.parentId !== null && node.parentId !== undefined) ? this.nodes.get(node.parentId) : null;
      entries.push({
        nodeId: node.id,
        key,
        sigStr,
        parentTag: parentNode ? parentNode.tag : null,
        focused: Boolean(active && node.el === active),
        ...info,
      });
    }
    return { ok: true, entries, controlBaseline };
  }

  /** Verify no physical control state changed in this renderer since `captureUnmigratedDrafts()`. */
  matchesDraftSnapshot(snapshot) {
    if (!snapshot?.ok || this.isComposing()) return false;
    let controlCount = 0;
    for (const node of this.nodes.values()) {
      const sig = this.#controlSignature(node);
      if (!sig) continue;
      controlCount++;
      const prev = snapshot.controlBaseline.get(node.id);
      if (!prev) return false;
      const cur = this.#physicalControlSnapshot(node);
      if (!cur || cur.kind !== prev.kind || cur.composing !== prev.composing || cur.badInput !== prev.badInput ||
          cur.value !== prev.value) {
        return false;
      }
      if (cur.kind === 'input') {
        if (cur.type !== prev.type || cur.checked !== prev.checked ||
            cur.indeterminate !== prev.indeterminate || cur.filesLen !== prev.filesLen) {
          return false;
        }
      } else if (cur.kind === 'select') {
        if (cur.options.length !== prev.options.length || cur.options.some((v, i) => v !== prev.options[i])) {
          return false;
        }
      }
    }
    return controlCount === snapshot.controlBaseline.size;
  }

  /** Resolve every snapshotted draft uniquely against this candidate renderer, or fail closed. */
  resolveDraftTargets(snapshot) {
    if (!snapshot?.ok) return { ok: false, reason: 'invalid draft snapshot' };
    const byKey = new Map();
    const keyCounts = new Map();
    const unkeyedBySig = new Map();
    for (const node of this.nodes.values()) {
      const sig = this.#controlSignature(node);
      if (!sig) continue;
      const key = this.#nodeStableKey(node);
      if (key !== null) {
        keyCounts.set(key, (keyCounts.get(key) ?? 0) + 1);
        if (!byKey.has(key)) byKey.set(key, node);
      } else {
        const sigStr = this.#signatureKey(sig);
        let list = unkeyedBySig.get(sigStr);
        if (!list) { list = []; unkeyedBySig.set(sigStr, list); }
        list.push(node);
      }
    }
    const claimedIds = new Set();
    const resolved = [];
    for (const entry of snapshot.entries) {
      let target = null;
      if (entry.key !== null) {
        if ((keyCounts.get(entry.key) ?? 0) !== 1) {
          return { ok: false, reason: `draft control ${entry.key} missing or ambiguous in candidate generation` };
        }
        target = byKey.get(entry.key) ?? null;
      } else {
        const candidates = unkeyedBySig.get(entry.sigStr) ?? [];
        if (candidates.length !== 1) {
          return { ok: false, reason: 'unkeyed draft control missing or ambiguous in candidate generation' };
        }
        const sole = candidates[0];
        const candParent = (sole.parentId !== null && sole.parentId !== undefined) ? this.nodes.get(sole.parentId) : null;
        const candParentTag = candParent ? candParent.tag : null;
        if (sole.id !== entry.nodeId && candParentTag !== entry.parentTag) {
          return { ok: false, reason: 'unkeyed draft control moved across incompatible containers' };
        }
        target = sole;
      }
      if (!target || claimedIds.has(target.id)) {
        return { ok: false, reason: 'draft target could not be uniquely claimed' };
      }
      const candSig = this.#controlSignature(target);
      if (!candSig ||
          candSig.kind !== entry.signature.kind ||
          candSig.tag !== entry.signature.tag ||
          candSig.inputType !== entry.signature.inputType ||
          candSig.multiple !== entry.signature.multiple) {
        return { ok: false, reason: 'draft control changed kind or inputType in candidate generation' };
      }
      if (!target.enabled) {
        return { ok: false, reason: 'draft target control is disabled in candidate generation' };
      }
      if (candSig.kind === 'input' && Boolean(target.props?.content?.readOnly)) {
        return { ok: false, reason: 'draft target input became readOnly in candidate generation' };
      }
      if (entry.draftKind === 'select') {
        const opts = this.#selectHandoff.options(target.el);
        const enabledValues = new Set(opts.filter(o => !o.disabled).map(o => String(o.value ?? '')));
        for (const v of entry.selectedValues) {
          if (!enabledValues.has(v)) {
            return { ok: false, reason: `selected option "${v}" missing or disabled in candidate select` };
          }
        }
      }
      claimedIds.add(target.id);
      resolved.push({ entry, targetId: target.id });
    }
    return { ok: true, resolved };
  }

  applySelectDraft(targetId, entry) {
    const node = this.nodes.get(targetId);
    if (!node?.el) return false;
    const opts = this.#selectHandoff.options(node.el);
    if (entry.signature.multiple) {
      const want = new Set(entry.selectedValues);
      for (const o of opts) o.selected = want.has(String(o.value ?? ''));
    } else {
      node.el.value = entry.rawValue;
      for (const o of opts) o.selected = String(o.value ?? '') === entry.rawValue;
    }
    return true;
  }

  verifySelectDraft(targetId, entry) {
    const node = this.nodes.get(targetId);
    if (!node?.el) return false;
    const opts = this.#selectHandoff.options(node.el);
    const actualSelected = opts.filter(o => Boolean(o.selected)).map(o => String(o.value ?? ''));
    return actualSelected.length === entry.selectedValues.length &&
      actualSelected.every((v, i) => v === entry.selectedValues[i]);
  }

  restoreDraftSelections(resolvedDrafts) {
    if (!Array.isArray(resolvedDrafts)) return;
    for (const { entry, targetId } of resolvedDrafts) {
      if (entry.draftKind !== 'text') continue;
      const el = this.nodes.get(targetId)?.el;
      if (!el || typeof entry.selectionStart !== 'number' || typeof entry.selectionEnd !== 'number' ||
          typeof el.setSelectionRange !== 'function') {
        continue;
      }
      const len = String(el.value ?? '').length;
      const start = Math.max(0, Math.min(len, entry.selectionStart));
      const end = Math.max(0, Math.min(len, entry.selectionEnd));
      try { el.setSelectionRange(start, end, entry.selectionDirection || 'none'); } catch {}
    }
  }

  /** Capture focus, text selection/caret, and keyed scroll container offsets prior to an HMR swap. */
  captureInteractiveState() {
    const active = this.document?.activeElement ?? null;
    let focus = null;
    const scrolls = [];
    for (const node of this.nodes.values()) {
      const el = node.el;
      if (!el) continue;
      const key = this.#nodeStableKey(node);
      if (active && el === active) {
        const { selectionStart, selectionEnd, selectionDirection } = this.#readSelection(el);
        focus = {
          id: node.id,
          key,
          tag: String(el.tagName ?? '').toLowerCase(),
          kind: this.#contentKind(node),
          selectionStart,
          selectionEnd,
          selectionDirection,
        };
      }
      const sx = Number(el.scrollLeft ?? 0);
      const sy = Number(el.scrollTop ?? 0);
      if ((Number.isFinite(sx) && sx !== 0) || (Number.isFinite(sy) && sy !== 0)) {
        scrolls.push({
          id: node.id,
          key,
          tag: String(el.tagName ?? '').toLowerCase(),
          scrollLeft: Number.isFinite(sx) ? sx : 0,
          scrollTop: Number.isFinite(sy) ? sy : 0,
        });
      }
    }
    const containerScroll = {
      scrollLeft: Number.isFinite(Number(this.container?.scrollLeft)) ? Number(this.container.scrollLeft) : 0,
      scrollTop: Number.isFinite(Number(this.container?.scrollTop)) ? Number(this.container.scrollTop) : 0,
    };
    return { focus, scrolls, containerScroll };
  }

  /** Restore focus, caret/selection range, and scroll offsets after an HMR swap. */
  restoreInteractiveState(snapshot) {
    if (!snapshot || typeof snapshot !== 'object') return;
    const byKey = new Map();
    const ambiguousKeys = new Set();
    for (const node of this.nodes.values()) {
      const key = this.#nodeStableKey(node);
      if (key) {
        if (byKey.has(key)) ambiguousKeys.add(key);
        else byKey.set(key, node);
      }
    }
    const resolve = entry => {
      if (!entry) return null;
      if (entry.key) {
        if (ambiguousKeys.has(entry.key) || !byKey.has(entry.key)) return null;
        const matched = byKey.get(entry.key);
        if (!entry.tag || String(matched.el?.tagName ?? '').toLowerCase() === entry.tag) return matched;
        return null;
      }
      const sameId = this.nodes.get(entry.id);
      if (sameId && !this.#nodeStableKey(sameId) &&
          (!entry.tag || String(sameId.el?.tagName ?? '').toLowerCase() === entry.tag)) {
        return sameId;
      }
      return null;
    };
    const applyScrolls = () => {
      if (Array.isArray(snapshot.scrolls)) {
        for (const s of snapshot.scrolls) {
          const target = resolve(s);
          if (!target?.el) continue;
          try { target.el.scrollLeft = s.scrollLeft; } catch {}
          try { target.el.scrollTop = s.scrollTop; } catch {}
        }
      }
      if (snapshot.containerScroll && this.container) {
        if (snapshot.containerScroll.scrollLeft) {
          try { this.container.scrollLeft = snapshot.containerScroll.scrollLeft; } catch {}
        }
        if (snapshot.containerScroll.scrollTop) {
          try { this.container.scrollTop = snapshot.containerScroll.scrollTop; } catch {}
        }
      }
    };
    applyScrolls();
    if (snapshot.focus) {
      const target = resolve(snapshot.focus);
      const el = target?.el;
      if (el && !el.disabled && typeof el.focus === 'function') {
        try { el.focus({ preventScroll: true }); }
        catch { try { el.focus(); } catch {} }
        if (typeof snapshot.focus.selectionStart === 'number' &&
            typeof snapshot.focus.selectionEnd === 'number' &&
            typeof el.setSelectionRange === 'function') {
          const len = String(el.value ?? '').length;
          const start = Math.max(0, Math.min(len, snapshot.focus.selectionStart));
          const end = Math.max(0, Math.min(len, snapshot.focus.selectionEnd));
          try { el.setSelectionRange(start, end, snapshot.focus.selectionDirection || 'none'); } catch {}
        }
      }
    }
    applyScrolls();
  }

  node(id) { return this.nodes.get(id) ?? null; }
  element(id) { return this.nodes.get(id)?.el ?? null; }

  /** The SSG route the container was pre-rendered for, while it still awaits hydration. */
  ssgRoute() {
    const c = this.container;
    if (typeof c.hasAttribute !== 'function' || !c.hasAttribute(SSG_ROUTE_ATTR)) return null;
    return c.getAttribute(SSG_ROUTE_ATTR) ?? '';
  }

  #compositionRefusal(reason, op, message) {
    const err = new Error(message);
    err.code = 'ERR_COMPOSITION_MOVE_UNSUPPORTED';
    err.reason = reason;
    err.op = op ? { type: op.type, id: op.id ?? null, parent: op.parent ?? null, index: op.index ?? null } : null;
    return err;
  }

  #preflightCompositionSafety(applied) {
    const composingNodes = [];
    for (const n of this.nodes.values()) {
      if (n.composing && n.el && n.el.parentNode !== null) composingNodes.push(n);
    }
    if (composingNodes.length === 0) return;

    const FOREIGN_PARENT = Symbol('foreign-parent');
    const DETACHED_PARENT = Symbol('detached-parent');
    const NO_ROOT_NODE = Symbol('no-root-node');
    const containerProto = this.container ? Object.getPrototypeOf(this.container) : null;
    const protoHasMoveBefore = typeof containerProto?.moveBefore === 'function';
    const protoHasGetRootNode = typeof containerProto?.getRootNode === 'function';
    const rootOf = (el) => (el && typeof el.getRootNode === 'function') ? el.getRootNode() : NO_ROOT_NODE;
    const ownerDocOf = (el) => el?.ownerDocument ?? null;

    const simExists = new Set();
    const created = new Set();
    const liveComposing = new Set(composingNodes.map(n => n.id));
    const simLpParentOf = new Map();
    const simLpChildrenOf = new Map();
    const simDomParentOf = new Map();
    const simDomChildrenOf = new Map();
    const simNativeMounted = new Map();
    const simTag = new Map();
    const simConnected = new Map();
    const simHasGetRootNode = new Map();
    const simRoot = new Map();
    const simOwnerDoc = new Map();

    simConnected.set(null, Boolean(this.container?.isConnected));
    simHasGetRootNode.set(null, typeof this.container?.getRootNode === 'function');
    simRoot.set(null, rootOf(this.container));
    simOwnerDoc.set(null, ownerDocOf(this.container));
    simDomChildrenOf.set(null, Array.from(this.container?.childNodes ?? []).map(c => this.identities.get(c)?.id ?? c));

    for (const n of this.nodes.values()) {
      simExists.add(n.id);
      simLpParentOf.set(n.id, n.parentId ?? null);
      simLpChildrenOf.set(n.id, n.lpChildren.slice());
      const pEl = n.el?.parentNode ?? null;
      let domParent = DETACHED_PARENT;
      if (pEl === this.container) domParent = null;
      else if (pEl !== null) {
        const pNode = this.identities.get(pEl);
        domParent = (pNode && this.nodes.get(pNode.id) === pNode) ? pNode.id : FOREIGN_PARENT;
      }
      simDomParentOf.set(n.id, domParent);
      simNativeMounted.set(n.id, Boolean(n.nativeMounted));
      simTag.set(n.id, n.tag);
      simConnected.set(n.id, Boolean(n.el?.isConnected));
      simHasGetRootNode.set(n.id, typeof n.el?.getRootNode === 'function');
      simRoot.set(n.id, rootOf(n.el));
      simOwnerDoc.set(n.id, ownerDocOf(n.el));
      if (n.kind === 'element' && !n.nativeMounted && n.tag !== 'img' && n.tag !== 'hr') {
        simDomChildrenOf.set(n.id, Array.from(n.el?.childNodes ?? []).map(c => this.identities.get(c)?.id ?? c));
      } else {
        simDomChildrenOf.set(n.id, []);
      }
    }

    const isNonDomContainer = (id) => id !== null && Boolean(
      simNativeMounted.get(id) || simTag.get(id) === 'img' || simTag.get(id) === 'hr',
    );
    const hasMoveBefore = (parentId) => {
      if (parentId === null) return typeof this.container?.moveBefore === 'function';
      if (created.has(parentId)) return protoHasMoveBefore;
      return typeof this.nodes.get(parentId)?.el?.moveBefore === 'function';
    };
    const propagateDomTreeState = (rootId, connected, rootVal) => {
      const stack = [rootId];
      const seen = new Set();
      while (stack.length) {
        const id = stack.pop();
        if (seen.has(id)) continue;
        seen.add(id);
        simConnected.set(id, connected);
        simRoot.set(id, simHasGetRootNode.get(id) ? rootVal : NO_ROOT_NODE);
        const kids = simDomChildrenOf.get(id);
        if (kids) {
          for (const k of kids) if (typeof k === 'number') stack.push(k);
        }
      }
    };
    const subtreeContainsComposing = (rootId) => {
      for (const cid of liveComposing) {
        let cur = cid;
        const seen = new Set();
        while (cur !== undefined && cur !== null && cur !== FOREIGN_PARENT && cur !== DETACHED_PARENT && !seen.has(cur)) {
          if (cur === rootId) return true;
          seen.add(cur);
          cur = simDomParentOf.get(cur);
        }
      }
      return false;
    };
    const isDomDescendant = (candidateId, ancestorId) => {
      let cur = candidateId;
      const seen = new Set();
      while (cur !== undefined && cur !== null && cur !== FOREIGN_PARENT && cur !== DETACHED_PARENT && !seen.has(cur)) {
        if (cur === ancestorId) return true;
        seen.add(cur);
        cur = simDomParentOf.get(cur);
      }
      return false;
    };
    const simCanMoveBefore = (targetParentId, childId) => {
      if (!hasMoveBefore(targetParentId)) return false;
      if (!simConnected.get(childId) || !simConnected.get(targetParentId)) return false;
      if (simDomParentOf.get(childId) === DETACHED_PARENT || childId === targetParentId) return false;
      if (targetParentId !== null && isDomDescendant(targetParentId, childId)) return false;
      if (!simHasGetRootNode.get(childId) || !simHasGetRootNode.get(targetParentId)) return false;
      return simRoot.get(childId) === simRoot.get(targetParentId);
    };
    const detachFromDomParent = (id) => {
      const prevDomParent = simDomParentOf.get(id);
      if (prevDomParent !== undefined && prevDomParent !== FOREIGN_PARENT && prevDomParent !== DETACHED_PARENT) {
        const prevKids = simDomChildrenOf.get(prevDomParent);
        if (prevKids) {
          const idx = prevKids.indexOf(id);
          if (idx >= 0) prevKids.splice(idx, 1);
        }
      }
    };
    const detachFromLpParent = (id) => {
      const prevLpParent = simLpParentOf.get(id);
      if (prevLpParent !== undefined && prevLpParent !== null) {
        const lpKids = simLpChildrenOf.get(prevLpParent);
        if (lpKids) {
          const idx = lpKids.indexOf(id);
          if (idx >= 0) lpKids.splice(idx, 1);
        }
      }
    };

    const removeSimSubtree = (rootId) => {
      if (!simExists.has(rootId)) return;
      detachFromLpParent(rootId);
      detachFromDomParent(rootId);
      const toRemove = new Set();
      const stack = [rootId];
      while (stack.length) {
        const id = stack.pop();
        if (toRemove.has(id) || !simExists.has(id)) continue;
        toRemove.add(id);
        const lpKids = simLpChildrenOf.get(id);
        if (lpKids) {
          for (const k of lpKids) stack.push(k);
        }
      }
      for (const id of toRemove) {
        detachFromDomParent(id);
        const domKids = simDomChildrenOf.get(id);
        if (domKids) {
          for (const k of domKids) {
            if (typeof k === 'number' && !toRemove.has(k) && simExists.has(k)) {
              simDomParentOf.set(k, DETACHED_PARENT);
              propagateDomTreeState(k, false, Symbol('detached-root'));
            }
          }
        }
        simExists.delete(id);
        created.delete(id);
        liveComposing.delete(id);
        simLpParentOf.delete(id);
        simLpChildrenOf.delete(id);
        simDomParentOf.delete(id);
        simDomChildrenOf.delete(id);
        simNativeMounted.delete(id);
        simTag.delete(id);
        simConnected.delete(id);
        simHasGetRootNode.delete(id);
        simRoot.delete(id);
        simOwnerDoc.delete(id);
      }
    };

    for (const { op } of applied) {
      if (liveComposing.size === 0) return;
      if (op.type === 'remove') {
        removeSimSubtree(op.id);
        continue;
      }
      if (op.type === 'createElement' || op.type === 'createText') {
        if (simExists.has(op.id)) {
          detachFromLpParent(op.id);
          detachFromDomParent(op.id);
        }
        simExists.add(op.id);
        created.add(op.id);
        liveComposing.delete(op.id);
        simLpParentOf.set(op.id, null);
        simLpChildrenOf.set(op.id, []);
        simDomParentOf.set(op.id, null);
        simDomChildrenOf.get(null).push(op.id);
        simDomChildrenOf.set(op.id, []);
        simTag.set(op.id, this.#tagFor(CREATE_KIND[op.type], null, op.props));
        simNativeMounted.set(
          op.id,
          Boolean(op.props?.content?.kind === 'nativeView' && op.props.content.viewType && this.#resolveNativeView(op.props.content.viewType)),
        );
        simConnected.set(op.id, Boolean(simConnected.get(null)));
        simHasGetRootNode.set(op.id, protoHasGetRootNode);
        simRoot.set(op.id, protoHasGetRootNode ? simRoot.get(null) : NO_ROOT_NODE);
        simOwnerDoc.set(op.id, this.document ?? simOwnerDoc.get(null));
        continue;
      }
      if (op.type === 'setElement') {
        if (!simExists.has(op.id)) continue;
        const wasNative = Boolean(simNativeMounted.get(op.id));
        const willMountNative = Boolean(
          op.props?.content?.kind === 'nativeView' &&
          op.props.content.viewType &&
          this.#resolveNativeView(op.props.content.viewType),
        );
        if (willMountNative && subtreeContainsComposing(op.id)) {
          throw this.#compositionRefusal(
            'native-view-mount-detaches-composing',
            op,
            'Cannot mount a native view over an actively composing input without detaching it',
          );
        }
        simNativeMounted.set(op.id, willMountNative);
        if (willMountNative) {
          const domKids = simDomChildrenOf.get(op.id) ?? [];
          for (const k of domKids) {
            if (typeof k === 'number' && simExists.has(k)) {
              simDomParentOf.set(k, DETACHED_PARENT);
              propagateDomTreeState(k, false, Symbol('detached-root'));
            }
          }
          simDomChildrenOf.set(op.id, []);
        } else if (wasNative && op.props?.content?.kind === 'nativeView' && simTag.get(op.id) !== 'img') {
          const restored = [];
          for (const cid of simLpChildrenOf.get(op.id) ?? []) {
            if (!simExists.has(cid)) continue;
            detachFromDomParent(cid);
            simDomParentOf.set(cid, op.id);
            restored.push(cid);
            propagateDomTreeState(cid, Boolean(simConnected.get(op.id)), simRoot.get(op.id));
          }
          simDomChildrenOf.set(op.id, restored);
        }
        continue;
      }
      if (op.type === 'place') {
        if (!simExists.has(op.id)) continue;
        const targetParentId = op.parent;
        if (targetParentId !== null && !simExists.has(targetParentId)) continue;
        const curDomParentId = simDomParentOf.get(op.id);
        const hasComposing = subtreeContainsComposing(op.id);
        if (hasComposing) {
          if (targetParentId !== null && isDomDescendant(targetParentId, op.id)) {
            throw this.#compositionRefusal(
              'ancestor-cycle-unsupported',
              op,
              'Cannot move an actively composing subtree into its own descendant',
            );
          }
          if (isNonDomContainer(targetParentId)) {
            throw this.#compositionRefusal(
              'native-or-void-container',
              op,
              'Cannot place an actively composing subtree into a native-mounted or void container',
            );
          }
          const targetKids = simDomChildrenOf.get(targetParentId) ?? [];
          const clamped = Math.max(0, op.index);
          const curPos = curDomParentId === targetParentId ? targetKids.indexOf(op.id) : -1;
          if (curPos >= 0) {
            const targetIdx = Math.min(clamped, targetKids.length - 1);
            if (targetIdx !== curPos && !simCanMoveBefore(targetParentId, op.id)) {
              const start = curPos < targetIdx ? curPos + 1 : targetIdx;
              const end = curPos < targetIdx ? targetIdx : curPos - 1;
              for (let i = start; i <= end; i++) {
                const sib = targetKids[i];
                const sibComposing = typeof sib === 'number'
                  ? subtreeContainsComposing(sib)
                  : this.#subtreeHasComposing(sib);
                if (sibComposing) {
                  throw this.#compositionRefusal(
                    'conflicting-composing-siblings',
                    op,
                    'Cannot reorder two simultaneously composing siblings without Element.prototype.moveBefore',
                  );
                }
              }
            }
          } else {
            const bothConnected = Boolean(simConnected.get(op.id) && simConnected.get(targetParentId) && curDomParentId !== DETACHED_PARENT);
            const hasBothGetRoot = Boolean(simHasGetRootNode.get(op.id) && simHasGetRootNode.get(targetParentId));
            const sameRoot = hasBothGetRoot
              ? simRoot.get(op.id) === simRoot.get(targetParentId)
              : simOwnerDoc.get(op.id) === simOwnerDoc.get(targetParentId);
            if (bothConnected && !sameRoot) {
              throw this.#compositionRefusal(
                'cross-root-no-moveBefore',
                op,
                'Cannot reparent an actively composing subtree across different root trees',
              );
            }
            if (!hasMoveBefore(targetParentId)) {
              throw this.#compositionRefusal(
                'cross-parent-no-moveBefore',
                op,
                'Cannot reparent an actively composing subtree across parents without Element.prototype.moveBefore',
              );
            }
            if (!bothConnected) {
              throw this.#compositionRefusal(
                'disconnected-moveBefore-unavailable',
                op,
                'Cannot reparent an actively composing subtree while disconnected without atomic moveBefore',
              );
            }
            if (!hasBothGetRoot) {
              throw this.#compositionRefusal(
                'cross-root-no-moveBefore',
                op,
                'Cannot verify same-root moveBefore preconditions without Node.prototype.getRootNode',
              );
            }
          }
        }
        const prevLpParent = simLpParentOf.get(op.id);
        if (prevLpParent !== undefined && prevLpParent !== null && prevLpParent !== targetParentId) {
          detachFromLpParent(op.id);
        }
        simLpParentOf.set(op.id, targetParentId);
        if (targetParentId !== null) {
          let lpKids = simLpChildrenOf.get(targetParentId);
          if (!lpKids) { lpKids = []; simLpChildrenOf.set(targetParentId, lpKids); }
          const curLpIdx = lpKids.indexOf(op.id);
          if (curLpIdx >= 0) lpKids.splice(curLpIdx, 1);
          const lpInsertIdx = Math.min(Math.max(0, op.index), lpKids.length);
          lpKids.splice(lpInsertIdx, 0, op.id);
        }

        detachFromDomParent(op.id);
        if (isNonDomContainer(targetParentId)) {
          simDomParentOf.set(op.id, DETACHED_PARENT);
          propagateDomTreeState(op.id, false, Symbol('detached-root'));
        } else {
          simDomParentOf.set(op.id, targetParentId);
          let targetKids = simDomChildrenOf.get(targetParentId);
          if (!targetKids) { targetKids = []; simDomChildrenOf.set(targetParentId, targetKids); }
          const insertIdx = Math.min(Math.max(0, op.index), targetKids.length);
          targetKids.splice(insertIdx, 0, op.id);
          propagateDomTreeState(op.id, Boolean(simConnected.get(targetParentId)), simRoot.get(targetParentId));
        }
      }
    }
  }

  preflight(applied, options = null) {
    const staged=new Map();
    for(const {op} of applied) {
      if(op.type==='remove') { staged.delete(op.id); continue; }
      if(!op.props) continue;
      const p=op.props;
      if(p.flip && !Number.isSafeInteger(p.flip.durationMs)) throw new Error('animation duration exceeds platform range');
      for(const [key] of p.presentation.attrs) {
        if(RESERVED_DATA.has(key) || !/^[A-Za-z_][A-Za-z0-9_.:-]*$/.test(key)) throw new Error(`unsupported data attribute: ${key}`);
      }
      if(op.type==='setElement') {
        const n=staged.get(op.id)??this.#need(op.id);
        if(semanticMountKey(n.props)!==semanticMountKey(p)) throw new Error('semantic mount change requires remount');
        if(!op.valueWrite || ![0,1].includes(op.valueWrite[0])) throw new Error('missing value write policy');
        if(op.valueWrite[0]===1 && (p.content.kind!=='input'||op.valueWrite[1]!==p.content.value)) throw new Error('invalid value write witness');
      }
      staged.set(op.id,{props:p});
    }
    if (!options?.remounting) this.#preflightCompositionSafety(applied);
  }
  commit(applied, options = null) {
    if (!options?.preflighted) this.preflight(applied, options);
    if(this.stats.commits===0 && this.ssgRoute()!==null) return this.hydrate(applied);
    const before=this.#snapshotFlip();
    this.#pendingFocus.length = 0;
    this.#pendingDialogs.length = 0;
    this.#pendingSelects.length = 0;
    for(const {op} of applied) {
      if(op.type==='remove') this.#removeSubtree(this.#subtree(op.id));
      else this.#apply(op,new Map());
    }
    this.#flushPostCommit();
    this.#playFlip(before); this.stats.commits++; return null;
  }
  #subtree(id) {
    const out=[],stack=[id]; while(stack.length){const n=this.nodes.get(stack.pop()); if(n){out.push(n); stack.push(...n.lpChildren);}} return out;
  }

  /**
   * Commit 0 over pre-rendered markup. Adopts `[data-node="<id>"]` elements whose tag and namespace match
   * the node the frame creates; everything else follows the normal path (create / place / style), and
   * pre-rendered elements nobody adopted are removed afterwards. Raw Text nodes
   * require exact typed SSG boundaries and canonical parent/order/value. Empty
   * boundaries reuse their existing comment as an empty-content anchor, since
   * HTML parsers cannot produce an empty Text object. No node is allocated. Returns
   * `{ route, hydrated, created, removed, preHydrationEdits: [{ id, value }] }`.
   */
  hydrate(applied) {
    const route = this.ssgRoute() ?? '';
    const doc = this.document;
    const active = doc.activeElement ?? null;
    let sel = null;
    try {
      if (active && typeof active.selectionStart === 'number')
        sel = [active.selectionStart, active.selectionEnd, active.selectionDirection ?? 'none'];
    } catch { sel = null; }
    const all = Array.from(this.container.querySelectorAll?.('[data-node]') ?? []);
    const existing = new Map();
    for (const el of all) {
      const raw = el.getAttribute('data-node');
      const id = /^\d+$/.test(raw ?? '') ? Number(raw) : NaN;
      if (Number.isSafeInteger(id) && !existing.has(id)) existing.set(id, el);
    }
    const texts = this.#textCandidates(applied, existing);
    const before = { created: this.stats.created, removed: this.stats.removed, hydrated: this.stats.hydrated };
    const adopted = new Set();
    const edits = [];
    const pending = new Map();
    this.#pendingFocus.length = 0;
    this.#pendingDialogs.length = 0;
    this.#pendingSelects.length = 0;

    for (const { op, removed } of applied) {
      if (op.type === 'remove') this.#removeSubtree(removed ?? []);
      else if (CREATE_KIND[op.type] && this.#adopt(op, pending, op.type === 'createText' ? texts : existing, adopted, edits)) { /* adopted in place */ }
      else this.#apply(op, pending);
    }
    let stale = 0;
    for (const el of all) {
      if (adopted.has(el)) continue;
      const id = Number(el.getAttribute('data-node'));
      if (this.nodes.get(id)?.el === el) continue;
      el.remove();
      stale++;
    }
    // Reconcile every framework-owned child list, preserving adopted raw text
    // identities and leaving mounted native views in control of their children.
    for (const host of [this.container, ...[...this.nodes.values()].filter(n =>
      !n.nativeMounted && (n.kind === 'element' && elementAllowsChildren(n.props))).map(n => n.el)]) {
      for (const c of Array.from(host.childNodes ?? [])) if (c.nodeType === 3 && !this.identities.has(c)) c.remove();
    }
    this.#flushPostCommit();
    this.stats.staleRemoved += stale;
    this.container.removeAttribute(SSG_ROUTE_ATTR);
    this.container.setAttribute(HYDRATED_ATTR, route);
    if (active && active !== doc.activeElement && active.isConnected && typeof active.focus === 'function') {
      try { active.focus({ preventScroll: true }); } catch { /* not focusable */ }
      if (sel) { try { active.setSelectionRange(sel[0], sel[1], sel[2]); } catch { /* not a text control */ } }
    }
    this.stats.commits++;
    const result = Object.freeze({ route, hydrated: this.stats.hydrated - before.hydrated,
      created: this.stats.created - before.created, removed: this.stats.removed - before.removed + stale,
      preHydrationEdits: Object.freeze(edits) });
    this.lastHydration = result;
    return result;
  }

  /** Read-only serializer access; DOM identity remains renderer-owned. */
  textIdentity(node) {
    const n = this.identities.get(node);
    return n?.kind === 'text' ? n.id : null;
  }

  // Markers are hints, never authority: require the canonical create/place and
  // exact physical parent/order/value. Remove boundaries before any placement.
  #textCandidates(applied, existing) {
    const creates = new Map(), places = new Map(), candidates = new Map(), duplicates = new Set(), markers = [];
    for (const {op} of applied) {
      if (CREATE_KIND[op.type]) creates.set(op.id, op);
      if (op.type === 'place') places.set(op.id, op);
    }
    const walk = host => {
      const children = Array.from(host.childNodes ?? []), logical = [];
      for (let i = 0; i < children.length; i++) {
        const c = children[i];
        if (c.nodeType === 8 && c.data.startsWith('lp-text:')) {
          markers.push(c);
          const m = /^lp-text:(0|[1-9][0-9]*):start$/.exec(c.data);
          if (m) {
            const id = Number(m[1]), next = children[i+1];
            const text = next?.nodeType === 3 ? next : null;
            const end = children[i + (text ? 2 : 1)];
            if (end?.nodeType === 8 && end.data === `lp-text:${id}:end`) {
              const candidate = {host, text, anchor:c, index:logical.length};
              if (candidates.has(id)) duplicates.add(id);
              candidates.set(id, candidate);
              logical.push(text ?? c);
              markers.push(end);
              i += text ? 2 : 1;
            }
          }
        } else {
          logical.push(c);
          if (c.nodeType === 1) walk(c);
        }
      }
    };
    walk(this.container);
    const result = new Map(), retained = new Set();
    for (const [id, c] of candidates) {
      const op = creates.get(id), place = places.get(id);
      if (duplicates.has(id) || op?.type !== 'createText' || !place ||
          c.host !== (place.parent === null ? this.container : existing.get(place.parent)) ||
          c.index !== place.index || (c.text?.data ?? '') !== op.value) continue;
      // An existing inert boundary can represent empty content exactly. Reuse
      // its identity rather than hiding an allocation from hydration accounting.
      const el = c.text ?? c.anchor;
      if (!c.text) {
        el.data = '';
        retained.add(el);
        this.stats.hydratedEmptyTextAnchors++;
      }
      result.set(id, el);
    }
    for (const c of markers) if (!retained.has(c)) c.remove();
    return result;
  }

  #adopt(op, pending, existing, adopted, edits) {
    const el = existing.get(op.id);
    if (!el || this.nodes.has(op.id)) return false;
    const kind = CREATE_KIND[op.type];
    const style = pending.get(op.id);
    const tag = this.#tagFor(kind, style, op.props);
    const local = String(el.localName ?? el.tagName ?? '').toLowerCase();
    if (kind === 'text' ? !(el.nodeType === 3 || (el.nodeType === 8 && op.value === '' && el.data === '')) :
        (local !== tag.toLowerCase() || (el.namespaceURI === SVG_NS) !== isSvgTag(tag))) return false;
    existing.delete(op.id);
    adopted.add(el);
    const ownedAttrs = new Set();
    const ownedSvg = new Set();
    const ownedImgAttrs = new Set();
    const ownedImgStyles = new Set();
    const svgNames = new Set(isSvgTag(tag) ? SVG_ATTRIBUTE_NAMES.map(svgAttributeName) : []);
    const imgAttrNames = new Set(['src', 'alt', 'width', 'height', 'loading', 'decoding']);
    for (const a of Array.from(el.attributes ?? [])) {
      if (a.name.startsWith('data-') && !RESERVED_DATA.has(a.name.slice(5))) ownedAttrs.add(a.name.slice(5));
      if (svgNames.has(a.name)) ownedSvg.add(a.name);
      if (tag === 'img' && imgAttrNames.has(a.name)) ownedImgAttrs.add(a.name);
    }
    const ownedVars = new Set();
    const st = el.style;
    if (st && typeof st.length === 'number') {
      for (let i = 0; i < st.length; i++) {
        const k = typeof st.item === 'function' ? st.item(i) : st[i];
        if (typeof k === 'string') {
          if (k.startsWith('--')) ownedVars.add(k);
          else if (tag === 'img' && (k === 'object-fit' || k === 'width' || k === 'height')) ownedImgStyles.add(k);
        }
      }
    }
    const n = { id: op.id, kind, el, tag, style: null, ownedAttrs, ownedVars, ownedSvg,
      ownedImgAttrs, ownedImgStyles, ownedControlAttrs: new Set(), ownedA11y: new Set(), domId: null,
      lpChildren: [], parentId: undefined, nativeMounted: null,
      dragPayload: null, dropZone: null, composing: false, _closingProgrammatically: false, ...initOf(op) };
    if (kind === 'element' && op.props.content.kind === 'input') {
      const itype = tag === 'input' ? (op.props.content.inputType ?? 'text') : 'text';
      if (itype !== 'checkbox' && itype !== 'radio' && itype !== 'file') {
        const cur = el.value;
        const def = typeof el.defaultValue === 'string' ? el.defaultValue : (el.getAttribute('value') ?? n.value);
        if (typeof cur === 'string' && cur !== def && cur !== n.value &&
            cur !== this.#sanitizedInputValue(el, def) &&
            cur !== this.#sanitizedInputValue(el, n.value)) {
          n.keepDomValue = true; // the user typed before hydration: keep it and replay it into Lean
          edits.push(Object.freeze({ id: n.id, value: cur }));
        }
      }
    }
    this.nodes.set(n.id, n);
    this.identities.set(n.el,n);
    if (n.props?.flip) this.flipNodes.set(n.id, n);
    this.#paint(n);
    delete n.keepDomValue;
    if (kind !== 'text') this.#wire(n);
    if(n.props) this.#style(n,n.props.presentation);
    if (n.props?.a11y?.focusCommand) this.#pendingFocus.push(n.props.a11y.focusCommand);
    this.stats.hydrated++;
    return true;
  }

  #prefersReducedMotion() {
    try {
      return this.window?.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches === true;
    } catch { return false; }
  }

  #snapshotFlip() {
    if (this.stats.commits === 0 || this.flipNodes.size === 0) return null;
    if (this.#prefersReducedMotion()) return null;
    const map = new Map();
    for (const n of this.flipNodes.values()) {
      if (typeof n.el.getBoundingClientRect !== 'function') continue;
      const r = n.el.getBoundingClientRect();
      if (r.width > 0 || r.height > 0) map.set(n.props.flip.identity, r);
    }
    return map.size ? map : null;
  }

  #playFlip(before) {
    if (!before || this.#prefersReducedMotion()) return;
    const easing = { linear: 'linear', ease: 'ease', easeIn: 'ease-in', easeOut: 'ease-out', easeInOut: 'ease-in-out' };
    for (const n of this.flipNodes.values()) {
      const prev = before.get(n.props.flip.identity);
      if (!prev || typeof n.el.getBoundingClientRect !== 'function' || typeof n.el.animate !== 'function') continue;
      const next = n.el.getBoundingClientRect();
      const dx = prev.left - next.left, dy = prev.top - next.top;
      if (Math.abs(dx) < 1 && Math.abs(dy) < 1) continue;
      n.el.animate([{ transform: `translate(${dx}px, ${dy}px)` }, { transform: 'translate(0px, 0px)' }],
        { duration: n.props.flip.durationMs, easing: easing[n.props.flip.easing] });
    }
  }

  #tagFor(kind, style, props = null) {
    if (kind === 'element') {
      switch (props.content.kind) {
        case 'button': return 'button';
        case 'input': return props.content.mode === 1 ? 'textarea' : 'input';
        case 'container': case 'text': return props.content.tag;
        case 'image': return 'img';
        case 'svg': return props.content.tag;
        case 'link': return 'a';
        case 'select': return 'select';
        case 'option': return 'option';
        case 'optgroup': return 'optgroup';
        case 'label': return 'label';
        case 'form': return 'form';
        case 'dialog': return 'dialog';
        case 'hr': return 'hr';
        default: return 'div';
      }
    }
    if (kind === 'text') return 'span';
    throw new Error('unsupported DOM node kind');
  }

  #contentKind(n) { return n.kind === 'element' ? n.props.content.kind : n.kind; }

  #makeEl(tag) {
    if (!isSvgTag(tag)) return this.document.createElement(tag);
    if (typeof this.document.createElementNS !== 'function') throw new Error('document.createElementNS is required for SVG nodes');
    return this.document.createElementNS(SVG_NS, tag);
  }

  #create(id, kind, init, style) {
    if (this.nodes.has(id)) throw new Error(`create of live DOM node ${id}`);
    const tag = this.#tagFor(kind, style, init.props);
    const el = kind === 'text' ? this.document.createTextNode(init.value) : this.#makeEl(tag);
    if(kind !== 'text') el.setAttribute('data-node', String(id));
    const n = { id, kind, el, tag, style: null, ownedAttrs: new Set(), ownedVars: new Set(), ownedSvg: new Set(),
      ownedImgAttrs: new Set(), ownedImgStyles: new Set(), ownedControlAttrs: new Set(), ownedA11y: new Set(), domId: null,
      lpChildren: [], parentId: undefined, nativeMounted: null,
      dragPayload: null, dropZone: null, composing: false, _closingProgrammatically: false, ...init };
    this.nodes.set(id, n);
    this.identities.set(n.el,n);
    if (n.props?.flip) this.flipNodes.set(id, n);
    this.#paint(n);
    if(n.kind !== 'text') this.#wire(n);
    if(n.props) this.#style(n,n.props.presentation);
    if (n.props?.a11y?.focusCommand) this.#pendingFocus.push(n.props.a11y.focusCommand);
    this.container.appendChild(el); // provisional until placed
    this.stats.created++;
    return n;
  }

  #setText(n, value) {
    if (isSvgTag(n.tag)) return; // SVG geometry comes from attributes; text content is ignored
    if (n.el.nodeType === 8) {
      if (value === '') return;
      // Empty hydration anchors become Text only when a later semantic update
      // introduces visible content. Count that physical creation normally.
      const old = n.el, el = this.document.createTextNode(value);
      if (old.parentNode) old.parentNode.insertBefore(el, old);
      old.remove(); this.identities.delete(old);
      n.el = el; this.identities.set(el, n); this.stats.created++;
      return;
    }
    if (n.el.textContent !== value) n.el.textContent = value;
  }

  #syncDialog(n) {
    const el = n.el, c = n.props.content;
    if (c.isOpen) {
      if (!el.hasAttribute('open')) {
        if (!this.ssgMode && c.modal && typeof el.showModal === 'function' && el.isConnected) {
          try { el.showModal(); } catch { el.setAttribute('open', ''); }
        } else {
          el.setAttribute('open', '');
          if ('open' in el) { try { el.open = true; } catch { /* readonly */ } }
        }
      }
    } else if (el.hasAttribute('open')) {
      if (!this.ssgMode && typeof el.close === 'function') {
        n._closingProgrammatically = true;
        try { el.close(); } catch { el.removeAttribute('open'); }
        finally { n._closingProgrammatically = false; }
      } else {
        el.removeAttribute('open');
        if ('open' in el) { try { el.open = false; } catch { /* readonly */ } }
      }
    }
  }

  #paint(n) {
    const el = n.el;
    let selectValueWritten = false;
    if (n.kind === 'element') this.#semanticProperties(n);
    if(n.props?.content.kind==='text') this.#setText(n,n.props.content.value);
    if (n.kind === 'text') this.#setText(n, n.value);
    else if (this.#contentKind(n) === 'button') {
      if (el.getAttribute('type') !== 'button') el.setAttribute('type', 'button');
      el.disabled = !n.enabled;
    } else if (this.#contentKind(n) === 'input') {
      const c = n.props.content;
      const itype = c.inputType ?? 'text';
      if (n.tag === 'input' && el.getAttribute('type') !== itype) el.setAttribute('type', itype);
      if (n.tag === 'input' && (itype === 'checkbox' || itype === 'radio')) {
        el.checked = Boolean(c.checked);
        if (c.checked) el.setAttribute('checked', ''); else el.removeAttribute('checked');
        if (itype === 'checkbox') el.indeterminate = Boolean(c.indeterminate);
        const submissionValue = c.value || 'on';
        if (el.value !== submissionValue) el.value = submissionValue;
      } else if (n.tag === 'input' && itype === 'file') {
        // Browsers forbid setting non-empty value on file inputs.
      } else {
        if (!n.keepDomValue && (n.forceValueWrite || el.value !== n.value)) el.value = n.value;
      }
      el.disabled = !n.enabled;
      this.#inputMeta(n);
    } else if (this.#contentKind(n) === 'select') {
      el.disabled = !n.enabled;
      if (el.value !== n.props.content.value) {
        el.value = n.props.content.value;
        selectValueWritten = true;
      }
      this.#pendingSelects.push(n);
    } else if (this.#contentKind(n) === 'option') {
      const c = n.props.content;
      if (el.getAttribute('value') !== c.value) el.setAttribute('value', c.value);
      el.value = c.value;
      el.selected = Boolean(c.selected);
      if (c.selected) el.setAttribute('selected', ''); else el.removeAttribute('selected');
      el.disabled = Boolean(c.disabled || !n.enabled);
    } else if (this.#contentKind(n) === 'optgroup') {
      const c = n.props.content;
      if (el.getAttribute('label') !== c.label) el.setAttribute('label', c.label);
      el.disabled = Boolean(c.disabled || !n.enabled);
    } else if (this.#contentKind(n) === 'dialog') {
      if (this.ssgMode) {
        if (n.props.content.isOpen) el.setAttribute('open', ''); else el.removeAttribute('open');
      } else {
        this.#pendingDialogs.push(n);
      }
    }
    this.#selectHandoff.paint(n, selectValueWritten);
  }

  #inputMeta(n) {
    const el = n.el;
    const explicitAriaLabel = n.props?.a11y?.ariaLabel ?? null;
    const effectiveLabel = explicitAriaLabel !== null ? explicitAriaLabel : n.label;
    if (effectiveLabel !== null && effectiveLabel !== undefined && (effectiveLabel !== '' || !n.props?.a11y?.ariaLabelledBy)) {
      if (el.getAttribute('aria-label') !== effectiveLabel) el.setAttribute('aria-label', effectiveLabel);
    }
    if (n.error) { if (el.getAttribute('aria-invalid') !== 'true') el.setAttribute('aria-invalid', 'true'); }
    else el.removeAttribute('aria-invalid');
  }

  #wire(n) {
    const el = n.el;
    if (n.kind === 'element') this.#wireElement(n);
    const kind = this.#contentKind(n);
    if (kind === 'input') {
      el.addEventListener('compositionstart', () => { n.composing = true; });
      el.addEventListener('compositionend', () => {
        n.composing = false;
        if (this.nodes.get(n.id) === n && !el.disabled) this.onInput(n.id, el.value);
        this.onCompositionEnd?.(n.id);
      });
      el.addEventListener('input', e => {
        if (!n.composing && !e.isComposing && this.nodes.get(n.id) === n && !el.disabled) {
          const itype = n.props.content.inputType ?? 'text';
          if (itype !== 'checkbox' && itype !== 'radio') this.onInput(n.id, el.value);
        }
      });
      el.addEventListener('change', () => {
        if (this.nodes.get(n.id) !== n || el.disabled) return;
        const itype = n.props.content.inputType ?? 'text';
        const val = (itype === 'checkbox' || itype === 'radio') ? String(Boolean(el.checked)) : String(el.value ?? '');
        this.#emitElement(n, 'change', val);
      });
    } else if (kind === 'select') {
      el.addEventListener('change', () => {
        if (this.nodes.get(n.id) !== n || el.disabled) return;
        this.#emitElement(n, 'change', String(el.value ?? ''));
      });
    } else if (kind === 'form') {
      el.addEventListener('submit', e => {
        if (this.nodes.get(n.id) !== n) return;
        if (n.props.events.includes('submit')) {
          e.preventDefault();
          this.#emitElement(n, 'submit', null);
        }
      });
    } else if (kind === 'dialog') {
      el.addEventListener('cancel', e => {
        if (this.nodes.get(n.id) !== n) return;
        e.preventDefault();
        this.#emitElement(n, 'close', null);
      });
      el.addEventListener('close', () => {
        if (this.nodes.get(n.id) !== n || n._closingProgrammatically) return;
        this.#emitElement(n, 'close', null);
      });
      el.addEventListener('keydown', e => {
        if (this.nodes.get(n.id) !== n || e.defaultPrevented || e.isComposing) return;
        if (e.key === 'Escape' && n.props.content.isOpen && n.props.events.includes('close')) {
          e.preventDefault();
          this.#emitElement(n, 'close', null);
        }
      });
    }
  }

  #isSameOriginRouteLink(href) {
    if (typeof href !== 'string' || !href) return false;
    const base = this.window?.location?.href ?? this.document?.baseURI ?? 'http://lakeport.invalid/';
    try {
      const baseUrl = new URL(base);
      const targetUrl = new URL(href, baseUrl);
      if (targetUrl.protocol !== 'http:' && targetUrl.protocol !== 'https:') return false;
      return targetUrl.origin === baseUrl.origin;
    } catch {
      return false;
    }
  }

  #emitElementResult(n, kind, data) {
    if (this.nodes.get(n.id) !== n || !n.props.enabled || !n.props.events.includes(kind)) {
      return { emitted: false, accepted: false };
    }
    if (typeof this.onElementEvent !== 'function') throw new Error(`typed element event ${kind} has no host transport`);
    const result = this.onElementEvent(n.id, kind, data);
    return { emitted: true, accepted: keyEventAccepted(result) };
  }

  #emitElement(n, kind, data) {
    return this.#emitElementResult(n, kind, data).emitted;
  }

  #wireElement(n) {
    const el = n.el;
    const fixed = value => {
      const n = Math.round(Number(value) * 1000);
      if (!Number.isSafeInteger(n)) throw new RangeError('element event coordinate exceeds host integer range');
      return String(n);
    };
    const modifiers = e => ({ shift: Boolean(e.shiftKey), control: Boolean(e.ctrlKey), alt: Boolean(e.altKey), meta: Boolean(e.metaKey) });
    const pointer = (e, source = e) => ({ pointerId: String(source.pointerId ?? source.identifier ?? 0),
      x: fixed(source.clientX ?? 0), y: fixed(source.clientY ?? 0), buttons: String(source.buttons ?? e.buttons ?? 0),
      pressure: fixed(source.pressure ?? source.force ?? 0), modifiers: modifiers(e) });
    el.addEventListener('click', e => {
      if (this.window.performance?.now?.() < this.suppressClickUntil) { e.preventDefault(); return; }
      if (n.props.content.kind === 'link') {
        if (!n.props.enabled) {
          e.preventDefault();
          return;
        }
        const c = n.props.content;
        const unmodifiedPrimary = !(e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) &&
          (e.button === undefined || e.button === 0) && !e.defaultPrevented;
        const eligibleSpa = unmodifiedPrimary && c.target === '_self' &&
          n.props.events.includes('click') && this.#isSameOriginRouteLink(c.href);
        if (eligibleSpa) {
          e.preventDefault();
          this.#emitElement(n, 'click', null);
        }
        // Otherwise retain native browser anchor behavior (Ctrl/Cmd, middle click, target=_blank, external URL, unbound link).
        return;
      }
      this.#emitElement(n, 'click', null);
    });
    el.addEventListener('keydown', e => {
      if (!e.isComposing && ['Enter', ' '].includes(e.key) && !NATIVE_INTERACTIVE_TAGS.has(n.tag) && n.props.events.includes('click')) {
        if (this.#emitElement(n, 'click', null)) e.preventDefault();
      }
    });
    for (const [dom, kind] of [['keydown', 'keyDown'], ['keyup', 'keyUp']]) el.addEventListener(dom, e => {
      if (e.isComposing || e.defaultPrevented) return;
      const { emitted } = this.#emitElementResult(n, kind, keyEventPayload(e));
      if (emitted && e && typeof e === 'object') handledDocumentKeyEvents.add(e);
    });
    el.addEventListener('focus', () => {
      if (this.#suppressMoveFocusEvents) return;
      if (this.#lastModality === 'keyboard') el.setAttribute('data-focus-visible', 'true');
      else el.removeAttribute('data-focus-visible');
      this.#emitElement(n, 'focus', null);
    });
    el.addEventListener('blur', () => {
      if (this.#suppressMoveFocusEvents) return;
      el.removeAttribute('data-focus-visible');
      this.#emitElement(n, 'blur', null);
    });
    let previousScroll = [el.scrollLeft ?? 0, el.scrollTop ?? 0];
    el.addEventListener('scroll', () => {
      const x = el.scrollLeft ?? 0, y = el.scrollTop ?? 0;
      this.#emitElement(n, 'scroll', { x: fixed(x), y: fixed(y), deltaX: fixed(x - previousScroll[0]), deltaY: fixed(y - previousScroll[1]) });
      previousScroll = [x, y];
    });
    const points = new Map(); let pinchDistance = null;
    for (const [dom, kind] of [['pointerdown', 'pointerDown'], ['pointermove', 'pointerMove'], ['pointerup', 'pointerUp'], ['pointercancel', 'pointerCancel']]) el.addEventListener(dom, e => {
      this.#emitElement(n, kind, pointer(e));
      if (!n.props.events.some(k => ['pan', 'pinch', 'swipe'].includes(k)) || !n.props.enabled) return;
      const id = e.pointerId ?? 0;
      if (dom === 'pointerdown') points.set(id, { x: e.clientX, y: e.clientY, startX: e.clientX, startY: e.clientY });
      const p = points.get(id);
      if (!p) return;
      p.x = e.clientX; p.y = e.clientY;
      const gesture = { x: fixed(p.x), y: fixed(p.y), deltaX: fixed(p.x - p.startX), deltaY: fixed(p.y - p.startY), scale: '1000' };
      if (dom === 'pointermove') {
        this.#emitElement(n, 'pan', gesture);
        if (points.size === 2) {
          const [a, b] = points.values(); const distance = Math.hypot(a.x - b.x, a.y - b.y);
          if (pinchDistance === null) pinchDistance = Math.hypot(a.startX - b.startX, a.startY - b.startY);
          if (pinchDistance > 0) this.#emitElement(n, 'pinch', { ...gesture, scale: fixed(distance / pinchDistance) });
        }
      }
      if (dom === 'pointerup') {
        if (Math.hypot(p.x - p.startX, p.y - p.startY) >= MOVE_SLOP_PX) this.#emitElement(n, 'swipe', gesture);
        points.delete(id); pinchDistance = null;
      }
      if (dom === 'pointercancel') { points.clear(); pinchDistance = null; }
    });
    for (const [dom, kind] of [['touchstart', 'touchStart'], ['touchmove', 'touchMove'], ['touchend', 'touchEnd'], ['touchcancel', 'touchCancel']]) el.addEventListener(dom, e => {
      this.#emitElement(n, kind, Array.from(e.changedTouches ?? [], touch => pointer(e, touch)));
    });
    for (const [dom, kind] of [['pointerenter', 'pointerEnter'], ['pointerleave', 'pointerLeave'], ['dblclick', 'doubleClick'], ['lakeport:longpress', 'longPress']]) el.addEventListener(dom, e => {
      this.#emitElement(n, kind, pointer(e));
    });
    el.addEventListener('contextmenu', e => {
      if (this.#emitElement(n, 'contextMenu', pointer(e))) e.preventDefault?.();
    });
    el.addEventListener('wheel', e => {
      this.#emitElement(n, 'wheel', {
        x: fixed(e.clientX),
        y: fixed(e.clientY),
        deltaX: fixed(e.deltaX),
        deltaY: fixed(e.deltaY),
        deltaZ: fixed(e.deltaZ),
        deltaMode: String(Math.max(0, Math.trunc(e.deltaMode ?? 0))),
        modifiers: modifiers(e),
      });
    });
    el.addEventListener('beforeinput', e => {
      const it = String(e.inputType ?? '');
      const biKind = it === 'insertText' ? 'insertText'
        : it === 'insertFromPaste' ? 'insertFromPaste'
        : it === 'deleteContentBackward' ? 'deleteBackward'
        : it === 'deleteContentForward' ? 'deleteForward'
        : it === 'historyUndo' ? 'historyUndo'
        : it === 'historyRedo' ? 'historyRedo'
        : it === 'insertCompositionText' ? 'insertCompositionText'
        : 'other';
      const detail = e.detail ?? {};
      const selStart = typeof detail.selectionStart === 'number' ? String(Math.max(0, Math.trunc(detail.selectionStart)))
        : (typeof el.selectionStart === 'number' ? String(el.selectionStart) : null);
      const selEnd = typeof detail.selectionEnd === 'number' ? String(Math.max(0, Math.trunc(detail.selectionEnd)))
        : (typeof el.selectionEnd === 'number' ? String(el.selectionEnd) : null);
      this.#emitElement(n, 'beforeInput', {
        kind: biKind,
        data: String(e.data ?? detail.data ?? ''),
        selectionStart: selStart,
        selectionEnd: selEnd,
        composition: null,
        isComposing: Boolean(e.isComposing),
      });
    });
  }


  #apply(op, pending) {
    switch (op.type) {
      case 'setElement': {
        const n = this.#need(op.id);
        if (n.kind !== 'element') throw new Error('setElement on non-element');
        const physical=n.value;
        Object.assign(n, elementNodeFields(op.props));
        if (op.props.content.kind === 'input') {
          n.keepDomValue=op.valueWrite[0]===0;
          n.forceValueWrite=op.valueWrite[0]===1;
          if(n.keepDomValue) n.value=physical; else n.value=op.valueWrite[1];
        }
        if (op.props.flip) this.flipNodes.set(n.id, n); else this.flipNodes.delete(n.id);
        this.#style(n, n.props.presentation);
        this.#paint(n);
        if (n.props?.a11y?.focusCommand) this.#pendingFocus.push(n.props.a11y.focusCommand);
        delete n.keepDomValue; delete n.forceValueWrite;
        break;
      }
      case 'createElement': case 'createText':
        this.#create(op.id, CREATE_KIND[op.type], initOf(op), pending.get(op.id));
        break;
      case 'setText': {
        const n = this.#need(op.id);
        n.value = op.value;
        this.#setText(n, op.value);
        break;
      }
      case 'place': {
        const n = this.#need(op.id);
        if (op.parent === null) {
          this.#moveDomChild(this.container, n.el, op.index);
        } else {
          const pNode = this.#need(op.parent);
          if (pNode.nativeMounted || pNode.tag === 'img' || pNode.tag === 'hr') {
            if (this.#subtreeHasComposing(n.el)) {
              throw this.#compositionRefusal(
                'native-or-void-container',
                op,
                'Cannot place an actively composing subtree into a native-mounted or void container',
              );
            }
            if (n.el.parentNode) n.el.remove();
          } else {
            this.#moveDomChild(pNode.el, n.el, op.index);
          }
        }
        if (n.parentId !== undefined && n.parentId !== null && n.parentId !== op.parent) {
          const prevParent = this.nodes.get(n.parentId);
          if (prevParent) {
            const prevIdx = prevParent.lpChildren.indexOf(n.id);
            if (prevIdx >= 0) prevParent.lpChildren.splice(prevIdx, 1);
          }
        }
        n.parentId = op.parent;
        if (op.parent !== null) {
          const pNode = this.nodes.get(op.parent);
          if (pNode) {
            const curIdx = pNode.lpChildren.indexOf(n.id);
            if (curIdx >= 0) pNode.lpChildren.splice(curIdx, 1);
            const insertIdx = Math.min(Math.max(0, op.index), pNode.lpChildren.length);
            pNode.lpChildren.splice(insertIdx, 0, n.id);
          }
        }
        this.#selectHandoff.place(n, op.parent === null ? null : this.nodes.get(op.parent));
        break;
      }
      default: throw new Error(`unknown op ${op.type}`);
    }
  }

  #canUseMoveBefore(parent, el, ref = null) {
    if (!parent || !el || typeof parent.moveBefore !== 'function') return false;
    if (!el.isConnected || !parent.isConnected) return false;
    if (el.parentNode === null || el === parent) return false;
    if (el.nodeType !== 1 && el.nodeType !== 3 && el.nodeType !== 8) return false;
    if (typeof el.contains === 'function' && el.contains(parent)) return false;
    if (ref !== null && ref !== undefined && ref.parentNode !== parent) return false;
    if (typeof el.getRootNode !== 'function' || typeof parent.getRootNode !== 'function') return false;
    return el.getRootNode() === parent.getRootNode();
  }

  #subtreeHasComposing(el) {
    if (!el) return false;
    for (const node of this.nodes.values()) {
      if (node.composing && node.el && (node.el === el || (typeof el.contains === 'function' && el.contains(node.el)))) {
        return true;
      }
    }
    return false;
  }

  #subtreeHasActive(el, active) {
    return Boolean(active && el && (active === el || (typeof el.contains === 'function' && el.contains(active))));
  }

  #captureScrolls(el, out = []) {
    const recordScroll = (nodeEl) => {
      const sx = Number(nodeEl?.scrollLeft ?? 0);
      const sy = Number(nodeEl?.scrollTop ?? 0);
      if ((Number.isFinite(sx) && sx !== 0) || (Number.isFinite(sy) && sy !== 0)) {
        out.push([nodeEl, Number.isFinite(sx) ? sx : 0, Number.isFinite(sy) ? sy : 0]);
      }
    };
    if (el?.nodeType === 1) {
      recordScroll(el);
      if (typeof el.querySelectorAll === 'function') {
        try {
          for (const desc of el.querySelectorAll('*')) recordScroll(desc);
        } catch { /* synthetic DOM without universal selector */ }
      }
    }
    return out;
  }

  #restoreScrolls(scrolls) {
    for (const [nodeEl, sx, sy] of scrolls) {
      try { nodeEl.scrollLeft = sx; } catch {}
      try { nodeEl.scrollTop = sy; } catch {}
    }
  }

  /**
   * Place `el` at post-detach child index `index` under `parent`.
   * 1. Prefers WHATWG atomic `parent.moveBefore` when spec preconditions hold
   *    (preserves focus, selection, scroll offsets, and live IME composition across
   *    same-parent reorder and same-root reparenting).
   * 2. Same-parent compatibility path (when `moveBefore` is unavailable or rejected):
   *    if `el` holds focus or live IME composition (and intervening siblings do not
   *    also hold live composition), keeps `el` connected and relocates the intervening
   *    siblings around `el` in exact order while preserving their scroll offsets.
   *    This avoids detaching `el`, eliminating blur/focus churn and preserving live
   *    IME preedit across arbitrary same-parent reorders.
   * 3. Cross-parent / cross-root / rejected-`moveBefore` compatibility path:
   *    refuses explicitly without detaching, clearing `node.composing`, or fabricating
   *    `compositionend` if `el` holds an active composition; for non-composing subtrees,
   *    uses `insertBefore` with scroll and focus/selection restoration.
   */
  #moveDomChild(parent, el, index) {
    const children = parent.childNodes;
    const len = children.length;
    const clamped = Math.max(0, index);
    if (children[clamped] === el) return;
    let curPos = -1;
    for (let i = 0; i < len; i++) {
      if (children[i] === el) { curPos = i; break; }
    }
    let ref;
    let target = clamped;
    if (curPos >= 0) {
      target = Math.min(clamped, len - 1);
      if (target === curPos) return;
      ref = target < curPos ? (children[target] ?? null) : (children[target + 1] ?? null);
    } else {
      ref = children[clamped] ?? null;
    }

    let moveBeforeRejected = false;
    if (this.#canUseMoveBefore(parent, el, ref)) {
      try {
        parent.moveBefore(el, ref);
        this.stats.moved++;
        this.stats.movedAtomic++;
        return;
      } catch {
        // Fall through to compatibility move when the engine rejects moveBefore.
        moveBeforeRejected = true;
      }
    }

    const doc = this.document;
    const active = doc?.activeElement ?? null;
    const elHasComposing = this.#subtreeHasComposing(el);
    const elHasActive = this.#subtreeHasActive(el, active);

    if (curPos >= 0 && (elHasComposing || elHasActive)) {
      const start = curPos < target ? curPos + 1 : target;
      const end = curPos < target ? target : curPos - 1;
      const intervening = [];
      let interveningHasComposing = false;
      let interveningHasActive = false;
      for (let i = start; i <= end; i++) {
        const sib = children[i];
        intervening.push(sib);
        if (this.#subtreeHasComposing(sib)) interveningHasComposing = true;
        if (this.#subtreeHasActive(sib, active)) interveningHasActive = true;
      }

      if (elHasComposing && interveningHasComposing) {
        throw this.#compositionRefusal(
          moveBeforeRejected ? 'moveBefore-rejected' : 'conflicting-composing-siblings',
          { type: 'place', index },
          moveBeforeRejected
            ? 'Element.prototype.moveBefore threw during composing same-parent move and anchored fallback is blocked by another composing sibling'
            : 'Cannot reorder two simultaneously composing siblings without Element.prototype.moveBefore',
        );
      }

      if (!interveningHasComposing && (elHasComposing || !interveningHasActive)) {
        const anchorRef = curPos < target ? el : (children[curPos + 1] ?? null);
        const scrolls = [];
        for (const sib of intervening) this.#captureScrolls(sib, scrolls);
        let sel = null;
        if (interveningHasActive) {
          try {
            if (typeof active.selectionStart === 'number' && typeof active.selectionEnd === 'number') {
              sel = [active.selectionStart, active.selectionEnd, active.selectionDirection ?? 'none'];
            }
          } catch { sel = null; }
        }
        this.#suppressMoveFocusEvents = true;
        try {
          for (const sib of intervening) {
            parent.insertBefore(sib, anchorRef);
          }
          this.#restoreScrolls(scrolls);
          if (interveningHasActive && doc?.activeElement !== active && active.isConnected && typeof active.focus === 'function') {
            try { active.focus({ preventScroll: true }); } catch {}
            if (sel && typeof active.setSelectionRange === 'function') {
              try { active.setSelectionRange(sel[0], sel[1], sel[2]); } catch {}
            }
          }
        } finally {
          this.#suppressMoveFocusEvents = false;
        }
        this.stats.moved++;
        this.stats.movedFallback++;
        this.stats.movedFallbackAnchored++;
        return;
      }
    }

    if (elHasComposing && el.parentNode !== null) {
      const bothConnected = Boolean(el.isConnected && parent.isConnected);
      const hasBothGetRoot = typeof el.getRootNode === 'function' && typeof parent.getRootNode === 'function';
      const sameRoot = hasBothGetRoot
        ? el.getRootNode() === parent.getRootNode()
        : (el.ownerDocument ?? null) === (parent.ownerDocument ?? null);
      const reason = moveBeforeRejected
        ? 'moveBefore-rejected'
        : ((bothConnected && !sameRoot)
          ? 'cross-root-no-moveBefore'
          : (typeof parent.moveBefore !== 'function'
            ? 'cross-parent-no-moveBefore'
            : (!bothConnected
              ? 'disconnected-moveBefore-unavailable'
              : 'cross-root-no-moveBefore')));
      throw this.#compositionRefusal(
        reason,
        { type: 'place', index },
        `Cannot preserve active IME composition across ${reason}`,
      );
    }

    let sel = null;
    if (elHasActive) {
      try {
        if (typeof active.selectionStart === 'number' && typeof active.selectionEnd === 'number') {
          sel = [active.selectionStart, active.selectionEnd, active.selectionDirection ?? 'none'];
        }
      } catch { sel = null; }
    }
    const scrolls = this.#captureScrolls(el);

    this.#suppressMoveFocusEvents = true;
    try {
      parent.insertBefore(el, ref);
      this.#restoreScrolls(scrolls);
      if (elHasActive && doc?.activeElement !== active && active.isConnected && typeof active.focus === 'function') {
        try { active.focus({ preventScroll: true }); } catch {}
        if (sel && typeof active.setSelectionRange === 'function') {
          try { active.setSelectionRange(sel[0], sel[1], sel[2]); } catch {}
        }
      }
    } finally {
      this.#suppressMoveFocusEvents = false;
    }
    this.stats.moved++;
    this.stats.movedFallback++;
  }

  #need(id) {
    const n = this.nodes.get(id);
    if (!n) throw new Error(`DOM node ${id} missing`);
    return n;
  }

  #removeSubtree(removed) {
    for (const r of removed) {
      const n = this.nodes.get(r.id);
      if (!n) continue;
      if (this.gesture && this.gesture.node === n) this.#cancelGesture();
      if (this.drag && this.drag.node === n) this.#endDrag();
      if (this.over === n) this.over = null;
      this.#disposeNativeInstance(n);
      this.flipNodes.delete(n.id);
      if (n.domId && this.byDomId.get(n.domId) === n) this.byDomId.delete(n.domId);
      if (n.parentId !== undefined && n.parentId !== null) {
        const pNode = this.nodes.get(n.parentId);
        if (pNode) {
          const idx = pNode.lpChildren.indexOf(n.id);
          if (idx >= 0) pNode.lpChildren.splice(idx, 1);
        }
      }
      n.el.remove();
      this.#selectHandoff.remove(r.id);
      this.nodes.delete(r.id);
      this.stats.removed++;
    }
  }

  /* ----------------------------------------------------------------------------------- styles */

  #style(n, s) {
    const el = n.el;
    const cls = s?.className ?? '';
    if ((el.getAttribute('class') ?? '') !== cls) {
      if (cls) el.setAttribute('class', cls); else el.removeAttribute('class');
    }
    if (this.#contentKind(n) === 'input') {
      const ph = n.props?.content.placeholder ?? '';
      if ((el.getAttribute('placeholder') ?? '') !== ph) {
        if (ph) el.setAttribute('placeholder', ph); else el.removeAttribute('placeholder');
      }
    }
    const vars = new Map(s?.vars ?? []);
    for (const k of n.ownedVars) if (!vars.has(k)) el.style.removeProperty(k);
    for (const [k, v] of vars) if (el.style.getPropertyValue(k) !== v) el.style.setProperty(k, v);
    n.ownedVars = new Set(vars.keys());
    const attrs = new Map();
    for (const [k, v] of s?.attrs ?? []) {
      if (RESERVED_DATA.has(k)) throw new Error(`reserved data attribute: ${k}`);
      attrs.set(k, v);
    }
    for (const k of n.ownedAttrs) if (!attrs.has(k)) el.removeAttribute('data-' + k);
    for (const [k, v] of attrs) if (el.getAttribute('data-' + k) !== v) el.setAttribute('data-' + k, v);
    n.ownedAttrs = new Set(attrs.keys());
    this.#semanticProperties(n);
    n.dragPayload = n.props?.draggable ?? null;
    n.dropZone = n.props?.dropZone ?? null;
    if (n.dragPayload !== null) { if (el.getAttribute('draggable') !== 'true') el.setAttribute('draggable', 'true'); }
    else el.removeAttribute('draggable');
    n.style = s;
    this.stats.styled++;
  }

  #semanticProperties(n) {
    if (n.kind !== 'element') return;
    const p = n.props, c = p.content, el = n.el, a11y = p.a11y ?? null;

    // 1. Control-specific HTML attributes (tracked in ownedControlAttrs for clean updates)
    const ctrlAttrs = new Map();
    if (c.kind === 'link') {
      ctrlAttrs.set('href', c.href);
      if (c.target && c.target !== '_self') ctrlAttrs.set('target', c.target);
      if (c.rel !== null && c.rel !== undefined) ctrlAttrs.set('rel', c.rel);
    } else if (c.kind === 'input') {
      if (c.min !== null && c.min !== undefined) ctrlAttrs.set('min', c.min);
      if (c.max !== null && c.max !== undefined) ctrlAttrs.set('max', c.max);
      if (c.step !== null && c.step !== undefined) ctrlAttrs.set('step', c.step);
      if (c.required) ctrlAttrs.set('required', '');
      if (c.readOnly) ctrlAttrs.set('readonly', '');
      if (c.autoComplete !== null && c.autoComplete !== undefined) ctrlAttrs.set('autocomplete', c.autoComplete);
      if (c.name !== null && c.name !== undefined) ctrlAttrs.set('name', c.name);
      if (c.form !== null && c.form !== undefined) ctrlAttrs.set('form', c.form);
    } else if (c.kind === 'select') {
      if (c.name !== null && c.name !== undefined) ctrlAttrs.set('name', c.name);
      if (c.multiple) ctrlAttrs.set('multiple', '');
      if (c.required) ctrlAttrs.set('required', '');
      if (c.form !== null && c.form !== undefined) ctrlAttrs.set('form', c.form);
      if (c.error !== null && c.error !== undefined) ctrlAttrs.set('aria-invalid', 'true');
    } else if (c.kind === 'label') {
      if (c.htmlFor !== null && c.htmlFor !== undefined) ctrlAttrs.set('for', c.htmlFor);
    } else if (c.kind === 'form') {
      if (c.noValidate) ctrlAttrs.set('novalidate', '');
      if (c.valid !== null && c.valid !== undefined) {
        ctrlAttrs.set('data-valid', c.valid ? 'true' : 'false');
        if (!c.valid) ctrlAttrs.set('aria-invalid', 'true');
      }
    }
    for (const key of n.ownedControlAttrs) if (!ctrlAttrs.has(key)) el.removeAttribute(key);
    for (const [key, value] of ctrlAttrs) if (el.getAttribute(key) !== value) el.setAttribute(key, value);
    n.ownedControlAttrs = new Set(ctrlAttrs.keys());

    // 2. Accessibility & ARIA attributes (explicit a11y takes precedence over inferred defaults)
    const effectiveAriaLabel = (a11y && a11y.ariaLabel !== null) ? a11y.ariaLabel : (p.label || null);
    if (effectiveAriaLabel !== null) el.setAttribute('aria-label', effectiveAriaLabel);
    else if (c.kind !== 'input') el.removeAttribute('aria-label');

    if ('disabled' in el && c.kind !== 'option' && c.kind !== 'optgroup') el.disabled = !p.enabled;
    const effectiveAriaDisabled = (a11y && a11y.ariaDisabled !== null)
      ? (a11y.ariaDisabled ? 'true' : 'false')
      : (p.enabled ? 'false' : 'true');
    el.setAttribute('aria-disabled', effectiveAriaDisabled);

    // Role & tabIndex: explicit a11y overrides inferred defaults; native controls keep native semantics.
    const explicitRole = a11y?.role ?? null;
    const explicitTabIndex = a11y && a11y.tabIndex !== null ? String(a11y.tabIndex) : null;
    if (explicitRole !== null) {
      el.setAttribute('role', explicitRole);
    } else if (!NATIVE_INTERACTIVE_TAGS.has(n.tag)) {
      const clickable = p.events.includes('click');
      if (clickable) el.setAttribute('role', 'button'); else el.removeAttribute('role');
    } else {
      el.removeAttribute('role');
    }

    if (explicitTabIndex !== null) {
      el.setAttribute('tabindex', explicitTabIndex);
    } else if (c.kind === 'link') {
      if (!p.enabled) el.setAttribute('tabindex', '-1'); else el.removeAttribute('tabindex');
    } else if (!NATIVE_INTERACTIVE_TAGS.has(n.tag)) {
      const clickable = p.events.includes('click');
      const focusable = clickable || p.events.some(kind => ['keyDown', 'keyUp', 'focus', 'blur'].includes(kind));
      if (focusable) el.setAttribute('tabindex', p.enabled ? '0' : '-1'); else el.removeAttribute('tabindex');
    } else {
      el.removeAttribute('tabindex');
    }

    // Tracked ARIA + DOM id attributes from A11yProps
    const a11yAttrs = new Map();
    const nextDomId = a11y?.id ?? null;
    if (n.domId !== nextDomId) {
      if (n.domId && this.byDomId.get(n.domId) === n) this.byDomId.delete(n.domId);
      n.domId = nextDomId;
      if (nextDomId) this.byDomId.set(nextDomId, n);
    }
    if (a11y) {
      if (a11y.id !== null) a11yAttrs.set('id', a11y.id);
      if (a11y.ariaLabelledBy !== null) a11yAttrs.set('aria-labelledby', a11y.ariaLabelledBy);
      if (a11y.ariaDescribedBy !== null) a11yAttrs.set('aria-describedby', a11y.ariaDescribedBy);
      if (a11y.ariaExpanded !== null) a11yAttrs.set('aria-expanded', a11y.ariaExpanded ? 'true' : 'false');
      if (a11y.ariaSelected !== null) a11yAttrs.set('aria-selected', a11y.ariaSelected ? 'true' : 'false');
      if (a11y.ariaChecked !== null) a11yAttrs.set('aria-checked', a11y.ariaChecked);
      if (a11y.ariaPressed !== null) a11yAttrs.set('aria-pressed', a11y.ariaPressed);
      if (a11y.ariaHidden !== null) a11yAttrs.set('aria-hidden', a11y.ariaHidden ? 'true' : 'false');
      if (a11y.ariaLive !== null) a11yAttrs.set('aria-live', a11y.ariaLive);
      if (a11y.ariaModal !== null) a11yAttrs.set('aria-modal', a11y.ariaModal ? 'true' : 'false');
      if (a11y.ariaControls !== null) a11yAttrs.set('aria-controls', a11y.ariaControls);
      if (a11y.ariaCurrent !== null) a11yAttrs.set('aria-current', a11y.ariaCurrent);
    }
    for (const key of n.ownedA11y) if (!a11yAttrs.has(key)) el.removeAttribute(key);
    for (const [key, value] of a11yAttrs) if (el.getAttribute(key) !== value) el.setAttribute(key, value);
    n.ownedA11y = new Set(a11yAttrs.keys());

    // 3. SVG & Image & NativeView attributes
    const attrs = new Map(c.kind === 'svg' ? c.attributes.map(([key, value]) => [svgAttributeName(key), value]) : []);
    for (const key of n.ownedSvg) if (!attrs.has(key)) el.removeAttribute(key);
    for (const [key, value] of attrs) el.setAttribute(key, value);
    n.ownedSvg = new Set(attrs.keys());
    const imageAttrs = new Map();
    if (c.kind === 'image') {
      imageAttrs.set('src', resolveImgSrc(c.src)); imageAttrs.set('alt', c.alt);
      imageAttrs.set('loading', c.loading); imageAttrs.set('decoding', c.decoding);
      el.style.setProperty('object-fit', c.fit === 'scaleDown' ? 'scale-down' : c.fit);
      for (const key of ['width', 'height']) { if (c[key] !== null) el.style.setProperty(key, c[key]); else el.style.removeProperty(key); }
    }
    for (const key of n.ownedImgAttrs) if (!imageAttrs.has(key)) el.removeAttribute(key);
    for (const [key, value] of imageAttrs) el.setAttribute(key, value);
    n.ownedImgAttrs = new Set(imageAttrs.keys());
    this.#nativeViewAttrs(n);
  }

  #resolveNativeView(viewType) {
    if (this.ssgMode || !viewType) return null;
    if (this.nativeViews) {
      const local = typeof this.nativeViews.get === 'function'
        ? this.nativeViews.get(viewType)
        : this.nativeViews[viewType];
      if (local && typeof local.mount === 'function') return local;
    }
    return globalNativeViewRegistry.get(viewType);
  }

  #disposeNativeInstance(n) {
    const mounted = n.nativeMounted;
    if (!mounted) return false;
    // Retire before calling trusted code: cleanup may reenter reset/unmount.
    n.nativeMounted = null;
    n.el.removeAttribute('data-lp-native-mounted');
    try { mounted.cleanup?.call(mounted.def, n.el); }
    catch (error) {
      try { this.onWarning(`native-view cleanup failed: ${error?.message ?? error}`); } catch { /* diagnostics cannot block cleanup */ }
    }
    return true;
  }

  /** Release native instances across a code-generation change, retaining DOM/input identity. */
  releaseNativeViews() {
    for (const n of Array.from(this.nodes.values())) {
      if (n.nativeMounted) this.#unmountNativeView(n, true);
    }
  }

  #unmountNativeView(n, restoreChildren) {
    if (!this.#disposeNativeInstance(n)) return;
    n.el.removeAttribute('data-lp-native-mounted');
    while (n.el.firstChild) n.el.firstChild.remove();
    if (restoreChildren && n.kind === 'element' && n.tag !== 'img') {
      for (const cid of n.lpChildren) {
        const ch = this.nodes.get(cid);
        if (ch) n.el.appendChild(ch.el);
      }
    }
  }

  #nativeViewAttrs(n) {
    if (n.props?.content.kind !== 'nativeView') {
      if (n.nativeMounted) this.#unmountNativeView(n, false);
      return;
    }
    const viewType = n.props.content.viewType;
    const viewDef = viewType ? this.#resolveNativeView(viewType) : null;
    if (!viewDef) {
      if (n.nativeMounted) this.#unmountNativeView(n, true);
      else if (n.el.hasAttribute('data-lp-native-mounted')) n.el.removeAttribute('data-lp-native-mounted');
      return;
    }
    const rawProps = n.props.wire;
    const props = n.props.content.properties;
    if (this.#subtreeHasComposing(n.el)) {
      throw this.#compositionRefusal(
        'native-view-mount-detaches-composing',
        { type: 'setElement', id: n.id },
        'Cannot mount a native view over an actively composing input without detaching it',
      );
    }
    if (n.nativeMounted && (n.nativeMounted.viewType !== viewType || n.nativeMounted.def !== viewDef)) {
      this.#unmountNativeView(n, false);
    }
    if (this.nodes.get(n.id) !== n) return; // A reentrant cleanup may have removed this node.
    for (const cid of n.lpChildren) {
      const ch = this.nodes.get(cid);
      if (ch && ch.el.parentNode === n.el) ch.el.remove();
    }
    if (!n.nativeMounted) {
      while (n.el.firstChild) n.el.firstChild.remove();
      n.el.setAttribute('data-lp-native-mounted', '1');
      n.nativeMounted = { viewType, def: viewDef, rawProps, cleanup: viewDef.dispose ?? viewDef.unmount ?? null };
      viewDef.mount(n.el, props);
    } else {
      if (n.el.getAttribute('data-lp-native-mounted') !== '1') n.el.setAttribute('data-lp-native-mounted', '1');
      if (n.nativeMounted.rawProps !== rawProps) {
        n.nativeMounted.rawProps = rawProps;
        viewDef.update?.(n.el, props);
      }
    }
  }

  /* ----------------------------------------------------------------------------------- events */

  #nodeOf(target) {
    let el = target?.nodeType === 1 ? target : target?.parentElement;
    while (el && el !== this.container) {
      const n=this.identities.get(el);
      if(n && this.nodes.get(n.id)===n) return n;
      el = el.parentElement;
    }
    return null;
  }

  #ancestor(target, pred) {
    let n = this.#nodeOf(target);
    while (n) {
      if (pred(n)) return n;
      n = this.#nodeOf(n.el.parentElement);
    }
    return null;
  }

  #setOver(n) {
    if (this.over === n) return;
    if (this.over) this.over.el.removeAttribute('data-drag-over');
    this.over = n;
    if (n) n.el.setAttribute('data-drag-over', 'true');
  }

  #endDrag() {
    const d = this.drag;
    this.drag = null;
    this.#setOver(null);
    if (!d) return;
    d.node.el.removeAttribute('data-dragging');
    if (d.ghost) d.ghost.remove();
    if (d.cleanup) d.cleanup();
  }

  /** Report one drop for one gesture; the HTML5 and pointer paths both end here. */
  #deliverDrop(payload, zone) {
    if (!Number.isSafeInteger(payload) || zone === null || zone === undefined) return;
    this.stats.drops++;
    this.onDrop(payload, zone);
  }

  #containsEventTarget(e) {
    const c = this.container;
    if (!c) return false;
    const t = e?.target;
    if (t && (t === c || c.contains?.(t))) return true;
    if (typeof e?.composedPath === 'function') {
      try {
        if (e.composedPath().includes(c)) return true;
      } catch { /* ignore synthetic events */ }
    }
    return false;
  }

  #rootMostKeySubscriber(kind) {
    const roots = [];
    for (const child of Array.from(this.container?.childNodes ?? [])) {
      const n = this.identities.get(child);
      if (n && this.nodes.get(n.id) === n && n.parentId === null) roots.push(n);
    }
    if (roots.length === 0) {
      for (const n of this.nodes.values()) {
        if (n.parentId === null || n.parentId === undefined) roots.push(n);
      }
    }
    const queue = [...roots];
    const seen = new Set();
    for (let i = 0; i < queue.length; i++) {
      const n = queue[i];
      if (!n || seen.has(n.id)) continue;
      seen.add(n.id);
      if (n.kind === 'element' && n.props?.enabled && n.props.events?.includes(kind)) {
        return n;
      }
      for (const cid of n.lpChildren ?? []) {
        const child = this.nodes.get(cid);
        if (child && !seen.has(child.id)) queue.push(child);
      }
    }
    return null;
  }

  #documentKeyPriorityScore() {
    try {
      const p = this.#documentKeyPriority ? Number(this.#documentKeyPriority()) : 0;
      return Number.isFinite(p) ? p : 0;
    } catch { return 0; }
  }

  /**
   * Document-level key fallback when no mounted Lakeport root contains `e.target`.
   * Deterministic multi-session rule: among active non-staging renderers on the same
   * document, prefer highest priority (the history-managing primary session, priority 1,
   * before secondary sessions, priority 0) and break ties by mount order, selecting the
   * first renderer with an enabled root-most subscriber (BFS from semantic roots).
   */
  #handleDocumentKey(kind, e) {
    if (this.ssgMode || this.#staging) return;
    if (!e || e.isComposing || e.defaultPrevented || handledDocumentKeyEvents.has(e)) return;
    if (isEditableKeyTarget(e.target)) return;
    const set = activeRenderersByDoc.get(this.document);
    if (!set || !set.has(this)) return;
    for (const r of set) {
      if (r.#containsEventTarget(e)) return;
    }
    let owner = null;
    let ownerSubscriber = null;
    let ownerPriority = -Infinity;
    for (const r of set) {
      if (r.ssgMode || r.#staging) continue;
      const prio = r.#documentKeyPriorityScore();
      if (prio <= ownerPriority) continue;
      const sub = r.#rootMostKeySubscriber(kind);
      if (sub) {
        owner = r;
        ownerSubscriber = sub;
        ownerPriority = prio;
      }
    }
    if (owner !== this || !ownerSubscriber) return;
    handledDocumentKeyEvents.add(e);
    const { accepted } = this.#emitElementResult(ownerSubscriber, kind, keyEventPayload(e));
    if (accepted) e.preventDefault?.();
  }

  #listen() {
    const c = this.container;
    if (!this.ssgMode && !this.#staging) registerDocumentRenderer(this.document, this);
    const listen=(target,type,listener)=>{
      target.addEventListener(type,listener);this.#rootListeners.push([target,type,listener]);
    };
    listen(c,'dragstart', e => {
      const n = this.#ancestor(e.target, x => x.dragPayload !== null);
      if (!n) return;
      if (this.drag?.mode === 'pointer') { e.preventDefault(); return; } // the pointer drag already won
      this.#cancelGesture(); // HTML5 wins: the pending pointer gesture never activates
      this.#endDrag();
      this.drag = { node: n, payload: n.dragPayload, mode: 'html5' };
      try {
        e.dataTransfer.setData(DRAG_MIME, String(n.dragPayload));
        e.dataTransfer.setData('text/plain', String(n.dragPayload));
        e.dataTransfer.effectAllowed = 'move';
      } catch { /* synthetic event without a data store */ }
      n.el.setAttribute('data-dragging', 'true');
    });
    listen(c,'dragover', e => {
      if (this.drag?.mode === 'pointer') return;
      if (!this.drag && !Array.from(e.dataTransfer?.types ?? []).includes(DRAG_MIME)) return;
      const t = this.#ancestor(e.target, x => x.dropZone !== null);
      if (!t) { this.#setOver(null); return; }
      e.preventDefault();
      try { e.dataTransfer.dropEffect = 'move'; } catch { /* read-only in some engines */ }
      this.#setOver(t);
    });
    listen(c,'dragleave', e => {
      if (this.drag?.mode === 'pointer') return;
      if (this.over && !this.over.el.contains(e.relatedTarget)) this.#setOver(null);
    });
    listen(c,'drop', e => {
      if (this.drag?.mode === 'pointer') return;
      const t = this.#ancestor(e.target, x => x.dropZone !== null);
      if (!t) return;
      e.preventDefault();
      let payload = this.drag?.payload;
      if (payload === undefined || payload === null) {
        const raw = e.dataTransfer?.getData(DRAG_MIME);
        payload = raw ? Number(raw) : null;
      }
      const zone = t.dropZone;
      this.#endDrag();
      this.#deliverDrop(payload, zone);
    });
    listen(c,'dragend', () => { if (this.drag?.mode !== 'pointer') this.#endDrag(); });
    listen(c,'pointerdown', e => { this.#lastModality = 'pointer'; this.#pointerDown(e); });
    listen(this.document,'pointerdown', () => { this.#lastModality = 'pointer'; });
    listen(this.document,'mousedown', () => { this.#lastModality = 'pointer'; });
    listen(this.document,'touchstart', () => { this.#lastModality = 'pointer'; });
    listen(this.document,'keydown', e => {
      if (!e.metaKey && !e.ctrlKey && !e.altKey) this.#lastModality = 'keyboard';
      if (e.isComposing || e.defaultPrevented) return;
      if (e.key === 'Escape' && (this.drag || this.gesture)) { this.#cancelGesture(); this.#endDrag(); return; }
      this.#handleDocumentKey('keyDown', e);
    });
    listen(this.document,'keyup', e => {
      this.#handleDocumentKey('keyUp', e);
    });
  }

  #cancelGesture() {
    const g = this.gesture;
    if (!g) return;
    this.gesture = null;
    g.finish();
  }

  #touchActionNone(el) {
    try {
      const cs = this.window.getComputedStyle?.(el);
      return cs?.touchAction === 'none' || cs?.getPropertyValue?.('touch-action') === 'none';
    } catch { return false; }
  }

  #makeGhost(el, rect) {
    const body = this.document.body;
    if (!body || typeof el.cloneNode !== 'function') return null;
    const ghost = el.cloneNode(true);
    const strip = x => {
      for (const a of ['data-node', 'id', 'draggable', 'data-dragging', 'data-drag-over']) x.removeAttribute?.(a);
    };
    strip(ghost);
    for (const x of ghost.querySelectorAll?.('[data-node], [id], [draggable]') ?? []) strip(x);
    ghost.setAttribute('aria-hidden', 'true');
    ghost.setAttribute('data-lp-drag-ghost', 'true');
    Object.assign(ghost.style, { position: 'fixed', left: rect.left + 'px', top: rect.top + 'px', width: rect.width + 'px',
      height: rect.height + 'px', margin: '0', boxSizing: 'border-box', pointerEvents: 'none', zIndex: '2147483647',
      opacity: '0.9', transform: 'translate(0px, 0px)', willChange: 'transform' });
    body.appendChild(ghost);
    return ghost;
  }

  /**
   * Pointer drag (mouse, pen and touch). Mouse/pen arm at once and activate after DRAG_SLOP_PX of movement;
   * touch arms after LONG_PRESS_MS without moving MOVE_SLOP_PX (a move before that is a scroll), or at once
   * when the card has `touch-action: none`. An HTML5 `dragstart` before activation cancels the gesture; a
   * `dragstart` after activation is prevented, so exactly one path reports the drop.
   */
  #pointerDown(e) {
    if (e.isPrimary === false) return;
    if (e.pointerType === 'mouse' && e.button !== undefined && e.button !== 0) return;
    const tgt = e.target;
    const tname = String(tgt?.localName ?? tgt?.tagName ?? '').toLowerCase();
    if (tname === 'input' || tname === 'textarea' || tgt?.isContentEditable) return; // text editing, not dragging
    const n = this.#ancestor(tgt, x => x.dragPayload !== null);
    if (!n) return;
    this.#cancelGesture();
    const win = this.window;
    const doc = this.document;
    const touch = e.pointerType === 'touch';
    const g = { node: n, x: e.clientX, y: e.clientY, pointerId: e.pointerId, touch, armed: !touch || this.#touchActionNone(n.el),
      active: false, timer: null, done: false };
    const finish = () => {
      if (g.done) return;
      g.done = true;
      if (g.timer !== null) clearTimeout(g.timer);
      win.removeEventListener('pointermove', move);
      win.removeEventListener('pointerup', up);
      win.removeEventListener('pointercancel', cancel);
      doc.removeEventListener('touchmove', touchMove);
      doc.removeEventListener('contextmenu', contextMenu);
      if (this.gesture === g) this.gesture = null;
    };
    g.finish = finish;
    const activate = (cx, cy) => {
      if (this.nodes.get(n.id) !== n || !n.el.isConnected) { finish(); return; }
      g.active = true;
      this.#endDrag();
      const r = typeof n.el.getBoundingClientRect === 'function' ? n.el.getBoundingClientRect() : null;
      const rect = r ?? { left: g.x, top: g.y, width: 0, height: 0 };
      const ghost = this.#makeGhost(n.el, rect);
      this.drag = { node: n, payload: n.dragPayload, mode: 'pointer', ghost, cleanup: finish, pointerId: g.pointerId };
      n.el.setAttribute('data-dragging', 'true');
      this.stats.pointerDrags++;
      track(cx, cy);
    };
    const track = (cx, cy) => {
      const d = this.drag;
      if (d?.ghost) d.ghost.style.transform = `translate(${cx - g.x}px, ${cy - g.y}px)`;
      const hit = typeof doc.elementFromPoint === 'function' ? doc.elementFromPoint(cx, cy) : null;
      this.#setOver(hit ? this.#ancestor(hit, x => x.dropZone !== null) : null);
    };
    const touchMove = ev => { if (g.active) ev.preventDefault(); };
    const contextMenu = ev => { if (g.touch) ev.preventDefault(); };
    const move = ev => {
      if (ev.pointerId !== g.pointerId) return;
      const dist = Math.hypot(ev.clientX - g.x, ev.clientY - g.y);
      if (!g.active) {
        if (g.armed) { if (dist > DRAG_SLOP_PX) { ev.preventDefault?.(); activate(ev.clientX, ev.clientY); } }
        else if (dist > MOVE_SLOP_PX) finish(); // a scroll, not a drag
        return;
      }
      ev.preventDefault?.();
      track(ev.clientX, ev.clientY);
    };
    const up = ev => {
      if (ev.pointerId !== g.pointerId) return;
      const wasActive = g.active;
      finish();
      if (!wasActive) return;
      track(ev.clientX, ev.clientY);
      const t = this.over;
      const payload = this.drag?.payload;
      this.#endDrag();
      this.suppressClickUntil = (win.performance?.now?.() ?? 0) + 400;
      if (t) this.#deliverDrop(payload, t.dropZone);
    };
    const cancel = ev => {
      if (ev.pointerId !== g.pointerId) return;
      const wasActive = g.active;
      finish();
      if (wasActive) this.#endDrag();
    };
    if (touch && !g.armed) {
      g.timer = setTimeout(() => { g.timer = null; if (!g.done) activate(g.x, g.y); }, LONG_PRESS_MS);
    }
    this.gesture = g;
    win.addEventListener('pointermove', move, { passive: false });
    win.addEventListener('pointerup', up);
    win.addEventListener('pointercancel', cancel);
    doc.addEventListener('touchmove', touchMove, { passive: false });
    doc.addEventListener('contextmenu', contextMenu);
  }
}
