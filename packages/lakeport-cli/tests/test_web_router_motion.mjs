/**
 * Standalone Node.js test suite for Lakeport Web runtime router wire codecs,
 * LakeportSession router reflection/navigation actions, and DomRenderer
 * cross-parent typed FLIP Web Animations motion.
 */
import assert from 'node:assert/strict';

import { M as boundMessages } from './fixtures/actual-codec.mjs';
const {
  NAVIGATE_ID,
  BACK_ID,
  DRAG_DROP_ID,
  MessageError,
  encodeNavigate,
  decodeNavigate,
  encodeBack,
  encodeDragDrop,
} = boundMessages;
import {decodeElementProps} from '../web-runtime/element.mjs';
import {CanonicalHost} from './fixtures/canonical-host.mjs';
import {opRecord} from './fixtures/schema3.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { DomRenderer } from '../web-runtime/dom-renderer.mjs';
import { W as Wire2 } from './fixtures/actual-codec.mjs';

/* -------------------------------------------------------------------------- */
/* Minimal test harness                                                       */
/* -------------------------------------------------------------------------- */

const results = [];

async function runTest(section, name, fn) {
  try {
    await fn();
    results.push({ section, name, ok: true });
    console.log(`  PASS  [${section}] ${name}`);
  } catch (err) {
    results.push({ section, name, ok: false, err });
    console.error(`  FAIL  [${section}] ${name}`);
    console.error(err);
  }
}

/* -------------------------------------------------------------------------- */
/* schema3 canonical Reply2 frame builders & MockLp2Client                         */
/* -------------------------------------------------------------------------- */

const OUTCOME_CODE = Object.freeze({
  noCommit: 0,
  committed: 1,
  presented: 2,
  remounting: 3,
  retired: 4,
});

const NO_COMMIT_CODE = Object.freeze({
  denied: 0,
  noHandler: 1,
  observationOnly: 2,
});

const PHASE_CODE = Object.freeze({
  idle: 0,
  awaitAck: 1,
  awaitRemountAck: 2,
  retired: 3,
});

const READINESS_CODE = Object.freeze({
  acceptExternal: 0,
  drainObserver: 1,
  halted: 2,
});

const encodeOpRecord=opRecord;

function buildStyledReplyFrame({
  epoch = { owner: 42, lifetime: 1, reload: 1 },
  inboundSeq,
  generation = 1,
  commit = 1,
  outcome = 'committed',
  noCommit = 'observationOnly',
  phase = 'awaitAck',
  releasedThrough = 0,
  inputConsumed = true,
  readiness = 'acceptExternal',
  ops = [],
}) {
  const nextTransportSeq = (inboundSeq + 1) >>> 0;
  const outcomeWord = OUTCOME_CODE[outcome];
  const reasonWord = outcome === 'noCommit' ? NO_COMMIT_CODE[noCommit] : 0;
  const headerRecord = {
    tag: Wire2.TAG.header,
    numbers: [
      outcomeWord,
      reasonWord,
      epoch.owner,
      epoch.lifetime,
      epoch.reload,
      generation,
      commit,
      nextTransportSeq,
      PHASE_CODE[phase],
      releasedThrough,
      ...(phase === 'awaitAck' ? [1, commit, 0] : [0, 0, 0]),
      0, 0, 0, // undispatched summary: none
      inputConsumed ? 1 : 0,
      READINESS_CODE[readiness],
    ],
    texts: [],
  };

  const replyBytes = Wire2.encodeRawFrame({
    schemaVersion: Wire2.SCHEMA_VERSION,
    records: [headerRecord, ...ops.map(encodeOpRecord)],
  });

  return replyBytes;
}

class MockLp2Client {
  codec = Wire2;
  constructor(handler, { hostEpoch = { owner: 42, lifetime: 1, reload: 1 } } = {}) {
    this.canonical=new CanonicalHost(); this.handler = handler;
    this.hostEpoch = hostEpoch;
    this.lifecycleState = 0; // LP2_UNINIT
    this.dispatched = [];
    this.info = Object.freeze({
      caps: Object.freeze({ public: 1048576, held: 1048576 }),
    });
  }

  init() {
    this.lifecycleState = 1; // LP2_READY
    return { ok: true, status: 0, statusName: 'LP2_OK', lifecycle: this.lifecycleState };
  }

  dispose() {
    this.lifecycleState = 2; // LP2_DISPOSED
    return { ok: true, status: 0, statusName: 'LP2_OK', lifecycle: this.lifecycleState };
  }

  lifecycle() {
    return this.lifecycleState;
  }

  acceptCanonical(){return this.canonical.accept(this.last.publicBytes,this.last.heldBytes,this.last.request.epoch,this.last.request.transportSeq);}
  canonicalNode(id){return this.canonical.canonicalNode(id);} canonicalRoots(){return this.canonical.canonicalRoots();} canonicalIds(){return this.canonical.canonicalIds();} canonicalRouters(){return this.canonical.canonicalRouters();}
  dispatch(requestBytes, caps) {
    assert.ok(requestBytes instanceof Uint8Array, 'dispatch expects Uint8Array requestBytes');
    const decoded = Wire2.decodeRequest2(requestBytes);
    const entry = { requestBytes: requestBytes.slice(), decoded, caps: { ...caps } };
    this.dispatched.push(entry);

    let spec;
    if (decoded.payload.type === 'ack') {
      assert.equal(decoded.payload.generation, this.lastGeneration);
      assert.equal(decoded.payload.hostDeliveryCommit, this.lastCommit);
      spec = {generation:this.lastGeneration,commit:this.lastCommit,
        outcome:'presented',phase:'idle',releasedThrough:this.lastCommit,ops:[]};
    } else {
      const domainIndex=this.dispatched.filter(x=>x.decoded.payload.type!=='ack').length-1;
      spec = this.handler(decoded, domainIndex, caps);
    }
    if (spec?.rawResult) return spec.rawResult;

    const publicBytes = buildStyledReplyFrame({
      epoch: spec.epoch ?? this.hostEpoch,
      inboundSeq: decoded.transportSeq,
      generation: spec.generation ?? 1,
      commit: spec.commit ?? 1,
      outcome: spec.outcome ?? 'committed',
      noCommit: spec.noCommit ?? 'observationOnly',
      phase: spec.phase ?? 'awaitAck',
      releasedThrough: spec.releasedThrough ?? 0,
      inputConsumed: spec.inputConsumed ?? true,
      readiness: spec.readiness ?? 'acceptExternal',
      ops: spec.ops ?? [],
    });

    this.lastGeneration=spec.generation??1;this.lastCommit=spec.commit??1;
    const heldBytes=(spec.phase??'awaitAck')==='awaitAck' ? Wire2.encodeRawFrame({schemaVersion:3,
      records:[{tag:Wire2.TAG.snapshotHeader,numbers:[this.hostEpoch.owner,this.hostEpoch.lifetime,
        this.hostEpoch.reload,decoded.transportSeq,this.lastGeneration,this.lastCommit,0,0,0],texts:[]}]}) : new Uint8Array();
    return this.last={class:'installed',token:this.dispatched.length,publicBytes,heldBytes,request:decoded};
  }
}

/* -------------------------------------------------------------------------- */
/* Self-contained headless DOM stub (MockElement / MockDocument)              */
/* -------------------------------------------------------------------------- */

class MockStyleDeclaration {
  constructor() {
    this.props = new Map();
  }
  setProperty(name, value) {
    this.props.set(String(name), String(value));
  }
  removeProperty(name) {
    const prev = this.props.get(String(name)) ?? '';
    this.props.delete(String(name));
    return prev;
  }
  getPropertyValue(name) {
    return this.props.get(String(name)) ?? '';
  }
}

function makeRect({ left = 0, top = 0, width = 0, height = 0 } = {}) {
  return {
    left,
    top,
    width,
    height,
    right: left + width,
    bottom: top + height,
    x: left,
    y: top,
  };
}

class MockElement {
  constructor(tagName, ownerDocument, { rootConnected = false } = {}) {
    this.nodeType = 1;
    this.tagName = String(tagName).toUpperCase();
    this.ownerDocument = ownerDocument;
    this._rootConnected = rootConnected;
    this.parentNode = null;
    this.parentElement = null;
    this.children = [];
    this._attrs = new Map();
    this.style = new MockStyleDeclaration();
    this.listeners = new Map();
    this.textContent = '';
    this.value = '';
    this.disabled = false;
    this.rectResolver = null;
    this.animations = [];
  }

  get childNodes(){return this.children;}
  get firstChild() {
    return this.children[0] ?? null;
  }

  get isConnected() {
    let cur = this;
    while (cur) {
      if (cur._rootConnected) return true;
      cur = cur.parentNode;
    }
    return false;
  }

  get attributes() {
    const out = [];
    for (const [name, value] of this._attrs.entries()) {
      out.push({ name, value });
    }
    return out;
  }

  setAttribute(name, value) {
    this._attrs.set(String(name), String(value));
  }

  getAttribute(name) {
    const k = String(name);
    return this._attrs.has(k) ? this._attrs.get(k) : null;
  }

  hasAttribute(name) {
    return this._attrs.has(String(name));
  }

  removeAttribute(name) {
    this._attrs.delete(String(name));
  }

  appendChild(child) {
    if (child.parentNode) child.remove();
    child.parentNode = this;
    child.parentElement = this;
    this.children.push(child);
    return child;
  }

  insertBefore(child, refNode) {
    if (refNode === null || refNode === undefined) return this.appendChild(child);
    if (child === refNode) return child;
    const refCheck = this.children.indexOf(refNode);
    if (refCheck < 0) throw new Error('insertBefore: reference node is not a child of this element');
    if (child.parentNode) child.remove();
    const idx = this.children.indexOf(refNode);
    this.children.splice(idx, 0, child);
    child.parentNode = this;
    child.parentElement = this;
    return child;
  }

  remove() {
    const p = this.parentNode;
    if (!p) return;
    const idx = p.children.indexOf(this);
    if (idx >= 0) p.children.splice(idx, 1);
    this.parentNode = null;
    this.parentElement = null;
  }

  replaceWith(replacement) {
    const p = this.parentNode;
    if (!p) return;
    if (replacement.parentNode) replacement.remove();
    const idx = p.children.indexOf(this);
    if (idx >= 0) {
      p.children[idx] = replacement;
      replacement.parentNode = p;
      replacement.parentElement = p;
    }
    this.parentNode = null;
    this.parentElement = null;
  }

  contains(other) {
    let cur = other;
    while (cur) {
      if (cur === this) return true;
      cur = cur.parentNode;
    }
    return false;
  }

  addEventListener(type, fn) {
    let set = this.listeners.get(type);
    if (!set) {
      set = new Set();
      this.listeners.set(type, set);
    }
    set.add(fn);
  }

  removeEventListener(type, fn) {
    this.listeners.get(type)?.delete(fn);
  }

  matches(selector) {
    const attrEq = /^\[([a-zA-Z0-9_-]+)="([^"]*)"\]$/.exec(selector);
    if (attrEq) return this.getAttribute(attrEq[1]) === attrEq[2];
    const attrPres = /^\[([a-zA-Z0-9_-]+)\]$/.exec(selector);
    if (attrPres) return this.hasAttribute(attrPres[1]);
    return this.tagName === selector.toUpperCase();
  }

  querySelectorAll(selector) {
    const matches = [];
    const visit = el => {
      for (const child of el.children) {
        if (child.matches(selector)) matches.push(child);
        visit(child);
      }
    };
    visit(this);
    return matches;
  }

  setRect(rectOrFn) {
    this.rectResolver = typeof rectOrFn === 'function' ? rectOrFn : () => rectOrFn;
  }

  getBoundingClientRect() {
    if (this.rectResolver) return makeRect(this.rectResolver(this));
    if (this.ownerDocument?.defaultRectResolver) {
      const resolved = this.ownerDocument.defaultRectResolver(this);
      if (resolved) return makeRect(resolved);
    }
    return makeRect();
  }

  animate(keyframes, options) {
    const record = {
      keyframes: structuredClone(keyframes),
      options: structuredClone(options),
    };
    this.animations.push(record);
    this.ownerDocument?.animationLog.push({ element: this, ...record });
    return { cancel() {}, finish() {} };
  }
}

class MockDocument {
  constructor({ defaultRectResolver = null } = {}) {
    this.defaultRectResolver = defaultRectResolver;
    this.animationLog = [];
    this.activeElement = null;
    this.listeners = new Map();
    this.defaultView = {
      addEventListener: () => {},
      removeEventListener: () => {},
      performance: { now: () => 0 },
    };
    this.body = new MockElement('body', this, { rootConnected: true });
  }

  createElement(tagName) {
    return new MockElement(tagName, this);
  }

  addEventListener(type, fn) {
    let set = this.listeners.get(type);
    if (!set) {
      set = new Set();
      this.listeners.set(type, set);
    }
    set.add(fn);
  }

  removeEventListener(type, fn) {
    this.listeners.get(type)?.delete(fn);
  }
}

/* ========================================================================== */
/* PART 1 — web-runtime/messages.mjs Router Wire Codecs                           */
/* ========================================================================== */

await runTest('Part 1: messages.mjs', 'NAVIGATE_ID === 3 and BACK_ID === 4 constants', () => {
  assert.equal(NAVIGATE_ID, 3);
  assert.equal(BACK_ID, 4);
  assert.equal(DRAG_DROP_ID, 2);
});

await runTest('Part 1: messages.mjs', 'encodeNavigate / decodeNavigate round-trips paths, queries, percent-encoding, UTF-8, and null/undefined defaults', () => {
  const urls = [
    '/',
    '/board/task/42',
    '/board/task/42?tab=notes&filter=in%20progress&sort=desc',
    '/projets/tâche-étoile/🚀?q=日本語&tag=αβγ',
  ];
  for (const url of urls) {
    const bytes = encodeNavigate(url);
    assert.ok(bytes instanceof Uint8Array);
    assert.equal(decodeNavigate(bytes), url);
  }

  assert.equal(decodeNavigate(encodeNavigate(null)), '/');
  assert.equal(decodeNavigate(encodeNavigate(undefined)), '/');
  assert.equal(decodeNavigate(encodeNavigate()), '/');
});

await runTest('Part 1: messages.mjs', 'underlying Wire2.decodeDataPayload shape of encodeNavigate and encodeBack', () => {
  const navBytes = encodeNavigate('/x');
  const navPayload = Wire2.decodeDataPayload(navBytes);
  assert.equal(navPayload.moduleEpoch, 0);
  assert.equal(navPayload.code.tag, 'string');
  assert.equal(navPayload.term.tag, 'string');
  assert.equal(navPayload.term.s, '/x');

  const backBytes = encodeBack();
  const backPayload = Wire2.decodeDataPayload(backBytes);
  assert.equal(backPayload.moduleEpoch, 0);
  assert.equal(backPayload.code.tag, 'unit');
  assert.equal(backPayload.term.tag, 'unit');
  assert.equal(Wire2.bytesEqual(backBytes, Wire2.encodeUnitPayload()), true);
});

await runTest('Part 1: messages.mjs', 'decodeNavigate fails closed with MessageError(code="navigate") on invalid payloads', () => {
  const invalidPayloads = [
    { label: 'encodeBack()', bytes: encodeBack() },
    { label: 'encodeDragDrop(1, 2)', bytes: encodeDragDrop(1, 2) },
    {
      label: 'moduleEpoch: 1',
      bytes: Wire2.encodeDataPayload({
        moduleEpoch: 1,
        code: Wire2.Code.string,
        term: Wire2.Term.string('/x'),
      }),
    },
    {
      label: 'mismatched term tag (.unit under .string code)',
      bytes: Wire2.encodeDataPayload({
        moduleEpoch: 0,
        code: Wire2.Code.string,
        term: Wire2.Term.unit,
      }),
    },
  ];

  for (const { label, bytes } of invalidPayloads) {
    assert.throws(
      () => decodeNavigate(bytes),
      err => {
        assert.ok(err instanceof MessageError, `expected MessageError for ${label}`);
        assert.equal(err.code, 'navigate');
        return true;
      },
      `decodeNavigate should reject ${label}`,
    );
  }
});

/* ========================================================================== */
/* PART 2 — web-runtime/boot.mjs LakeportSession Router Reflection & Actions  */
/* ========================================================================== */

await runTest('Part 2: boot.mjs', 'unrouted state returns currentUrl() === null and canGoBack() === false', () => {
  const client = new MockLp2Client(() => ({
    generation: 1,
    commit: 1,
    ops: [
      {type:'createElement',id:1,props:decodeElementProps([[0, 4], "", true, [], null, null, ["plain-shell", [], []], null, null])},
      { type: 'place', id: 1, parent: null, index: 0 },
    ],
  }));

  const session = new LakeportSession({ client });
  // Before start()
  assert.equal(session.currentUrl(), null);
  assert.equal(session.canGoBack(), false);

  // After start() without any lp-url / lp-can-back attributes
  const r = session.start();
  assert.equal(r.class, 'installed');
  assert.equal(session.terminal, null);
  assert.equal(session.currentUrl(), null);
  assert.equal(session.canGoBack(), false);
});

await runTest('Part 2: boot.mjs', 'LakeportSession start(), navigate(), back(), lp-can-back variants, and awaitAck plumbing', () => {
  let step = 0;
  const client = new MockLp2Client(req => {
    step++;
    if (step === 1) {
      // 1. start() -> initialize
      assert.equal(req.payload.type, 'initialize');
      return {
        generation: 1,
        commit: 1,
        phase: 'awaitAck',
        ops: [
          {type:'createElement',id:1,props:decodeElementProps([[0, 0], "", true, [], ["/board", false], null, ["router-shell", [], []], null, null])},
          { type: 'place', id: 1, parent: null, index: 0 },
        ],
      };
    }

    if (step === 2) {
      // 2. session.navigate('/board/task/42?tab=notes&q=café') — reply in awaitAck to verify plumbing too
      assert.equal(req.payload.type, 'named');
      assert.equal(req.payload.messageId, NAVIGATE_ID);
      assert.equal(decodeNavigate(req.payload.bytes), '/board/task/42?tab=notes&q=café');
      return {
        generation: 1,
        commit: 2,
        phase: 'awaitAck',
        ops: [{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], ["/board/task/42?tab=notes&q=caf\u00e9", true], null, ["router-shell", [], []], null, null])}],
      };
    }

    if (step === 3) {
      // 4. session.navigate('/board/task/42/edit') testing lp-can-back = '1'
      assert.equal(req.payload.type, 'named');
      assert.equal(req.payload.messageId, NAVIGATE_ID);
      assert.equal(decodeNavigate(req.payload.bytes), '/board/task/42/edit');
      return {
        generation: 1,
        commit: 3,
        phase: 'awaitAck',
        ops: [{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], ["/board/task/42/edit", true], null, ["router-shell", [], []], null, null])}],
      };
    }

    if (step === 4) {
      // 5. session.back() -> pops to '/board' with lp-can-back = 'false'
      assert.equal(req.payload.type, 'named');
      assert.equal(req.payload.messageId, BACK_ID);
      assert.equal(Wire2.bytesEqual(req.payload.bytes, encodeBack()), true);
      return {
        generation: 1,
        commit: 4,
        phase: 'awaitAck',
        ops: [{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], ["/board", false], null, ["router-shell", [], []], null, null])}],
      };
    }

    throw new Error(`Unexpected request step ${step}: ${JSON.stringify(req.payload.type)}`);
  });

  const session = new LakeportSession({ client });

  const rStart = session.start();
  assert.equal(rStart.class, 'installed');
  assert.equal(session.currentUrl(), '/board');
  assert.equal(session.canGoBack(), false);

  const rNav1 = session.navigate('/board/task/42?tab=notes&q=café');
  assert.equal(rNav1.class, 'installed');
  assert.equal(session.session.phase, 'idle'); // Ack plumbing completed automatically
  assert.equal(session.currentUrl(), '/board/task/42?tab=notes&q=café');
  assert.equal(session.canGoBack(), true);
  assert.equal(client.dispatched[2].decoded.payload.type, 'named');
  assert.equal(client.dispatched[2].decoded.payload.messageId, 3);
  assert.equal(decodeNavigate(client.dispatched[2].decoded.payload.bytes), '/board/task/42?tab=notes&q=café');
  assert.equal(client.dispatched[3].decoded.payload.type, 'ack');

  const rNav2 = session.navigate('/board/task/42/edit');
  assert.equal(rNav2.class, 'installed');
  assert.equal(session.currentUrl(), '/board/task/42/edit');
  assert.equal(session.canGoBack(), true); // '1' is truthy for canGoBack()

  const rBack = session.back();
  assert.equal(rBack.class, 'installed');
  assert.equal(client.dispatched[6].decoded.payload.type, 'named');
  assert.equal(client.dispatched[6].decoded.payload.messageId, 4);
  assert.equal(Wire2.bytesEqual(client.dispatched[6].decoded.payload.bytes, encodeBack()), true);
  assert.equal(session.currentUrl(), '/board');
  assert.equal(session.canGoBack(), false);
  assert.equal(session.terminal, null);
});

await runTest('Part 2: boot.mjs', 'custom router message ID overrides (navigateId: 30, backId: 40)', () => {
  const client = new MockLp2Client((req, idx) => {
    if (idx === 0) {
      return {
        generation: 1,
        commit: 1,
        ops: [
          {type:'createElement',id:1,props:decodeElementProps([[0, 0], "", true, [], ["/", false], null, ["", [], []], null, null])},
          { type: 'place', id: 1, parent: null, index: 0 },
        ],
      };
    }
    if (idx === 1) {
      return {
        generation: 1,
        commit: 2,
        ops: [{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], ["/settings", true], null, ["", [], []], null, null])}],
      };
    }
    return {
      generation: 1,
      commit: 3,
      ops: [{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], ["/", false], null, ["", [], []], null, null])}],
    };
  });

  const session = new LakeportSession({
    client,
    config: { router: { navigateId: 30, backId: 40 } },
  });

  session.start();
  assert.equal(session.currentUrl(), '/');
  assert.equal(session.canGoBack(), false);

  session.navigate('/settings');
  assert.equal(client.dispatched[2].decoded.payload.type, 'named');
  assert.equal(client.dispatched[2].decoded.payload.messageId, 30);
  assert.equal(decodeNavigate(client.dispatched[2].decoded.payload.bytes), '/settings');
  assert.equal(session.currentUrl(), '/settings');
  assert.equal(session.canGoBack(), true);

  session.back();
  assert.equal(client.dispatched[4].decoded.payload.type, 'named');
  assert.equal(client.dispatched[4].decoded.payload.messageId, 40);
  assert.equal(Wire2.bytesEqual(client.dispatched[4].decoded.payload.bytes, encodeBack()), true);
  assert.equal(session.currentUrl(), '/');
  assert.equal(session.canGoBack(), false);
});

/* ========================================================================== */
/* PART 3 — web-runtime/dom-renderer.mjs Cross-Parent [data-flip-id] FLIP     */
/* ========================================================================== */

await runTest('Part 3: dom-renderer.mjs', 'initial mount, cross-parent FLIP animate(), and sub-pixel deadzone (< 1px)', () => {
  const doc = new MockDocument();
  const container = doc.createElement('div');
  doc.body.appendChild(container);

  const renderer = new DomRenderer(container, { document: doc });
  assert.equal(renderer.stats.commits, 0);

  // Commit 0 -> 1: mount two columns (10, 20) and card (100) with flip-id="task-42" inside parent 10

  renderer.commit(
    [
      { op: {type:'createElement',id:10,props:decodeElementProps([[0, 3], "", true, [], null, null, ["col-todo", [], []], null, null]) }, removed: null },
      { op: { type: 'place', id: 10, parent: null, index: 0 }, removed: null },
      { op: {type:'createElement',id:20,props:decodeElementProps([[0, 3], "", true, [], null, null, ["col-doing", [], []], null, null]) }, removed: null },
      { op: { type: 'place', id: 20, parent: null, index: 1 }, removed: null },
      { op: {type:'createElement',id:100,props:decodeElementProps([[0, 0], "", true, [], null, ["task-42", "280", 4], ["card", [], []], null, null]) }, removed: null },
      { op: { type: 'place', id: 100, parent: 10, index: 0 }, removed: null },
    ],

  );

  const col10 = renderer.element(10);
  const col20 = renderer.element(20);
  const card100 = renderer.element(100);

  // Configure per-element layout resolver keyed by current parent & subpixel nudge attribute
  card100.setRect(el => {
    if (el.parentElement === col10) {
      return { left: 20, top: 60, width: 260, height: 80 };
    }
    if (el.parentElement === col20) {
      if (el.getAttribute('data-nudge') === 'subpixel') {
        // Shifts by dx = 340 - 339.5 = +0.5px, dy = 110 - 110.75 = -0.75px
        return { left: 339.5, top: 110.75, width: 260, height: 80 };
      }
      return { left: 340, top: 110, width: 260, height: 80 };
    }
    return { left: 0, top: 0, width: 0, height: 0 };
  });

  assert.equal(renderer.stats.commits, 1);
  assert.equal(renderer.node(100).props.flip.identity, 'task-42');
  assert.equal(card100.parentElement, col10);
  assert.equal(card100.animations.length, 0, 'animate() must NOT fire on initial mount');

  // Commit 1 -> 2: move card 100 from parent 10 to parent 20
  renderer.commit(
    [{ op: { type: 'place', id: 100, parent: 20, index: 0 }, removed: null }],
    [],
  );

  assert.equal(renderer.stats.commits, 2);
  assert.equal(renderer.element(100), card100);
  assert.equal(card100.parentElement, col20);
  assert.equal(col10.children.length, 0);
  assert.equal(col20.children[0], card100);
  assert.equal(card100.animations.length, 1, 'animate() must be called once on cross-parent move');
  assert.deepEqual(card100.animations[0], {
    keyframes: [
      { transform: 'translate(-320px, -50px)' },
      { transform: 'translate(0px, 0px)' },
    ],
    options: {
      duration: 280,
      easing: 'ease-in-out',
    },
  });

  // Commit 2 -> 3: sub-pixel deadzone shift (dx = 0.5, dy = -0.75, both |delta| < 1px)
  renderer.commit([{op:{type:'setElement',id:100,valueWrite:[0],props:decodeElementProps([[0, 0], "", true, [], null, ["task-42", "280", 4], ["card", [], [["nudge", "subpixel"]]], null, null])}}]);

  assert.equal(renderer.stats.commits, 3);
  assert.equal(card100.getAttribute('data-nudge'), 'subpixel');
  assert.equal(card100.animations.length, 1, 'animate() must NOT fire for < 1px sub-pixel shifts');
});

await runTest('Part 3: integration', 'end-to-end LakeportSession + DomRenderer navigate() + cross-parent FLIP animation', () => {
  const doc = new MockDocument({
    defaultRectResolver(el) {
      if (el.getAttribute('data-node') !== '100') return null;
      const parentNodeId = el.parentElement?.getAttribute('data-node');
      if (parentNodeId === '10') return { left: 24, top: 80, width: 240, height: 72 };
      if (parentNodeId === '20') return { left: 324, top: 145, width: 240, height: 72 };
      return null;
    },
  });
  const container = doc.createElement('div');
  doc.body.appendChild(container);

  const client = new MockLp2Client((req, idx) => {
    if (idx === 0) {
      assert.equal(req.payload.type, 'initialize');
      return {
        generation: 1,
        commit: 1,
        ops: [
          {type:'createElement',id:1,props:decodeElementProps([[0, 4], "", true, [], ["/board", false], null, ["", [], []], null, null])},
          { type: 'place', id: 1, parent: null, index: 0 },
          {type:'createElement',id:10,props:decodeElementProps([[0, 3], "", true, [], null, null, ["lane-a", [], []], null, null])},
          { type: 'place', id: 10, parent: 1, index: 0 },
          {type:'createElement',id:20,props:decodeElementProps([[0, 3], "", true, [], null, null, ["lane-b", [], []], null, null])},
          { type: 'place', id: 20, parent: 1, index: 1 },
          {type:'createElement',id:100,props:decodeElementProps([[0, 0], "", true, [], null, ["card-7", "280", 4], ["board-card", [], []], null, null])},
          { type: 'place', id: 100, parent: 10, index: 0 },
        ],
      };
    }

    if (idx === 1) {
      assert.equal(req.payload.type, 'named');
      assert.equal(req.payload.messageId, NAVIGATE_ID);
      assert.equal(decodeNavigate(req.payload.bytes), '/board?moved=7');
      return {
        generation: 1,
        commit: 2,
        ops: [{ type: 'place', id: 100, parent: 20, index: 0 },{type:'setElement',id:1,valueWrite:[0],props:decodeElementProps([[0, 4], "", true, [], ["/board?moved=7", true], null, ["", [], []], null, null])}],
      };
    }

    throw new Error(`Unexpected dispatch index ${idx}`);
  });

  const session = new LakeportSession({ client, container, document: doc });

  const startRes = session.start();
  assert.equal(startRes.class, 'installed');
  assert.equal(session.terminal, null);
  assert.equal(session.currentUrl(), '/board');
  assert.equal(session.canGoBack(), false);

  const cardEl = session.renderer.element(100);
  assert.ok(cardEl, 'card 100 element should be mounted');
  assert.equal(session.renderer.node(100).props.flip.identity, 'card-7');
  assert.equal(cardEl.parentElement, session.renderer.element(10));
  assert.equal(cardEl.animations.length, 0);

  const navRes = session.navigate('/board?moved=7');
  assert.equal(navRes.class, 'installed');
  assert.equal(session.terminal, null);
  assert.equal(session.currentUrl(), '/board?moved=7');
  assert.equal(session.canGoBack(), true);
  assert.equal(cardEl.parentElement, session.renderer.element(20));
  assert.equal(cardEl.animations.length, 1);
  // dx = 24 - 324 = -300, dy = 80 - 145 = -65
  assert.deepEqual(cardEl.animations[0], {
    keyframes: [
      { transform: 'translate(-300px, -65px)' },
      { transform: 'translate(0px, 0px)' },
    ],
    options: {
      duration: 280,
      easing: 'ease-in-out',
    },
  });
});

/* -------------------------------------------------------------------------- */
/* Summary & Exit Code                                                        */
/* -------------------------------------------------------------------------- */

const passed = results.filter(r => r.ok).length;
const failed = results.length - passed;
console.log(`\nWeb Router & Motion Tests: ${passed}/${results.length} passed, ${failed} failed.`);
if (failed > 0) {
  process.exit(1);
}
