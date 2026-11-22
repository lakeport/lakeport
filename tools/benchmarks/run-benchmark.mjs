#!/usr/bin/env node
/**
 * Lakeport durable benchmark runner CLI.
 *
 * Usage:
 *   node tools/benchmarks/run-benchmark.mjs run \
 *     --cli /path/to/lakeport \
 *     --project examples/workspace-board \
 *     --source-sha <git-sha> \
 *     --cli-source-sha <git-sha> \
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

import { join } from 'node:path';
import { DEFAULT_TASK_ROOT } from './lib/resources.mjs';
import { ALL_CLASSES, CACHE_POLICIES } from './lib/schema.mjs';
import { buildSummaryFromRunDir, runBenchmarkMatrix } from './lib/runner.mjs';
import { validateRunDir } from './lib/validator.mjs';

function printUsage() {
  console.log(`Lakeport Build & Edit-to-Render Benchmark Harness

Commands:
  run         Execute or resume a benchmark matrix run
  validate    Validate an existing run directory (clock, 11 phases, state retention, percentiles, provenance)
  summarize   Recompute summary.json & summary.md from raw samples.jsonl

Run Options:
  --cli PATH                  Explicit path to lakeport CLI binary (required)
  --project PATH              Path to project fixture (required; copied to disposable dir, never mutated)
  --source-sha SHA            Expected source commit/revision SHA (required)
  --cli-source-sha SHA        Source SHA that --cli was built from (required for real Lakeport runs)
  --toolchain-manifest PATH   Path to toolchain manifest JSON (hashed into provenance)
  --cache-policy POLICY       One of: ${Object.keys(CACHE_POLICIES).join(', ')} (default: cold-project)
  --task-dir PATH             Disk-backed working dir (default: ${DEFAULT_TASK_ROOT}/benchmarks-work; never /dev/shm)
  --out PATH                  Disk-backed output run dir (required)
  --target TARGET             Target platform (default: web)
  --profile PROFILE           dev | release (default: dev)
  --classes LIST              Comma-separated classes (default: all)
  --samples N                 Samples per edit class (default: 100 for final p95)
  --build-repeats N           Repeats per build class (default: 3)
  --seed INT                  Deterministic edit seed (default: 20261122)
  --max-jobs N                Compiler concurrency cap 1..4 (default: 4)
  --min-mem-gib N             Minimum host+cgroup memory headroom GiB (default: 16)
  --min-disk-gib N            Minimum free disk GiB (default: 5)
  --poll-ms N                 Dev watcher poll granularity ms (default: 250)
  --browser-bin PATH          Explicit Chromium binary path
  --resume                    Resume interrupted run directory without synthetic backfill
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

async function main() {
  const { pos, flags } = parseArgs(process.argv.slice(2));
  const cmd = pos[0];
  if (flags.help || !cmd) {
    printUsage();
    process.exit(flags.help ? 0 : 2);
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
      pollGranularityMs: flags['poll-ms'] !== undefined ? Number(flags['poll-ms']) : 250,
      browserBin: flags['browser-bin'] || null,
      resume: Boolean(flags.resume),
      nonLakeportFixture: Boolean(flags['non-lakeport-fixture']),
    });
    console.log(JSON.stringify({
      ok: result.summary.completeness.smokeValid,
      outDir: result.outDir,
      evidenceClass: result.summary.evidenceClass,
      isLakeportTiming: result.summary.isLakeportTiming,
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
