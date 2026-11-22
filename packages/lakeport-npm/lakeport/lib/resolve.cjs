'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const SUPPORTED_TARGETS = Object.freeze({
  'linux-x64': {
    pkg: '@lakeport/cli-linux-x64',
    dirName: 'cli-linux-x64',
    exeExt: '',
    os: 'linux',
    cpu: 'x64',
  },
  'linux-arm64': {
    pkg: '@lakeport/cli-linux-arm64',
    dirName: 'cli-linux-arm64',
    exeExt: '',
    os: 'linux',
    cpu: 'arm64',
  },
  'darwin-arm64': {
    pkg: '@lakeport/cli-darwin-arm64',
    dirName: 'cli-darwin-arm64',
    exeExt: '',
    os: 'darwin',
    cpu: 'arm64',
  },
  'darwin-x64': {
    pkg: '@lakeport/cli-darwin-x64',
    dirName: 'cli-darwin-x64',
    exeExt: '',
    os: 'darwin',
    cpu: 'x64',
  },
  'win32-x64': {
    pkg: '@lakeport/cli-win32-x64',
    dirName: 'cli-win32-x64',
    exeExt: '.exe',
    os: 'win32',
    cpu: 'x64',
  },
});

const ZERO_SHA256 = '0'.repeat(64);
const HEX64_RE = /^[0-9a-f]{64}$/;

function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  hash.update(fs.readFileSync(filePath));
  return hash.digest('hex');
}

function isValidSha256(value) {
  if (typeof value !== 'string') return false;
  const norm = value.trim().toLowerCase();
  return HEX64_RE.test(norm) && norm !== ZERO_SHA256;
}

function getPlatformKey(platform = process.platform, arch = process.arch) {
  return `${platform}-${arch}`;
}

function detectLinuxLibc(platform = process.platform) {
  if (platform !== 'linux') return null;
  try {
    if (process.report && typeof process.report.getReport === 'function') {
      const rep = process.report.getReport();
      if (rep && rep.header && rep.header.glibcVersionRuntime) {
        return `glibc ${rep.header.glibcVersionRuntime}`;
      }
      return 'musl-or-non-glibc';
    }
  } catch {
    // ignore report errors
  }
  return null;
}

function formatFallbackDiagnostic(platformKey, targetInfo, reason) {
  const lines = [
    `Lakeport: unable to launch native CLI for ${platformKey}.`,
    `  Reason: ${reason}`,
  ];
  if (targetInfo) {
    lines.push(`  Expected package: ${targetInfo.pkg}`);
  }
  const libc = detectLinuxLibc(platformKey.split('-')[0]);
  if (libc === 'musl-or-non-glibc') {
    lines.push('  Note: Non-glibc Linux detected (e.g. Alpine/musl). Prebuilt Linux binaries target glibc.');
  }
  lines.push('');
  lines.push('How to fix:');
  if (targetInfo) {
    lines.push(`  1. Reinstall with optional dependencies enabled:`);
    lines.push(`       npm install --include=optional lakeport`);
    lines.push(`  2. Or install the standalone native binary directly:`);
    if (platformKey.startsWith('win32')) {
      lines.push(`       irm https://lakeport.dev/install.ps1 | iex`);
    } else {
      lines.push(`       curl -fsSL https://lakeport.dev/install.sh | sh`);
    }
    lines.push(`  3. Or point to a locally built CLI binary:`);
    lines.push(`       LAKEPORT_CLI_BIN=/path/to/lakeport lakeport --version`);
  } else {
    lines.push(`  Supported prebuilt platforms: ${Object.keys(SUPPORTED_TARGETS).join(', ')}`);
    lines.push(`  Build from source with Lean 4.35.0: packages/lakeport-cli/build.sh`);
  }
  return lines.join('\n');
}

function verifyBinaryChecksum(pkgRoot, relBinPath, binaryPath, opts = {}) {
  const checksumPath = path.join(pkgRoot, 'checksums.json');
  const skip = opts.skipChecksum === true || process.env.LAKEPORT_SKIP_CHECKSUM === '1';

  if (!fs.existsSync(checksumPath)) {
    if (skip) {
      return { verified: false, skipped: true, reason: 'checksums.json absent (skipped via LAKEPORT_SKIP_CHECKSUM=1)' };
    }
    throw new Error(`missing checksum manifest ${checksumPath}`);
  }

  let manifest;
  try {
    manifest = JSON.parse(fs.readFileSync(checksumPath, 'utf8'));
  } catch (err) {
    throw new Error(`invalid JSON in ${checksumPath}: ${err.message}`);
  }

  const filesMap = manifest && typeof manifest.files === 'object' ? manifest.files : null;
  const expectedRaw = filesMap ? filesMap[relBinPath] : null;

  if (!isValidSha256(expectedRaw)) {
    if (skip) {
      return { verified: false, skipped: true, reason: `no valid checksum for ${relBinPath} (skipped)` };
    }
    throw new Error(
      `invalid or placeholder SHA-256 for ${relBinPath} in ${checksumPath} (status: ${manifest.status || 'unknown'})`
    );
  }

  const expected = expectedRaw.trim().toLowerCase();
  const actual = sha256File(binaryPath);
  if (actual !== expected) {
    throw new Error(
      `SHA-256 verification failed for ${binaryPath}\n  expected: ${expected}\n  actual:   ${actual}`
    );
  }

  return { verified: true, skipped: false, sha256: actual, manifestPath: checksumPath };
}

function resolveBinary(options = {}) {
  const platform = options.platform || process.platform;
  const arch = options.arch || process.arch;
  const platformKey = getPlatformKey(platform, arch);
  const init = Boolean(options.init);
  const env = options.env || process.env;
  const resolveFn = options.resolve || require.resolve;

  // 1. Explicit binary override
  if (env.LAKEPORT_CLI_BIN && env.LAKEPORT_CLI_BIN.trim()) {
    const overrideBin = path.resolve(env.LAKEPORT_CLI_BIN.trim());
    if (!fs.existsSync(overrideBin)) {
      return {
        ok: false,
        platformKey,
        error: formatFallbackDiagnostic(platformKey, SUPPORTED_TARGETS[platformKey], `LAKEPORT_CLI_BIN does not exist: ${overrideBin}`),
      };
    }
    if (env.LAKEPORT_CLI_SHA256 && env.LAKEPORT_CLI_SHA256.trim()) {
      const expected = env.LAKEPORT_CLI_SHA256.trim().toLowerCase();
      if (!isValidSha256(expected)) {
        return {
          ok: false,
          platformKey,
          error: `Lakeport: invalid LAKEPORT_CLI_SHA256 value '${env.LAKEPORT_CLI_SHA256}'`,
        };
      }
      const actual = sha256File(overrideBin);
      if (actual !== expected) {
        return {
          ok: false,
          platformKey,
          error: `Lakeport: LAKEPORT_CLI_BIN SHA-256 mismatch\n  expected: ${expected}\n  actual:   ${actual}`,
        };
      }
      return { ok: true, platformKey, binaryPath: overrideBin, source: 'env', checksum: { verified: true, sha256: actual } };
    }
    return { ok: true, platformKey, binaryPath: overrideBin, source: 'env', checksum: { verified: false, skipped: true } };
  }

  // 2. Platform support check
  const target = SUPPORTED_TARGETS[platformKey];
  if (!target) {
    return {
      ok: false,
      platformKey,
      error: formatFallbackDiagnostic(platformKey, null, `unsupported platform ${platformKey}`),
    };
  }

  const binName = `${init ? 'lakeport-init' : 'lakeport'}${target.exeExt}`;
  const relBinPath = `bin/${binName}`;

  // 3. Resolve optionalDependency package
  let pkgJsonPath = null;
  let source = 'optionalDependency';
  try {
    pkgJsonPath = resolveFn(`${target.pkg}/package.json`);
  } catch {
    // 4. Local sibling workspace fallback (for monorepo/unpacked layouts)
    const siblingPkg = path.resolve(__dirname, '..', '..', target.dirName, 'package.json');
    if (fs.existsSync(siblingPkg)) {
      pkgJsonPath = siblingPkg;
      source = 'workspace-sibling';
    }
  }

  if (!pkgJsonPath) {
    return {
      ok: false,
      platformKey,
      target,
      error: formatFallbackDiagnostic(platformKey, target, `optional package ${target.pkg} is not installed`),
    };
  }

  const pkgRoot = path.dirname(pkgJsonPath);
  const binaryPath = path.join(pkgRoot, 'bin', binName);

  if (!fs.existsSync(binaryPath)) {
    return {
      ok: false,
      platformKey,
      target,
      pkgRoot,
      error: formatFallbackDiagnostic(
        platformKey,
        target,
        `binary ${relBinPath} is missing inside ${target.pkg} (${pkgRoot}); platform artifacts are built by the release workflow`
      ),
    };
  }

  try {
    const checksum = verifyBinaryChecksum(pkgRoot, relBinPath, binaryPath, {
      skipChecksum: options.skipChecksum || env.LAKEPORT_SKIP_CHECKSUM === '1',
    });
    return {
      ok: true,
      platformKey,
      target,
      pkgRoot,
      binaryPath,
      relBinPath,
      source,
      checksum,
    };
  } catch (err) {
    return {
      ok: false,
      platformKey,
      target,
      pkgRoot,
      binaryPath,
      error: `Lakeport: ${err.message}`,
    };
  }
}

module.exports = {
  SUPPORTED_TARGETS,
  sha256File,
  isValidSha256,
  getPlatformKey,
  formatFallbackDiagnostic,
  verifyBinaryChecksum,
  resolveBinary,
};
