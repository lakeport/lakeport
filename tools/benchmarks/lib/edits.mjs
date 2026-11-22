/**
 * Deterministic seeded edit mutators for benchmark classes:
 * - edit_css: stylesheet color/token edit
 * - edit_view_lp: view.lp markup/text edit
 * - edit_lean_logic_proof: Lean domain logic + accompanying theorem proof edit
 * - edit_target_specific: target config / lakefile.toml edit (target restart vs live HMR)
 * - edit_failure_retains_gen: invalid syntax/proof edit (must retain old checked generation)
 * - edit_slow_proof_retains_gen: intentionally delayed proof check (must keep old generation responsive)
 * - composition_defer_supersede: paired candidate A + B edits during IME composition
 */

import { existsSync, openSync, writeSync, fsyncSync, closeSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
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

/**
 * Atomically writes file content with explicit fsync so the `save` phase reflects
 * durable write completion on disk before watcher detection begins.
 */
export function writeFileSyncDurable(filePath, content) {
  const tStart = nodeMonotonicMs();
  const fd = openSync(filePath, 'w');
  try {
    writeSync(fd, content, 0, 'utf8');
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
  const tEnd = nodeMonotonicMs();
  return {
    startMs: tStart,
    endMs: tEnd,
    durationMs: Math.max(0, tEnd - tStart),
    bytesWritten: Buffer.byteLength(content, 'utf8'),
  };
}

export function discoverEditableFiles(projectDir) {
  const pick = (candidates) => candidates.map((r) => join(projectDir, r)).find((p) => existsSync(p)) || null;
  return {
    cssFile: pick(['app.css', 'src/app.css', 'styles/app.css']),
    lpFile: pick(['src/App.lp', 'App.lp']),
    leanLogicFile: pick(['src/Logic.lean', 'src/Domain/Board.lean', 'src/Domain/Chat.lean', 'src/Routes.lean']),
    targetConfigFile: pick(['lakefile.toml', 'lakeport.json']),
  };
}

function deterministicRgb(rng, sampleIndex) {
  // Ensure every consecutive sample picks a visibly distinct rgb(...) value
  const r = 20 + ((Math.floor(rng() * 180) + sampleIndex * 17) % 210);
  const g = 30 + ((Math.floor(rng() * 170) + sampleIndex * 29) % 200);
  const b = 40 + ((Math.floor(rng() * 160) + sampleIndex * 43) % 190);
  return `rgb(${r}, ${g}, ${b})`;
}

export function createEditPlan({ projectDir, editClass, sampleIndex, seed }) {
  const files = discoverEditableFiles(projectDir);
  const rng = mulberry32((seed ^ (sampleIndex * 2654435761)) >>> 0);
  const token = `s${seed}-i${sampleIndex}-${Math.floor(rng() * 1e6).toString(36)}`;

  if (editClass === 'edit_css') {
    if (!files.cssFile) throw new Error(`No editable CSS file found in ${projectDir}`);
    const rgb = deterministicRgb(rng, sampleIndex);
    const original = readFileSync(files.cssFile, 'utf8');
    const markerRe = /\/\* LP_BENCH_CSS_START \*\/[\s\S]*?\/\* LP_BENCH_CSS_END \*\//;
    const block =
      `/* LP_BENCH_CSS_START */\n` +
      `:root { --lp-bench-accent: ${rgb}; --lp-bench-token: "${token}"; }\n` +
      `[data-bench-style-probe] { background-color: ${rgb} !important; }\n` +
      `/* LP_BENCH_CSS_END */`;
    const nextContent = markerRe.test(original)
      ? original.replace(markerRe, block)
      : `${original.trimEnd()}\n\n${block}\n`;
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
    const stepDelta = 1 + ((sampleIndex + Math.floor(rng() * 7)) % 9);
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
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      stepDelta,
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
    const nextContent = markerRe.test(original)
      ? original.replace(markerRe, block)
      : `${original.trimEnd()}\n\n${block}\n`;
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
      `theorem benchStepDelta_pos : benchStepDelta > 0 := by sorry -- INTENTIONAL_BENCH_FAILURE\n` +
      `-- LP_BENCH_LOGIC_END`;
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      targetFile: files.leanLogicFile,
      originalContent: original,
      nextContent: original.replace(markerRe, block),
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
    const stepDelta = 2 + (sampleIndex % 5);
    const block =
      `-- LP_BENCH_LOGIC_START\n` +
      `-- LP_BENCH_SLOW_PROOF_MS:350\n` +
      `def benchStepDelta : Nat := ${stepDelta}\n` +
      `def benchLogicTag : String := "SLOW-${token}"\n` +
      `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide\n` +
      `-- LP_BENCH_LOGIC_END`;
    return {
      editClass,
      sampleIndex,
      seed,
      token,
      stepDelta,
      targetFile: files.leanLogicFile,
      originalContent: original,
      nextContent: original.replace(markerRe, block),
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
    return {
      editClass,
      sampleIndex,
      seed,
      tokenA,
      tokenB,
      targetFile: files.lpFile,
      originalContent: original,
      nextContentA: original.replace(markerRe, `LP_BENCH_VIEW_MARKER:${tokenA}`),
      nextContentB: original.replace(markerRe, `LP_BENCH_VIEW_MARKER:${tokenB}`),
      expectedViewTextA: `LP_BENCH_VIEW_MARKER:${tokenA}`,
      expectedViewTextB: `LP_BENCH_VIEW_MARKER:${tokenB}`,
      expectedReloadClass: 'live_hmr_wasm',
    };
  }

  throw new Error(`Unsupported edit class: ${editClass}`);
}
