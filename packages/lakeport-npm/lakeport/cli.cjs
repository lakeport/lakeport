#!/usr/bin/env node
'use strict';

const { spawnSync } = require('node:child_process');
const { resolveBinary } = require('./lib/resolve.cjs');

const args = process.argv.slice(2);
const init = args[0] === 'init';

const resolved = resolveBinary({
  init,
  platform: process.env.LAKEPORT_FORCE_PLATFORM || process.platform,
  arch: process.env.LAKEPORT_FORCE_ARCH || process.arch,
});

if (!resolved.ok) {
  console.error(resolved.error);
  process.exit(2);
}

const childArgs = init ? args.slice(1) : args;
const result = spawnSync(resolved.binaryPath, childArgs, { stdio: 'inherit' });
if (result.error) {
  console.error(`Lakeport: failed to execute ${resolved.binaryPath}: ${result.error.message}`);
  process.exit(2);
}
process.exit(result.status ?? 2);
