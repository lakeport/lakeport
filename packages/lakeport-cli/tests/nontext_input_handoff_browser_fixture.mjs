/** Native-browser DOM adapter fixture. Direct DTOs, not compiled Lean or C admission. */
export function runInputHandoffBrowserCases(DomRenderer, decodeElementProps, document) {
  const cases = [];
  const p = content => decodeElementProps([content, '', true, [], null, null, ['', [], []], null, null]);
  const input = (type, value = '', checked = false, indeterminate = false, name = null) =>
    p([2, value, null, '', 0, [type, checked, indeterminate, null, null, null, false, false, null, name, null]]);
  const select = (value = 'a', multiple = true) => p([8, [value, null, multiple, false, null, null]]);
  const option = (value, selected = false) => p([9, [value, selected, false]]);
  const create = (id, props) => ({ op: { type: 'createElement', id, props } });
  const set = (id, props) => ({ op: { type: 'setElement', id, props, valueWrite: [0] } });
  const place = (id, parent, index) => ({ op: { type: 'place', id, parent, index } });
  const same = (actual, expected, label) => {
    if (JSON.stringify(actual) !== JSON.stringify(expected)) throw Error(`${label}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  };
  const check = (name, run) => {
    const container = document.createElement('main'); document.body.appendChild(container);
    const r = new DomRenderer(container, { document });
    try { run(r); cases.push({ name, ok: true }); }
    catch (e) { cases.push({ name, ok: false, error: String(e.stack ?? e) }); }
    finally { r.dispose(); container.remove(); }
  };
  const seed = (r, multiple = true) => r.commit([
    create(1, select('a', multiple)), create(2, option('a', true)),
    create(3, option('b')), create(4, option('c')),
    place(2, 1, 0), place(3, 1, 1), place(4, 1, 2),
  ]);
  check('checkbox-native-activation-and-ack', r => {
    r.commit([create(1, input(8))]); same(r.element(1).value, 'on', 'default');
    same(r.hasUnmigratedInputState(), false, 'clean');
    r.element(1).click(); same(r.hasUnmigratedInputState(), true, 'toggled');
    r.commit([set(1, input(8, '', true))]); same(r.hasUnmigratedInputState(), false, 'accepted');
    r.element(1).indeterminate = true; same(r.hasUnmigratedInputState(), true, 'indeterminate');
    r.commit([set(1, input(8, '', true, true))]); same(r.hasUnmigratedInputState(), false, 'accepted indeterminate');
  });
  check('radio-native-group-unchecking', r => {
    r.commit([create(1, input(9, '', true, false, 'handoff-group')), create(2, input(9, '', false, false, 'handoff-group'))]);
    r.element(2).click(); same([r.element(1).checked, r.element(2).checked], [false, true], 'native group');
    same(r.hasUnmigratedInputState(), true, 'unreported group');
    r.commit([set(1, input(9, '', false, false, 'handoff-group')), set(2, input(9, '', true, false, 'handoff-group'))]);
    same(r.hasUnmigratedInputState(), false, 'accepted group');
  });
  check('file-native-FileList-refuses', r => {
    r.commit([create(1, input(11))]); same(r.hasUnmigratedInputState(), false, 'empty');
    const transfer = new DataTransfer(); transfer.items.add(new File(['fixture'], 'fixture.txt', { type: 'text/plain' }));
    r.element(1).files = transfer.files;
    same(r.hasUnmigratedInputState(), true, 'File objects');
    r.element(1).value = ''; same(r.hasUnmigratedInputState(), false, 'cleared files');
  });
  for (const [name, type, value, normalized] of [
    ['number', 3, 'invalid', ''], ['date', 7, 'invalid', ''],
    ['range', 10, '', '50'], ['email', 2, ' alice@example.com ', 'alice@example.com'],
  ]) check(`${name}-native-value-normalization`, r => {
    r.commit([create(1, input(type, value))]); same(r.element(1).value, normalized, 'native sanitizer');
    same(r.hasUnmigratedInputState(), false, 'canonical sanitized value');
    r.element(1).value = type === 7 ? '2026-11-23' : type === 2 ? 'other@example.com' : '12';
    same(r.hasUnmigratedInputState(), true, 'unreported value');
  });
  check('textarea-native-newline-normalization', r => {
    r.commit([create(1, p([2, 'a\r\nb', null, '', 1]))]);
    same(r.element(1).value, 'a\nb', 'native textarea');
    same(r.hasUnmigratedInputState(), false, 'normalized canonical text');
  });
  check('multiple-same-first-value-partial-ack', r => {
    seed(r); same(r.hasUnmigratedInputState(), false, 'initial');
    r.element(3).selected = true; r.element(4).selected = true;
    same(r.element(1).value, 'a', 'first value unchanged');
    r.commit([]); r.commit([set(1, select())]);
    same(r.hasUnmigratedInputState(), true, 'empty/equal select commit');
    r.commit([set(3, option('b', true))]); same(r.hasUnmigratedInputState(), true, 'partial acknowledgement');
    r.commit([set(4, option('c', true))]); same(r.hasUnmigratedInputState(), false, 'complete acknowledgement');
  });
  check('canonical-value-write-after-cleared-multiple', r => {
    seed(r); r.commit([set(3, option('b', true))]);
    same(Array.from(r.element(1).options, o => o.selected), [true, true, false], 'committed multi selection');
    for (const o of r.element(1).options) o.selected = false;
    r.commit([set(1, select())]);
    same(Array.from(r.element(1).options, o => o.selected), [true, false, false], 'canonical actual value write');
    same(r.hasUnmigratedInputState(), false, 'projection mirrors actual write');
  });
  check('single-select-missing-value-and-ack', r => {
    seed(r, false); r.element(1).value = 'b'; same(r.hasUnmigratedInputState(), true, 'unreported');
    r.commit([set(1, select('b', false))]); same(r.hasUnmigratedInputState(), false, 'accepted b');
    r.commit([set(1, select('missing', false))]); same(r.element(1).value, '', 'no matching option');
    same(r.hasUnmigratedInputState(), false, 'canonical no-selection');
  });
  check('selected-option-reorder-and-removal', r => {
    seed(r, false); r.commit([place(2, 1, 2)]);
    same(r.hasUnmigratedInputState(), false, 'selected reorder');
    r.commit([{ op: { type: 'remove', id: 2 } }]);
    same(r.hasUnmigratedInputState(), false, 'native fallback selection after removal');
  });
  check('cross-select-move-and-optgroup', r => {
    seed(r, false);
    r.commit([create(10, select('x', false)), create(11, p([10, ['Group', false]])),
      create(12, option('x', true)), place(11, 10, 0), place(12, 11, 0), place(2, 11, 1)]);
    same(r.hasUnmigratedInputState(), false, 'cross-select option normalization');
  });
  check('foreign-selected-option-refuses', r => {
    seed(r); const extra = document.createElement('option'); extra.value = 'foreign'; extra.selected = true;
    r.element(1).appendChild(extra); same(r.hasUnmigratedInputState(), true, 'foreign option');
  });
  check('range-min-max-step-clamping', r => {
    const ranged = (value, min = '0', max = '10', step = '2') =>
      p([2, value, null, '', 0, [10, false, false, min, max, step, false, false, null, null, null]]);
    r.commit([create(1, ranged('5'))]);
    same(r.hasUnmigratedInputState(), false, 'native step-snapped range matches detached clone');
    const snapped = r.element(1).value;
    r.element(1).value = '8';
    same(r.hasUnmigratedInputState(), true, 'unreported range edit refuses');
    r.commit([set(1, ranged('8'))]);
    same(r.hasUnmigratedInputState(), false, 'accepted range edit clears');
    r.commit([{ op: { type: 'setElement', id: 1, props: ranged('5'), valueWrite: [1, '5'] } }]);
    same(r.element(1).value, snapped, 'controlled write snaps identically');
    same(r.hasUnmigratedInputState(), false, 'controlled write clean');
  });
  check('controlled-vs-preserve-disabled-readonly', r => {
    const make = (type, value, { checked = false, enabled = true, readOnly = false } = {}) =>
      decodeElementProps([[2, value, null, '', 0, [type, checked, false, null, null, null, false, readOnly, null, null, null]],
        '', enabled, [], null, null, ['', [], []], null, null]);
    r.commit([
      create(1, make(0, 'seed', { readOnly: true, enabled: true })),
      create(2, make(8, '', { checked: true, enabled: false })),
    ]);
    same([r.element(1).readOnly, r.element(1).disabled, r.element(2).disabled, r.element(2).checked],
      [true, false, true, true], 'initial disabled/readOnly');
    same(r.hasUnmigratedInputState(), false, 'clean');
    r.element(1).value = 'local-edit';
    r.commit([set(1, make(0, 'seed', { readOnly: false, enabled: true }))]);
    same(r.element(1).readOnly, false, 'readOnly cleared');
    same(r.hasUnmigratedInputState(), true, 'preserve with stale canonical value refuses');
    r.commit([{ op: { type: 'setElement', id: 1, props: make(0, 'forced', { readOnly: true, enabled: false }), valueWrite: [1, 'forced'] } }]);
    same([r.element(1).value, r.element(1).readOnly, r.element(1).disabled], ['forced', true, true], 'controlled write');
    same(r.hasUnmigratedInputState(), false, 'controlled write clean');
  });
  check('ssg-hydration-nontext-no-bogus-edits', () => {
    const container = document.createElement('section');
    container.setAttribute('data-lp-ssg-route', '/form');
    container.innerHTML = [
      '<input data-node="1" type="checkbox">',
      '<input data-node="2" type="radio" name="grp">',
      '<input data-node="3" type="file">',
      '<input data-node="4" type="range">',
      '<input data-node="5" type="email" value=" alice@example.com ">',
      '<input data-node="6" type="number" value="invalid">',
      '<input data-node="7" type="text" value="orig">',
      '<select data-node="8" multiple><option data-node="9" value="a" selected>A</option><option data-node="10" value="b">B</option></select>',
    ].join('');
    document.body.appendChild(container);
    // Genuine pre-hydration user edit on text input 7 only
    const textEl = container.querySelector('[data-node="7"]');
    textEl.value = 'pre-hydration-typed';
    const hr = new DomRenderer(container, { document });
    try {
      const hres = hr.commit([
        create(1, input(8)),
        create(2, input(9, '', false, false, 'grp')),
        create(3, input(11)),
        create(4, input(10)),
        create(5, input(2, ' alice@example.com ')),
        create(6, input(3, 'invalid')),
        create(7, input(0, 'orig')),
        create(8, select('a', true)),
        create(9, option('a', true)),
        create(10, option('b', false)),
        place(1, null, 0), place(2, null, 1), place(3, null, 2), place(4, null, 3),
        place(5, null, 4), place(6, null, 5), place(7, null, 6), place(8, null, 7),
        place(9, 8, 0), place(10, 8, 1),
      ]);
      same(hres.preHydrationEdits, [{ id: 7, value: 'pre-hydration-typed' }], 'only genuine text edit reported');
      // After Lean accepts the pre-hydration text edit, handoff must be clean
      hr.commit([set(7, input(0, 'pre-hydration-typed'))]);
      same(hr.hasUnmigratedInputState(), false, 'clean after hydration and edit ack');
    } finally { hr.dispose(); container.remove(); }
  });
  check('select-multiple-toggle-and-connected-move', r => {
    seed(r, true);
    r.commit([set(3, option('b', true))]);
    same(Array.from(r.element(1).options, o => o.selected), [true, true, false], 'two selected');
    same(r.hasUnmigratedInputState(), false, 'multi clean');
    r.commit([set(1, select('a', false))]);
    same(r.element(1).multiple, false, 'switched to single');
    same(r.element(1).value, 'a', 'canonical value kept');
    same(r.hasUnmigratedInputState(), false, 'single after toggle clean');
    // Connected reorder (exercises moveBefore in modern Blink/Gecko)
    r.commit([place(2, 1, 2)]);
    same(r.hasUnmigratedInputState(), false, 'connected option reorder clean');
  });
  return { scope: 'native browser DOM adapter/direct DTO; no compiled Lean/C admission/OS IME',
    userAgent: document.defaultView.navigator.userAgent, ok: cases.every(c => c.ok), cases };
}
