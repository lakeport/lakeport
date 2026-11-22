/** Current typed-element / per-instance canonical C pipeline; isolated inputs and outputs required. */
import { test, describe, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, extname, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const APP = join(HERE, '..');
const DIST = process.env.LAKEPORT_DIST;
assert.ok(DIST && process.env.LAKEPORT_MANIFEST && process.env.LAKEPORT_EVIDENCE, 'explicit isolated DIST, manifest and evidence required');
const MANIFEST = JSON.parse(readFileSync(process.env.LAKEPORT_MANIFEST, 'utf8'));
const EVIDENCE = process.env.LAKEPORT_EVIDENCE ?? '/home/ubuntu/.cache/lakeport/tasks/lp-tsx-css-v1/evidence';
const CHROME = process.env.CHROME ?? '/home/ubuntu/.cache/ms-playwright/chromium_headless_shell-1254/chrome-headless-shell-linux64/chrome-headless-shell';
const PW_FROM = process.env.PLAYWRIGHT_CORE_FROM ?? '/home/ubuntu/site-review/tools';
mkdirSync(EVIDENCE, { recursive: true });
const RESULTS = {};
after(() => writeFileSync(join(EVIDENCE, 'unified-web-test-results.json'), JSON.stringify(RESULTS, null, 1) + '\n'));

const { attachRuntime, FUNCTIONS } = await import(join(DIST, 'runtime/runtime-abi.mjs'));
const { LakeportSession } = await import(join(DIST, 'runtime/boot.mjs'));
const W = await import(join(DIST, 'runtime/wire2.mjs'));

const factory = (await import(join(DIST, 'wasm/app_lp2.js'))).default;
const CONFIG = JSON.parse(readFileSync(join(DIST, 'index.html'), 'utf8').match(/<script type="application\/json" id="lakeport-config"[^>]*>([^<]*)<\/script>/)[1]);

async function session(extra = {}) {
  const client = attachRuntime(await factory({ print: () => {}, printErr: () => {} }));
  const queue = [];
  const s = new LakeportSession({ client, config: CONFIG, schedule: fn => queue.push(fn), keepFrames: true, ...extra });
  const r = s.start();
  assert.equal(r.class, 'installed');
  return { s, client, flush: () => { while (queue.length) queue.shift()(); } };
}
const nodes = s => s.mirror.roots().flatMap(r => s.mirror.preorder(r.id));
const textOf = (s, re) => nodes(s).map(n=>n.props?.content.kind === 'text' ? n.props.content.value : n.type === 'text' ? n.value : '').find(v=>re.test(v));
const inputByLabel = (s, label) => nodes(s).find(n => n.props?.content.kind === 'input' && n.label === label);
const buttonByLabel = (s, label) => nodes(s).find(n => n.props?.content.kind === 'button' && n.label === label);
const columnCount = (s, slug) => {
  const {id} = nodes(s).find(n => n.props?.dropZone != null && n.props?.presentation.attrs.some(([k,v]) => k === 'column' && v === slug));
  const head = s.mirror.get(s.mirror.get(id).children[0]);
  const count = s.mirror.get(head.children[2]);
  return Number(s.mirror.preorder(count.id).map(n=>n.props?.content.value ?? n.value ?? '').join(''));
};

describe('A. real wasm bundle (Node)', () => {
  test('production + P2-1 symbol audit (re-derived from the shipped bundle)', () => {
    const link = MANIFEST.phases.link;
    const wasm = readFileSync(join(DIST, 'wasm/app_lp2.wasm'));
    const js = readFileSync(join(DIST, 'wasm/app_lp2.js'), 'utf8');
    const syms = readFileSync(link.symbols, 'utf8');
    assert.equal(link.wasm_bytes, wasm.length);
    for (const s of ['l_Float_ofScientific', 'l_UInt32_instUpwardEnumerable___lam__1', 'l_UInt32_instHasSize__2___lam__0', '9007199254740992']) {
      assert.equal(wasm.includes(Buffer.from(s)), false, `${s} in .wasm`);
      assert.equal(syms.includes(s), false, `${s} in symbol map`);
      assert.equal(js.includes(s), false, `${s} in .js`);
    }
    const names = syms.split('\n').filter(l => l.includes(':')).map(l => l.split(':').slice(1).join(':'));
    assert.equal(names.filter(n => /^initialize_(Lean|Lake)(_|$)/.test(n)).length, 0);
    assert.equal(names.filter(n => /FirstPath|Fixtures|Witnesses|lp2_test_|lp2_fault_|Lp2FaultRoot|Lp2Stage2Oracle/.test(n)).length, 0);
    assert.ok(names.some(n => n.includes('LakeportAppRoot')) && names.some(n => n.includes('LakeportStyle')));
    const bound = FUNCTIONS;
    for (const name of bound) assert.ok(js.includes('_' + name), name);
    assert.equal(/Module\["_lp2_/.test(js), false);
    const a = MANIFEST.phases.audit;
    assert.equal(a._zero_forbidden, true);
    assert.equal(a.P2_1.pass, true);
    assert.equal(a.summary.all_defined_by_Init_or_Std_members, true);
    RESULTS.audit = { wasm_bytes: wasm.length, wasm_sha256: link.wasm_sha256, exports_bound: bound.length,
      lean_namespace_hits_all_init_std: true, p2_1: a.P2_1, zero_forbidden: a._zero_forbidden };
  });

  test('dist/web is clean and self-contained; runtime has no app-specific code', () => {
    const html = readFileSync(join(DIST, 'index.html'), 'utf8').replaceAll('href="/', 'href="./');
    assert.ok(html.includes('<link rel="preload" href="./wasm/app_lp2.wasm" as="fetch" type="application/wasm" crossorigin>'));
    assert.ok(/<link rel="stylesheet" href="\.\/bundle\.css"( data-lakeport-css)?>/.test(html));
    const listing = MANIFEST.phases.dist_web.listing;
    const routes = new Set((MANIFEST.phases.ssg?.routes ?? []).map(r => r.file).filter(f => f !== 'index.html'));
    const core = listing.filter(f => !f.endsWith('.gz') && !f.startsWith('fonts/') && f !== 'ssg-manifest.json' && !routes.has(f));
    for (const f of listing.filter(f => f.endsWith('.gz'))) assert.ok(listing.includes(f.slice(0, -3)), `orphan gzip ${f}`);
    const runtimeFiles = ['boot.mjs','canonical-codec.mjs','dom-renderer.mjs','element.mjs','legacy-websockets.mjs','messages.mjs','runtime-abi.mjs','view-mirror.mjs','wire2.mjs'];
    assert.deepEqual(core, ['bundle.css','index.html', ...runtimeFiles.map(f => 'runtime/' + f), 'wasm/app_lp2.js','wasm/app_lp2.wasm'].sort());
    for (const f of runtimeFiles) {
      const t = readFileSync(join(DIST, 'runtime', f), 'utf8');
      for (const w of ['Workspace', 'Kanban', 'TaskCard', 'To Do', 'In Progress', 'Saving changes', 'Add task', 'Details'])
        assert.equal(t.includes(w), false, `${w} in runtime/${f}`);
    }
  });

  test('canonical C frames and typed presentation match bundle.css', async () => {
    const {s, flush} = await session();
    s.input(inputByLabel(s,'New task title').id,'Ship it');
    s.press(buttonByLabel(s,'Add task').id); flush();
    assert.ok(s.frames.length > 1);
    for (const f of s.frames) assert.ok(f.publicBytes > 0);
    const tokens = new Set();
    for (const n of nodes(s)) if(n.type === 'element') {
      assert.ok(n.props.presentation);
      for (const t of n.props.presentation.className.split(/\s+/).filter(Boolean)) tokens.add(t);
    }
    const css=readFileSync(join(DIST,'bundle.css'),'utf8');
    assert.deepEqual([...tokens].filter(t=>!css.includes('.'+t.replace(/[:/.[\]]/g,m=>'\\'+m))),[]);
    assert.ok([...tokens].some(t=>/^UiKit_Badge_badge_[0-9a-f]{6}$/.test(t)));
    assert.ok([...tokens].some(t=>/^Components_TaskCard_card_[0-9a-f]{6}$/.test(t)));
    RESULTS.presentation={frames:s.frames.length,tokens:tokens.size,codec:'per-instance canonical C'};
  });

  test('typing keeps input and textarea node identity (protocol level)', async () => {
    const { s, flush } = await session();
    const check = (label, text, expectTag) => {
      const n = inputByLabel(s, label);
      assert.ok(n, label);
      if (expectTag) assert.equal((n.props.content.mode === 1 ? 'textarea' : 'input'), expectTag);
      const start = s.frames.length;
      for (let i = 1; i <= text.length; i++) {
        const r = s.input(n.id, (n.props.content.value ?? '') + text.slice(0, i));
        assert.equal(r.class, 'installed');
      }
      const ops = s.frames.slice(start).flatMap(f => f.ops).filter(o => o.id === n.id);
      assert.deepEqual(ops.filter(o => ['createElement', 'remove', 'place'].includes(o.type)), [], `${label} touched`);
      assert.equal(inputByLabel(s, label).id, n.id);
      return ops.length;
    };
    check('New task title', 'Prepare customer demo', 'input');
    check('Search tasks', 'dentist', 'input');
    assert.equal(columnCount(s, 'todo'), 1);
    s.input(inputByLabel(s, 'Search tasks').id, '');
    s.press(nodes(s).filter(n => n.props?.content.kind === 'button' && n.label === 'Details')[0].id);
    check('Task title', ' (Q4)', 'input');
    check('Task notes', ' — confirmed', 'textarea');
    flush();
    assert.equal(textOf(s, /saved|Saving/), 'All changes saved');
  });

  test('drag and drop: named id 2 moves card #1 To Do -> Done, then the held save round-trips', async () => {
    const { s, flush } = await session();
    assert.deepEqual([columnCount(s, 'todo'), columnCount(s, 'doing'), columnCount(s, 'done')], [3, 2, 2]);
    const card = nodes(s).find(n => n.props?.draggable === 1);
    const zone = nodes(s).find(n => n.props?.dropZone != null && n.props.presentation.attrs.some(([k,v])=> k==='column' && v==='done')).props;
    assert.ok(card && zone);
    const r = s.drop(1, zone.dropZone);
    assert.equal(r.class, 'installed');
    const req = s.wire.decodeRequest2(s.wire.encodeRequest2(s.request({ type: 'named', messageId: 2, bytes: s.messages.encodeDragDrop(1, zone.dropZone) })));
    assert.equal(req.payload.type, 'named');
    assert.equal(req.payload.messageId, 2);
    assert.deepEqual(s.messages.decodeDragDrop(req.payload.bytes), { dragPayloadId: 1, dropZoneId: zone.dropZone });
    assert.deepEqual([columnCount(s, 'todo'), columnCount(s, 'doing'), columnCount(s, 'done')], [2, 2, 3]);
    assert.equal(textOf(s, /saved|Saving/), 'Saving changes…');
    assert.equal(s.stats.commands, 1);
    flush();
    assert.equal(textOf(s, /saved|Saving/), 'All changes saved');
    assert.equal(s.stats.acks, 1);
    RESULTS.drag_drop_protocol = { messageId: 2, zone: zone.dropZone, counts_after: [2, 2, 3], save: ['Saving changes…', 'All changes saved'] };
  });

  test('capacity: refusal carries the exact styled frame size; one retry installs', async () => {
    const { s, client } = await session();
    const req = s.wire.encodeRequest2(s.request({ type: 'named', messageId: 2, bytes: s.messages.encodeDragDrop(2, 1) }));
    const small = client.dispatch(req, { publicCap: 56, heldCap: 0 });
    assert.equal(small.class, 'refused');
    const reason = s.wire.decodeRejectX(small.publicBytes).reason;
    assert.equal(reason.kind, 'capacity');
    const ok = client.dispatch(req, { publicCap: reason.needPublic, heldCap: reason.needHeld });
    assert.equal(ok.class, 'installed');
    assert.equal(ok.publicBytes.length, reason.needPublic);
    assert.equal(ok.heldBytes.length, reason.needHeld);
    assert.ok(s.wire.decodeRawFrame(ok.publicBytes));
    RESULTS.capacity = { needPublic: reason.needPublic, needHeld: reason.needHeld, retried_exact: true };
  });
});

describe('B. headless Chromium', () => {
  const require = createRequire(join(PW_FROM, 'package.json'));
  const { chromium } = require('playwright-core');
  const TYPES = { '.html': 'text/html', '.css': 'text/css', '.mjs': 'text/javascript', '.js': 'text/javascript', '.wasm': 'application/wasm' };
  let browser;
  before(async () => { browser = await chromium.launch({ executablePath: CHROME, args: ['--no-sandbox'] }); });
  after(async () => { await browser?.close(); });

  async function open(viewport) {
    const ctx = await browser.newContext({ viewport, deviceScaleFactor: 1, hasTouch: viewport.width < 600 });
    await ctx.route('http://lakeport.test/**', route => {
      const p = new URL(route.request().url()).pathname.replace(/^\//, '') || 'index.html';
      const f = join(DIST, p);
      if (!existsSync(f)) return route.fulfill({ status: 404, body: 'not found' });
      return route.fulfill({ status: 200, body: readFileSync(f), contentType: TYPES[extname(f)] ?? 'application/octet-stream' });
    });
    const page = await ctx.newPage();
    const errors = [];
    page.on('pageerror', e => errors.push(String(e)));
    // A static host has no dev-server HMR stream; boot.mjs probes /__lakeport_hmr over http and closes it
    // silently on 404. Only that exact probe is exempt; every other console error still fails the test.
    page.on('console', m => { if (m.type() === 'error' && !/\/__lakeport_hmr$/.test(m.location()?.url ?? '')) errors.push(m.text()); });
    await page.goto('http://lakeport.test/index.html');
    await page.waitForSelector('.column[data-column="todo"] [draggable="true"]', { timeout: 20000 });
    return { ctx, page, errors };
  }
  const counts = page => page.$$eval('.column .count', els => els.map(e => Number(e.textContent)));

  test('boot: compiled bundle running, status hidden, no console errors', async () => {
    const { ctx, page, errors } = await open({ width: 1440, height: 900 });
    const st = await page.evaluate(() => ({ terminal: globalThis.__LAKEPORT__?.terminal, status: document.getElementById('lakeport-status').hidden,
      title: document.title, h1: document.querySelector('h1')?.textContent }));
    assert.deepEqual(st, { terminal: null, status: true, title: 'Workspace Board', h1: 'Workspace Board' });
    assert.deepEqual(errors, []);
    await ctx.close();
  });

  test('typing character by character keeps the same <input>/<textarea> and focus', async () => {
    const { ctx, page, errors } = await open({ width: 1440, height: 900 });
    const results = {};
    async function typeInto(selector, text, key) {
      const el = page.locator(selector).first();
      await el.click();
      await page.keyboard.press('End');
      const handle = await el.elementHandle();
      await page.keyboard.type(text, { delay: 12 });
      results[key] = await page.evaluate(([h]) => ({ same: h.isConnected && document.activeElement === h, value: h.value, tag: h.tagName }), [handle]);
      assert.equal(results[key].same, true, `${key}: element replaced or blurred`);
    }
    await typeInto('input[aria-label="New task title"]', 'Prepare customer demo', 'newTitle');
    assert.equal(results.newTitle.value, 'Prepare customer demo');
    await page.keyboard.press('Enter');                                  // data-submit -> data-action="add-task"
    await page.waitForFunction(() => [...document.querySelectorAll('.column h3')].some(h => h.textContent === 'Prepare customer demo'));
    assert.equal(await page.inputValue('input[aria-label="New task title"]'), '');
    await typeInto('input[aria-label="Search tasks"]', 'dentist', 'search');
    assert.deepEqual(await counts(page), [1, 0, 0]);
    await page.fill('input[aria-label="Search tasks"]', '');
    await page.locator('.column[data-column="doing"] button', { hasText: 'Details' }).first().click();
    await page.waitForSelector('aside:has(input[aria-label="Task title"])');
    await typeInto('input[aria-label="Task title"]', ' (mobile)', 'taskTitle');
    await typeInto('textarea[aria-label="Task notes"]', ', and tablets', 'taskNotes');
    assert.equal(results.taskNotes.tag, 'TEXTAREA');
    assert.ok(results.taskTitle.value.endsWith(' (mobile)') && results.taskNotes.value.endsWith(', and tablets'));
    await page.waitForFunction(() => document.querySelector('.save-pill')?.textContent === 'All changes saved');
    assert.deepEqual(errors, []);
    RESULTS.typing = results;
    await ctx.close();
  });

  test('real drag and drop: card #1 To Do -> Done dispatches named 2, counts update, save completes', async () => {
    const { ctx, page, errors } = await open({ width: 1440, height: 900 });
    await page.evaluate(() => {
      const s = globalThis.__LAKEPORT__;
      const orig = s.drop.bind(s);
      globalThis.__drops = [];
      s.drop = (p, z) => {
        globalThis.__drops.push([p, z]);
        const r = orig(p, z);
        globalThis.__pillAfterDrop = document.querySelector('.save-pill').textContent;   // same commit, synchronous
        return r;
      };
    });
    assert.deepEqual(await counts(page), [3, 2, 2]);
    const card = page.locator('.column[data-column="todo"] [draggable="true"]').first();
    assert.equal(await card.locator('h3').textContent(), 'Finalize Q4 product roadmap');
    const done = page.locator('.column[data-column="done"]');
    // drag-over screenshot: start an HTML5 drag with real mouse input and hover the Done column
    const cb = await card.boundingBox();
    const db = await done.boundingBox();
    await page.mouse.move(cb.x + 40, cb.y + 20);
    await page.mouse.down();
    await page.mouse.move(cb.x + 60, cb.y + 40, { steps: 4 });
    await page.mouse.move(db.x + db.width / 2, db.y + db.height / 2, { steps: 12 });
    await page.waitForSelector('.column[data-column="done"][data-drag-over]');
    await page.screenshot({ path: join(EVIDENCE, 'drag-over-1440x900.png'), animations: 'disabled' });
    await page.mouse.up();
    await page.waitForFunction(() => globalThis.__drops.length === 1);
    const drops = await page.evaluate(() => globalThis.__drops);
    const zone = await page.evaluate(() => { const s = globalThis.__LAKEPORT__;
      return [...s.mirror.nodes.values()].find(n => n.props?.dropZone != null && n.props.presentation.attrs.some(([k,v])=>k==='column' && v==='done')).props.dropZone; });
    assert.deepEqual(drops, [[1, zone]]);
    assert.deepEqual(await counts(page), [2, 2, 3]);
    assert.equal(await page.locator('.column[data-column="done"] [draggable="true"] h3').last().textContent(), 'Finalize Q4 product roadmap');
    assert.equal(await page.evaluate(() => globalThis.__pillAfterDrop), 'Saving changes…');
    await page.waitForFunction(() => document.querySelector('.save-pill')?.textContent === 'All changes saved');
    const stats = await page.evaluate(() => ({ ...globalThis.__LAKEPORT__.stats }));
    assert.equal(stats.drops, 1);
    assert.equal(await page.locator('[data-drag-over], [data-dragging]').count(), 0);
    assert.deepEqual(errors, []);
    RESULTS.browser_drag_drop = { drops, counts_after: [2, 2, 3], pill: ['Saving changes…', 'All changes saved'], stats };
    await ctx.close();
  });

  test('touch fallback: long-press + pointer move drops a card on another column', async () => {
    const { ctx, page, errors } = await open({ width: 390, height: 844 });
    const card = page.locator('.column[data-column="doing"] [draggable="true"]').first();
    await card.scrollIntoViewIfNeeded();
    const cb = await card.boundingBox();
    const tb = await page.locator('.column[data-column="todo"]').boundingBox();
    const ok = await page.evaluate(async ([c, t]) => {
      const el = document.elementFromPoint(c.x + 20, c.y + 12);
      const ev = (type, x, y) => new PointerEvent(type, { bubbles: true, cancelable: true, pointerId: 7, pointerType: 'touch', isPrimary: true, clientX: x, clientY: y });
      el.dispatchEvent(ev('pointerdown', c.x + 20, c.y + 12));
      await new Promise(r => setTimeout(r, 350));
      const ty = t.y + t.height - 24;                       // visible bottom strip of the To Do column
      for (let i = 1; i <= 8; i++) window.dispatchEvent(ev('pointermove', c.x + 20, c.y + 12 + (ty - c.y - 12) * i / 8));
      const over = document.querySelector('.column[data-drag-over]')?.getAttribute('data-column');
      window.dispatchEvent(ev('pointerup', c.x + 20, ty));
      return over;
    }, [cb, tb]);
    assert.equal(ok, 'todo');
    await page.waitForFunction(() => [...document.querySelectorAll('.column .count')].map(e => e.textContent).join() === '4,1,2');
    assert.deepEqual(errors, []);
    await ctx.close();
  });

  test('details drawer: slide-over on desktop, bottom sheet on mobile; Escape closes it', async () => {
    for (const vp of [{ width: 1440, height: 900 }, { width: 390, height: 844 }]) {
      const { ctx, page, errors } = await open(vp);
      await page.locator('.column[data-column="todo"] button', { hasText: 'Details' }).first().click();
      await page.waitForSelector('aside:has(input[aria-label="Task title"])');
      await page.waitForTimeout(250);
      const box = await page.locator('aside:has(input[aria-label="Task title"])').boundingBox();
      if (vp.width > 600) assert.ok(box.x + box.width >= vp.width - 1 && box.width <= 441 && box.height >= vp.height - 1, JSON.stringify(box));
      else assert.ok(Math.abs(box.width - vp.width) <= 1 && Math.abs(box.y + box.height - vp.height) <= 1 && box.height < vp.height, JSON.stringify(box));
      assert.equal(await page.locator('[data-selected] h3').first().textContent(), 'Finalize Q4 product roadmap');
      assert.equal(await page.inputValue('input[aria-label="Task title"]'), 'Finalize Q4 product roadmap');
      await page.screenshot({ path: join(EVIDENCE, `details-drawer-${vp.width}x${vp.height}.png`), animations: 'disabled' });
      await page.keyboard.press('Escape');                                 // data-hotkey on the backdrop button
      await page.waitForSelector('aside:has(input[aria-label="Task title"])', { state: 'detached' });
      assert.equal(await page.locator('[data-selected]').count(), 0);
      assert.deepEqual(errors, []);
      await ctx.close();
    }
  });

  test('responsive: 3 side-by-side columns at 1440x900, one stacked column at 390x844, no overflow', async () => {
    const out = {};
    for (const [name, vp] of [['desktop', { width: 1440, height: 900 }], ['mobile', { width: 390, height: 844 }]]) {
      const { ctx, page, errors } = await open(vp);
      const m = await page.evaluate(() => {
        const board = document.querySelector('.board');
        const cols = [...document.querySelectorAll('.column')].map(c => c.getBoundingClientRect());
        return { tracks: getComputedStyle(board).gridTemplateColumns.split(' ').filter(Boolean).length,
          template: getComputedStyle(board).gridTemplateColumns, tops: cols.map(r => Math.round(r.top)), bottoms: cols.map(r => Math.round(r.bottom)),
          lefts: cols.map(r => Math.round(r.left)), scrollWidth: document.documentElement.scrollWidth, innerWidth,
          widest: Math.max(...[...document.querySelectorAll('body *')].map(e => e.getBoundingClientRect().right)) };
      });
      out[name] = m;
      if (name === 'desktop') {
        assert.equal(m.tracks, 3);
        assert.equal(new Set(m.tops).size, 1, 'columns share one row');
        assert.ok(m.lefts[0] < m.lefts[1] && m.lefts[1] < m.lefts[2]);
      } else {
        assert.equal(m.tracks, 1);
        assert.ok(m.tops[1] >= m.bottoms[0] && m.tops[2] >= m.bottoms[1], 'columns stack vertically');
        assert.equal(new Set(m.lefts).size, 1);
      }
      assert.ok(m.scrollWidth <= m.innerWidth, `${name}: horizontal overflow ${m.scrollWidth} > ${m.innerWidth}`);
      assert.ok(m.widest <= m.innerWidth + 0.5, `${name}: element extends to ${m.widest}`);
      await page.screenshot({ path: join(EVIDENCE, `${name}-${vp.width}x${vp.height}.png`), fullPage: name === 'mobile', animations: 'disabled' });
      assert.deepEqual(errors, []);
      await ctx.close();
    }
    RESULTS.responsive = out;
  });
});
