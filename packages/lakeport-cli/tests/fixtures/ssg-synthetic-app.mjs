import {modelAttachRuntime} from './actual-codec.mjs';
/**
 * EXPLICIT SYNTHETIC TEST MODEL — NOT COMPILED LEAN. Routed ABI5/schema3 app
 * logic for isolated DOM/SSG/effect fixtures. Its current frames are admitted by
 * actual C/Wasm through createMockRuntime; app decisions are JavaScript fixtures,
 * never evidence of executed Lean kernel conformance. Fresh real-dist tests are
 * separate required gates and have no historical-trap exception.
 *
 * Exported as an Emscripten-style factory (`default`), so it can stand in for `dist/web/wasm/app_lp2.js`.
 *
 * View (node ids are fixed, like Lean serials):
 *   1 main.app [typed router]          2 h1 title                3 input "Search"
 *   4 button "Count: n"                       5 svg.icon [typed SVG props]
 *   6 path [typed d]                       7 circle [typed cx/cy/r/fill]
 *   8 p (only on /docs/intro; escaping probe) 9 text "effect: …" (KV_GET result after hydration)
 *  10 div.board [dropTarget zone 77]         11 div.card [draggable payload 501]
 * Initialize also releases one KV_GET effect (key "greeting"), so build-time rendering can prove it
 * defers host effects to the client.
 */
import {dto,opRecord as currentOpRecord,svgContent,fixtureRequest} from './schema3.mjs';
import { createMockRuntime } from './runtime-mock.mjs';
import { W as W } from './actual-codec.mjs';
import { decodeElementProps } from '../../web-runtime/element.mjs';
import { M as boundMessages } from './actual-codec.mjs';
const {
  decodeNavigate, decodeEffectResponse, decodeDragDrop, encodeEffectRequest,
  NAVIGATE_ID, EFFECT_RESPONSE_ID, DRAG_DROP_ID, EFFECT_OP,
} = boundMessages;

const OUTCOME = { noCommit: 0, committed: 1, presented: 2, remounting: 3, retired: 4 };
const PHASE = { idle: 0, awaitAck: 1, awaitRemountAck: 2, retired: 3 };
const EPOCH = { owner: 42, lifetime: 1, reload: 1 };

const opRecord=currentOpRecord;

function packet({ seq, generation = 1, commit, outcome = 'committed', phase = outcome === 'committed' ? 'awaitAck' : 'idle', releasedThrough = 0, ops = [],
  presented = [], held = outcome === 'committed' ? [] : null }) {
  const header = {
    tag: W.TAG.header,
    numbers: [OUTCOME[outcome], 0, EPOCH.owner, EPOCH.lifetime, EPOCH.reload, generation, commit, (seq + 1) >>> 0, PHASE[phase],
      releasedThrough, held ? 1 : 0, held ? commit : 0, held ? held.length : 0, 0, 0, 0, 1, 0],
    texts: [],
  };
  const pres = presented.map((bytes, index) => {
    const p = W.encodePack(bytes);
    return { tag: W.TAG.presented, numbers: [commit, index, p.byteLength, ...p.words], texts: [] };
  });
  const reply = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [header, ...ops.map(opRecord), ...pres] });
  const pub = reply;
  let heldBytes = new Uint8Array(0);
  if (held) {
    const size = held.reduce((a, b) => a + b.length, 0);
    const h = { tag: W.TAG.snapshotHeader, numbers: [EPOCH.owner, EPOCH.lifetime, EPOCH.reload, seq, generation, commit, commit, held.length, size], texts: [] };
    const imgs = held.map(img => { const p = W.encodePack(img); return { tag: W.TAG.snapshotImage, numbers: [p.byteLength, ...p.words], texts: [] }; });
    heldBytes = W.encodeRawFrame({ schemaVersion: W.SCHEMA_VERSION, records: [h, ...imgs] });
  }
  return { pub, held: heldBytes };
}

export const ROUTE_TITLES = Object.freeze({ '/': 'Home', '/about': 'About Lakeport', '/docs/intro': 'Docs · Intro' });
const title = route => ROUTE_TITLES[route] ?? `Not found: ${route}`;
const rootProps = s => decodeElementProps(dto([0,4],{router:[s.route,false],presentation:['app',[['--accent','#4f46e5']],[]]}));
const svgProps = (kind,attrs,cls='') => decodeElementProps(dto(svgContent(kind,attrs),{presentation:[cls,[],[]]}));
const titleProps=s=>decodeElementProps(dto([6,1,title(s.route)],{presentation:['title',[],[]]}));
const inputProps=s=>decodeElementProps(dto([2,s.search,null,'Search…',0],{label:'Search',presentation:['search',[],[['hmr-key','search']]]}));
const buttonProps=s=>decodeElementProps(dto([1],{label: 'Count: '+s.count,events:[0],presentation:['btn',[],[['action','count']]]}));
const DOCS_P = 'Intro & <docs> "quoted" \'single\'';
const docsProps=()=>decodeElementProps(dto([6,4,DOCS_P],{presentation:['docs',[['--gap','calc(1px + 2px)']],[['note','a "b" & <c>']]]}));

function mountOps(s) {
  const ops = [
    { type: 'createElement', id: 1, props: rootProps(s) },
    { type:'createElement',id:2,props:titleProps(s) },
    { type:'createElement',id:3,props:inputProps(s) },
    {type:'createElement',id:4,props:buttonProps(s)},
    { type: 'createElement', id: 5, props: svgProps('svg', [['viewBox', '0 0 24 24'], ['stroke', 'currentColor'], ['strokeWidth', '2']], 'icon') },
    { type: 'createElement', id: 6, props: svgProps('path', [['d', 'M4 12h16M12 4v16']]) },
    { type: 'createElement', id: 7, props: svgProps('circle', [['cx', '12'], ['cy', '12'], ['r', '3'], ['fill', 'red']], 'dot') },
    {type:'createElement',id:9,props:decodeElementProps(dto([6,0,`effect: ${s.effect}`]))},
    {type:'createElement',id:10,props:decodeElementProps(dto([0,0],{dropZone:77,presentation:['board',[],[]]}))},
    {type:'createElement',id:11,props:decodeElementProps(dto([6,0,'Card 501'],{draggable:501,presentation:['card',[],[]]}))},
    { type: 'place', id: 1, parent: null, index: 0 },
    { type: 'place', id: 2, parent: 1, index: 0 },
    { type: 'place', id: 3, parent: 1, index: 1 },
    { type: 'place', id: 4, parent: 1, index: 2 },
    { type: 'place', id: 5, parent: 1, index: 3 },
    { type: 'place', id: 6, parent: 5, index: 0 },
    { type: 'place', id: 7, parent: 5, index: 1 },
    { type: 'place', id: 9, parent: 1, index: 4 },
    { type: 'place', id: 10, parent: 1, index: 5 },
    { type: 'place', id: 11, parent: 10, index: 0 },
  ];
  if (s.route === '/docs/intro') {
    ops.splice(10, 0, {type:'createElement',id:8,props:docsProps()});
    ops.push({ type: 'place', id: 8, parent: 1, index: 6 });
  }
  return { ops };
}

/** Factory with the Emscripten module shape. `trace` (optional array) records every decoded request. */
export function makeSyntheticFactory({ trace = null } = {}) {
  return async () => modelAttachRuntime(createMockRuntime({
    root: {
      create: () => ({ ok: true, ctx: { route: '/', search: '', count: 0, effect: 'pending', commit: 0, held: null, drops: [] } }),
      step(ctx, reqBytes) {
        const req = fixtureRequest(reqBytes);
        const p = req.payload;
        trace?.push(p.type === 'named' ? { type: 'named', messageId: p.messageId } : { type: p.type, kind: p.kind, serial: p.serial, text: p.text });
        const s = { ...ctx };
        const seq = req.transportSeq;
        if (p.type === 'initialize') {
          s.commit = 1;
          s.held = [encodeEffectRequest(EFFECT_OP.KV_GET, 7n, 'greeting', '')];
          const { ops } = mountOps(s);
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, phase: 'awaitAck', ops, held: s.held }) };
        }
        if (p.type === 'ack') {
          const released = s.held ?? [];
          s.held = null;
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, outcome: 'presented', releasedThrough: s.commit, presented: released }) };
        }
        if (p.type === 'elementCapture' && p.event.kind === 'click' && p.serial === 4) {
          s.count++; s.commit++;
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, ops: [{type:'setElement',id:4,props:buttonProps(s),valueWrite:[0]}] }) };
        }
        if (p.type === 'capture' && p.kind === 'input' && p.serial === 3) {
          s.search = p.text; s.commit++;
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, ops: [{type:'setElement',id:3,props:inputProps(s),valueWrite:[1,s.search]}] }) };
        }
        if (p.type === 'named' && p.messageId === NAVIGATE_ID) {
          const url = decodeNavigate(p.bytes);
          const prev = s.route;
          s.route = url.split(/[?#]/)[0] || '/';
          s.commit++;
          const ops = [{type:'setElement',id:2,props:titleProps(s),valueWrite:[0]}, { type: 'setElement', id: 1, props: rootProps(s),valueWrite:[0] }];
          if (s.route === '/docs/intro' && prev !== '/docs/intro') {
            ops.push({type:'createElement',id:8,props:docsProps()}, { type: 'place', id: 8, parent: 1, index: 6 });
                  } else if (prev === '/docs/intro' && s.route !== '/docs/intro') ops.push({ type: 'remove', id: 8 });
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, ops }) };
        }
        if (p.type === 'named' && p.messageId === EFFECT_RESPONSE_ID) {
          const r = decodeEffectResponse(p.bytes);
          s.effect = r ? (r.statusOrFound ? r.payload : 'none') : 'bad';
          s.commit++;
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, ops: [{type:'setElement',id:9,valueWrite:[0],props:decodeElementProps(dto([6,0,`effect: ${s.effect}`]))}] }) };
        }
        if (p.type === 'named' && p.messageId === DRAG_DROP_ID) {
          const d = decodeDragDrop(p.bytes);
          s.drops = [...s.drops, [d.dragPayloadId, d.dropZoneId]];
          s.commit++;
          return { next: s, kind: 3, ...packet({ seq, commit: s.commit, ops: [{type:'setElement',id:11,valueWrite:[0],props:decodeElementProps(dto([6,0,`Card 501 dropped ${s.drops.length}x`],{draggable:501,presentation:['card',[],[]]}))}] }) };
        }
        return { next: ctx, kind: 2, pub: W.encodeRejectX([11, 258, 0, 0]), held: new Uint8Array(0) };
      },
    },
  }));
}

export default makeSyntheticFactory();
