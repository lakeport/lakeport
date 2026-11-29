import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, realpathSync, rmSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve, dirname, basename } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { spawnSync } from 'node:child_process';
import { loadPage, createEvent } from '../web-runtime/ssg-prerender.mjs';
import { mount } from '../web-runtime/boot.mjs';

const CLI = process.env.LAKEPORT_CLI || fileURLToPath(new URL('../bin/lakeport', import.meta.url));

function diskTempRoot(raw) {
  const requested = resolve(raw);
  let existing = requested;
  const tail = [];
  while (!existsSync(existing)) {
    const parent = dirname(existing);
    assert.notEqual(parent, existing, 'temporary parent must exist');
    tail.unshift(basename(existing));
    existing = parent;
  }
  const canonical = resolve(realpathSync(existing), ...tail);
  assert(!canonical.startsWith('/dev/shm'), 'fixtures require disk-backed storage');
  mkdirSync(canonical, { recursive: true });
  return canonical;
}

function runCli(args, expectOk = true) {
  for (let attempt = 0; attempt < 30; attempt++) {
    const r = spawnSync(CLI, args, { encoding: 'utf8', env: process.env });
    const stderr = r.stderr || '';
    const lockBusy = stderr.includes('compile locks busy') ||
      /em\+\+ link failed:\s*\nlakeport build: FAILED in link/.test(stderr);
    if (r.status !== 0 && expectOk && lockBusy) {
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 15000);
      continue;
    }
    if ((r.status === 0) !== expectOk) {
      throw new Error(`lakeport ${args.join(' ')} exited ${r.status} (expected ${expectOk ? '0' : 'non-zero'}):\nSTDOUT:\n${r.stdout}\nSTDERR:\n${r.stderr}`);
    }
    return r;
  }
  throw new Error(`lakeport ${args.join(' ')} timed out waiting for compile locks`);
}

function writeFixtureApp(appDir, { profileLine = '', cmdCount = 5 } = {}) {
  mkdirSync(join(appDir, 'src'), { recursive: true });
  writeFileSync(join(appDir, 'lakefile.toml'), `name = "cmd-limits-fixture"
version = "0.1.0"

[[lean_lib]]
name = "CmdLimits"
srcDir = "src"

[lakeport]
entry = "App"
app = "App.app"
css = "src/app.css"

[lakeport.web]
title = "Command Limits Fixture"
`);
  writeFileSync(join(appDir, 'src/app.css'), `.btn { padding: 8px; }\n`);
  writeFileSync(join(appDir, 'src/App.lean'), `import LakeportStyle.App
import LakeportEffects.Codec

namespace App
open LakeportStyle LakeportEffects

structure State where
  clicks : Nat := 0
  deriving Repr, DecidableEq

inductive Event where
  | fireBatch
  deriving Repr, DecidableEq

def app : StyledApp State Unit Event Unit Lakeport.Signals.Term where
  initial := fun _ => {}
  view := fun s =>
    el .div {} [
      child (button {} s!"Fire ({s.clicks})" .fireBatch)
    ]
  handleEvent := fun s ev _ =>
    match ev with
    | .fireBatch =>
      let cmds := (List.range ${cmdCount}).map fun i =>
        (EffectReq.kvSet (i + 1) s!"k{i}" s!"v{i}").toTerm
      some ({ s with clicks := s.clicks + 1 }, cmds)
  edit := fun _ _ _ => none
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .ok ()
  commandImage := fun _ term => effectCommandImage term
  appCommit := fun s => s.clicks
  descriptor := "Command limits real-Wasm fixture"
${profileLine}
end App
`);
}

test('real compiled Wasm app emitting 5 commands in one step succeeds under defaultProfile and refuses with named-field diagnostic under legacy 4-command profile', async () => {
  assert.ok(existsSync(CLI), `CLI binary not found at ${CLI}`);
  const tempRoot = diskTempRoot(process.env.TMPDIR ?? join(homedir(), '.cache/lakeport/tasks/agent-dx-caps-hints-20261129/tmp'));
  const work = mkdtempSync(join(tempRoot, 'cmd-limits-wasm-'));
  try {
    // 1. Default profile (64 commands / 131072 bytes): 5 commands in one step must succeed.
    const defaultApp = join(work, 'default-five');
    writeFixtureApp(defaultApp, { cmdCount: 5 });
    runCli(['check', defaultApp]);
    runCli(['build', 'web', defaultApp]);

    const dist = join(defaultApp, 'dist/web');
    const doc = loadPage(readFileSync(join(dist, 'index.html'), 'utf8'));
    const factory = (await import(pathToFileURL(join(dist, 'wasm/app_lp2.js')).href)).default;
    const session = await mount({ document: doc, wasmFactory: factory, hmr: false });
    try {
      assert.ok(session, 'default-five session failed to mount');
      const main = doc.getElementById('lakeport-root');
      const btn = main.querySelectorAll('button').find(b => b.textContent.includes('Fire (0)'));
      assert.ok(btn, 'Fire button missing');
      btn.dispatchEvent(createEvent('click'));
      const deadline = Date.now() + 3000;
      while (!main.textContent.includes('Fire (1)') && !session.terminal && Date.now() < deadline) {
        await new Promise(r => setTimeout(r, 10));
      }
      assert.equal(session.terminal, null, `unexpected terminal: ${JSON.stringify(session.terminal)}`);
      assert.equal(session.lastRefusal, null, `unexpected refusal: ${JSON.stringify(session.lastRefusal)}`);
      assert.ok(main.textContent.includes('Fire (1)'), `expected Fire (1), got: ${main.textContent}`);
      assert.equal(session.stats.commands, 5, 'expected all 5 commands released through real Wasm runtime');
    } finally {
      session.dispose('test');
    }

    // 2. Legacy 4-command profile: edit App.lean in-place to reuse cached SDK objects,
    //    rebuild real Wasm, and verify 5 commands refuse with the named-field diagnostic.
    writeFixtureApp(defaultApp, { cmdCount: 5, profileLine: '  profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩\n' });
    runCli(['build', 'web', defaultApp]);

    const legacyDist = join(defaultApp, 'dist/web');
    const legacyDoc = loadPage(readFileSync(join(legacyDist, 'index.html'), 'utf8'));
    const legacyFactory = (await import(`${pathToFileURL(join(legacyDist, 'wasm/app_lp2.js')).href}?v=legacy`)).default;
    const logged = [];
    const origErr = console.error;
    console.error = (...args) => logged.push(args.join(' '));
    const legacySession = await mount({ document: legacyDoc, wasmFactory: legacyFactory, hmr: false });
    try {
      assert.ok(legacySession, 'legacy-four session failed to mount');
      const main = legacyDoc.getElementById('lakeport-root');
      const btn = main.querySelectorAll('button').find(b => b.textContent.includes('Fire (0)'));
      assert.ok(btn, 'legacy Fire button missing');
      btn.dispatchEvent(createEvent('click'));
      const deadline = Date.now() + 3000;
      while (!legacySession.lastRefusal && !legacySession.terminal && Date.now() < deadline) {
        await new Promise(r => setTimeout(r, 10));
      }
      assert.equal(legacySession.terminal, null);
      assert.equal(legacySession.lastRefusal?.reason?.kind, 'commandTooMany');
      assert.match(legacySession.lastRefusal.text, /StyledApp\.profile\.input\.maxCount/);
      assert.match(legacySession.lastRefusal.text, /lakeport docs command-limits/);
      assert.ok(logged.some(m => m.includes('StyledApp.profile.input.maxCount') && m.includes('lakeport docs command-limits')),
        `expected console.error refusal message, got: ${JSON.stringify(logged)}`);
    } finally {
      console.error = origErr;
      legacySession.dispose('test');
    }
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
});
