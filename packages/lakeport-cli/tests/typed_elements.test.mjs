import * as reference from './reference/wire2-original.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { decodeElementProps } from '../web-runtime/element.mjs';
import { canonicalOp, ViewMirror } from '../web-runtime/view-mirror.mjs';
import { DomRenderer, SVG_NS } from '../web-runtime/dom-renderer.mjs';
import { createDocument, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { W as W } from './fixtures/actual-codec.mjs';
import {CanonicalHost} from './fixtures/canonical-host.mjs';
import {dto, frame, emptyHeld, propsTerm} from './fixtures/schema3.mjs';

const props = (content = [0,0], options = {}) => decodeElementProps(dto(content, options));
function host(options = {}) {
  const document = createDocument(); const root = document.createElement('main'); document.body.appendChild(root);
  const client = new CanonicalHost(), mirror = new ViewMirror(client);
  const renderer = new DomRenderer(root, { document, ...options }); let seq=0;
  function commit(ops) {
    ops=ops.map(op=>op.type==='setElement'?{...op,valueWrite:op.valueWrite??[0]}:op);
    const packet=client.accept(frame(ops,seq),emptyHeld(seq),undefined,seq); seq++; mirror.accepted(packet.header.generation);
    renderer.commit(packet.ops.map(op=>({op:canonicalOp(op),removed:null})));
  }
  return { document, root, mirror, renderer, commit, client };
}
test('session clicks use typed wire admission for semantic elements for ordinary buttons', () => {
  const document = createDocument(); const root = document.createElement('main'); document.body.appendChild(root);
  const client=new CanonicalHost(); const session = new LakeportSession({ client, container: root, document });
  const captured = [];
  session.send = payload => {
    captured.push(payload);
    assert.ok(W.encodeRequest2(session.request(payload)).length > 0);
    return { class: 'installed' };
  };
  session.session.generation = 7;
  const op = { type: 'createElement', id: 1, props: props([1], { events: [0] }) };
  const packet=client.accept(frame([op]),emptyHeld()); session.mirror.accepted(7); session.renderer.commit(packet.ops.map(op=>({op:canonicalOp(op)})));
  session.renderer.element(1).click();
  assert.deepEqual(captured[0], { type: 'elementCapture', serial: 1, capturedGen: 7, event: { kind: 'click', data: null } });
  assert.equal(session.actionLog, undefined, 'HMR has no action replay log');
  client.accept(frame([{type:'createElement',id:2,props:props([1],{label:'Ordinary',events:[0]})}],1),emptyHeld(1),undefined,1); session.mirror.accepted(7);
  session.press(2);
  assert.deepEqual(captured[1], { type: 'elementCapture', serial: 2, capturedGen: 7, event: {kind:'click',data:null} });
  assert.equal(session.actionLog, undefined);
});
test('typed button owns SVG and text children, preserving its accessible name and enabled admission', () => {
  const presses = []; const h = host({ onElementEvent: (...event) => presses.push(event) });
  h.commit([
    { type: 'createElement', id: 1, props: props([1], { label: 'Save', events: [0] }) },
    { type: 'createElement', id: 2, props: props([4, [0, [[0, '0 0 24 24']]]]) },
    { type: 'createElement', id: 3, props: props([4, [1, [[1, 'M0 0L1 1'], [18, '2']]]]) },
    { type: 'createText', id: 4, value: 'Save' },
    { type: 'place', id: 2, parent: 1, index: 0 }, { type: 'place', id: 3, parent: 2, index: 0 },
    { type: 'place', id: 4, parent: 1, index: 1 },
  ]);
  const button = h.renderer.element(1), path = h.renderer.element(3);
  assert.equal(button.tagName.toLowerCase(), 'button'); assert.equal(button.getAttribute('aria-label'), 'Save');
  assert.equal(button.childNodes.length, 2); assert.equal(path.namespaceURI, SVG_NS);
  assert.equal(path.getAttribute('d'), 'M0 0L1 1'); assert.equal(path.getAttribute('stroke-width'), '2');
  button.click(); assert.deepEqual(presses, [[1, 'click', null]]);
  h.commit([{ type: 'setElement', id: 1, props: props([1], { label: 'Save', enabled: false, events: [0] }) }]);
  button.click(); assert.deepEqual(presses, [[1, 'click', null]]); assert.equal(button.childNodes.length, 2);
});
test('containers deliver typed pointer, keyboard, focus and scroll payloads', () => {
  const received = []; const h = host({ onElementEvent: (...e) => received.push(e) });
  h.commit([{ type: 'createElement', id: 1, props: props([0,0], { events: [1,5,7,9] }) }]);
  const el = h.renderer.element(1);
  el.dispatchEvent(createEvent('pointerdown', { pointerId: 7, clientX: -1.5, clientY: 2, buttons: 1, pressure: .5 }));
  el.dispatchEvent(createEvent('keydown', { key: 'a', code: 'KeyA', ctrlKey: true }));
  el.dispatchEvent(createEvent('focus')); el.scrollTop = 12; el.dispatchEvent(createEvent('scroll'));
  assert.deepEqual(received.map(e => e[1]), ['pointerDown', 'keyDown', 'focus', 'scroll']);
  assert.equal(received[0][2].x, '-1500'); assert.equal(received[0][2].pressure, '500');
  assert.equal(received[1][2].modifiers.control, true); assert.equal(received[3][2].y, '12000');
});
test('keyboard and focus subscriptions make generic elements keyboard reachable without inventing a button role', () => {
  const h = host();
  h.commit([{ type: 'createElement', id: 1, props: props([0,0], { events: [5,7,8] }) }]);
  const el = h.renderer.element(1);
  assert.equal(el.getAttribute('tabindex'), '0');
  assert.equal(el.getAttribute('role'), null);
  h.commit([{ type: 'setElement', id: 1, props: props([0,0], { enabled: false, events: [5,7,8] }) }]);
  assert.equal(el.getAttribute('tabindex'), '-1');
  h.commit([{ type: 'setElement', id: 1, props: props([0,0], { events: [0] }) }]);
  assert.equal(el.getAttribute('tabindex'), '0');
  assert.equal(el.getAttribute('role'), 'button');
  h.commit([{ type: 'setElement', id: 1, props: props([0,0], { events: [1] }) }]);
  assert.equal(el.getAttribute('tabindex'), null);
  assert.equal(el.getAttribute('role'), null);
});
test('router properties update and disappear with nodes, without style-table scans', () => {
  const h = host(); h.commit([{ type: 'createElement', id: 1, props: props([0,0], { router: ['/docs?x=1&x=2#part', true] }) }]);
  assert.equal([...h.mirror.routerNodes.values()][0].url, '/docs?x=1&x=2#part');
  h.commit([{ type: 'setElement', id: 1, props: props() }]); assert.equal([...h.mirror.routerNodes.values()].length, 0);
  h.commit([{ type: 'setElement', id: 1, props: props([0,0], { router: ['/?#', false] }) }]);
  h.commit([{ type: 'remove', id: 1 }]); assert.equal([...h.mirror.routerNodes.values()].length, 0);
});
test('no FLIP participants means no geometry or DOM scan on commits', () => {
  const h = host(); h.root.querySelectorAll = () => { throw Error('unexpected DOM scan'); };
  h.commit([{ type: 'createElement', id: 1, props: props() }]);
  h.renderer.element(1).getBoundingClientRect = () => { throw Error('unexpected geometry measurement'); };
  h.commit([{ type: 'setElement', id: 1, props: props([0,0], { label: 'updated' }) }]);
});
test('malformed typed properties and children on input/image leaves are rejected', () => {
  const invalid = [dto([3,['x','',99,null,null,0,0]]),dto([4,[1,[[99,'x']]]]),dto([0,0],{events:[0,0]})];
  for(const p of invalid) { const c=new CanonicalHost(); assert.throws(()=>c.accept(frame([{type:'createElement',id:1,props:p}]),emptyHeld())); c.dispose(); }
  const h = host(); h.commit([{ type: 'createElement', id: 1, props: props([2, '', null, '', 0]) }, { type: 'createText', id: 2, value: 'invalid' }]);
  assert.throws(() => h.commit([{ type: 'place', id: 2, parent: 1, index: 0 }]));
});

test('typed raw values preserve bodies beyond the former 64KB limit and reject bad framing', async () => {
  const W = (await import('./fixtures/actual-codec.mjs')).W;
  const body = '🚀'.repeat(20000);
  const frame = { schemaVersion: 3, records: [{ tag: 0x261a, numbers: [1], texts: [], payload: W.Term.string(body) }] };
  assert.deepEqual(W.decodeRawFrame(W.encodeRawFrame(frame)), frame);
  const packet = W.encodeRawFrame({ schemaVersion: 3, records: [{ tag: 0x2407, numbers: [], texts: [], payload: null }] });
  new DataView(packet.buffer).setUint32(packet.length - 4, 2, true);
  assert.throws(() => reference.decodeRawFrame(packet), /invalidPayload/);
  assert.throws(() => W.decodeRawFrame(packet), /C refused/);
  assert.throws(() => reference.decodeValueTerm(Uint8Array.of(0, 0)), /trailingBytes/);
  let deep = W.Term.unit; for (let i = 0; i < 513; i++) deep = W.Term.left(deep);
  assert.throws(() => reference.encodeValueTerm(deep), /tooDeep/);
  assert.throws(() => W.encodeRawFrame({...frame,records:[{...frame.records[0],payload:deep}]}), /depth|C refused/);
});
test('typed event requests preserve numeric precision and indexed payload shape', async () => {
  const W = (await import('./fixtures/actual-codec.mjs')).W;
  const request = { epoch: { owner: 42, lifetime: 1, reload: 1 }, transportSeq: 0,
    payload: { type: 'elementCapture', serial: 7, capturedGen: 3, event: { kind: 'pointerDown', data: {
      pointerId: '9007199254740993', x: '-1500', y: '2000', buttons: '1', pressure: '500',
      modifiers: { shift: false, control: true, alt: false, meta: false },
    } } } };
  const raw=W.decodeRawFrame(W.encodeRequest2(request));
  const term=raw.records[0].payload;
  assert.equal(term.id,2); assert.equal(term.ctorTag,1);
  assert.equal(term.a.a.n,9007199254740993n);
  assert.equal(term.a.b.a.i,-1500); assert.equal(term.a.b.b.a.i,2000);
  assert.equal(term.a.b.b.b.b.a.n,500);
  request.payload.event.data.pressure = '-1';
  assert.throws(() => W.encodeRequest2(request));
});
test('native values use the structural codec without losing large integers or Unicode', async () => {
  const c=new CanonicalHost();
  const value=dto([5,['dev.test.card', [['count',[2,'9007199254740993']],['label',[3,'猫🚀']],['children',[4,[[0],[5,[['key',[1,true]]]]]]]]]],{label:'Card',events:[0]});
  const decoded=c.accept(frame([{type:'createElement',id:1,props:value}]),emptyHeld()).ops[0].props;
  const properties=decodeElementProps(decoded).content.properties;
  assert.equal(properties[0][1],9007199254740993n);
  assert.equal(properties[1][1],'猫🚀');
  assert.deepEqual(properties[2][1],[null,[['key',true]]]);
  c.dispose();
});

test('retired semantic operation tags are refused transactionally by current C', () => {
 const client=new CanonicalHost(); client.accept(frame([{type:'createText',id:1,value:'kept\0尾'}]),emptyHeld());
 const before=client.canonicalNode(1);
 for(const tag of [0x2611,0x2612,0x2613,0x2617,0x2618,0x2619]) {
  const raw=W.decodeRawFrame(frame([],1));
  raw.records.push({tag,numbers:[2,1,0],texts:['old','', 'value'],payload:null});
  assert.throws(()=>client.accept(W.encodeRawFrame(raw),emptyHeld(1),undefined,1));
  assert.deepEqual(client.canonicalNode(1),before);
  assert.deepEqual(client.canonicalIds(),[1]);
 }
 client.dispose();
});
