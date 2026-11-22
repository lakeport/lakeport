/**
 * Deterministic seeded edit mutators for benchmark classes:
 * - edit_css: stylesheet color/token edit (guaranteed distinct from prior color)
 * - edit_view_lp: view.lp markup/text edit
 * - edit_lean_logic_proof: Lean domain logic + accompanying theorem proof edit
 * - edit_target_specific: target config / lakefile.toml edit (target restart vs live HMR)
 * - edit_failure_retains_gen: invalid syntax/proof edit (must retain old checked generation)
 * - edit_slow_proof_retains_gen: genuine bounded kernel-checked Lean elaboration/reduction
 *   proof (plus mock fixture delay marker) so old generation remains responsive during check
 * - composition_defer_supersede: paired candidate A + B edits during synthetic CDP IME composition
 */

import {
  closeSync,
  existsSync,
  fsyncSync,
  openSync,
  readFileSync,
  renameSync,
  unlinkSync,
  writeSync,
} from 'node:fs';
import { basename, dirname, join } from 'node:path';
import { nodeMonotonicMs } from './cdp.mjs';

export function mulberry32(seed) {
  let a = seed >>> 0;
  return function next() {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function fnv1a32(str) {
  let h = 0x811c9dc5;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

export function mixSeed(seed, editClass, sampleIndex) {
  const s = (Number(seed) || 0) >>> 0;
  const c = fnv1a32(String(editClass || ''));
  const i = Math.imul((Number(sampleIndex) + 1) >>> 0, 2654435761) >>> 0;
  return (s ^ c ^ i) >>> 0;
}

/**
 * Atomically writes file content via hidden sibling temp file + fsync + renameSync
 * so watchers never observe a truncated/partial write and `save` strictly precedes
 * watcher detection (`detect -> analyze -> check -> ...`) in causal wall-clock order.
 */
export function writeFileSyncDurable(filePath, content) {
  const tStart = nodeMonotonicMs();
  const tmpPath = join(
    dirname(filePath),
    `.${basename(filePath)}.lp-bench-tmp-${process.pid}-${Math.random().toString(36).slice(2, 8)}`
  );
  const fd = openSync(tmpPath, 'w');
  try {
    writeSync(fd, content, 0, 'utf8');
    fsyncSync(fd);
  } catch (err) {
    try { closeSync(fd); } catch {}
    try { unlinkSync(tmpPath); } catch {}
    throw err;
  }
  closeSync(fd);
  renameSync(tmpPath, filePath);
  const tEnd = nodeMonotonicMs();
  return {
    startMs: tStart,
    endMs: tEnd,
    durationMs: Math.max(0, tEnd - tStart),
    bytesWritten: Buffer.byteLength(content, 'utf8'),
  };
}

function parseProjectConfigHints(projectDir) {
  const hints = { css: null, entry: null, srcDir: 'src' };
  const tomlPath = join(projectDir, 'lakefile.toml');
  if (existsSync(tomlPath)) {
    const raw = readFileSync(tomlPath, 'utf8');
    const srcM = raw.match(/^\s*srcDir\s*=\s*"([^"]+)"/m);
    if (srcM) hints.srcDir = srcM[1];
    const lakeportSec = raw.match(/\[lakeport\]([\s\S]*?)(?:\n\[|$)/);
    if (lakeportSec) {
      const cssM = lakeportSec[1].match(/^\s*css\s*=\s*"([^"]+)"/m);
      const entryM = lakeportSec[1].match(/^\s*entry\s*=\s*"([^"]+)"/m);
      if (cssM) hints.css = cssM[1];
      if (entryM) hints.entry = entryM[1];
    }
  }
  const jsonPath = join(projectDir, 'lakeport.json');
  if (existsSync(jsonPath)) {
    try {
      const cfg = JSON.parse(readFileSync(jsonPath, 'utf8'));
      if (typeof cfg?.css?.entry === 'string' && cfg.css.entry) {
        hints.css = cfg.css.entry;
      }
    } catch {}
  }
  return hints;
}

export function discoverEditableFiles(projectDir) {
  const hints = parseProjectConfigHints(projectDir);
  const pick = (candidates) =>
    candidates
      .filter(Boolean)
      .map((r) => join(projectDir, r))
      .find((p) => existsSync(p)) || null;

  const entryLp = hints.entry
    ? hints.entry.endsWith('.lp')
      ? hints.entry
      : join(hints.srcDir, `${hints.entry.replace(/\./g, '/')}.lp`)
    : null;

  return {
    cssFile: pick([hints.css, 'app.css', 'src/app.css', 'styles/app.css']),
    lpFile: pick([entryLp, join(hints.srcDir, 'App.lp'), 'src/App.lp', 'App.lp']),
    leanLogicFile: pick([
      join(hints.srcDir, 'Domain/BenchState.lean'),
      join(hints.srcDir, 'Logic.lean'),
      'src/Domain/BenchState.lean',
      'src/Logic.lean',
      'src/Domain/Board.lean',
      'src/Domain/Chat.lean',
      'src/Routes.lean',
    ]),
    targetConfigFile: pick(['lakefile.toml', 'lakeport.json']),
  };
}

function extractCurrentCssRgb(cssText) {
  const blockM = cssText.match(/\/\* LP_BENCH_CSS_START \*\/([\s\S]*?)\/\* LP_BENCH_CSS_END \*\//);
  const hay = blockM ? blockM[1] : cssText;
  const rgbM = hay.match(/background-color:\s*(rgb\(\d+,\s*\d+,\s*\d+\))/);
  return rgbM ? rgbM[1].replace(/\s+/g, ' ') : null;
}

function deterministicRgb(rng, sampleIndex, avoidRgb = null) {
  for (let attempt = 0; attempt < 32; attempt++) {
    const r = 20 + ((Math.floor(rng() * 180) + (sampleIndex + attempt) * 19) % 210);
    const g = 30 + ((Math.floor(rng() * 170) + (sampleIndex + attempt) * 31) % 200);
    const b = 40 + ((Math.floor(rng() * 160) + (sampleIndex + attempt) * 47) % 190);
    const candidate = `rgb(${r}, ${g}, ${b})`;
    if (candidate !== avoidRgb) return candidate;
  }
  // Fallback guaranteed different from avoidRgb
  return avoidRgb === 'rgb(37, 73, 109)' ? 'rgb(109, 73, 37)' : 'rgb(37, 73, 109)';
}

function extractCurrentStepDelta(leanText) {
  const m = leanText.match(/def\s+benchStepDelta\s*:\s*Nat\s*:=\s*(\d+)/);
  return m ? Number(m[1]) : null;
}

function deterministicStepDelta(rng, sampleIndex, avoidDelta = null) {
  let candidate = 1 + ((sampleIndex + Math.floor(rng() * 8)) % 9);
  if (candidate === avoidDelta) {
    candidate = (candidate % 9) + 1;
  }
  return candidate;
}

/**
 * Computes the exact Lean `Nat` fold used by `edit_slow_proof_retains_gen` so
 * the generated `theorem benchSlowProof_check : ... := rfl` is mathematically
 * true and verified by Lean's kernel without sorry or axioms.
 */
export function computeSlowProofExpected(steps, seedVal) {
  let acc = seedVal >>> 0;
  for (let n = steps - 1; n >= 0; n--) {
    acc = (acc * 31 + n + 7) % 997;
  }
  return acc;
}

function assertMutated(editClass, original, next, label = 'nextContent') {
  if (next === original) {
    throw new Error(`Edit mutator for '${editClass}' produced no change (${label} === originalContent)`);
  }
}

export function createEditPlan({ projectDir, editClass, sampleIndex, seed }) {
  const files = discoverEditableFiles(projectDir);
  const rng = mulberry32(mixSeed(seed, editClass, sampleIndex));
  const clsTag = String(editClass).replace(/[^a-z0-9]/gi, '').slice(0, 6);
  const token = `s${seed}-${clsTag}-i${sampleIndex}-${Math.floor(rng() * 1e6).toString(36)}`;

  if (editClass === 'edit_css') {
    if (!files.cssFile) throw new Error(`No editable CSS file found in ${projectDir}`);
    const original = readFileSync(files.cssFile, 'utf8');
    const prevRgb = extractCurrentCssRgb(original);
    const rgb = deterministicRgb(rng, sampleIndex, prevRgb);
    const markerRe = /\/\* LP_BENCH_CSS_START \*\/[\s\S]*?\/\* LP_BENCH_CSS_END \*\//;
    const block =
      `/* LP_BENCH_CSS_START */\n` +
      `:root { --lp-bench-accent: ${rgb}; --lp-bench-token: "${token}"; }\n` +
      `[data-bench-style-probe] { background-color: ${rgb} !important; }\n` +
      `/* LP_BENCH_CSS_END */`;
    const nextContent = markerRe.test(original)
      ? original.replace(markerRe, block)
      : `${original.trimEnd()}\n\n${block}\n`;
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      targetFile: files.cssFile,
      originalContent: original,
      nextContent,
      expectedKind: 'css',
      expectedCssColor: rgb,
      previousCssColor: prevRgb,
      expectedReloadClass: 'live_hmr_css',
    };
  }

  if (editClass === 'edit_view_lp') {
    if (!files.lpFile) throw new Error(`No editable .lp file found in ${projectDir}`);
    const original = readFileSync(files.lpFile, 'utf8');
    const markerRe = /LP_BENCH_VIEW_MARKER:[A-Za-z0-9_-]+/;
    let nextContent;
    if (markerRe.test(original)) {
      nextContent = original.replace(markerRe, `LP_BENCH_VIEW_MARKER:${token}`);
    } else {
      throw new Error(
        `Editable view.lp file (${files.lpFile}) must contain LP_BENCH_VIEW_MARKER:<tag> for deterministic view edits`
      );
    }
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      targetFile: files.lpFile,
      originalContent: original,
      nextContent,
      expectedKind: 'wasm',
      expectedViewText: `LP_BENCH_VIEW_MARKER:${token}`,
      expectedReloadClass: 'live_hmr_wasm',
    };
  }

  if (editClass === 'edit_lean_logic_proof') {
    if (!files.leanLogicFile) throw new Error(`No editable Lean logic+proof file found in ${projectDir}`);
    const original = readFileSync(files.leanLogicFile, 'utf8');
    const prevDelta = extractCurrentStepDelta(original);
    const stepDelta = deterministicStepDelta(rng, sampleIndex, prevDelta);
    const markerRe = /-- LP_BENCH_LOGIC_START[\s\S]*?-- LP_BENCH_LOGIC_END/;
    if (!markerRe.test(original)) {
      throw new Error(
        `Editable Lean logic file (${files.leanLogicFile}) must contain -- LP_BENCH_LOGIC_START ... -- LP_BENCH_LOGIC_END block`
      );
    }
    const block =
      `-- LP_BENCH_LOGIC_START\n` +
      `def benchStepDelta : Nat := ${stepDelta}\n` +
      `def benchLogicTag : String := "${token}"\n` +
      `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide\n` +
      `-- LP_BENCH_LOGIC_END`;
    const nextContent = original.replace(markerRe, block);
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      stepDelta,
      previousStepDelta: prevDelta,
      targetFile: files.leanLogicFile,
      originalContent: original,
      nextContent,
      expectedKind: 'wasm',
      expectedLogicTag: token,
      expectedStepDelta: stepDelta,
      expectedReloadClass: 'live_hmr_wasm',
    };
  }

  if (editClass === 'edit_target_specific') {
    if (!files.targetConfigFile) throw new Error(`No target config file found in ${projectDir}`);
    const original = readFileSync(files.targetConfigFile, 'utf8');
    const markerRe = /# LP_BENCH_TARGET_START[\s\S]*?# LP_BENCH_TARGET_END/;
    const block =
      `# LP_BENCH_TARGET_START\n` +
      `# target-specific-rev = "${token}"\n` +
      `# LP_BENCH_TARGET_END`;
    let nextContent = markerRe.test(original)
      ? original.replace(markerRe, block)
      : `${original.trimEnd()}\n\n${block}\n`;
    // Also update real [lakeport.web] title if a marker-tagged title exists so real
    // lakeport build/dev sees an actual web target metadata change, not just a comment.
    let expectedPageTitle = null;
    const titleRe = /(title\s*=\s*"([^"]*LP_BENCH_TARGET_TITLE:))[A-Za-z0-9_-]+(")/;
    if (titleRe.test(nextContent)) {
      nextContent = nextContent.replace(titleRe, (_, p1, prefix, p3) => {
        expectedPageTitle = `${prefix}${token}`;
        return `${p1}${token}${p3}`;
      });
    }
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      targetFile: files.targetConfigFile,
      originalContent: original,
      nextContent,
      expectedKind: 'target_config',
      expectedTargetToken: token,
      expectedPageTitle,
      expectedReloadClass: 'target_restart_full_reload',
    };
  }

  if (editClass === 'edit_failure_retains_gen') {
    if (!files.leanLogicFile) throw new Error(`No editable Lean logic file found in ${projectDir}`);
    const original = readFileSync(files.leanLogicFile, 'utf8');
    const markerRe = /-- LP_BENCH_LOGIC_START[\s\S]*?-- LP_BENCH_LOGIC_END/;
    if (!markerRe.test(original)) {
      throw new Error(`Editable Lean logic file (${files.leanLogicFile}) missing LP_BENCH_LOGIC block`);
    }
    const block =
      `-- LP_BENCH_LOGIC_START\n` +
      `def benchStepDelta : Nat := 0\n` +
      `def benchLogicTag : String := "BROKEN-${token}"\n` +
      `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide -- INTENTIONAL_BENCH_FAILURE\n` +
      `-- LP_BENCH_LOGIC_END`;
    const nextContent = original.replace(markerRe, block);
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      targetFile: files.leanLogicFile,
      originalContent: original,
      nextContent,
      expectedKind: 'failure',
      expectedReloadClass: 'retained_old_generation',
    };
  }

  if (editClass === 'edit_slow_proof_retains_gen') {
    if (!files.leanLogicFile) throw new Error(`No editable Lean logic file found in ${projectDir}`);
    const original = readFileSync(files.leanLogicFile, 'utf8');
    const markerRe = /-- LP_BENCH_LOGIC_START[\s\S]*?-- LP_BENCH_LOGIC_END/;
    if (!markerRe.test(original)) {
      throw new Error(`Editable Lean logic file (${files.leanLogicFile}) missing LP_BENCH_LOGIC block`);
    }
    const prevDelta = extractCurrentStepDelta(original);
    const stepDelta = deterministicStepDelta(rng, sampleIndex, prevDelta);
    const slowSteps = 180;
    const slowSeed = 17 + ((sampleIndex * 13 + Math.floor(rng() * 500)) % 900);
    const slowExpected = computeSlowProofExpected(slowSteps, slowSeed);
    const block =
      `-- LP_BENCH_LOGIC_START\n` +
      `-- LP_BENCH_SLOW_PROOF_MS:350\n` +
      `def benchStepDelta : Nat := ${stepDelta}\n` +
      `def benchLogicTag : String := "SLOW-${token}"\n` +
      `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide\n` +
      `def benchSlowProofAcc : Nat → Nat → Nat\n` +
      `  | 0, acc => acc\n` +
      `  | n + 1, acc => benchSlowProofAcc n ((acc * 31 + n + 7) % 997)\n` +
      `theorem benchSlowProof_check : benchSlowProofAcc ${slowSteps} ${slowSeed} = ${slowExpected} := rfl\n` +
      `-- LP_BENCH_LOGIC_END`;
    const nextContent = original.replace(markerRe, block);
    assertMutated(editClass, original, nextContent);
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      stepDelta,
      slowProofSteps: slowSteps,
      slowProofSeed: slowSeed,
      slowProofExpected: slowExpected,
      targetFile: files.leanLogicFile,
      originalContent: original,
      nextContent,
      expectedKind: 'slow_proof',
      expectedLogicTag: `SLOW-${token}`,
      expectedReloadClass: 'live_hmr_wasm',
    };
  }

  if (editClass === 'composition_defer_supersede') {
    if (!files.lpFile) throw new Error(`No editable .lp file found in ${projectDir}`);
    const original = readFileSync(files.lpFile, 'utf8');
    const markerRe = /LP_BENCH_VIEW_MARKER:[A-Za-z0-9_-]+/;
    if (!markerRe.test(original)) {
      throw new Error(`Editable .lp file (${files.lpFile}) missing LP_BENCH_VIEW_MARKER`);
    }
    const tokenA = `${token}-candA`;
    const tokenB = `${token}-candB`;
    const nextContentA = original.replace(markerRe, `LP_BENCH_VIEW_MARKER:${tokenA}`);
    const nextContentB = original.replace(markerRe, `LP_BENCH_VIEW_MARKER:${tokenB}`);
    assertMutated(editClass, original, nextContentA, 'nextContentA');
    assertMutated(editClass, original, nextContentB, 'nextContentB');
    assertMutated(editClass, nextContentA, nextContentB, 'nextContentB vs nextContentA');
    return {
      editClass,
      sampleIndex,
      seed,
      tokenA,
      tokenB,
      targetFile: files.lpFile,
      originalContent: original,
      nextContentA,
      nextContentB,
      expectedViewTextA: `LP_BENCH_VIEW_MARKER:${tokenA}`,
      expectedViewTextB: `LP_BENCH_VIEW_MARKER:${tokenB}`,
      expectedReloadClass: 'live_hmr_wasm',
    };
  }

  throw new Error(`Unsupported edit class: ${editClass}`);
}
