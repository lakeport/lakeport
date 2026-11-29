/**
 * Regression tests for:
 *   Defect 1 — Initial navigate delivery at `/` (and other launch URLs) on fresh routed
 *              sessions, startup effect emission, same-URL navigate safety, and NO
 *              re-navigation on HMR checkpoint/restore.
 *   Defect 2 — Document-level keydown/keyup delivery to the root-most subscribed node
 *              when target is outside every mounted Lakeport root (body, documentElement,
 *              external elements), without double-delivery, without stealing keys from
 *              external inputs/contenteditable, respecting isComposing/defaultPrevented,
 *              calling preventDefault only when the app accepted the event, and
 *              deterministic multi-session ownership.
 *
 * Evidence class:
 *   [unit / canonical C/Wasm host + virtual DOM] — uses actual `boot.mjs`, `dom-renderer.mjs`,
 *   and canonical C/Wasm codec/mirror (`actual-codec.mjs`, `canonical-host.mjs`) with an
 *   explicitly synthetic JS application model. Real compiled-Lean Wasm + headless Chromium
 *   verification runs separately.
 */
import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import { modelAttachRuntime, W, M } from './fixtures/actual-codec.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';
import { dto, opRecord, fixtureRequest } from './fixtures/schema3.mjs';
import { decodeElementProps, ELEMENT_EVENTS } from '../web-runtime/element.mjs';
import { mount, unmount } from '../web-runtime/boot.mjs';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';

function decodeKeyCapture(reqBytes) {
  const raw = W.decodeRawFrame(reqBytes);
  const r = raw.records[0];
  if (r.tag !== W.TAG.elementCapture) return fixtureRequest(reqBytes);
  const kind = ELEMENT_EVENTS[r.payload.ctorTag];
  const n = r.numbers;
  let data = null;
  if (kind === 'keyDown' || kind === 'keyUp') {
    const rec = r.payload.a;
    const key = rec.a.s;
    const code = rec.b.a.s;
    const repeat = Boolean(rec.b.b.a.v ?? rec.b.b.a.value ?? rec.b.b.a.b);
    const modRec = rec.b.b.b.a;
    const bv = t => Boolean(t.v ?? t.value ?? t.b);
    const modifiers = {
      shift: bv(modRec.a),
      control: bv(modRec.b.a),
      alt: bv(modRec.b.b.a),
      meta: bv(modRec.b.b.b.a),
    };
    data = { key, code, repeat, modifiers };
  }
  return {
    epoch: { owner: n[0], lifetime: n[1], reload: n[2] },
    transportSeq: n[3],
    payload: { type: 'elementCapture', serial: n[6], capturedGen: n[5], event: { kind, data } },
  };
}

const {
  NAVIGATE_ID,
  EFFECT_RESPONSE_ID,
  EFFECT_OP,
  decodeNavigate,
  decodeEffectResponse,
  encodeEffectRequest,
} = M;

const OUTCOME = Object.freeze({ noCommit: 0, committed: 1, presented: 2, remounting: 3, retired: 4 });
const NO_COMMIT = Object.freeze({ denied: 0, noHandler: 1, observationOnly: 2 });
const PHASE = Object.freeze({ idle: 0, awaitAck: 1, awaitRemountAck: 2, retired: 3 });

function buildPacket({
  epoch = { owner: 42, lifetime: 1, reload: 1 },
  seq,
  generation = 1,
  commit,
  outcome = 'committed',
  noCommit = 'denied',
  phase = outcome === 'committed' ? 'awaitAck' : 'idle',
  releasedThrough = 0,
  ops = [],
  presented = [],
  held = outcome === 'committed' ? [] : null,
}) {
  const header = {
    tag: W.TAG.header,
    numbers: [
      OUTCOME[outcome],
      outcome === 'noCommit' ? NO_COMMIT[noCommit] : 0,
      epoch.owner, epoch.lifetime, epoch.reload,
      generation,
      commit,
      (seq + 1) >>> 0,
      PHASE[phase],
      releasedThrough,
      held ? 1 : 0,
      held ? commit : 0,
      held ? held.length : 0,
      0, 0, 0,
      1,
      0,
    ],
    texts: [],
  };
  const pres = presented.map((bytes, index) => {
    const p = W.encodePack(bytes);
    return { tag: W.TAG.presented, numbers: [commit, index, p.byteLength, ...p.words], texts: [] };
  });
  const pub = W.encodeRawFrame({
    schemaVersion: W.SCHEMA_VERSION,
    records: [header, ...ops.map(opRecord), ...pres],
  });
  let heldBytes = new Uint8Array(0);
  if (held) {
    const size = held.reduce((a, b) => a + b.length, 0);
    const sh = {
      tag: W.TAG.snapshotHeader,
      numbers: [epoch.owner, epoch.lifetime, epoch.reload, seq, generation, commit, commit, held.length, size],
      texts: [],
    };
    const imgs = held.map(img => {
      const p = W.encodePack(img);
      return { tag: W.TAG.snapshotImage, numbers: [p.byteLength, ...p.words], texts: [] };
    });
    heldBytes = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [sh, ...imgs] });
  }
  return { pub, held: heldBytes };
}

/**
 * Builds a routed synthetic app factory:
 *   - Node 1: <main> router shell (no keyDown/keyUp subscription)
 *   - Node 2: <div class="app-root"> (depth 1, subscribes keyDown=5 + keyUp=6)
 *   - Node 3: <div class="panel"> (depth 1, no key subscription)
 *   - Node 4: <button class="deep-key"> (depth 2 under Node 3, subscribes keyDown=5)
 *   - Node 5: <p class="status"> showing route, navCount, kv, and lastKey
 *   - Node 6: <input class="inner-input"> inside Node 2
 *
 * Accepts shortcuts `/`, `j`, `k`, `Enter`, `Escape`; ignores other keys (`noCommit`)
 * so tests can verify `preventDefault` is called ONLY when the app accepted the key.
 */
function makeRoutedKeyAppFactory({
  trace = [],
  initialRoute = '/',
  emitKvOnNavigate = true,
  acceptedKeys = new Set(['/', 'j', 'k', 'Enter', 'Escape']),
  versionTag = 'v1',
  subscribeRootKeys = true,
  rootKeyEvents = [5, 6],
} = {}) {
  const rootProps = s => decodeElementProps(dto([0, 4], {
    router: [s.route, false],
    presentation: ['router-shell', [], []],
  }));
  const appProps = () => decodeElementProps(dto([0, 0], {
    events: subscribeRootKeys ? rootKeyEvents : [],
    presentation: ['app-root', [], [['version', versionTag]]],
  }));
  const panelProps = () => decodeElementProps(dto([0, 0], { presentation: ['panel', [], []] }));
  const deepKeyProps = () => decodeElementProps(dto([1], {
    label: 'Deep',
    events: [0, 5],
    presentation: ['deep-key', [], []],
  }));
  const statusProps = s => decodeElementProps(dto(
    [6, 4, `route=${s.route}|navs=${s.navCount}|kv=${s.kv}|keys=${s.keys.join(',')}`],
    { presentation: ['status', [], []] },
  ));
  const inputProps = s => decodeElementProps(dto([2, s.draft, null, 'Filter', 0], {
    label: 'Filter',
    presentation: ['inner-input', [], [['hmr-key', 'filter']]],
  }));

  function fullMountOps(s) {
    return [
      { type: 'createElement', id: 1, props: rootProps(s) },
      { type: 'createElement', id: 3, props: panelProps() },
      { type: 'createElement', id: 4, props: deepKeyProps() },
      { type: 'createElement', id: 2, props: appProps() },
      { type: 'createElement', id: 5, props: statusProps(s) },
      { type: 'createElement', id: 6, props: inputProps(s) },
      { type: 'place', id: 1, parent: null, index: 0 },
      // Deliberately place non-subscribing panel (with depth-2 subscriber 4) BEFORE depth-1 subscriber 2
      // so DFS would pick node 4 while BFS picks root-most node 2.
      { type: 'place', id: 3, parent: 1, index: 0 },
      { type: 'place', id: 4, parent: 3, index: 0 },
      { type: 'place', id: 2, parent: 1, index: 1 },
      { type: 'place', id: 5, parent: 2, index: 0 },
      { type: 'place', id: 6, parent: 2, index: 1 },
    ];
  }

  return async () => modelAttachRuntime(createMockRuntime({
    root: {
      create: () => ({
        ok: true,
        ctx: {
          epoch: { owner: 42, lifetime: 1, reload: 1 },
          route: initialRoute,
          navCount: 0,
          kv: 'none',
          keys: [],
          draft: '',
          commit: 0,
          held: null,
        },
      }),
      checkpoint: ctx => new TextEncoder().encode(JSON.stringify({
        route: ctx.route,
        navCount: ctx.navCount,
        kv: ctx.kv,
        keys: ctx.keys,
        draft: ctx.draft,
      })),
      restore: (bytes, reload) => {
        const saved = JSON.parse(new TextDecoder().decode(bytes));
        return {
          epoch: { owner: 42, lifetime: 1, reload },
          route: saved.route,
          navCount: saved.navCount,
          kv: saved.kv,
          keys: saved.keys,
          draft: saved.draft,
          commit: 0,
          held: null,
        };
      },
      step(ctx, reqBytes) {
        const req = decodeKeyCapture(reqBytes);
        const p = req.payload;
        const s = { ...ctx, keys: [...ctx.keys] };
        const seq = req.transportSeq;
        const epoch = s.epoch;

        if (p.type === 'initialize') {
          trace.push({ version: versionTag, type: 'initialize', reload: epoch.reload });
          s.commit = 1;
          return { next: s, kind: 3, ...buildPacket({ epoch, seq, commit: s.commit, ops: fullMountOps(s) }) };
        }
        if (p.type === 'ack') {
          const released = s.held ?? [];
          s.held = null;
          return {
            next: s,
            kind: 3,
            ...buildPacket({ epoch, seq, commit: s.commit, outcome: 'presented', releasedThrough: s.commit, presented: released }),
          };
        }
        if (p.type === 'named' && p.messageId === NAVIGATE_ID) {
          const url = decodeNavigate(p.bytes);
          trace.push({ version: versionTag, type: 'navigate', url });
          s.route = url;
          s.navCount++;
          s.commit++;
          s.held = emitKvOnNavigate ? [encodeEffectRequest(EFFECT_OP.KV_GET, BigInt(s.navCount), 'startup_key', '')] : [];
          return {
            next: s,
            kind: 3,
            ...buildPacket({
              epoch,
              seq,
              commit: s.commit,
              ops: [
                { type: 'setElement', id: 1, props: rootProps(s), valueWrite: [0] },
                { type: 'setElement', id: 5, props: statusProps(s), valueWrite: [0] },
              ],
              held: s.held,
            }),
          };
        }
        if (p.type === 'named' && p.messageId === EFFECT_RESPONSE_ID) {
          const resp = decodeEffectResponse(p.bytes);
          trace.push({ version: versionTag, type: 'effectResponse', payload: resp?.payload ?? '' });
          s.kv = resp?.statusOrFound ? resp.payload : 'missing';
          s.commit++;
          return {
            next: s,
            kind: 3,
            ...buildPacket({
              epoch,
              seq,
              commit: s.commit,
              ops: [{ type: 'setElement', id: 5, props: statusProps(s), valueWrite: [0] }],
            }),
          };
        }
        if (p.type === 'elementCapture' && (p.event.kind === 'keyDown' || p.event.kind === 'keyUp')) {
          const { key, code, repeat, modifiers } = p.event.data;
          trace.push({ version: versionTag, type: p.event.kind, serial: p.serial, key, code, repeat, modifiers });
          if (!acceptedKeys.has(key)) {
            return {
              next: s,
              kind: 3,
              ...buildPacket({ epoch, seq, commit: s.commit, outcome: 'noCommit', noCommit: 'denied', phase: 'idle', releasedThrough: s.commit }),
            };
          }
          s.keys.push(`${p.event.kind}@${p.serial}:${key}`);
          s.commit++;
          return {
            next: s,
            kind: 3,
            ...buildPacket({
              epoch,
              seq,
              commit: s.commit,
              ops: [{ type: 'setElement', id: 5, props: statusProps(s), valueWrite: [0] }],
            }),
          };
        }
        return { next: ctx, kind: 2, pub: W.encodeRejectX([11, 258, 0, 0]), held: new Uint8Array(0) };
      },
    },
  }));
}

const tick = (ms = 5) => new Promise(r => setTimeout(r, ms));

describe('Defect 1: initial navigate on fresh routed mount (including "/") and HMR restore safety', () => {
  test('(a) mounting a routed app at "/" performs exactly one initial navigate and emits startup commands', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(root);

    const trace = [];
    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeRoutedKeyAppFactory({ trace, initialRoute: '/', emitKvOnNavigate: true }),
      hmr: false,
      kvStore: new Map([['startup_key', 'loaded-at-root']]),
    });
    assert.ok(session, 'session mounted');
    try {
      await tick(10);
      const navs = trace.filter(t => t.type === 'navigate');
      assert.equal(navs.length, 1, 'exactly one initial navigate at "/"');
      assert.equal(navs[0].url, '/');
      assert.equal(session.currentUrl(), '/');
      assert.equal(session.terminal, null);
      const statusText = root.querySelector('[data-node="5"]')?.textContent ?? '';
      assert.match(statusText, /route=\/\|navs=1\|kv=loaded-at-root/);
    } finally {
      unmount(root);
    }
  });

  test('(a2) navigating to the URL the router state is already at is safe and repeatable', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(root);

    const trace = [];
    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeRoutedKeyAppFactory({ trace, initialRoute: '/', emitKvOnNavigate: false }),
      hmr: false,
    });
    assert.ok(session);
    try {
      assert.equal(session.currentUrl(), '/');
      const r = session.navigate('/');
      assert.equal(r.class, 'installed');
      assert.equal(session.terminal, null);
      assert.equal(session.currentUrl(), '/');
      assert.equal(trace.filter(t => t.type === 'navigate').length, 2);
    } finally {
      unmount(root);
    }
  });

  test('(b) HMR checkpoint/restore preserves state and does NOT re-navigate', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(root);

    const trace = [];
    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeRoutedKeyAppFactory({ trace, initialRoute: '/', emitKvOnNavigate: true, versionTag: 'v1' }),
      hmr: false,
      kvStore: new Map([['startup_key', 'from-v1']]),
    });
    assert.ok(session);
    try {
      await tick(10);
      assert.equal(trace.filter(t => t.type === 'navigate').length, 1);

      const swap = await session.hotSwapWasm(
        makeRoutedKeyAppFactory({ trace, initialRoute: '/', emitKvOnNavigate: true, versionTag: 'v2' }),
        { reconcileEffects: 'cancel-and-rebind' },
      );
      assert.equal(swap.ok, true, swap.error?.message);
      await tick(10);

      const navs = trace.filter(t => t.type === 'navigate');
      assert.equal(navs.length, 1, 'HMR restore must NOT re-deliver initial navigate');
      assert.equal(navs[0].version, 'v1');
      const statusText = root.querySelector('[data-node="5"]')?.textContent ?? '';
      assert.match(statusText, /route=\/\|navs=1\|kv=from-v1/);
      assert.equal(root.querySelector('[data-node="2"]')?.getAttribute('data-version'), 'v2');
    } finally {
      unmount(root);
    }
  });
});

describe('Defect 2: document-level keyboard routing to root-most subscriber', () => {
  test('(c) body/documentElement keydown & keyup reach root-most subscriber once; preventDefault only on accepted', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(root);

    const trace = [];
    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeRoutedKeyAppFactory({ trace, emitKvOnNavigate: false }),
      hmr: false,
    });
    assert.ok(session);
    try {
      // 1. Body-targeted accepted keydown '/' -> reaches root-most node 2 (BFS depth 1, not deep node 4), calls preventDefault.
      const slashDown = createEvent('keydown', { key: '/', code: 'Slash', repeat: false, shiftKey: false, ctrlKey: false, altKey: false, metaKey: false });
      doc.body.dispatchEvent(slashDown);
      assert.equal(slashDown.defaultPrevented, true, 'accepted key must call preventDefault');

      // 2. Body-targeted keyup '/' -> reaches node 2 once with matching payload.
      const slashUp = createEvent('keyup', { key: '/', code: 'Slash', repeat: false, shiftKey: true });
      doc.body.dispatchEvent(slashUp);
      assert.equal(slashUp.defaultPrevented, true);

      // 3. documentElement-targeted accepted keydown 'j' -> reaches node 2 once.
      const jDown = createEvent('keydown', { key: 'j', code: 'KeyJ', repeat: true, ctrlKey: true });
      doc.documentElement.dispatchEvent(jDown);
      assert.equal(jDown.defaultPrevented, true);

      // 4. Body-targeted IGNORED key 'x' -> reaches node 2, app returns noCommit -> defaultPrevented stays false!
      const xDown = createEvent('keydown', { key: 'x', code: 'KeyX' });
      doc.body.dispatchEvent(xDown);
      assert.equal(xDown.defaultPrevented, false, 'ignored key must NOT call preventDefault');

      const keyEvents = trace.filter(t => t.type === 'keyDown' || t.type === 'keyUp');
      assert.equal(keyEvents.length, 4);
      assert.deepEqual(keyEvents[0], {
        version: 'v1', type: 'keyDown', serial: 2, key: '/', code: 'Slash', repeat: false,
        modifiers: { shift: false, control: false, alt: false, meta: false },
      });
      assert.deepEqual(keyEvents[1], {
        version: 'v1', type: 'keyUp', serial: 2, key: '/', code: 'Slash', repeat: false,
        modifiers: { shift: true, control: false, alt: false, meta: false },
      });
      assert.deepEqual(keyEvents[2], {
        version: 'v1', type: 'keyDown', serial: 2, key: 'j', code: 'KeyJ', repeat: true,
        modifiers: { shift: false, control: true, alt: false, meta: false },
      });
      assert.equal(keyEvents[3].key, 'x');
      assert.equal(keyEvents[3].serial, 2);

      // 5. Subscribed element inside root receives keydown directly -> NOT double-delivered by document listener.
      const appRootEl = root.querySelector('[data-node="2"]');
      const enterInside = createEvent('keydown', { key: 'Enter', code: 'Enter' });
      appRootEl.dispatchEvent(enterInside);
      assert.equal(trace.filter(t => t.type === 'keyDown' && t.key === 'Enter').length, 1, 'no double delivery inside root');

      // 6. External <input>, <textarea>, and contenteditable elements outside root do NOT get keys stolen.
      const extInput = doc.createElement('input');
      const extTextarea = doc.createElement('textarea');
      const extEditable = doc.createElement('div');
      extEditable.setAttribute('contenteditable', 'true');
      const extEditableChild = doc.createElement('span');
      extEditable.appendChild(extEditableChild);
      doc.body.appendChild(extInput);
      doc.body.appendChild(extTextarea);
      doc.body.appendChild(extEditable);

      const beforeExt = trace.filter(t => t.type === 'keyDown').length;
      for (const el of [extInput, extTextarea, extEditable, extEditableChild]) {
        const ev = createEvent('keydown', { key: '/', code: 'Slash' });
        el.dispatchEvent(ev);
        assert.equal(ev.defaultPrevented, false);
      }
      assert.equal(trace.filter(t => t.type === 'keyDown').length, beforeExt, 'external editable controls must not be redirected');

      // 7. isComposing and defaultPrevented are respected.
      const composingEv = createEvent('keydown', { key: 'k', code: 'KeyK', isComposing: true });
      doc.body.dispatchEvent(composingEv);
      const preventedEv = createEvent('keydown', { key: 'k', code: 'KeyK' });
      preventedEv.preventDefault();
      doc.body.dispatchEvent(preventedEv);
      assert.equal(trace.filter(t => t.type === 'keyDown' && t.key === 'k').length, 0);
    } finally {
      unmount(root);
    }
  });

  test('(c2) multi-session deterministic ownership: primary session wins, fallback transfers on dispose', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const rootA = doc.createElement('div');
    const rootB = doc.createElement('div');
    doc.body.appendChild(rootA);
    doc.body.appendChild(rootB);

    const traceA = [];
    const traceB = [];
    const sessionA = await mount({
      document: doc,
      container: rootA,
      wasmFactory: makeRoutedKeyAppFactory({ trace: traceA, emitKvOnNavigate: false, versionTag: 'A' }),
      hmr: false,
    });
    const sessionB = await mount({
      document: doc,
      container: rootB,
      wasmFactory: makeRoutedKeyAppFactory({ trace: traceB, emitKvOnNavigate: false, versionTag: 'B' }),
      hmr: false,
    });
    assert.ok(sessionA && sessionB);
    try {
      // Session A is primary (_managesHistory = true, mounted first); body key goes to A only.
      doc.body.dispatchEvent(createEvent('keydown', { key: 'j', code: 'KeyJ' }));
      assert.equal(traceA.filter(t => t.type === 'keyDown' && t.key === 'j').length, 1);
      assert.equal(traceB.filter(t => t.type === 'keyDown' && t.key === 'j').length, 0);

      // After disposing session A, session B deterministically receives body keys.
      unmount(rootA);
      doc.body.dispatchEvent(createEvent('keydown', { key: 'k', code: 'KeyK' }));
      assert.equal(traceA.filter(t => t.type === 'keyDown' && t.key === 'k').length, 0);
      assert.equal(traceB.filter(t => t.type === 'keyDown' && t.key === 'k').length, 1);
    } finally {
      unmount(rootA);
      unmount(rootB);
    }
  });
});
