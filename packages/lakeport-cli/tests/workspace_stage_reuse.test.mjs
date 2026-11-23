import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { stageWorkspaceSources } from './bootstrap_workspace_board_dist.mjs';

function fixture(run) {
  const root = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'workspace-stage-'));
  try {
    const repo = join(root, 'repo');
    const stage = join(root, 'stage');
    for (const name of ['workspace-board', 'ui-kit']) {
      mkdirSync(join(repo, 'examples', name, 'src'), { recursive: true });
      writeFileSync(join(repo, 'examples', name, 'src/App.lp'), `source ${name}`);
    }
    stageWorkspaceSources(repo, stage);
    run(repo, stage);
  } finally { rmSync(root, { recursive: true, force: true }); }
}

test('explicit reuse preserves generated caches and reports the verified source trees', () => fixture((repo, stage) => {
  const cache = join(stage, 'workspace-board/.lakeport');
  mkdirSync(cache);
  writeFileSync(join(cache, 'retained-object'), 'compiled');
  mkdirSync(join(stage, 'workspace-board/dist'));
  writeFileSync(join(stage, 'workspace-board/dist/old-output'), 'previous output');
  const report = stageWorkspaceSources(repo, stage, true);
  assert.equal(report.reused, true);
  assert.equal(report.sourceTrees['workspace-board'][1][0], 'src/App.lp');
  assert.equal(readFileSync(join(cache, 'retained-object'), 'utf8'), 'compiled');
}));

test('source edits, extra files and missing files refuse reuse without erasing caches', () => {
  for (const mutate of [
    (dir) => writeFileSync(join(dir, 'src/App.lp'), 'changed'),
    (dir) => writeFileSync(join(dir, 'extra.lp'), 'extra'),
    (dir) => rmSync(join(dir, 'src/App.lp')),
  ]) {
    for (const name of ['workspace-board', 'ui-kit']) fixture((repo, stage) => {
      const cache = join(stage, name, '.lakeport');
      mkdirSync(cache);
      writeFileSync(join(cache, 'retained-object'), 'compiled');
      mutate(join(stage, name));
      assert.throws(() => stageWorkspaceSources(repo, stage, true), /Stage source drift/);
      assert.equal(readFileSync(join(cache, 'retained-object'), 'utf8'), 'compiled');
    });
  }
});

test('source and staged symlinks are refused without following them', () => fixture((repo, stage) => {
  symlinkSync(join(repo, 'examples/workspace-board/src/App.lp'), join(stage, 'workspace-board/alias.lp'));
  assert.throws(() => stageWorkspaceSources(repo, stage, true), /Unsupported source entry/);
  rmSync(join(stage, 'workspace-board/alias.lp'));
  symlinkSync(join(repo, 'examples/ui-kit/src/App.lp'), join(repo, 'examples/workspace-board/alias.lp'));
  assert.throws(() => stageWorkspaceSources(repo, stage), /Unsupported source entry/);
  assert.equal(readFileSync(join(stage, 'workspace-board/src/App.lp'), 'utf8'), 'source workspace-board');
}));
