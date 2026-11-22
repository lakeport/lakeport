import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { M as boundMessages } from './fixtures/actual-codec.mjs';
const {
  EFFECT_RESPONSE_ID,
  EFFECT_OP,
  EFFECT_RESP,
  PLUGIN_ERROR_CODE,
  WirePack,
  escSeg,
  unescSeg,
  packPair,
  unpackPair,
  encodeHeaders,
  decodeHeaders,
  encodeEffectRequest,
  decodeEffectRequest,
  encodeEffectResponse,
  decodeEffectResponse,
} = boundMessages;
import {
  LakeportSession,
  mount,
  createPluginRegistry,
  PluginRegistry,
  NativeViewRegistry,
  createNativeViewRegistry,
} from '../web-runtime/boot.mjs';
import {
  DomRenderer,
  SVG_NS,
  SSG_ROUTE_ATTR,
  HYDRATED_ATTR,
  resolveImgSrc,
} from '../web-runtime/dom-renderer.mjs';
import {
  createDocument,
  parseHtmlInto,
  serializeChildren,
  renderRoute,
} from '../web-runtime/ssg-prerender.mjs';
import { modelAttachRuntime as attachRuntime } from './fixtures/actual-codec.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { W as W } from './fixtures/actual-codec.mjs';
import {dto,opRecord} from './fixtures/schema3.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';
import onDeviceAiPlugin from '../../lakeport-plugin-on-device-ai/native/web/on-device-ai.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ON_DEVICE_AI_MODULE_URL = pathToFileURL(
  join(HERE, '../../lakeport-plugin-on-device-ai/native/web/on-device-ai.mjs'),
).href;

/* -------------------------------------------------------------------------- */
/* Helpers: Synthetic per-instance ABI v5 model for effect & view testing        */
/* -------------------------------------------------------------------------- */

const element = (content, router = null, presentation=['',[],[]]) => decodeElementProps(dto(content,{router,presentation}));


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
 * Creates a harness session whose Lean-side state records every received `EFFECT_RESPONSE_ID` (5)
 * into `responses` and releases any command bytes sent via `session.sendNamed(99, cmdBytes)`.
 */
async function createEffectHarness({ config = {}, pluginRegistry = null, plugins = null, initView = null, refuseEffects = false, checkpoint = false, deferStart = false } = {}) {
  const responses = [];
  const epoch = { owner: 42, lifetime: 1, reload: 1 };
  const factory = async () => attachRuntime(createMockRuntime({
    root: {
      ...(checkpoint ? {
        checkpoint: () => Uint8Array.of(1), // Unit model domain, explicit version marker.
        restore: (bytes,reload) => bytes.length===1&&bytes[0]===1 ? {commit:0,heldQueue:null,reload} : null,
      } : {}),
      create() {
        return { ok: true, ctx: { commit: 0, heldQueue: null } };
      },
      step(ctx, reqBytes) {
        const req = W.decodeRequest2(reqBytes);
        const epoch = {owner:42,lifetime:1,reload:ctx.reload??1};
        const p = req.payload;
        const next = { ...ctx };

        if (p.type === 'initialize') {
          next.commit = 1;
          next.heldQueue = initView?.commands ?? [];
          const defaultOps = [
            { type: 'createElement', id: 1, props: element([0, 0], ['/', false]) },
            { type: 'createText', id: 2, value: 'ready' },
            { type: 'place', id: 1, parent: null, index: 0 },
            { type: 'place', id: 2, parent: 1, index: 0 },
          ];

          const pkt = buildInstalledPacket({
            epoch,
            inboundSeq: req.transportSeq,
            commit: next.commit,
            ops: initView?.ops ?? defaultOps,
            heldSummary: {commitId:next.commit,count:next.heldQueue.length},
            heldImages: next.heldQueue,
          });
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
          });
          return { next, kind: 3, ...pkt };
        }

        if (p.type === 'named' && p.messageId === 99) {
          if (refuseEffects) {
            return { next: ctx, kind: 2, pub: W.encodeRejectX([1, 2, 0, 0]), held: new Uint8Array(0) };
          }
          next.commit++;
          const cmd = p.bytes.slice();
          next.heldQueue = [cmd];
          const pkt = buildInstalledPacket({
            epoch,
            inboundSeq: req.transportSeq,
            commit: next.commit,
            phase: 'awaitAck',
            heldSummary: { commitId: next.commit, count: 1 },
            heldImages: [cmd],
          });
          return { next, kind: 3, ...pkt };
        }

        if (p.type === 'named' && p.messageId === EFFECT_RESPONSE_ID) {
          const dec = decodeEffectResponse(p.bytes);
          if (!dec) {
            return { next: ctx, kind: 2, pub: W.encodeRejectX([1, 2, 0, 0]), held: new Uint8Array(0) };
          }
          responses.push(dec);
          next.commit++;
          const ops = initView ? [] : [{ type: 'setText', id: 2, value: `${dec.respTag}:${dec.reqId}:${dec.statusOrFound}:${dec.payload}` }];
          const pkt = buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit, ops });
          return { next, kind: 3, ...pkt };
        }

        return {
          next,
          kind: 3,
          ...buildInstalledPacket({ epoch, inboundSeq: req.transportSeq, commit: next.commit, outcome: 'noCommit' }),
        };
      },
    },
  }));

  const client = attachRuntime(await factory());
  const session = new LakeportSession({ client, config, pluginRegistry, plugins });
  if(!deferStart)session.start();
  const emitReq = (opTag, reqId, arg1 = '', arg2 = '') =>
    session.sendNamed(99, encodeEffectRequest(opTag, reqId, arg1, arg2));
  return { session, responses, emitReq, factory };
}

async function waitUntil(pred, timeoutMs = 2000) {
  const deadline = Date.now() + timeoutMs;
  while (!pred()) {
    if (Date.now() > deadline) throw new Error('waitUntil timed out');
    await new Promise(r => setTimeout(r, 5));
  }
}

/* ========================================================================== */
/* 1. WirePack & Extended Effect Codec (tags 12..18 / responses 11..18)       */
/* ========================================================================== */

describe('WirePack & Extended Effect Wire Codec', () => {
  test('round-trips arbitrary segments, pairs, and header lists with |, \\, and \\p escapes', () => {
    const trickyStrings = [
      '',
      '|',
      '\\',
      '\\p',
      '\\\\',
      'a|b\\c\\pd|e\\\\f',
      'Bearer eyJ|tok\\123\\p456',
      'multi\nline\r\nvalue|with\\pipes|and🚀emoji',
    ];

    for (const a of trickyStrings) {
      assert.deepEqual(unescSeg(escSeg(a), true), [a, '']);
      for (const b of trickyStrings) {
        assert.deepEqual(unpackPair(packPair(a, b), true), [a, b]);
        assert.deepEqual(WirePack.unpackPair(WirePack.packPair(a, b)), [a, b]);
      }
    }

    const headers = [
      ['Content-Type', 'application/json; charset=utf-8'],
      ['X-Pipe-Header', 'left|right\\slash\\pliteral'],
      ['X-Empty', ''],
      ['X-Unicode', 'λ-lakeport-✦'],
    ];
    const encoded = encodeHeaders(headers);
    assert.deepEqual(decodeHeaders(encoded, true), headers);

    // Strict mode rejects unterminated / malformed escapes cleanly
    assert.equal(unescSeg('missing-pipe', true), null);
    assert.equal(unescSeg('dangling\\', true), null);
    assert.equal(unescSeg('bad\\xescape|rest', true), null);
    assert.equal(decodeHeaders('key-only|', true), null);
  });

  test('round-trips outbound effect requests 12..18 and rejects malformed packed payloads', () => {
    const reqCases = [
      [EFFECT_OP.HTTP_REQUEST, 101n, packPair('PATCH', 'https://api.example/v1/items/7'), packPair(encodeHeaders([['X-Trace', 'a|b']]), '{"ok":true}')],
      [EFFECT_OP.HTTP_STREAM, 102n, packPair('POST', 'https://api.example/sse'), packPair(encodeHeaders([['Accept', 'text/event-stream']]), '{"prompt":"hi"}')],
      [EFFECT_OP.HTTP_CANCEL, 103n, '102', ''],
      [EFFECT_OP.WS_SEND_BYTES, 104n, '21', 'AAECAwQ='],
      [EFFECT_OP.PLUGIN_INVOKE, 105n, packPair('dev.lakeport.on-device-ai', 'summarize'), packPair('2', 'Hello world')],
      [EFFECT_OP.PLUGIN_SUBSCRIBE, 106n, packPair('dev.lakeport.on-device-ai', 'streamPrompt'), 'Explain Lean 4'],
      [EFFECT_OP.PLUGIN_UNSUBSCRIBE, 107n, '106', ''],
    ];

    for (const [opTag, reqId, arg1, arg2] of reqCases) {
      const bytes = encodeEffectRequest(opTag, reqId, arg1, arg2);
      const dec = decodeEffectRequest(bytes);
      assert.deepEqual(dec, { opTag, reqId, arg1, arg2 });
    }

    // Structural validation matches Types.lean
    assert.equal(decodeEffectRequest(encodeEffectRequest(EFFECT_OP.HTTP_REQUEST, 1n, 'unpacked-arg1', packPair('', ''))), null);
    assert.equal(decodeEffectRequest(encodeEffectRequest(EFFECT_OP.HTTP_CANCEL, 1n, 'not-a-nat', '')), null);
    assert.equal(decodeEffectRequest(encodeEffectRequest(EFFECT_OP.HTTP_CANCEL, 1n, '42', 'unexpected-arg2')), null);
    assert.equal(decodeEffectRequest(encodeEffectRequest(EFFECT_OP.PLUGIN_INVOKE, 1n, 'no-pipe-delimiter', '{}')), null);
    assert.equal(decodeEffectRequest(encodeEffectRequest(EFFECT_OP.PLUGIN_UNSUBSCRIBE, 1n, '99', 'extra')), null);
  });

  test('round-trips inbound effect responses 11..18', () => {
    const respCases = [
      [EFFECT_RESP.HTTP_RESPONSE, 11n, 201, packPair(encodeHeaders([['etag', 'W/"1|2"']]), '{"id":9}')],
      [EFFECT_RESP.HTTP_STREAM_CHUNK, 12n, 0, 'event: token\ndata: hello'],
      [EFFECT_RESP.HTTP_STREAM_END, 12n, 200, ''],
      [EFFECT_RESP.HTTP_CANCELLED, 13n, 12, ''],
      [EFFECT_RESP.WS_BINARY, 21n, 3, 'd29ybGQ='],
      [EFFECT_RESP.PLUGIN_RESULT, 30n, 0, packPair('web-builtin-ai', 'Summary text')],
      [EFFECT_RESP.PLUGIN_ERROR, 31n, PLUGIN_ERROR_CODE.UNSUPPORTED_PLATFORM, 'UNSUPPORTED_PLATFORM: unknown'],
      [EFFECT_RESP.PLUGIN_EVENT, 32n, 4, packPair('0', 'delta')],
    ];

    for (const [respTag, reqId, statusOrFound, payload] of respCases) {
      const bytes = encodeEffectResponse(respTag, reqId, statusOrFound, payload);
      assert.deepEqual(decodeEffectResponse(bytes), { respTag, reqId, statusOrFound, payload });
    }
  });
});

/* ========================================================================== */
/* 2. Transports: HTTP Request, SSE / Chunked Stream, Cancel & Binary WS      */
/* ========================================================================== */

describe('Transports Host Dispatcher (HTTP Request/Stream/Cancel & Binary WS)', () => {
  test('executes httpRequest (PUT, PATCH, DELETE) with custom request and response headers', async () => {
    const calls = [];
    const fetchImpl = async (url, init) => {
      calls.push({ url, method: init.method, headers: init.headers, body: init.body });
      return {
        status: init.method === 'DELETE' ? 204 : 200,
        headers: new Map([
          ['content-type', 'application/json'],
          ['x-echo-method', init.method],
          ['x-pipe-meta', 'k1|v1\\k2'],
        ]),
        async text() {
          return init.method === 'DELETE' ? '' : JSON.stringify({ method: init.method, received: init.body });
        },
      };
    };

    const { session, responses, emitReq } = await createEffectHarness({ config: { fetchImpl } });

    emitReq(
      EFFECT_OP.HTTP_REQUEST,
      1n,
      packPair('PUT', 'https://api.example/doc/1'),
      packPair(encodeHeaders([['Authorization', 'Bearer tok|1'], ['Content-Type', 'application/json']]), '{"title":"A"}'),
    );
    emitReq(
      EFFECT_OP.HTTP_REQUEST,
      2n,
      packPair('PATCH', 'https://api.example/doc/1'),
      packPair(encodeHeaders([['If-Match', '"v1"']]), '{"title":"B"}'),
    );
    emitReq(
      EFFECT_OP.HTTP_REQUEST,
      3n,
      packPair('DELETE', 'https://api.example/doc/1'),
      packPair(encodeHeaders([['X-Confirm', '1']]), ''),
    );

    await waitUntil(() => responses.length === 3);
    assert.deepEqual(calls.map(c => c.method), ['PUT', 'PATCH', 'DELETE']);
    assert.equal(calls[0].headers.Authorization, 'Bearer tok|1');
    assert.equal(calls[2].body, undefined);

    const putResp = responses.find(r => r.reqId === 1n);
    assert.equal(putResp.respTag, EFFECT_RESP.HTTP_RESPONSE);
    assert.equal(putResp.statusOrFound, 200);
    const [putHsStr, putBody] = unpackPair(putResp.payload, true);
    const putHeaders = Object.fromEntries(decodeHeaders(putHsStr, true));
    assert.equal(putHeaders['x-echo-method'], 'PUT');
    assert.equal(putHeaders['x-pipe-meta'], 'k1|v1\\k2');
    assert.deepEqual(JSON.parse(putBody), { method: 'PUT', received: '{"title":"A"}' });

    const delResp = responses.find(r => r.reqId === 3n);
    assert.equal(delResp.statusOrFound, 204);
    const [, delBody] = unpackPair(delResp.payload, true);
    assert.equal(delBody, '');

    session.dispose();
  });

  test('streams SSE event blocks (including split CRLF across chunks) and raw UTF-8 chunked responses', async () => {
    const enc = new TextEncoder();
    const fetchImpl = async url => {
      if (url.endsWith('/sse')) {
        const chunks = [
          enc.encode('event: delta\r\ndata: hello\r'),
          enc.encode('\n\r\nevent: delta\ndata: world\n\ndata: final\r\n\r\n'),
        ];
        let idx = 0;
        return {
          status: 200,
          headers: [['Content-Type', 'text/event-stream; charset=utf-8']],
          body: {
            getReader() {
              return {
                async read() {
                  if (idx >= chunks.length) return { done: true, value: undefined };
                  return { done: false, value: chunks[idx++] };
                },
              };
            },
          },
        };
      }
      // Raw chunked stream splitting a 4-byte emoji ('🚀' = F0 9F 9A 80) across two chunks
      const rocket = enc.encode('A🚀B');
      const rawChunks = [rocket.subarray(0, 3), rocket.subarray(3)];
      let rIdx = 0;
      return {
        status: 206,
        headers: [['Content-Type', 'application/octet-stream']],
        body: {
          getReader() {
            return {
              async read() {
                if (rIdx >= rawChunks.length) return { done: true, value: undefined };
                return { done: false, value: rawChunks[rIdx++] };
              },
            };
          },
        },
      };
    };

    const { session, responses, emitReq } = await createEffectHarness({ config: { fetchImpl } });

    emitReq(EFFECT_OP.HTTP_STREAM, 10n, packPair('GET', 'https://api.example/sse'), packPair('', ''));
    await waitUntil(() => responses.some(r => r.reqId === 10n && r.respTag === EFFECT_RESP.HTTP_STREAM_END));

    const sseResps = responses.filter(r => r.reqId === 10n);
    assert.deepEqual(sseResps, [
      { respTag: EFFECT_RESP.HTTP_STREAM_CHUNK, reqId: 10n, statusOrFound: 0, payload: 'event: delta\ndata: hello' },
      { respTag: EFFECT_RESP.HTTP_STREAM_CHUNK, reqId: 10n, statusOrFound: 1, payload: 'event: delta\ndata: world' },
      { respTag: EFFECT_RESP.HTTP_STREAM_CHUNK, reqId: 10n, statusOrFound: 2, payload: 'data: final' },
      { respTag: EFFECT_RESP.HTTP_STREAM_END, reqId: 10n, statusOrFound: 200, payload: '' },
    ]);

    emitReq(EFFECT_OP.HTTP_STREAM, 11n, packPair('GET', 'https://api.example/raw'), packPair('', ''));
    await waitUntil(() => responses.some(r => r.reqId === 11n && r.respTag === EFFECT_RESP.HTTP_STREAM_END));

    const rawChunks = responses.filter(r => r.reqId === 11n && r.respTag === EFFECT_RESP.HTTP_STREAM_CHUNK);
    assert.equal(rawChunks.map(c => c.payload).join(''), 'A🚀B');
    const rawEnd = responses.find(r => r.reqId === 11n && r.respTag === EFFECT_RESP.HTTP_STREAM_END);
    assert.equal(rawEnd.statusOrFound, 206);
    assert.equal(rawEnd.payload, '');

    session.dispose();
  });

  test('cancels in-flight httpStream and httpRequest via httpCancel and AbortController without late emissions', async () => {
    let streamSignal = null;
    let readerCancelled = false;
    let releaseSecondRead = null;
    let reqSignal = null;

    const fetchImpl = async (url, init) => {
      if (url.endsWith('/hang-stream')) {
        streamSignal = init.signal;
        let step = 0;
        return {
          status: 200,
          headers: [['content-type', 'text/event-stream']],
          body: {
            getReader() {
              return {
                async read() {
                  step++;
                  if (step === 1) {
                    return { done: false, value: new TextEncoder().encode('data: first\n\n') };
                  }
                  return await new Promise(resolve => {
                    releaseSecondRead = () => resolve({ done: false, value: new TextEncoder().encode('data: late\n\n') });
                  });
                },
                async cancel() {
                  readerCancelled = true;
                  releaseSecondRead?.();
                  throw new Error('Underlying stream cleanup failed');
                },
              };
            },
          },
        };
      }
      reqSignal = init.signal;
      return await new Promise((_resolve, reject) => {
        init.signal?.addEventListener('abort', () => reject(new Error('Aborted')));
      });
    };

    const { session, responses, emitReq } = await createEffectHarness({ config: { fetchImpl } });

    emitReq(EFFECT_OP.HTTP_STREAM, 50n, packPair('GET', 'https://api.example/hang-stream'), packPair('', ''));
    await waitUntil(() => responses.some(r => r.reqId === 50n && r.respTag === EFFECT_RESP.HTTP_STREAM_CHUNK));

    emitReq(EFFECT_OP.HTTP_REQUEST, 51n, packPair('POST', 'https://api.example/hang-req'), packPair('', 'body'));
    await waitUntil(() => reqSignal !== null);

    emitReq(EFFECT_OP.HTTP_CANCEL, 52n, '50', '');
    emitReq(EFFECT_OP.HTTP_CANCEL, 53n, '51', '');

    await waitUntil(() =>
      responses.some(r => r.reqId === 52n && r.respTag === EFFECT_RESP.HTTP_CANCELLED) &&
      responses.some(r => r.reqId === 53n && r.respTag === EFFECT_RESP.HTTP_CANCELLED)
    );

    assert.equal(streamSignal.aborted, true);
    assert.equal(readerCancelled, true);
    assert.equal(reqSignal.aborted, true);

    await new Promise(r => setTimeout(r, 25));
    // Neither stream 50 nor request 51 may emit late chunks, streamEnd, or error responses after cancel
    assert.equal(responses.filter(r => r.reqId === 50n).length, 1);
    assert.equal(responses.filter(r => r.reqId === 51n).length, 0);
    assert.deepEqual(responses.find(r => r.reqId === 52n), {
      respTag: EFFECT_RESP.HTTP_CANCELLED,
      reqId: 52n,
      statusOrFound: 50,
      payload: '',
    });

    session.dispose();
  });

  test('disposal suppresses late stream responses even when reader cancellation rejects', async () => {
    let releaseRead;
    let cancelled = false;
    let signal;
    const fetchImpl = async (_url, init) => {
      signal = init.signal;
      return {
        status: 200, headers: [],
        body: { getReader: () => ({
          read: () => new Promise(resolve => { releaseRead = resolve; }),
          async cancel() {
            cancelled = true;
            releaseRead({ done: false, value: new TextEncoder().encode('late') });
            throw new Error('Underlying stream cleanup failed');
          },
        }) },
      };
    };
    const { session, responses, emitReq } = await createEffectHarness({ config: { fetchImpl } });
    emitReq(EFFECT_OP.HTTP_STREAM, 54n, packPair('GET', 'https://api.example/dispose'), packPair('', ''));
    await waitUntil(() => releaseRead !== undefined);
    session.dispose();
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.equal(cancelled, true);
    assert.equal(signal.aborted, true);
    assert.deepEqual(responses, []);
  });

  test('sends and receives binary WebSocket frames (wsSendBytes + wsBinary) alongside text frames', async () => {
    const sockets = [];
    const { session, responses, emitReq } = await createEffectHarness({
      config: {
        wsFactory(url, protocol) {
          const ws = {
            url,
            protocol,
            readyState: 1,
            sent: [],
            send(frame) { this.sent.push(frame); },
            close() { this.readyState = 3; },
          };
          sockets.push(ws);
          return ws;
        },
      },
    });

    emitReq(EFFECT_OP.WS_CONNECT, 7n, 'wss://rt.example/bin', 'v1');
    const ws = sockets[0];
    ws.onopen();

    // Send binary bytes [0, 1, 2, 253, 254, 255] -> base64 "AAEC/f7/"
    emitReq(EFFECT_OP.WS_SEND_BYTES, 8n, '7', 'AAEC/f7/');
    assert.equal(ws.sent.length, 1);
    assert.ok(ws.sent[0] instanceof Uint8Array);
    assert.deepEqual([...ws.sent[0]], [0, 1, 2, 253, 254, 255]);
    assert.deepEqual(responses.find(r => r.reqId === 8n), {
      respTag: EFFECT_RESP.WS_SENT,
      reqId: 8n,
      statusOrFound: 7,
      payload: '',
    });

    // Inbound subarray view (non-zero byteOffset) + ArrayBuffer + text frame
    const backing = Uint8Array.of(99, 0xde, 0xad, 0xbe, 0xef, 88);
    ws.onmessage({ data: backing.subarray(1, 5) });
    ws.onmessage({ data: 'plain-text' });
    ws.onmessage({ data: Uint8Array.of(1, 2, 3).buffer });

    const binFrames = responses.filter(r => r.respTag === EFFECT_RESP.WS_BINARY);
    const txtFrames = responses.filter(r => r.respTag === EFFECT_RESP.WS_MESSAGE);
    assert.deepEqual(binFrames, [
      { respTag: EFFECT_RESP.WS_BINARY, reqId: 7n, statusOrFound: 0, payload: '3q2+7w==' },
      { respTag: EFFECT_RESP.WS_BINARY, reqId: 7n, statusOrFound: 1, payload: 'AQID' },
    ]);
    assert.deepEqual(txtFrames, [
      { respTag: EFFECT_RESP.WS_MESSAGE, reqId: 7n, statusOrFound: 0, payload: 'plain-text' },
    ]);

    session.dispose();
  });
});

/* ========================================================================== */
/* 3. Capacitor/Expo-Style Plugin Host & Real @lakeport/on-device-ai Bridge   */
/* ========================================================================== */

describe('Capacitor/Expo-Style Plugin Host & @lakeport/on-device-ai', () => {
  test('HMR refuses in-flight native invocations and leaves the current instance active', async () => {
    for (const rejectCall of [false, true]) {
      let settle;
      const plugin = {
        id: 'dev.test.slow',
        methods: { wait: () => new Promise((resolve, reject) => {
          settle = () => rejectCall ? reject(new Error('old failure')) : resolve('old result');
        }) },
      };
      const old = await createEffectHarness({ plugins: [plugin] });
      old.emitReq(EFFECT_OP.PLUGIN_INVOKE, 60n, packPair(plugin.id, 'wait'), '');
      await waitUntil(() => settle !== undefined);
      const next = await createEffectHarness({ refuseEffects: true });
      next.session.dispose();
      const client = old.session.client, epoch = old.session.hostEpoch;
      const swapped = await old.session.hotSwapWasm(next.factory);
      assert.equal(swapped.ok, false);
      assert.match(swapped.error.message, /quiescent effects/);
      assert.equal(old.session.client, client); assert.equal(old.session.hostEpoch, epoch);
      settle();
      await waitUntil(() => old.responses.length===1);
      assert.equal(old.responses[0].reqId,60n);
      assert.deepEqual(next.responses, [], 'refused candidate must receive no invocation response');
      assert.equal(old.session.terminal, null);
      old.session.dispose();
    }
  });

  test('checkpoint HMR refuses candidate initialization commands without executing or replaying them',async()=>{
    let calls=0;const plugin={id:'dev.test.init',methods:{run(){calls++;return 'unexpected';}}};
    const old=await createEffectHarness({checkpoint:true,plugins:[plugin]});
    const command=encodeEffectRequest(EFFECT_OP.PLUGIN_INVOKE,77n,packPair(plugin.id,'run'),'');
    const next=await createEffectHarness({checkpoint:true,deferStart:true,initView:{commands:[command]}});
    next.session.dispose();
    const client=old.session.client,epoch=old.session.hostEpoch;
    const result=await old.session.hotSwapWasm(next.factory);
    assert.equal(result.ok,false);assert.match(result.error.message,/candidate effects require explicit reconciliation/);
    assert.equal(old.session.client,client);assert.equal(old.session.hostEpoch,epoch);
    assert.equal(old.session.terminal,null);assert.equal(calls,0);assert.deepEqual(old.responses,[]);
    assert.equal(old.session.send({type:'drain'}).class,'installed');old.session.dispose();
  });

  test('returns deterministic UNSUPPORTED_PLATFORM (0) and NOT_IMPLEMENTED (1) for missing plugins/methods', async () => {
    const registry = createPluginRegistry();
    registry.register(onDeviceAiPlugin);

    const { session, responses, emitReq } = await createEffectHarness({ pluginRegistry: registry });

    emitReq(EFFECT_OP.PLUGIN_INVOKE, 1n, packPair('dev.lakeport.unknown-plugin', 'ping'), '{}');
    emitReq(EFFECT_OP.PLUGIN_SUBSCRIBE, 2n, packPair('dev.lakeport.unknown-plugin', 'events'), '{}');
    emitReq(EFFECT_OP.PLUGIN_INVOKE, 3n, packPair('dev.lakeport.on-device-ai', 'nonExistentMethod'), '{}');
    emitReq(EFFECT_OP.PLUGIN_SUBSCRIBE, 4n, packPair('dev.lakeport.on-device-ai', 'nonExistentStream'), '{}');

    await waitUntil(() => responses.length === 4);

    assert.deepEqual(responses.find(r => r.reqId === 1n), {
      respTag: EFFECT_RESP.PLUGIN_ERROR,
      reqId: 1n,
      statusOrFound: PLUGIN_ERROR_CODE.UNSUPPORTED_PLATFORM,
      payload: 'UNSUPPORTED_PLATFORM: dev.lakeport.unknown-plugin',
    });
    assert.deepEqual(responses.find(r => r.reqId === 2n), {
      respTag: EFFECT_RESP.PLUGIN_ERROR,
      reqId: 2n,
      statusOrFound: PLUGIN_ERROR_CODE.UNSUPPORTED_PLATFORM,
      payload: 'UNSUPPORTED_PLATFORM: dev.lakeport.unknown-plugin',
    });
    assert.deepEqual(responses.find(r => r.reqId === 3n), {
      respTag: EFFECT_RESP.PLUGIN_ERROR,
      reqId: 3n,
      statusOrFound: PLUGIN_ERROR_CODE.NOT_IMPLEMENTED,
      payload: 'NOT_IMPLEMENTED: dev.lakeport.on-device-ai.nonExistentMethod',
    });
    assert.deepEqual(responses.find(r => r.reqId === 4n), {
      respTag: EFFECT_RESP.PLUGIN_ERROR,
      reqId: 4n,
      statusOrFound: PLUGIN_ERROR_CODE.NOT_IMPLEMENTED,
      payload: 'NOT_IMPLEMENTED: dev.lakeport.on-device-ai.nonExistentStream',
    });

    session.dispose();
  });

  test('executes real on-device-ai.mjs methods & streams (both unavailable fallback and Built-in AI mock + unsubscribe)', async () => {
    const prevLM = globalThis.LanguageModel;
    const prevAI = globalThis.ai;
    const prevSum = globalThis.Summarizer;
    delete globalThis.LanguageModel;
    delete globalThis.ai;
    delete globalThis.Summarizer;

    try {
      const registry = createPluginRegistry();
      registry.register(onDeviceAiPlugin);
      const { session, responses, emitReq } = await createEffectHarness({ pluginRegistry: registry });

      // 1. Without browser Built-in AI: availability reports unavailable; summarize & streamPrompt return UNAVAILABLE (4)
      emitReq(EFFECT_OP.PLUGIN_INVOKE, 10n, packPair('dev.lakeport.on-device-ai', 'availability'), '');
      emitReq(EFFECT_OP.PLUGIN_INVOKE, 11n, packPair('dev.lakeport.on-device-ai', 'summarize'), packPair('2', 'Test text'));
      emitReq(EFFECT_OP.PLUGIN_INVOKE, 12n, packPair('dev.lakeport.on-device-ai', 'summarize'), packPair('not-int', 'Test'));
      emitReq(EFFECT_OP.PLUGIN_SUBSCRIBE, 13n, packPair('dev.lakeport.on-device-ai', 'streamPrompt'), 'Hello');

      await waitUntil(() => responses.length === 4);

      assert.equal(responses.find(r => r.reqId === 10n).respTag, EFFECT_RESP.PLUGIN_RESULT);
      assert.equal(
        responses.find(r => r.reqId === 10n).payload,
        packPair('0', packPair('unavailable', packPair('0', 'Browser on-device LanguageModel is not ready'))),
      );
      assert.equal(responses.find(r => r.reqId === 11n).respTag, EFFECT_RESP.PLUGIN_ERROR);
      assert.equal(responses.find(r => r.reqId === 11n).statusOrFound, PLUGIN_ERROR_CODE.UNAVAILABLE);
      assert.equal(responses.find(r => r.reqId === 12n).statusOrFound, PLUGIN_ERROR_CODE.INVALID_ARGS);
      assert.equal(responses.find(r => r.reqId === 13n).statusOrFound, PLUGIN_ERROR_CODE.UNAVAILABLE);

      // 2. Install mocked Built-in AI LanguageModel with streaming support + controlled pause for unsubscribe test
      let releaseStreamTail = null;
      globalThis.LanguageModel = {
        async availability() { return 'available'; },
        async create() {
          return {
            async prompt(text) {
              return `Summary(${text.split('\n').pop()})`;
            },
            async *promptStreaming(promptText) {
              yield `chunk1:${promptText}`;
              yield 'chunk2';
              if (promptText === 'hold') {
                await new Promise(r => { releaseStreamTail = r; });
                yield 'after-unsub';
              }
            },
            destroy() {},
          };
        },
      };

      emitReq(EFFECT_OP.PLUGIN_INVOKE, 20n, packPair('dev.lakeport.on-device-ai', 'availability'), '');
      emitReq(EFFECT_OP.PLUGIN_INVOKE, 21n, packPair('dev.lakeport.on-device-ai', 'summarize'), packPair('2', 'Lean 4 rocks'));
      emitReq(EFFECT_OP.PLUGIN_SUBSCRIBE, 22n, packPair('dev.lakeport.on-device-ai', 'streamPrompt'), 'go');

      await waitUntil(() =>
        responses.some(r => r.reqId === 20n) &&
        responses.some(r => r.reqId === 21n) &&
        responses.filter(r => r.reqId === 22n).length === 3
      );

      assert.equal(
        responses.find(r => r.reqId === 20n).payload,
        packPair('1', packPair('web-builtin-ai', packPair('1', 'Web LanguageModel'))),
      );
      assert.equal(
        responses.find(r => r.reqId === 21n).payload,
        packPair('web-builtin-ai', 'Summary(Lean 4 rocks)'),
      );
      assert.deepEqual(
        responses.filter(r => r.reqId === 22n),
        [
          { respTag: EFFECT_RESP.PLUGIN_EVENT, reqId: 22n, statusOrFound: 0, payload: packPair('0', 'chunk1:go') },
          { respTag: EFFECT_RESP.PLUGIN_EVENT, reqId: 22n, statusOrFound: 1, payload: packPair('0', 'chunk2') },
          { respTag: EFFECT_RESP.PLUGIN_EVENT, reqId: 22n, statusOrFound: 2, payload: packPair('1', '') },
        ],
      );

      // 3. Subscribe & unsubscribe mid-stream -> stops delivering subsequent pluginEvent frames
      emitReq(EFFECT_OP.PLUGIN_SUBSCRIBE, 23n, packPair('dev.lakeport.on-device-ai', 'streamPrompt'), 'hold');
      await waitUntil(() => responses.filter(r => r.reqId === 23n).length === 2);
      emitReq(EFFECT_OP.PLUGIN_UNSUBSCRIBE, 24n, '23', '');
      await waitUntil(() => responses.some(r => r.reqId === 24n));
      releaseStreamTail?.();
      await new Promise(r => setTimeout(r, 20));

      assert.equal(responses.filter(r => r.reqId === 23n).length, 2);
      assert.deepEqual(responses.find(r => r.reqId === 24n), {
        respTag: EFFECT_RESP.PLUGIN_RESULT,
        reqId: 24n,
        statusOrFound: 0,
        payload: '',
      });

      session.dispose();
    } finally {
      if (prevLM === undefined) delete globalThis.LanguageModel; else globalThis.LanguageModel = prevLM;
      if (prevAI === undefined) delete globalThis.ai; else globalThis.ai = prevAI;
      if (prevSum === undefined) delete globalThis.Summarizer; else globalThis.Summarizer = prevSum;
    }
  });
});

/* ========================================================================== */
/* 4. Media (<img>), <native-view>, and Full Inline <svg> in DOM + SSG        */
/* ========================================================================== */

describe('First-class <img>, <native-view>, and Complete Inline <svg> (DOM + SSG + Hydration)', () => {
  test('renders <img> with asset resolution, alt, object-fit, dimensions, loading, and hydrates with 0 creates', () => {
    assert.equal(resolveImgSrc('hero.webp'), '/assets/hero.webp');
    assert.equal(resolveImgSrc('assets/banner.png'), '/assets/banner.png');
    assert.equal(resolveImgSrc('/static/logo.svg'), '/static/logo.svg');
    assert.equal(resolveImgSrc('https://cdn.example/pic.jpg'), 'https://cdn.example/pic.jpg');
    assert.equal(resolveImgSrc('data:image/gif;base64,R0lGODlhAQABAAAAACw='), 'data:image/gif;base64,R0lGODlhAQABAAAAACw=');

    const doc = createDocument();
    const container = doc.createElement('div');
    doc.body.appendChild(container);
    const renderer = new DomRenderer(container, { document: doc });

    const applied = [
      { op: { type: 'createElement', id: 1, props: element([0, 0], ['/', false]) }, removed: null },
      { op: { type: 'createElement', id: 2, props: element([3, ["hero.webp", "Mountain lake at sunrise", 1, "640", "100%", 1, 2]]) }, removed: null },
      { op: { type: 'place', id: 1, parent: null, index: 0 }, removed: null },
      { op: { type: 'place', id: 2, parent: 1, index: 0 }, removed: null },
    ];
    const presentations={"1": ["media-card", [], []], "2": ["hero-img", [], []]};
    for(const {op} of applied){if(op.props&&presentations[op.id]){const p=[...op.props.wire];p[6]=presentations[op.id];op.props=decodeElementProps(p);}}


    renderer.commit(applied);
    const imgEl = renderer.element(2);
    assert.equal(imgEl.localName, 'img');
    assert.equal(imgEl.getAttribute('src'), '/assets/hero.webp');
    assert.equal(imgEl.getAttribute('alt'), 'Mountain lake at sunrise');
    assert.equal(imgEl.style.getPropertyValue('width'), '640');
    assert.equal(imgEl.getAttribute('height'), null);
    assert.equal(imgEl.style.getPropertyValue('object-fit'), 'cover');
    assert.equal(imgEl.style.getPropertyValue('height'), '100%');
    assert.equal(imgEl.getAttribute('loading'), 'lazy');
    assert.equal(imgEl.getAttribute('decoding'), 'async');

    // SSG serialize -> parse -> hydrate with 0 newly created elements
    const ssgHtml = serializeChildren(container);
    assert.match(ssgHtml, /<img\b[^>]*\bsrc="\/assets\/hero\.webp"/);
    assert.ok(!ssgHtml.includes('</img>'));

    const doc2 = createDocument();
    const ssgRoot = doc2.createElement('div');
    ssgRoot.setAttribute(SSG_ROUTE_ATTR, '/');
    doc2.body.appendChild(ssgRoot);
    parseHtmlInto(ssgRoot, ssgHtml);

    const clientRenderer = new DomRenderer(ssgRoot, { document: doc2 });
    const hyd = clientRenderer.commit(applied);
    assert.equal(hyd.created, 0);
    assert.equal(hyd.hydrated, 2);
    assert.equal(ssgRoot.getAttribute(HYDRATED_ATTR), '/');
    assert.equal(clientRenderer.element(2).getAttribute('src'), '/assets/hero.webp');
    assert.equal(clientRenderer.element(2).style.getPropertyValue('object-fit'), 'cover');
  });

  test('renders <native-view> with real dev.lakeport.on-device-ai.badge mount/update/unmount AND unregistered fallback children', () => {
    const nativeViews = createNativeViewRegistry();
    let unmountCount = 0;
    const badgeDef = onDeviceAiPlugin.views['dev.lakeport.on-device-ai.badge'];
    nativeViews.register('dev.lakeport.on-device-ai.badge', {
      mount: (el, props) => badgeDef.mount(el, props),
      update: (el, props) => badgeDef.update(el, props),
      unmount: () => { unmountCount++; },
    });

    const doc = createDocument();
    const container = doc.createElement('div');
    doc.body.appendChild(container);
    const renderer = new DomRenderer(container, { document: doc, nativeViews });

    const applied = [
      { op: { type: 'createElement', id: 1, props: element([0, 0], ['/', false]) }, removed: null },
      // Registered native view with fallback child (node 3)
      { op: { type: 'createElement', id: 2, props: element([5, ["dev.lakeport.on-device-ai.badge", [["label", [3, "Gemini Nano"]], ["status", [3, "ready"]]]]]) }, removed: null },
      { op: {type:'createElement',id:3,props:element([6,0,'Fallback Badge Text'])}, removed: null },
      // Unregistered native view with fallback child (node 5)
      { op: { type: 'createElement', id: 4, props: element([5, ["dev.lakeport.camera.preview", [["facing", [3, "environment"]]]]]) }, removed: null },
      { op: {type:'createElement',id:5,props:element([6,0,'Fallback Camera Placeholder'])}, removed: null },
      { op: { type: 'place', id: 1, parent: null, index: 0 }, removed: null },
      { op: { type: 'place', id: 2, parent: 1, index: 0 }, removed: null },
      { op: { type: 'place', id: 3, parent: 2, index: 0 }, removed: null },
      { op: { type: 'place', id: 4, parent: 1, index: 1 }, removed: null },
      { op: { type: 'place', id: 5, parent: 4, index: 0 }, removed: null },
    ];
    const presentations={"1": ["", [], []], "2": ["nv-host", [], []], "3": ["fallback", [], []], "4": ["nv-fallback-host", [], []], "5": ["camera-fallback", [], []]};
    for(const {op} of applied){if(op.props&&presentations[op.id]){const p=[...op.props.wire];p[6]=presentations[op.id];op.props=decodeElementProps(p);}}


    renderer.commit(applied);

    const badgeHost = renderer.element(2);
    assert.equal(badgeHost.getAttribute('data-lp-native-mounted'), '1');
    const pill = badgeHost.querySelector('[data-on-device-ai-pill="1"]');
    assert.ok(pill);
    assert.equal(pill.textContent, '✦ Gemini Nano · ready');
    assert.ok(!badgeHost.textContent.includes('Fallback Badge Text'));

    // Unregistered view keeps its .lp fallback children intact
    const cameraHost = renderer.element(4);
    assert.equal(cameraHost.getAttribute('data-lp-native-mounted'), null);
    assert.equal(cameraHost.textContent, 'Fallback Camera Placeholder');

    // Update props in place -> invokes viewDef.update without unmounting
    renderer.commit([{ op: { type: 'setElement', id: 2, valueWrite:[0], props: element([5, ["dev.lakeport.on-device-ai.badge", [["label", [3, "Gemini Nano"]], ["status", [3, "streaming"]]]]]) } }]);
    assert.equal(unmountCount, 0);
    assert.equal(badgeHost.querySelector('[data-on-device-ai-pill="1"]').textContent, '✦ Gemini Nano · streaming');

    // Remove registered view subtree -> calls unmount cleanly
    renderer.commit(
      [{ op: { type: 'remove', id: 2 }, removed: [{ id: 2 }, { id: 3 }] }]);
    assert.equal(unmountCount, 1);
  });

  test('SSG pre-renders <native-view> fallback children and mount() hydrates + upgrades via configured plugin module', async () => {
    const initView = {
      ops: [
        { type: 'createElement', id: 1, props: element([0, 0], ['/', false]) },
        { type: 'createElement', id: 2, props: element([5, ["dev.lakeport.on-device-ai.badge", [["label", [3, "Edge AI"]], ["status", [3, "hydrated"]]]]]) },
        {type:'createElement',id:3,props:element([6,0,'SSG Static AI Fallback'])},
        { type: 'place', id: 1, parent: null, index: 0 },
        { type: 'place', id: 2, parent: 1, index: 0 },
        { type: 'place', id: 3, parent: 2, index: 0 },
      ],

    };

    const { session: tempSession, factory } = await createEffectHarness({ initView });
    tempSession.dispose();

    const ssgRendered = await renderRoute(factory, {}, '/');
    assert.match(ssgRendered.markup, /SSG Static AI Fallback/);
    assert.ok(!ssgRendered.markup.includes('data-lp-native-mounted'));

    // Now hydrate on client via mount() with dynamic plugin module configured in cfg.plugins
    const doc = createDocument({ url: 'http://lakeport.invalid/' });
    const cfgScript = doc.createElement('script');
    cfgScript.setAttribute('id', 'lakeport-config');
    cfgScript.setAttribute('type', 'application/json');
    cfgScript.textContent = JSON.stringify({
      hmr: false,
      plugins: [{ id: 'dev.lakeport.on-device-ai', module: ON_DEVICE_AI_MODULE_URL }],
    });
    doc.head.appendChild(cfgScript);

    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    root.setAttribute(SSG_ROUTE_ATTR, '/');
    doc.body.appendChild(root);
    parseHtmlInto(root, ssgRendered.markup);

    const hydratedSession = await mount({ document: doc, container: root, wasmFactory: factory });
    assert.ok(hydratedSession);
    assert.equal(hydratedSession.hydration.created, 0);
    assert.equal(hydratedSession.hydration.hydrated, 3);

    const mountedHost = hydratedSession.renderer.element(2);
    assert.equal(mountedHost.getAttribute('data-lp-native-mounted'), '1');
    assert.equal(
      mountedHost.querySelector('[data-on-device-ai-pill="1"]').textContent,
      '✦ Edge AI · hydrated',
    );
    hydratedSession.dispose();
  });

  test('renders full inline <svg> vocabulary (defs, gradients, stop, clipPath, g, ellipse, line, polyline, polygon, arc path) across DOM + SSG + hydration', () => {
    const doc = createDocument();
    const container = doc.createElement('div');
    doc.body.appendChild(container);
    const renderer = new DomRenderer(container, { document: doc });

    const ops = [
      { type: 'createElement', id: 1, props: element([4, [0, [[0, "0 0 120 120"], [7, "120"], [8, "120"], [19, "round"], [20, "round"], [23, "0.98"]]]]) },   // <svg>
      { type: 'createElement', id: 2, props: element([4, [9, []]]) },   // <defs>
      { type: 'createElement', id: 3, props: element([4, [10, [[28, "grad-main"], [11, "0%"], [12, "0%"], [13, "100%"], [14, "100%"], [32, "userSpaceOnUse"], [33, "rotate(45)"]]]]) },   // <linearGradient>
      { type: 'createElement', id: 4, props: element([4, [13, [[29, "0%"], [30, "#4f46e5"], [31, "1"]]]]) },   // <stop 0%>
      { type: 'createElement', id: 5, props: element([4, [13, [[29, "100%"], [30, "#06b6d4"], [31, "0.5"]]]]) },   // <stop 100%>
      { type: 'createElement', id: 6, props: element([4, [11, [[28, "grad-glow"], [2, "50%"], [3, "50%"], [4, "50%"], [34, "25%"], [35, "25%"]]]]) },   // <radialGradient>
      { type: 'createElement', id: 7, props: element([4, [12, [[28, "clip-box"], [36, "userSpaceOnUse"]]]]) },   // <clipPath>
      { type: 'createElement', id: 8, props: element([4, [3, [[5, "0"], [6, "0"], [7, "120"], [8, "120"]]]]) },   // <rect> inside clipPath
      { type: 'createElement', id: 9, props: element([4, [8, [[27, "url(#clip-box)"], [24, "translate(4 4)"]]]]) },   // <g>
      { type: 'createElement', id: 10, props: element([4, [7, [[2, "60"], [3, "60"], [9, "40"], [10, "25"], [16, "url(#grad-main)"]]]]) },  // <ellipse>
      { type: 'createElement', id: 11, props: element([4, [4, [[11, "10"], [12, "10"], [13, "110"], [14, "110"], [17, "#111"]]]]) },  // <line>
      { type: 'createElement', id: 12, props: element([4, [5, [[15, "10,80 40,50 70,65 100,20"], [16, "none"], [17, "#22c55e"]]]]) },  // <polyline>
      { type: 'createElement', id: 13, props: element([4, [6, [[15, "60,10 100,90 20,90"], [21, "evenodd"], [25, "0.4"]]]]) },  // <polygon>
      { type: 'createElement', id: 14, props: element([4, [1, [[1, "M 60 10 A 50 50 0 1 1 10 60 Z"], [17, "#ef4444"], [18, "2.5"], [19, "round"], [20, "bevel"], [24, "rotate(15 60 60)"]]]]) },  // <path> with A arc + linecap + transform
      { type: 'place', id: 1, parent: null, index: 0 },
      { type: 'place', id: 2, parent: 1, index: 0 },
      { type: 'place', id: 3, parent: 2, index: 0 },
      { type: 'place', id: 4, parent: 3, index: 0 },
      { type: 'place', id: 5, parent: 3, index: 1 },
      { type: 'place', id: 6, parent: 2, index: 1 },
      { type: 'place', id: 7, parent: 2, index: 2 },
      { type: 'place', id: 8, parent: 7, index: 0 },
      { type: 'place', id: 9, parent: 1, index: 1 },
      { type: 'place', id: 10, parent: 9, index: 0 },
      { type: 'place', id: 11, parent: 9, index: 1 },
      { type: 'place', id: 12, parent: 9, index: 2 },
      { type: 'place', id: 13, parent: 9, index: 3 },
      { type: 'place', id: 14, parent: 9, index: 4 },
    ].map(op => ({ op, removed: null }));

    const presentations={"1": ["chart-svg", [], []], "2": ["", [], []], "3": ["", [], []], "4": ["", [], []], "5": ["", [], []], "6": ["", [], []], "7": ["", [], []], "8": ["", [], []], "9": ["", [], []], "10": ["", [], []], "11": ["", [], []], "12": ["", [], []], "13": ["", [], []], "14": ["", [], []]};
    for(const {op} of ops){if(op.props&&presentations[op.id]){const p=[...op.props.wire];p[6]=presentations[op.id];op.props=decodeElementProps(p);}}


    renderer.commit(ops);

    for (let id = 1; id <= 14; id++) {
      assert.equal(renderer.element(id).namespaceURI, SVG_NS, `node ${id} must be in SVG_NS`);
    }
    assert.equal(renderer.element(3).localName, 'linearGradient');
    assert.equal(renderer.element(3).getAttribute('gradientUnits'), 'userSpaceOnUse');
    assert.equal(renderer.element(3).getAttribute('gradientTransform'), 'rotate(45)');
    assert.equal(renderer.element(4).getAttribute('stop-color'), '#4f46e5');
    assert.equal(renderer.element(6).localName, 'radialGradient');
    assert.equal(renderer.element(7).localName, 'clipPath');
    assert.equal(renderer.element(7).getAttribute('clipPathUnits'), 'userSpaceOnUse');
    assert.equal(renderer.element(9).getAttribute('clip-path'), 'url(#clip-box)');
    assert.equal(renderer.element(10).localName, 'ellipse');
    assert.equal(renderer.element(11).localName, 'line');
    assert.equal(renderer.element(12).localName, 'polyline');
    assert.equal(renderer.element(13).localName, 'polygon');
    assert.equal(renderer.element(14).getAttribute('d'), 'M 60 10 A 50 50 0 1 1 10 60 Z');
    assert.equal(renderer.element(14).getAttribute('stroke-linecap'), 'round');
    assert.equal(renderer.element(14).getAttribute('transform'), 'rotate(15 60 60)');

    // SSG serialize -> parse -> hydrate in-place with zero creates and case-preserved SVG tags/attrs
    const ssgMarkup = serializeChildren(container);
    assert.ok(ssgMarkup.includes('<linearGradient'));
    assert.ok(ssgMarkup.includes('<radialGradient'));
    assert.ok(ssgMarkup.includes('<clipPath'));
    assert.ok(ssgMarkup.includes('gradientUnits="userSpaceOnUse"'));

    const doc2 = createDocument();
    const ssgRoot = doc2.createElement('div');
    ssgRoot.setAttribute(SSG_ROUTE_ATTR, '/');
    doc2.body.appendChild(ssgRoot);
    parseHtmlInto(ssgRoot, ssgMarkup);

    const clientRenderer = new DomRenderer(ssgRoot, { document: doc2 });
    const hyd = clientRenderer.commit(ops);
    assert.equal(hyd.created, 0);
    assert.equal(hyd.hydrated, 14);
    assert.equal(hyd.removed, 0);
    assert.equal(clientRenderer.element(3).localName, 'linearGradient');
    assert.equal(clientRenderer.element(7).localName, 'clipPath');
    assert.equal(clientRenderer.element(14).getAttribute('d'), 'M 60 10 A 50 50 0 1 1 10 60 Z');
  });
});

/* Native instance disposal: regular DOM moves/props preserve the lifetime. */
describe('native view disposal lifetimes', () => {
  const nativeProps = (type, pairs = []) => element([5,[type,pairs]]);
  function fixture(def) {
    const doc = createDocument(); const host = doc.createElement('main'); doc.body.appendChild(host);
    const registry = createNativeViewRegistry(); registry.register('test.resource', def);
    const warnings = [];
    const renderer = new DomRenderer(host, { document: doc, nativeViews: registry, onWarning: x => warnings.push(x) });
    renderer.commit([
      ...[1, 2, 3].map(id => ({ op: { type: 'createElement', id, props: element([0, 0]) } })),
      { op: { type: 'createElement', id: 4, props: nativeProps('test.resource') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: 1, index: 0 } },
      { op: { type: 'place', id: 3, parent: 1, index: 1 } },
      { op: { type: 'place', id: 4, parent: 2, index: 0 } },
    ]);
    return { renderer, registry, warnings };
  }
  test('reparent/props preserve; factory replacement/remove/reset release once; legacy alias stays compatible', () => {
    let mounted = 0, updated = 0, disposed = 0, legacy = 0;
    const { renderer: r, registry } = fixture({ mount() { mounted++; }, update() { updated++; }, dispose() { disposed++; }, unmount() { throw Error('both aliases called'); } });
    const el = r.element(4);
    r.commit([{ op: { type: 'setElement', id: 4, valueWrite:[0], props: nativeProps('test.resource', [['x', [2, '1']]]) } }, { op: { type: 'place', id: 4, parent: 3, index: 0 } }]);
    assert.equal(r.element(4), el); assert.deepEqual([mounted, updated, disposed], [1, 1, 0]);
    registry.register('test.resource', { mount() { mounted++; }, unmount() { legacy++; } });
    r.commit([{op:{type:'setElement',id:4,valueWrite:[0],props:nativeProps('test.resource',[['x',[2,'1']]])}}]);
    assert.deepEqual([mounted, disposed, legacy], [2, 1, 0]);
    r.commit([{ op: { type: 'remove', id: 4 }, removed: [{ id: 4 }] }]);
    r.reset(); r.reset(); assert.deepEqual([disposed, legacy], [1, 1]);
    assert.equal(el.hasAttribute('data-lp-native-mounted'), false);
  });
  test('cleanup is retired before reentrant reset, and a throwing cleanup does not stop remaining instances', () => {
    let count = 0; let r;
    const f = fixture({ mount() {}, dispose() { count++; r.reset(); } }); r = f.renderer;
    r.reset(); assert.equal(count, 1);
    const g = fixture({ mount() {}, dispose() { throw Error('cleanup-fault'); } });
    let other = 0;
    g.registry.register('test.second', { mount() {}, dispose() { other++; } });
    g.renderer.commit([{ op: { type: 'createElement', id: 5, props: nativeProps('test.second') } },
      { op: { type: 'place', id: 5, parent: 1, index: 1 } }]);
    g.renderer.reset(); g.renderer.reset(); assert.equal(g.warnings.length, 1); assert.equal(other, 1);
    assert.match(g.warnings[0], /cleanup-fault/);
  });
  test('unregister releases captured cleanup even after the definition is gone', () => {
    let released = 0;
    const { renderer, registry } = fixture({ mount() {}, dispose() { released++; } });
    registry.unregister('test.resource'); renderer.commit([{op:{type:'setElement',id:4,valueWrite:[0],props:nativeProps('test.resource',[['x',[2,'1']]])}}]);
    renderer.reset(); assert.equal(released, 1);
  });
  for (const mode of ['mount-failure','reentrant-cut','dom-failure']) test(`private HMR native tree refuses ${mode} without retiring the live tree`, async () => {
    const initView={ops:[{type:'createElement',id:1,props:element([0,0],['/',false])},
      {type:'createElement',id:4,props:nativeProps('test.resource')},
      {type:'place',id:1,parent:null,index:0},{type:'place',id:4,parent:1,index:0}]};
    const {session:temporary,factory}=await createEffectHarness({initView,checkpoint:true});temporary.dispose();
    const doc=createDocument(),host=doc.createElement('div');doc.body.appendChild(host);
    let mounted=0,disposed=0,session;
    const registry=createNativeViewRegistry();registry.register('test.resource',{
      mount(){if(++mounted===2){if(mode==='mount-failure')throw Error('private mount failed');if(mode==='reentrant-cut')session.send({type:'drain'});}},
      dispose(){disposed++;},
    });
    session=new LakeportSession({client:attachRuntime(await factory()),container:host,document:doc,nativeViews:registry});
    assert.equal(session.start().class,'installed');
    const original=session.renderer.element(4),client=session.client,renderer=session.renderer,epoch=session.hostEpoch;
    if(mode==='dom-failure'){
      const replace=host.replaceChildren.bind(host);let attempts=0;
      host.replaceChildren=(...nodes)=>{if(++attempts===1)throw Error('private DOM adoption failed');return replace(...nodes);};
    }
    const swap=await session.hotSwapWasm(factory);
    assert.equal(swap.ok,false);assert.match(swap.error.message,mode==='mount-failure'?/private mount failed/:mode==='dom-failure'?/private DOM adoption failed/:/checkpoint cut changed/);
    assert.equal(session.client,client);assert.equal(session.renderer,renderer);assert.equal(session.hostEpoch,epoch);
    assert.equal(session.renderer.element(4),original);assert.equal(host.contains(original),true);assert.equal(session.terminal,null);
    assert.equal(disposed,1,'only the discarded private native instance is cleaned');
    assert.equal(session.send({type:'drain'}).class,'installed','last good instance remains interactive');
    session.dispose();assert.equal(disposed,2);
  });
  test('actual session disposal and accepted Wasm replacement release native instances once', async () => {
    const initView = {
      ops: [{ type: 'createElement', id: 1, props: element([0, 0], ['/', false]) }, { type: 'createElement', id: 4, props: nativeProps('test.resource') },
        { type: 'place', id: 1, parent: null, index: 0 }, { type: 'place', id: 4, parent: 1, index: 0 }],

    };
    const { session: temporary, factory } = await createEffectHarness({ initView, checkpoint:true }); temporary.dispose();
    const doc = createDocument(); const host = doc.createElement('div'); doc.body.appendChild(host);
    let mounted = 0, disposed = 0, cleanupDispatch, cleanupDispose;
    const registry = createNativeViewRegistry(); registry.register('test.resource', {
      mount() { mounted++; },
      dispose() { if(++disposed===1){cleanupDispatch=session.send({type:'drain'});cleanupDispose=session.dispose('retired-native-callback');} },
    });
    const session = new LakeportSession({ client: attachRuntime(await factory()), container: host, document: doc, nativeViews: registry });
    assert.equal(session.start().class, 'installed'); const el = session.renderer.element(4);
    const swap = await session.hotSwapWasm(factory); assert.equal(swap.ok, true); assert.equal(swap.state,'retained'); assert.equal(swap.migration,'application-decoder');
    assert.notEqual(session.renderer.element(4), el, 'admitted generation remounts native host ownership while retaining domain state');
    assert.deepEqual([mounted, disposed], [2, 1]);
    assert.equal(cleanupDispatch.class,'refused');assert.equal(cleanupDispose.ok,false);
    assert.equal(session.terminal,null,'retired native callbacks cannot retire the adopted generation');
    session.dispose(); session.dispose(); assert.equal(disposed, 2);
  });
});
