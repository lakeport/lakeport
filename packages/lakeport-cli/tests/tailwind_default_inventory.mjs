#!/usr/bin/env node
// Read-only finite suggestion census. This explicitly uses an unstable compiler API.
import fs from 'node:fs/promises';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
import crypto from 'node:crypto';

export function family(root) {
  root = root.replace(/^-/, '');
  if (/^(mask|mask-)/.test(root)) return 'mask';
  if (/^(bg-(linear|radial|conic)|from|via|to)(-|$)/.test(root)) return 'gradient';
  if (/^(bg|border|divide|ring|inset-ring|shadow|inset-shadow|outline|fill|stroke)(-|$)/.test(root)) return 'paint';
  if (/^(translate|rotate|scale|skew|transform|perspective|origin|backface)(-|$)/.test(root)) return 'transform';
  if (/^(animate|animation|transition|duration|delay|ease)(-|$)/.test(root)) return 'motion';
  if (/^(text|font|leading|tracking|decoration|underline|indent|list|whitespace|break|hyphens|antialiased|truncate|line-clamp|tab)(-|$)/.test(root)) return 'typography';
  if (/^(p[xysetrbl]?|m[xysetrbl]?|w|h|size|min|max|gap|space|inset|top|right|bottom|left|start|end|basis)(-|$)/.test(root)) return 'sizing-spacing';
  if (/^(flex|grid|col|row|auto|items|justify|content|self|place|order|grow|shrink|block|inline|hidden|table|columns|float|clear|overflow|overscroll|aspect|container)(-|$)/.test(root)) return 'layout';
  if (/^(cursor|select|touch|pointer|scroll|snap|resize|appearance|accent|caret|user|will|field)(-|$)/.test(root)) return 'interaction';
  if (/^(filter|blur|brightness|contrast|grayscale|hue|invert|saturate|sepia|drop|backdrop|mix|isolate|isolation|opacity)(-|$)/.test(root)) return 'effects';
  return 'other';
}

export async function extract(modules) {
  const loader = path.join(modules, '@tailwindcss/node/dist/index.mjs');
  const {__unstable__loadDesignSystem} = await import(pathToFileURL(loader));
  const input = '@import "tailwindcss" source(none);';
  const system = await __unstable__loadDesignSystem(input, {base: path.dirname(modules)});
  const seen = new Set();
  const entries = system.getClassList().map(([candidate, metadata]) => {
    if (seen.has(candidate)) throw new Error(`Duplicate compiler candidate: ${candidate}`);
    seen.add(candidate);
    const roots = [...new Set(system.parseCandidate(candidate).map(c => c.root ?? '<arbitrary>'))].sort();
    return {candidate, modifiers: metadata.modifiers, roots, family: family(roots[0] ?? candidate)};
  }).sort((a,b) => (a.family < b.family ? -1 : a.family > b.family ? 1 : 0) || (a.candidate < b.candidate ? -1 : a.candidate > b.candidate ? 1 : 0));
  const variants = system.getVariants().map(({name,isArbitrary,values,hasDash}) => ({name,isArbitrary,values,hasDash}));
  const packages = {};
  for (const name of ['tailwindcss', '@tailwindcss/node', '@tailwindcss/cli', '@tailwindcss/oxide']) {
    const dir = path.join(modules, name);
    const pkg = JSON.parse(await fs.readFile(path.join(dir, 'package.json'), 'utf8'));
    const files = {};
    async function walk(at) {
      for (const entry of await fs.readdir(at, {withFileTypes:true})) {
        const full = path.join(at,entry.name);
        if (entry.isDirectory()) await walk(full);
        else if (entry.isFile()) files[path.relative(dir,full)] = crypto.createHash('sha256').update(await fs.readFile(full)).digest('hex');
      }
    }
    await walk(dir);
    packages[name] = {version:pkg.version, files};
  }
  // The actual platform Oxide binary is a separately installed optional package.
  const oxideRoot = path.join(modules,'@tailwindcss');
  for (const entry of await fs.readdir(oxideRoot,{withFileTypes:true})) {
    if (!entry.isDirectory() || !entry.name.startsWith('oxide-')) continue;
    const dir=path.join(oxideRoot,entry.name);
    const pkg=JSON.parse(await fs.readFile(path.join(dir,'package.json'),'utf8'));
    const files={};
    for (const file of await fs.readdir(dir)) {
      const full=path.join(dir,file);
      if ((await fs.stat(full)).isFile()) files[file]=crypto.createHash('sha256').update(await fs.readFile(full)).digest('hex');
    }
    packages['@tailwindcss/'+entry.name]={version:pkg.version,files};
  }
  const dependencyFiles={};
  async function dependencyWalk(dir) {
    for (const entry of await fs.readdir(dir,{withFileTypes:true})) {
      const full=path.join(dir,entry.name), rel=path.relative(modules,full);
      if(entry.isDirectory()) await dependencyWalk(full);
      else if(entry.isFile()) dependencyFiles[rel]={sha256:crypto.createHash('sha256').update(await fs.readFile(full)).digest('hex')};
      else if(entry.isSymbolicLink()) dependencyFiles[rel]={symlink:await fs.readlink(full)};
    }
  }
  await dependencyWalk(modules);
  const lock=path.join(path.dirname(modules),'package-lock.json');
  const lockHash=await fs.readFile(lock).then(x=>crypto.createHash('sha256').update(x).digest('hex')).catch(()=>null);
  return {schema:'lakeport.tailwind-default-suggestions.v1', enumerationApi:'@tailwindcss/node.__unstable__loadDesignSystem + DesignSystem.getClassList/getVariants/parseCandidate',
    input, nodeVersion:process.version, packages, dependencyFiles, packageLockSha256:lockHash,
    scope:'Finite base suggestions for the unmodified default theme. Modifiers and variant combinations are inventoried, not expanded. Arbitrary values and unrestricted numeric values remain infinite.',
    entries, variants};
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname)) {
  const [modules, output] = process.argv.slice(2);
  if (!modules || !output) throw new Error('Usage: tailwind_default_inventory.mjs NODE_MODULES OUTPUT_JSON');
  const inventory = await extract(path.resolve(modules));
  await fs.writeFile(output,JSON.stringify(inventory,null,2)+'\n');
  console.log(JSON.stringify({candidates:inventory.entries.length,variants:inventory.variants.length,versions:Object.fromEntries(Object.entries(inventory.packages).map(([n,p])=>[n,p.version]))}));
}
