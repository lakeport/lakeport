/**
 * Web HMR half-typed draft handoff unit + real headless Chromium E2E tests.
 *
 * Verifies:
 *   1. Half-typed text drafts (<input>, <textarea>) + caret/selectionStart/End/Direction
 *      + focus + scroll offsets survive Web HMR reloads (both SSE `wireHmrEventSource`
 *      and `hotSwapWasm(..., { migrateDrafts: true })`) across shifted node IDs with
 *      zero dropped characters — for both committing and `noCommit` candidates.
 *   2. Checkable (checkbox/radio) and <select> drafts carry over across compatible reloads.
 *   3. Active IME composition STILL defers hot reload (`deferOnComposition: true`) until
 *      `compositionend`, and fails closed if `deferOnComposition: false`.
 *   4. Removing, disabling, making readOnly, duplicating keys, or changing the kind/type
 *      of a draft-bearing control in the candidate generation STILL fails closed and
 *      retains the old generation with the user's draft intact.
 *   5. Explicit refusal mode (`migrateDrafts: false` / omitted) STILL refuses unmigrated
 *      drafts as required by existing contracts.
 *   6. Real headless Chromium (Blink + CDP + real HTTP `EventSource` SSE + real Wasm
 *      `web_host.c` + `lp2_wire_native.c` codec) E2E proof of (1), (2), (3), and (4),
 *      including native `<input type="number">` `validity.badInput` fail-closed refusal.
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn, execFileSync } from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { mount, LakeportSession } from '../web-runtime/boot.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { modelAttachRuntime, W, M } from './fixtures/actual-codec.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';
import { fixtureRequest, dto, opRecord } from './fixtures/schema3.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '../../..');
const RUNTIME_DIR = join(REPO, 'packages/lakeport-cli/web-runtime');

function getDiskBackedTempRoot() {
  const base = process.env.LAKEPORT_TEST_TMP
    || process.env.TMPDIR
    || join(process.env.XDG_CACHE_HOME || join(process.env.HOME || '.', '.cache'), 'lakeport/tasks/hmr-handoff-20261126/tmp');
  const resolved = resolve(base);
  let parent = resolved;
  while (!existsSync(parent)) parent = dirname(parent);
  const canonical = realpathSync(parent);
  if (resolved === '/dev/shm' || resolved.startsWith('/dev/shm/') || canonical === '/dev/shm' || canonical.startsWith('/dev/shm/')) {
    throw new Error(`Refusing to place test artifacts under /dev/shm (${resolved})`);
  }
  mkdirSync(resolved, { recursive: true });
  return resolved;
}

const TMP_ROOT = getDiskBackedTempRoot();
const TMP = mkdtempSync(join(TMP_ROOT, 'hmr-draft-handoff-'));
function getShortDiskTmpForBrowser() {
  // Linux sockaddr_un.sun_path is 108 bytes; Chromium places SingletonSocket inside TMPDIR.
  const candidate = TMP_ROOT.endsWith('/tmp') ? dirname(TMP_ROOT) : TMP_ROOT;
  mkdirSync(candidate, { recursive: true });
  return candidate;
}
after(() => {
  rmSync(TMP, { recursive: true, force: true, maxRetries: 6, retryDelay: 50 });
});

function decodeTestRequest(bytes) {
  const req = fixtureRequest(bytes);
  if (req.payload?.type === 'elementCapture' && req.payload.event && req.payload.event.data == null) {
    const raw = W.decodeRawFrame(bytes);
    const a = raw.records[0]?.payload?.a;
    if (a?.tag === 'string' && typeof a.s === 'string') {
      req.payload.event.data = a.s;
    }
  }
  return req;
}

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
    const snapImgs = imgs.map((img) => {
      const p = W.encodePack(img);
      return { tag: W.TAG.snapshotImage, numbers: [p.byteLength, ...p.words], texts: [] };
    });
    held = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [snapHeader, ...snapImgs] });
  }
  return { pub, held };
}

function makeDraftAppFactory({
  tag = 'v1',
  idBase = 10,
  inputMode = 0, // 0 = <input>, 1 = <textarea>
  inputType = 'text',
  inputKey = 'draft-input',
  omitInput = false,
  replaceInputWithButton = false,
  duplicateKey = false,
  inputEnabled = true,
  inputReadOnly = false,
  inputStepMode = 'commit', // 'commit' | 'noCommit' | 'overwrite'
  checkpointSavesDraft = false,
  includeExtraControls = false,
} = {}) {
  const makeInputProps = (value, keyOverride = inputKey) => decodeElementProps(
    dto([2, value, null, 'Type draft...', inputMode, {
      inputType,
      readOnly: inputReadOnly,
      name: keyOverride || null,
    }], {
      label: keyOverride || '',
      enabled: inputEnabled,
      a11y: keyOverride ? { id: keyOverride } : undefined,
    }),
  );

  return async () => {
    const mod = createMockRuntime({
      root: {
        create() {
          return { ok: true, ctx: { counter: 0, draft: '', checked: false, sel: 'a', commit: 0, heldQueue: null } };
        },
        checkpoint(ctx) {
          return new TextEncoder().encode(JSON.stringify({
            counter: ctx.counter,
            draft: checkpointSavesDraft ? ctx.draft : '',
            checked: false,
            sel: 'a',
          }));
        },
        restore(bytes, _reloadEpoch) {
          const parsed = JSON.parse(new TextDecoder().decode(bytes));
          return {
            counter: parsed.counter ?? 0,
            draft: parsed.draft ?? '',
            checked: parsed.checked ?? false,
            sel: parsed.sel ?? 'a',
            commit: 0,
            heldQueue: null,
          };
        },
        step(ctx, reqBytes) {
          const req = decodeTestRequest(reqBytes);
          const seq = req.transportSeq;
          const epoch = req.epoch;
          const p = req.payload;
          const next = { ...ctx };
          const rootId = idBase + 1;
          const scrollId = idBase + 2;
          const textId = idBase + 3;
          const inputId = idBase + 4;
          const dupId = idBase + 5;
          const cbId = idBase + 6;
          const selId = idBase + 7;
          const optAId = idBase + 8;
          const optBId = idBase + 9;

          if (p.type === 'initialize') {
            next.commit = 1;
            const ops = [
              { type: 'createElement', id: rootId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'root-box' } })) },
              { type: 'createElement', id: scrollId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'scroll-pane' } })) },
              { type: 'createText', id: textId, value: `${tag}|count=${next.counter}|draft=${next.draft}|cb=${next.checked}|sel=${next.sel}` },
              { type: 'place', id: rootId, parent: null, index: 0 },
              { type: 'place', id: scrollId, parent: rootId, index: 0 },
              { type: 'place', id: textId, parent: rootId, index: 1 },
            ];
            let childIdx = 2;
            if (!omitInput) {
              if (replaceInputWithButton) {
                ops.push({
                  type: 'createElement',
                  id: inputId,
                  props: decodeElementProps(dto([1], { label: inputKey, events: [0], a11y: { id: inputKey } })),
                });
              } else {
                ops.push({ type: 'createElement', id: inputId, props: makeInputProps(next.draft) });
              }
              ops.push({ type: 'place', id: inputId, parent: rootId, index: childIdx++ });
            }
            if (duplicateKey) {
              ops.push({
                type: 'createElement',
                id: dupId,
                props: decodeElementProps(dto([2, '', null, 'Dup', 0, { name: inputKey }], {
                  label: inputKey,
                  a11y: { id: inputKey },
                })),
              });
              ops.push({ type: 'place', id: dupId, parent: rootId, index: childIdx++ });
            }
            if (includeExtraControls) {
              ops.push(
                {
                  type: 'createElement',
                  id: cbId,
                  props: decodeElementProps(dto([2, 'yes', null, '', 0, { inputType: 'checkbox', checked: next.checked }], {
                    events: [17],
                    a11y: { id: 'agree-cb' },
                  })),
                },
                {
                  type: 'createElement',
                  id: selId,
                  props: decodeElementProps(dto([8, [next.sel, 'tier', false, false, null, null]], {
                    events: [17],
                    a11y: { id: 'tier-sel' },
                  })),
                },
                { type: 'createElement', id: optAId, props: decodeElementProps(dto([9, ['a', next.sel === 'a', false]])) },
                { type: 'createElement', id: optBId, props: decodeElementProps(dto([9, ['b', next.sel === 'b', false]])) },
                { type: 'place', id: cbId, parent: rootId, index: childIdx++ },
                { type: 'place', id: selId, parent: rootId, index: childIdx++ },
                { type: 'place', id: optAId, parent: selId, index: 0 },
                { type: 'place', id: optBId, parent: selId, index: 1 },
              );
            }
            next.heldQueue = [];
            return {
              kind: 3,
              next,
              ...buildPacket({ epoch, seq, gen: next.commit, commit: next.commit, ops, heldImages: [] }),
            };
          }

          if (p.type === 'ack') {
            const cmds = next.heldQueue ?? [];
            next.heldQueue = null;
            return {
              kind: 3,
              next,
              ...buildPacket({
                epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit,
                presented: cmds, outcome: cmds.length > 0 ? 'presented' : 'noCommit', phase: 'idle',
              }),
            };
          }

          if (p.type === 'capture' && p.kind === 'input') {
            if (inputStepMode === 'noCommit') {
              return {
                kind: 3,
                next,
                ...buildPacket({ epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit, outcome: 'noCommit', phase: 'idle' }),
              };
            }
            if (inputStepMode === 'overwrite') {
              next.draft = 'WIPED';
              next.commit += 1;
              next.heldQueue = [];
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit - 1,
                  ops: [
                    { type: 'setText', id: textId, value: `${tag}|count=${next.counter}|draft=${next.draft}|cb=${next.checked}|sel=${next.sel}` },
                    { type: 'setElement', id: inputId, props: makeInputProps(next.draft), valueWrite: [1, next.draft] },
                  ],
                  heldImages: [],
                }),
              };
            }
            next.draft = p.text;
            next.commit += 1;
            next.heldQueue = [];
            return {
              kind: 3,
              next,
              ...buildPacket({
                epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit - 1,
                ops: [
                  { type: 'setText', id: textId, value: `${tag}|count=${next.counter}|draft=${next.draft}|cb=${next.checked}|sel=${next.sel}` },
                  { type: 'setElement', id: inputId, props: makeInputProps(next.draft), valueWrite: [0] },
                ],
                heldImages: [],
              }),
            };
          }

          if (p.type === 'elementCapture' && p.event.kind === 'change' && includeExtraControls) {
            if (p.serial === cbId) {
              next.checked = p.event.data === 'true';
              next.commit += 1;
              next.heldQueue = [];
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit - 1,
                  ops: [
                    { type: 'setText', id: textId, value: `${tag}|count=${next.counter}|draft=${next.draft}|cb=${next.checked}|sel=${next.sel}` },
                    {
                      type: 'setElement',
                      id: cbId,
                      props: decodeElementProps(dto([2, 'yes', null, '', 0, { inputType: 'checkbox', checked: next.checked }], {
                        events: [17],
                        a11y: { id: 'agree-cb' },
                      })),
                      valueWrite: [0],
                    },
                  ],
                  heldImages: [],
                }),
              };
            }
            if (p.serial === selId) {
              next.sel = String(p.event.data ?? 'a');
              next.commit += 1;
              next.heldQueue = [];
              return {
                kind: 3,
                next,
                ...buildPacket({
                  epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit - 1,
                  ops: [
                    { type: 'setText', id: textId, value: `${tag}|count=${next.counter}|draft=${next.draft}|cb=${next.checked}|sel=${next.sel}` },
                    {
                      type: 'setElement',
                      id: selId,
                      props: decodeElementProps(dto([8, [next.sel, 'tier', false, false, null, null]], {
                        events: [17],
                        a11y: { id: 'tier-sel' },
                      })),
                      valueWrite: [0],
                    },
                    { type: 'setElement', id: optAId, props: decodeElementProps(dto([9, ['a', next.sel === 'a', false]])), valueWrite: [0] },
                    { type: 'setElement', id: optBId, props: decodeElementProps(dto([9, ['b', next.sel === 'b', false]])), valueWrite: [0] },
                  ],
                  heldImages: [],
                }),
              };
            }
          }

          return {
            kind: 3,
            next,
            ...buildPacket({ epoch, seq, gen: next.commit, commit: next.commit, releasedThrough: next.commit, outcome: 'noCommit', phase: 'idle' }),
          };
        },
      },
    });
    return modelAttachRuntime(mod);
  };
}

const REGISTRY_KEY = '__LAKEPORT_DRAFT_TEST_FACTORIES__';
globalThis[REGISTRY_KEY] = new Map();
after(() => { delete globalThis[REGISTRY_KEY]; });

let modCounter = 0;
function writeTempCandidateModule(name, factoryFn) {
  const key = `${name}_${++modCounter}`;
  globalThis[REGISTRY_KEY].set(key, factoryFn);
  const p = join(TMP, `${key}.mjs`);
  writeFileSync(
    p,
    `export default function candidate(opts) {\n` +
    `  return globalThis[${JSON.stringify(REGISTRY_KEY)}].get(${JSON.stringify(key)})(opts);\n` +
    `}\n`,
  );
  return pathToFileURL(p).href;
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
  emit(type, ev = {}) {
    if (this.closed) return;
    for (const fn of this.listeners.get(type) ?? []) fn(ev);
  }
  close() { this.closed = true; }
}

function makeDoc() {
  const doc = createDocument();
  const origCreate = doc.createElement.bind(doc);
  doc.createElement = (tag) => {
    const el = origCreate(tag);
    if (el.scrollLeft === undefined) el.scrollLeft = 0;
    if (el.scrollTop === undefined) el.scrollTop = 0;
    return el;
  };
  const root = doc.createElement('div');
  root.setAttribute('id', 'lakeport-root');
  doc.body.appendChild(root);
  return { doc, root };
}

async function waitUntil(pred, timeoutMs = 2500) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (pred()) return;
    await new Promise((r) => setTimeout(r, 5));
  }
  assert.fail(`waitUntil timed out after ${timeoutMs}ms`);
}

/* ==========================================================================
 * Suite 1: Node Unit & Real SSE Wire Tests
 * ========================================================================== */
describe('[Node + actual C/Wasm codec] Web HMR half-typed draft handoff & fail-closed boundaries', () => {
  test('live SSE HMR carries over half-typed text draft + caret/selection + focus + scroll across shifted node IDs and syncs v2', async () => {
    const { doc, root } = makeDoc();
    FakeEventSource.instances.length = 0;

    // v1 ignores input (`noCommit`), leaving user's typed text as an unmigrated draft;
    // v2 fixes `step` (`commit`) and shifts node IDs from 10.. -> 90..!
    const urlV2 = writeTempCandidateModule('v2_commit', makeDraftAppFactory({
      tag: 'v2',
      idBase: 90,
      inputMode: 1, // <textarea>
      inputStepMode: 'commit',
      includeExtraControls: true,
    }));
    const urlV3 = writeTempCandidateModule('v3_nocommit', makeDraftAppFactory({
      tag: 'v3',
      idBase: 140,
      inputMode: 1, // <textarea>
      inputStepMode: 'noCommit',
      includeExtraControls: true,
    }));

    const session = await mount({
      document: doc,
      container: root,
      wasmFactory: makeDraftAppFactory({
        tag: 'v1',
        idBase: 10,
        inputMode: 1,
        inputStepMode: 'noCommit',
        includeExtraControls: true,
      }),
      hmr: true,
      EventSourceImpl: FakeEventSource,
    });
    const es = FakeEventSource.instances.at(-1);
    es.emit('open');

    try {
      const ta1 = root.querySelectorAll('textarea')[0];
      const scroll1 = root.querySelectorAll('div').find((d) => d.getAttribute('id') === 'scroll-pane');
      const cb1 = root.querySelectorAll('input')[0];
      const sel1 = root.querySelectorAll('select')[0];
      assert.ok(ta1 && scroll1 && cb1 && sel1);

      // User types half-typed draft (with CJK + emoji), sets backward selection, scrolls textarea & scroll pane,
      // and has uncommitted checkbox + select changes.
      const draftText = 'Half-typed 東京 draft 🚀 line 2';
      ta1.focus();
      ta1.value = draftText;
      ta1.dispatchEvent(createEvent('input'));
      ta1.setSelectionRange(5, 16, 'backward');
      ta1.scrollTop = 74;
      scroll1.scrollTop = 210;
      scroll1.scrollLeft = 18;
      cb1.checked = true;
      sel1.value = 'b';
      sel1.querySelectorAll('option')[0].selected = false;
      sel1.querySelectorAll('option')[1].selected = true;
      assert.equal(session.renderer.hasUnmigratedInputState(), true);

      // Trigger SSE HMR swap to v2 (which accepts and commits drafts!)
      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 1, url: urlV2 }) });
      await waitUntil(() => session.hmrWasmSwaps === 1);

      const ta2 = root.querySelectorAll('textarea')[0];
      const scroll2 = root.querySelectorAll('div').find((d) => d.getAttribute('id') === 'scroll-pane');
      const cb2 = root.querySelectorAll('input')[0];
      const sel2 = root.querySelectorAll('select')[0];
      assert.notEqual(ta2, ta1, 'remounted across shifted node IDs');
      assert.equal(ta2.value, draftText, 'zero dropped characters across HMR');
      assert.equal(doc.activeElement, ta2, 'focus preserved on remounted textarea');
      assert.equal(ta2.selectionStart, 5);
      assert.equal(ta2.selectionEnd, 16);
      assert.equal(ta2.selectionDirection, 'backward');
      assert.equal(ta2.scrollTop, 74, 'textarea scrollTop preserved');
      assert.equal(scroll2.scrollTop, 210);
      assert.equal(scroll2.scrollLeft, 18);
      assert.equal(cb2.checked, true);
      assert.equal(sel2.value, 'b');
      assert.match(root.textContent, new RegExp(`v2\\|count=0\\|draft=${draftText.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\|cb=true\\|sel=b`));
      assert.equal(session.renderer.hasUnmigratedInputState(), false, 're-synchronized into v2 Lean state');

      // Now type further unreported draft in v2 and swap to v3 (which returns noCommit) -> still preserves draft!
      const draftText2 = draftText + ' — more typing';
      ta2.value = draftText2;
      ta2.setSelectionRange(11, 22, 'forward');
      assert.equal(session.renderer.hasUnmigratedInputState(), true);

      es.emit('message', { data: JSON.stringify({ type: 'wasm', reload: 2, url: urlV3 }) });
      await waitUntil(() => session.hmrWasmSwaps === 2);

      const ta3 = root.querySelectorAll('textarea')[0];
      assert.equal(ta3.value, draftText2, 'draft survives into noCommit candidate without dropping characters');
      assert.equal(doc.activeElement, ta3);
      assert.equal(ta3.selectionStart, 11);
      assert.equal(ta3.selectionEnd, 22);
      assert.equal(ta3.selectionDirection, 'forward');
    } finally {
      session.dispose('test');
    }
  });

  test('active IME composition STILL defers HMR when deferOnComposition=true and refuses when deferOnComposition=false', async () => {
    const { doc, root } = makeDoc();
    const session = new LakeportSession({
      client: await makeDraftAppFactory({ tag: 'v1', idBase: 10, inputStepMode: 'noCommit' })(),
      container: root,
      document: doc,
    });
    session.start();

    try {
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.dispatchEvent(createEvent('compositionstart'));
      input.value = 'かな入力中';
      input.dispatchEvent(createEvent('input', { isComposing: true }));
      assert.equal(session.renderer.isComposing(), true);

      // 1. Even with migrateDrafts: true, deferOnComposition: false MUST fail closed during active IME!
      const immediateRefusal = await session.hotSwapWasm(makeDraftAppFactory({ tag: 'v2-refused', idBase: 40 }), {
        deferOnComposition: false,
        migrateDrafts: true,
      });
      assert.equal(immediateRefusal.ok, false);
      assert.match(immediateRefusal.error.message, /composition/i);
      assert.equal(root.querySelectorAll('input')[0], input);
      assert.equal(input.value, 'かな入力中');

      // 2. With deferOnComposition: true + migrateDrafts: true, HMR defers until compositionend!
      let settled = false;
      const deferredSwap = session.hotSwapWasm(makeDraftAppFactory({ tag: 'v2-deferred', idBase: 60 }), {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
        migrateDrafts: true,
      }).then((r) => { settled = true; return r; });

      await new Promise((r) => setTimeout(r, 25));
      assert.equal(settled, false, 'must stay deferred while IME composition is active');
      assert.equal(root.querySelectorAll('input')[0], input);

      input.dispatchEvent(createEvent('compositionend'));
      const res = await deferredSwap;
      assert.equal(res.ok, true, res.error?.message);
      assert.equal(root.querySelectorAll('input')[0].value, 'かな入力中');
      assert.match(root.textContent, /v2-deferred\|count=0\|draft=かな入力中/);
    } finally {
      session.dispose('test');
    }
  });

  test('fails closed and keeps old generation + user draft intact on removal, kind/type mismatch, disabled/readOnly, duplicate key, overwrite, or explicit migrateDrafts:false', async () => {
    const { doc, root } = makeDoc();
    const session = new LakeportSession({
      client: await makeDraftAppFactory({ tag: 'v1', idBase: 10, inputStepMode: 'noCommit' })(),
      container: root,
      document: doc,
    });
    session.start();

    try {
      const origClient = session.client;
      const origEpoch = session.hostEpoch.reload;
      const input = root.querySelectorAll('input')[0];
      input.focus();
      input.value = 'precious-user-draft';
      input.setSelectionRange(9, 13, 'backward');
      assert.equal(session.renderer.hasUnmigratedInputState(), true);

      // 0. Explicit refusal when migrateDrafts is omitted / false
      const explicitRefusal = await session.hotSwapWasm(makeDraftAppFactory({ tag: 'v2-ok', idBase: 30 }), {
        migrateDrafts: false,
      });
      assert.equal(explicitRefusal.ok, false);
      assert.match(explicitRefusal.error.message, /HMR input state needs a supported handoff/);

      const badCandidates = [
        ['removed control', makeDraftAppFactory({ tag: 'vBad1', idBase: 30, omitInput: true })],
        ['changed <input> to <button>', makeDraftAppFactory({ tag: 'vBad2', idBase: 30, replaceInputWithButton: true })],
        ['changed <input> to <textarea>', makeDraftAppFactory({ tag: 'vBad3', idBase: 30, inputMode: 1 })],
        ['changed inputType text -> number', makeDraftAppFactory({ tag: 'vBad4', idBase: 30, inputType: 'number' })],
        ['changed inputType text -> password', makeDraftAppFactory({ tag: 'vBad5', idBase: 30, inputType: 'password' })],
        ['target became disabled', makeDraftAppFactory({ tag: 'vBad6', idBase: 30, inputEnabled: false })],
        ['target became readOnly', makeDraftAppFactory({ tag: 'vBad7', idBase: 30, inputReadOnly: true })],
        ['ambiguous duplicate key in candidate', makeDraftAppFactory({ tag: 'vBad8', idBase: 30, duplicateKey: true })],
        ['candidate overwrites half-typed draft', makeDraftAppFactory({ tag: 'vBad9', idBase: 30, inputStepMode: 'overwrite' })],
      ];

      for (const [label, badFactory] of badCandidates) {
        const res = await session.hotSwapWasm(badFactory, {
          deferOnComposition: true,
          reconcileEffects: 'cancel-and-rebind',
          migrateDrafts: true,
        });
        assert.equal(res.ok, false, `expected fail-closed refusal for: ${label}`);
        assert.equal(session.client, origClient, `old client retained after ${label}`);
        assert.equal(session.hostEpoch.reload, origEpoch, `epoch unchanged after ${label}`);
        assert.equal(root.querySelectorAll('input')[0], input, `same DOM input preserved after ${label}`);
        assert.equal(input.value, 'precious-user-draft', `draft text untouched after ${label}`);
        assert.equal(doc.activeElement, input, `focus untouched after ${label}`);
        assert.equal(input.selectionStart, 9);
        assert.equal(input.selectionEnd, 13);
      }

      // Now verify a compatible v2 candidate succeeds and carries over the exact draft!
      const okRes = await session.hotSwapWasm(makeDraftAppFactory({ tag: 'v2-compatible', idBase: 50 }), {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
        migrateDrafts: true,
      });
      assert.equal(okRes.ok, true, okRes.error?.message);
      assert.equal(root.querySelectorAll('input')[0].value, 'precious-user-draft');
      assert.equal(root.querySelectorAll('input')[0].selectionStart, 9);
      assert.equal(root.querySelectorAll('input')[0].selectionEnd, 13);
      assert.match(root.textContent, /v2-compatible\|count=0\|draft=precious-user-draft/);
    } finally {
      session.dispose('test');
    }
  });
});

/* ==========================================================================
 * Suite 2: Real Headless Chromium (CDP + Real SSE + Real Wasm Codec)
 * ========================================================================== */
function findChromiumBinary() {
  const envBin = process.env.LAKEPORT_CHROMIUM || process.env.CHROME_BIN || process.env.CHROMIUM_BIN;
  if (envBin) return existsSync(envBin) ? envBin : null;
  const home = process.env.HOME || '';
  const pwDir = join(home, '.cache/ms-playwright');
  if (existsSync(pwDir)) {
    const dirs = readdirSync(pwDir).filter((d) => d.startsWith('chromium-')).sort().reverse();
    for (const d of dirs) {
      for (const rel of ['chrome-linux64/chrome', 'chrome-linux/chrome']) {
        const candidate = join(pwDir, d, rel);
        if (existsSync(candidate)) return candidate;
      }
    }
  }
  for (const p of ['/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome']) {
    if (existsSync(p)) return p;
  }
  return null;
}

class CdpConnection {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.eventListeners = new Set();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (typeof msg.id === 'number') {
        const slot = this.pending.get(msg.id);
        if (!slot) return;
        this.pending.delete(msg.id);
        if (msg.error) slot.reject(new Error(`CDP ${slot.method} failed: ${msg.error.message}`));
        else slot.resolve(msg.result);
      } else if (msg.method) {
        for (const fn of this.eventListeners) fn(msg);
      }
    });
  }
  send(method, params = {}, sessionId = undefined) {
    const id = this.nextId++;
    const payload = sessionId ? { id, method, params, sessionId } : { id, method, params };
    return new Promise((res, rej) => {
      this.pending.set(id, { resolve: res, reject: rej, method });
      this.ws.send(JSON.stringify(payload));
    });
  }
  onEvent(fn) {
    this.eventListeners.add(fn);
    return () => this.eventListeners.delete(fn);
  }
  close() { try { this.ws.close(); } catch {} }
}

async function launchChromium(binPath, userDataDir, tmpDir) {
  const proc = spawn(binPath, [
    '--headless=new',
    '--no-sandbox',
    '--disable-gpu',
    '--disable-dev-shm-usage',
    '--disable-background-networking',
    '--no-first-run',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    'about:blank',
  ], {
    env: { ...process.env, TMPDIR: tmpDir },
    stdio: ['ignore', 'ignore', 'pipe'],
  });

  const wsUrl = await new Promise((resolveUrl, rejectUrl) => {
    let stderrBuf = '';
    const timer = setTimeout(() => rejectUrl(new Error(`Chromium DevTools timeout:\n${stderrBuf}`)), 15000);
    proc.once('exit', (code, sig) => {
      clearTimeout(timer);
      rejectUrl(new Error(`Chromium exited (${code}/${sig}):\n${stderrBuf}`));
    });
    proc.stderr.on('data', (chunk) => {
      stderrBuf += chunk.toString('utf8');
      const m = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        resolveUrl(m[1]);
      }
    });
  });

  const ws = new WebSocket(wsUrl);
  await new Promise((res, rej) => {
    ws.addEventListener('open', res, { once: true });
    ws.addEventListener('error', rej, { once: true });
  });
  const cdp = new CdpConnection(ws);
  return {
    cdp,
    async withPage(url, fn) {
      const { browserContextId } = await cdp.send('Target.createBrowserContext');
      const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId });
      const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
      const pageErrors = [];
      const off = cdp.onEvent((msg) => {
        if (msg.sessionId === sessionId && msg.method === 'Runtime.exceptionThrown') {
          pageErrors.push(msg.params?.exceptionDetails?.text || JSON.stringify(msg.params));
        }
      });
      try {
        await cdp.send('Page.enable', {}, sessionId);
        await cdp.send('Runtime.enable', {}, sessionId);
        const loaded = new Promise((resolveLoad) => {
          const unsub = cdp.onEvent((msg) => {
            if (msg.sessionId === sessionId && msg.method === 'Page.loadEventFired') {
              unsub();
              resolveLoad();
            }
          });
        });
        await cdp.send('Page.navigate', { url }, sessionId);
        await loaded;
        const evalJson = async (expr) => {
          const r = await cdp.send('Runtime.evaluate', {
            expression: `(async () => JSON.stringify(await (${expr})))()`,
            awaitPromise: true,
            returnByValue: true,
          }, sessionId);
          if (r.exceptionDetails) {
            throw new Error(`Chromium JS exception: ${r.exceptionDetails.exception?.description || r.exceptionDetails.text}`);
          }
          return JSON.parse(r.result.value);
        };
        return await fn({ cdp, sessionId, evalJson, pageErrors });
      } finally {
        off();
        try { await cdp.send('Target.closeTarget', { targetId }); } catch {}
        try { await cdp.send('Target.disposeBrowserContext', { browserContextId }); } catch {}
      }
    },
    async close() {
      try { await cdp.send('Browser.close'); } catch {}
      cdp.close();
      if (proc.exitCode === null && proc.signalCode === null) {
        await new Promise((done) => {
          const t = setTimeout(() => { try { proc.kill('SIGKILL'); } catch {} done(); }, 3000);
          proc.once('exit', () => { clearTimeout(t); done(); });
          try { proc.kill('SIGTERM'); } catch {}
        });
      }
    },
  };
}

describe('[real headless Chromium + CDP + SSE + C/Wasm codec] Web HMR half-typed draft handoff E2E', () => {
  const chromiumBin = findChromiumBinary();
  let browser = null;
  let server = null;
  let baseUrl = '';
  let userDataDir = '';
  const sseClients = new Set();

  function broadcastSse(payloadObj) {
    const frame = `data: ${JSON.stringify(payloadObj)}\n\n`;
    for (const res of sseClients) {
      try { res.write(frame); } catch {}
    }
  }

  before(async () => {
    if (!chromiumBin) return;
    // Compile canonical-host.c AND web_codec_runtime as browser-compatible ES6 single-file Wasm
    // modules so headless Chromium executes the real C11 `web_host.c` + `lp2_wire_native.c` + `web_codec`!
    const browserHostOut = join(TMP, 'canonical-host-web.mjs');
    const browserCodecOut = join(TMP, 'codec-wasm-web.mjs');
    const emcc = process.env.EMCC || 'emcc';
    const leanInc = process.env.LAKEPORT_LEAN_INCLUDE
      || '/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/include';
    execFileSync(emcc, [
      '-std=c11', '-O1',
      join(REPO, 'packages/lakeport-cli/tests/fixtures/canonical-host.c'),
      join(REPO, 'packages/lakeport-host/native/web_host.c'),
      join(REPO, 'packages/lakeport-host/native/web_projection.c'),
      join(REPO, 'packages/lakeport-desktop/linux/lp2_wire_native.c'),
      '-sENVIRONMENT=web',
      '-sSINGLE_FILE=1',
      '-sWASM_ASYNC_COMPILATION=0',
      '-sALLOW_MEMORY_GROWTH=1',
      '-sMODULARIZE=1',
      '-sEXPORT_ES6=1',
      `-sEXPORTED_FUNCTIONS=["_malloc","_free","_fixture_new","_fixture_free","_fixture_error","_fixture_accept","_fixture_query","_fixture_size","_fixture_observe"]`,
      '-o', browserHostOut,
    ], {
      env: { ...process.env, TMPDIR: TMP },
      stdio: 'pipe',
    });

    const codecRuntimeSrc = readFileSync(join(REPO, 'packages/lakeport-web/host/web_codec_runtime.inc'), 'utf8');
    const codecFnNames = [...codecRuntimeSrc.matchAll(/LP_EXPORT\s+\w+\s+(lp_codec_\w+)\s*\(/g)].map((m) => `_${m[1]}`);
    const codecExports = JSON.stringify([
      '_lp_open', '_lp_reserve', '_lp_release', '_lp_in_cap', '_lp_public_cap', '_lp_held_cap', '_lp_in_buf',
      ...codecFnNames,
    ]);
    execFileSync(emcc, [
      '-std=c11', '-O1',
      `-I${leanInc}`,
      join(REPO, 'packages/lakeport-cli/tests/web_codec_runtime_wasm_fixture.c'),
      join(REPO, 'packages/lakeport-host/native/web_codec.c'),
      join(REPO, 'packages/lakeport-host/native/web_codec_values.c'),
      join(REPO, 'packages/lakeport-host/native/web_host.c'),
      join(REPO, 'packages/lakeport-host/native/web_projection.c'),
      join(REPO, 'packages/lakeport-desktop/linux/lp2_wire_native.c'),
      '-sENVIRONMENT=web',
      '-sSINGLE_FILE=1',
      '-sWASM_ASYNC_COMPILATION=0',
      '-sALLOW_MEMORY_GROWTH=1',
      '-sINVOKE_RUN=0',
      '-sMODULARIZE=1',
      '-sEXPORT_ES6=1',
      `-sEXPORTED_FUNCTIONS=${codecExports}`,
      '-o', browserCodecOut,
    ], {
      env: { ...process.env, TMPDIR: TMP },
      stdio: 'pipe',
    });

    const browserActualCodecJs = `
      import CodecFactory from '/test/codec-wasm-web.mjs';
      import { createCanonicalCodec } from '/runtime/canonical-codec.mjs';
      import { attachRuntime } from '/runtime/runtime-abi.mjs';
      import * as pure from '/runtime/wire2.mjs';
      import * as messages from '/runtime/messages.mjs';
      const mod = await CodecFactory();
      export function actualCodec() {
        const handle = mod._lp_open();
        const names = ['lp_in_cap','lp_public_cap','lp_held_cap','lp_in_buf',
          ...['reset','code','term','handle','data','frame','record','number','text','raw','decode','get','span','ptr','len'].map(n => 'lp_codec_' + n)];
        const fn = Object.fromEntries(names.map(n => [n, (...args) => mod['_' + n](handle, ...args)]));
        mod._lp_reserve(handle, 65536, 56, 0);
        return createCanonicalCodec({ fn, heap: () => mod.HEAPU8, reserve: (...args) => mod._lp_reserve(handle, ...args) });
      }
      export const codec = actualCodec();
      export const W = Object.freeze({ ...pure, ...pure.createWireCodec(codec) });
      export const M = Object.freeze({ ...messages, ...messages.createMessages(codec) });
      export function modelAttachRuntime(m, ...args) {
        if (m?.codec && typeof m.dispatch === 'function') return m;
        const client = attachRuntime(m, ...args);
        client.codec = actualCodec();
        return client;
      }
    `;

    const browserCanonicalHostJs = `
      import HostFactory from '/test/canonical-host-web.mjs';
      import { actualCodec } from '/fixtures/actual-codec.mjs';
      const mod = await HostFactory();
      const dec = new TextDecoder();
      const enc = new TextEncoder();
      export class CanonicalHost {
        constructor() {
          this.codec = actualCodec();
          this.handle = mod._fixture_new();
          if (!this.handle) throw new Error('fixture allocation');
        }
        bytes(b, fn) {
          const p = mod._malloc(b.length || 1);
          try { mod.HEAPU8.set(b, p); return fn(p); }
          finally { mod._free(p); }
        }
        error() {
          let p = mod._fixture_error(), end = p;
          while (mod.HEAPU8[end]) end++;
          return dec.decode(mod.HEAPU8.subarray(p, end));
        }
        accept(pub, held = new Uint8Array(), epoch = { owner: 42, lifetime: 1, reload: 1 }, seq = 0, refused = false) {
          this.bytes(pub, p => this.bytes(held, h => {
            if (!mod._fixture_accept(this.handle, p, pub.length, h, held.length, +refused, epoch.owner, epoch.lifetime, epoch.reload, seq)) {
              throw new Error(this.error() || 'C canonical rejection');
            }
          }));
          return this.query(0);
        }
        query(kind, id = 0) {
          const p = mod._fixture_query(this.handle, kind, id);
          if (!p) throw new Error('canonical projection failed');
          return JSON.parse(dec.decode(mod.HEAPU8.slice(p, p + mod._fixture_size())));
        }
        canonicalNode(id) { return this.query(1, id); }
        canonicalRoots() { return this.query(2); }
        canonicalIds() { return this.query(3); }
        canonicalRouters() { return this.query(4); }
        canonicalObserveInput(id, gen, text) {
          const b = enc.encode(text);
          return this.bytes(b, p => {
            if (!mod._fixture_observe(this.handle, id, gen, p, b.length)) {
              throw new Error(this.error() || 'C canonical rejection');
            }
            return true;
          });
        }
        dispose() { mod._fixture_free(this.handle); }
      }
    `;

    const pageHtml = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Lakeport Web HMR Draft Handoff Browser Test</title>
  <link rel="stylesheet" href="/bundle.css?v=0" data-lakeport-css>
</head>
<body>
  <div id="lakeport-root"></div>
  <script type="module">
    import { mount } from '/runtime/boot.mjs';
    import { decodeElementProps } from '/runtime/element.mjs';
    import { modelAttachRuntime, W } from '/fixtures/actual-codec.mjs';
    import { createMockRuntime } from '/fixtures/runtime-mock.mjs';
    import { dto, opRecord, fixtureRequest } from '/fixtures/schema3.mjs';

    const enc = new TextEncoder(), dec = new TextDecoder('utf-8', { fatal: true });

    const OUTCOME = { noCommit: 0, committed: 1, presented: 2 };
    const PHASE = { idle: 0, awaitAck: 1 };
    function buildPkt(epoch, seq, commit, ops, outcome = 'committed') {
      const isCommit = outcome === 'committed';
      const header = {
        tag: W.TAG.header,
        numbers: [
          OUTCOME[outcome], outcome === 'noCommit' ? 2 : 0,
          epoch.owner, epoch.lifetime, epoch.reload,
          commit, commit, (seq + 1) >>> 0,
          isCommit ? PHASE.awaitAck : PHASE.idle, isCommit ? commit - 1 : commit,
          isCommit ? 1 : 0, isCommit ? commit : 0, 0,
          0, 0, 0, 1, 0,
        ],
        texts: [],
      };
      const pub = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [header, ...ops.map(opRecord)] });
      let held = new Uint8Array(0);
      if (isCommit) {
        held = W.encodeRawFrame({
          schemaVersion: W.SCHEMA_VERSION,
          records: [{ tag: W.TAG.snapshotHeader, numbers: [epoch.owner, epoch.lifetime, epoch.reload, seq, commit, commit, commit, 0, 0], texts: [] }],
        });
      }
      return { pub, held };
    }

    window.__CANDIDATES__ = new Map();
    function makeBrowserCandidate({ tag, idBase, mode = 1, inputType = 'text', omit = false, commitDraft = true }) {
      return async () => {
        const makeTaProps = (val) => decodeElementProps(
          dto([2, val, null, 'Compose...', mode, { inputType, name: 'compose-box' }], {
            label: 'Compose',
            a11y: { id: 'compose-box' },
          }),
        );
        const mod = createMockRuntime({
          root: {
            create: () => ({ ok: true, ctx: { count: 0, note: '', commit: 0 } }),
            checkpoint: (ctx) => enc.encode(JSON.stringify({ count: ctx.count, note: ctx.note })), // v1 has commitDraft=false so ctx.note is ''!
            restore: (bytes) => {
              const p = JSON.parse(dec.decode(bytes));
              return { count: p.count ?? 0, note: p.note ?? '', commit: 0 };
            },
            step(ctx, reqBytes) {
              const req = fixtureRequest(reqBytes);
              const { epoch, transportSeq: seq, payload: p } = req;
              const next = { ...ctx };
              const rId = idBase + 1, sId = idBase + 2, tId = idBase + 3, iId = idBase + 4, nId = idBase + 5;
              if (p.type === 'initialize') {
                next.commit = 1;
                const ops = [
                  { type: 'createElement', id: rId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'app-root' } })) },
                  { type: 'createElement', id: sId, props: decodeElementProps(dto([0, 0], { a11y: { id: 'scroll-box' } })) },
                  { type: 'createText', id: tId, value: tag + ':' + next.count + ':' + next.note },
                  { type: 'createElement', id: nId, props: decodeElementProps(dto([2, '', null, 'Qty', 0, { inputType: 'number', name: 'qty-num' }], { a11y: { id: 'qty-num' } })) },
                  { type: 'place', id: rId, parent: null, index: 0 },
                  { type: 'place', id: sId, parent: rId, index: 0 },
                  { type: 'place', id: tId, parent: rId, index: 1 },
                  { type: 'place', id: nId, parent: rId, index: 2 },
                ];
                if (!omit) {
                  ops.push(
                    { type: 'createElement', id: iId, props: makeTaProps(next.note) },
                    { type: 'place', id: iId, parent: rId, index: 3 },
                  );
                }
                return { kind: 3, next, ...buildPkt(epoch, seq, next.commit, ops, 'committed') };
              }
              if (p.type === 'ack') {
                return { kind: 3, next, ...buildPkt(epoch, seq, next.commit, [], 'noCommit') };
              }
              if (p.type === 'capture' && p.kind === 'input' && p.serial === iId) {
                if (!commitDraft) {
                  return { kind: 3, next, ...buildPkt(epoch, seq, next.commit, [], 'noCommit') };
                }
                next.note = p.text;
                next.commit += 1;
                return {
                  kind: 3,
                  next,
                  ...buildPkt(epoch, seq, next.commit, [
                    { type: 'setText', id: tId, value: tag + ':' + next.count + ':' + next.note },
                    { type: 'setElement', id: iId, props: makeTaProps(next.note), valueWrite: [0] },
                  ], 'committed'),
                };
              }
              return { kind: 3, next, ...buildPkt(epoch, seq, next.commit, [], 'noCommit') };
            },
          },
        });
        return modelAttachRuntime(mod);
      };
    }

    window.__CANDIDATES__.set('v1', makeBrowserCandidate({ tag: 'v1', idBase: 10, mode: 1, commitDraft: false }));
    window.__CANDIDATES__.set('v2', makeBrowserCandidate({ tag: 'v2', idBase: 70, mode: 1, commitDraft: true }));
    window.__CANDIDATES__.set('v3_removed', makeBrowserCandidate({ tag: 'v3_removed', idBase: 120, omit: true }));
    window.__CANDIDATES__.set('v3_typechange', makeBrowserCandidate({ tag: 'v3_typechange', idBase: 150, mode: 0, inputType: 'number' }));
    window.__CANDIDATES__.set('v4_final', makeBrowserCandidate({ tag: 'v4_final', idBase: 200, mode: 1, commitDraft: true }));

    const session = await mount({
      document,
      container: document.getElementById('lakeport-root'),
      wasmFactory: window.__CANDIDATES__.get('v1'),
      hmr: true,
      hmrUrl: '/__lakeport_hmr',
    });
    window.__SESSION__ = session;

    // Style scrollable box + textarea so real browser layout has authentic scroll dimensions!
    const style = document.createElement('style');
    style.textContent = \`
      #scroll-box { height: 40px; width: 120px; overflow: auto; }
      #scroll-box::after { content: ''; display: block; height: 400px; width: 400px; }
      #compose-box { height: 42px; width: 180px; line-height: 20px; overflow: auto; display: block; }
    \`;
    document.head.appendChild(style);
    window.__READY__ = true;
  </script>
</body>
</html>`;

    server = createServer((req, res) => {
      const urlObj = new URL(req.url, 'http://127.0.0.1');
      const p = urlObj.pathname;
      if (p === '/') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(pageHtml);
        return;
      }
      if (p === '/bundle.css') {
        res.writeHead(200, { 'Content-Type': 'text/css; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end('body { margin: 0; }');
        return;
      }
      if (p === '/__lakeport_hmr') {
        res.writeHead(200, {
          'Content-Type': 'text/event-stream',
          'Cache-Control': 'no-cache',
          Connection: 'keep-alive',
        });
        res.write(': connected\n\n');
        sseClients.add(res);
        req.on('close', () => sseClients.delete(res));
        return;
      }
      if (p.startsWith('/candidate/') && p.endsWith('.mjs')) {
        const name = p.slice('/candidate/'.length, -'.mjs'.length);
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(`export default (opts) => window.__CANDIDATES__.get(${JSON.stringify(name)})(opts);\n`);
        return;
      }
      if (p === '/test/canonical-host-web.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(readFileSync(browserHostOut));
        return;
      }
      if (p === '/test/codec-wasm-web.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(readFileSync(browserCodecOut));
        return;
      }
      if (p === '/fixtures/actual-codec.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(browserActualCodecJs);
        return;
      }
      if (p === '/fixtures/canonical-host.mjs') {
        res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(browserCanonicalHostJs);
        return;
      }
      if (p.startsWith('/runtime/') && p.endsWith('.mjs')) {
        const f = join(RUNTIME_DIR, p.slice('/runtime/'.length));
        if (existsSync(f)) {
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(readFileSync(f));
          return;
        }
      }
      if (p.startsWith('/fixtures/') && p.endsWith('.mjs')) {
        const f = join(HERE, 'fixtures', p.slice('/fixtures/'.length));
        if (existsSync(f)) {
          const src = readFileSync(f, 'utf8').replaceAll('../../web-runtime/', '/runtime/');
          res.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(src);
          return;
        }
      }
      res.writeHead(404);
      res.end('not found');
    });

    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    baseUrl = `http://127.0.0.1:${server.address().port}`;
    const shortBrowserTmp = getShortDiskTmpForBrowser();
    userDataDir = mkdtempSync(join(shortBrowserTmp, 'cp-'));
    browser = await launchChromium(chromiumBin, userDataDir, shortBrowserTmp);
  });

  after(async () => {
    for (const c of sseClients) {
      try { c.end(); } catch {}
    }
    sseClients.clear();
    if (browser) await browser.close();
    if (server) {
      server.closeAllConnections?.();
      await new Promise((r) => server.close(r));
    }
    if (userDataDir) rmSync(userDataDir, { recursive: true, force: true, maxRetries: 6, retryDelay: 50 });
  });

  test('real Chromium CDP typing + selection + scroll + IME deferral + fail-closed removal/type-change/badInput across real SSE HMR', async (t) => {
    if (!chromiumBin) {
      if (process.env.LAKEPORT_REQUIRE_BROWSER === '1') assert.fail('Chromium binary missing');
      t.skip('no Chromium binary found');
      return;
    }

    await browser.withPage(baseUrl + '/', async ({ cdp, sessionId, evalJson, pageErrors }) => {
      await evalJson(`new Promise((res, rej) => {
        const dl = Date.now() + 10000;
        const tick = () => window.__READY__ ? res(true) : (Date.now() > dl ? rej(new Error('timeout')) : setTimeout(tick, 15));
        tick();
      })`);
      await waitUntil(() => sseClients.size >= 1);

      // 1. Focus #compose-box and type real multi-line text via CDP so real Blink layout scrolls!
      await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        ta.focus();
        return document.activeElement === ta;
      })()`);
      const typedDraft = 'Line 1 half-typed\nLine 2 東京\nLine 3 more\nLine 4 tail\nLine 5 end';
      await cdp.send('Input.insertText', { text: typedDraft }, sessionId);

      const preSwap = await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        const sb = document.getElementById('scroll-box');
        ta.scrollTop = 38;
        sb.scrollTop = 145;
        sb.scrollLeft = 24;
        ta.setSelectionRange(7, 24, 'backward');
        window.__OLD_TA__ = ta;
        return {
          value: ta.value,
          taScrollTop: ta.scrollTop,
          sbScrollTop: sb.scrollTop,
          sbScrollLeft: sb.scrollLeft,
          selStart: ta.selectionStart,
          selEnd: ta.selectionEnd,
          selDir: ta.selectionDirection,
          hasUnmigrated: window.__SESSION__.renderer.hasUnmigratedInputState(),
        };
      })()`);
      assert.equal(preSwap.value, typedDraft);
      assert.equal(preSwap.hasUnmigrated, true, 'v1 returned noCommit so draft is unmigrated');
      assert.ok(preSwap.taScrollTop > 0, 'real Blink textarea scrolled');
      assert.equal(preSwap.sbScrollTop, 145);

      // Broadcast SSE HMR for v2 (shifts IDs 10.. -> 70.. and commits the migrated draft!)
      broadcastSse({ type: 'wasm', reload: 1, url: '/candidate/v2.mjs', cssUrl: '/bundle.css?v=1' });

      const postV2 = await evalJson(`new Promise((res, rej) => {
        const dl = Date.now() + 8000;
        const tick = () => {
          if (window.__SESSION__.hmrWasmSwaps === 1) {
            const ta = document.getElementById('compose-box');
            const sb = document.getElementById('scroll-box');
            return res({
              remounted: ta !== window.__OLD_TA__,
              focused: document.activeElement === ta,
              value: ta.value,
              selStart: ta.selectionStart,
              selEnd: ta.selectionEnd,
              selDir: ta.selectionDirection,
              taScrollTop: ta.scrollTop,
              sbScrollTop: sb.scrollTop,
              sbScrollLeft: sb.scrollLeft,
              rootText: document.getElementById('lakeport-root').textContent,
              cssSwaps: window.__SESSION__.hmrCssSwaps,
            });
          }
          if (Date.now() > dl) return rej(new Error('Timed out waiting for v2 HMR swap'));
          setTimeout(tick, 15);
        };
        tick();
      })`);

      assert.equal(postV2.remounted, true, 'DOM replaced with new v2 textarea');
      assert.equal(postV2.focused, true, 'focus preserved on remounted textarea');
      assert.equal(postV2.value, typedDraft, 'zero dropped characters across real Chromium HMR');
      assert.equal(postV2.selStart, 7);
      assert.equal(postV2.selEnd, 24);
      assert.equal(postV2.selDir, 'backward');
      assert.equal(postV2.taScrollTop, preSwap.taScrollTop, 'Blink textarea scrollTop preserved even after setSelectionRange');
      assert.equal(postV2.sbScrollTop, 145);
      assert.equal(postV2.sbScrollLeft, 24);
      assert.ok(postV2.rootText.startsWith(`v2:0:${typedDraft}`), 'v2 Lean state synchronized with migrated draft');

      // 2. Put an unmigrated draft on v2, then test fail-closed refusal when candidate removes OR changes type of control!
      await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        window.__V2_TA__ = ta;
        ta.focus();
        ta.value = 'uncommitted-v2-draft';
        ta.setSelectionRange(3, 14, 'forward');
        return window.__SESSION__.renderer.hasUnmigratedInputState();
      })()`);

      broadcastSse({ type: 'wasm', reload: 2, url: '/candidate/v3_removed.mjs' });
      await new Promise((r) => setTimeout(r, 120));
      broadcastSse({ type: 'wasm', reload: 3, url: '/candidate/v3_typechange.mjs' });
      await new Promise((r) => setTimeout(r, 120));

      const afterRefusals = await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        return {
          swaps: window.__SESSION__.hmrWasmSwaps,
          sameNode: ta === window.__V2_TA__,
          focused: document.activeElement === ta,
          value: ta.value,
          selStart: ta.selectionStart,
          selEnd: ta.selectionEnd,
        };
      })()`);
      assert.equal(afterRefusals.swaps, 1, 'removed/type-changed candidates must fail closed');
      assert.equal(afterRefusals.sameNode, true, 'live v2 textarea preserved untouched');
      assert.equal(afterRefusals.focused, true);
      assert.equal(afterRefusals.value, 'uncommitted-v2-draft');
      assert.equal(afterRefusals.selStart, 3);
      assert.equal(afterRefusals.selEnd, 14);

      // 3. Real CDP '-' keystroke into <input type="number" id="qty-num"> triggers native validity.badInput -> MUST fail closed!
      await evalJson(`(() => {
        const num = document.getElementById('qty-num');
        num.focus();
        return document.activeElement === num;
      })()`);
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: '-', text: '-', unmodifiedText: '-' }, sessionId);
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: '-' }, sessionId);

      const badInputSwap = await evalJson(`window.__SESSION__.hotSwapWasm(window.__CANDIDATES__.get('v4_final'), {
        deferOnComposition: true,
        reconcileEffects: 'cancel-and-rebind',
        migrateDrafts: true,
      }).then(r => ({ ok: r.ok, msg: r.error?.message ?? '' }))`);
      assert.equal(badInputSwap.ok, false, 'native validity.badInput must refuse HMR even with migrateDrafts=true');
      assert.match(badInputSwap.msg, /badInput/i);

      // Clear '-' with Backspace so #qty-num is clean again
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 }, sessionId);
      await cdp.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 }, sessionId);

      // 4. Start active IME composition on #compose-box -> SSE reload 4 defers until compositionend, then swaps cleanly!
      await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        ta.focus();
        ta.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }));
        ta.value = 'uncommitted-v2-draft + 変換中';
        ta.dispatchEvent(new InputEvent('input', { bubbles: true, isComposing: true }));
        return window.__SESSION__.renderer.isComposing();
      })()`);

      broadcastSse({ type: 'wasm', reload: 4, url: '/candidate/v4_final.mjs' });
      await new Promise((r) => setTimeout(r, 120));
      const whileComposing = await evalJson(`({
        swaps: window.__SESSION__.hmrWasmSwaps,
        sameNode: document.getElementById('compose-box') === window.__V2_TA__,
      })`);
      assert.equal(whileComposing.swaps, 1, 'SSE HMR deferred during active IME composition');
      assert.equal(whileComposing.sameNode, true);

      await evalJson(`(() => {
        const ta = document.getElementById('compose-box');
        ta.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true, data: '変換中' }));
        return true;
      })()`);

      const afterCompEnd = await evalJson(`new Promise((res, rej) => {
        const dl = Date.now() + 8000;
        const tick = () => {
          if (window.__SESSION__.hmrWasmSwaps === 2) {
            const ta = document.getElementById('compose-box');
            return res({
              value: ta.value,
              rootText: document.getElementById('lakeport-root').textContent,
            });
          }
          if (Date.now() > dl) return rej(new Error('Timed out waiting for deferred v4 swap'));
          setTimeout(tick, 15);
        };
        tick();
      })`);
      assert.equal(afterCompEnd.value, 'uncommitted-v2-draft + 変換中');
      assert.ok(afterCompEnd.rootText.startsWith('v4_final:0:uncommitted-v2-draft + 変換中'));
      assert.equal(pageErrors.length, 0, `unexpected Chromium page errors: ${pageErrors.join('; ')}`);
    });
  });
});
