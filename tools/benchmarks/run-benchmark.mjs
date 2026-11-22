#!/usr/bin/env node
/**
 * Lakeport durable benchmark runner CLI.
 *
 * Usage:
 *   node tools/benchmarks/run-benchmark.mjs record-receipt \
 *     --cli /path/to/lakeport \
 *     --source-sha <git-sha> \
 *     --toolchain-manifest .lakeport/toolchain.json \
 *     --build-cmd "<exact build command>" \
 *     --build-output "<build output path or log>" \
 *     --out /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt.json
 *
 *   node tools/benchmarks/run-benchmark.mjs run \
 *     --cli /path/to/lakeport \
 *     --cli-receipt /home/ubuntu/.cache/lakeport/tasks/benchmarks/cli-receipt.json \
 *     --project examples/benchmark-conformance \
 *     --source-sha <git-sha> \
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

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { DEFAULT_TASK_ROOT } from './lib/resources.mjs';
import { ALL_CLASSES, CACHE_POLICIES, REAL_CLI_DEV_POLL_MS } from './lib/schema.mjs';
import { buildSummaryFromRunDir, runBenchmarkMatrix } from './lib/runner.mjs';
import { validateRunDir } from './lib/validator.mjs';
import {
  createCliBuildReceipt,
  loadToolchainManifest,
  sha256File,
} from './lib/workspace.mjs';

function printUsage() {
  console.log(`Lakeport Build & Edit-to-Render Benchmark Harness

Commands:
  record-receipt  Create a replayable local CLI build receipt linking binary SHA-256, source SHA, toolchain, and build command (unsigned; explicit trust boundary)
  run             Execute or resume a benchmark matrix run
  validate        Validate an existing run directory (clock, 11 phases, state retention, non-vacuous probes, percentiles, build receipt)
  summarize       Recompute summary.json & summary.md from raw samples.jsonl

Record-Receipt Options:
  --cli PATH                  Explicit path to built lakeport CLI binary (required)
  --source-sha SHA            Source commit/revision SHA built from (required)
  --toolchain-manifest PATH   Path to toolchain manifest JSON (recommended)
  --compiler STR              Compiler/toolchain description (optional)
  --build-cmd CMD             Exact build command used to produce --cli (required)
  --build-log PATH            Path to captured build stdout/stderr log file (hashed into receipt)
  --build-output TEXT         Build output summary (default: built binary path)
  --repo-dir PATH             Source repository checkout directory (default: cwd)
  --out PATH                  Destination receipt JSON path (required)
  --allow-dirty               Allow recording receipt from dirty git worktree (flagged sourceTreeDirty=true; rejected by --require-final)

Run Options:
  --cli PATH                  Explicit path to lakeport CLI binary (required)
  --cli-receipt PATH          Path to replayable CLI build receipt JSON (required for real Lakeport runs)
  --project PATH              Path to conformance fixture (required; copied to disposable dir, never mutated)
  --source-sha SHA            Expected source commit/revision SHA (required)
  --toolchain-manifest PATH   Path to toolchain manifest JSON (hashed into provenance)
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

function parseArgs(argv) {
  const pos = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--help' || a === '-h') {
      flags.help = true;
    } else if (a.startsWith('--')) {
      const eq = a.indexOf('=');
      if (eq !== -1) {
        flags[a.slice(2, eq)] = a.slice(eq + 1);
      } else {
        const key = a.slice(2);
        const next = argv[i + 1];
        if (!next || next.startsWith('--')) {
          flags[key] = true;
        } else {
          flags[key] = next;
          i++;
        }
      }
    } else {
      pos.push(a);
    }
  }
  return { pos, flags };
}

function detectGitDirty(repoDir) {
  try {
    const out = execFileSync('git', ['-C', resolve(repoDir), 'status', '--porcelain'], {
      encoding: 'utf8',
      timeout: 5000,
    });
    return out.trim().length > 0;
  } catch {
    return false;
  }
}

async function main() {
  const { pos, flags } = parseArgs(process.argv.slice(2));
  const cmd = pos[0];
  if (flags.help || !cmd) {
    printUsage();
    process.exit(flags.help ? 0 : 2);
  }

  if (cmd === 'record-receipt') {
    if (!flags.cli || !flags['source-sha'] || !flags['build-cmd'] || !flags.out) {
      console.error('Error: record-receipt requires --cli, --source-sha, --build-cmd, and --out');
      process.exit(2);
    }
    const repoDir = flags['repo-dir'] || process.cwd();
    const dirty = detectGitDirty(repoDir);
    if (dirty && !flags['allow-dirty']) {
      console.error('Error: git worktree is dirty; commit/clean or pass --allow-dirty (dirty receipts fail --require-final)');
      process.exit(2);
    }
    const tc = loadToolchainManifest(flags['toolchain-manifest'] || null);
    const buildLogPath = flags['build-log'] ? resolve(flags['build-log']) : null;
    const logSha = buildLogPath && existsSync(buildLogPath) ? sha256File(buildLogPath) : null;
    const receipt = createCliBuildReceipt({
      cliPath: flags.cli,
      sourceSha: flags['source-sha'],
      sourceTreeDirty: dirty,
      toolchain: {
        compiler: flags.compiler || undefined,
        manifestPath: tc.path,
        manifestSha256: tc.sha256,
      },
      buildCommand: flags['build-cmd'],
      buildOutput: {
        exitCode: 0,
        stdoutSha256: logSha,
        logPath: buildLogPath,
        summary: flags['build-output'] || `Built ${resolve(flags.cli)}`,
      },
    });
    const outPath = resolve(flags.out);
    mkdirSync(dirname(outPath), { recursive: true });
    writeFileSync(outPath, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify({ ok: true, outPath, receipt }, null, 2));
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
