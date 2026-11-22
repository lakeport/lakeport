/**
 * SSG pre-render, in-place hydration, zero-JS static pages, SVG namespace rendering and the pointer drag
 * ghost (Doc 145).
 *
 *   node --test packages/lakeport-cli/tests/ssg_svg_release.test.mjs
 *
 * Evidence classes, stated in every test name:
 *   [real wasm]  the shipped examples/workspace-board/dist/web (compiled Lean -> wasm32), copied into a
 *                temporary directory (examples/ is never written). Required fresh pristine dist; absence fails explicitly.
 *   [synthetic]  tests/fixtures/ssg-synthetic-app.mjs, an explicitly synthetic JavaScript model,
 *                used for isolated feature and refusal specimens independent of the real example.
 *   [unit]       hand-built schema3 canonical C operations against the virtual DOM.
 * Browser behaviour (real HTML parser, layout, real pointer/drag events) is NOT covered here.
 */
import { describe, test, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, cpSync, existsSync, mkdirSync, writeFileSync, readFileSync, readdirSync, statSync, symlinkSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { join, dirname, relative } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { DomRenderer, SVG_NS, DEFAULT_VIEWBOX } from '../web-runtime/dom-renderer.mjs';
import { LakeportSession, mount, ssgInitialUrl, normalizeSsgPath, browserLocationUrl } from '../web-runtime/boot.mjs';
import { canonicalOp } from '../web-runtime/view-mirror.mjs';
import {CanonicalHost} from './fixtures/canonical-host.mjs';
import {dto,frame as wireFrame,emptyHeld,svgContent} from './fixtures/schema3.mjs';
import { decodeElementProps } from '../web-runtime/element.mjs';
import {
  createDocument, createEvent, loadPage, parseHtmlInto, serializeChildren, normalizeRoute, routeFile,
  staticViolations, readShellConfig, HTML_NS,
} from '../web-runtime/ssg-prerender.mjs';
import { makeSyntheticFactory } from './fixtures/ssg-synthetic-app.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const CLI = join(HERE, '..');
const REPO = join(CLI, '../..');
const PRERENDER = join(CLI, 'web-runtime/ssg-prerender.mjs');
const TEMPLATE = join(CLI, 'templates/index.html');
const FIXTURE = join(HERE, 'fixtures/ssg-synthetic-app.mjs');
const REAL_DIST = process.env.LAKEPORT_SSG_REAL_DIST ?? join(REPO, 'examples/workspace-board/dist/web');

const TMP_BASE = process.env.LAKEPORT_TEST_TMP ?? process.env.TMPDIR ?? tmpdir();
mkdirSync(TMP_BASE, { recursive: true });
const TMP = mkdtempSync(join(TMP_BASE, 'lakeport-ssg-test-'));
after(() => { rmSync(TMP, { recursive: true, force: true }); delete globalThis.__LAKEPORT__; });

/**
 * Snapshot the real dist once (another build may be rewriting examples/ concurrently) and accept it only
 * if it is a complete, unrendered SPA dist. Anything else fails the real-Wasm gates with the reason.
 */
const REAL_SNAPSHOT = join(TMP, 'real-src');
const SKIP_REAL = (() => {
  const need = ['index.html', 'bundle.css', 'wasm/app_lp2.js', 'wasm/app_lp2.wasm'];
  if (!need.every(f => existsSync(join(REAL_DIST, f)))) return `no complete built example dist at ${REAL_DIST}`;
  try { cpSync(REAL_DIST, REAL_SNAPSHOT, { recursive: true }); } catch (e) { return `could not snapshot ${REAL_DIST}: ${e.message}`; }
  if (!need.every(f => existsSync(join(REAL_SNAPSHOT, f)))) return `${REAL_DIST} changed while it was copied (concurrent rebuild)`;
  const shell = readFileSync(join(REAL_SNAPSHOT, 'index.html'), 'utf8');
  if (!shell.includes('id="lakeport-config"') || shell.includes('data-lp-ssg-route')) return `${REAL_DIST}/index.html is not a pristine SPA shell`;
  return false;
})();
const REAL_WASM_SHA = SKIP_REAL ? null : createHash('sha256').update(readFileSync(join(REAL_SNAPSHOT, 'wasm/app_lp2.wasm'))).digest('hex');

/* ------------------------------------------------------------------------------------- helpers */

const sha = b => createHash('sha256').update(b).digest('hex');
const tick = (ms = 0) => new Promise(r => setTimeout(r, ms));

function runPrerender(dist, routes, statics = [], extra = []) {
  const res = spawnSync(process.execPath, [PRERENDER, '--dist-dir', dist, '--routes', JSON.stringify(routes),
    '--static-only-routes', JSON.stringify(statics), ...extra], { encoding: 'utf8' });
  const lines = res.stdout.split('\n').filter(Boolean);
  return { code: res.status, stdout: res.stdout, stderr: res.stderr, lines, summary: lines.length ? safeJson(lines[lines.length - 1]) : null };
}
const safeJson = s => { try { return JSON.parse(s); } catch { return null; } };

function syntheticDist(name) {
  const dist = join(TMP, name, 'web');
  mkdirSync(join(dist, 'wasm'), { recursive: true });
  mkdirSync(join(dist, 'runtime'), { recursive: true });
  const cfg = { app: 'ssg-synthetic', wasm: './wasm/app_lp2.js', hostEpoch: { owner: 42, lifetime: 1, reload: 1 } };
  const html = readFileSync(TEMPLATE, 'utf8').replace('{{TITLE}}', 'Synthetic SSG').replace('{{DESCRIPTION}}', 'Synthetic fixture')
    .replace('{{THEME_COLOR}}', '#4f46e5').replace('{{LOADING}}', 'Loading…').replace('{{CONFIG}}', JSON.stringify(cfg));
  writeFileSync(join(dist, 'index.html'), html);
  writeFileSync(join(dist, 'bundle.css'), '.app{color:#111}\n');
  // Stand-in for the Emscripten glue: re-exports the synthetic model's factory (labelled synthetic).
  writeFileSync(join(dist, 'wasm/app_lp2.js'), `export { default } from ${JSON.stringify(pathToFileURL(FIXTURE).href)};\n`);
  writeFileSync(join(dist, 'wasm/app_lp2.wasm'), Uint8Array.of(0, 0x61, 0x73, 0x6d, 1, 0, 0, 0)); // empty module placeholder
  return dist;
}

function realDist(name) {
  const dist = join(TMP, name, 'web');
  mkdirSync(dirname(dist), { recursive: true });
  cpSync(REAL_SNAPSHOT, dist, { recursive: true });
  for (const f of ['ssg-manifest.json']) rmSync(join(dist, f), { force: true });
  return dist;
}

function listFiles(dir) {
  const out = [];
  const walk = d => { for (const e of readdirSync(d).sort()) { const p = join(d, e); if (statSync(p).isDirectory()) walk(p); else out.push(p); } };
  walk(dir);
  return out;
}
const treeHash = (dir, files) => sha(files.map(f => `${f}\0${sha(readFileSync(join(dir, f)))}`).join('\n'));
const rootMarkup = html => /<div id="lakeport-root"[^>]*>([\s\S]*?)<\/div>\n/.exec(html)?.[1] ?? null;

/** Reply2 ops through the pure mirror into `{ op, removed }` entries, as LakeportSession does. */
class ViewMirror extends CanonicalHost { seq=0; }
function frame(mirror,ops){ops=ops.map(op=>op.type==='setElement'?{...op,valueWrite:op.valueWrite??[0]}:op);const packet=mirror.accept(wireFrame(ops,mirror.seq),emptyHeld(mirror.seq),undefined,mirror.seq);mirror.seq++;return packet.ops.map(op=>({op:canonicalOp(op),removed:null}));}

/* =========================================================================== (a) multi-entry SSG */

describe('(a) multi-entry SSG pre-render', () => {
  test('[real wasm] linked pre-renderer runs its CLI and reports the actual Lean page', () => {
    assert.equal(SKIP_REAL,false, String(SKIP_REAL));
    const linked=join(TMP,'linked-prerender.mjs');symlinkSync(PRERENDER,linked);
    const dist=realDist('linked-entry');
    const r=spawnSync(process.execPath,[linked,'--dist-dir',dist,'--routes','["/"]',
      '--static-only-routes','[]'],{encoding:'utf8'});
    assert.equal(r.status,0,r.stderr);
    const lines=r.stdout.trim().split('\n');assert.equal(lines.length,1);
    const result=JSON.parse(lines[0]);assert.equal(result.ok,true);
    assert.ok(result.routes[0].nodes>100);
    assert.ok(readFileSync(join(dist,'index.html'),'utf8').includes('Workspace Board'));
  });
  test('[synthetic] /, /about (static-only), /docs/intro/ slice into nested index.html + ssg-manifest.json', () => {
    const dist = syntheticDist('a1');
    const r = runPrerender(dist, ['/', '/about', '/docs/intro/'], ['/about']);
    assert.equal(r.code, 0, r.stderr);
    assert.equal(r.lines.length, 1, 'stdout carries exactly one line');
    assert.deepEqual(r.summary.routes.map(x => [x.route, x.file, x.staticOnly]),
      [['/', 'index.html', false], ['/about', 'about/index.html', true], ['/docs/intro', 'docs/intro/index.html', false]]);
    assert.equal(r.summary.ok, true);
    assert.equal(r.summary.manifest, 'ssg-manifest.json');
    const manifest = JSON.parse(readFileSync(join(dist, 'ssg-manifest.json'), 'utf8'));
    assert.equal(manifest.version, 2);
    assert.equal(manifest.mode, 'ssg');
    assert.deepEqual(manifest.routes, r.summary.routes);
    for (const e of r.summary.routes) {
      const html = readFileSync(join(dist, e.file), 'utf8');
      assert.equal(Buffer.byteLength(html), e.bytes);
      assert.ok(html.includes(`data-lp-ssg-route="${e.route}"`));
      assert.ok(e.nodes >= 10);
      assert.ok(!/(?:href|src)="\.\//.test(html) && !html.includes("'./"), 'asset URLs are absolute for nested slices');
      assert.ok(html.includes('href="/bundle.css"'));
    }
    const docs = readFileSync(join(dist, 'docs/intro/index.html'), 'utf8');
    assert.ok(docs.includes("from '/runtime/boot.mjs'") && docs.includes('"wasm":"/wasm/app_lp2.js"'));
    assert.ok(docs.includes('<h1 data-node="2" aria-disabled="false" class="title">Docs · Intro</h1>'));
    assert.ok(docs.includes('data-note="a &quot;b&quot; &amp; &lt;c&gt;"'), 'attribute escaping');
    assert.ok(docs.includes('>Intro &amp; &lt;docs&gt; "quoted" \'single\'</p>'), 'text escaping');
    assert.ok(docs.includes('<div id="lakeport-status" hidden'), 'loading overlay hidden over pre-rendered content');
    const pages = Object.fromEntries(manifest.pages.map(p => [p.route, p]));
    assert.equal(pages['/'].navigated, false);
    assert.equal(pages['/docs/intro'].navigated, true);
    assert.equal(pages['/docs/intro'].resolvedUrl, '/docs/intro');
    assert.equal(pages['/'].effectsDeferred, 1, 'the KV_GET released by initialize is deferred to the client');
    assert.equal(manifest.wasm.sha256, sha(readFileSync(join(dist, 'wasm/app_lp2.wasm'))));
  });

  test('[synthetic] determinism: two independent runs are byte-identical', () => {
    const files = ['index.html', 'about/index.html', 'docs/intro/index.html', 'ssg-manifest.json'];
    const hashes = ['a2x', 'a2y'].map(n => {
      const dist = syntheticDist(n);
      const r = runPrerender(dist, ['/', '/about', '/docs/intro'], ['/about']);
      assert.equal(r.code, 0, r.stderr);
      return treeHash(dist, files);
    });
    assert.equal(hashes[0], hashes[1]);
  });

  test('[real wasm] workspace-board "/" pre-renders from the compiled Lean view; deterministic across runs', t => {
    assert.equal(SKIP_REAL,false, String(SKIP_REAL));
    const out = ['b1', 'b2'].map(n => {
      const dist = realDist(n);
      const r = runPrerender(dist, ['/']);
      assert.equal(r.code, 0, r.stderr);
      assert.equal(r.lines.length, 1);
      return { dist, r, html: readFileSync(join(dist, 'index.html'), 'utf8') };
    });
    assert.equal(out[0].html, out[1].html);
    assert.equal(readFileSync(join(out[0].dist, 'ssg-manifest.json'), 'utf8'), readFileSync(join(out[1].dist, 'ssg-manifest.json'), 'utf8'));
    const [{ r, html, dist }] = out;
    assert.ok(r.summary.routes[0].nodes > 100, 'the full board view');
    assert.ok(html.includes('<div id="lakeport-root" data-lp-ssg-route="/"><div data-node="0"'));
    assert.ok(html.includes('Workspace Board'));
    assert.ok(!html.includes('data-lp-url='), 'router metadata is typed rather than a DOM data attribute');
    const manifest = JSON.parse(readFileSync(join(dist, 'ssg-manifest.json'), 'utf8'));
    assert.equal(manifest.wasm.sha256, sha(readFileSync(join(dist, 'wasm/app_lp2.wasm'))));
    assert.equal(manifest.wasm.sha256, REAL_WASM_SHA);
    assert.equal(manifest.pages[0].resolvedUrl, '/board');
    t.diagnostic(`real dist=${REAL_DIST} wasm=${REAL_WASM_SHA} index.html sha256=${sha(html)} bytes=${Buffer.byteLength(html)}`);
  });

  test('[real wasm] typed router renders /motion from a named navigation', t => {
    assert.equal(SKIP_REAL,false, String(SKIP_REAL));
    const dist = realDist('b3');
    const r = runPrerender(dist, ['/', '/motion']);
    assert.equal(r.code, 0, r.stderr);
    assert.ok(existsSync(join(dist, 'motion/index.html')));
    const manifest = JSON.parse(readFileSync(join(dist, 'ssg-manifest.json'), 'utf8'));
    assert.equal(manifest.pages[1].resolvedUrl, '/motion');
    assert.ok(!readFileSync(join(dist, 'motion/index.html'), 'utf8').includes('data-lp-url='));
    t.diagnostic('Compiled Lean navigation rendered /motion with typed router metadata');
  });

  test('[unit] route validation mirrors Project.validateSsgRoute; re-running on a rendered dist is refused', () => {
    assert.equal(normalizeRoute('/a/b/'), '/a/b');
    assert.equal(normalizeRoute('/'), '/');
    for (const bad of ['a', '/../x', '/a//b', '/a?b', '/a b', '/./a', '/é']) assert.throws(() => normalizeRoute(bad), /route/);
    assert.equal(routeFile('/'), 'index.html');
    assert.equal(routeFile('/docs/intro'), 'docs/intro/index.html');
    const dist = syntheticDist('a5');
    assert.equal(runPrerender(dist, ['/x/../y']).code, 1);
    assert.equal(runPrerender(dist, ['/']).code, 0);
    const again = runPrerender(dist, ['/']);
    assert.equal(again.code, 1);
    assert.match(again.stderr, /already a pre-rendered page/);
    const usage = spawnSync(process.execPath, [PRERENDER, '--bogus'], { encoding: 'utf8' });
    assert.equal(usage.status, 2);
  });
});

/* =========================================================================== (b) hydration */

describe('(b) in-place hydration', () => {
  test('[synthetic] page module starts hydration without interaction; first click executes once', async () => {
    const dist = syntheticDist('page-load');
    assert.equal(runPrerender(dist, ['/']).code, 0);
    const html = readFileSync(join(dist, 'index.html'), 'utf8');
    const doc = loadPage(html, { url: 'http://localhost/' });
    const root = doc.getElementById('lakeport-root');
    const button = root.querySelector('[data-node="4"]');
    assert.ok(html.includes('<link rel="modulepreload" href="/wasm/app_lp2.js">'));
    const script = /<script type="module">([\s\S]*?)<\/script>/.exec(html)?.[1];
    assert.ok(script, 'interactive page has a startup module');
    const trace = [];
    let started = false, pending, session;
    // Link the actual shell's import to an instrumented real mount. No DOM event,
    // idle callback or timer is fired to start it. App logic is synthetic.
    const factory = makeSyntheticFactory({ trace });
    globalThis.__LAKEPORT_BOOT_TEST_MOUNT__ = options => {
      pending = mount({ ...options, document: doc, hmr: false,
        wasmFactory: options => { started = true; return factory(options); } });
      return pending;
    };
    const linkage = 'data:text/javascript,' + encodeURIComponent('export const mount = globalThis.__LAKEPORT_BOOT_TEST_MOUNT__;');
    try {
      await import('data:text/javascript,' + encodeURIComponent(
        'const location = { protocol: "https:" };\n' + script.replace("'/runtime/boot.mjs'", JSON.stringify(linkage))));
      assert.equal(started, true, 'factory starts as the page module executes');
      session = await pending;
      assert.ok(session);
      assert.equal(root.getAttribute('data-lp-hydrated'), '/');
      assert.equal(session.renderer.element(4), button, 'adopts the prerendered button');
      assert.equal(trace.filter(x => x.type === 'elementCapture').length, 0);
      button.dispatchEvent(createEvent('click'));
      assert.equal(trace.filter(x => x.type === 'elementCapture').length, 1);
      assert.equal(button.getAttribute('aria-label'), 'Count: 1');
    } finally {
      session?.dispose('test');
      delete globalThis.__LAKEPORT_BOOT_TEST_MOUNT__;
    }
  });

  test('[real wasm] boot.mount hydrates "/" in place: created 0, every node adopted, pre-hydration edit + focus kept and replayed into Lean',
    async t => {
    assert.equal(SKIP_REAL,false, String(SKIP_REAL));
      const dist = realDist('h1');
      const pre = runPrerender(dist, ['/']);
      assert.equal(pre.code, 0, pre.stderr);
      const nodes = pre.summary.routes[0].nodes;
      const html = readFileSync(join(dist, 'index.html'), 'utf8');
      const doc = loadPage(html, { url: 'http://localhost/' });
      const root = doc.getElementById('lakeport-root');
      const before = new Map(root.querySelectorAll('[data-node]').map(el => [Number(el.getAttribute('data-node')), el]));
      const rawBefore = new Map();
      const collect = host => {
        for (const c of host.childNodes) {
          if (c.nodeType === 8) {
            const m = /^lp-text:([0-9]+):start$/.exec(c.data);
            if (m) { assert.equal(c.nextSibling.nodeType, 3); rawBefore.set(Number(m[1]), c.nextSibling); }
          } else if (c.nodeType === 1) collect(c);
        }
      };
      collect(root);
      assert.equal(before.size + rawBefore.size, nodes, 'physical elements plus raw text identities cover every canonical node');
      // The user types and selects text before the Wasm arrives.
      const input = root.querySelectorAll('input').find(el => el.getAttribute('aria-label') === 'New task title');
      const inputId = Number(input.getAttribute('data-node'));
      input.value = 'Ship SSG';
      input.focus();
      input.setSelectionRange(2, 4);
      const factory = (await import(pathToFileURL(join(dist, 'wasm/app_lp2.js')).href)).default;
      const session = await mount({ document: doc, wasmFactory: factory, hmr: false });
      assert.ok(session, `mounted: ${doc.getElementById('lakeport-status')?.textContent}`);
      try {
        const rs = session.renderer.stats;
        assert.equal(rs.created, 0, 'no element created for a matching tree');
        assert.equal(rs.hydrated, nodes);
        assert.equal(rs.staleRemoved, 0);
        assert.equal(rs.moved, 0);
        assert.deepEqual(session.hydration.preHydrationEdits, [{ id: inputId, value: 'Ship SSG' }]);
        for (const [id, el] of before) assert.equal(session.renderer.element(id), el, `node ${id} keeps its element`);
        for (const [id, text] of rawBefore) assert.equal(session.renderer.element(id), text, `raw text ${id} keeps its object`);
        assert.equal(doc.activeElement, input);
        assert.deepEqual([input.selectionStart, input.selectionEnd], [2, 4]);
        assert.equal(input.value, 'Ship SSG');
        assert.deepEqual(session.hydrationReplayed, [{ id: inputId, class: 'installed' }], 'edit replayed into the Lean session');
        assert.equal(root.hasAttribute('data-lp-ssg-route'), false);
        assert.equal(root.getAttribute('data-lp-hydrated'), '/');
        assert.equal(doc.getElementById('lakeport-status').hidden, true);
        assert.deepEqual(doc.defaultView.history.entries.map(e => [e.kind, e.url]), [['replace', '/board']]);
        // Later commits take the normal path: adding the typed task creates its card.
        const add = root.querySelectorAll('button').find(b => b.getAttribute('data-action') === 'add-task');
        add.dispatchEvent(createEvent('click'));
        assert.ok(rs.created > 0, 'post-hydration commit creates new nodes');
        assert.ok(root.querySelectorAll('h3').some(h => h.textContent === 'Ship SSG'), 'Lean holds the replayed pre-hydration text');
        t.diagnostic(`hydrated=${rs.hydrated} created(after add)=${rs.created}`);
      } finally { session.dispose('test'); }
    });

  test('[real wasm] initial canonical presentation adopts all element and raw Text objects before route synchronization', async () => {
    const dist=realDist('raw-initial'), pre=runPrerender(dist,['/']);
    assert.equal(pre.code,0,pre.stderr);
    const html=readFileSync(join(dist,'index.html'),'utf8'), doc=loadPage(html), root=doc.getElementById('lakeport-root');
    const objects=new Map(root.querySelectorAll('[data-node]').map(n=>[Number(n.getAttribute('data-node')),n]));
    const walk=host=>{for(const n of host.childNodes) {
      if(n.nodeType===1) walk(n);
      else if(n.nodeType===8) {const m=/^lp-text:([0-9]+):start$/.exec(n.data); if(m) objects.set(Number(m[1]),n.nextSibling);}
    }}; walk(root);
    const factory=(await import(pathToFileURL(join(dist,'wasm/app_lp2.js')).href)).default;
    const raw=await factory();
    const {attachRuntime}=await import('../web-runtime/runtime-abi.mjs');
    const session=new LakeportSession({client:attachRuntime(raw),container:null,document:null,config:{...readShellConfig(html),hmr:false},schedule:()=>{}});
    try {
      assert.equal(session.start().class,'installed');
      session.attachRenderer(root,{replayEdits:false});
      assert.equal(session.terminal,null);
      assert.equal(objects.size,pre.summary.routes[0].nodes);
      assert.equal(session.renderer.stats.created,0);
      assert.equal(session.renderer.stats.hydrated,objects.size);
      assert.equal(session.renderer.stats.moved,0);
      for(const [id,obj] of objects) assert.equal(session.renderer.element(id),obj,`identity ${id}`);
    } finally {session.dispose('test');}
  });

  test('[synthetic] nested /docs/intro/: boot navigates to the slice route, hydrates with 0 creates, then effects and client navigation continue', async () => {
    const dist = syntheticDist('h2');
    assert.equal(runPrerender(dist, ['/', '/docs/intro']).code, 0);
    const html = readFileSync(join(dist, 'docs/intro/index.html'), 'utf8');
    const doc = loadPage(html, { url: 'http://localhost/docs/intro/' }); // static hosts serve /route/
    const root = doc.getElementById('lakeport-root');
    const svgEl = root.querySelector('[data-node="5"]');
    assert.equal(svgEl.namespaceURI, SVG_NS, 'the page parser put the icon in the SVG namespace');
    const trace = [];
    const session = await mount({ document: doc, wasmFactory: makeSyntheticFactory({ trace }), hmr: false,
      kvStore: new Map([['greeting', 'hello']]) });
    try {
      assert.ok(session);
      assert.deepEqual(trace.slice(0, 3).map(x => x.type), ['initialize', 'ack', 'named'], 'initialize, plumbing, then the route sync');
      const rs = session.renderer.stats;
      assert.equal(rs.created, 0);
      assert.equal(rs.hydrated, 11);
      assert.equal(session.renderer.element(5), svgEl);
      assert.equal(root.getAttribute('data-lp-hydrated'), '/docs/intro');
      await tick(5);
      const effectAt = trace.findIndex(x => x.type === 'named' && x.messageId === 5);
      assert.ok(effectAt > 2, 'the deferred KV_GET response is dispatched only after initialize + route sync');
      assert.equal(session.renderer.element(9), root.querySelector('[data-node="9"]'), 'the hydrated element is updated in place');
      assert.equal(root.querySelector('[data-node="9"]').textContent, 'effect: hello', 'deferred KV_GET ran after hydration');
      const win = doc.defaultView;
      assert.deepEqual(win.history.entries.map(e => [e.kind, e.url]), [['replace', '/docs/intro']]);
      session.navigate('/about');
      assert.equal(root.querySelector('h1').textContent, 'About Lakeport');
      assert.equal(root.querySelector('[data-node="8"]'), null);
      assert.deepEqual(win.history.entries.at(-1), { kind: 'push', state: { lpUrl: '/about' }, url: '/about' });
      win.history.replaceState(null, '', '/');
      win.dispatchEvent(createEvent('popstate', { bubbles: false }));
      assert.equal(root.querySelector('h1').textContent, 'Home');
    } finally { session.dispose('test'); }
  });

  test('[unit] raw text boundaries preserve adjacent identities, Unicode, escaping and empty strings', () => {
    const doc = createDocument(), c = doc.createElement('div'); doc.body.appendChild(c);
    const r = new DomRenderer(c, {document:doc}), m = new ViewMirror();
    const values = ['A&<雪>😀\r\n', '', 'B', 'C'];
    const ops = [{type:'createElement',id:1,props:decodeElementProps(dto([0,0]))}, ...values.map((value,i)=>({type:'createText',id:i+2,value})),
      {type:'place',id:1,parent:null,index:0}, ...values.map((_,i)=>({type:'place',id:i+2,parent:1,index:i}))];
    r.commit(frame(m, ops));
    const html = serializeChildren(c, undefined, node=>r.textIdentity(node));
    assert.ok(html.includes('A&amp;&lt;雪&gt;😀'));
    const target = doc.createElement('div'); doc.body.appendChild(target);
    target.setAttribute('data-lp-ssg-route','/'); parseHtmlInto(target,html);
    const original = target.firstChild.childNodes.filter(n=>n.nodeType===3);
    const emptyAnchor = target.firstChild.childNodes.find(n=>n.nodeType===8 && n.data==='lp-text:3:start');
    const makeText = doc.createTextNode.bind(doc); let physicalCreates=0;
    doc.createTextNode = value => { physicalCreates++; return makeText(value); };
    const h = new DomRenderer(target,{document:doc});
    const hydratedMirror = new ViewMirror();
    const result = h.commit(frame(hydratedMirror,ops));
    assert.equal(result.created,0); assert.equal(result.hydrated,5);
    assert.equal(physicalCreates,0, 'matching hydration allocates no Text, including empty content');
    assert.equal(h.stats.hydratedEmptyTextAnchors,1);
    assert.equal(h.element(3),emptyAnchor, 'empty content adopts the existing inert identity');
    assert.deepEqual(target.firstChild.childNodes.map(n=>n.data),values);
    for (const [i,id] of [2,4,5].entries()) assert.equal(h.element(id),original[i]);
    assert.equal(target.firstChild.childNodes.some(n=>n.nodeType===8 && n.data.startsWith('lp-text:')),false);
    h.commit(frame(hydratedMirror,[{type:'setText',id:3,value:'visible'}]));
    assert.equal(h.element(3).nodeType,3); assert.equal(h.element(3).data,'visible');
    assert.equal(physicalCreates,1); assert.equal(h.stats.created,1);
    assert.equal(emptyAnchor.parentNode,null);
  });

  test('[unit] untrusted raw text markers reconcile wrong value, order, type, duplicate and malformed boundaries', () => {
    for (const markup of [
      '<!--lp-text:2:start-->wrong<!--lp-text:2:end-->',
      '<!--lp-text:3:start-->ok<!--lp-text:3:end-->',
      '<!--lp-text:2:start-->ok<!--lp-text:9:end-->',
      '<!--lp-text:2:start-->ok<!--lp-text:2:end--><!--lp-text:2:start-->ok<!--lp-text:2:end-->',
      'extra<!--lp-text:2:start-->ok<!--lp-text:2:end-->',
    ]) {
      const doc=createDocument(), c=doc.createElement('div'); doc.body.appendChild(c);
      c.setAttribute('data-lp-ssg-route','/'); parseHtmlInto(c,`<div data-node="1">${markup}</div>`);
      const h=new DomRenderer(c,{document:doc});
      const result=h.commit(frame(new ViewMirror(),[{type:'createElement',id:1,props:decodeElementProps(dto([0,0]))},{type:'createText',id:2,value:'ok'},
        {type:'place',id:1,parent:null,index:0},{type:'place',id:2,parent:1,index:0}]));
      assert.equal(result.created,1); assert.equal(result.hydrated,1);
      assert.equal(c.firstChild.childNodes.length,1); assert.equal(c.textContent,'ok');
    }
  });

  test('[unit] mismatched markup reconciles in one frame: wrong tag replaced, stale removed, missing created, user edit kept', () => {
    const doc = createDocument();
    const c = doc.createElement('div');
    c.setAttribute('id', 'lakeport-root');
    c.setAttribute('data-lp-ssg-route', '/');
    doc.body.appendChild(c);
    parseHtmlInto(c, '<main data-node="1" class="old" data-stale="x" style="--old: 1;"><p data-node="2">Title</p>' +
      '<input data-node="3" aria-label="Q" type="text" value="seed"><span data-node="99">stale</span>\n </main>');
    const keep = { main: c.querySelector('[data-node="1"]'), input: c.querySelector('[data-node="3"]'), p: c.querySelector('[data-node="2"]') };
    keep.input.value = 'typed';
    keep.input.focus();
    const r = new DomRenderer(c, { document: doc });
    const m = new ViewMirror();
    const res = r.commit(frame(m, [
      {type:'createElement',id:1,props:decodeElementProps(dto([0,4],{presentation:['app',[['--new','2']],[['fresh','y']]]}))}, {type:'createElement',id:2,props:decodeElementProps(dto([6,1,'Title']))},
      {type:'createElement',id:3,props:decodeElementProps(dto([2,'seed',null,'',0],{label:'Q'}))},
      {type:'createElement',id:4,props:decodeElementProps(dto([1],{enabled:false,events:[0]}))}, {type:'createText',id:50,value:'Go'}, {type:'place',id:50,parent:4,index:0},
      { type: 'place', id: 1, parent: null, index: 0 }, { type: 'place', id: 2, parent: 1, index: 0 },
      { type: 'place', id: 3, parent: 1, index: 1 }, { type: 'place', id: 4, parent: 1, index: 2 },
    ]));
    assert.equal(res.hydrated, 2, 'main + input adopted');
    assert.equal(res.created, 3, 'h1, missing button and its text child created');
    assert.equal(res.removed, 2, 'stale <p> and node 99 removed');
    assert.deepEqual(res.preHydrationEdits, [{ id: 3, value: 'typed' }]);
    assert.equal(r.element(1), keep.main);
    assert.equal(r.element(3), keep.input);
    assert.equal(keep.input.value, 'typed');
    assert.equal(doc.activeElement, keep.input);
    assert.equal(keep.p.isConnected, false);
    assert.equal(serializeChildren(c),
      '<main data-node="1" aria-disabled="false" class="app" data-fresh="y" style="--new: 2;"><h1 data-node="2" aria-disabled="false">Title</h1>' +
      '<input data-node="3" aria-disabled="false" aria-label="Q" type="text" value="typed"><button data-node="4" aria-disabled="true" disabled="" type="button">Go</button></main>');
    assert.equal(c.getAttribute('data-lp-hydrated'), '/');
    // commit 1 takes the normal path
    r.commit(frame(m, [{type:'setElement',id:2,props:decodeElementProps(dto([6,1,'Next']))}]));
    assert.equal(r.lastHydration, res);
    assert.equal(r.element(2).textContent, 'Next');
  });

  test('[synthetic] SPA mode unchanged: without data-lp-ssg-route every node is created and nothing is hydrated', async () => {
    const doc = createDocument({ url: 'http://localhost/' });
    const root = doc.createElement('div');
    root.setAttribute('id', 'lakeport-root');
    doc.body.appendChild(root);
    const session = await mount({ document: doc, wasmFactory: makeSyntheticFactory(), hmr: false, kvStore: new Map() });
    try {
      assert.ok(session);
      assert.equal(session.renderer.stats.hydrated, 0);
      assert.equal(session.renderer.stats.created, 10);
      assert.equal(session.hydration, null);
      assert.equal(session.renderer.lastHydration, null);
      assert.equal(root.hasAttribute('data-lp-hydrated'), false);
    } finally { session.dispose('test'); }
  });

  test('[unit] ssgInitialUrl keeps the slice route only when the browser is exactly at it', () => {
    assert.equal(normalizeSsgPath('/docs/intro/'), '/docs/intro');
    assert.equal(normalizeSsgPath('/docs/intro/index.html'), '/docs/intro');
    assert.equal(normalizeSsgPath('/index.html'), '/');
    assert.equal(ssgInitialUrl('/docs/intro', '/docs/intro/'), '/docs/intro');
    assert.equal(ssgInitialUrl('/docs/intro', '/docs/intro/index.html'), '/docs/intro');
    assert.equal(ssgInitialUrl('/', '/'), '/');
    assert.equal(ssgInitialUrl('/docs/intro', '/docs/intro?tab=2'), '/docs/intro?tab=2');
    assert.equal(ssgInitialUrl('/docs/intro', browserLocationUrl({ pathname: '/docs/intro/index.html', search: '?x=1&x=2', hash: '#part' })), '/docs/intro?x=1&x=2#part');
    assert.equal(browserLocationUrl({ pathname: '/docs', search: '?q=x', hash: '#/literal' }), '/docs?q=x#/literal');
    assert.equal(browserLocationUrl(new URL('https://example.test/docs?#')), '/docs?#');
    assert.equal(browserLocationUrl(new URL('https://example.test/docs#fragment?literal')), '/docs#fragment?literal');
    assert.equal(ssgInitialUrl('/about', '/other'), '/other');
    assert.equal(ssgInitialUrl('/about', null), '/about');
  });
});

/* =========================================================================== (c) static-only */

describe('(c) zero-Wasm staticOnlyRoutes', () => {
  const assertZeroJs = html => {
    assert.equal(/<script\b/i.test(html), false, 'no script element');
    assert.equal(/\.wasm\b/.test(html), false, 'no wasm reference');
    assert.equal(/\.m?js\b/.test(html), false, 'no JS module reference');
    assert.equal(/modulepreload|<noscript/i.test(html), false);
    assert.deepEqual(staticViolations(html), []);
    assert.ok(html.includes('<link rel="stylesheet" href="/bundle.css"'), 'CSS still ships');
    assert.ok(html.includes('data-lp-static="true"'));
  };

  test('[synthetic] /about ships HTML + CSS only while hydrated siblings keep their module script', () => {
    const dist = syntheticDist('c1');
    assert.equal(runPrerender(dist, ['/', '/about'], ['/about']).code, 0);
    const about = readFileSync(join(dist, 'about/index.html'), 'utf8');
    assertZeroJs(about);
    assert.ok(about.includes('<h1 data-node="2" aria-disabled="false" class="title">About Lakeport</h1>'));
    const home = readFileSync(join(dist, 'index.html'), 'utf8');
    assert.ok(home.includes('<script type="module">') && home.includes('/wasm/app_lp2.wasm'));
  });

  test('[real wasm] static-only "/" carries the same Lean markup as the hydrated page, with 0 bytes of JS/Wasm', t => {
    assert.equal(SKIP_REAL,false, String(SKIP_REAL));
    const sDist = realDist('c2s');
    const hDist = realDist('c2h');
    assert.equal(runPrerender(sDist, [], ['/']).code, 0);
    assert.equal(runPrerender(hDist, ['/']).code, 0);
    const s = readFileSync(join(sDist, 'index.html'), 'utf8');
    const h = readFileSync(join(hDist, 'index.html'), 'utf8');
    assertZeroJs(s);
    assert.equal(rootMarkup(s), rootMarkup(h));
    t.diagnostic(`static-only index.html sha256=${sha(s)} bytes=${Buffer.byteLength(s)}`);
  });

  test('[unit] the zero-JS gate inspects tags, not page text', () => {
    assert.deepEqual(staticViolations('<p>see app_lp2.wasm and boot.mjs</p>'), []);
    assert.equal(staticViolations('<script>x</script>').length, 1);
    assert.equal(staticViolations('<div onclick="x()">a</div>').length, 1);
    assert.equal(staticViolations('<img src="/a.wasm">').length, 1);
    assert.equal(staticViolations('<link rel="modulepreload" href="/x">').length, 1);
    assert.equal(staticViolations('<a href="javascript:alert(1)">x</a>').length, 1);
  });
});

/* =========================================================================== (d) SVG */

describe('(d) typed SVG namespace rendering [unit: synthetic semantic patches]', () => {
  const props = (kind, attrs = []) => decodeElementProps(dto(svgContent(kind,attrs),{presentation:[kind==='svg'?'icon':'',[],[]]}));
  function svgScene() {
    const doc = createDocument(), c = doc.createElement('div');
    doc.body.appendChild(c);
    const r = new DomRenderer(c, { document: doc }), m = new ViewMirror();
    r.commit(frame(m, [
      { type: 'createElement', id: 1, props: props('svg', [['viewBox', DEFAULT_VIEWBOX], ['fill', 'none'], ['stroke', 'currentColor'], ['strokeWidth', '1.5']]) },
      { type: 'createElement', id: 2, props: props('path', [['d', 'M0 0L24 24'], ['stroke', 'red']]) },
      { type: 'createElement', id: 3, props: props('circle', [['cx', '12'], ['cy', '12'], ['r', '4'], ['fill', 'blue']]) },
      { type: 'createElement', id: 4, props: props('rect', [['x', '1'], ['y', '2'], ['width', '10'], ['height', '6'], ['rx', '1'], ['strokeWidth', '2']]) },
      { type: 'place', id: 1, parent: null, index: 0 }, { type: 'place', id: 2, parent: 1, index: 0 },
      { type: 'place', id: 3, parent: 1, index: 1 }, { type: 'place', id: 4, parent: 1, index: 2 },
    ]));
    return { doc, c, r, m };
  }
  test('[unit] SVG nodes use their namespace and typed attributes', () => {
    const { r } = svgScene();
    const svg = r.element(1), path = r.element(2), circle = r.element(3), rect = r.element(4);
    for (const [el, name] of [[svg, 'svg'], [path, 'path'], [circle, 'circle'], [rect, 'rect']]) {
      assert.equal(el.namespaceURI, SVG_NS); assert.equal(el.localName, name);
    }
    assert.equal(svg.getAttribute('viewBox'), DEFAULT_VIEWBOX);
    assert.equal(svg.getAttribute('fill'), 'none'); assert.equal(svg.getAttribute('stroke'), 'currentColor');
    assert.equal(svg.getAttribute('stroke-width'), '1.5'); assert.equal(svg.getAttribute('class'), 'icon');
    assert.equal(svg.hasAttribute('data-lp-svg'), false);
    assert.equal(path.getAttribute('d'), 'M0 0L24 24'); assert.equal(path.getAttribute('stroke'), 'red');
    assert.equal(path.childNodes.length, 0);
    assert.deepEqual(['cx', 'cy', 'r', 'fill'].map(a => circle.getAttribute(a)), ['12', '12', '4', 'blue']);
    assert.deepEqual(['x', 'y', 'width', 'height', 'rx', 'stroke-width'].map(a => rect.getAttribute(a)), ['1', '2', '10', '6', '1', '2']);
    assert.deepEqual(svg.children, [path, circle, rect]);
  });
  test('[unit] typed SVG property updates remove old attributes, retag, reorder and remove', () => {
    const { r, m, c } = svgScene(), path0 = r.element(2);
    r.commit(frame(m, [
      { type: 'setElement', id: 2, props: props('path', [['d', 'M1 1']]) },
      { type: 'setElement', id: 3, props: props('circle', [['cx', '12'], ['cy', '12'], ['r', '4']]) },
      { type: 'place', id: 4, parent: 1, index: 0 },
    ]));
    assert.equal(r.element(2), path0); assert.equal(path0.getAttribute('d'), 'M1 1');
    assert.equal(path0.hasAttribute('stroke'), false); assert.equal(path0.childNodes.length, 0);
    assert.equal(r.element(3).hasAttribute('fill'), false);
    assert.deepEqual(r.element(1).children.map(e => e.getAttribute('data-node')), ['4', '2', '3']);
    assert.throws(() => frame(m, [{ type: 'setText', id: 2, value: 'invalid text mutation' }]), /canonical rejection|incompatibleText/i);
    assert.throws(()=>frame(m,[{type:'setElement',id:3,props:props('rect',[['width','5'],['height','5']])}]),/canonical rejection|incompatible|mount|kind|semantic/i);
    r.commit(frame(m,[{type:'remove',id:3},{type:'createElement',id:3,props:props('rect',[['width','5'],['height','5']])},{type:'place',id:3,parent:1,index:2}]));
    const rect = r.element(3);
    assert.equal(rect.localName, 'rect'); assert.equal(rect.namespaceURI, SVG_NS);
    assert.equal(rect.getAttribute('data-node'), '3'); assert.equal(rect.hasAttribute('cx'), false);
    assert.equal(rect.getAttribute('width'), '5');
    r.commit(frame(m, [{ type: 'remove', id: 4 }]));
    assert.equal(r.element(4), null); assert.equal(r.element(1).children.length, 2);
    const survivors=[m.canonicalNode(2),m.canonicalNode(3)];
    assert.throws(()=>frame(m,[{type:'setElement',id:1,props:decodeElementProps(dto([0,0]))}]),/canonical rejection|incompatible|mount|kind|semantic/i);
    r.commit(frame(m,[{type:'remove',id:1},{type:'createElement',id:1,props:decodeElementProps(dto([0,0],{presentation:['plain',[],[]]}))},...survivors.flatMap(n=>[{type:'createElement',id:n.id,props:n.props},{type:'place',id:n.id,parent:1,index:n.id===2?0:1}])]));
    const div = r.element(1);
    assert.equal(div.namespaceURI, HTML_NS); assert.equal(div.localName, 'div');
    assert.equal(div.hasAttribute('viewBox'), false); assert.equal(div.hasAttribute('stroke'), false);
    assert.equal(div.children.length, 2); assert.equal(c.children[0], div);
  });
  test('[unit] inline SVG serializes canonically and restores its namespace; HTML children are omitted', () => {
    const { c, doc, r, m } = svgScene(), html = serializeChildren(c);
    assert.equal(html, '<svg data-node="1" aria-disabled="false" class="icon" fill="none" stroke="currentColor" stroke-width="1.5" viewBox="0 0 24 24">' +
      '<path data-node="2" aria-disabled="false" d="M0 0L24 24" stroke="red"></path>' +
      '<circle data-node="3" aria-disabled="false" cx="12" cy="12" fill="blue" r="4"></circle>' +
      '<rect data-node="4" aria-disabled="false" height="6" rx="1" stroke-width="2" width="10" x="1" y="2"></rect></svg>');
    const back = doc.createElement('div'); parseHtmlInto(back, html);
    assert.equal(back.querySelector('[data-node="3"]').namespaceURI, SVG_NS);
    assert.equal(back.querySelector('[data-node="1"]').getAttribute('viewBox'), DEFAULT_VIEWBOX);
    r.commit(frame(m, [{type:'createElement',id:5,props:decodeElementProps(dto([6,0,'label']))}, { type: 'place', id: 5, parent: 1, index: 3 }]));
    const stats = { svgHtmlOmitted: 0 };
    assert.ok(!serializeChildren(c, stats).includes('label')); assert.equal(stats.svgHtmlOmitted, 1);
  });
  test('[unit] SVG fails explicitly without createElementNS', () => {
    const doc = createDocument(), c = doc.createElement('div'); doc.createElementNS = undefined;
    const r = new DomRenderer(c, { document: doc });
    assert.throws(() => r.commit(frame(new ViewMirror(), [{ type: 'createElement', id: 1, props: props('svg', [['viewBox', '0 0 8 8']]) }])), /createElementNS/);
  });
});

/* =========================================================================== (e) pointer drag */

describe('(e) pointer drag ghost [unit: synthetic events on the virtual DOM]', () => {
  function board({ touchActionNone = false } = {}) {
    const doc = createDocument();
    const c = doc.createElement('div');
    doc.body.appendChild(c);
    const drops = [];
    const r = new DomRenderer(c, { document: doc, onDrop: (p, z) => drops.push([p, z]), onPress: () => drops.push('press') });
    const m = new ViewMirror();
    r.commit(frame(m, [
      {type:'createElement',id:1,props:decodeElementProps(dto([0,0]))}, {type:'createElement',id:2,props:decodeElementProps(dto([0,0],{dropZone:7,presentation:['',[],[['column','todo']]]}))}, {type:'createElement',id:3,props:decodeElementProps(dto([0,0],{draggable:501}))}, {type:'createElement',id:4,props:decodeElementProps(dto([1],{enabled:true,events:[0]}))}, {type:'createText',id:50,value:'Go'}, {type:'place',id:50,parent:4,index:0},
      {type:'createElement',id:5,props:decodeElementProps(dto([0,0],{dropZone:9,presentation:['',[],[['column','done']]]}))},
      { type: 'place', id: 1, parent: null, index: 0 }, { type: 'place', id: 2, parent: 1, index: 0 }, { type: 'place', id: 3, parent: 2, index: 0 },
      { type: 'place', id: 4, parent: 3, index: 0 }, { type: 'place', id: 5, parent: 1, index: 1 },
    ]));
    const card = r.element(3), zoneA = r.element(2), zoneB = r.element(5);
    card._rect = { left: 10, top: 20, width: 100, height: 40 };
    if (touchActionNone) card.style.setProperty('touch-action', 'none'); // as a stylesheet would declare it
    doc._hit = (x) => (x > 200 ? zoneB : zoneA);
    const win = doc.defaultView;
    const p = (type, x, y, extra = {}) => createEvent(type, { pointerId: 1, isPrimary: true, pointerType: 'mouse', button: 0, clientX: x, clientY: y, ...extra });
    return { doc, c, r, drops, card, zoneA, zoneB, win, p };
  }
  const ghostOf = doc => doc.body.children.find(e => e.getAttribute('data-lp-drag-ghost') === 'true') ?? null;

  test('[unit] mouse: 5px slop, fixed ghost follows, drop zone hit-tested, one drop, cleanup, click suppressed', () => {
    const { doc, r, drops, card, zoneB, win, p } = board();
    card.dispatchEvent(p('pointerdown', 20, 30));
    win.dispatchEvent(p('pointermove', 23, 32));
    assert.equal(ghostOf(doc), null, 'inside the slop');
    win.dispatchEvent(p('pointermove', 260, 40));
    const ghost = ghostOf(doc);
    assert.ok(ghost, 'ghost shown after the slop');
    assert.equal(ghost.style.position, 'fixed');
    assert.equal(ghost.style.pointerEvents, 'none');
    assert.equal(ghost.style.transform, 'translate(240px, 10px)');
    assert.equal(ghost.hasAttribute('data-node'), false);
    assert.equal(ghost.querySelectorAll('[data-node]').length, 0);
    assert.equal(card.getAttribute('data-dragging'), 'true');
    assert.equal(zoneB.getAttribute('data-drag-over'), 'true');
    win.dispatchEvent(p('pointerup', 260, 40));
    assert.deepEqual(drops, [[501, 9]]);
    assert.equal(ghostOf(doc), null);
    assert.equal(card.hasAttribute('data-dragging'), false);
    assert.equal(zoneB.hasAttribute('data-drag-over'), false);
    assert.equal(win.listenerCount('pointermove'), 0, 'listeners removed');
    r.element(4).dispatchEvent(createEvent('click'));
    assert.deepEqual(drops, [[501, 9]], 'the click ending a drag is not a press');
    assert.equal(r.stats.pointerDrags, 1);
  });

  test('[unit] HTML5 dragstart before the slop wins: the pointer gesture never activates; one drop', () => {
    const { doc, drops, card, zoneA, win, p } = board();
    card.dispatchEvent(p('pointerdown', 20, 30));
    const dt = { data: {}, types: [], setData(k, v) { this.data[k] = v; this.types.push(k); }, getData(k) { return this.data[k] ?? ''; } };
    card.dispatchEvent(createEvent('dragstart', { dataTransfer: dt }));
    win.dispatchEvent(p('pointermove', 260, 40));
    assert.equal(ghostOf(doc), null);
    zoneA.dispatchEvent(createEvent('dragover', { dataTransfer: dt }));
    zoneA.dispatchEvent(createEvent('drop', { dataTransfer: dt }));
    win.dispatchEvent(p('pointerup', 260, 40));
    assert.deepEqual(drops, [[501, 7]]);
    assert.equal(dt.data['application/x-lakeport-drag'], '501');
  });

  test('[unit] a dragstart after the pointer drag activated is prevented: exactly one drop', () => {
    const { drops, card, zoneB, win, p } = board();
    card.dispatchEvent(p('pointerdown', 20, 30));
    win.dispatchEvent(p('pointermove', 260, 40));
    const ds = createEvent('dragstart', { dataTransfer: null });
    card.dispatchEvent(ds);
    assert.equal(ds.defaultPrevented, true);
    zoneB.dispatchEvent(createEvent('drop', { dataTransfer: null }));
    win.dispatchEvent(p('pointerup', 260, 40));
    assert.deepEqual(drops, [[501, 9]]);
  });

  test('[unit] pointercancel and Escape clean up without dropping', () => {
    const { doc, drops, card, win, p } = board();
    card.dispatchEvent(p('pointerdown', 20, 30));
    win.dispatchEvent(p('pointermove', 260, 40));
    assert.ok(ghostOf(doc));
    win.dispatchEvent(p('pointercancel', 260, 40));
    assert.equal(ghostOf(doc), null);
    assert.equal(card.hasAttribute('data-dragging'), false);
    assert.equal(win.listenerCount('pointerup'), 0);
    card.dispatchEvent(p('pointerdown', 20, 30));
    win.dispatchEvent(p('pointermove', 260, 40));
    doc.dispatchEvent(createEvent('keydown', { key: 'Escape' }));
    assert.equal(ghostOf(doc), null);
    win.dispatchEvent(p('pointerup', 260, 40));
    assert.deepEqual(drops, []);
  });

  test('[unit] touch: a quick move is a scroll; a long press arms the ghost; touch-action:none uses the slop', async () => {
    const t1 = board();
    t1.card.dispatchEvent(t1.p('pointerdown', 20, 30, { pointerType: 'touch' }));
    t1.win.dispatchEvent(t1.p('pointermove', 20, 50, { pointerType: 'touch' }));
    await tick(320);
    assert.equal(ghostOf(t1.doc), null, 'scroll, not drag');
    t1.card.dispatchEvent(t1.p('pointerdown', 20, 30, { pointerType: 'touch' }));
    await tick(320);
    assert.ok(ghostOf(t1.doc), 'long press shows the ghost');
    const tm = createEvent('touchmove');
    t1.doc.dispatchEvent(tm);
    assert.equal(tm.defaultPrevented, true, 'page does not scroll during a drag');
    t1.win.dispatchEvent(t1.p('pointermove', 300, 30, { pointerType: 'touch' }));
    t1.win.dispatchEvent(t1.p('pointerup', 300, 30, { pointerType: 'touch' }));
    assert.deepEqual(t1.drops, [[501, 9]]);
    const t2 = board({ touchActionNone: true });
    t2.card.dispatchEvent(t2.p('pointerdown', 20, 30, { pointerType: 'touch' }));
    t2.win.dispatchEvent(t2.p('pointermove', 40, 30, { pointerType: 'touch' }));
    assert.ok(ghostOf(t2.doc), 'touch-action:none cards drag after the slop');
    t2.win.dispatchEvent(t2.p('pointerup', 40, 30, { pointerType: 'touch' }));
    assert.deepEqual(t2.drops, [[501, 7]]);
  });

  test('[unit] pointerdown inside a text field never starts a drag', () => {
    const { doc, c, r, drops, win, p } = board();
    const input = doc.createElement('input');
    r.element(3).appendChild(input);
    input.dispatchEvent(p('pointerdown', 20, 30));
    win.dispatchEvent(p('pointermove', 260, 40));
    win.dispatchEvent(p('pointerup', 260, 40));
    assert.equal(ghostOf(doc), null);
    assert.deepEqual(drops, []);
    assert.ok(c);
  });
});
