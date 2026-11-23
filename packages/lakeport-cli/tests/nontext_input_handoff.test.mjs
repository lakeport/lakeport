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
