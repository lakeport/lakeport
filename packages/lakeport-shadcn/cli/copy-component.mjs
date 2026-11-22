#!/usr/bin/env node
/**
 * lakeport-shadcn copy-source CLI helper.
 * Usage:
 *   node cli/copy-component.mjs list
 *   node cli/copy-component.mjs add <component...> --out <target-dir> [--with-theme]
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const pkgRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const registry = JSON.parse(fs.readFileSync(path.join(pkgRoot, 'registry.json'), 'utf8'));
const byName = new Map(registry.components.map(c => [c.name, c]));

const args = process.argv.slice(2);
const cmd = args[0];

if (!cmd || cmd === 'list') {
  console.log(`lakeport-shadcn v${registry.version} (${registry.components.length} components):`);
  for (const c of registry.components) {
    console.log(`  - ${c.name.padEnd(16)} (${c.file})`);
  }
  process.exit(0);
}

if (cmd === 'add') {
  let outDir = './src/Ui';
  let withTheme = false;
  const requested = [];
  for (let i = 1; i < args.length; i++) {
    if (args[i] === '--out' && args[i + 1]) { outDir = args[++i]; }
    else if (args[i] === '--with-theme') { withTheme = true; }
    else { requested.push(args[i]); }
  }
  if (requested.length === 0) {
    console.error('Specify at least one component name, or run `list`.');
    process.exit(1);
  }
  const filesToCopy = new Set();
  const resolveDeps = (name) => {
    const entry = byName.get(name);
    if (!entry) {
      console.error(`Unknown component: ${name}`);
      process.exit(1);
    }
    filesToCopy.add(entry.file);
    for (const peer of entry.peers) resolveDeps(peer);
  };
  for (const name of requested) resolveDeps(name);

  fs.mkdirSync(outDir, { recursive: true });
  for (const rel of filesToCopy) {
    const src = path.join(pkgRoot, rel);
    const dst = path.join(outDir, path.basename(rel));
    fs.copyFileSync(src, dst);
    console.log(`Copied ${rel} -> ${dst}`);
  }
  if (withTheme) {
    const src = path.join(pkgRoot, registry.themeStylesheet);
    const dst = path.join(outDir, 'shadcn.css');
    fs.copyFileSync(src, dst);
    console.log(`Copied ${registry.themeStylesheet} -> ${dst}`);
  }
  process.exit(0);
}

console.error(`Unknown command: ${cmd}. Use 'list' or 'add'.`);
process.exit(1);
