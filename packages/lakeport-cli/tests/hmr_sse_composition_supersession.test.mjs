/**
 * Real-SSE HMR newest-candidate admission, composition-deferral supersession,
 * serialized instantiation/publication, and fail-closed boundary tests for
 * `wireHmrEventSource` + `LakeportSession.hotSwapWasm` (`boot.mjs`).
 *
 * Evidence class:
 *   [unit / real mount() + wireHmrEventSource() + dynamic ESM import() + mock LP2 runtime]
 *   Exercises the actual SSE EventSource message path in `boot.mjs` (Blocker 2
 *   acceptance reproducer: Candidate A -> B -> C during active IME composition,
 *   in-flight supersession without parallel swaps, rejected-candidate old-gen
 *   retention, malformed/stale SSE messages, and terminal/disposed sessions).
 */
import { describe, test, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { mount } from '../web-runtime/boot.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { modelAttachRuntime, W, M } from './fixtures/actual-codec.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';
import { fixtureRequest, dto, opRecord } from './fixtures/schema3.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const TMP_BASE = process.env.LAKEPORT_TEST_TMP ?? process.env.TMPDIR ?? tmpdir();
mkdirSync(TMP_BASE, { recursive: true });
const TMP = mkdtempSync(join(TMP_BASE, 'lakeport-hmr-sse-test-'));
after(() => { rmSync(TMP, { recursive: true, force: true }); });

const OUTCOME_CODE = Object.freeze({ noCommit: 0, committed: 1, presented: 2, remounting: 3, retired: 4 });
const PHASE_CODE = Object.freeze({ idle: 0, awaitAck: 1, awaitRemountAck: 2, retired: 3 });

function buildPacket({
  epoch,
  seq,
  gen = 1,
  commit = 1,
  releasedThrough = 0,
  ops = [],
  presented = [],
  heldImages = null,
  outcome = 'committed',
  phase = outcome === 'committed' ? 'awaitAck' : 'idle',
}) {
  const isCommit = outcome === 'committed';
  const heldCount = heldImages ? heldImages.length : 0;
  const header = {
    tag: W.TAG.header,
    numbers: [
      OUTCOME_CODE[outcome], outcome === 'noCommit' ? 2 : 0,
      epoch.owner, epoch.lifetime, epoch.reload,
      gen, commit, (seq + 1) >>> 0,
      PHASE_CODE[phase], releasedThrough,
      isCommit ? 1 : 0, isCommit ? commit : 0, isCommit ? heldCount : 0,
      0, 0, 0,
      1, 0,
    ],
    texts: [],
  };
  const recs = [
    header,
    ...ops.map(opRecord),
    ...presented.map((bytes, index) => {
      const pack = W.encodePack(bytes);
      return { tag: W.TAG.presented, numbers: [commit, index, pack.byteLength, ...pack.words], texts: [] };
    }),
  ];
  const pub = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: recs });
  let held = new Uint8Array(0);
  if (isCommit) {
    const imgs = heldImages ?? [];
    const totalBytes = imgs.reduce((acc, b) => acc + b.length, 0);
    const snapHeader = {
      tag: W.TAG.snapshotHeader,
      numbers: [epoch.owner, epoch.lifetime, epoch.reload, seq, gen, commit, commit, imgs.length, totalBytes],
      texts: [],
    };
    const snapImgs = imgs.map(img => {
      const p = W.encodePack(img);
      return { tag: W.TAG.snapshotImage, numbers: [p.byteLength, ...p.words], texts: [] };
    });
    held = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [snapHeader, ...snapImgs] });
  }
  return { pub, held };
}

function makeCandidateClientFactory({
  tag = 'v0',
  initFails = false,
  emitInitEffect = false,
  retireOnClick = false,
  onStart = null,
  onFinish = null,
  gatePromise = null,
  preserveValueWrite = false,
  ignoreInput = false,
} = {}) {
  const inputProps = (value) => decodeElementProps(
    dto([2, value, null, 'note-input', 0], { label: 'Note', a11y: { id: 'note-input' } }),
  );
  return async () => {
    onStart?.(tag);
    try {
      if (gatePromise) await gatePromise;
      const mod = createMockRuntime({
        initFails,
        root: {
          create() {
            return { ok: true, ctx: { note: '', commit: 0, heldQueue: null } };
          },
          checkpoint(ctx) {
            return new TextEncoder().encode(JSON.stringify({ note: ctx.note }));
          },
          restore(bytes, _reloadEpoch) {
            const parsed = JSON.parse(new TextDecoder().decode(bytes));
            return { note: parsed.note ?? '', commit: 0, heldQueue: null };
          },
          step(ctx, reqBytes) {
            const req = fixtureRequest(reqBytes);
            const seq = req.transportSeq;
            const epoch = req.epoch;
            const p = req.payload;
            const next = { ...ctx };
            if (p.type === 'initialize') {
              next.commit = 1;
              const ops = [
                { type: 'createElement', id: 1, props: decodeElementProps(dto([0, 0])) },
                { type: 'createText', id: 2, value: `${tag}:${next.note}` },
                { type: 'createElement', id: 3, props: inputProps(next.note) },
                { type: 'place', id: 1, parent: null, index: 0 },
                { type: 'place', id: 2, parent: 1, index: 0 },
                { type: 'place', id: 3, parent: 1, index: 1 },
                ...(retireOnClick ? [
                  { type: 'createElement', id: 4, props: decodeElementProps(dto([1], { label: 'Retire', events: [0] })) },
                  { type: 'place', id: 4, parent: 1, index: 2 },
                ] : []),
              ];
              next.heldQueue = emitInitEffect
                ? [M.encodeEffectRequest(M.EFFECT_OP.KV_SET, 1n, `init-${tag}`, tag)]
                : [];
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, commit: next.commit, releasedThrough: 0,
                  ops, heldImages: next.heldQueue, outcome: 'committed', phase: 'awaitAck',
                }),
              };
            }
            if (p.type === 'ack') {
              const cmds = next.heldQueue ?? [];
              next.heldQueue = null;
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, commit: next.commit, releasedThrough: next.commit,
                  presented: cmds, outcome: cmds.length > 0 ? 'presented' : 'noCommit', phase: 'idle',
                }),
              };
            }
            if (p.type === 'capture' && p.kind === 'input') {
              if (ignoreInput) {
                return {
                  kind: 3,
                  next,
                  ...buildPacket({
                    epoch, seq, commit: next.commit, releasedThrough: next.commit,
                    outcome: 'noCommit', phase: 'idle',
                  }),
                };
              }
              next.note = p.text;
              next.commit += 1;
              next.heldQueue = [];
              const ops = [
                { type: 'setText', id: 2, value: `${tag}:${next.note}` },
                {
                  type: 'setElement',
                  id: 3,
                  props: inputProps(next.note),
                  valueWrite: preserveValueWrite ? [0] : [1, next.note],
                },
              ];
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, commit: next.commit, releasedThrough: next.commit - 1,
                  ops, heldImages: [], outcome: 'committed', phase: 'awaitAck',
                }),
              };
            }
            if (retireOnClick && ((p.type === 'elementCapture' && p.event.kind === 'click') || (p.type === 'capture' && p.kind === 'click'))) {
              return { kind: 4 };
            }
            return {
              kind: 3,
              next,
              ...buildPacket({
                epoch, seq, commit: next.commit, releasedThrough: next.commit,
                outcome: 'noCommit', phase: 'idle',
              }),
            };
          },
        },
      });
      return modelAttachRuntime(mod);
    } finally {
      onFinish?.(tag);
    }
  };
}

// Registry in globalThis so dynamically imported temp `.mjs` candidate modules
// invoke our instrumented factories through the real `import(spec)` path.
const REGISTRY_KEY = '__LAKEPORT_SSE_TEST_FACTORIES__';
globalThis[REGISTRY_KEY] = new Map();
after(() => { delete globalThis[REGISTRY_KEY]; });

let moduleSeq = 0;
function writeCandidateModule(name, factoryFn) {
  const key = `${name}_${++moduleSeq}`;
  globalThis[REGISTRY_KEY].set(key, factoryFn);
  const filePath = join(TMP, `${key}.mjs`);
  writeFileSync(
    filePath,
    `export default function candidateFactory(opts) {\n` +
    `  const fn = globalThis[${JSON.stringify(REGISTRY_KEY)}].get(${JSON.stringify(key)});\n` +
    `  if (!fn) throw new Error('missing test candidate factory ${key}');\n` +
    `  return fn(opts);\n` +
    `}\n`,
  );
  return pathToFileURL(filePath).href;
}

class FakeEventSource {
  static instances = [];
  constructor(url) {
    this.url = url;
    this.closed = false;
    this.listeners = new Map();
    FakeEventSource.instances.push(this);
  }
  addEventListener(type, fn) {
    if (!this.listeners.has(type)) this.listeners.set(type, new Set());
    this.listeners.get(type).add(fn);
  }
  removeEventListener(type, fn) {
    this.listeners.get(type)?.delete(fn);
  }
  emit(type, ev = {}) {
    if (this.closed) return;
    for (const fn of this.listeners.get(type) ?? []) fn(ev);
  }
  close() {
    this.closed = true;
  }
}

function makeTestDoc() {
  const doc = createDocument();
  const origQuery = doc.querySelector.bind(doc);
  doc.querySelector = (selector) => (
    selector.startsWith('link[rel="stylesheet"][data-lakeport-css]')
      ? doc.head.children.find(el => el.tagName === 'LINK' && el.getAttribute('rel') === 'stylesheet' && el.hasAttribute('data-lakeport-css')) ?? null
      : origQuery(selector)
  );
  const link = doc.createElement('link');
  link.setAttribute('rel', 'stylesheet');
  link.setAttribute('href', './bundle.css?v=v0');
  link.setAttribute('data-lakeport-css', '');
  doc.head.appendChild(link);
  const root = doc.createElement('div');
  root.setAttribute('id', 'lakeport-root');
  doc.body.appendChild(root);
  return { doc, root, link };
}

async function waitUntil(pred, timeoutMs = 2000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (pred()) return;
    await new Promise((r) => setTimeout(r, 5));
  }
  assert.fail(`waitUntil timed out after ${timeoutMs}ms`);
}

function captureClientErrorFetches() {
  const savedFetch = globalThis.fetch;
  const reported = [];
  globalThis.fetch = async (url, init) => {
    reported.push({ url, body: init?.body ? JSON.parse(init.body) : null });
    return { ok: true, status: 204 };
  };
  return {
    reported,
    restore() { globalThis.fetch = savedFetch; },
  };
}

describe('[unit / real SSE + mount()] wireHmrEventSource newest-candidate supersession & composition deferral', () => {
  test('A -> B -> C arriving via SSE during active IME composition: A & B are superseded (never instantiated/activated), only C activates after real compositionend', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root, link } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    const starts = [];
    const urlA = writeCandidateModule('candA', makeCandidateClientFactory({ tag: 'vA', onStart: (t) => starts.push(t) }));
    const urlB = writeCandidateModule('candB', makeCandidateClientFactory({ tag: 'vB', onStart: (t) => starts.push(t) }));
    const urlC = writeCandidateModule('candC', makeCandidateClientFactory({ tag: 'vC', onStart: (t) => starts.push(t) }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0' }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
    });
    assert.ok(session);
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      const input = root.querySelectorAll('input')[0];
      assert.ok(input);
      let realCompEnds = 0;
      input.addEventListener('compositionend', () => { realCompEnds++; });
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = '東京draft';
      input.dispatchEvent(createEvent('input', { isComposing: true }));
      assert.equal(session.renderer.isComposing(), true);

      // Emit A, B, C over SSE during the same active IME composition.
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlA, cssUrl: './bundle.css?v=A', sha256: 'aaaaaaaa' }) });
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlB, cssUrl: './bundle.css?v=B', sha256: 'bbbbbbbb' }) });
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 3, url: urlC, cssUrl: './bundle.css?v=C', sha256: 'cccccccc' }) });

      await new Promise((r) => setTimeout(r, 30));
      assert.equal(session.hmrWasmSwaps, 0, 'no candidate may activate while IME composition is active');
      assert.deepEqual(starts, [], 'deferred A/B/C must not even instantiate during active composition');
      assert.equal(root.querySelectorAll('input')[0], input, 'composing input node must stay untouched');
      assert.equal(input.value, '東京draft');
      assert.equal(realCompEnds, 0, 'runtime must never fabricate compositionend');
      assert.match(root.textContent, /^v0:/);

      // Fire real compositionend -> ONLY C activates!
      input.dispatchEvent(createEvent('compositionend'));
      await waitUntil(() => session.hmrWasmSwaps === 1);
      await new Promise((r) => setTimeout(r, 25));

      assert.equal(realCompEnds, 1);
      assert.equal(session.hmrWasmSwaps, 1, 'strictly one swap (C only), not A then B then C');
      assert.equal(session.hostEpoch.reload, 2);
      assert.deepEqual(starts, ['vC'], 'candidateANeverActivated & candidateBNeverActivated');
      assert.match(root.textContent, /^vC:東京draft$/);
      assert.equal(link.getAttribute('href'), './bundle.css?v=C');
      assert.deepEqual(errors.reported, [], 'superseded candidates must not report client errors');
    } finally {
      session.dispose('test');
      errors.restore();
    }
  });

  test('in-flight A superseded when composition starts mid-instantiation and B arrives via SSE (no parallel mutating swaps)', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    let releaseA;
    const gateA = new Promise((r) => { releaseA = r; });
    let activeNow = 0;
    let maxConcurrent = 0;
    const starts = [];
    const trackStart = (tag) => {
      starts.push(tag);
      activeNow++;
      if (activeNow > maxConcurrent) maxConcurrent = activeNow;
    };
    const trackFinish = () => { activeNow--; };

    const urlA = writeCandidateModule('inflightA', makeCandidateClientFactory({
      tag: 'vA', gatePromise: gateA, onStart: trackStart, onFinish: trackFinish,
    }));
    const urlB = writeCandidateModule('inflightB', makeCandidateClientFactory({
      tag: 'vB', onStart: trackStart, onFinish: trackFinish,
    }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0' }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      // 1. Not composing: A starts instantiating asynchronously.
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlA, sha256: 'aaaa1111' }) });
      await waitUntil(() => starts.includes('vA'));

      // 2. User begins IME composition while A is in-flight, and B arrives via SSE.
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = 'mid-inflight';
      input.dispatchEvent(createEvent('input', { isComposing: true }));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlB, sha256: 'bbbb2222' }) });

      await new Promise((r) => setTimeout(r, 20));
      assert.deepEqual(starts, ['vA'], 'B must not instantiate in parallel while A is still in-flight');
      assert.equal(maxConcurrent, 1);

      // 3. Release A -> A sees superseded, disposes candidateClient, NEVER publishes; B parks deferred for compositionend.
      releaseA();
      await new Promise((r) => setTimeout(r, 30));
      assert.equal(session.hmrWasmSwaps, 0, 'neither A nor B may activate while composing');
      assert.match(root.textContent, /^v0:/);
      assert.equal(root.querySelectorAll('input')[0], input);
      assert.equal(input.value, 'mid-inflight');

      // 4. End composition -> ONLY B activates!
      input.dispatchEvent(createEvent('compositionend'));
      await waitUntil(() => session.hmrWasmSwaps === 1);
      await new Promise((r) => setTimeout(r, 20));

      assert.equal(session.hmrWasmSwaps, 1);
      assert.equal(maxConcurrent, 1, 'instantiation/publication must remain strictly serialized');
      assert.deepEqual(starts, ['vA', 'vB']);
      assert.match(root.textContent, /^vB:mid-inflight$/);
      assert.deepEqual(errors.reported, []);
    } finally {
      session.dispose('test');
      errors.restore();
    }
  });

  test('non-composing A -> B -> C burst serializes instantiation, skips overwritten B, and activates only newest C', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    let releaseA;
    const gateA = new Promise((r) => { releaseA = r; });
    let activeNow = 0;
    let maxConcurrent = 0;
    const starts = [];
    const onStart = (tag) => { starts.push(tag); activeNow++; maxConcurrent = Math.max(maxConcurrent, activeNow); };
    const onFinish = () => { activeNow--; };

    const urlA = writeCandidateModule('burstA', makeCandidateClientFactory({ tag: 'vA', gatePromise: gateA, onStart, onFinish }));
    const urlB = writeCandidateModule('burstB', makeCandidateClientFactory({ tag: 'vB', onStart, onFinish }));
    const urlC = writeCandidateModule('burstC', makeCandidateClientFactory({ tag: 'vC', onStart, onFinish }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0' }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlA }) });
      await waitUntil(() => starts.includes('vA'));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlB }) });
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 3, url: urlC }) });
      assert.deepEqual(starts, ['vA'], 'B and C wait for active A to settle');

      releaseA();
      await waitUntil(() => session.hmrWasmSwaps === 1);
      await new Promise((r) => setTimeout(r, 25));

      assert.equal(maxConcurrent, 1, 'no parallel mutating swaps');
      assert.deepEqual(starts, ['vA', 'vC'], 'B overwritten in pending slot and never instantiated; A superseded before publication');
      assert.equal(session.hmrWasmSwaps, 1);
      assert.match(root.textContent, /^vC:/);
      assert.deepEqual(errors.reported, []);
    } finally {
      session.dispose('test');
      errors.restore();
    }
  });

  test('rejected candidate retains old generation with zero leaked effects, then subsequent valid candidate succeeds', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    const kvStore = new Map();
    const urlBad = writeCandidateModule('badX', makeCandidateClientFactory({ tag: 'vBad', initFails: true, emitInitEffect: true }));
    const urlGood = writeCandidateModule('goodY', makeCandidateClientFactory({ tag: 'vGood', emitInitEffect: true }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0' }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
      kvStore,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      const origClient = session.client;
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = 'keep-me';
      input.dispatchEvent(createEvent('input', { isComposing: true }));

      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlBad }) });
      input.dispatchEvent(createEvent('compositionend'));

      await waitUntil(() => errors.reported.length === 1);
      await new Promise((r) => setTimeout(r, 20));
      assert.equal(errors.reported[0].body.kind, 'hmr');
      assert.equal(session.client, origClient, 'old generation client stays active after rejected candidate');
      assert.equal(session.hmrWasmSwaps, 0);
      assert.equal(kvStore.size, 0, 'rejected candidate leaks zero host effects');
      assert.match(root.textContent, /^v0:keep-me$/);

      // Next valid candidate activates cleanly and runs its init effect.
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlGood }) });
      await waitUntil(() => session.hmrWasmSwaps === 1);
      await waitUntil(() => kvStore.get('init-vGood') === 'vGood');
      assert.notEqual(session.client, origClient);
      assert.match(root.textContent, /^vGood:keep-me$/);
      assert.equal(kvStore.get('init-vGood'), 'vGood');
      assert.equal(kvStore.has('init-vBad'), false);
    } finally {
      session.dispose('test');
      errors.restore();
    }
  });

  test('ignores malformed SSE payloads and stale reload numbers, and never activates after dispose or terminal stop', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    const starts = [];
    const url5 = writeCandidateModule('rel5', makeCandidateClientFactory({ tag: 'v5', onStart: (t) => starts.push(t) }));
    const urlStale = writeCandidateModule('stale4', makeCandidateClientFactory({ tag: 'vStale', onStart: (t) => starts.push(t) }));
    const urlAfterDispose = writeCandidateModule('afterDispose', makeCandidateClientFactory({ tag: 'vAfterDispose', onStart: (t) => starts.push(t) }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0' }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      // Malformed payloads are ignored silently without throwing or reporting errors.
      for (const badData of [
        '',
        '{not-json',
        'null',
        '"string"',
        '123',
        JSON.stringify({ type: 'wasm', url: '' }),
        JSON.stringify({ type: 'wasm', url: '   ' }),
        JSON.stringify({ type: 'wasm', url: 42 }),
        JSON.stringify({ type: 'wasm', url: url5, cssUrl: 99 }),
        JSON.stringify({ type: 'wasm', url: url5, reload: -1 }),
        JSON.stringify({ type: 'wasm', url: url5, reload: 1.5 }),
        JSON.stringify({ type: 'wasm', url: url5, reload: '5' }),
      ]) {
        es.emit('message', { data: badData });
      }
      await new Promise((r) => setTimeout(r, 20));
      assert.deepEqual(starts, []);
      assert.equal(session.hmrWasmSwaps, 0);
      assert.deepEqual(errors.reported, []);

      // Admit reload 5.
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 5, url: url5 }) });
      await waitUntil(() => session.hmrWasmSwaps === 1);
      assert.deepEqual(starts, ['v5']);

      // Stale reload <= 5 is ignored completely.
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 5, url: urlStale }) });
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 4, url: urlStale }) });
      await new Promise((r) => setTimeout(r, 20));
      assert.deepEqual(starts, ['v5']);
      assert.equal(session.hmrWasmSwaps, 1);

      // Defer a candidate during composition, then dispose session before compositionend.
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 6, url: urlAfterDispose }) });
      session.dispose('test-dispose');

      // Firing compositionend or further SSE messages after dispose must do nothing and report zero errors.
      input.dispatchEvent(createEvent('compositionend'));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 7, url: urlAfterDispose }) });
      await new Promise((r) => setTimeout(r, 20));
      assert.deepEqual(starts, ['v5']);
      assert.equal(session.hmrWasmSwaps, 1);
      assert.deepEqual(errors.reported, []);
    } finally {
      if (!session.disposed) session.dispose('test');
      errors.restore();
    }
  });

  test('terminal (non-disposed) session resolves deferred HMR cleanly and ignores later SSE messages', async () => {
    const errors = captureClientErrorFetches();
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    const starts = [];
    const urlDeferred = writeCandidateModule('afterTermDef', makeCandidateClientFactory({ tag: 'vTermDef', onStart: (t) => starts.push(t) }));
    const urlLate = writeCandidateModule('afterTermLate', makeCandidateClientFactory({ tag: 'vTermLate', onStart: (t) => starts.push(t) }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0', retireOnClick: true }),
      hmr: true,
      reportClientErrors: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      const input = root.querySelectorAll('input')[0];
      const btn = root.querySelectorAll('button')[0];
      assert.ok(input && btn);

      // Park a deferred candidate during active composition.
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlDeferred }) });

      // Trigger E_TERMINAL in the runtime so session enters terminal (without explicit dispose).
      btn.dispatchEvent(createEvent('click'));
      assert.ok(session.terminal, 'session must enter terminal state on runtime E_TERMINAL');
      assert.equal(session.disposed, false, 'retired runtime leaves session terminal without calling dispose()');

      // Ending composition and sending subsequent SSE messages must not activate any candidate or report HMR errors.
      input.dispatchEvent(createEvent('compositionend'));
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlLate }) });
      await new Promise((r) => setTimeout(r, 25));

      assert.deepEqual(starts, [], 'no candidate may instantiate after terminal stop');
      assert.equal(session.hmrWasmSwaps, 0);
      assert.deepEqual(errors.reported, []);

      // Direct hotSwapWasm on terminal session also fails closed cleanly.
      const direct = await session.hotSwapWasm(urlLate, { deferOnComposition: true });
      assert.equal(direct.ok, false);
      assert.equal(direct.terminal, true);
    } finally {
      if (!session.disposed) session.dispose('test');
      errors.restore();
    }
  });

  test('canonical valueWrite=[0] preserve commits clear hasUnmigratedInputState for HMR, while noCommit/unreported edits still refuse', async () => {
    const { doc, root } = makeTestDoc();
    FakeEventSource.instances.length = 0;

    // Part 1: Accepted input with canonical preserve valueWrite=[0] (matches real compiled Lean Wasm).
    const urlNext = writeCandidateModule('preserveNext', makeCandidateClientFactory({ tag: 'vPreserve', preserveValueWrite: true }));
    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeCandidateClientFactory({ tag: 'v0', preserveValueWrite: true }),
      hmr: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = 'accepted-漢字';
      input.dispatchEvent(createEvent('input', { isComposing: true }));
      assert.equal(session.renderer.hasUnmigratedInputState(), true);

      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlNext, sha256: '11112222' }) });
      await new Promise((r) => setTimeout(r, 20));
      assert.equal(session.hmrWasmSwaps, 0);

      input.dispatchEvent(createEvent('compositionend'));
      assert.equal(session.renderer.hasUnmigratedInputState(), false, 'committed valueWrite=[0] edit must not be treated as unmigrated');
      await waitUntil(() => session.hmrWasmSwaps === 1);
      assert.match(root.textContent, /^vPreserve:accepted-漢字$/);

      // Unreported DOM mutation (no input event) must still block HMR.
      const nextInput = root.querySelectorAll('input')[0];
      nextInput.value = 'unreported-draft';
      assert.equal(session.renderer.hasUnmigratedInputState(), true);
      const refusedUnreported = await session.hotSwapWasm(makeCandidateClientFactory({ tag: 'vBlocked1' }));
      assert.equal(refusedUnreported.ok, false);
      assert.match(refusedUnreported.error.message, /HMR input state needs a supported handoff/);
    } finally {
      session.dispose('test');
    }

    // Part 2: Edit dispatched to Lean but ignored (noCommit -> props.content.value unchanged) must still block HMR.
    const { doc: doc2, root: root2 } = makeTestDoc();
    const session2 = await mount({
      document: doc2,
      container: root2,
      wasmFactory: makeCandidateClientFactory({ tag: 'vIgnore', ignoreInput: true }),
      hmr: false,
    });
    try {
      const input2 = root2.querySelectorAll('input')[0];
      input2.focus();
      input2.value = 'rejected-by-lean';
      input2.dispatchEvent(createEvent('input'));
      assert.equal(session2.renderer.hasUnmigratedInputState(), true, 'unaccepted noCommit edit must remain unmigrated');
      const refusedIgnored = await session2.hotSwapWasm(makeCandidateClientFactory({ tag: 'vBlocked2' }));
      assert.equal(refusedIgnored.ok, false);
      assert.match(refusedIgnored.error.message, /HMR input state needs a supported handoff/);
    } finally {
      session2.dispose('test');
    }
  });
});
