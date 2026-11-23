import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import {
  chmodSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DEFAULT_TASK_ROOT } from '../lib/resources.mjs';
import {
  CLI_RECEIPT_SCHEMA_VERSION,
  EVIDENCE_CLASSES,
  HARNESS_SCHEMA_VERSION,
  RECEIPT_CAPTURE_MODES,
  RUNTIME_ASSET_BINDING_MODES,
  SOURCE_BINDING_MODES,
  TRUST_BOUNDARY_KINDS,
} from '../lib/schema.mjs';
import {
  buildChildEnv,
  captureCliBuild,
  createCliBuildReceipt,
  createImmutableBoundCliCopy,
  importBuildLog,
  sha256File,
  validateCliBuildReceipt,
  verifyBoundCliIntegrity,
  verifyCliBinding,
} from '../lib/workspace.mjs';
import { runBenchmarkMatrix } from '../lib/runner.mjs';
import { validateRunData, validateRunDir } from '../lib/validator.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const RUN_BENCHMARK_BIN = join(HERE, '../run-benchmark.mjs');
const SAMPLE_APP = join(HERE, '../fixtures/sample-app');

function cleanGitEnv() {
  const env = { ...process.env };
  delete env.GIT_DIR;
  delete env.GIT_WORK_TREE;
  delete env.GIT_INDEX_FILE;
  delete env.GIT_COMMON_DIR;
  return env;
}

function makeGitHelper(repoDir) {
  const env = cleanGitEnv();
  return (...args) =>
    execFileSync('git', ['-C', repoDir, ...args], {
      encoding: 'utf8',
      env,
      stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
}

function setupSyntheticRepo(baseDir) {
  const repoDir = join(baseDir, 'repo');
  const tcDir = join(baseDir, 'toolchain');
  const tcBinDir = join(tcDir, 'bin');
  mkdirSync(join(repoDir, 'packages/lakeport-cli/src'), { recursive: true });
  mkdirSync(join(repoDir, 'packages/lakeport-cli/c'), { recursive: true });
  mkdirSync(join(repoDir, 'docs'), { recursive: true });
  mkdirSync(tcBinDir, { recursive: true });

  // Tiny synthetic compiler executables (pinned stable Lean 4.35.0 + emcc 3.1.44 labels)
  const leanBin = join(tcBinDir, 'lean');
  const emccBin = join(tcBinDir, 'emcc');
  writeFileSync(leanBin, '#!/bin/sh\necho "Lean (version 4.35.0, x86_64-unknown-linux-gnu, synthetic-test)"\n', {
    mode: 0o755,
  });
  writeFileSync(emccBin, '#!/bin/sh\necho "emcc (Emscripten gcc/clang-like replacement) 3.1.44 (synthetic-test)"\n', {
    mode: 0o755,
  });

  const tcManifestPath = join(tcDir, 'toolchain.json');
  writeFileSync(
    tcManifestPath,
    JSON.stringify(
      {
        leanVersion: '4.35.0',
        emccVersion: '3.1.44',
        leanBin,
        emccBin,
      },
      null,
      2
    ) + '\n',
    'utf8'
  );

  // Tiny synthetic CLI source + build script + .gitignore (mirrors real repo ignoring bin/)
  writeFileSync(join(repoDir, '.gitignore'), '/packages/lakeport-cli/bin/\n', 'utf8');
  writeFileSync(join(repoDir, 'packages/lakeport-cli/src/Main.lean'), '-- synthetic cli v1\n', 'utf8');
  writeFileSync(join(repoDir, 'packages/lakeport-cli/c/shim.c'), '/* synthetic shim */\n', 'utf8');
  writeFileSync(join(repoDir, 'docs/notes.md'), '# initial doc\n', 'utf8');

  const cliOutPath = join(repoDir, 'packages/lakeport-cli/bin/lakeport');
  const buildScriptPath = join(repoDir, 'packages/lakeport-cli/build.sh');
  writeFileSync(
    buildScriptPath,
    `#!/usr/bin/env node
const { mkdirSync, writeFileSync, readFileSync, existsSync } = require('node:fs');
const { dirname, join } = require('node:path');

const args = process.argv.slice(2);
const outArgIdx = args.indexOf('--out');
const outPath = outArgIdx !== -1 ? args[outArgIdx + 1] : join(process.cwd(), 'packages/lakeport-cli/bin/lakeport');
const argDumpIdx = args.indexOf('--dump-args');
if (argDumpIdx !== -1) {
  writeFileSync(args[argDumpIdx + 1], JSON.stringify(args), 'utf8');
}
const modeIdx = args.indexOf('--mode');
const mode = modeIdx !== -1 ? args[modeIdx + 1] : 'normal';

console.log('synthetic-build: start mode=' + mode);
console.error('synthetic-build: stderr diagnostic line');

if (mode === 'fail') {
  console.error('synthetic-build: intentional failure exit 7');
  process.exit(7);
}
if (mode === 'missing-output') {
  console.log('synthetic-build: exiting 0 without writing binary');
  process.exit(0);
}
if (mode === 'mutate-source') {
  const srcFile = join(process.cwd(), 'packages/lakeport-cli/src/Main.lean');
  writeFileSync(srcFile, readFileSync(srcFile, 'utf8') + '-- mutated mid-build\\n', 'utf8');
}

const cliScript = \`#!/usr/bin/env node
const { mkdirSync, writeFileSync, existsSync, readFileSync } = require('node:fs');
const { join } = require('node:path');
const argv = process.argv.slice(2);
if (argv[0] === '--version') {
  console.log('lakeport 0.1.0-synthetic-test');
  process.exit(0);
}
if (argv[0] === 'build') {
  const cwd = process.cwd();
  mkdirSync(join(cwd, '.lakeport'), { recursive: true });
  mkdirSync(join(cwd, 'dist'), { recursive: true });
  writeFileSync(
    join(cwd, '.lakeport/build-manifest.json'),
    JSON.stringify({
      phase_timings: [
        { phase: 'lean', duration_ms: 4.2 },
        { phase: 'wasm_link', duration_ms: 3.1 },
      ],
      phases: {
        lean: { modules: { App: { cached: false, shared_cache: false } } },
        object_cache: { hits: 0, shared_hits: 0, misses: 1 },
      },
    }),
    'utf8'
  );
  // Optional mid-run replacement sabotage triggered via env var
  const sabotagePath = process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
  if (sabotagePath && existsSync(sabotagePath)) {
    const marker = join(cwd, '.sabotage-done');
    if (!existsSync(marker)) {
      writeFileSync(sabotagePath, readFileSync(sabotagePath, 'utf8') + ' /* replaced mid-run */', 'utf8');
      writeFileSync(marker, '1', 'utf8');
    }
  }
  console.log('synthetic lakeport build ok');
  process.exit(0);
}
console.error('unexpected args: ' + argv.join(' '));
process.exit(1);
\`;

mkdirSync(dirname(outPath), { recursive: true });
if (mode === 'incremental-unchanged' && existsSync(outPath)) {
  // Intentionally leave binary untouched (identical bytes & mtime)
  console.log('synthetic-build: incremental no-op, binary up to date');
  process.exit(0);
}
writeFileSync(outPath, cliScript, { mode: 0o755 });
console.log('synthetic-build: wrote ' + outPath);
`,
    { mode: 0o755 }
  );

  const runGit = makeGitHelper(repoDir);
  runGit('init');
  runGit('add', '.');
  runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'initial commit');
  const headSha = runGit('rev-parse', 'HEAD');

  return {
    repoDir,
    tcDir,
    tcManifestPath,
    tcManifestSha256: sha256File(tcManifestPath),
    leanBin,
    emccBin,
    cliOutPath,
    buildScriptPath,
    runGit,
    headSha,
  };
}

describe('benchmark provenance capture & admission hardening', () => {
  test('observed capture binds an optional retained build manifest and rejects its tampering', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-retained-manifest-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      const manifestPath = join(workDir, 'build-objects-receipt.json');
      const contents = JSON.stringify({ scope: 'synthetic fixture; not a real compiler manifest' }) + '\n';
      writeFileSync(manifestPath, contents);
      const options = {
        sourceRoot: env.repoDir, buildArgv: [process.execPath, env.buildScriptPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        compilerBins: [{ role: 'lean', path: env.leanBin }, { role: 'emcc', path: env.emccBin }],
        taskDir: join(workDir, 'capture'), retainedBuildManifestPath: manifestPath,
      };
      const { receipt } = await captureCliBuild(options);
      assert.equal(receipt.retainedBuildManifest.sha256, sha256File(manifestPath));
      assert.equal(receipt.retainedBuildManifest.sizeBytes, Buffer.byteLength(contents));
      const validate = (r = receipt, path = manifestPath) => validateCliBuildReceipt(r, {
        requireObservedCapture: true, expectedRetainedBuildManifestPath: path,
      });
      assert.equal(validate().ok, true);
      assert.equal(validate(receipt, '').ok, false, 'empty expected path cannot disable the binding');
      writeFileSync(manifestPath, contents + 'tampered');
      assert.ok(validate().errors.some(e => e.includes('manifest digest/size mismatch')));
      writeFileSync(manifestPath, contents);
      const alternate = join(workDir, 'other-manifest.json');
      writeFileSync(alternate, contents);
      assert.ok(validate(receipt, alternate).errors.some(e => e.includes('selected build directory')));
      const missing = { ...receipt, retainedBuildManifest: null };
      assert.ok(validate(missing).errors.some(e => e.includes('missing or malformed')));
      assert.equal(validateCliBuildReceipt(missing).ok, true, 'old binary-only receipt scope remains valid');
      const link = join(workDir, 'manifest-link.json');
      symlinkSync(manifestPath, link);
      const throughLink = { ...receipt, retainedBuildManifest: { ...receipt.retainedBuildManifest, path: link } };
      assert.equal(validateCliBuildReceipt(throughLink, { requireRetainedBuildManifest: true }).ok, false);
      await assert.rejects(captureCliBuild({ ...options, retainedBuildManifestPath: alternate + '.missing' }),
        /retained build manifest capture failed/);
    } finally { rmSync(workDir, { recursive: true, force: true }); }
  });

  test('NEGATIVE (exact parent 109b9c1b fixture): createCliBuildReceipt refuses implicit defaults & validateCliBuildReceipt rejects null manifest when expected known', () => {
    // 1. Exact invocation that previously produced exitCode:0, sourceTreeDirty:false, manifestSha256:null
    assert.throws(
      () =>
        createCliBuildReceipt({
          cliPath: '/usr/bin/true',
          sourceSha: '0123456789012345678901234567890123456789',
          toolchain: { compiler: 'synthetic-receipt-review' },
          buildCommand: ['false'],
          buildOutput: { summary: 'No build was executed by this capture helper' },
        }),
      /sourceTreeDirty|exitCode/
    );

    // 2. Even a hand-crafted v2 receipt with manifestSha256: null MUST fail when expectedToolchainManifestSha256 is supplied
    const trueSha = sha256File('/usr/bin/true');
    const trueSize = statSync('/usr/bin/true').size;
    const craftedReceipt = {
      schemaVersion: CLI_RECEIPT_SCHEMA_VERSION,
      captureMode: RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL,
      builtAtIso: '2026-11-22T21:00:00.000Z',
      recipe: null,
      cliPath: '/usr/bin/true',
      cliSha256: trueSha,
      cliSizeBytes: trueSize,
      versionOutput: 'true',
      sourceRoot: '/tmp/fake-repo',
      sourceSha: '0123456789012345678901234567890123456789',
      sourceTreeSha256: 'b'.repeat(64),
      sourceTreeDirty: false,
      sourceInputs: {
        sourceRoot: '/tmp/fake-repo',
        gitTopLevel: '/tmp/fake-repo',
        closureKind: 'custom-paths',
        includedPaths: ['packages/lakeport-cli/src'],
        before: {
          gitHead: '0123456789012345678901234567890123456789',
          gitDirty: false,
          dirtyFiles: [],
          dirtyFilesInClosure: [],
          closureDirty: false,
          inputTreeSha256: 'b'.repeat(64),
          fileCount: 1,
          symlinkCount: 0,
        },
        after: null,
        changedDuringBuild: null,
      },
      toolchain: {
        compiler: 'synthetic-receipt-review',
        manifestPath: null,
        manifestSha256: null,
        compilerExecutables: [],
      },
      buildCommand: ['false'],
      buildCwd: '/tmp/fake-repo',
      buildObservation: {
        observedByHarness: false,
        shellInterpolationUsed: false,
        declaredOutputPath: '/usr/bin/true',
        outputBefore: null,
        outputAfter: { exists: true, isFile: true, sha256: trueSha, sizeBytes: trueSize },
      },
      buildOutput: {
        exitCode: 0,
        signal: null,
        timedOut: false,
        spawnError: null,
        summary: 'No build was executed by this capture helper',
      },
      trustBoundary: {
        kind: TRUST_BOUNDARY_KINDS.OPERATOR_ASSERTED_LOCAL_RECEIPT,
        captureMode: RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL,
        cryptographicallySigned: false,
        eligibleForFinal: false,
      },
    };

    const nonFinalCheck = validateCliBuildReceipt(craftedReceipt, {
      expectedCliSha256: trueSha,
      expectedCliSizeBytes: trueSize,
      expectedSourceSha: craftedReceipt.sourceSha,
      expectedToolchainManifestSha256: 'a'.repeat(64),
    });
    assert.equal(nonFinalCheck.ok, false);
    assert.ok(
      nonFinalCheck.errors.some((e) => e.includes('missing or invalid toolchain.manifestSha256')),
      `Expected missing manifest digest error, got: ${nonFinalCheck.errors.join('; ')}`
    );

    const finalCheck = validateCliBuildReceipt(craftedReceipt, {
      expectedCliSha256: trueSha,
      expectedCliSizeBytes: trueSize,
      expectedSourceSha: craftedReceipt.sourceSha,
      expectedToolchainManifestSha256: 'a'.repeat(64),
      requireFinal: true,
    });
    assert.equal(finalCheck.ok, false);
    assert.ok(finalCheck.errors.some((e) => e.includes('--require-final rejects captureMode')));
    assert.ok(finalCheck.errors.some((e) => e.includes('toolchain.compilerExecutables')));
  });

  test('observed captureCliBuild executes structured argv without shell interpolation, captures full provenance, and supports incremental unchanged binary', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-obs-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      const outReceiptPath = join(workDir, 'receipts/observed.json');
      const argDumpPath = join(workDir, 'received-argv.json');
      const injectionMarker = join(workDir, 'shell-injection-must-not-exist');
      const literalMetacharArg = `safe; touch ${injectionMarker} && echo pwned`;

      const res = await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [
          process.execPath,
          env.buildScriptPath,
          '--out',
          env.cliOutPath,
          '--dump-args',
          argDumpPath,
          '--literal',
          literalMetacharArg,
        ],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        expectedSourceSha: env.headSha,
        toolchainManifestPath: env.tcManifestPath,
        compilerBins: [
          { role: 'lean', path: env.leanBin },
          { role: 'emcc', path: env.emccBin },
        ],
        taskDir: join(workDir, 'capture-work'),
        outPath: outReceiptPath,
      });

      assert.equal(res.ok, true);
      assert.ok(existsSync(outReceiptPath));
      assert.equal(existsSync(injectionMarker), false, 'Shell metacharacters must never execute in a shell');
      const dumpedArgs = JSON.parse(readFileSync(argDumpPath, 'utf8'));
      assert.ok(dumpedArgs.includes(literalMetacharArg), 'Literal metacharacter arg must be forwarded intact');

      const r = res.receipt;
      assert.equal(r.schemaVersion, CLI_RECEIPT_SCHEMA_VERSION);
      assert.equal(r.captureMode, RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE);
      assert.equal(r.sourceSha, env.headSha);
      assert.equal(r.sourceTreeDirty, false);
      assert.equal(r.sourceInputs.changedDuringBuild, false);
      assert.equal(r.sourceInputs.before.inputTreeSha256, r.sourceInputs.after.inputTreeSha256);
      assert.equal(r.buildObservation.observedByHarness, true);
      assert.equal(r.buildObservation.shellInterpolationUsed, false);
      assert.equal(r.buildObservation.outputExistedBefore, false);
      assert.equal(r.buildObservation.outputAfter.exists, true);
      assert.equal(r.buildOutput.exitCode, 0);
      assert.ok(r.buildOutput.stdoutBytes > 0);
      assert.ok(r.buildOutput.stderrBytes > 0);
      assert.equal(r.toolchain.manifestSha256, env.tcManifestSha256);
      assert.equal(r.toolchain.compilerExecutables.length, 2);
      assert.equal(r.trustBoundary.kind, TRUST_BOUNDARY_KINDS.OBSERVED_LOCAL_BUILD_RECEIPT);
      assert.equal(r.trustBoundary.cryptographicallySigned, false);
      assert.equal(r.trustBoundary.eligibleForFinal, true);
      assert.ok(Array.isArray(r.trustBoundary.trustedAssumptions) && r.trustBoundary.trustedAssumptions.length >= 3);
      assert.ok(Array.isArray(r.trustBoundary.doesNotProve) && r.trustBoundary.doesNotProve.length >= 3);

      // Strict final validation + log file verification succeeds
      const check = validateCliBuildReceipt(r, {
        expectedCliSha256: sha256File(env.cliOutPath),
        expectedCliSizeBytes: statSync(env.cliOutPath).size,
        expectedSourceSha: env.headSha,
        expectedToolchainManifestSha256: env.tcManifestSha256,
        requireFinal: true,
        verifyLogFiles: true,
      });
      assert.equal(check.ok, true, `Unexpected validation errors: ${check.errors.join('; ')}`);

      // Incremental build that exits 0 with identical binary digest MUST succeed
      const incReceiptPath = join(workDir, 'receipts/incremental.json');
      const incRes = await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath, '--mode', 'incremental-unchanged'],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'capture-work-inc'),
        outPath: incReceiptPath,
      });
      assert.equal(incRes.ok, true);
      assert.equal(incRes.receipt.buildObservation.outputExistedBefore, true);
      assert.equal(incRes.receipt.buildObservation.outputDigestChanged, false);
      assert.equal(incRes.receipt.cliSha256, r.cliSha256);

      const incBinding = verifyCliBinding({
        cliPath: env.cliOutPath,
        sourceSha: env.headSha,
        cliReceiptPath: incReceiptPath,
        toolchainManifestSha256: env.tcManifestSha256,
        repoDir: env.repoDir,
        requireFinal: true,
      });
      assert.equal(incBinding.sourceBindingMode, SOURCE_BINDING_MODES.EXACT_COMMIT);
      assert.equal(incBinding.trustBoundary.eligibleForFinal, true);
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('input-closure reuse allows unrelated doc commits while preserving cliSourceSha, and rejects CLI source edits', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-reuse-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      const receiptPath = join(workDir, 'receipt-commit-a.json');
      const commitA = env.headSha;

      await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'capture-work'),
        outPath: receiptPath,
      });

      // Commit B: change ONLY docs/notes.md (outside CLI input closure)
      writeFileSync(join(env.repoDir, 'docs/notes.md'), '# doc updated after cli build\n', 'utf8');
      env.runGit('add', 'docs/notes.md');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'docs only');
      const commitB = env.runGit('rev-parse', 'HEAD');
      assert.notEqual(commitB, commitA);

      // Without allowInputClosureReuse, commit B fails closed
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitB,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: false,
            requireFinal: true,
          }),
        /source SHA mismatch/
      );

      // With allowInputClosureReuse + live repoDir, commit B succeeds and preserves cliSourceSha=commitA
      const reused = verifyCliBinding({
        cliPath: env.cliOutPath,
        sourceSha: commitB,
        cliReceiptPath: receiptPath,
        toolchainManifestSha256: env.tcManifestSha256,
        repoDir: env.repoDir,
        allowInputClosureReuse: true,
        requireFinal: true,
      });
      assert.equal(reused.sourceBindingMode, SOURCE_BINDING_MODES.EXACT_INPUT_CLOSURE_REUSE);
      assert.equal(reused.sourceSha, commitB);
      assert.equal(reused.cliSourceSha, commitA);
      assert.equal(reused.receipt.sourceSha, commitA);

      // Uncommitted edit inside CLI input closure MUST fail closed
      writeFileSync(join(env.repoDir, 'packages/lakeport-cli/src/Main.lean'), '-- modified cli v2\n', 'utf8');
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitB,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: true,
            requireFinal: true,
          }),
        /uncommitted dirty files/
      );

      // Commit C: committed change inside CLI input closure MUST fail reuse
      env.runGit('add', 'packages/lakeport-cli/src/Main.lean');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'cli change');
      const commitC = env.runGit('rev-parse', 'HEAD');
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitC,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: true,
            requireFinal: true,
          }),
        /did not match clean receipt input closure/
      );
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('NEGATIVE: failing build command, missing output binary, mid-build source mutation, and tampered/corrupt logs fail closed', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-neg-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);

      // 1. Failing command (exit 7) fails closed, preserves exitCode=7, does not write admissible receipt
      const failReceiptOut = join(workDir, 'fail-receipt.json');
      let failErr = null;
      try {
        await captureCliBuild({
          sourceRoot: env.repoDir,
          buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath, '--mode', 'fail'],
          declaredOutputPath: env.cliOutPath,
          inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
          toolchainManifestPath: env.tcManifestPath,
          taskDir: join(workDir, 'work-fail'),
          outPath: failReceiptOut,
          writeFailedReceipt: true,
        });
      } catch (err) {
        failErr = err;
      }
      assert.ok(failErr && failErr.captureFailure);
      assert.equal(existsSync(failReceiptOut), false, 'Admissible receipt path must NOT be written on failure');
      assert.equal(failErr.receipt.buildOutput.exitCode, 7);
      assert.ok(failErr.failedReceiptPath && existsSync(failErr.failedReceiptPath));
      const failedValidation = validateCliBuildReceipt(failErr.receipt, { requireFinal: true });
      assert.equal(failedValidation.ok, false);
      assert.ok(failedValidation.errors.some((e) => e.includes('buildOutput.exitCode must be integer 0 (got 7)')));

      // 2. Exit 0 without producing declared output binary fails closed
      const missingOutPath = join(workDir, 'never-created-bin');
      await assert.rejects(
        () =>
          captureCliBuild({
            sourceRoot: env.repoDir,
            buildArgv: [process.execPath, env.buildScriptPath, '--out', missingOutPath, '--mode', 'missing-output'],
            declaredOutputPath: missingOutPath,
            inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
            toolchainManifestPath: env.tcManifestPath,
            taskDir: join(workDir, 'work-missing'),
            outPath: join(workDir, 'missing-receipt.json'),
          }),
        /declared CLI output missing/
      );

      // 3. Mismatched --source-sha vs repo HEAD fails closed before spawn
      await assert.rejects(
        () =>
          captureCliBuild({
            sourceRoot: env.repoDir,
            buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
            declaredOutputPath: env.cliOutPath,
            inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
            expectedSourceSha: '0'.repeat(40),
            toolchainManifestPath: env.tcManifestPath,
            taskDir: join(workDir, 'work-sha'),
            outPath: join(workDir, 'sha-receipt.json'),
          }),
        /Source revision mismatch/
      );

      // 4. Source modified during build fails closed with changedDuringBuild=true
      let mutErr = null;
      try {
        await captureCliBuild({
          sourceRoot: env.repoDir,
          buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath, '--mode', 'mutate-source'],
          declaredOutputPath: env.cliOutPath,
          inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
          toolchainManifestPath: env.tcManifestPath,
          taskDir: join(workDir, 'work-mutate'),
          outPath: join(workDir, 'mutate-receipt.json'),
        });
      } catch (err) {
        mutErr = err;
      }
      assert.ok(mutErr && mutErr.captureFailure);
      assert.equal(mutErr.receipt.sourceInputs.changedDuringBuild, true);
      assert.match(mutErr.message, /source inputs changed during build capture/);
      // Restore repo clean state for next check
      env.runGit('checkout', '--', 'packages/lakeport-cli/src/Main.lean');

      // 5. Missing and corrupt JSON build logs fail closed in importBuildLog
      assert.throws(() => importBuildLog(join(workDir, 'does-not-exist.log')), /Build log file not found/);
      const corruptJsonLog = join(workDir, 'corrupt-build.json');
      writeFileSync(corruptJsonLog, '{not valid json', 'utf8');
      assert.throws(() => importBuildLog(corruptJsonLog), /Corrupt structured build log JSON/);

      // 6. Post-capture log tampering caught by verifyLogFiles=true
      const goodOut = join(workDir, 'good-receipt.json');
      const goodRes = await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'work-tamper'),
        outPath: goodOut,
      });
      writeFileSync(goodRes.receipt.buildOutput.logPath, 'tampered log content\n', 'utf8');
      const tamperCheck = validateCliBuildReceipt(goodRes.receipt, {
        expectedCliSha256: goodRes.receipt.cliSha256,
        expectedCliSizeBytes: goodRes.receipt.cliSizeBytes,
        expectedSourceSha: env.headSha,
        expectedToolchainManifestSha256: env.tcManifestSha256,
        requireFinal: true,
        verifyLogFiles: true,
      });
      assert.equal(tamperCheck.ok, false);
      assert.ok(
        tamperCheck.errors.some((e) => e.includes('corrupt or modified build log') && e.includes('combinedLogSha256')),
        `Expected corrupt log error, got: ${tamperCheck.errors.join('; ')}`
      );
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('immutable bound CLI snapshot (0o555), clean cold_build passing --require-final, and mid-run replacement fail-closed', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-run-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      const obsReceiptPath = join(workDir, 'observed-receipt.json');
      const cap = await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'capture-work'),
        outPath: obsReceiptPath,
      });

      // Verify immutable bound CLI copy permissions & integrity helper directly
      const snap = createImmutableBoundCliCopy({
        cliPath: env.cliOutPath,
        expectedCliSha256: cap.receipt.cliSha256,
        expectedCliSizeBytes: cap.receipt.cliSizeBytes,
        taskDir: join(workDir, 'snap-task'),
        runLabel: 'unit-snap',
      });
      const snapMode = statSync(snap.snapshotPath).mode & 0o777;
      assert.equal(snapMode, 0o555, 'Immutable bound CLI copy must be read-only executable (0555)');
      const okInt = verifyBoundCliIntegrity({
        originalCliPath: env.cliOutPath,
        executionCliPath: snap.snapshotPath,
        expectedCliSha256: cap.receipt.cliSha256,
        expectedCliSizeBytes: cap.receipt.cliSizeBytes,
      });
      assert.equal(okInt.ok, true);
      snap.cleanup();

      // Clean cold_build run with observed receipt MUST pass validateRunDir(..., { requireFinal: true })
      const cleanOutDir = join(workDir, 'run-clean-out');
      const cleanRes = await runBenchmarkMatrix({
        cliPath: env.cliOutPath,
        cliReceiptPath: obsReceiptPath,
        projectDir: SAMPLE_APP,
        sourceSha: env.headSha,
        repoDir: env.repoDir,
        toolchainManifestPath: env.tcManifestPath,
        cachePolicy: 'cold-project',
        taskDir: join(workDir, 'run-clean-task'),
        outDir: cleanOutDir,
        target: 'web',
        profile: 'dev',
        classes: ['cold_build'],
        buildRepeats: 2,
        editSamples: 0,
        minMemGiB: 1,
        minDiskGiB: 1,
        requireObservedCapture: true,
      });
      assert.equal(cleanRes.manifest.cliIntegrity.cliUnmodifiedDuringRun, true);
      assert.equal(cleanRes.manifest.cliIntegrity.midRunReplacementDetected, false);
      assert.equal(cleanRes.manifest.cliIntegrity.snapshotUsed, true);
      const finalVal = validateRunDir(cleanOutDir, { requireFinal: true, minBuildRepeats: 2 });
      assert.equal(finalVal.ok, true, `Expected final valid run, got errors: ${finalVal.errors.join('; ')}`);

      // Same build run using a manual operator-asserted receipt MUST FAIL validateRunDir --require-final
      const manualReceiptPath = join(workDir, 'manual-receipt.json');
      const manualReceipt = createCliBuildReceipt({
        cliPath: env.cliOutPath,
        sourceRoot: env.repoDir,
        sourceSha: env.headSha,
        sourceTreeDirty: false,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchain: {
          compiler: 'lean 4.35.0 + emcc 3.1.44',
          manifestPath: env.tcManifestPath,
          manifestSha256: env.tcManifestSha256,
        },
        buildCommand: [process.execPath, env.buildScriptPath],
        buildOutput: { exitCode: 0, summary: 'Operator-asserted manual receipt' },
      });
      writeFileSync(manualReceiptPath, JSON.stringify(manualReceipt, null, 2), 'utf8');

      const manualOutDir = join(workDir, 'run-manual-out');
      await runBenchmarkMatrix({
        cliPath: env.cliOutPath,
        cliReceiptPath: manualReceiptPath,
        projectDir: SAMPLE_APP,
        sourceSha: env.headSha,
        repoDir: env.repoDir,
        toolchainManifestPath: env.tcManifestPath,
        cachePolicy: 'cold-project',
        taskDir: join(workDir, 'run-manual-task'),
        outDir: manualOutDir,
        target: 'web',
        profile: 'dev',
        classes: ['cold_build'],
        buildRepeats: 2,
        editSamples: 0,
        minMemGiB: 1,
        minDiskGiB: 1,
      });
      const manualSmokeVal = validateRunDir(manualOutDir, { requireFinal: false, minBuildRepeats: 2 });
      assert.equal(manualSmokeVal.ok, true, `Manual smoke run should validate non-final: ${manualSmokeVal.errors.join('; ')}`);
      const manualFinalVal = validateRunDir(manualOutDir, { requireFinal: true, minBuildRepeats: 2 });
      assert.equal(manualFinalVal.ok, false);
      assert.ok(manualFinalVal.errors.some((e) => e.includes('--require-final rejects captureMode')));

      // Mid-run binary replacement during cold_build repeat 0 MUST fail closed on repeat 1 revalidation
      const prevSabotage = process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
      process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = env.cliOutPath;
      try {
        await assert.rejects(
          () =>
            runBenchmarkMatrix({
              cliPath: env.cliOutPath,
              cliReceiptPath: obsReceiptPath,
              projectDir: SAMPLE_APP,
              sourceSha: env.headSha,
              repoDir: env.repoDir,
              toolchainManifestPath: env.tcManifestPath,
              cachePolicy: 'cold-project',
              taskDir: join(workDir, 'run-sabotage-task'),
              outDir: join(workDir, 'run-sabotage-out'),
              target: 'web',
              profile: 'dev',
              classes: ['cold_build'],
              buildRepeats: 2,
              editSamples: 0,
              minMemGiB: 1,
              minDiskGiB: 1,
            }),
          /mid_run_cli_replacement/
        );
      } finally {
        if (prevSabotage === undefined) delete process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
        else process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = prevSabotage;
      }

      // Validator also independently rejects cliIntegrity.midRunReplacementDetected=true
      const cleanRecords = readFileSync(join(cleanOutDir, 'samples.jsonl'), 'utf8')
        .trim()
        .split(/\r?\n/)
        .filter(Boolean)
        .map((line) => JSON.parse(line));
      const badIntVal = validateRunData({
        manifest: {
          ...cleanRes.manifest,
          cliIntegrity: {
            ...cleanRes.manifest.cliIntegrity,
            cliUnmodifiedDuringRun: false,
            midRunReplacementDetected: true,
          },
        },
        records: cleanRecords,
        requireFinal: true,
        minBuildRepeats: 2,
      });
      assert.equal(badIntVal.ok, false);
      assert.ok(badIntVal.errors.some((e) => e.includes('mid_run_cli_replacement detected')));
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('CLI entrypoint: capture-build & hardened record-receipt enforce structured argv, explicit exit code, and git HEAD match', () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-cli-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      const cliReceiptOut = join(workDir, 'cli-captured.json');

      // 1. capture-build via CLI with `-- <cmd> <args...>` succeeds
      const capStdout = execFileSync(
        process.execPath,
        [
          RUN_BENCHMARK_BIN,
          'capture-build',
          '--repo-dir',
          env.repoDir,
          '--cli',
          env.cliOutPath,
          '--input-path',
          'packages/lakeport-cli/build.sh',
          '--input-path',
          'packages/lakeport-cli/c',
          '--input-path',
          'packages/lakeport-cli/src',
          '--toolchain-manifest',
          env.tcManifestPath,
          '--compiler-bin',
          `lean=${env.leanBin}`,
          '--compiler-bin',
          `emcc=${env.emccBin}`,
          '--task-dir',
          join(workDir, 'cli-cap-work'),
          '--out',
          cliReceiptOut,
          '--',
          process.execPath,
          env.buildScriptPath,
          '--out',
          env.cliOutPath,
        ],
        { encoding: 'utf8' }
      );
      const parsedCap = JSON.parse(capStdout);
      assert.equal(parsedCap.ok, true);
      assert.equal(parsedCap.receipt.captureMode, RECEIPT_CAPTURE_MODES.OBSERVED_BUILD_CAPTURE);

      // 2. capture-build rejects shell-string --build-cmd
      assert.throws(() => {
        execFileSync(
          process.execPath,
          [
            RUN_BENCHMARK_BIN,
            'capture-build',
            '--repo-dir',
            env.repoDir,
            '--cli',
            env.cliOutPath,
            '--build-cmd',
            'bash packages/lakeport-cli/build.sh',
            '--toolchain-manifest',
            env.tcManifestPath,
            '--out',
            join(workDir, 'rejected.json'),
          ],
          { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
        );
      }, /rejects shell-string --build-cmd/);

      // 3. record-receipt rejects missing --exit-code
      assert.throws(() => {
        execFileSync(
          process.execPath,
          [
            RUN_BENCHMARK_BIN,
            'record-receipt',
            '--repo-dir',
            env.repoDir,
            '--cli',
            env.cliOutPath,
            '--source-sha',
            env.headSha,
            '--input-path',
            'packages/lakeport-cli/src',
            '--build-output',
            'manual',
            '--out',
            join(workDir, 'manual-no-exit.json'),
            '--',
            'bash',
            'packages/lakeport-cli/build.sh',
          ],
          { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
        );
      }, /--exit-code requires an explicit integer value/);

      // 4. record-receipt rejects mismatched --source-sha vs repo HEAD
      assert.throws(() => {
        execFileSync(
          process.execPath,
          [
            RUN_BENCHMARK_BIN,
            'record-receipt',
            '--repo-dir',
            env.repoDir,
            '--cli',
            env.cliOutPath,
            '--source-sha',
            'deadbeefdeadbeefdeadbeefdeadbeefdeadbeef',
            '--exit-code',
            '0',
            '--input-path',
            'packages/lakeport-cli/src',
            '--build-output',
            'manual',
            '--out',
            join(workDir, 'manual-bad-sha.json'),
            '--',
            'bash',
            'packages/lakeport-cli/build.sh',
          ],
          { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
        );
      }, /Source revision mismatch/);

      // 5. record-receipt rejects missing --build-log
      assert.throws(() => {
        execFileSync(
          process.execPath,
          [
            RUN_BENCHMARK_BIN,
            'record-receipt',
            '--repo-dir',
            env.repoDir,
            '--cli',
            env.cliOutPath,
            '--source-sha',
            env.headSha,
            '--exit-code',
            '0',
            '--input-path',
            'packages/lakeport-cli/src',
            '--build-log',
            join(workDir, 'missing.log'),
            '--out',
            join(workDir, 'manual-missing-log.json'),
            '--',
            'bash',
            'packages/lakeport-cli/build.sh',
          ],
          { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
        );
      }, /Build log file not found/);

      // 6. Valid manual record-receipt succeeds with explicit operator-asserted warning
      const validLogPath = join(workDir, 'existing-build.log');
      writeFileSync(validLogPath, 'previous build succeeded\n', 'utf8');
      const manualOutPath = join(workDir, 'manual-ok.json');
      const manualStdout = execFileSync(
        process.execPath,
        [
          RUN_BENCHMARK_BIN,
          'record-receipt',
          '--repo-dir',
          env.repoDir,
          '--cli',
          env.cliOutPath,
          '--source-sha',
          env.headSha,
          '--exit-code',
          '0',
          '--input-path',
          'packages/lakeport-cli/src',
          '--toolchain-manifest',
          env.tcManifestPath,
          '--build-log',
          validLogPath,
          '--out',
          manualOutPath,
          '--',
          'bash',
          'packages/lakeport-cli/build.sh',
        ],
        { encoding: 'utf8' }
      );
      const parsedManual = JSON.parse(manualStdout);
      assert.equal(parsedManual.ok, true);
      assert.match(parsedManual.warning, /operator-asserted-manual/);
      assert.equal(parsedManual.receipt.captureMode, RECEIPT_CAPTURE_MODES.OPERATOR_ASSERTED_MANUAL);
      assert.equal(parsedManual.receipt.trustBoundary.eligibleForFinal, false);

      // 7. Legacy v1 receipt in run manifest fails validator with migration guidance
      const legacyVal = validateRunData({
        manifest: {
          schemaVersion: HARNESS_SCHEMA_VERSION,
          target: 'web',
          cli: {
            cliPath: env.cliOutPath,
            cliSha256: parsedCap.receipt.cliSha256,
            cliSizeBytes: parsedCap.receipt.cliSizeBytes,
            sourceSha: env.headSha,
            cliSourceSha: env.headSha,
            evidenceClass: EVIDENCE_CLASSES.LAKEPORT_MEASURED,
            isLakeportTiming: true,
            receipt: {
              schemaVersion: 'lakeport-cli-build-receipt/1',
              cliPath: env.cliOutPath,
              sourceSha: env.headSha,
            },
            trustBoundary: {
              kind: 'local-unsigned-build-receipt',
              cryptographicallySigned: false,
            },
          },
          cachePolicy: 'cold-project',
          coldDefinition: 'cold',
          requestedClasses: ['cold_build'],
          editSamples: 0,
          buildRepeats: 1,
          sourceTreeUnmodified: true,
        },
        records: [
          {
            className: 'cold_build',
            sampleIndex: 0,
            cachePolicy: 'cold-project',
            outcome: 'ok',
            exitCode: 0,
            timedOut: false,
            totalWallMs: 50,
            resources: { peakRssBytes: 1024 },
            cache: { leanHits: 0, leanSharedHits: 0, leanMisses: 1, objHits: 0, objSharedHits: 0, objMisses: 1 },
            synthetic: false,
            backfilled: false,
          },
        ],
        requireFinal: true,
        minBuildRepeats: 1,
      });
      assert.equal(legacyVal.ok, false);
      assert.ok(legacyVal.errors.some((e) => e.includes('lakeport-cli-build-receipt/1') && e.includes('capture-build')));
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('execution binding after immutable CLI copy pins LAKEPORT_REPO, selected LAKEPORT_CLI_DIR, LAKEPORT_TOOLCHAIN_CONFIG, EMCC_CORES, and strips hostile ambient env', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-envbind-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      // Add runtime assets so selectedRepoDir has packages/lakeport-cli/web-runtime
      mkdirSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime'), { recursive: true });
      mkdirSync(join(env.repoDir, 'packages/lakeport-web/host'), { recursive: true });
      writeFileSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs'), '// runtime v1\n', 'utf8');
      writeFileSync(join(env.repoDir, 'packages/lakeport-web/host/lakeport_runtime.c'), '/* c v1 */\n', 'utf8');

      // Patch synthetic build script to dump the executed CLI's received env to a file
      const envDumpPath = join(workDir, 'child-received-env.json');
      const patchedBuild = readFileSync(env.buildScriptPath, 'utf8').replace(
        "console.log('synthetic lakeport build ok');",
        `writeFileSync(${JSON.stringify(envDumpPath)}, JSON.stringify({
    LAKEPORT_REPO: process.env.LAKEPORT_REPO ?? null,
    LAKEPORT_CLI_DIR: process.env.LAKEPORT_CLI_DIR ?? null,
    LAKEPORT_TOOLCHAIN_CONFIG: process.env.LAKEPORT_TOOLCHAIN_CONFIG ?? null,
    EMCC_CORES: process.env.EMCC_CORES ?? null,
    LAKEPORT_S3_TASK_CACHE: process.env.LAKEPORT_S3_TASK_CACHE ?? null,
    LAKEPORT_WEBRT_DIR: process.env.LAKEPORT_WEBRT_DIR ?? null,
    XDG_CACHE_HOME: process.env.XDG_CACHE_HOME ?? null,
  }), 'utf8');
  console.log('synthetic lakeport build ok');`
      );
      writeFileSync(env.buildScriptPath, patchedBuild, { mode: 0o755 });
      env.runGit('add', '.');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'add runtime assets & env dump');
      const commitSha = env.runGit('rev-parse', 'HEAD');

      const receiptPath = join(workDir, 'obs-receipt.json');
      const cap = await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'cap-work'),
        outPath: receiptPath,
      });
      assert.equal(cap.ok, true);
      assert.ok(cap.receipt.runtimeAssets && /^[0-9a-f]{64}$/.test(cap.receipt.runtimeAssets.before.treeSha256));

      // Verify createImmutableBoundCliCopy prefers selectedRepoDir/packages/lakeport-cli over old CLI sibling dir
      const decoyRepo = join(workDir, 'decoy-old-repo');
      mkdirSync(join(decoyRepo, 'packages/lakeport-cli/web-runtime'), { recursive: true });
      mkdirSync(join(decoyRepo, 'packages/lakeport-cli/bin'), { recursive: true });
      const decoyCliPath = join(decoyRepo, 'packages/lakeport-cli/bin/lakeport');
      writeFileSync(decoyCliPath, readFileSync(env.cliOutPath), { mode: 0o755 });

      const snap = createImmutableBoundCliCopy({
        cliPath: decoyCliPath,
        expectedCliSha256: cap.receipt.cliSha256,
        expectedCliSizeBytes: cap.receipt.cliSizeBytes,
        selectedRepoDir: env.repoDir,
        taskDir: join(workDir, 'snap-work'),
        runLabel: 'prefer-selected-repo',
      });
      assert.equal(snap.cliDirEnv, join(env.repoDir, 'packages/lakeport-cli'));
      assert.equal(snap.cliDirSource, 'selected-repo-dir');
      snap.cleanup();

      // Inject hostile ambient env vars into process.env and run cold_build via immutable CLI copy
      const hostileKeys = {
        LAKEPORT_REPO: '/tmp/hostile-ambient-repo',
        LAKEPORT_CLI_DIR: '/tmp/hostile-ambient-cli-dir',
        LAKEPORT_TOOLCHAIN_CONFIG: '/tmp/hostile-ambient-toolchain.json',
        EMCC_CORES: '99',
        LAKEPORT_S3_TASK_CACHE: '/tmp/hostile-s3',
        LAKEPORT_WEBRT_DIR: '/tmp/hostile-webrt',
        XDG_CACHE_HOME: join(workDir, 'preserved-xdg-cache'),
      };
      const prevEnv = {};
      for (const [k, v] of Object.entries(hostileKeys)) {
        prevEnv[k] = process.env[k];
        process.env[k] = v;
      }

      try {
        // Direct unit check on buildChildEnv sanitization
        const cleanEnv = buildChildEnv({
          cachePolicy: 'cold-project',
          taskDir: join(workDir, 'child-env-task'),
          maxJobs: 1,
          runLabel: 'unit',
        });
        assert.equal(cleanEnv.LAKEPORT_REPO, undefined);
        assert.equal(cleanEnv.LAKEPORT_CLI_DIR, undefined);
        assert.equal(cleanEnv.LAKEPORT_TOOLCHAIN_CONFIG, undefined);
        assert.equal(cleanEnv.LAKEPORT_S3_TASK_CACHE, undefined);
        assert.equal(cleanEnv.LAKEPORT_WEBRT_DIR, undefined);
        assert.equal(cleanEnv.EMCC_CORES, '1');
        assert.equal(cleanEnv.XDG_CACHE_HOME, hostileKeys.XDG_CACHE_HOME);

        // Full runner execution with hostile ambient env present
        const outDir = join(workDir, 'run-envbind-out');
        const res = await runBenchmarkMatrix({
          cliPath: env.cliOutPath,
          cliReceiptPath: receiptPath,
          projectDir: SAMPLE_APP,
          sourceSha: commitSha,
          repoDir: env.repoDir,
          toolchainManifestPath: env.tcManifestPath,
          cachePolicy: 'cold-project',
          taskDir: join(workDir, 'run-envbind-task'),
          outDir,
          target: 'web',
          profile: 'dev',
          classes: ['cold_build'],
          buildRepeats: 1,
          editSamples: 0,
          maxJobs: 1,
          minMemGiB: 1,
          minDiskGiB: 1,
          requireObservedCapture: true,
        });

        assert.ok(existsSync(envDumpPath), 'Executed immutable CLI copy must have run and written env dump');
        const dumped = JSON.parse(readFileSync(envDumpPath, 'utf8'));
        assert.equal(dumped.LAKEPORT_REPO, env.repoDir);
        assert.equal(dumped.LAKEPORT_CLI_DIR, join(env.repoDir, 'packages/lakeport-cli'));
        assert.equal(dumped.LAKEPORT_TOOLCHAIN_CONFIG, env.tcManifestPath);
        assert.equal(dumped.EMCC_CORES, '1');
        assert.equal(dumped.LAKEPORT_S3_TASK_CACHE, null);
        assert.equal(dumped.LAKEPORT_WEBRT_DIR, null);
        assert.equal(dumped.XDG_CACHE_HOME, hostileKeys.XDG_CACHE_HOME);
        assert.equal(res.manifest.executionBinding.envVars.LAKEPORT_REPO, env.repoDir);
        assert.equal(res.manifest.executionBinding.envVars.LAKEPORT_CLI_DIR, join(env.repoDir, 'packages/lakeport-cli'));
        assert.equal(res.manifest.executionBinding.envVars.LAKEPORT_TOOLCHAIN_CONFIG, env.tcManifestPath);
        assert.equal(res.manifest.cliIntegrity.toolchainManifestUnmodifiedDuringRun, true);
        assert.equal(res.manifest.cliIntegrity.runtimeAssetsUnmodifiedDuringRun, true);

        const finalVal = validateRunDir(outDir, { requireFinal: true, minBuildRepeats: 1 });
        assert.equal(finalVal.ok, true, `Expected clean final validation, got: ${finalVal.errors.join('; ')}`);
      } finally {
        for (const [k, v] of Object.entries(prevEnv)) {
          if (v === undefined) delete process.env[k];
          else process.env[k] = v;
        }
      }
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('runtime-asset hash binding rejects silent drift, admits explicit diagnostic drift (non-final only), and preserves cliSourceSha', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-radrift-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      mkdirSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime'), { recursive: true });
      mkdirSync(join(env.repoDir, 'packages/lakeport-web/host'), { recursive: true });
      writeFileSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs'), '// boot v1\n', 'utf8');
      writeFileSync(join(env.repoDir, 'packages/lakeport-web/host/lakeport_runtime.c'), '/* c v1 */\n', 'utf8');
      env.runGit('add', '.');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'runtime v1');
      const commitA = env.runGit('rev-parse', 'HEAD');

      const receiptPath = join(workDir, 'receipt-commit-a.json');
      await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'cap-work'),
        outPath: receiptPath,
      });

      // Commit B modifies ONLY web-runtime/boot.mjs (CLI input closure identical, runtime assets changed)
      writeFileSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs'), '// boot v2 changed\n', 'utf8');
      env.runGit('add', 'packages/lakeport-cli/web-runtime/boot.mjs');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'runtime v2');
      const commitB = env.runGit('rev-parse', 'HEAD');

      // 1. Default (allowRuntimeAssetDrift=false) REJECTS changed runtime assets even with allowInputClosureReuse
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitB,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: true,
            allowRuntimeAssetDrift: false,
            requireFinal: false,
          }),
        /runtime assets digest mismatch/
      );

      // 2. --require-final ALWAYS rejects runtime-asset drift even with allowRuntimeAssetDrift=true
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitB,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: true,
            allowRuntimeAssetDrift: true,
            requireFinal: true,
          }),
        /runtime assets digest mismatch|--require-final/
      );

      // 3. Diagnostic non-final opt-in admits explicit drift, preserves cliSourceSha=commitA, marks eligibleForFinal=false
      const driftBinding = verifyCliBinding({
        cliPath: env.cliOutPath,
        sourceSha: commitB,
        cliReceiptPath: receiptPath,
        toolchainManifestSha256: env.tcManifestSha256,
        repoDir: env.repoDir,
        allowInputClosureReuse: true,
        allowRuntimeAssetDrift: true,
        requireFinal: false,
      });
      assert.equal(driftBinding.sourceBindingMode, SOURCE_BINDING_MODES.EXACT_INPUT_CLOSURE_REUSE);
      assert.equal(driftBinding.runtimeAssetBindingMode, RUNTIME_ASSET_BINDING_MODES.EXPLICIT_DRIFT_DIAGNOSTIC);
      assert.equal(driftBinding.runtimeAssetsDrift, true);
      assert.equal(driftBinding.trustBoundary.eligibleForFinal, false);
      assert.equal(driftBinding.sourceSha, commitB);
      assert.equal(driftBinding.cliSourceSha, commitA);

      // 4. End-to-end diagnostic run validates non-final with warning, and FAILS --require-final
      const driftOutDir = join(workDir, 'run-drift-out');
      await runBenchmarkMatrix({
        cliPath: env.cliOutPath,
        cliReceiptPath: receiptPath,
        projectDir: SAMPLE_APP,
        sourceSha: commitB,
        repoDir: env.repoDir,
        allowInputClosureReuse: true,
        allowRuntimeAssetDrift: true,
        toolchainManifestPath: env.tcManifestPath,
        cachePolicy: 'cold-project',
        taskDir: join(workDir, 'run-drift-task'),
        outDir: driftOutDir,
        target: 'web',
        profile: 'dev',
        classes: ['cold_build'],
        buildRepeats: 1,
        editSamples: 0,
        minMemGiB: 1,
        minDiskGiB: 1,
      });

      const nonFinalVal = validateRunDir(driftOutDir, { requireFinal: false, minBuildRepeats: 1 });
      assert.equal(nonFinalVal.ok, true, `Diagnostic drift run should pass non-final validation: ${nonFinalVal.errors.join('; ')}`);
      assert.ok(
        nonFinalVal.warnings.some((w) => w.includes('explicit-drift-diagnostic')),
        `Expected runtime-asset drift warning, got: ${nonFinalVal.warnings.join('; ')}`
      );

      const finalVal = validateRunDir(driftOutDir, { requireFinal: true, minBuildRepeats: 1 });
      assert.equal(finalVal.ok, false);
      assert.ok(
        finalVal.errors.some((e) => e.includes('runtime-asset drift') || e.includes('runtime assets mismatch')),
        `Expected --require-final rejection for runtime-asset drift, got: ${finalVal.errors.join('; ')}`
      );

      // 5. Uncommitted edit inside runtime assets fails closed even with allowRuntimeAssetDrift=true
      writeFileSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs'), '// dirty uncommitted\n', 'utf8');
      assert.throws(
        () =>
          verifyCliBinding({
            cliPath: env.cliOutPath,
            sourceSha: commitB,
            cliReceiptPath: receiptPath,
            toolchainManifestSha256: env.tcManifestSha256,
            repoDir: env.repoDir,
            allowInputClosureReuse: true,
            allowRuntimeAssetDrift: true,
            requireFinal: false,
          }),
        /Live runtime assets.*uncommitted dirty files/
      );
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });

  test('NEGATIVE: mid-run runtime-asset and toolchain-manifest tampering fail closed in revalidateCli and validateRunData', async () => {
    const workDir = join(DEFAULT_TASK_ROOT, `bench-prov-tamper-${process.pid}-${Date.now()}`);
    mkdirSync(workDir, { recursive: true });
    try {
      const env = setupSyntheticRepo(workDir);
      mkdirSync(join(env.repoDir, 'packages/lakeport-cli/web-runtime'), { recursive: true });
      const bootPath = join(env.repoDir, 'packages/lakeport-cli/web-runtime/boot.mjs');
      writeFileSync(bootPath, '// boot clean\n', 'utf8');
      env.runGit('add', '.');
      env.runGit('-c', 'user.name=Bench Test', '-c', 'user.email=bench@example.invalid', 'commit', '-m', 'add boot');
      const commitSha = env.runGit('rev-parse', 'HEAD');

      const receiptPath = join(workDir, 'obs-receipt.json');
      await captureCliBuild({
        sourceRoot: env.repoDir,
        buildArgv: [process.execPath, env.buildScriptPath, '--out', env.cliOutPath],
        declaredOutputPath: env.cliOutPath,
        inputPaths: ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'],
        toolchainManifestPath: env.tcManifestPath,
        taskDir: join(workDir, 'cap-work'),
        outPath: receiptPath,
      });

      // Sabotage runtime asset mid-run (during repeat 0 -> caught at repeat 1 revalidation)
      const prevSabotage = process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
      process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = bootPath;
      try {
        await assert.rejects(
          () =>
            runBenchmarkMatrix({
              cliPath: env.cliOutPath,
              cliReceiptPath: receiptPath,
              projectDir: SAMPLE_APP,
              sourceSha: commitSha,
              repoDir: env.repoDir,
              toolchainManifestPath: env.tcManifestPath,
              cachePolicy: 'cold-project',
              taskDir: join(workDir, 'run-ra-tamper-task'),
              outDir: join(workDir, 'run-ra-tamper-out'),
              target: 'web',
              profile: 'dev',
              classes: ['cold_build'],
              buildRepeats: 2,
              editSamples: 0,
              minMemGiB: 1,
              minDiskGiB: 1,
            }),
          /mid_run_runtime_assets_modified/
        );
      } finally {
        if (prevSabotage === undefined) delete process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
        else process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = prevSabotage;
      }

      // Restore boot.mjs and sabotage toolchain.json mid-run
      env.runGit('checkout', '--', 'packages/lakeport-cli/web-runtime/boot.mjs');
      process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = env.tcManifestPath;
      try {
        await assert.rejects(
          () =>
            runBenchmarkMatrix({
              cliPath: env.cliOutPath,
              cliReceiptPath: receiptPath,
              projectDir: SAMPLE_APP,
              sourceSha: commitSha,
              repoDir: env.repoDir,
              toolchainManifestPath: env.tcManifestPath,
              cachePolicy: 'cold-project',
              taskDir: join(workDir, 'run-tc-tamper-task'),
              outDir: join(workDir, 'run-tc-tamper-out'),
              target: 'web',
              profile: 'dev',
              classes: ['cold_build'],
              buildRepeats: 2,
              editSamples: 0,
              minMemGiB: 1,
              minDiskGiB: 1,
            }),
          /mid_run_toolchain_manifest_modified/
        );
      } finally {
        if (prevSabotage === undefined) delete process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH;
        else process.env.SYNTHETIC_SABOTAGE_REPLACE_PATH = prevSabotage;
      }
    } finally {
      rmSync(workDir, { recursive: true, force: true });
    }
  });
});
