import * as reference from './reference/wire2-original.mjs';
import { modelAttachRuntime as attachRuntime } from './fixtures/actual-codec.mjs';
import {createDocument} from '../web-runtime/ssg-prerender.mjs';
import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { LegacyWebSockets } from '../web-runtime/legacy-websockets.mjs';

import { M as boundMessages } from './fixtures/actual-codec.mjs';
const {
  EFFECT_RESPONSE_ID,
  EFFECT_MODULE_EPOCH,
  EFFECT_LIMITS,
  ROUTE_LIMITS,
  EFFECT_OP,
  EFFECT_RESP,
  ROUTER_MESSAGE_ID,
  NAVIGATE_ID,
  BACK_ID,
  DRAG_DROP_ID,
  NAV_PUSH,
  NAV_REPLACE,
  NAV_BACK,
  encodeRoutePayload,
  decodeNavigate,
  encodeBack,
  encodeDragDrop,
  encodeNavCmd,
  decodeNavCmd,
  encodeEffectRequest,
  decodeEffectRequest,
  encodeEffectResponse,
  decodeEffectResponse,
} = boundMessages;
import { LakeportSession, mount } from '../web-runtime/boot.mjs';
import { LIFECYCLE } from '../web-runtime/runtime-abi.mjs';
import { W as W } from './fixtures/actual-codec.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import {fixtureRequest, dto, opRecord} from './fixtures/schema3.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';

/* -------------------------------------------------------------------------- */
/* Helpers: schema3 canonical Reply2 + Snapshot builders & LP2 ABI v5 Wasm factory */
/* -------------------------------------------------------------------------- */

const OUTCOME_CODE = Object.freeze({ noCommit: 0, committed: 1, presented: 2, remounting: 3, retired: 4 });
const NO_COMMIT_CODE = Object.freeze({ denied: 0, noHandler: 1, observationOnly: 2 });
const PHASE_CODE = Object.freeze({ idle: 0, awaitAck: 1, awaitRemountAck: 2, retired: 3 });
const READINESS_CODE = Object.freeze({ acceptExternal: 0, drainObserver: 1, halted: 2 });

const encodeOpRecord=opRecord;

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

function buildInstalledPacket({
  epoch = { owner: 42, lifetime: 1, reload: 1 },
  inboundSeq,
  generation = 1,
  commit = 1,
  outcome = 'committed',
  noCommit = 'observationOnly',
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
      outcome === 'noCommit' ? NO_COMMIT_CODE[noCommit] : 0,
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
  const reply = W.encodeRawFrame({
    schemaVersion: W.SCHEMA_VERSION,
    records: [
      header,
      ...ops.map(encodeOpRecord),
      ...presented.map((bytes, index) => encodePresentedRecord({ commitId: commit, index, bytes })),
    ],
  });
  const pub = reply;
  const held = heldImages
    ? encodeHeldSnapshot({ epoch, requestSeq: inboundSeq, generation, commitId: commit, appCommit: commit, images: heldImages })
    : new Uint8Array(0);
  return { pub, held };
}

/**
 * Builds an LP2 ABI v5 Wasm module factory (backed by `createMockRuntime` + `WebAssembly.Memory`)
 * simulating a stateful styled Lakeport app with counter, text input, router URL, and host effects.
 */
function makeStatefulWasmFactory({
  titlePrefix = 'v1',
  stepMultiplier = 1,
  refuseInputContaining = null,
  shiftHeaderNode = false,
  strictLeanAckZero = false,
  initFails = false,
  onModuleCreated = null,
} = {}) {
  const epoch = { owner: 42, lifetime: 1, reload: 1 };
  const btnId = shiftHeaderNode ? 5 : 3;
  const inputId = shiftHeaderNode ? 6 : 4;

  return async () => {
    const mod = createMockRuntime({
      initFails,
      root: {
        create() {
          return {
            ok: true,
            ctx: {
              count: 0,
              note: '',
              route: '/home',
              lastEffect: 'none',
              commit: 0,
              heldQueue: null,
            },
          };
        },
        step(ctx, reqBytes) {
          const req = fixtureRequest(reqBytes);
          const p = req.payload;
          const next = { ...ctx };

          if (p.type === 'initialize') {
            next.commit = 1;
            const ops = [
              { type: 'createElement', id: 1, props: decodeElementProps(dto([0,4],{router:[next.route,false],presentation:['app',[],[]]})) },
              { type: 'createText', id: 2, value: `${titlePrefix}:${next.count}:${next.note}:${next.lastEffect}` },
              ...(shiftHeaderNode ? [{ type: 'createText', id: 10, value: 'v2-banner' }] : []),
              { type: 'createElement', id: btnId, props: decodeElementProps(dto([1],{label:'Increment',events:[0]})) },
              { type:'createText', id:11, value:'Increment' },
              { type:'place', id:11, parent:btnId, index:0 },
              { type:'createElement', id:inputId, props:decodeElementProps(dto([2,next.note,null,'',0],{label:'Note'})) },
              { type: 'place', id: 1, parent: null, index: 0 },
              ...(shiftHeaderNode
                ? [
                    { type: 'place', id: 10, parent: 1, index: 0 },
                    { type: 'place', id: 2, parent: 1, index: 1 },
                    { type: 'place', id: btnId, parent: 1, index: 2 },
                    { type: 'place', id: inputId, parent: 1, index: 3 },
                  ]
                : [
                    { type: 'place', id: 2, parent: 1, index: 0 },
                    { type: 'place', id: btnId, parent: 1, index: 1 },
                    { type: 'place', id: inputId, parent: 1, index: 2 },
                  ]),
            ];
            const pkt = buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit, ops });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'ack') {
            const released = next.heldQueue ?? [];
            next.heldQueue = null;
            const pkt = buildInstalledPacket({
              epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              outcome: 'presented',
              phase: 'idle',
              releasedThrough: next.commit,
              presented: released,
              ops: [],
            });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'elementCapture' && p.event.kind === 'click') {
            if (p.serial !== btnId) {
              return { next: ctx, kind: 2, pub: W.encodeRejectX([0, 3, 0, 0]), held: new Uint8Array(0) }; // deadTarget
            }
            next.count += stepMultiplier;
            next.commit++;
            const ops = [{ type: 'setText', id: 2, value: `${titlePrefix}:${next.count}:${next.note}:${next.lastEffect}` }];
            const pkt = buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit, ops });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'capture' && p.kind === 'input') {
            if (p.serial !== inputId) {
              return { next: ctx, kind: 2, pub: W.encodeRejectX([0, 3, 0, 0]), held: new Uint8Array(0) };
            }
            if (refuseInputContaining && p.text.includes(refuseInputContaining)) {
              return { next: ctx, kind: 2, pub: W.encodeRejectX([1, 3, 0, 0]), held: new Uint8Array(0) }; // refused
            }
            next.note = p.text;
            next.commit++;
            let heldImages = [];
            let heldSummary = {commitId: next.commit, count: 0};
            let phase = 'awaitAck';
            if (p.text.startsWith('fetch:')) {
              const url = p.text.slice('fetch:'.length);
              const cmdImg = encodeEffectRequest(EFFECT_OP.HTTP_GET, 101n, url, '');
              next.heldQueue = [cmdImg];
              heldImages = [cmdImg];
              heldSummary = { commitId: next.commit, count: 1 };
              phase = 'awaitAck';
            }
            const ops = [
              { type:'setElement', id:inputId, props:decodeElementProps(dto([2,next.note,null,'',0],{label:'Note'})), valueWrite:[1,next.note] },
              { type: 'setText', id: 2, value: `${titlePrefix}:${next.count}:${next.note}:${next.lastEffect}` },
            ];
            const pkt = buildInstalledPacket({
              epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              phase,
              heldSummary,
              heldImages,
              ops,
            });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'named' && p.messageId === NAVIGATE_ID) {
            next.route = decodeNavigate(p.bytes);
            next.commit++;
            const pkt = buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit,
              ops: [{ type: 'setElement', id: 1, valueWrite:[0], props: decodeElementProps(dto([0,4],{router:[next.route,false],presentation:['app',[],[]]})) }] });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'named' && p.messageId === EFFECT_RESPONSE_ID) {
            const dec = decodeEffectResponse(p.bytes);
            if (!dec) {
              return { next: ctx, kind: 2, pub: W.encodeRejectX([2, 3, 0, 0]), held: new Uint8Array(0) }; // inboundCodec.badTag
            }
            if (strictLeanAckZero && dec.respTag >= EFFECT_RESP.KV_ACK && dec.statusOrFound !== 0) {
              return { next: ctx, kind: 2, pub: W.encodeRejectX([2, 3, 0, 0]), held: new Uint8Array(0) }; // inboundCodec.badTag
            }
            next.lastEffect = `${dec.respTag}:${dec.reqId}:${dec.statusOrFound}:${dec.payload}`;
            next.commit++;
            const ops = [{ type: 'setText', id: 2, value: `${titlePrefix}:${next.count}:${next.note}:${next.lastEffect}` }];
            const pkt = buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit, ops });
            return { next, kind: 3, ...pkt };
          }

          if (p.type === 'named' && p.messageId === 99) {
            // Test hook: directly emit an arbitrary effect command bytes passed in `p.bytes`
            next.commit++;
            next.heldQueue = [p.bytes];
            const pkt = buildInstalledPacket({
              epoch,
              inboundSeq: req.transportSeq,
              commit: next.commit,
              phase: 'awaitAck',
              heldSummary: { commitId: next.commit, count: 1 },
              heldImages: [p.bytes],
              ops: [],
            });
            return { next, kind: 3, ...pkt };
          }

          return { next: ctx, kind: 2, pub: W.encodeRejectX([11, 258, 0, 0]), held: new Uint8Array(0) };
        },
      },
    });
    onModuleCreated?.(mod);
    const client=attachRuntime(mod); client.__model=mod.__model; return client;
  };
}

/* -------------------------------------------------------------------------- */
/* Minimal Headless DOM Stub for DomRenderer & <link data-lakeport-css>       */
/* -------------------------------------------------------------------------- */

function hmrDocument(){
 const doc=createDocument(),query=doc.querySelector.bind(doc);
 doc.querySelector=selector=>selector.startsWith('link[rel="stylesheet"][data-lakeport-css]')?doc.head.children.find(el=>el.tagName==='LINK'&&el.getAttribute('rel')==='stylesheet'&&el.hasAttribute('data-lakeport-css'))??null:query(selector);
 return doc;
}
async function waitUntil(pred, timeoutMs = 1500) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (pred()) return;
    await new Promise(r => setTimeout(r, 5));
  }
  assert.ok(pred(), 'timed out waiting for async condition');
}

/* ========================================================================== */
/* 1. messages.mjs Effects & Router Wire Codecs                                   */
/* ========================================================================== */

describe('messages.mjs Standardized Effects & Router Wire Contract', () => {
  test('exports standardized constants and limits', () => {
    assert.equal(EFFECT_RESPONSE_ID, 5);
    assert.equal(EFFECT_MODULE_EPOCH, 1);
    assert.deepEqual(EFFECT_LIMITS, { maxBytes: 1048576, maxDepth: 32, maxNatBytes: 16 });
    assert.deepEqual(ROUTE_LIMITS, { maxBytes: 4096, maxDepth: 32, maxNatBytes: 16 });
    assert.equal(ROUTER_MESSAGE_ID, NAVIGATE_ID);
    assert.equal(NAVIGATE_ID, 3);
    assert.equal(BACK_ID, 4);
    assert.equal(DRAG_DROP_ID, 2);
    assert.equal(W.SCHEMA_VERSION,3, 'named messages are independent of canonical schema3 frames');
    assert.equal(NAV_PUSH, 1);
    assert.equal(NAV_REPLACE, 2);
    assert.equal(NAV_BACK, 3);
  });

  test('round-trips all 8 Effect requests (opTag 1..8), large payloads > 10 KB, and BigInt reqIds', () => {
    const bigBody = JSON.stringify({ items: Array.from({ length: 400 }, (_, i) => ({ id: i, text: 'x'.repeat(30) })) });
    assert.ok(bigBody.length > 14000, 'payload exceeds 10 KB and wire2 default 512-byte limit');

    const cases = [
      { opTag: 1, reqId: 1n, arg1: 'https://api.example.com/tasks', arg2: '' },
      { opTag: 2, reqId: 2n, arg1: 'https://api.example.com/tasks', arg2: bigBody },
      { opTag: 3, reqId: 3n, arg1: 'user:prefs', arg2: '' },
      { opTag: 4, reqId: 4n, arg1: 'blob:large', arg2: 'Z'.repeat(16384) },
      { opTag: 5, reqId: 5n, arg1: 'session:token', arg2: '' },
      { opTag: 6, reqId: 6n, arg1: '250', arg2: '' },
      { opTag: 7, reqId: 9007199254740995n, arg1: 'copied text 🚀', arg2: '' },
      { opTag: 8, reqId: 8n, arg1: 'success', arg2: '' },
    ];

    for (const c of cases) {
      const bytes = encodeEffectRequest(c.opTag, c.reqId, c.arg1, c.arg2);
      assert.ok(bytes instanceof Uint8Array);
      const raw = W.decodeDataPayload(bytes, EFFECT_LIMITS);
      assert.equal(raw.moduleEpoch, EFFECT_MODULE_EPOCH);
      const decoded = decodeEffectRequest(bytes);
      assert.deepEqual(decoded, c);
      assert.equal(typeof decoded.opTag, 'number');
      assert.equal(typeof decoded.reqId, 'bigint');
    }

    // Also gracefully accepts Code.bytes / Term.bytes for arg1 / arg2
    const bytesVariant = W.encodeDataPayload({
      moduleEpoch: EFFECT_MODULE_EPOCH,
      code: W.Code.prod(W.Code.nat, W.Code.prod(W.Code.nat, W.Code.prod(W.Code.bytes, W.Code.bytes))),
      term: W.Term.pair(
        W.Term.nat(1),
        W.Term.pair(W.Term.nat(42), W.Term.pair(W.Term.bytes(W.utf8('/health')), W.Term.bytes(new Uint8Array(0)))),
      ),
    }, EFFECT_LIMITS);
    assert.deepEqual(decodeEffectRequest(bytesVariant), {
      opTag: 1,
      reqId: 42n,
      arg1: '/health',
      arg2: '',
    });
  });

  test('round-trips all 6 Effect responses (respTag 1..6) including > 10 KB HTTP/KV bodies', () => {
    const largeHtml = '<div>' + 'Lakeport '.repeat(2000) + '</div>';
    assert.ok(largeHtml.length > 16000);

    const responses = [
      { respTag: 1, reqId: 10n, statusOrFound: 200, payload: largeHtml },
      { respTag: 1, reqId: 11n, statusOrFound: 0, payload: 'NetworkError: offline' },
      { respTag: 2, reqId: 12n, statusOrFound: 1, payload: 'stored-value-✓' },
      { respTag: 2, reqId: 13n, statusOrFound: 0, payload: '' },
      { respTag: 3, reqId: 14n, statusOrFound: 1, payload: 'my-key' },
      { respTag: 4, reqId: 15n, statusOrFound: 1, payload: '' },
      { respTag: 5, reqId: 16n, statusOrFound: 1, payload: '' },
      { respTag: 5, reqId: 17n, statusOrFound: 0, payload: '' },
      { respTag: 6, reqId: 18n, statusOrFound: 1, payload: '' },
    ];

    for (const r of responses) {
      const bytes = encodeEffectResponse(r.respTag, r.reqId, r.statusOrFound, r.payload);
      const raw = W.decodeDataPayload(bytes, EFFECT_LIMITS);
      assert.equal(raw.moduleEpoch, EFFECT_MODULE_EPOCH);
      const decoded = decodeEffectResponse(bytes);
      assert.deepEqual(decoded, r);
    }
  });

  test('decodeEffectRequest returns null cleanly for moduleEpoch = 0 commands and malformed inputs', () => {
    const natCmd = W.encodeDataPayload({ moduleEpoch: 0, code: W.Code.nat, term: W.Term.nat(7) });
    const dragCmd = encodeDragDrop(1, 2);
    const routeCmd = encodeRoutePayload('/projects/' + 'a'.repeat(900));
    const backCmd = encodeBack();
    const navPushCmd = encodeNavCmd(NAV_PUSH, '/settings');

    assert.equal(decodeEffectRequest(natCmd), null);
    assert.equal(decodeEffectRequest(dragCmd), null);
    assert.equal(decodeEffectRequest(routeCmd), null);
    assert.equal(decodeEffectRequest(backCmd), null);
    assert.equal(decodeEffectRequest(navPushCmd), null);
    assert.equal(decodeEffectRequest(new Uint8Array([1, 2, 3])), null);
    assert.equal(decodeEffectRequest(null), null);

    // Out-of-range opTag (12) in moduleEpoch 1 also returns null cleanly
    const badOp = W.encodeDataPayload({
      moduleEpoch: 1,
      code: W.Code.prod(W.Code.nat, W.Code.prod(W.Code.nat, W.Code.prod(W.Code.string, W.Code.string))),
      term: W.Term.pair(W.Term.nat(12), W.Term.pair(W.Term.nat(1), W.Term.pair(W.Term.string(''), W.Term.string('')))),
    }, EFFECT_LIMITS);
    assert.equal(decodeEffectRequest(badOp), null);

    // Router > 512B URL succeeds under ROUTE_LIMITS, and decodeNavCmd parses NAV_PUSH
    assert.equal(decodeNavigate(routeCmd), '/projects/' + 'a'.repeat(900));
    assert.deepEqual(decodeNavCmd(navPushCmd), { cmd: NAV_PUSH, kind: 'push', url: '/settings' });
    assert.equal(decodeNavCmd(encodeEffectRequest(1, 1, '/x', '')), null);
  });
});

/* ========================================================================== */
/* 2. LakeportSession hotSwapCss                                              */
/* ========================================================================== */

describe('LakeportSession hotSwapCss', () => {
  test('swaps <link rel="stylesheet" data-lakeport-css> href in-place without resetting Wasm or state', async () => {
    const doc = hmrDocument();
    const link = doc.createElement('link');
    link.setAttribute('rel', 'stylesheet');
    link.setAttribute('href', './bundle.css');
    link.setAttribute('data-lakeport-css', '');
    doc.head.appendChild(link);

    const container = doc.createElement('div');
    doc.body.appendChild(container);

    const factory = makeStatefulWasmFactory({ titlePrefix: 'v1' });
    const client = attachRuntime(await factory());
    const session = new LakeportSession({ client, container, document: doc });

    assert.equal(session.start().class,'installed');
    session.press(3);
    session.setInput(4, 'keep-alive');
    assert.equal(session.mirror.get(2).value, 'v1:1:keep-alive:none');

    const dispatchesBefore = session.stats.dispatches;
    const swap1 = session.hotSwapCss('./bundle.css?v=deadbeef1234');
    assert.equal(swap1.ok, true);
    assert.equal(link.getAttribute('href'), './bundle.css?v=deadbeef1234');
    assert.equal(session.client, client);
    assert.equal(session.stats.dispatches, dispatchesBefore);
    assert.equal(session.mirror.get(2).value, 'v1:1:keep-alive:none');
    assert.equal(session.metrics().hmrCssSwaps, 1);

    // Also appends ?v=<timestamp> automatically when caller passes bare path
    const swap2 = session.hotSwapCss('./bundle.css');
    assert.match(swap2.href, /^\.\/bundle\.css\?v=\d+$/);
    assert.equal(link.getAttribute('href'), swap2.href);
    assert.equal(session.metrics().hmrCssSwaps, 2);

    session.dispose();
  });
});

/* ========================================================================== */
/* 3. LakeportSession hotSwapWasm & Fail-Closed Fallback                      */
/* ========================================================================== */

describe('LakeportSession hotSwapWasm & missing migration refusal', () => {
  test('refuses a module without a checkpoint API without replaying HTTP side effects', async () => {
    const doc = hmrDocument();
    const container = doc.createElement('div');
    doc.body.appendChild(container);

    let fetchCalls = 0;
    const fetchImpl = async url => {
      fetchCalls++;
      return { status: 200, text: async () => `payload-from-${url}` };
    };

    let v1Mod = null;
    const v1Factory = makeStatefulWasmFactory({
      titlePrefix: 'v1',
      stepMultiplier: 1,
      onModuleCreated: m => { v1Mod = m; },
    });
    const session = new LakeportSession({
      client: attachRuntime(await v1Factory()),
      container,
      document: doc,
      config: { fetchImpl },
    });

    assert.equal(session.start().class,'installed');
    session.press(3);
    session.press(3);
    session.navigate('/board/active');
    session.setInput(4, 'fetch:/api/summary');

    await waitUntil(() => session.mirror.get(2).value.includes('payload-from-/api/summary'));
    assert.equal(fetchCalls, 1, 'HTTP GET executed exactly once during live session');
    assert.equal(session.mirror.get(2).value, 'v1:2:fetch:/api/summary:1:101:200:payload-from-/api/summary');
    assert.equal(session.currentUrl(), '/board/active');

    // Modules without checked migration cannot replace the current application.
    const v2Factory = makeStatefulWasmFactory({
      titlePrefix: 'v2',
      stepMultiplier: 10,
      shiftHeaderNode: true,
    });
    const swapRes = await session.hotSwapWasm(v2Factory);
    assert.equal(swapRes.ok, false);
    assert.equal(fetchCalls, 1, 'HTTP side effect was NOT re-triggered by hotSwapWasm');
    assert.equal(v1Mod.__model.lifecycle, LIFECYCLE.READY, 'old client retained');
    assert.equal(session.currentUrl(), '/board/active');
    assert.match(session.mirror.get(2).value, /^v1:2:/);
    assert.equal(session.metrics().hmrWasmSwaps, 0);

    // Subsequent interactions still use the old client.
    assert.equal(session.press(3).class, 'installed');
    assert.match(session.mirror.get(2).value, /^v1:3:/);

    session.dispose();
  });

  test('keeps v1 on incompatible application and candidate init failure', async () => {
    const doc = hmrDocument();
    const container = doc.createElement('div');
    doc.body.appendChild(container);

    const notices = [];
    const v1Factory = makeStatefulWasmFactory({ titlePrefix: 'v1' });
    const session = new LakeportSession({
      client: attachRuntime(await v1Factory()),
      container,
      document: doc,
      config: { onHmrNotice: n => notices.push(n) },
    });

    session.start();
    session.navigate('/tasks/42');
    session.press(3);
    session.setInput(4, 'incompatible-draft');
    assert.equal(session.mirror.get(2).value, 'v1:1:incompatible-draft:none');
    assert.equal(session.currentUrl(), '/tasks/42');

    // 1) Broken Wasm build that fails init() keeps existing v1 client alive untouched
    const brokenFactory = makeStatefulWasmFactory({ initFails: true });
    const badSwap = await session.hotSwapWasm(brokenFactory);
    assert.equal(badSwap.ok, false);
    assert.ok(badSwap.error);
    assert.equal(session.mirror.get(2).value, 'v1:1:incompatible-draft:none');
    assert.equal(session.terminal, null);

    // No old draft or navigation is submitted to the new application.
    const v2Incompatible = makeStatefulWasmFactory({
      titlePrefix: 'v2-clean',
      refuseInputContaining: 'incompatible',
    });
    const fallbackRes = await session.hotSwapWasm(v2Incompatible);
    assert.equal(fallbackRes.ok, false);
    assert.equal(session.terminal, null);
    assert.equal(session.currentUrl(), '/tasks/42');
    assert.equal(session.mirror.get(2).value, 'v1:1:incompatible-draft:none');
    assert.equal(notices.length, 0);

    // The retained application remains interactive.
    assert.equal(session.press(3).class, 'installed');
    assert.equal(session.mirror.get(2).value, 'v1:2:incompatible-draft:none');

    session.dispose();
  });

  test('mount() wires EventSource HMR for CSS, silent static-server fallback, and dispose() cleanup', async () => {
    const instances = [];
    class FakeEventSource {
      constructor(url) {
        this.url = url;
        this.closed = false;
        this.listeners = new Map();
        instances.push(this);
      }
      addEventListener(t, fn) {
        if (!this.listeners.has(t)) this.listeners.set(t, []);
        this.listeners.get(t).push(fn);
      }
      emit(t, ev = {}) {
        for (const fn of this.listeners.get(t) ?? []) fn(ev);
      }
      close() { this.closed = true; }
    }

    const doc = hmrDocument();
    const link = doc.createElement('link');
    link.setAttribute('rel', 'stylesheet');
    link.setAttribute('href', './bundle.css');
    link.setAttribute('data-lakeport-css', '');
    doc.head.appendChild(link);
    const root = doc.createElement('div');
    doc.body.appendChild(root);
    root.setAttribute('id','lakeport-root');

    // Case A: Static server where /__lakeport_hmr errors before ever opening -> closes quietly
    const sStatic = await mount({
      document: doc,
      container: root,
      wasmFactory: makeStatefulWasmFactory({ titlePrefix: 'static' }),
      hmr: true,
      EventSourceImpl: FakeEventSource,
    });
    assert.equal(instances.length, 1);
    assert.equal(instances[0].url, '/__lakeport_hmr');
    instances[0].emit('error');
    assert.equal(instances[0].closed, true, 'closed quietly when static server lacks SSE endpoint');
    sStatic.dispose();

    // Case B: Connected dev server delivers CSS SSE event and closes cleanly on dispose()
    const root2 = doc.createElement('div');
    doc.body.appendChild(root2);
    const sDev = await mount({
      document: doc,
      container: root2,
      wasmFactory: makeStatefulWasmFactory({ titlePrefix: 'dev' }),
      hmr: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = instances[1];
    es.emit('open');
    es.emit('message', { data: JSON.stringify({ type: 'css', sha256: 'abcdef01234567899999' }) });
    assert.equal(link.getAttribute('href'), './bundle.css?v=abcdef012345');
    assert.equal(es.closed, false);
    sDev.dispose();
    assert.equal(es.closed, true, 'EventSource closed on session.dispose()');
  });
});

/* ========================================================================== */
/* 4. Typed Host Effects End-to-End                                           */
/* ========================================================================== */

test('typed outcome canonical statuses and exact Unicode/NUL spans', () => {
  const raw = (tag, status, body) => W.encodeDataPayload({moduleEpoch: EFFECT_MODULE_EPOCH,
    code: W.Code.prod(W.Code.nat, W.Code.prod(W.Code.nat, W.Code.prod(W.Code.nat, W.Code.string))),
    term: W.Term.pair(W.Term.nat(tag), W.Term.pair(W.Term.nat(9), W.Term.pair(W.Term.nat(status), W.Term.string(body))))}, EFFECT_LIMITS);
  for (const tag of [2,3,5,6]) {
    for (let status=0; status <= (tag===2 ? 5 : 4); status++) {
      const body = tag===3 || tag===2 && status===1 ? '🦆\0é'.repeat(10000) : '';
      assert.equal(decodeEffectResponse(encodeEffectResponse(tag,9,status,body)).payload, body);
    }
    for (const [status,body] of [[tag===2?6:5,''], ...(tag===3?[]:[[0,'invalid'],[tag===2?2:1,'invalid']])]) {
      assert.equal(decodeEffectResponse(raw(tag,status,body)),null);
      assert.throws(()=>encodeEffectResponse(tag,9,status,body));
    }
  }
  assert.equal(decodeEffectResponse(encodeEffectResponse(2,9,1,'')).statusOrFound,1);
});

describe('LakeportSession Typed Host Effects Dispatcher', () => {
  test('refused terminal effect-result admission stops the instance', async () => {
    const session = new LakeportSession({client: attachRuntime(await makeStatefulWasmFactory({titlePrefix:'refusal',strictLeanAckZero:true})()),
      config:{kvStore:{setItem(){throw new Error('disk failure');}}}});
    session.start();session.sendNamed(99,encodeEffectRequest(EFFECT_OP.KV_SET,70,'key','value'));
    await waitUntil(()=>!!session.terminal);
    assert.match(session.terminal.reason,/Terminal effect result admission failed/);
    assert.equal(session.stats.effectResponses,0);session.dispose();
  });

  test('storage refusals, unavailable APIs, clipboard rejection and haptic false stay typed', async () => {
    const saved = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
    const savedNav = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
    try {
      Object.defineProperty(globalThis, 'navigator', { configurable: true, value: {} });
      for (const [name,status] of [['Absent',1],['NotSupportedError',1],['SecurityError',2],['QuotaExceededError',3],['Error',4]]) {
        const fail = () => { throw Object.assign(new Error('refused'), {name:name==='Absent'?'NotSupportedError':name}); };
        Object.defineProperty(globalThis, 'localStorage', name==='Absent' ? {configurable:true,value:undefined} : {configurable:true,get:fail});
        const session = new LakeportSession({ client: attachRuntime(await makeStatefulWasmFactory({titlePrefix:'errors'})()),
          config: {clipboardImpl: async()=>fail(), hapticImpl: async()=>fail()} });
        session.start();
        let id=100;
        for (const [op,tag,expected] of [[EFFECT_OP.KV_GET,2,status+1],[EFFECT_OP.KV_SET,3,status],[EFFECT_OP.KV_DELETE,3,status],[EFFECT_OP.CLIPBOARD_WRITE,5,status],[EFFECT_OP.HAPTIC,6,status]]) {
          const n=++id,prev=session.stats.effectResponses;
          session.sendNamed(99,encodeEffectRequest(op,n,'key','value'));
          await waitUntil(()=>session.stats.effectResponses>prev);
          assert.ok(session.mirror.get(2).value.endsWith(`${tag}:${n}:${expected}:${tag===3?'key':''}`));
          assert.ok(!session.terminal);
        }
        session.dispose();
      }
      for (const config of [{}, {hapticImpl:()=>false}]) {
        const session=new LakeportSession({client:attachRuntime(await makeStatefulWasmFactory({titlePrefix:'unsupported'})()),config});session.start();
        for(const [op,tag,status] of [[EFFECT_OP.CLIPBOARD_WRITE,5,1],[EFFECT_OP.HAPTIC,6,config.hapticImpl?4:1]]) {
          const prev=session.stats.effectResponses;session.sendNamed(99,encodeEffectRequest(op,200,'text'));
          await waitUntil(()=>session.stats.effectResponses>prev);
          assert.ok(session.mirror.get(2).value.endsWith(`${tag}:200:${status}:`));
        }
        session.dispose();
      }
    } finally {
      if(saved)Object.defineProperty(globalThis,'localStorage',saved);else delete globalThis.localStorage;
      if(savedNav)Object.defineProperty(globalThis,'navigator',savedNav);else delete globalThis.navigator;
    }
  });

  test('executes httpGet, httpPost, kvSet/kvGet/kvDelete, sleepMs, clipboardWrite, and haptic end-to-end', async () => {
    const httpCalls = [];
    const fetchImpl = async (url, init) => {
      httpCalls.push({ url, init });
      if (url === 'https://bad.invalid') throw new Error('ECONNREFUSED');
      if (init?.method === 'POST') {
        return { status: 201, text: async () => `created:${init.body}` };
      }
      return { status: 200, text: async () => 'ok-get-body' };
    };

    const kvBacking = new Map();
    const kvStore = {
      getItem: k => (kvBacking.has(k) ? kvBacking.get(k) : null),
      setItem: (k, v) => { kvBacking.set(k, String(v)); },
      removeItem: k => { kvBacking.delete(k); },
    };

    const clipboardWritten = [];
    let failClipboard = false;
    const clipboardImpl = {
      async writeText(text) {
        if (failClipboard) throw Object.assign(new Error('Clipboard refused'), { name: 'NotAllowedError' });
        clipboardWritten.push(text);
      },
    };

    const hapticsTriggered = [];
    const hapticImpl = kind => hapticsTriggered.push(kind);

    const factory = makeStatefulWasmFactory({ titlePrefix: 'fx' });
    const session = new LakeportSession({
      client: attachRuntime(await factory()),
      config: { fetchImpl, kvStore, clipboardImpl, hapticImpl },
    });
    assert.equal(session.start().class,'installed');

    const triggerEffect = async (opTag, reqId, arg1, arg2 = '') => {
      const prev = session.stats.effectResponses;
      const cmdBytes = encodeEffectRequest(opTag, reqId, arg1, arg2);
      assert.equal(session.sendNamed(99, cmdBytes).class, 'installed');
      await waitUntil(() => session.stats.effectResponses > prev);
      return session.mirror.get(2).value;
    };

    // 1. httpGet (200 OK & network error -> status 0)
    assert.match(await triggerEffect(EFFECT_OP.HTTP_GET, 1n, 'https://api.test/items'), /1:1:200:ok-get-body$/);
    assert.match(await triggerEffect(EFFECT_OP.HTTP_GET, 2n, 'https://bad.invalid'), /1:2:0:ECONNREFUSED$/);

    // 2. httpPost
    assert.match(
      await triggerEffect(EFFECT_OP.HTTP_POST, 3n, 'https://api.test/items', '{"title":"Ship"}'),
      /1:3:201:created:\{"title":"Ship"\}$/,
    );
    assert.equal(httpCalls[2].init.method, 'POST');
    assert.equal(httpCalls[2].init.headers['Content-Type'], 'application/json');

    // 3, 4, 5. kvGet (missing) -> kvSet -> kvGet (found) -> kvDelete -> kvGet (missing)
    assert.match(await triggerEffect(EFFECT_OP.KV_GET, 4n, 'theme'), /2:4:0:$/);
    assert.match(await triggerEffect(EFFECT_OP.KV_SET, 5n, 'theme', 'midnight'), /3:5:0:theme$/);
    assert.match(await triggerEffect(EFFECT_OP.KV_GET, 6n, 'theme'), /2:6:1:midnight$/);
    assert.match(await triggerEffect(EFFECT_OP.KV_DELETE, 7n, 'theme'), /3:7:0:theme$/);
    assert.match(await triggerEffect(EFFECT_OP.KV_GET, 8n, 'theme'), /2:8:0:$/);

    // 6. sleepMs
    assert.match(await triggerEffect(EFFECT_OP.SLEEP_MS, 9n, '15'), /4:9:0:$/);

    assert.match(await triggerEffect(EFFECT_OP.KV_SET, 60n, 'empty', ''), /3:60:0:empty$/);
    assert.match(await triggerEffect(EFFECT_OP.KV_GET, 61n, 'empty'), /2:61:1:$/);

    // 7. clipboard API acceptance and typed refusal
    assert.match(await triggerEffect(EFFECT_OP.CLIPBOARD_WRITE, 10n, 'hello-clip'), /5:10:0:$/);
    assert.deepEqual(clipboardWritten, ['hello-clip']);
    failClipboard = true;
    assert.match(await triggerEffect(EFFECT_OP.CLIPBOARD_WRITE, 11n, 'denied-clip'), /5:11:2:$/);

    // 8. haptic
    assert.match(await triggerEffect(EFFECT_OP.HAPTIC, 12n, 'heavy'), /6:12:0:$/);
    assert.deepEqual(hapticsTriggered, ['heavy']);

    // Verify pending sleepMs timer is cleanly cancelled on dispose() without firing into disposed client
    session.sendNamed(99, encodeEffectRequest(EFFECT_OP.SLEEP_MS, 99n, '60000'));
    const responsesBeforeDispose = session.stats.effectResponses;
    session.dispose();
    assert.equal(session.stats.effectResponses, responsesBeforeDispose);
  });

  test('sleep preserves long Nat durations across bounded browser timer chunks', async () => {
    const tasks = [];
    const session = new LakeportSession({
      client: attachRuntime(await makeStatefulWasmFactory({ titlePrefix: 'long-sleep', strictLeanAckZero: true })()),
      schedule: (run, ms) => tasks.push({ run, ms }),
    });
    session.start();
    session.sendNamed(99, encodeEffectRequest(EFFECT_OP.SLEEP_MS, 70n, '2147483654'));
    assert.equal(tasks.length, 1);
    assert.equal(tasks[0].ms, 2147483647);
    assert.equal(session.stats.effectResponses, 0);
    tasks.shift().run();
    assert.equal(tasks[0].ms, 7);
    assert.equal(session.stats.effectResponses, 0);
    tasks.shift().run();
    assert.equal(session.stats.effectResponses, 1);
    assert.match(session.mirror.get(2).value, /4:70:0:$/);
    assert.equal(session.stats.refused, 0);
    session.dispose();
  });

  test('sends canonical Lean acknowledgements once without a refused compatibility probe', async () => {
    const strictFactory = makeStatefulWasmFactory({ titlePrefix: 'strict', strictLeanAckZero: true });
    const session = new LakeportSession({ client: attachRuntime(await strictFactory()), config: { kvStore: new Map() } });
    session.start();

    session.sendNamed(99, encodeEffectRequest(EFFECT_OP.KV_SET, 50n, 'k1', 'v1'));
    await waitUntil(() => session.stats.effectResponses === 1);
    assert.match(session.mirror.get(2).value, /3:50:0:k1$/);
    assert.equal(session.stats.refused, 0);

    session.sendNamed(99, encodeEffectRequest(EFFECT_OP.KV_GET, 51n, 'k1'));
    await waitUntil(() => session.stats.effectResponses === 2);
    assert.match(session.mirror.get(2).value, /2:51:1:v1$/);

    session.dispose();
  });
});

 test('WebSocket lifecycle, binary messages, offline guard and disposal', async () => {
  const sockets = [];
  const session = new LakeportSession({ client: attachRuntime(await makeStatefulWasmFactory({ titlePrefix: 'ws' })()),
    config: { wsFactory: (url, protocol) => {
      const ws = { url, protocol, readyState: 1, sent: [], send(p) { this.sent.push(p); }, close(...args) { this.closed = args; this.onclose?.({ code: 1000 }); } };
      sockets.push(ws); return ws;
    } } });
  session.start();
  const trigger = (op, id, a, b = '') => session.sendNamed(99, encodeEffectRequest(op, id, a, b));
  trigger(9, 21, 'wss://test/ws', 'chat');
  const ws = sockets[0]; ws.onopen();
  assert.match(session.mirror.get(2).value, /7:21:101:chat$/);
  ws.onmessage({ data: 'hello' });
  assert.match(session.mirror.get(2).value, /8:21:0:hello$/);
  ws.onmessage({ data: new TextEncoder().encode('world').buffer });
  assert.match(session.mirror.get(2).value, /15:21:0:d29ybGQ=$/);
  trigger(10, 22, '21', 'out');
  assert.deepEqual(ws.sent, ['out']);
  assert.match(session.mirror.get(2).value, /9:22:21:$/);
  trigger(11, 23, '21', 'bye');
  assert.match(session.mirror.get(2).value, /10:21:1000:bye$/);
  const count = session.stats.effectResponses; ws.onclose({ code: 1000 });
  assert.equal(session.stats.effectResponses, count);
  trigger(9, 24, 'wss://test/ws');
  session.dispose();
  const disposedCount = session.stats.effectResponses;
  sockets[1].onopen(); sockets[1].onmessage({ data: 'late' });
  assert.ok(sockets[1].closed);
  assert.equal(session.stats.effectResponses, disposedCount);
  const offline = new LakeportSession({ client: attachRuntime(await makeStatefulWasmFactory({ titlePrefix: 'offline' })()), config: { ssgOffline: true, wsFactory() { throw Error('network'); } } });
  offline.start(); offline.sendNamed(99, encodeEffectRequest(9, 1, '/ws'));
  assert.match(offline.mirror.get(2).value, /10:1:1001:ssg_offline$/); offline.dispose();
 });
 test('effect payloads preserve full UTF-8 past the former input cap and reject their explicit codec limit', () => {
  for (const tag of [1, 7, 8, 9, 10]) {
    const frame = encodeEffectResponse(tag, 1, 0, '🚀'.repeat(20000));
    assert.ok(frame.length > 65536);
    const payload = decodeEffectResponse(frame).payload;
    assert.equal(payload, '🚀'.repeat(20000));
    assert.ok(!payload.includes('�'));
  }
  assert.throws(() => reference.encodeDataPayload({moduleEpoch:1,code:boundMessages.EFFECT_RESP_CODE,term:W.Term.pair(W.Term.nat(1), W.Term.pair(W.Term.nat(1), W.Term.pair(W.Term.nat(0), W.Term.string('x'.repeat(EFFECT_LIMITS.maxBytes + 1)))))}, EFFECT_LIMITS), /tooLarge/);
  assert.throws(() => encodeEffectResponse(1, 1, 0, 'x'.repeat(EFFECT_LIMITS.maxBytes + 1)), /C refused/);
  for (const op of [9, 10, 11]) assert.equal(decodeEffectRequest(encodeEffectRequest(op, 1, 'a', 'b')).opTag, op);
 });

// Real adapter admission uses the current effect codec, independently of the synthetic session.
test('WebSocket spans cross 64 KiB intact and oversized close reasons fail explicitly', () => {
  const events = [], sockets = [];
  const adapter = new LegacyWebSockets({ encodeEffectResponse: boundMessages.encodeEffectResponse,
    createSocket: () => { const socket = { readyState: 1, bufferedAmount: 0, sent: [],
      send(value) { this.sent.push(value); }, close(code, reason) { this.closeArgs = [code, reason]; } };
      sockets.push(socket); return socket; },
    encodeBinary: value => Buffer.from(value).toString('base64'),
    decodeBinary: value => new Uint8Array(Buffer.from(value, 'base64')),
    emit: (...event) => events.push(event),
  });
  try {
    adapter.execute(9, 1, 'wss://example.test/ws'); const socket = sockets[0]; socket.onopen();
    const body = 'a'.repeat(100000) + '\0🚀';
    socket.onmessage({ data: body }); assert.deepEqual(events.at(-1), [8, 1, 0, body]);
    const binary = new Uint8Array(100001); binary[100000] = 255;
    socket.onmessage({ data: binary }); assert.equal(events.at(-1)[0], 15);
    assert.deepEqual(Buffer.from(events.at(-1)[3], 'base64'), Buffer.from(binary));
    adapter.execute(10, 2, '1', body); assert.deepEqual(socket.sent, [body]);
    adapter.execute(11, 3, '1', '🚀'.repeat(31));
    assert.deepEqual(events.at(-1), [10, 1, 1009, 'close_reason_too_large']);
    assert.deepEqual(socket.closeArgs, [4009, 'close_reason_too_large']);
  } finally { adapter.dispose(); }
});
