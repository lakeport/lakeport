import test from 'node:test';
import assert from 'node:assert/strict';
import { decodeElementProps, INPUT_TYPES } from '../web-runtime/element.mjs';
import { canonicalOp, ViewMirror } from '../web-runtime/view-mirror.mjs';
import { DomRenderer } from '../web-runtime/dom-renderer.mjs';
import {
  createDocument,
  createEvent,
  serializeChildren,
  composePage,
  loadPage,
} from '../web-runtime/ssg-prerender.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { W } from './fixtures/actual-codec.mjs';
import { CanonicalHost } from './fixtures/canonical-host.mjs';
import { dto, frame, emptyHeld } from './fixtures/schema3.mjs';

const props = (content = [0, 0], options = {}) => decodeElementProps(dto(content, options));

function makeHost(options = {}) {
  const document = createDocument({ url: options.url ?? 'http://lakeport.invalid/' });
  const root = document.createElement('div');
  root.setAttribute('id', 'lakeport-root');
  document.body.appendChild(root);
  const client = new CanonicalHost();
  const mirror = new ViewMirror(client);
  const renderer = new DomRenderer(root, { document, ...options });
  let seq = 0;
  function commit(ops) {
    const normalized = ops.map(op =>
      op.type === 'setElement' ? { ...op, valueWrite: op.valueWrite ?? [0] } : op);
    const packet = client.accept(frame(normalized, seq), emptyHeld(seq), undefined, seq);
    seq++;
    mirror.accepted(packet.header.generation);
    renderer.commit(packet.ops.map(op => ({ op: canonicalOp(op), removed: null })));
  }
  return { document, root, mirror, renderer, commit, client };
}

function makeMockSession({ frames, defaultTitle = 'Shell Default', url = 'http://lakeport.invalid/' }) {
  const document = createDocument({ url });
  document.title = defaultTitle;
  const root = document.createElement('div');
  root.setAttribute('id', 'lakeport-root');
  document.body.appendChild(root);
  const host = new CanonicalHost();
  let step = 0;
  let seq = 0;
  let started = false;
  let lastAccepted = null;

  const client = {
    codec: W,
    info: { caps: { input: 262144, publicCap: 262144, heldCap: 262144 } },
    init() { started = true; return { ok: true, statusName: 'ok' }; },
    dispose() { started = false; return { ok: true }; },
    lifecycle() { return started ? 1 : 0; },
    reserve() { return 0; },
    callToken() { return seq; },
    canonicalIds() { return host.canonicalIds(); },
    canonicalNode(id) { return host.canonicalNode(id); },
    canonicalRoots() { return host.canonicalRoots(); },
    canonicalRouters() { return host.canonicalRouters(); },
    canonicalObserveInput(id, gen, txt) { return host.canonicalObserveInput(id, gen, txt); },
    dispatch(reqBytes) {
      const entry = frames[step++];
      if (!entry) throw new Error(`unexpected dispatch at step ${step - 1}`);
      if (entry.refuse) {
        lastAccepted = {
          status: 'refused',
          rejectDTO: [entry.refuse.kind ?? 1, entry.refuse.a ?? 0, entry.refuse.b ?? 0, entry.refuse.c ?? 0, entry.refuse.d ?? 0],
        };
        return { class: 'refused', token: step, publicBytes: new Uint8Array(0) };
      }
      const ops = entry.ops.map(op =>
        op.type === 'setElement' ? { ...op, valueWrite: op.valueWrite ?? [0] } : op);
      const gen = seq + 1;
      const pubBytes = frame(ops, seq, gen);
      const heldBytes = emptyHeld(seq, gen);
      const packet = host.accept(pubBytes, heldBytes, undefined, seq);
      seq++;
      lastAccepted = {
        status: 'installed',
        header: {
          ...packet.header,
          generation: gen,
          hostDeliveryCommit: gen,
          nextTransportSeq: seq,
          phase: 'idle',
          readiness: 'ready',
          outcome: 'installed',
        },
        snapshot: null,
        ops: packet.ops,
        presented: [],
      };
      return { class: 'installed', token: step, publicBytes: pubBytes };
    },
    acceptCanonical() { return lastAccepted; },
  };

  const session = new LakeportSession({ client, container: root, document });
  return { document, root, session, client };
}

/* =========================================================================
 * 1. Tranche 1c: RouterProps.title & single authoritative router owner
 * ========================================================================= */

test('Tranche 1c: RouterProps.title updates on init, navigation, title-only change, empty string, none restore, unmount restore, and refused commit', () => {
  const { document, session } = makeMockSession({
    defaultTitle: 'Lakeport Shell',
    frames: [
      // 0: initialize with title "Home — Docs"
      { ops: [{ type: 'createElement', id: 1, props: props([0, 0], { router: ['/', false, 'Home — Docs'] }) }, { type: 'place', id: 1, parent: null, index: 0 }] },
      // 1: navigate to /settings with title "Settings"
      { ops: [{ type: 'setElement', id: 1, props: props([0, 0], { router: ['/settings', true, 'Settings'] }) }] },
      // 2: title-only update on same route
      { ops: [{ type: 'setElement', id: 1, props: props([0, 0], { router: ['/settings', true, 'Settings (2 unread)'] }) }] },
      // 3: refused commit must NOT change document.title
      { refuse: { kind: 1 } },
      // 4: explicit empty title (some "") clears document.title
      { ops: [{ type: 'setElement', id: 1, props: props([0, 0], { router: ['/blank', true, ''] }) }] },
      // 5: none restores initial shell default title
      { ops: [{ type: 'setElement', id: 1, props: props([0, 0], { router: ['/fallback', true, null] }) }] },
      // 6: set title again before unmounting router
      { ops: [{ type: 'setElement', id: 1, props: props([0, 0], { router: ['/temp', true, 'Temp Page'] }) }] },
      // 7: unmount router node -> restores initial shell default title
      { ops: [{ type: 'remove', id: 1 }] },
    ],
  });

  assert.equal(document.title, 'Lakeport Shell');
  assert.equal(session.start().class, 'installed');
  assert.equal(document.title, 'Home — Docs');
  assert.equal(session.currentTitle(), 'Home — Docs');

  assert.equal(session.navigate('/settings').class, 'installed');
  assert.equal(document.title, 'Settings');

  assert.equal(session.navigate('/settings').class, 'installed');
  assert.equal(document.title, 'Settings (2 unread)');

  assert.equal(session.navigate('/rejected').class, 'refused');
  assert.equal(document.title, 'Settings (2 unread)', 'refused commit preserves prior title');

  assert.equal(session.navigate('/blank').class, 'installed');
  assert.equal(document.title, '', 'some "" explicitly sets empty title');
  assert.equal(session.currentTitle(), '');

  assert.equal(session.navigate('/fallback').class, 'installed');
  assert.equal(document.title, 'Lakeport Shell', 'none restores initial default title');
  assert.equal(session.currentTitle(), null);

  assert.equal(session.navigate('/temp').class, 'installed');
  assert.equal(document.title, 'Temp Page');

  assert.equal(session.navigate('/unmount').class, 'installed');
  assert.equal(document.title, 'Lakeport Shell', 'unmounting router restores initial default title');
});

test('Tranche 1c: competing router owners are explicitly refused without mutating DOM or document.title', () => {
  const { document, root, session } = makeMockSession({
    defaultTitle: 'Safe Default',
    frames: [
      { ops: [{ type: 'createElement', id: 1, props: props([0, 0], { router: ['/', false, 'Primary'] }) }, { type: 'place', id: 1, parent: null, index: 0 }] },
      {
        ops: [
          { type: 'createElement', id: 2, props: props([0, 0], { router: ['/other', false, 'Competing'] }) },
          { type: 'place', id: 2, parent: null, index: 1 },
        ],
      },
    ],
  });

  assert.equal(session.start().class, 'installed');
  assert.equal(document.title, 'Primary');
  assert.equal(root.childNodes.length, 1);

  const r = session.navigate('/other');
  assert.equal(r.class, 'hostInvariant');
  assert.equal(r.kind, 'router');
  assert.match(session.terminal.reason, /ambiguous competing router owners/);
  assert.equal(document.title, 'Primary', 'competing routers must not overwrite document.title');
  assert.equal(root.querySelector('[data-node="2"]'), null, 'competing router node must never be mounted');
});

test('Tranche 1c: SSG composePage emits single escaped <title>, supports empty "", and preserves default on null', () => {
  const shell = [
    '<!doctype html><html><head><meta charset="utf-8"><title>Default Shell</title></head>',
    '<body><div id="lakeport-root"></div><div id="lakeport-status"></div>',
    '<script type="application/json" id="lakeport-config">{"wasm":"./wasm/app_lp2.js"}</script></body></html>',
  ].join('');

  const withSpecial = composePage(shell, '/docs', '<main>Hello</main>', false, 'A & B <C> "Quote" — 日本語');
  assert.equal((withSpecial.match(/<title\b/gi) ?? []).length, 1);
  assert.match(withSpecial, /<title>A &amp; B &lt;C&gt; "Quote" — 日本語<\/title>/);
  const loaded = loadPage(withSpecial, { url: 'http://lakeport.invalid/docs' });
  assert.equal(loaded.title, 'A & B <C> "Quote" — 日本語');

  const withEmpty = composePage(shell, '/blank', '<main></main>', false, '');
  assert.equal((withEmpty.match(/<title\b/gi) ?? []).length, 1);
  assert.match(withEmpty, /<title><\/title>/);
  assert.equal(loadPage(withEmpty).title, '');

  const withNone = composePage(shell, '/default', '<main></main>', false, null);
  assert.equal((withNone.match(/<title\b/gi) ?? []).length, 1);
  assert.match(withNone, /<title>Default Shell<\/title>/);
  assert.equal(loadPage(withNone).title, 'Default Shell');
});

/* =========================================================================
 * 2. Tranche 1d: Semantic <a href target rel>
 * ========================================================================= */

test('Tranche 1d: <a> renders href/target/rel, intercepts plain same-origin primary clicks, preserves modifiers/targets/external/disabled/keyboard rules', () => {
  const events = [];
  const h = makeHost({
    url: 'http://lakeport.invalid/home',
    onElementEvent: (...e) => events.push(e),
  });

  h.commit([
    { type: 'createElement', id: 1, props: props([7, ['/about', 0, null]], { events: [0] }) },
    { type: 'createText', id: 2, value: 'About' },
    { type: 'place', id: 1, parent: null, index: 0 },
    { type: 'place', id: 2, parent: 1, index: 0 },
    { type: 'createElement', id: 3, props: props([7, ['/newtab', 1, 'noopener noreferrer']], { events: [0] }) },
    { type: 'createText', id: 4, value: 'New Tab' },
    { type: 'place', id: 3, parent: null, index: 1 },
    { type: 'place', id: 4, parent: 3, index: 0 },
    { type: 'createElement', id: 5, props: props([7, ['https://example.com/docs', 0, 'external']], { events: [0] }) },
    { type: 'place', id: 5, parent: null, index: 2 },
    { type: 'createElement', id: 6, props: props([7, ['/disabled', 0, null]], { enabled: false, events: [0] }) },
    { type: 'place', id: 6, parent: null, index: 3 },
    { type: 'createElement', id: 7, props: props([7, ['/plain-static', 0, null]], { events: [] }) },
    { type: 'place', id: 7, parent: null, index: 4 },
  ]);

  const sameOrigin = h.renderer.element(1);
  const blankLink = h.renderer.element(3);
  const externalLink = h.renderer.element(5);
  const disabledLink = h.renderer.element(6);
  const staticLink = h.renderer.element(7);

  assert.equal(sameOrigin.localName, 'a');
  assert.equal(sameOrigin.getAttribute('href'), '/about');
  assert.equal(sameOrigin.getAttribute('target'), null, '_self omits explicit target');
  assert.equal(blankLink.getAttribute('target'), '_blank');
  assert.equal(blankLink.getAttribute('rel'), 'noopener noreferrer');
  assert.equal(disabledLink.getAttribute('aria-disabled'), 'true');
  assert.equal(disabledLink.getAttribute('tabindex'), '-1');

  // Serializes cleanly as real <a> in SSG markup
  const ssg = serializeChildren(h.root);
  assert.match(ssg, /<a [^>]*href="\/about"[^>]*>About<\/a>/);
  assert.match(ssg, /<a [^>]*href="\/newtab"[^>]*rel="noopener noreferrer"[^>]*target="_blank"[^>]*>New Tab<\/a>/);
  assert.match(ssg, /<a [^>]*href="\/plain-static"[^>]*><\/a>/);

  // Plain unmodified primary click intercepts & dispatches once
  const plainClick = createEvent('click', { button: 0 });
  sameOrigin.dispatchEvent(plainClick);
  assert.equal(plainClick.defaultPrevented, true);
  assert.deepEqual(events, [[1, 'click', null]]);

  // Modifier clicks & middle-click do NOT preventDefault or dispatch
  for (const mod of [{ ctrlKey: true }, { metaKey: true }, { shiftKey: true }, { altKey: true }, { button: 1 }]) {
    const ev = createEvent('click', { button: 0, ...mod });
    sameOrigin.dispatchEvent(ev);
    assert.equal(ev.defaultPrevented, false, `modifier ${JSON.stringify(mod)} keeps native behavior`);
  }
  assert.equal(events.length, 1);

  // target="_blank" keeps native behavior
  const blankEv = createEvent('click', { button: 0 });
  blankLink.dispatchEvent(blankEv);
  assert.equal(blankEv.defaultPrevented, false);
  assert.equal(events.length, 1);

  // External origin keeps native behavior
  const extEv = createEvent('click', { button: 0 });
  externalLink.dispatchEvent(extEv);
  assert.equal(extEv.defaultPrevented, false);
  assert.equal(events.length, 1);

  // Unbound static <a> keeps native behavior
  const staticEv = createEvent('click', { button: 0 });
  staticLink.dispatchEvent(staticEv);
  assert.equal(staticEv.defaultPrevented, false);
  assert.equal(events.length, 1);

  // Disabled <a> blocks click and never dispatches
  const disEv = createEvent('click', { button: 0 });
  disabledLink.dispatchEvent(disEv);
  assert.equal(disEv.defaultPrevented, true);
  assert.equal(events.length, 1);

  // Keyboard Enter on native <a> does NOT synthesize a second click
  const keyEv = createEvent('keydown', { key: 'Enter' });
  sameOrigin.dispatchEvent(keyEv);
  assert.equal(events.length, 1, 'Enter on <a> must not synthesize duplicate click');
});

/* =========================================================================
 * 3. Core Form Controls & Semantic HTML Elements
 * ========================================================================= */

test('Typed <input> supports all 12 types, extras, and change events (checkbox/radio + text/range)', () => {
  const events = [];
  const h = makeHost({ onElementEvent: (...e) => events.push(e) });

  // Verify all 12 InputType variants render cleanly
  const createOps = [];
  INPUT_TYPES.forEach((typeName, idx) => {
    const id = idx + 1;
    createOps.push({
      type: 'createElement',
      id,
      props: props([2, '', null, `ph-${typeName}`, 0, {
        inputType: typeName,
        checked: typeName === 'checkbox' || typeName === 'radio',
        indeterminate: typeName === 'checkbox',
        min: typeName === 'number' || typeName === 'range' ? '0' : null,
        max: typeName === 'number' || typeName === 'range' ? '100' : null,
        step: typeName === 'range' ? '5' : null,
        required: typeName === 'email',
        readOnly: typeName === 'url',
        autoComplete: typeName === 'email' ? 'email' : null,
        name: `field_${typeName}`,
        form: 'signup-form',
      }], { events: [17] }),
    });
    createOps.push({ type: 'place', id, parent: null, index: idx });
  });
  h.commit(createOps);

  INPUT_TYPES.forEach((typeName, idx) => {
    const el = h.renderer.element(idx + 1);
    assert.equal(el.localName, 'input');
    assert.equal(el.getAttribute('type'), typeName);
    assert.equal(el.getAttribute('name'), `field_${typeName}`);
    assert.equal(el.getAttribute('form'), 'signup-form');
  });

  const emailEl = h.renderer.element(INPUT_TYPES.indexOf('email') + 1);
  assert.equal(emailEl.required, true);
  assert.equal(emailEl.getAttribute('autocomplete'), 'email');

  const urlEl = h.renderer.element(INPUT_TYPES.indexOf('url') + 1);
  assert.equal(urlEl.readOnly, true);

  const rangeEl = h.renderer.element(INPUT_TYPES.indexOf('range') + 1);
  assert.equal(rangeEl.getAttribute('min'), '0');
  assert.equal(rangeEl.getAttribute('max'), '100');
  assert.equal(rangeEl.getAttribute('step'), '5');

  const cbId = INPUT_TYPES.indexOf('checkbox') + 1;
  const cbEl = h.renderer.element(cbId);
  assert.equal(cbEl.checked, true);
  assert.equal(cbEl.indeterminate, true);

  // Dispatch change on checkbox -> reports 'false' after toggle
  cbEl.checked = false;
  cbEl.dispatchEvent(createEvent('change'));
  // Dispatch change on range -> reports string value
  const rangeId = INPUT_TYPES.indexOf('range') + 1;
  rangeEl.value = '45';
  rangeEl.dispatchEvent(createEvent('change'));

  assert.deepEqual(events, [
    [cbId, 'change', 'false'],
    [rangeId, 'change', '45'],
  ]);
});

test('<select>, <option>, <optgroup>, <label>, <form> (Enter-to-submit + validation), and <dialog>', () => {
  const events = [];
  const h = makeHost({ onElementEvent: (...e) => events.push(e) });

  h.commit([
    // Form (id 1) with noValidate=true, valid=false, onSubmit (18)
    { type: 'createElement', id: 1, props: props([12, [true, false]], { events: [18], a11y: { id: 'profile-form' } }) },
    // Label (id 2) -> htmlFor="role-select"
    { type: 'createElement', id: 2, props: props([11, ['role-select']]) },
    { type: 'createText', id: 3, value: 'Role' },
    // Select (id 4) with value="editor", onChange (17)
    { type: 'createElement', id: 4, props: props([8, ['editor', 'role', false, true, 'profile-form', 'Required']], { events: [17], a11y: { id: 'role-select' } }) },
    // OptGroup (id 5)
    { type: 'createElement', id: 5, props: props([10, ['Standard', false]]) },
    // Options (id 6, 7)
    { type: 'createElement', id: 6, props: props([9, ['viewer', false, false]]) },
    { type: 'createText', id: 8, value: 'Viewer' },
    { type: 'createElement', id: 7, props: props([9, ['editor', true, false]]) },
    { type: 'createText', id: 9, value: 'Editor' },
    // Text input inside form (id 10) for Enter-to-submit
    { type: 'createElement', id: 10, props: props([2, 'alice', null, 'Name', 0]) },
    // Dialog (id 11) open=true, modal=true, onClose (19)
    { type: 'createElement', id: 11, props: props([13, [true, true]], { events: [19], a11y: { id: 'confirm-dlg', ariaLabel: 'Confirm action' } }) },
    { type: 'place', id: 1, parent: null, index: 0 },
    { type: 'place', id: 2, parent: 1, index: 0 },
    { type: 'place', id: 3, parent: 2, index: 0 },
    { type: 'place', id: 4, parent: 1, index: 1 },
    { type: 'place', id: 5, parent: 4, index: 0 },
    { type: 'place', id: 6, parent: 5, index: 0 },
    { type: 'place', id: 8, parent: 6, index: 0 },
    { type: 'place', id: 7, parent: 5, index: 1 },
    { type: 'place', id: 9, parent: 7, index: 0 },
    { type: 'place', id: 10, parent: 1, index: 2 },
    { type: 'place', id: 11, parent: null, index: 1 },
  ]);

  const form = h.renderer.element(1);
  const label = h.renderer.element(2);
  const select = h.renderer.element(4);
  const optgroup = h.renderer.element(5);
  const optEditor = h.renderer.element(7);
  const input = h.renderer.element(10);
  const dialog = h.renderer.element(11);

  assert.equal(form.localName, 'form');
  assert.equal(form.noValidate, true);
  assert.equal(form.getAttribute('data-valid'), 'false');
  assert.equal(form.getAttribute('aria-invalid'), 'true');
  assert.equal(label.localName, 'label');
  assert.equal(label.getAttribute('for'), 'role-select');
  assert.equal(select.localName, 'select');
  assert.equal(select.value, 'editor', 'post-commit sync sets <select>.value after options mount');
  assert.equal(select.getAttribute('aria-invalid'), 'true');
  assert.equal(optgroup.localName, 'optgroup');
  assert.equal(optgroup.getAttribute('label'), 'Standard');
  assert.equal(optEditor.selected, true);
  assert.equal(dialog.localName, 'dialog');
  assert.equal(dialog.open, true);

  // Select change dispatches 'change' with new value
  select.value = 'viewer';
  select.dispatchEvent(createEvent('change'));
  assert.deepEqual(events[0], [4, 'change', 'viewer']);

  // Enter inside input submits enclosing form & prevents default form navigation
  input.dispatchEvent(createEvent('keydown', { key: 'Enter' }));
  assert.deepEqual(events[1], [1, 'submit', null]);

  // Dialog cancel (Escape) prevents default and dispatches close (19)
  const cancelEv = createEvent('cancel', { bubbles: false, cancelable: true });
  dialog.dispatchEvent(cancelEv);
  assert.equal(cancelEv.defaultPrevented, true);
  assert.deepEqual(events[2], [11, 'close', null]);

  // Updating dialog to isOpen=false closes it without spurious user-close loop
  h.commit([{ type: 'setElement', id: 11, props: props([13, [false, true]], { events: [19] }) }]);
  assert.equal(dialog.open, false);

  // Full tree serializes cleanly through SSG
  const html = serializeChildren(h.root);
  assert.match(html, /<form[^>]*novalidate=""[^>]*>/);
  assert.match(html, /<label[^>]*for="role-select"[^>]*>Role<\/label>/);
  assert.match(html, /<select[^>]*name="role"[^>]*>/);
  assert.match(html, /<optgroup[^>]*label="Standard"[^>]*>/);
  assert.match(html, /<dialog[^>]*>/);
});

test('All 30 ContainerTags, 10 TextTags, and <hr> render semantic HTML tags and serialize cleanly in SSG', () => {
  const expectedContainers = [
    'div', 'span', 'header', 'section', 'main', 'aside', 'footer', 'nav', 'h1', 'h2', 'h3', 'p',
    'article', 'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td',
    'h4', 'h5', 'h6', 'code', 'pre', 'fieldset', 'legend',
  ];
  const expectedTexts = ['span', 'h1', 'h2', 'h3', 'p', 'h4', 'h5', 'h6', 'code', 'pre'];

  const h = makeHost();
  const ops = [];
  let nextId = 1;
  expectedContainers.forEach((tag, idx) => {
    const id = nextId++;
    ops.push({ type: 'createElement', id, props: props([0, idx]) });
    ops.push({ type: 'place', id, parent: null, index: idx });
  });
  expectedTexts.forEach((tag, idx) => {
    const id = nextId++;
    ops.push({ type: 'createElement', id, props: props([6, idx, `txt-${tag}`]) });
    ops.push({ type: 'place', id, parent: null, index: expectedContainers.length + idx });
  });
  const hrId = nextId++;
  ops.push({ type: 'createElement', id: hrId, props: props([14]) });
  ops.push({ type: 'place', id: hrId, parent: null, index: expectedContainers.length + expectedTexts.length });

  h.commit(ops);

  expectedContainers.forEach((tag, idx) => {
    assert.equal(h.renderer.element(idx + 1).localName, tag);
  });
  expectedTexts.forEach((tag, idx) => {
    const el = h.renderer.element(expectedContainers.length + idx + 1);
    assert.equal(el.localName, tag);
    assert.equal(el.textContent, `txt-${tag}`);
  });
  assert.equal(h.renderer.element(hrId).localName, 'hr');

  const html = serializeChildren(h.root);
  assert.match(html, /<table\b/);
  assert.match(html, /<fieldset\b/);
  assert.match(html, /<legend\b/);
  assert.match(html, /<article\b/);
  assert.match(html, /<h6\b[^>]*>txt-h6<\/h6>/);
  assert.match(html, /<hr\b[^>]*>/);
  assert.ok(!html.includes('</hr>'), '<hr> is a void element');
});

/* =========================================================================
 * 4. First-Class Accessibility (A11yProps) & Focus Management
 * ========================================================================= */

test('A11yProps emits all 16 ARIA/DOM attributes, overrides inferred defaults, and cleans up on update', () => {
  const h = makeHost();
  h.commit([
    {
      type: 'createElement',
      id: 1,
      props: props([0, 0], {
        events: [0],
        a11y: {
          id: 'tab-overview',
          role: 'tab',
          tabIndex: -1,
          ariaLabel: 'Overview tab',
          ariaLabelledBy: 'lbl-1',
          ariaDescribedBy: 'desc-1',
          ariaExpanded: true,
          ariaSelected: true,
          ariaChecked: 'mixed',
          ariaPressed: 'true',
          ariaDisabled: false,
          ariaHidden: false,
          ariaLive: 'polite',
          ariaModal: true,
          ariaControls: 'panel-overview',
          ariaCurrent: 'page',
        },
      }),
    },
    { type: 'place', id: 1, parent: null, index: 0 },
  ]);

  const el = h.renderer.element(1);
  assert.equal(el.getAttribute('id'), 'tab-overview');
  assert.equal(el.getAttribute('role'), 'tab', 'explicit role overrides inferred click role=button');
  assert.equal(el.getAttribute('tabindex'), '-1', 'explicit tabIndex overrides inferred tabindex=0');
  assert.equal(el.getAttribute('aria-label'), 'Overview tab');
  assert.equal(el.getAttribute('aria-labelledby'), 'lbl-1');
  assert.equal(el.getAttribute('aria-describedby'), 'desc-1');
  assert.equal(el.getAttribute('aria-expanded'), 'true');
  assert.equal(el.getAttribute('aria-selected'), 'true');
  assert.equal(el.getAttribute('aria-checked'), 'mixed');
  assert.equal(el.getAttribute('aria-pressed'), 'true');
  assert.equal(el.getAttribute('aria-disabled'), 'false');
  assert.equal(el.getAttribute('aria-hidden'), 'false');
  assert.equal(el.getAttribute('aria-live'), 'polite');
  assert.equal(el.getAttribute('aria-modal'), 'true');
  assert.equal(el.getAttribute('aria-controls'), 'panel-overview');
  assert.equal(el.getAttribute('aria-current'), 'page');

  // Clearing A11yProps removes all optional ARIA attributes and reverts aria-disabled to enabled default
  h.commit([{ type: 'setElement', id: 1, props: props([0, 0], { enabled: false, events: [] }) }]);
  assert.equal(el.getAttribute('aria-disabled'), 'true', 'aria-disabled reverts to enabled=false default when cleared');
  for (const attr of [
    'id', 'role', 'tabindex', 'aria-label', 'aria-labelledby', 'aria-describedby',
    'aria-expanded', 'aria-selected', 'aria-checked', 'aria-pressed',
    'aria-hidden', 'aria-live', 'aria-modal', 'aria-controls', 'aria-current',
  ]) {
    assert.equal(el.getAttribute(attr), null, `${attr} should be removed when cleared`);
  }
});

test('data-testid renders as DOM data-testid and is never copied into aria-label', () => {
  const h = makeHost();
  try {
    h.commit([
      // 1: Heading text with data-testid and visible text (no aria-label)
      {
        type: 'createElement',
        id: 1,
        props: props([6, 1, 'Welcome to Probe'], {
          presentation: ['title', [], [['testid', 'mobile-home-title']]],
        }),
      },
      // 2: Plain container div with data-testid only (no label, no role)
      {
        type: 'createElement',
        id: 2,
        props: props([0, 0], {
          presentation: ['card', [], [['testid', 'mobile-capability-1']]],
        }),
      },
      // 3: Button with both data-testid and explicit aria-label
      {
        type: 'createElement',
        id: 3,
        props: props([1], {
          presentation: ['btn', [], [['testid', 'save-btn']]],
          a11y: { ariaLabel: 'Save changes' },
        }),
      },
      { type: 'place', id: 1, parent: null, index: 0 },
      { type: 'place', id: 2, parent: null, index: 1 },
      { type: 'place', id: 3, parent: null, index: 2 },
    ]);

    const heading = h.renderer.element(1);
    const card = h.renderer.element(2);
    const btn = h.renderer.element(3);

    assert.equal(heading.localName, 'h1');
    assert.equal(heading.textContent, 'Welcome to Probe');
    assert.equal(heading.getAttribute('data-testid'), 'mobile-home-title');
    assert.equal(heading.getAttribute('aria-label'), null, 'data-testid must never be copied into aria-label');

    assert.equal(card.localName, 'div');
    assert.equal(card.getAttribute('data-testid'), 'mobile-capability-1');
    assert.equal(card.getAttribute('aria-label'), null, 'plain container with data-testid must not invent aria-label');

    assert.equal(btn.localName, 'button');
    assert.equal(btn.getAttribute('data-testid'), 'save-btn');
    assert.equal(btn.getAttribute('aria-label'), 'Save changes', 'explicit aria-label stays independent of data-testid');

    // Updating / clearing data-testid updates DOM attribute without touching aria-label
    h.commit([
      {
        type: 'setElement',
        id: 3,
        props: props([1], {
          presentation: ['btn', [], []],
          a11y: { ariaLabel: 'Save changes' },
        }),
      },
    ]);
    assert.equal(btn.getAttribute('data-testid'), null);
    assert.equal(btn.getAttribute('aria-label'), 'Save changes');
  } finally {
    h.renderer.dispose();
    h.client.dispose();
  }
});

test('Focus management: declarative focusCommand, programmatic focus(id)/blur(id), and keyboard vs pointer data-focus-visible', () => {
  const events = [];
  const h = makeHost({ onElementEvent: (...e) => events.push(e) });
  h.commit([
    { type: 'createElement', id: 1, props: props([1], { label: 'First', events: [7, 8], a11y: { id: 'btn-1' } }) },
    { type: 'createElement', id: 2, props: props([1], { label: 'Second', events: [7, 8], a11y: { id: 'btn-2', focusCommand: { kind: 'focus', id: 'btn-2' } } }) },
    { type: 'place', id: 1, parent: null, index: 0 },
    { type: 'place', id: 2, parent: null, index: 1 },
  ]);

  const btn1 = h.renderer.element(1);
  const btn2 = h.renderer.element(2);

  // Declarative focusCommand focused btn-2 on commit
  assert.equal(h.document.activeElement, btn2);
  assert.deepEqual(events[0], [2, 'focus', null]);

  // Simulate keyboard modality then focus btn-1 -> data-focus-visible="true"
  h.document.dispatchEvent(createEvent('keydown', { key: 'Tab' }));
  assert.equal(h.renderer.focus('btn-1'), true);
  assert.equal(h.document.activeElement, btn1);
  assert.equal(btn1.getAttribute('data-focus-visible'), 'true');
  assert.equal(btn2.getAttribute('data-focus-visible'), null);

  // Simulate pointer modality then focus btn-2 -> data-focus-visible NOT set
  h.document.dispatchEvent(createEvent('pointerdown', { pointerType: 'mouse' }));
  assert.equal(h.renderer.focus('btn-2'), true);
  assert.equal(h.document.activeElement, btn2);
  assert.equal(btn2.getAttribute('data-focus-visible'), null, 'pointer focus does not set data-focus-visible');
  assert.equal(btn1.getAttribute('data-focus-visible'), null, 'blur clears data-focus-visible');

  // Declarative blur command blurs active target
  h.commit([
    { type: 'setElement', id: 2, props: props([1], { label: 'Second', events: [7, 8], a11y: { id: 'btn-2', focusCommand: { kind: 'blur', id: 'btn-2' } } }) },
  ]);
  assert.notEqual(h.document.activeElement, btn2);
  assert.equal(h.renderer.blur('nonexistent'), false);
});

test('canonical C checkbox/radio/file packets drive the non-text handoff guard', () => {
  const h = makeHost();
  const check = (checked = false, indeterminate = false) =>
    props([2, '', null, '', 0, { inputType: 'checkbox', checked, indeterminate }]);
  const radio = checked => props([2, '', null, '', 0, { inputType: 'radio', checked }]);
  try {
    h.commit([
      { type: 'createElement', id: 1, props: check() },
      { type: 'createElement', id: 2, props: radio(false) },
      { type: 'createElement', id: 3, props: props([2, '', null, '', 0, { inputType: 'file' }]) },
    ]);
    assert.equal(h.renderer.element(1).value, 'on');
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.renderer.element(1).checked = true;
    h.commit([]);
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.commit([{ type: 'setElement', id: 1, props: check(true) }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.renderer.element(1).indeterminate = true;
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.commit([{ type: 'setElement', id: 1, props: check(true, true) }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.renderer.element(2).checked = true;
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.commit([{ type: 'setElement', id: 2, props: radio(true) }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.renderer.element(3).files = { length: 1 };
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.renderer.element(3).files = { length: 0 };
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
  } finally { h.renderer.dispose(); h.client.dispose(); }
});

test('canonical C select/option packets acknowledge only the committed selection fields', () => {
  const h = makeHost();
  const sel = () => props([8, ['a', null, true, false, null, null]]);
  const opt = (value, selected = false) => props([9, [value, selected, false]]);
  try {
    h.commit([
      { type: 'createElement', id: 1, props: sel() },
      { type: 'createElement', id: 2, props: opt('a', true) },
      { type: 'createElement', id: 3, props: opt('b') },
      { type: 'createElement', id: 4, props: opt('c') },
      { type: 'place', id: 2, parent: 1, index: 0 },
      { type: 'place', id: 3, parent: 1, index: 1 },
      { type: 'place', id: 4, parent: 1, index: 2 },
    ]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.renderer.element(3).selected = true;
    h.renderer.element(4).selected = true;
    assert.equal(h.renderer.element(1).value, 'a');
    h.commit([{ type: 'setElement', id: 1, props: sel() }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.commit([{ type: 'setElement', id: 3, props: opt('b', true) }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), true);
    h.commit([{ type: 'setElement', id: 4, props: opt('c', true) }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
    h.commit([{ type: 'place', id: 4, parent: 1, index: 0 }]);
    assert.equal(h.renderer.hasUnmigratedInputState(), false);
  } finally { h.renderer.dispose(); h.client.dispose(); }
});
