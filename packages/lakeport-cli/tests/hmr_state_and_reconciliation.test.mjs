import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { M as boundMessages, W, modelAttachRuntime } from './fixtures/actual-codec.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { fixtureRequest, dto, opRecord } from './fixtures/schema3.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';

const {
  EFFECT_OP,
  EFFECT_RESP,
  encodeEffectRequest,
  decodeEffectResponse,
} = boundMessages;

const OUTCOME_CODE = Object.freeze({ noCommit: 0, committed: 1, presented: 2, remounting: 3, retired: 4 });
const NO_COMMIT_CODE = Object.freeze({ denied: 0, noHandler: 1, observationOnly: 2 });
const PHASE_CODE = Object.freeze({ idle: 0, awaitAck: 1, awaitRemountAck: 2, retired: 3 });
const READINESS_CODE = Object.freeze({ acceptExternal: 0, drainObserver: 1, halted: 2 });

function encodePresentedRecord({ commitId = 1, index = 0, bytes }) {
  const pack = W.encodePack(bytes);
  return { tag: W.TAG.presented, numbers: [commitId, index, pack.byteLength, ...pack.words], texts: [] };
}

function encodeHeldSnapshot({ epoch, requestSeq, generation, commitId, appCommit, images }) {
  const imageBytes = images.reduce((acc, b) => acc + b.length, 0);
  const header = {
    tag: W.TAG.snapshotHeader,
    numbers: [epoch.owner, epoch.lifetime, epoch.reload, requestSeq, generation, commitId, appCommit, images.length, imageBytes],
    texts: [],
  };
  const recs = images.map(img => {
    const p = W.encodePack(img);
    return { tag: W.TAG.snapshotImage, numbers: [p.byteLength, ...p.words], texts: [] };
  });
  return W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [header, ...recs] });
}

function buildPacket({
  epoch,
  inboundSeq,
  generation = 1,
  commit = 1,
  outcome = 'committed',
  phase = outcome === 'committed' ? 'awaitAck' : 'idle',
  releasedThrough = 0,
  heldSummary = outcome === 'committed' ? { commitId: commit, count: 0 } : null,
  ops = [],
  presented = [],
  heldImages = outcome === 'committed' ? [] : null,
}) {
  const nextTransportSeq = (inboundSeq + 1) >>> 0;
  const header = {
    tag: W.TAG.header,
    numbers: [
      OUTCOME_CODE[outcome],
      outcome === 'noCommit' ? NO_COMMIT_CODE.observationOnly : 0,
      epoch.owner, epoch.lifetime, epoch.reload,
      generation,
      commit,
      nextTransportSeq,
      PHASE_CODE[phase],
      releasedThrough,
      heldSummary ? 1 : 0, heldSummary ? heldSummary.commitId : 0, heldSummary ? heldSummary.count : 0,
      0, 0, 0,
      1,
      READINESS_CODE.acceptExternal,
    ],
    texts: [],
  };
  const pub = W.encodeRawFrame({
    schemaVersion: W.SCHEMA_VERSION,
    records: [
      header,
      ...ops.map(opRecord),
      ...presented.map((bytes, index) => encodePresentedRecord({ commitId: commit, index, bytes })),
    ],
  });
  const held = heldImages
    ? encodeHeldSnapshot({ epoch, requestSeq: inboundSeq, generation, commitId: commit, appCommit: commit, images: heldImages })
    : new Uint8Array(0);
  return { pub, held };
}

function makeRichHmrFactory({
  genTag = 'v1',
  idBase = 10,
  initCommands = [],
  buttonCommands = [],
  onInstanceCreated = null,
  onInstanceReleased = null,
  onEffectResponse = null,
} = {}) {
  return async () => {
    const mod = createMockRuntime({
      root: {
        create() {
          return {
            ok: true,
            ctx: {
              epoch: { owner: 77, lifetime: 1, reload: 1 },
              commit: 0,
              heldQueue: null,
              counter: 0,
              text: 'Hello Lakeport',
              effectReplies: [],
            },
          };
        },
        checkpoint(ctx) {
          return new TextEncoder().encode(JSON.stringify({ counter: ctx.counter, text: ctx.text }));
        },
        restore(bytes, reloadEpoch) {
          const parsed = JSON.parse(new TextDecoder().decode(bytes));
          return {
            epoch: { owner: 77, lifetime: 1, reload: reloadEpoch },
            commit: 0,
            heldQueue: null,
            counter: parsed.counter,
            text: parsed.text,
            effectReplies: [],
          };
        },
        step(ctx, reqBytes) {
          const req = fixtureRequest(reqBytes);
          const p = req.payload;
          const next = { ...ctx, epoch: { ...req.epoch } };

          if (p.type === 'initialize') {
            next.commit = 1;
            const rootId = idBase + 1;
            const scrollAId = idBase + 2;
            const scrollBId = idBase + 3;
            const inputId = idBase + 4;
            const btnId = idBase + 5;
            const textId = idBase + 6;
            const ops = [
              { type: 'createElement', id: rootId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'root-box' }, presentation: ['app', [['key', 'root']], []] })) },
              { type: 'createElement', id: scrollAId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'scroll-a' }, presentation: ['scroll', [['key', 'scroll-a']], []] })) },
              { type: 'createElement', id: scrollBId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'scroll-b' }, presentation: ['scroll', [['key', 'scroll-b']], []] })) },
              { type: 'createElement', id: inputId, props: decodeElementProps(dto([2, next.text, null, 'name-input', 0], { label: 'Name', a11y: { id: 'name-input' } })) },
              { type: 'createElement', id: btnId, props: decodeElementProps(dto([1], { label: 'Trigger', events: [0], a11y: { id: 'trigger-btn' } })) },
              { type: 'createText', id: textId, value: `${genTag}:${next.counter}:${next.text}` },
              { type: 'place', id: rootId, parent: null, index: 0 },
              { type: 'place', id: scrollAId, parent: rootId, index: 0 },
              { type: 'place', id: scrollBId, parent: rootId, index: 1 },
              { type: 'place', id: inputId, parent: rootId, index: 2 },
              { type: 'place', id: btnId, parent: rootId, index: 3 },
              { type: 'place', id: textId, parent: rootId, index: 4 },
            ];
            next.heldQueue = initCommands.slice();
            const pkt = buildPacket({
              epoch: next.epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: 'committed',
              phase: 'awaitAck',
              heldSummary: { commitId: next.commit, count: next.heldQueue.length },
              ops,
              heldImages: next.heldQueue,
            });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'ack') {
            const cmds = next.heldQueue ?? [];
            next.heldQueue = null;
            const pkt = buildPacket({
              epoch: next.epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: cmds.length > 0 ? 'presented' : 'noCommit',
              phase: 'idle',
              releasedThrough: next.commit,
              heldSummary: null,
              presented: cmds,
              heldImages: null,
            });
            return { next, kind: 3, ...pkt };
          }

          if ((p.type === 'elementCapture' && p.event.kind === 'click') || (p.type === 'capture' && p.kind === 'click')) {
            next.counter += 1;
            next.commit += 1;
            const textId = idBase + 6;
            next.heldQueue = buttonCommands.slice();
            const pkt = buildPacket({
              epoch: next.epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: 'committed',
              phase: 'awaitAck',
              releasedThrough: next.commit - 1,
              heldSummary: { commitId: next.commit, count: next.heldQueue.length },
              ops: [{ type: 'setText', id: textId, value: `${genTag}:${next.counter}:${next.text}` }],
              heldImages: next.heldQueue,
            });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'capture' && p.kind === 'input') {
            next.text = p.text;
            next.commit += 1;
            const inputId = idBase + 4;
            const textId = idBase + 6;
            next.heldQueue = [];
            const pkt = buildPacket({
              epoch: next.epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: 'committed',
              phase: 'awaitAck',
              releasedThrough: next.commit - 1,
              heldSummary: { commitId: next.commit, count: 0 },
              ops: [
                { type: 'setElement', id: inputId, props: decodeElementProps(dto([2, next.text, null, 'name-input', 0], { label: 'Name', a11y: { id: 'name-input' } })), valueWrite: [1, next.text] },
                { type: 'setText', id: textId, value: `${genTag}:${next.counter}:${next.text}` },
              ],
              heldImages: [],
            });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'named') {
            const decoded = decodeEffectResponse(p.bytes);
            if (decoded) {
              next.effectReplies = [...next.effectReplies, decoded];
              onEffectResponse?.(genTag, decoded);
            }
            const pkt = buildPacket({
              epoch: next.epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: 'noCommit',
              phase: 'idle',
              releasedThrough: next.commit,
            });
            return { next, kind: 3, ...pkt };
          }

          const pkt = buildPacket({
            epoch: next.epoch,
            inboundSeq: req.transportSeq,
            commit: next.commit,
            outcome: 'noCommit',
            phase: 'idle',
            releasedThrough: next.commit,
          });
          return { next, kind: 3, ...pkt };
        },
      },
    });
    const origRelease = mod._lp_release;
    mod._lp_release = id => {
      onInstanceReleased?.(genTag, id);
      return origRelease(id);
    };
    onInstanceCreated?.(genTag);
    return modelAttachRuntime(mod);
  };
}

function enhanceDocForFocusAndSelection(doc) {
  const origCreate = doc.createElement.bind(doc);
  doc.createElement = tag => {
    const el = origCreate(tag);
    if (el.scrollLeft === undefined) el.scrollLeft = 0;
    if (el.scrollTop === undefined) el.scrollTop = 0;
    return el;
  };
  return doc;
}

describe('Web HMR interactive state preservation, IME deferral, effect reconciliation & reclamation soak', () => {
  test('preserves focus, selectionStart/End/Direction, and scrollLeft/scrollTop across shifted node IDs', async () => {
    const doc = enhanceDocForFocusAndSelection(createDocument());
    const root = doc.createElement('div');
    doc.body.appendChild(root);

    const v1Factory = makeRichHmrFactory({ genTag: 'v1', idBase: 10 });
    const v2Factory = makeRichHmrFactory({ genTag: 'v2', idBase: 100 });
    const session = new LakeportSession({
      client: await v1Factory(),
      container: root,
      document: doc,
    });
    session.start();

    try {
      const btn = root.querySelectorAll('button')[0];
      btn.dispatchEvent(createEvent('click'));
      btn.dispatchEvent(createEvent('click'));
      assert.match(root.textContent, /v1:2:Hello Lakeport/);

      const divs = root.querySelectorAll('div');
      const scrollA = divs.find(d => d.getAttribute('id') === 'scroll-a');
      const scrollB = divs.find(d => d.getAttribute('id') === 'scroll-b');
      const input = root.querySelectorAll('input')[0];
      assert.ok(scrollA && scrollB && input);

      scrollA.scrollLeft = 42;
      scrollA.scrollTop = 188;
      scrollB.scrollLeft = 9;
      scrollB.scrollTop = 315;
      input.focus();
      input.setSelectionRange(2, 9, 'backward');

      const res = await session.hotSwapWasm(v2Factory, {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
      });
      assert.equal(res.ok, true, res.error?.message);
      assert.equal(res.state, 'retained');
      assert.match(root.textContent, /v2:2:Hello Lakeport/);

      const divs2 = root.querySelectorAll('div');
      const scrollA2 = divs2.find(d => d.getAttribute('id') === 'scroll-a');
      const scrollB2 = divs2.find(d => d.getAttribute('id') === 'scroll-b');
      const input2 = root.querySelectorAll('input')[0];
      assert.notEqual(input2, input, 'new DOM tree mounted with shifted node IDs');
      assert.equal(doc.activeElement, input2, 'focus restored to remounted input');
      assert.equal(input2.selectionStart, 2);
      assert.equal(input2.selectionEnd, 9);
      assert.equal(input2.selectionDirection, 'backward');
      assert.equal(scrollA2.scrollLeft, 42);
      assert.equal(scrollA2.scrollTop, 188);
      assert.equal(scrollB2.scrollLeft, 9);
      assert.equal(scrollB2.scrollTop, 315);
    } finally {
      session.dispose('test');
    }
  });

  test('defers HMR during active IME composition and automatically commits on compositionend', async () => {
    const doc = enhanceDocForFocusAndSelection(createDocument());
    const root = doc.createElement('div');
    doc.body.appendChild(root);

    const v1Factory = makeRichHmrFactory({ genTag: 'v1', idBase: 10 });
    const v2Factory = makeRichHmrFactory({ genTag: 'v2', idBase: 50 });
    const session = new LakeportSession({
      client: await v1Factory(),
      container: root,
      document: doc,
    });
    session.start();

    try {
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = 'Hello 日本語';
      input.dispatchEvent(createEvent('input', { isComposing: true }));
      assert.equal(session.renderer.isComposing(), true);

      let swapResolved = false;
      const swapPromise = session.hotSwapWasm(v2Factory, {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
      }).then(r => {
        swapResolved = true;
        return r;
      });

      await new Promise(r => setTimeout(r, 20));
      assert.equal(swapResolved, false, 'HMR must remain deferred while IME composition is active');
      assert.match(root.textContent, /v1:0:/, 'v1 remains mounted during composition');
      assert.equal(root.querySelectorAll('input')[0], input, 'composing input node was not disrupted');

      // Commit IME composition
      input.dispatchEvent(createEvent('compositionend'));
      const swapResult = await swapPromise;
      assert.equal(swapResult.ok, true, swapResult.error?.message);
      assert.equal(swapResult.state, 'retained');
      assert.match(root.textContent, /v2:0:Hello 日本語/, 'committed IME text preserved into v2');
      assert.equal(doc.activeElement, root.querySelectorAll('input')[0]);
    } finally {
      session.dispose('test');
    }
  });

  test('cancels superseded timers, HTTP fetches, and WebSockets on HMR cutover and rebinds v2 init effects', async () => {
    const doc = enhanceDocForFocusAndSelection(createDocument());
    const root = doc.createElement('div');
    doc.body.appendChild(root);

    const abortedSignals = [];
    const closedSockets = [];
    const fetchCalls = [];
    const effectReplies = [];

    class FakeWebSocket {
      constructor(url) {
        this.url = url;
        this.readyState = 1;
        this.closed = false;
        this.listeners = new Map();
      }
      addEventListener(t, fn) {
        if (!this.listeners.has(t)) this.listeners.set(t, new Set());
        this.listeners.get(t).add(fn);
      }
      removeEventListener(t, fn) { this.listeners.get(t)?.delete(fn); }
      send() {}
      close(code, reason) {
        this.closed = true;
        this.readyState = 3;
        closedSockets.push({ url: this.url, code, reason });
      }
    }

    const fakeFetch = (url, init = {}) => {
      fetchCalls.push(url);
      return new Promise((resolve, reject) => {
        if (url.includes('/v1-hang')) {
          init.signal?.addEventListener('abort', () => {
            abortedSignals.push(url);
            const err = new Error('aborted');
            err.name = 'AbortError';
            reject(err);
          });
          return;
        }
        resolve({
          ok: true,
          status: 200,
          text: async () => 'v2-ok',
          headers: new Map(),
        });
      });
    };

    const v1Effects = [
      encodeEffectRequest(EFFECT_OP.SLEEP_MS, 101n, '500', ''),
      encodeEffectRequest(EFFECT_OP.HTTP_GET, 102n, 'https://example.test/v1-hang', ''),
      encodeEffectRequest(EFFECT_OP.WS_CONNECT, 103n, 'wss://example.test/v1-stream', ''),
    ];
    const v2InitEffects = [
      encodeEffectRequest(EFFECT_OP.HTTP_GET, 201n, 'https://example.test/v2-fresh', ''),
    ];

    const v1Factory = makeRichHmrFactory({
      genTag: 'v1',
      idBase: 10,
      buttonCommands: v1Effects,
      onEffectResponse: (gen, resp) => effectReplies.push({ gen, resp }),
    });
    const v2Factory = makeRichHmrFactory({
      genTag: 'v2',
      idBase: 30,
      initCommands: v2InitEffects,
      onEffectResponse: (gen, resp) => effectReplies.push({ gen, resp }),
    });

    const session = new LakeportSession({
      client: await v1Factory(),
      container: root,
      document: doc,
      config: {
        fetchImpl: fakeFetch,
        wsFactory: url => new FakeWebSocket(url),
      },
    });
    session.start();

    try {
      // Trigger v1's in-flight timer + hanging HTTP + active WS
      root.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));
      await new Promise(r => setTimeout(r, 15));
      assert.deepEqual(fetchCalls, ['https://example.test/v1-hang']);

      // Hot-swap with cancel-and-rebind
      const res = await session.hotSwapWasm(v2Factory, {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
      });
      assert.equal(res.ok, true, res.error?.message);
      assert.deepEqual(abortedSignals, ['https://example.test/v1-hang'], 'v1 HTTP fetch aborted on cutover');
      assert.equal(closedSockets.length, 1, 'v1 WebSocket closed on cutover');
      assert.equal(closedSockets[0].url, 'wss://example.test/v1-stream');

      // Wait briefly for v2's rebound HTTP fetch to complete, and ensure v1 callbacks never fire
      await new Promise(r => setTimeout(r, 40));
      assert.ok(fetchCalls.includes('https://example.test/v2-fresh'), 'v2 init effect rebound after cutover');
      assert.equal(effectReplies.filter(e => e.gen === 'v1').length, 0, 'no stale v1 effect callback fired');
      assert.equal(effectReplies.filter(e => e.gen === 'v2' && e.resp.reqId === 201n && e.resp.payload === 'v2-ok').length, 1);
      assert.equal(session.terminal, null);
    } finally {
      session.dispose('test');
    }
  });

  test('120 consecutive Wasm HMR swaps reclaim every superseded instance with 0 retained old handles', async () => {
    const doc = enhanceDocForFocusAndSelection(createDocument());
    const root = doc.createElement('div');
    doc.body.appendChild(root);

    let created = 0;
    let released = 0;
    const makeGen = i => makeRichHmrFactory({
      genTag: `gen${i}`,
      idBase: (i % 2 === 0) ? 10 : 40,
      onInstanceCreated: () => { created++; },
      onInstanceReleased: () => { released++; },
    });

    const session = new LakeportSession({
      client: await makeGen(0)(),
      container: root,
      document: doc,
    });
    session.start();

    try {
      const btn = root.querySelectorAll('button')[0];
      btn.dispatchEvent(createEvent('click'));
      for (let i = 1; i <= 120; i++) {
        const r = await session.hotSwapWasm(makeGen(i), {
          deferOnComposition: true,
          reconcileEffects: 'cancel-and-rebind',
        });
        assert.equal(r.ok, true, `swap #${i} failed: ${r.error?.message}`);
      }
      assert.equal(created, 121, '1 initial + 120 swapped instances created');
      assert.equal(released, 120, 'all 120 superseded Wasm instances deterministically released');
      assert.equal(session.hmrWasmSwaps, 120);
      assert.match(root.textContent, /gen120:1:Hello Lakeport/);
    } finally {
      session.dispose('test');
    }
    assert.equal(released, 121, 'final active instance released on session.dispose()');
  });
});
