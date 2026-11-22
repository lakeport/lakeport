#!/usr/bin/env node
'use strict';

const readline = require('node:readline/promises');
const { stdin: input, stdout: output } = require('node:process');
const {
  VALID_TEMPLATES,
  TEMPLATE_INFO,
  parseTargetsList,
  scaffoldProject,
} = require('../src/templates.cjs');

const USAGE = `Create a new Lakeport application (zero-friction scaffolder)

Usage:
  npx create-lakeport [project-dir] [options]

Options:
  --template, -t <name>  Starter template: default | shadcn | mobile | blank
  --targets <list>       Comma-separated targets: web,android,ios,desktop
  --tailwind             Enable Tailwind CSS v4.3.5 entry & utilities
  --no-tailwind          Skip Tailwind CSS v4 source entry
  --name <pkg-name>      Package name in lakefile.toml
  --bundle-id <id>       Reverse-DNS bundle/application ID
  --yes, -y              Accept defaults non-interactively
  --force                Allow writing into a non-empty directory
  --list-templates       List available starter templates and exit
  --help, -h             Show this help message
`;

function parseCliArgs(argv) {
  const opts = {
    dir: '',
    template: undefined,
    targets: undefined,
    tailwind: undefined,
    pkgName: undefined,
    bundleId: undefined,
    yes: false,
    force: false,
    listTemplates: false,
    showHelp: false,
  };

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') {
      opts.showHelp = true;
      return opts;
    }
    if (arg === '--list-templates') {
      opts.listTemplates = true;
      return opts;
    }
    if (arg === '--yes' || arg === '-y') {
      opts.yes = true;
    } else if (arg === '--force') {
      opts.force = true;
    } else if (arg === '--tailwind') {
      opts.tailwind = true;
    } else if (arg === '--no-tailwind') {
      opts.tailwind = false;
    } else if (arg === '--template' || arg === '-t') {
      if (i + 1 >= argv.length) throw new Error(`${arg} requires a value`);
      opts.template = argv[++i].toLowerCase();
    } else if (arg.startsWith('--template=')) {
      opts.template = arg.slice('--template='.length).toLowerCase();
    } else if (arg === '--targets') {
      if (i + 1 >= argv.length) throw new Error('--targets requires a value');
      opts.targets = parseTargetsList(argv[++i]);
    } else if (arg.startsWith('--targets=')) {
      opts.targets = parseTargetsList(arg.slice('--targets='.length));
    } else if (arg === '--name') {
      if (i + 1 >= argv.length) throw new Error('--name requires a value');
      opts.pkgName = argv[++i];
    } else if (arg.startsWith('--name=')) {
      opts.pkgName = arg.slice('--name='.length);
    } else if (arg === '--bundle-id') {
      if (i + 1 >= argv.length) throw new Error('--bundle-id requires a value');
      opts.bundleId = argv[++i];
    } else if (arg.startsWith('--bundle-id=')) {
      opts.bundleId = arg.slice('--bundle-id='.length);
    } else if (arg.startsWith('-')) {
      throw new Error(`unknown option '${arg}'`);
    } else if (!opts.dir) {
      opts.dir = arg;
    } else {
      throw new Error(`unexpected argument '${arg}'`);
    }
  }
  return opts;
}

async function promptInteractive(opts) {
  const rl = readline.createInterface({ input, output });
  try {
    console.log('');
    console.log('Lakeport — Create a verified multi-platform app');
    console.log('');

    if (!opts.dir) {
      const ans = (await rl.question('Project directory (my-lakeport-app): ')).trim();
      opts.dir = ans || 'my-lakeport-app';
    }

    if (!opts.template) {
      console.log('\nChoose a starter template:');
      VALID_TEMPLATES.forEach((t, idx) => {
        console.log(`  ${idx + 1}. ${t.padEnd(8)} — ${TEMPLATE_INFO[t]}`);
      });
      const ans = (await rl.question('Template [1-4 or name] (default): ')).trim().toLowerCase();
      if (!ans) {
        opts.template = 'default';
      } else if (/^[1-4]$/.test(ans)) {
        opts.template = VALID_TEMPLATES[Number(ans) - 1];
      } else {
        opts.template = ans;
      }
    }

    if (!opts.targets) {
      const defTargets = opts.template === 'mobile' ? 'web,android,ios' : 'web';
      const ans = (await rl.question(`Targets [web,android,ios,desktop] (${defTargets}): `)).trim();
      opts.targets = parseTargetsList(ans || defTargets);
    }

    if (opts.tailwind === undefined) {
      const defTw = opts.template !== 'blank';
      const ans = (await rl.question(`Include Tailwind CSS v4? [${defTw ? 'Y/n' : 'y/N'}]: `)).trim().toLowerCase();
      if (!ans) opts.tailwind = defTw;
      else opts.tailwind = ans === 'y' || ans === 'yes';
    }

    return opts;
  } finally {
    rl.close();
  }
}

async function main() {
  let opts;
  try {
    opts = parseCliArgs(process.argv.slice(2));
  } catch (err) {
    console.error(`create-lakeport: ${err.message}\n`);
    console.error(USAGE);
    process.exit(2);
  }

  if (opts.showHelp) {
    console.log(USAGE);
    process.exit(0);
  }

  if (opts.listTemplates) {
    console.log('Available Lakeport starter templates:');
    for (const t of VALID_TEMPLATES) {
      console.log(`  ${t.padEnd(10)} ${TEMPLATE_INFO[t]}`);
    }
    process.exit(0);
  }

  const interactive = !opts.yes && process.stdin.isTTY && process.stdout.isTTY &&
    (!opts.dir || !opts.template);

  try {
    if (interactive) {
      opts = await promptInteractive(opts);
    }

    if (!opts.dir) {
      if (opts.yes) {
        opts.dir = 'my-lakeport-app';
      } else {
        console.error('create-lakeport: missing <project-dir> (or run interactively in a TTY / pass --yes)\n');
        console.error(USAGE);
        process.exit(2);
      }
    }

    const template = opts.template || 'default';
    if (!VALID_TEMPLATES.includes(template)) {
      throw new Error(`unknown template '${template}' (expected ${VALID_TEMPLATES.join(' | ')})`);
    }
    const targets = opts.targets || (template === 'mobile' ? ['web', 'android', 'ios'] : ['web']);
    const tailwind = opts.tailwind !== undefined ? opts.tailwind : template !== 'blank';

    const finalOpts = { ...opts, template, targets, tailwind };
    const result = scaffoldProject(finalOpts);

    console.log(`Created Lakeport app in ${result.root}`);
    console.log(`  Template: ${template}`);
    console.log(`  Targets:  ${targets.join(', ')}`);
    console.log(`  Tailwind: ${tailwind ? 'enabled (v4.3.5)' : 'disabled'}`);
    console.log(`  Files:    ${result.files.length} created`);
    console.log('');
    console.log('Next steps:');
    console.log(`  cd ${opts.dir}`);
    console.log(`  lakeport setup ${targets.map((t) => `--${t}`).join(' ')}`);
    console.log('  lakeport check .');
    console.log('  lakeport dev .');
  } catch (err) {
    console.error(`create-lakeport: ${err.message}`);
    process.exit(2);
  }
}

main();
