import test from 'node:test';
import assert from 'node:assert/strict';
import {
  mount,
  unmount,
  getSession,
  listSessions,
} from '../../lakeport-cli/web-runtime/boot.mjs';
import { DomRenderer } from '../../lakeport-cli/web-runtime/dom-renderer.mjs';
import { decodeElementProps } from '../../lakeport-cli/web-runtime/element.mjs';
import { canonicalOp, ViewMirror } from '../../lakeport-cli/web-runtime/view-mirror.mjs';
import { createDocument } from '../../lakeport-cli/web-runtime/ssg-prerender.mjs';
import { W } from '../../lakeport-cli/tests/fixtures/actual-codec.mjs';
import { CanonicalHost } from '../../lakeport-cli/tests/fixtures/canonical-host.mjs';
import { dto, frame, emptyHeld } from '../../lakeport-cli/tests/fixtures/schema3.mjs';

const props = (content = [0, 0], options = {}) => decodeElementProps(dto(content, options));

function makeSyntheticFactory({ label = 'app', routed = false } = {}) {
  return async () => {
    const host = new CanonicalHost();
    let started = false;
    let seq = 0;
    let step = 0;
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
      dispatch() {
        const gen = seq + 1;
        const ops = step === 0
          ? [
              { type: 'createElement', id: 1, props: props([0, 0], routed ? { router: ['/', false, label] } : {}) },
              { type: 'createText', id: 2, value: `${label}:${seq}` },
              { type: 'place', id: 1, parent: null, index: 0 },
              { type: 'place', id: 2, parent: 1, index: 0 },
            ]
          : [
              { type: 'setText', id: 2, value: `${label}:${seq}` },
            ];
        step++;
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
    return client;
  };
}

test('multi-instance mount() isolates DOM, registries, scoped stylesheets, hotSwapCss, and popstate cleanup', async () => {
  const doc = createDocument({ url: 'http://lakeport.invalid/' });
  const popstateListeners = new Set();
  doc.defaultView = {
    location: { href: 'http://lakeport.invalid/', pathname: '/', search: '', hash: '' },
    history: {
      replaceState() {},
      pushState() {},
    },
    addEventListener(type, fn) { if (type === 'popstate') popstateListeners.add(fn); },
    removeEventListener(type, fn) { if (type === 'popstate') popstateListeners.delete(fn); },
  };

  const rootA = doc.createElement('div');
  rootA.setAttribute('id', 'widget-a');
  const rootB = doc.createElement('div');
  rootB.setAttribute('id', 'widget-b');
  doc.body.appendChild(rootA);
  doc.body.appendChild(rootB);

  const linkA = doc.createElement('link');
  linkA.setAttribute('rel', 'stylesheet');
  linkA.setAttribute('href', './widget-a.css');
  linkA.setAttribute('data-lakeport-css-instance', 'inst-a');
  const linkB = doc.createElement('link');
  linkB.setAttribute('rel', 'stylesheet');
  linkB.setAttribute('href', './widget-b.css');
  linkB.setAttribute('data-lakeport-css-instance', 'inst-b');
  doc.head.appendChild(linkA);
  doc.head.appendChild(linkB);

  const sessionA = await mount({
    document: doc,
    container: rootA,
    instanceId: 'inst-a',
    styles: '[data-lp-instance="inst-a"] { color: red; }',
    wasmFactory: makeSyntheticFactory({ label: 'alpha', routed: true }),
    hmr: false,
  });
  const sessionB = await mount({
    document: doc,
    container: rootB,
    instanceId: 'inst-b',
    styles: '[data-lp-instance="inst-b"] { color: blue; }',
    wasmFactory: makeSyntheticFactory({ label: 'beta', routed: true }),
    hmr: false,
  });

  try {
    assert.ok(sessionA, 'sessionA mounted');
    assert.ok(sessionB, 'sessionB mounted');
    assert.equal(sessionA.instanceId, 'inst-a');
    assert.equal(sessionB.instanceId, 'inst-b');
    assert.equal(rootA.getAttribute('data-lp-instance'), 'inst-a');
    assert.equal(rootB.getAttribute('data-lp-instance'), 'inst-b');
    assert.equal(getSession(rootA), sessionA);
    assert.equal(getSession(rootB), sessionB);
    assert.equal(getSession('inst-a'), sessionA);
    assert.equal(getSession('inst-b'), sessionB);
    assert.equal(listSessions().length, 2);

    // Only the first routed instance should claim window.history / popstate by default
    assert.equal(sessionA._managesHistory, true);
    assert.equal(sessionB._managesHistory, false);
    assert.equal(popstateListeners.size, 1);

    // Separate DOM trees
    assert.equal(rootA.textContent, 'alpha:0');
    assert.equal(rootB.textContent, 'beta:0');

    // Per-instance <style data-lp-instance="..."> elements exist independently
    const styleNodes = doc.head.children.filter(el => el.tagName === 'STYLE' || el.localName === 'style');
    assert.equal(styleNodes.length, 2);
    assert.equal(styleNodes[0].getAttribute('data-lp-instance'), 'inst-a');
    assert.equal(styleNodes[1].getAttribute('data-lp-instance'), 'inst-b');

    // Scoped hotSwapCss only updates its own instance's <link>
    sessionA.hotSwapCss();
    assert.match(linkA.getAttribute('href'), /^\.\/widget-a\.css\?v=\d+$/);
    assert.equal(linkB.getAttribute('href'), './widget-b.css');

    // Unmounting sessionA removes its style + popstate listener while keeping sessionB alive
    unmount(rootA);
    assert.equal(getSession(rootA), null);
    assert.equal(getSession('inst-a'), null);
    assert.equal(getSession(rootB), sessionB);
    assert.equal(listSessions().length, 1);
    assert.equal(popstateListeners.size, 0, 'popstate listener removed on unmount');
    assert.equal(globalThis.__LAKEPORT__, sessionB, 'primary global falls back to remaining live session');
    const remainingStyles = doc.head.children.filter(el => el.tagName === 'STYLE' || el.localName === 'style');
    assert.equal(remainingStyles.length, 1);
    assert.equal(remainingStyles[0].getAttribute('data-lp-instance'), 'inst-b');

    // Remounting into rootB cleanly disposes previous sessionB
    const sessionB2 = await mount({
      document: doc,
      container: rootB,
      instanceId: 'inst-b2',
      wasmFactory: makeSyntheticFactory({ label: 'beta-v2', routed: false }),
      hmr: false,
    });
    assert.ok(sessionB2);
    assert.equal(sessionB.terminal?.reason, 'disposed:remount');
    assert.equal(getSession(rootB), sessionB2);
    assert.equal(rootB.textContent, 'beta-v2:0');
    unmount(sessionB2);
    assert.equal(listSessions().length, 0);
    assert.equal(globalThis.__LAKEPORT__, undefined);
  } finally {
    if (getSession('inst-a')) unmount('inst-a');
    if (getSession('inst-b')) unmount('inst-b');
    if (getSession('inst-b2')) unmount('inst-b2');
  }
});

test('multi-instance mount() isolates styles inside ShadowRoot adoptedStyleSheets when available', async () => {
  const doc = createDocument({ url: 'http://lakeport.invalid/' });
  const prevCSSStyleSheet = globalThis.CSSStyleSheet;
  class FakeCSSStyleSheet {
    constructor() { this.text = ''; }
    replaceSync(t) { this.text = t; }
  }
  globalThis.CSSStyleSheet = FakeCSSStyleSheet;
  try {
    const shadowHost = doc.createElement('div');
    const shadowRoot = { host: shadowHost, adoptedStyleSheets: [] };
    const container = doc.createElement('div');
    container.getRootNode = () => shadowRoot;
    doc.body.appendChild(shadowHost);

    const session = await mount({
      document: doc,
      container,
      instanceId: 'shadow-inst',
      styles: '.card { padding: 8px; }',
      wasmFactory: makeSyntheticFactory({ label: 'shadow' }),
      hmr: false,
    });
    assert.ok(session);
    assert.equal(shadowRoot.adoptedStyleSheets.length, 1);
    assert.equal(shadowRoot.adoptedStyleSheets[0].text, '.card { padding: 8px; }');

    session.dispose('test');
    assert.equal(shadowRoot.adoptedStyleSheets.length, 0, 'adopted stylesheet removed on dispose');
  } finally {
    globalThis.CSSStyleSheet = prevCSSStyleSheet;
  }
});

test('DomRenderer skips FLIP WAAPI animations when prefers-reduced-motion: reduce is active', () => {
  function runFlipCase(reducedMotion) {
    const doc = createDocument({ url: 'http://lakeport.invalid/' });
    doc.defaultView = {
      matchMedia(query) {
        return { matches: query === '(prefers-reduced-motion: reduce)' ? reducedMotion : false };
      },
    };
    const root = doc.createElement('div');
    doc.body.appendChild(root);
    const client = new CanonicalHost();
    const mirror = new ViewMirror(client);
    const renderer = new DomRenderer(root, { document: doc });
    let seq = 0;
    const commit = (ops) => {
      const normalized = ops.map(op =>
        op.type === 'setElement' ? { ...op, valueWrite: op.valueWrite ?? [0] } : op);
      const packet = client.accept(frame(normalized, seq), emptyHeld(seq), undefined, seq);
      seq++;
      mirror.accepted(packet.header.generation);
      renderer.commit(packet.ops.map(op => ({ op: canonicalOp(op), removed: null })));
    };

    const flipSpec = ['card-1', 200, 1];
    commit([
      { type: 'createElement', id: 1, props: props([0, 0], { flip: flipSpec }) },
      { type: 'place', id: 1, parent: null, index: 0 },
    ]);
    const el = renderer.nodes.get(1).el;
    let animateCalls = 0;
    el.animate = () => { animateCalls++; };

    let calls = 0;
    el.getBoundingClientRect = () => {
      calls++;
      return { left: 0, top: calls === 1 ? 10 : 90, width: 100, height: 40 };
    };
    commit([
      { type: 'setElement', id: 1, props: props([0, 0], { flip: flipSpec, className: 'moved' }) },
    ]);
    renderer.dispose();
    return animateCalls;
  }

  assert.equal(runFlipCase(false), 1, 'FLIP animates normally when reduced-motion is off');
  assert.equal(runFlipCase(true), 0, 'FLIP skips animation when prefers-reduced-motion: reduce is active');
});
