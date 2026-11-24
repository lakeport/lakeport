#!/usr/bin/env node
/**
 * Lakeport durable benchmark runner CLI.
 *
 * Usage:
 *   # Preferred (admissible for --require-final): observed build capture
 *   node tools/benchmarks/run-benchmark.mjs capture-build \
 *     --repo-dir . \
 *     --recipe lakeport-cli-sh \
 *     --toolchain-manifest .lakeport/toolchain.json \
 *     --compiler-bin lean=/path/to/lean \
 *     --compiler-bin emcc=/path/to/emcc \
 *     --out /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt.json
 *
 *   # Or with custom structured argv after `--` (zero shell interpolation):
 *   node tools/benchmarks/run-benchmark.mjs capture-build \
 *     --repo-dir . \
 *     --cli /path/to/lakeport \
 *     --input-path packages/lakeport-cli/src \
 *     --toolchain-manifest .lakeport/toolchain.json \
 *     --compiler-bin lean=/path/to/lean \
 *     --out /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt.json \
 *     -- bash packages/lakeport-cli/build.sh
 *
 *   # Manual post-hoc receipt (operator-asserted-manual; INELIGIBLE for --require-final)
 *   node tools/benchmarks/run-benchmark.mjs record-receipt \
 *     --repo-dir . \
 *     --cli /path/to/lakeport \
 *     --source-sha <actual-git-head> \
 *     --exit-code 0 \
 *     --recipe lakeport-cli-sh \
 *     --toolchain-manifest .lakeport/toolchain.json \
 *     --build-log /path/to/captured-build.log \
 *     --out /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt-manual.json
 *
 *   node tools/benchmarks/run-benchmark.mjs run \
 *     --cli /path/to/lakeport \
 *     --cli-receipt /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt.json \
 *     --project examples/benchmark-conformance \
 *     --source-sha <git-sha> \
 *     [--repo-dir .] [--allow-input-closure-reuse] [--require-observed-receipt] \
 *     --toolchain-manifest .lakeport/toolchain.json \
 *     --cache-policy cold-project|cold-all-isolated|warm-project|warm-shared \
 *     --out /home/ubuntu/.cache/lakeport/tasks/benchmarks/<run-id> \
 *     [--task-dir /home/ubuntu/.cache/lakeport/tasks/benchmarks/work] \
 *     [--target web] [--profile dev|release] \
 *     [--classes cold_build,warm_build,edit_css,edit_view_lp,edit_lean_logic_proof,edit_target_specific,edit_failure_retains_gen,edit_slow_proof_retains_gen,composition_defer_supersede] \
 *     [--samples 100] [--build-repeats 5] [--seed 20261122] [--max-jobs 4] \
 *     [--min-mem-gib 16] [--min-disk-gib 5] [--poll-ms 250] [--resume] \
 *     [--non-lakeport-fixture]
 *
 *   node tools/benchmarks/run-benchmark.mjs validate <run-dir> [--require-final] [--min-samples 100]
 *   node tools/benchmarks/run-benchmark.mjs summarize <run-dir>
 */

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { assertDiskBackedPath, DEFAULT_TASK_ROOT } from './lib/resources.mjs';
import {
  ALL_CLASSES,
  CACHE_POLICIES,
  KNOWN_CLI_BUILD_RECIPES,
  REAL_CLI_DEV_POLL_MS,
} from './lib/schema.mjs';
import { buildSummaryFromRunDir, runBenchmarkMatrix } from './lib/runner.mjs';
import { validateRunDir } from './lib/validator.mjs';
import {
  captureCliBuild,
  createCliBuildReceipt,
  inspectGitState,
  loadToolchainManifest,
  probeToolchainCompilers,
} from './lib/workspace.mjs';

const REPEATABLE_FLAGS = new Set(['compiler-bin', 'input-path']);

function printUsage() {
  console.log(`Lakeport Build & Edit-to-Render Benchmark Harness

Commands:
  capture-build   Execute a structured CLI build command (shell:false), capture logs, source inputs, compiler executables, and output binary digests, and emit an unsigned observed-build-capture receipt (admissible for --require-final)
  record-receipt  Record a post-hoc manual operator-asserted CLI receipt (captureMode=operator-asserted-manual; NEVER admissible for --require-final)
  run             Execute or resume a benchmark matrix run
  validate        Validate an existing run directory (clock, 11 phases, state retention, non-vacuous probes, percentiles, v2 build receipt, CLI integrity)
  summarize       Recompute summary.json & summary.md from raw samples.jsonl

Capture-Build Options:
  --repo-dir PATH             Explicit source repository checkout directory (default: cwd)
  --recipe ID                 Known CLI build recipe (${Object.keys(KNOWN_CLI_BUILD_RECIPES).join(' | ')})
  --build-argv JSON           JSON array of structured command argv (or pass -- <cmd> [args...] after options; shell strings are rejected)
  --cwd PATH                  Working directory for build command (default: --repo-dir)
  --cli PATH                  Declared output CLI binary path (required if --recipe omitted)
  --input-path RELPATH        Repo-relative path included in CLI input closure (repeatable; required if --recipe omitted)
  --closure-kind STR          Optional input closure label
  --source-sha SHA            Optional expected git HEAD SHA to assert before & after build
  --toolchain-manifest PATH   Path to toolchain manifest JSON (required)
  --compiler-bin ROLE=PATH    Compiler executable to hash & probe version (repeatable, e.g. lean=/path/to/lean)
  --compiler STR              Optional human-readable compiler summary override
  --task-dir PATH             Disk-backed capture work dir (default: ${DEFAULT_TASK_ROOT}/cli-build-capture; never /dev/shm)
  --log-dir PATH              Optional explicit disk-backed directory for stdout.log/stderr.log/combined.log
  --out PATH                  Destination receipt JSON path (required; disk-backed)
  --allow-dirty               Allow dirty git worktree/closure (flagged sourceTreeDirty=true; rejected by --require-final)
  --allow-unrelated-dirty     Allow dirty files strictly outside declared CLI input closure
  --timeout-ms N              Build command timeout in ms (default: 1800000)
  --write-failed-receipt      Write diagnostic failed receipt JSON to --out on build failure (still exits non-zero)
  --retained-build-manifest PATH  Hash-bind a retained object/source manifest after the observed build

Record-Receipt Options (operator-asserted manual; INELIGIBLE for --require-final):
  --repo-dir PATH             Source repository checkout directory (default: cwd; must be a real git repo)
  --cli PATH                  Explicit path to built lakeport CLI binary (required)
  --source-sha SHA            Source commit/revision SHA (required; verified against actual git HEAD at --repo-dir)
  --exit-code INT             Explicit integer build exit code (required; no implicit 0 default)
  --recipe ID                 Known CLI build recipe (${Object.keys(KNOWN_CLI_BUILD_RECIPES).join(' | ')})
  --build-argv JSON           Structured build command argv JSON array (or pass -- <cmd> [args...]; shell strings rejected)
  --input-path RELPATH        Repo-relative path included in CLI input closure (repeatable; required if --recipe omitted)
  --toolchain-manifest PATH   Path to toolchain manifest JSON (optional; validated if supplied)
  --compiler-bin ROLE=PATH    Optional compiler executable to hash & probe (repeatable)
  --compiler STR              Compiler/toolchain description (optional)
  --build-log PATH            Path to existing captured build log file (verified & hashed; fails closed if missing or corrupt JSON)
  --build-output TEXT         Explicit build output summary (required if --build-log omitted; no fabricated default)
  --out PATH                  Destination receipt JSON path (required; disk-backed)
  --allow-dirty               Allow recording receipt from dirty git worktree (flagged sourceTreeDirty=true)

Run Options:
  --cli PATH                  Explicit path to lakeport CLI binary (required)
  --cli-receipt PATH          Path to v2 CLI build receipt JSON (required for real Lakeport runs)
  --project PATH              Path to conformance fixture (required; copied to disposable dir, never mutated)
  --source-sha SHA            Expected source commit/revision SHA (required)
  --repo-dir PATH             Optional repo checkout dir to verify live git HEAD and/or exact CLI input-closure reuse
  --allow-input-closure-reuse Allow reusing a receipt from an earlier commit when live CLI input closure matches identically
  --allow-runtime-asset-drift Allow diagnostic non-final runs when selected repo web-runtime/host assets differ from CLI receipt (always rejected by --require-final)
  --require-observed-receipt  Require observed-build-capture receipt before starting run (rejects operator-asserted-manual)
  --toolchain-manifest PATH   Path to toolchain manifest JSON (hashed and checked against receipt)
  --cache-policy POLICY       One of: ${Object.keys(CACHE_POLICIES).join(', ')} (default: cold-project)
  --task-dir PATH             Disk-backed working dir (default: ${DEFAULT_TASK_ROOT}/benchmarks-work; never /dev/shm)
  --out PATH                  Disk-backed output run dir (required)
  --target TARGET             Target platform (default: web; native targets fail closed for browser classes)
  --profile PROFILE           dev | release (default: dev)
  --classes LIST              Comma-separated classes (default: all)
  --samples N                 Samples per edit class (default: 100 for final p95)
  --build-repeats N           Repeats per build class (default: 3)
  --seed INT                  Deterministic edit seed (default: 20261122)
  --max-jobs N                Compiler concurrency cap 1..4 (default: 4)
  --min-mem-gib N             Minimum host+cgroup memory headroom GiB (default: 16)
  --min-disk-gib N            Minimum free disk GiB (default: 5)
  --poll-ms N                 Dev watcher poll granularity ms (default: ${REAL_CLI_DEV_POLL_MS}; real CLI requires ${REAL_CLI_DEV_POLL_MS})
  --browser-bin PATH          Explicit Chromium binary path
  --resume                    Resume interrupted run directory without synthetic backfill (strict identity check)
  --non-lakeport-fixture      Explicit opt-in for protocol fixtures (stamps NOT Lakeport timings)
`);
}

function recordFlag(flags, key, value) {
  if (REPEATABLE_FLAGS.has(key)) {
    if (!Array.isArray(flags[key])) flags[key] = [];
    flags[key].push(value);
  } else {
    flags[key] = value;
  }
}

function parseArgs(argv) {
  const pos = [];
  const flags = {};
  let restArgv = null;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--') {
      restArgv = argv.slice(i + 1);
      break;
    }
    if (a === '--help' || a === '-h') {
      flags.help = true;
    } else if (a.startsWith('--')) {
      const eq = a.indexOf('=');
      if (eq !== -1) {
        recordFlag(flags, a.slice(2, eq), a.slice(eq + 1));
      } else {
        const key = a.slice(2);
        const next = argv[i + 1];
        if (next === undefined || next === '--' || next.startsWith('--')) {
          recordFlag(flags, key, true);
        } else {
          recordFlag(flags, key, next);
          i++;
        }
      }
    } else {
      pos.push(a);
    }
  }
  return { pos, flags, restArgv };
}

function parseCompilerBins(rawSpecs) {
  if (!rawSpecs) return [];
  const list = Array.isArray(rawSpecs) ? rawSpecs : [rawSpecs];
  const parsed = [];
  for (const item of list) {
    if (typeof item !== 'string' || !item.includes('=')) {
      throw new Error(`Invalid --compiler-bin '${item}'; expected ROLE=/path/to/executable (e.g. lean=/path/to/lean)`);
    }
    const eq = item.indexOf('=');
    const role = item.slice(0, eq).trim();
    const binPath = item.slice(eq + 1).trim();
    if (!role || !binPath) {
      throw new Error(`Invalid --compiler-bin '${item}'; both ROLE and PATH must be non-empty`);
    }
    parsed.push({ role, path: binPath });
  }
  return parsed;
}

function parseInputPaths(rawPaths) {
  if (!rawPaths) return null;
  const list = Array.isArray(rawPaths) ? rawPaths : [rawPaths];
  const cleaned = list
    .map((p) => (typeof p === 'string' ? p.trim() : ''))
    .filter(Boolean);
  return cleaned.length > 0 ? cleaned : null;
}

function parseStructuredBuildArgv({ flags, restArgv, cmdName }) {
  if (flags['build-cmd'] !== undefined) {
    throw new Error(
      `${cmdName} rejects shell-string --build-cmd to avoid shell interpolation. Pass --recipe <id>, --build-argv '["cmd","arg1"]', or '-- <cmd> [args...]'.`
    );
  }
  if (flags['build-argv'] !== undefined && restArgv && restArgv.length > 0) {
    throw new Error(`${cmdName}: specify either --build-argv JSON or '-- <cmd> [args...]', not both`);
  }
  if (restArgv && restArgv.length > 0) {
    return restArgv;
  }
  if (flags['build-argv'] !== undefined) {
    let parsed;
    try {
      parsed = JSON.parse(String(flags['build-argv']));
    } catch (err) {
      throw new Error(`${cmdName}: --build-argv must be a valid JSON array of strings (${err.message})`);
    }
    if (!Array.isArray(parsed) || parsed.length === 0) {
      throw new Error(`${cmdName}: --build-argv must be a non-empty JSON array of strings`);
    }
    return parsed;
  }
  return null;
}

function parseStrictInteger(raw, flagName) {
  if (raw === undefined || raw === true || typeof raw !== 'string' || !/^-?\d+$/.test(raw.trim())) {
    throw new Error(`${flagName} requires an explicit integer value (got ${JSON.stringify(raw)})`);
  }
  const n = Number(raw.trim());
  if (!Number.isSafeInteger(n)) {
    throw new Error(`${flagName} is out of safe integer range (${raw})`);
  }
  return n;
}

async function main() {
  const { pos, flags, restArgv } = parseArgs(process.argv.slice(2));
  const cmd = pos[0];
  if (flags.help || !cmd) {
    printUsage();
    process.exit(flags.help ? 0 : 2);
  }

  if (cmd === 'capture-build') {
    if (!flags.out) {
      console.error('Error: capture-build requires --out PATH');
      process.exit(2);
    }
    if (!flags['toolchain-manifest']) {
      console.error('Error: capture-build requires --toolchain-manifest PATH');
      process.exit(2);
    }
    const buildArgv = parseStructuredBuildArgv({ flags, restArgv, cmdName: 'capture-build' });
    if (!flags.recipe && !buildArgv) {
      console.error(
        'Error: capture-build requires --recipe <id>, --build-argv \'["cmd",...]\', or \'-- <cmd> [args...]\''
      );
      process.exit(2);
    }
    const compilerBins = parseCompilerBins(flags['compiler-bin']);
    const inputPaths = parseInputPaths(flags['input-path']);
    const res = await captureCliBuild({
      sourceRoot: flags['repo-dir'] || process.cwd(),
      recipe: flags.recipe || null,
      buildArgv,
      cwd: flags.cwd || null,
      declaredOutputPath: flags.cli || null,
      inputPaths,
      closureKind: flags['closure-kind'] || null,
      expectedSourceSha: flags['source-sha'] || null,
      toolchainManifestPath: flags['toolchain-manifest'],
      compilerBins,
      compilerLabel: typeof flags.compiler === 'string' ? flags.compiler : null,
      taskDir: flags['task-dir'] || join(DEFAULT_TASK_ROOT, 'cli-build-capture'),
      outPath: flags.out,
      logDir: flags['log-dir'] || null,
      allowDirty: Boolean(flags['allow-dirty']),
      allowUnrelatedDirty: Boolean(flags['allow-unrelated-dirty']),
      timeoutMs: flags['timeout-ms'] !== undefined ? Number(flags['timeout-ms']) : 1800000,
      writeFailedReceipt: Boolean(flags['write-failed-receipt']),
      retainedBuildManifestPath: flags['retained-build-manifest'] ?? null,
    });
    console.log(JSON.stringify(res, null, 2));
    process.exit(res.ok ? 0 : 1);
  }

  if (cmd === 'record-receipt') {
    if (!flags.cli || !flags['source-sha'] || !flags.out) {
      console.error('Error: record-receipt requires --cli, --source-sha, --exit-code, and --out');
      process.exit(2);
    }
    const exitCode = parseStrictInteger(flags['exit-code'], '--exit-code');
    const buildArgv = parseStructuredBuildArgv({ flags, restArgv, cmdName: 'record-receipt' });
    const recipeDef = flags.recipe ? KNOWN_CLI_BUILD_RECIPES[flags.recipe] : null;
    if (flags.recipe && !recipeDef) {
      console.error(
        `Error: unknown --recipe '${flags.recipe}'. Supported: ${Object.keys(KNOWN_CLI_BUILD_RECIPES).join(', ')}`
      );
      process.exit(2);
    }
    const effectiveBuildArgv = buildArgv || (recipeDef ? [...recipeDef.argv] : null);
    if (!effectiveBuildArgv) {
      console.error(
        'Error: record-receipt requires structured build argv via --recipe <id>, --build-argv \'["cmd",...]\', or \'-- <cmd> [args...]\''
      );
      process.exit(2);
    }
    const inputPaths = parseInputPaths(flags['input-path']) || (recipeDef ? [...recipeDef.inputPaths] : null);
    if (!inputPaths || inputPaths.length === 0) {
      console.error('Error: record-receipt requires --recipe <id> or at least one --input-path RELPATH');
      process.exit(2);
    }

    const repoDir = resolve(flags['repo-dir'] || process.cwd());
    const gitState = inspectGitState(repoDir);
    if (!gitState.isGitRepo || !gitState.gitHead) {
      console.error(`Error: --repo-dir (${repoDir}) is not a valid git repository: ${gitState.error || 'no HEAD'}`);
      process.exit(2);
    }
    if (gitState.gitDirty && !flags['allow-dirty']) {
      console.error(
        `Error: git worktree at ${repoDir} is dirty (${gitState.dirtyFiles.slice(0, 10).join(', ')}); commit/clean or pass --allow-dirty`
      );
      process.exit(2);
    }

    const tc = loadToolchainManifest(flags['toolchain-manifest'] || null);
    const compilerBins = parseCompilerBins(flags['compiler-bin']);
    const compilerExecutables =
      compilerBins.length > 0 || tc.content
        ? probeToolchainCompilers({ toolchainManifest: tc, compilerBins })
        : [];

    const outPath = assertDiskBackedPath(flags.out, 'out');
    const receipt = createCliBuildReceipt({
      cliPath: flags.cli,
      sourceRoot: repoDir,
      sourceSha: flags['source-sha'],
      sourceTreeDirty: Boolean(gitState.gitDirty),
      inputPaths,
      recipe: flags.recipe || null,
      toolchain: {
        compiler:
          typeof flags.compiler === 'string'
            ? flags.compiler
            : compilerExecutables.length > 0
              ? compilerExecutables.map((c) => `${c.role}:${c.versionOutput || c.path}`).join(' | ')
              : null,
        leanVersion: tc.content?.lean || tc.content?.leanVersion || null,
        emccVersion: tc.content?.emcc || tc.content?.emccVersion || null,
        manifestPath: tc.path,
        manifestSha256: tc.sha256,
        compilerExecutables,
      },
      buildCommand: effectiveBuildArgv,
      buildOutput: {
        exitCode,
        logPath: flags['build-log'] ? resolve(flags['build-log']) : null,
        summary: typeof flags['build-output'] === 'string' ? flags['build-output'] : '',
      },
    });
    mkdirSync(dirname(outPath), { recursive: true });
    writeFileSync(outPath, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
    console.log(
      JSON.stringify(
        {
          ok: true,
          outPath,
          warning:
            'Manual operator-asserted receipt recorded (captureMode=operator-asserted-manual). Ineligible for --require-final; use capture-build for observed provenance.',
          receipt,
        },
        null,
        2
      )
    );
    process.exit(0);
  }

  if (cmd === 'run') {
    const classes = flags.classes
      ? String(flags.classes).split(',').map((s) => s.trim()).filter(Boolean)
      : [...ALL_CLASSES];
    const outDir = flags.out;
    if (!outDir) {
      console.error('Error: --out PATH is required');
      process.exit(2);
    }
    const taskDir = flags['task-dir'] || join(DEFAULT_TASK_ROOT, 'benchmarks-work');
    const result = await runBenchmarkMatrix({
      cliPath: flags.cli,
      cliReceiptPath: flags['cli-receipt'] || null,
      projectDir: flags.project,
      sourceSha: flags['source-sha'],
      cliSourceSha: flags['cli-source-sha'] || null,
      repoDir: flags['repo-dir'] || null,
      allowInputClosureReuse: Boolean(flags['allow-input-closure-reuse']),
      allowRuntimeAssetDrift: Boolean(flags['allow-runtime-asset-drift']),
      requireObservedCapture: Boolean(flags['require-observed-receipt']),
      toolchainManifestPath: flags['toolchain-manifest'] || null,
      cachePolicy: flags['cache-policy'] || 'cold-project',
      taskDir,
      outDir,
      target: flags.target || 'web',
      profile: flags.profile || 'dev',
      classes,
      editSamples: flags.samples !== undefined ? Number(flags.samples) : 100,
      buildRepeats: flags['build-repeats'] !== undefined ? Number(flags['build-repeats']) : 3,
      seed: flags.seed !== undefined ? Number(flags.seed) : 20261122,
      maxJobs: flags['max-jobs'] !== undefined ? Number(flags['max-jobs']) : 4,
      minMemGiB: flags['min-mem-gib'] !== undefined ? Number(flags['min-mem-gib']) : 16,
      minDiskGiB: flags['min-disk-gib'] !== undefined ? Number(flags['min-disk-gib']) : 5,
      pollGranularityMs: flags['poll-ms'] !== undefined ? Number(flags['poll-ms']) : REAL_CLI_DEV_POLL_MS,
      browserBin: flags['browser-bin'] || null,
      resume: Boolean(flags.resume),
      nonLakeportFixture: Boolean(flags['non-lakeport-fixture']),
    });
    console.log(JSON.stringify({
      ok: result.summary.completeness.smokeValid,
      outDir: result.outDir,
      evidenceClass: result.summary.evidenceClass,
      isLakeportTiming: result.summary.isLakeportTiming,
      trustBoundary: result.summary.trustBoundary,
      finalP95Valid: result.summary.completeness.finalP95Valid,
      classes: Object.fromEntries(
        Object.entries(result.summary.classes).map(([k, v]) => [
          k,
          v.kind === 'build'
            ? { n: v.wallMs.n, p50Ms: v.wallMs.p50Ms, p95Ms: v.wallMs.p95Ms }
            : {
                n: v.latency.n,
                rejected: v.rejectedActivationCount,
                failed: v.failedCount,
                p50Ms: v.latency.p50Ms,
                p95Ms: v.latency.p95Ms,
                classifications: v.reloadClassifications,
              },
        ])
      ),
    }, null, 2));
    process.exit(result.summary.completeness.smokeValid ? 0 : 1);
  }

  if (cmd === 'validate') {
    const runDir = pos[1] || flags.dir;
    if (!runDir) {
      console.error('Error: validate requires <run-dir>');
      process.exit(2);
    }
    const requireFinal = Boolean(flags['require-final']);
    const minEditSamples = flags['min-samples'] !== undefined ? Number(flags['min-samples']) : (requireFinal ? 100 : 1);
    const minBuildRepeats = flags['min-build-repeats'] !== undefined ? Number(flags['min-build-repeats']) : 1;
    const res = validateRunDir(runDir, { requireFinal, minEditSamples, minBuildRepeats });
    console.log(JSON.stringify(res, null, 2));
    process.exit(res.ok ? 0 : 1);
  }

  if (cmd === 'summarize') {
    const runDir = pos[1] || flags.dir;
    if (!runDir) {
      console.error('Error: summarize requires <run-dir>');
      process.exit(2);
    }
    const summary = buildSummaryFromRunDir(runDir);
    console.log(JSON.stringify(summary, null, 2));
    process.exit(0);
  }

  console.error(`Unknown command: ${cmd}`);
  printUsage();
  process.exit(2);
}

main().catch((err) => {
  console.error(`benchmark-harness error: ${err.stack || err.message}`);
  process.exit(1);
});
