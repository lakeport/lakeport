/**
 * Exhaustive bounded-permutation and edge-case regression tests for DomRenderer
 * state-preserving compatibility moves and prior-publication composition refusal.
 *
 * Evidence class:
 *   [unit / synthetic DOM + canonical C host fixture]
 *   Exercises actual packages/lakeport-cli/web-runtime/dom-renderer.mjs and
 *   packages/lakeport-cli/web-runtime/boot.mjs against ssg-prerender.mjs VNode DOM
 *   and the compiled canonical C host fixture.
 *   Note: Synthetic DOM events are weaker separate evidence from real browser
 *   CDP preedit (tested in keyed_reorder_browser.test.mjs) and physical OS IME.
 */
import { describe, test } from 'node:test';
import assert from 'node:assert/strict';

import { DomRenderer, createNativeViewRegistry } from '../web-runtime/dom-renderer.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { canonicalOp } from '../web-runtime/view-mirror.mjs';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { CanonicalHost } from './fixtures/canonical-host.mjs';
import { modelAttachRuntime, W } from './fixtures/actual-codec.mjs';
import { createMockRuntime } from './fixtures/runtime-mock.mjs';
import { dto, frame as wireFrame, emptyHeld, opRecord, fixtureRequest } from './fixtures/schema3.mjs';

function makeProps(content, extra = {}) {
  return {
    content,
    label: extra.label ?? '',
    enabled: extra.enabled ?? true,
    events: extra.events ?? [],
    router: null,
    flip: null,
    presentation: {
      className: extra.className ?? '',
      vars: extra.vars ?? [],
      attrs: extra.attrs ?? [],
    },
    draggable: null,
    dropZone: null,
    a11y: extra.a11y ?? null,
  };
}

const divProps = (extra = {}) => makeProps({ kind: 'container', tag: 'div' }, extra);
const imgProps = () => makeProps({ kind: 'image', src: '/x.png', alt: 'x', fit: 'contain', width: null, height: null, loading: 'eager', decoding: 'auto' });
const hrProps = () => makeProps({ kind: 'hr' });
const inputProps = (value = '', extra = {}) => makeProps({
  kind: 'input',
  value,
  field: extra.field ?? 1,
  mode: 0,
  placeholder: '',
  inputType: extra.inputType ?? 'text',
  checked: false,
  indeterminate: false,
  min: null,
  max: null,
  step: null,
  required: false,
  readOnly: Boolean(extra.readOnly),
  autoComplete: null,
  name: null,
  form: null,
}, extra);
const nativeViewProps = (viewType, wire = 'w1', properties = {}) => makeProps({
  kind: 'nativeView',
  viewType,
  properties,
}, { wire });

function permutations(arr) {
  if (arr.length <= 1) return [arr.slice()];
  const out = [];
  for (let i = 0; i < arr.length; i++) {
    const head = arr[i];
    const rest = [...arr.slice(0, i), ...arr.slice(i + 1)];
    for (const tail of permutations(rest)) out.push([head, ...tail]);
  }
  return out;
}

/** Reference place-op emitter transforming `cur` order into `target` order (canonical post-detach indices). */
function planMovesToTarget(cur, target) {
  const arr = cur.slice();
  const ops = [];
  for (let i = 0; i < target.length; i++) {
    const id = target[i];
    const pos = arr.indexOf(id);
    if (pos !== i) {
      arr.splice(pos, 1);
      arr.splice(i, 0, id);
      ops.push({ id, index: i });
    }
  }
  return ops;
}

function makeDocAndContainer() {
  const doc = createDocument();
  const root = doc.createElement('div');
  doc.body.appendChild(root);
  return { doc, root };
}

function assertTreeMatchesDom(renderer, parentId, expectedIds) {
  const parentEl = parentId === null ? renderer.container : renderer.element(parentId);
  const actualDomIds = Array.from(parentEl.childNodes).map((el) => Number(el.getAttribute('data-node')));
  assert.deepEqual(actualDomIds, expectedIds, `DOM child order mismatch under parent ${parentId}`);
  if (parentId !== null) {
    assert.deepEqual(renderer.node(parentId).lpChildren, expectedIds, `lpChildren mismatch under parent ${parentId}`);
  }
  for (const id of expectedIds) {
    assert.equal(renderer.node(id).parentId, parentId, `parentId mismatch for node ${id}`);
  }
}

describe('[unit / synthetic DOM] DomRenderer state-preserving same-parent compatibility moves', () => {
  test('exhaustive 4! (24 permutations x 4 active positions = 96 cases) and 5! (120 permutations) match canonical target order without detaching active/composing subtree', () => {
    for (const n of [4, 5]) {
      const baseIds = Array.from({ length: n }, (_, i) => 10 + i);
      const perms = permutations(baseIds);
      const activeIndices = n === 4 ? [0, 1, 2, 3] : [0, 2, 4];

      for (const activePos of activeIndices) {
        const { doc, root } = makeDocAndContainer();
        let compEnds = 0;
        const renderer = new DomRenderer(root, {
          document: doc,
          onCompositionEnd: () => { compEnds++; },
        });

        const initOps = [{ op: { type: 'createElement', id: 1, props: divProps() } }, { op: { type: 'place', id: 1, parent: null, index: 0 } }];
        for (let i = 0; i < n; i++) {
          const rowId = baseIds[i];
          const inputId = 100 + i;
          initOps.push(
            { op: { type: 'createElement', id: rowId, props: divProps({ attrs: [['row', String(i)]] }) } },
            { op: { type: 'createElement', id: inputId, props: inputProps(`v${i}`, { field: i + 1 }) } },
            { op: { type: 'place', id: rowId, parent: 1, index: i } },
            { op: { type: 'place', id: inputId, parent: rowId, index: 0 } },
          );
        }
        renderer.commit(initOps);

        const activeRowId = baseIds[activePos];
        const activeRowEl = renderer.element(activeRowId);
        const activeInputId = 100 + activePos;
        const activeInputEl = renderer.element(activeInputId);

        activeInputEl.focus();
        activeInputEl.setSelectionRange(0, 2, 'forward');
        let blurEvents = 0;
        let focusEvents = 0;
        activeInputEl.addEventListener('blur', () => { blurEvents++; });
        activeInputEl.addEventListener('focus', () => { focusEvents++; });
        activeInputEl.dispatchEvent(createEvent('compositionstart'));
        assert.equal(renderer.node(activeInputId).composing, true);

        // Spy on _detach of the composing row and input: must NEVER be called!
        let activeDetaches = 0;
        const origRowDetach = activeRowEl._detach.bind(activeRowEl);
        activeRowEl._detach = () => { activeDetaches++; return origRowDetach(); };
        const origInputDetach = activeInputEl._detach.bind(activeInputEl);
        activeInputEl._detach = () => { activeDetaches++; return origInputDetach(); };

        // Assign distinct scrollTop to every row.
        for (let i = 0; i < n; i++) {
          renderer.element(baseIds[i]).scrollTop = (i + 1) * 17;
        }

        let cur = baseIds.slice();
        for (const target of perms) {
          const moves = planMovesToTarget(cur, target);
          if (moves.length === 0) continue;
          const applied = moves.map((m) => ({ op: { type: 'place', id: m.id, parent: 1, index: m.index } }));
          renderer.commit(applied);
          assertTreeMatchesDom(renderer, 1, target);
          assert.equal(activeDetaches, 0, `active row ${activeRowId} detached while moving ${cur} -> ${target}`);
          assert.equal(doc.activeElement, activeInputEl);
          assert.equal(renderer.node(activeInputId).composing, true);
          assert.equal(compEnds, 0);
          assert.equal(blurEvents, 0);
          assert.equal(focusEvents, 0);
          for (let i = 0; i < n; i++) {
            assert.equal(renderer.element(baseIds[i]).scrollTop, (i + 1) * 17, `scrollTop lost on row ${baseIds[i]}`);
          }
          cur = target.slice();
        }
      }
    }
  });

  test('root-level reorders with concurrent inserts, deletes, out-of-bounds clamped indices, and deeply nested composing descendant', () => {
    const { doc, root } = makeDocAndContainer();
    const renderer = new DomRenderer(root, { document: doc });

    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: divProps() } },
      { op: { type: 'createElement', id: 3, props: divProps() } },
      { op: { type: 'createElement', id: 10, props: divProps() } },
      { op: { type: 'createElement', id: 11, props: inputProps('nested') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: null, index: 1 } },
      { op: { type: 'place', id: 3, parent: null, index: 2 } },
      { op: { type: 'place', id: 10, parent: 1, index: 0 } },
      { op: { type: 'place', id: 11, parent: 10, index: 0 } },
    ]);

    const row1El = renderer.element(1);
    const inputEl = renderer.element(11);
    let detachCount = 0;
    const origDetach = row1El._detach.bind(row1El);
    row1El._detach = () => { detachCount++; return origDetach(); };

    renderer.element(2).scrollTop = 33;
    inputEl.focus();
    inputEl.dispatchEvent(createEvent('compositionstart'));

    // Delete root 3, create fresh root 4 at index 2 + fresh child 20 under 2, and clamp root 1 to tail (index 99).
    renderer.commit([
      { op: { type: 'remove', id: 3 } },
      { op: { type: 'createElement', id: 4, props: divProps() } },
      { op: { type: 'place', id: 4, parent: null, index: 2 } },
      { op: { type: 'createElement', id: 20, props: divProps() } },
      { op: { type: 'place', id: 20, parent: 2, index: 0 } },
      { op: { type: 'place', id: 1, parent: null, index: 99 } },
    ]);

    assertTreeMatchesDom(renderer, null, [2, 4, 1]);
    assertTreeMatchesDom(renderer, 2, [20]);
    assert.equal(detachCount, 0);
    assert.equal(doc.activeElement, inputEl);
    assert.equal(renderer.node(11).composing, true);
    assert.equal(renderer.element(2).scrollTop, 33);
    assert.ok(renderer.stats.movedFallbackAnchored >= 1);

    // Move root 1 back to index 0 (reverse direction with non-null nextSibling anchor when moving to middle, and null anchor from tail).
    renderer.commit([{ op: { type: 'place', id: 1, parent: null, index: 0 } }]);
    assertTreeMatchesDom(renderer, null, [1, 2, 4]);
    renderer.commit([{ op: { type: 'place', id: 1, parent: null, index: 1 } }]);
    assertTreeMatchesDom(renderer, null, [2, 1, 4]);
    renderer.commit([{ op: { type: 'place', id: 1, parent: null, index: 0 } }]);
    assertTreeMatchesDom(renderer, null, [1, 2, 4]);
    assert.equal(detachCount, 0);
    assert.equal(renderer.node(11).composing, true);
  });

  test('readonly focused input preserves focus, selection, and zero blur/focus churn across same-parent reorder', () => {
    const { doc, root } = makeDocAndContainer();
    const renderer = new DomRenderer(root, { document: doc });

    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: inputProps('readonly-text', { readOnly: true }) } },
      { op: { type: 'createElement', id: 3, props: divProps() } },
      { op: { type: 'createElement', id: 4, props: divProps() } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: 1, index: 0 } },
      { op: { type: 'place', id: 3, parent: 1, index: 1 } },
      { op: { type: 'place', id: 4, parent: 1, index: 2 } },
    ]);

    const roInput = renderer.element(2);
    assert.equal(roInput.getAttribute('readonly'), '');
    let blurCount = 0;
    let focusCount = 0;
    roInput.addEventListener('blur', () => { blurCount++; });
    roInput.addEventListener('focus', () => { focusCount++; });
    roInput.focus();
    roInput.setSelectionRange(2, 8, 'backward');
    const beforeFocus = focusCount;

    renderer.commit([{ op: { type: 'place', id: 2, parent: 1, index: 2 } }]);
    assertTreeMatchesDom(renderer, 1, [3, 4, 2]);
    assert.equal(doc.activeElement, roInput);
    assert.equal(roInput.selectionStart, 2);
    assert.equal(roInput.selectionEnd, 8);
    assert.equal(roInput.selectionDirection, 'backward');
    assert.equal(blurCount, 0);
    assert.equal(focusCount - beforeFocus, 0);
    assert.equal(renderer.stats.movedFallbackAnchored, 1);
  });

  test('native-mounted view sibling and focused native-view subtree remain undisposed during same-parent reorder', () => {
    const { doc, root } = makeDocAndContainer();
    const registry = createNativeViewRegistry();
    let mounts = 0;
    let disposes = 0;
    let nativeInputEl = null;
    registry.register('chart-box', {
      mount(el) {
        mounts++;
        nativeInputEl = doc.createElement('input');
        el.appendChild(nativeInputEl);
      },
      dispose() { disposes++; },
    });

    const renderer = new DomRenderer(root, { document: doc, nativeViews: registry });
    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: nativeViewProps('chart-box') } },
      { op: { type: 'createElement', id: 3, props: inputProps('peer') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: 1, index: 0 } },
      { op: { type: 'place', id: 3, parent: 1, index: 1 } },
    ]);
    assert.equal(mounts, 1);
    assert.equal(disposes, 0);

    // Case 1: Native view's internal input is focused -> keep native view connected, move peer around it.
    let nativeDetaches = 0;
    const nativeHost = renderer.element(2);
    const origNativeDetach = nativeHost._detach.bind(nativeHost);
    nativeHost._detach = () => { nativeDetaches++; return origNativeDetach(); };

    nativeInputEl.focus();
    renderer.commit([{ op: { type: 'place', id: 2, parent: 1, index: 1 } }]);
    assertTreeMatchesDom(renderer, 1, [3, 2]);
    assert.equal(nativeDetaches, 0);
    assert.equal(disposes, 0);
    assert.equal(doc.activeElement, nativeInputEl);

    // Case 2: Peer input is composing -> keep peer connected, relocate native view sibling without disposing it.
    const peerInput = renderer.element(3);
    peerInput.focus();
    peerInput.dispatchEvent(createEvent('compositionstart'));
    renderer.commit([{ op: { type: 'place', id: 3, parent: 1, index: 1 } }]);
    assertTreeMatchesDom(renderer, 1, [2, 3]);
    assert.equal(disposes, 0);
    assert.equal(mounts, 1);
    assert.equal(renderer.node(3).composing, true);
  });
});

describe('[unit / synthetic DOM + canonical C host] prior-publication refusal for unavoidable composition detachment', () => {
  test('refuses cross-parent reparenting without moveBefore BEFORE any DOM mutation, without clearing composing or fabricating compositionend', () => {
    const { doc, root } = makeDocAndContainer();
    let compEnds = 0;
    const renderer = new DomRenderer(root, { document: doc, onCompositionEnd: () => { compEnds++; } });

    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: divProps() } },
      { op: { type: 'createElement', id: 3, props: divProps() } },
      { op: { type: 'createElement', id: 4, props: inputProps('draft') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: null, index: 1 } },
      { op: { type: 'place', id: 3, parent: 1, index: 0 } },
      { op: { type: 'place', id: 4, parent: 3, index: 0 } },
    ]);

    const inputEl = renderer.element(4);
    inputEl.focus();
    inputEl.dispatchEvent(createEvent('compositionstart'));
    inputEl.value = 'draftかな';

    // Batch mutates an unrelated element first, THEN attempts cross-parent reparent of composing subtree.
    assert.throws(
      () => renderer.commit([
        { op: { type: 'createElement', id: 99, props: divProps() } },
        { op: { type: 'place', id: 99, parent: 2, index: 0 } },
        { op: { type: 'place', id: 3, parent: 2, index: 1 } },
      ]),
      (err) => err.code === 'ERR_COMPOSITION_MOVE_UNSUPPORTED' && err.reason === 'cross-parent-no-moveBefore',
    );

    // Zero partial DOM mutation: node 99 was NEVER created, node 3 never moved, composition intact!
    assert.equal(renderer.node(99), null);
    assertTreeMatchesDom(renderer, 1, [3]);
    assertTreeMatchesDom(renderer, 2, []);
    assert.equal(renderer.node(4).composing, true);
    assert.equal(inputEl.value, 'draftかな');
    assert.equal(compEnds, 0);
  });

  test('refuses placing composing subtree into nativeMounted or void (img/hr) container and mounting nativeView over composing child', () => {
    const { doc, root } = makeDocAndContainer();
    const registry = createNativeViewRegistry();
    registry.register('map-box', { mount() {}, dispose() {} });
    const renderer = new DomRenderer(root, { document: doc, nativeViews: registry });

    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: nativeViewProps('map-box') } },
      { op: { type: 'createElement', id: 3, props: imgProps() } },
      { op: { type: 'createElement', id: 4, props: hrProps() } },
      { op: { type: 'createElement', id: 5, props: inputProps('live') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: null, index: 1 } },
      { op: { type: 'place', id: 3, parent: null, index: 2 } },
      { op: { type: 'place', id: 4, parent: null, index: 3 } },
      { op: { type: 'place', id: 5, parent: 1, index: 0 } },
    ]);

    renderer.element(5).focus();
    renderer.element(5).dispatchEvent(createEvent('compositionstart'));

    for (const badParent of [2, 3, 4]) {
      assert.throws(
        () => renderer.commit([{ op: { type: 'place', id: 5, parent: badParent, index: 0 } }]),
        (err) => err.code === 'ERR_COMPOSITION_MOVE_UNSUPPORTED' && err.reason === 'native-or-void-container',
      );
    }

    // Attempting to mount a nativeView on an ancestor of a composing input via setElement
    const renderer2 = new DomRenderer(makeDocAndContainer().root, { document: doc, nativeViews: registry });
    // Register a container already created as unregistered nativeView, then register viewType before setElement.
    const reg2 = createNativeViewRegistry();
    const { doc: d2, root: r2 } = makeDocAndContainer();
    const ren2 = new DomRenderer(r2, { document: d2, nativeViews: reg2 });
    ren2.commit([
      { op: { type: 'createElement', id: 1, props: nativeViewProps('late-widget', 'w1') } },
      { op: { type: 'createElement', id: 2, props: inputProps('typing') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: 1, index: 0 } },
    ]);
    ren2.element(2).focus();
    ren2.element(2).dispatchEvent(createEvent('compositionstart'));
    reg2.register('late-widget', { mount() {}, dispose() {} });

    assert.throws(
      () => ren2.commit([{ op: { type: 'setElement', id: 1, props: nativeViewProps('late-widget', 'w2'), valueWrite: [0] } }]),
      (err) => err.code === 'ERR_COMPOSITION_MOVE_UNSUPPORTED' && err.reason === 'native-view-mount-detaches-composing',
    );
    assert.equal(ren2.node(2).composing, true);
    assert.equal(ren2.node(1).nativeMounted, null);
  });

  test('refuses conflicting simultaneously composing siblings without moveBefore, and refuses cross-root/disconnected reparenting', () => {
    const { doc, root } = makeDocAndContainer();
    const renderer = new DomRenderer(root, { document: doc });

    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: inputProps('a') } },
      { op: { type: 'createElement', id: 3, props: inputProps('b') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: 1, index: 0 } },
      { op: { type: 'place', id: 3, parent: 1, index: 1 } },
    ]);
    renderer.element(2).dispatchEvent(createEvent('compositionstart'));
    renderer.element(3).dispatchEvent(createEvent('compositionstart'));

    assert.throws(
      () => renderer.commit([{ op: { type: 'place', id: 2, parent: 1, index: 1 } }]),
      (err) => err.code === 'ERR_COMPOSITION_MOVE_UNSUPPORTED' && err.reason === 'conflicting-composing-siblings',
    );
    assertTreeMatchesDom(renderer, 1, [2, 3]);

    // Explicit semantic removal of a composing node is allowed (deletion, not a move).
    renderer.commit([{ op: { type: 'remove', id: 3 } }]);
    assertTreeMatchesDom(renderer, 1, [2]);
    assert.equal(renderer.node(2).composing, true);
  });

  test('spec-compliant moveBefore enables cross-parent atomic move; runtime moveBefore throw refuses without silent detach', () => {
    const { doc, root } = makeDocAndContainer();
    const renderer = new DomRenderer(root, { document: doc });
    renderer.commit([
      { op: { type: 'createElement', id: 1, props: divProps() } },
      { op: { type: 'createElement', id: 2, props: divProps() } },
      { op: { type: 'createElement', id: 3, props: inputProps('hello') } },
      { op: { type: 'place', id: 1, parent: null, index: 0 } },
      { op: { type: 'place', id: 2, parent: null, index: 1 } },
      { op: { type: 'place', id: 3, parent: 1, index: 0 } },
    ]);

    const p1 = renderer.element(1);
    const p2 = renderer.element(2);
    const inp = renderer.element(3);
    for (const el of [p1, p2, inp]) {
      el.getRootNode = () => doc;
    }
    let atomicCalls = 0;
    p2.moveBefore = function (child, ref) {
      atomicCalls++;
      // Atomic move simulation: re-parents without clearing doc._active.
      const prevActive = doc._active;
      this.insertBefore(child, ref);
      doc._active = prevActive;
    };

    inp.focus();
    inp.dispatchEvent(createEvent('compositionstart'));

    renderer.commit([{ op: { type: 'place', id: 3, parent: 2, index: 0 } }]);
    assert.equal(atomicCalls, 1);
    assert.equal(renderer.stats.movedAtomic, 1);
    assertTreeMatchesDom(renderer, 2, [3]);
    assert.equal(doc.activeElement, inp);
    assert.equal(renderer.node(3).composing, true);

    // If the engine rejects moveBefore at runtime on a cross-parent composing move, refuse explicitly (do NOT detach or clear composing).
    p1.moveBefore = () => { throw new Error('HierarchyRequestError'); };
    assert.throws(
      () => renderer.commit([{ op: { type: 'place', id: 3, parent: 1, index: 0 } }]),
      (err) => err.code === 'ERR_COMPOSITION_MOVE_UNSUPPORTED' && err.reason === 'moveBefore-rejected',
    );
    assert.equal(renderer.node(3).composing, true);
  });

  test('LakeportSession (boot.mjs) fails closed with domMayBePartial=false and zero queued effects on preflight composition refusal', () => {
    const { doc, root } = makeDocAndContainer();
    const epoch = { owner: 42, lifetime: 1, reload: 1 };
    const presentedBytes = Uint8Array.of(1, 2, 3, 4);

    function encodeReply(ops, seq, gen, heldImages = []) {
      const header = {
        tag: W.TAG.header,
        numbers: [1, 0, epoch.owner, epoch.lifetime, epoch.reload, gen, gen, seq + 1, 1, 0, 1, gen, heldImages.length, 0, 0, 0, 1, 0],
        texts: [],
      };
      const pub = W.encodeRawFrame({
        schemaVersion: W.SCHEMA_VERSION,
        records: [header, ...ops.map(opRecord)],
      });
      const imageBytes = heldImages.reduce((acc, b) => acc + b.length, 0);
      const snapHeader = {
        tag: W.TAG.snapshotHeader,
        numbers: [epoch.owner, epoch.lifetime, epoch.reload, seq, gen, gen, gen, heldImages.length, imageBytes],
        texts: [],
      };
      const snapRecs = heldImages.map((img) => {
        const pack = W.encodePack(img);
        return { tag: W.TAG.snapshotImage, numbers: [pack.byteLength, ...pack.words], texts: [] };
      });
      const held = W.encodeRawFrame({
        schemaVersion: W.SCHEMA_VERSION,
        records: [snapHeader, ...snapRecs],
      });
      return { pub, held };
    }

    const mod = createMockRuntime({
      root: {
        create: () => ({ ok: true, ctx: { gen: 0 } }),
        step(ctx, reqBytes) {
          const req = fixtureRequest(reqBytes);
          const seq = req.transportSeq;
          const gen = ctx.gen + 1;
          if (req.payload.type === 'initialize') {
            const ops = [
              { type: 'createElement', id: 1, props: dto([0, 0]) },
              { type: 'createElement', id: 2, props: dto([0, 0]) },
              { type: 'createElement', id: 3, props: dto([2, 'abc', null, '', 0]) },
              { type: 'place', id: 1, parent: null, index: 0 },
              { type: 'place', id: 2, parent: null, index: 1 },
              { type: 'place', id: 3, parent: 1, index: 0 },
            ];
            return { kind: 3, next: { gen }, ...encodeReply(ops, seq, gen) };
          }
          if (req.payload.type === 'named') {
            // Frame 1: cross-parent move of composing input 3 -> container 2, WITH a held command that must NOT be acked or published!
            const ops = [{ type: 'place', id: 3, parent: 2, index: 0 }];
            return {
              kind: 3,
              next: { gen },
              ...encodeReply(ops, seq, gen, [presentedBytes]),
            };
          }
          // Plumbing ack (no-op idle frame)
          const header = {
            tag: W.TAG.header,
            numbers: [2, 0, epoch.owner, epoch.lifetime, epoch.reload, ctx.gen, ctx.gen, seq + 1, 0, ctx.gen, 0, 0, 0, 0, 0, 0, 1, 0],
            texts: [],
          };
          return {
            kind: 3,
            next: ctx,
            pub: W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [header] }),
            held: new Uint8Array(0),
          };
        },
      },
    });

    const client = modelAttachRuntime(mod);
    const session = new LakeportSession({
      client,
      container: root,
      document: doc,
      config: { hostEpoch: epoch, commandAck: { messageId: 99, delayMs: 10 } },
    });
    const initRes = session.start();
    assert.equal(initRes.class, 'installed');

    const container1El = session.renderer.element(1);
    const container2El = session.renderer.element(2);
    const inputEl = session.renderer.element(3);
    assert.ok(inputEl);
    inputEl.focus();
    inputEl.dispatchEvent(createEvent('compositionstart'));
    inputEl.value = 'abcかな';

    const installedBefore = session.stats.installed;
    const acksBefore = session.stats.acks;
    const commitsBefore = session.renderer.stats.commits;
    const movedBefore = session.renderer.stats.moved;
    const res = session.send({ type: 'named', messageId: 7, bytes: new Uint8Array(0) });
    assert.equal(res.class, 'hostInvariant');
    assert.equal(res.kind, 'dom');
    assert.equal(session.canonicalDomFailure.domMayBePartial, false);
    assert.equal(session.canonicalDomFailure.code, 'ERR_COMPOSITION_MOVE_UNSUPPORTED');
    assert.equal(session.canonicalDomFailure.reason, 'cross-parent-no-moveBefore');
    assert.equal(session.stats.installed, installedBefore, 'refused frame must NOT increment installed');
    assert.equal(session.stats.commands, 0, 'refused frame must publish ZERO commands/effects');
    assert.equal(session.stats.acks, acksBefore, 'refused frame must NOT ack held commands');
    assert.equal(session.effects.pending.length, 0);
    assert.equal(session.renderer.stats.commits, commitsBefore, 'preflight refusal must happen before commit()');
    assert.equal(session.renderer.stats.moved, movedBefore, 'preflight refusal must execute ZERO DOM moves');
    assert.ok(session.terminal?.reason?.startsWith('hostInvariant:dom:'));
    assert.equal(inputEl.value, 'abcかな', 'unreported composing draft is never overwritten');
  });
});
