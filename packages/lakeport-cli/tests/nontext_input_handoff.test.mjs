import test from 'node:test';
import assert from 'node:assert/strict';
import { DomRenderer } from '../web-runtime/dom-renderer.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { createDocument } from '../web-runtime/ssg-prerender.mjs';

// Direct semantic DTO projection + production renderer/SSG DOM. This suite does
// not exercise the C packet validator, compiled Lean, or browser normalization.
const input = (type, { value = '', checked = false, indeterminate = false, enabled = true } = {}) =>
  decodeElementProps([[2, value, null, '', 0, [type, checked, indeterminate]],
    '', enabled, [], null, null, ['', [], []], null, null]);
function host() {
  const document = createDocument(), container = document.createElement('main');
  document.body.appendChild(container);
  return new DomRenderer(container, { document });
}
const create = (id, props) => ({ op: { type: 'createElement', id, props } });
const set = (id, props) => ({ op: { type: 'setElement', id, props, valueWrite: [0] } });

test('checkbox default/on and authored submission values have productive handoff', () => {
  const r = host();
  try {
    r.commit([create(1, input(8)), create(2, input(8, { value: 'yes', checked: true }))]);
    assert.equal(r.element(1).value, 'on');
    assert.equal(r.hasUnmigratedInputState(), false);
    r.commit([set(2, input(8, { checked: true }))]);
    assert.equal(r.element(2).value, 'on', 'cleared authored value returns to default/on');
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(2).value = 'unreported-submission-value';
    assert.equal(r.hasUnmigratedInputState(), true);
  } finally { r.dispose(); }
});

test('unreported checkedness and indeterminate state block even empty or unrelated commits', () => {
  const r = host();
  try {
    r.commit([create(1, input(8)), create(2, input(0))]);
    r.element(1).checked = true;
    r.commit([]);
    r.commit([set(2, input(0, { enabled: false }))]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, input(8, { checked: true }))]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(1).indeterminate = true;
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, input(8, { checked: true, indeterminate: true }))]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('radio checkedness changes in either group member block until both canonical states advance', () => {
  const r = host();
  try {
    r.commit([create(1, input(9, { checked: true })), create(2, input(9))]);
    // The SSG DOM has no native radio-group behavior; model both OS changes.
    r.element(1).checked = false; r.element(2).checked = true;
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(2, input(9, { checked: true }))]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, input(9))]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('selected files block even when a platform supplies no display filename', () => {
  const r = host();
  try {
    r.commit([create(1, input(11, { value: 'metadata-is-not-a-File' }))]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(1).files = { length: 1 };
    assert.equal(r.hasUnmigratedInputState(), true);
    r.element(1).files = { length: 0 };
    r.element(1).value = 'C:\\fakepath\\secret.txt';
    assert.equal(r.hasUnmigratedInputState(), true);
    r.element(1).value = '';
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('disabled controls and composition retain the same handoff protection', () => {
  const r = host();
  try {
    r.commit([create(1, input(8, { enabled: false }))]);
    r.element(1).checked = true;
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, input(8, { enabled: false, checked: true }))]);
    r.node(1).composing = true;
    assert.equal(r.hasUnmigratedInputState(), true);
    r.node(1).composing = false;
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('accepted text preserve remains productive while an ignored edit stays unmigrated', () => {
  const r = host();
  try {
    r.commit([create(1, input(0, { value: 'old' }))]);
    r.element(1).value = 'new';
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, input(0, { value: 'new' }))]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(1).value = 'ignored'; r.commit([]);
    assert.equal(r.hasUnmigratedInputState(), true);
  } finally { r.dispose(); }
});

const semantic = content => decodeElementProps([content, '', true, [], null, null, ['', [], []], null, null]);
const select = (value = 'a', multiple = false) => semantic([8, [value, null, multiple, false, null, null]]);
const option = (value, selected = false) => semantic([9, [value, selected, false]]);
const group = () => semantic([10, ['Group', false]]);
const place = (id, parent, index) => ({ op: { type: 'place', id, parent, index } });
function optionsHost(multiple = false) {
  const r = host();
  r.commit([create(1, select('a', multiple)), create(2, group()),
    create(3, option('a', true)), create(4, option('b')), create(5, option('c')),
    place(2, 1, 0), place(3, 2, 0), place(4, 2, 1), place(5, 1, 1)]);
  return r;
}

test('single select value changes block until an accepted canonical value advances', () => {
  const r = optionsHost();
  try {
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(1).value = 'b';
    r.commit([]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(1, select('b'))]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('multiple selection checks every option even when the first value stays unchanged', () => {
  const r = optionsHost(true);
  try {
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(4).selected = true;
    r.element(5).selected = true;
    assert.equal(r.element(1).value, 'a');
    r.commit([]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(4, option('b', true))]);
    assert.equal(r.hasUnmigratedInputState(), true, 'one acknowledgement cannot accept the other edited option');
    r.commit([set(5, option('c', true))]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('canonical option moves, removals and recreation update the projection by identity', () => {
  const r = optionsHost(true);
  try {
    r.commit([place(5, 2, 0)]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.commit([{ op: { type: 'remove', id: 5 } }]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.commit([create(5, option('new', true)), place(5, 1, 0)]);
    assert.equal(r.hasUnmigratedInputState(), false);
    r.element(5).selected = false;
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([{ op: { type: 'remove', id: 1 } }]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('unreported option values and foreign selected options cannot be silently handed off', () => {
  const r = optionsHost(true);
  try {
    r.element(4).value = 'unreported';
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(4, option('b'))]);
    assert.equal(r.hasUnmigratedInputState(), false);
    const foreign = r.document.createElement('option');
    foreign.value = 'foreign'; foreign.selected = true;
    r.element(1).appendChild(foreign);
    assert.equal(r.hasUnmigratedInputState(), true);
  } finally { r.dispose(); }
});

test('typed sanitization is projected on a detached control without a live value write', () => {
  const r = host();
  try {
    r.commit([create(1, input(3, { value: 'not-a-number' }))]);
    const el = r.element(1); let writes = 0, raw = '';
    // Controlled sanitizer double: SSG itself does not implement native number
    // normalization. Real number/date/range controls remain a browser gate.
    Object.defineProperty(el, 'value', { get: () => raw, set: value => { writes++; raw = value; } });
    el.cloneNode = () => {
      const clone = { _value: '' };
      Object.defineProperty(clone, 'value', {
        get: () => clone._value,
        set: value => { clone._value = Number.isFinite(Number(value)) ? String(value) : ''; },
      });
      return clone;
    };
    assert.equal(r.hasUnmigratedInputState(), false);
    raw = '12';
    assert.equal(r.hasUnmigratedInputState(), true);
    assert.equal(writes, 0, 'the live control must not be normalized by the handoff check');
  } finally { r.dispose(); }
});

test('an unchanged select commit cannot acknowledge extra unreported selections', () => {
  const r = optionsHost(true);
  try {
    r.element(4).selected = true;
    r.commit([set(1, select('a', true))]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([set(4, option('b', true))]);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

test('native badInput refuses incomplete edits even when the public value is empty', () => {
  const r = host();
  try {
    r.commit([create(1, input(3))]);
    assert.equal(r.element(1).value, '');
    r.element(1).validity = { badInput: true };
    assert.equal(r.hasUnmigratedInputState(), true);
    r.commit([]);
    assert.equal(r.hasUnmigratedInputState(), true);
    r.element(1).validity = { badInput: false, valueMissing: true, valid: false };
    assert.equal(r.hasUnmigratedInputState(), false, 'ordinary canonical validation errors are not uncommitted input');
  } finally { r.dispose(); }
});

test('SSG hydration adoption does not emit bogus preHydrationEdits for untouched non-text or browser-sanitized inputs', () => {
  const document = createDocument();
  const container = document.createElement('main');
  container.setAttribute('data-lp-ssg-route', '/');
  document.body.appendChild(container);

  // Untouched checkbox/radio with HTML default/on value ("on") and empty defaultValue ("")
  const cb = document.createElement('input');
  cb.setAttribute('data-node', '1');
  cb.setAttribute('type', 'checkbox');
  cb.value = 'on';
  container.appendChild(cb);

  const rd = document.createElement('input');
  rd.setAttribute('data-node', '2');
  rd.setAttribute('type', 'radio');
  rd.value = 'on';
  container.appendChild(rd);

  // Untouched file input
  const fl = document.createElement('input');
  fl.setAttribute('data-node', '3');
  fl.setAttribute('type', 'file');
  fl.value = 'C:\\fakepath\\untouched.txt';
  container.appendChild(fl);

  // Untouched range input whose native browser midpoint is "50" while defaultValue is ""
  const rg = document.createElement('input');
  rg.setAttribute('data-node', '4');
  rg.setAttribute('type', 'range');
  let rgValue = '50';
  Object.defineProperty(rg, 'value', {
    get: () => rgValue,
    set: v => { rgValue = v === '' ? '50' : String(v); },
    configurable: true,
  });
  rg.cloneNode = () => {
    const clone = { _value: '' };
    Object.defineProperty(clone, 'value', {
      get: () => clone._value,
      set: v => { clone._value = v === '' ? '50' : String(v); },
    });
    return clone;
  };
  container.appendChild(rg);

  // Genuinely edited text input before hydration
  const tx = document.createElement('input');
  tx.setAttribute('data-node', '5');
  tx.setAttribute('type', 'text');
  tx.setAttribute('value', 'initial');
  tx.value = 'typed-before-hydration';
  container.appendChild(tx);

  const r = new DomRenderer(container, { document });
  try {
    const res = r.commit([
      create(1, input(8)),
      create(2, input(9)),
      create(3, input(11)),
      create(4, input(10)),
      create(5, input(0, { value: 'initial' })),
      place(1, null, 0), place(2, null, 1), place(3, null, 2), place(4, null, 3), place(5, null, 4),
    ]);
    assert.deepEqual(res.preHydrationEdits, [{ id: 5, value: 'typed-before-hydration' }]);
    assert.equal(r.element(1).value, 'on');
    assert.equal(r.element(2).value, 'on');
    assert.equal(r.element(4).value, '50');
    assert.equal(r.element(5).value, 'typed-before-hydration');
  } finally { r.dispose(); }
});

test('controlled valueWrite=[1] vs preserve valueWrite=[0] and disabled/readOnly attributes stay consistent', () => {
  const inputFull = (type, { value = '', checked = false, indeterminate = false, enabled = true, readOnly = false } = {}) =>
    decodeElementProps([[2, value, null, '', 0, [type, checked, indeterminate, null, null, null, false, readOnly, null, null, null]],
      '', enabled, [], null, null, ['', [], []], null, null]);
  const setWrite = (id, props, val) => ({ op: { type: 'setElement', id, props, valueWrite: [1, val] } });
  const r = host();
  try {
    r.commit([
      create(1, inputFull(0, { value: 'hello', readOnly: true, enabled: true })),
      create(2, inputFull(8, { checked: true, enabled: false })),
    ]);
    assert.equal(r.element(1).readOnly, true);
    assert.equal(r.element(1).disabled, false);
    assert.equal(r.element(2).disabled, true);
    assert.equal(r.hasUnmigratedInputState(), false);

    // User edits live DOM; preserve commit with old value still flags unmigrated
    r.element(1).value = 'hello!';
    r.commit([set(1, inputFull(0, { value: 'hello', readOnly: false, enabled: true }))]);
    assert.equal(r.element(1).readOnly, false);
    assert.equal(r.hasUnmigratedInputState(), true);

    // Controlled write forces canonical value back and clears unmigrated state
    r.commit([setWrite(1, inputFull(0, { value: 'clamped', readOnly: true, enabled: false }), 'clamped')]);
    assert.equal(r.element(1).value, 'clamped');
    assert.equal(r.element(1).readOnly, true);
    assert.equal(r.element(1).disabled, true);
    assert.equal(r.hasUnmigratedInputState(), false);
  } finally { r.dispose(); }
});

