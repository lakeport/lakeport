#!/usr/bin/env python3
"""Inventory-complete Lean elaboration; no native main or independent-kernel claim."""
from __future__ import annotations

import argparse
from concurrent.futures import ProcessPoolExecutor, as_completed
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

import audit
from header_binding import admit_headers
from harness_plan import (Context, Source, HarnessPlanError, select_harnesses,
                          COUNTER_SOURCE_SHA256, COUNTER_DELETION_COMMIT, COUNTER_HISTORICAL_PATH)


def prepare_namespace_overlay(overlay_root: Path, module: str, base_roots: list[Path], output: Path) -> None:
    """Prevent Lean's first-directory-wins LEAN_PATH resolution from shadowing verified library modules
    when a multi-segment fixture (e.g. LakeportWeb.Entry) creates overlay_root/<Top>/."""
    if '.' not in module:
        return
    top = module.split('.')[0]
    artifact_suffixes = ('.olean', '.olean.private', '.olean.server', '.ilean', '.ir', '.ir.sig')
    output_resolved = output.resolve()
    for base in base_roots:
        for suffix in artifact_suffixes:
            top_file = base / f'{top}{suffix}'
            if top_file.is_file():
                dest = overlay_root / top_file.name
                if dest.resolve() != output_resolved and not dest.exists() and not dest.is_symlink():
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    dest.symlink_to(top_file)
        src_dir = base / top
        if not src_dir.is_dir():
            continue
        for src_file in src_dir.rglob('*'):
            if not src_file.is_file():
                continue
            name = src_file.name
            if not any(name.endswith(s) for s in artifact_suffixes):
                continue
            rel = src_file.relative_to(base)
            dest = overlay_root / rel
            if dest.parent == output.parent and dest.name.startswith(output.name):
                continue
            if dest.exists() or dest.is_symlink():
                continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.symlink_to(src_file)
    # Never allow Lean to write through a symlink targeting a read-only cache file.
    if output.parent.is_dir():
        for suffix in ('', '.private', '.server'):
            candidate = Path(str(output) + suffix)
            if candidate.is_symlink():
                candidate.unlink()
        for alt in ('.ilean', '.ir', '.ir.sig'):
            candidate = output.with_suffix(alt)
            if candidate.is_symlink():
                candidate.unlink()


def write(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')


class HarnessAuditor:
    def __init__(self, repo: Path, inventory: Path, matrix: Path, library_cache: Path,
                 cli_oleans: Path, tc: Path, out: Path, cli_bin: Path, cli_receipt: Path,
                 cli_config: Path, timeout: int = 300, resume: bool = False, retry_timeouts: bool = False):
        self.repo, self.tc, self.out = repo.resolve(), tc.resolve(), out.resolve()
        self.library_cache, self.cli_oleans = library_cache.resolve(), cli_oleans.resolve()
        for path in (out, library_cache, cli_oleans, tc): audit.require_disk_backed_path(path)
        if out.exists() and not resume: raise HarnessPlanError('output must be a new owned task directory')
        if resume and not out.exists(): raise HarnessPlanError('resume requires an existing owned task directory')
        self.initial = audit.check_resource_guard(11, out)
        out.mkdir(parents=True, exist_ok=True); (out/'tmp').mkdir(exist_ok=True)
        self.timeout = timeout
        self.resume = resume
        self.retry_timeouts = retry_timeouts
        self.inventory = json.loads(inventory.read_text())
        self.selection = select_harnesses(self.inventory)
        self.libs = {f['module']: f for p in self.inventory['packages'] for f in p['files']
                     if f['module'] and f['category'] in ('runtime_closure_library', 'public_proof_library', 'example_bound_library')}
        self.receipt_modules = {}
        self.matrix = json.loads(matrix.read_text())
        for row in self.matrix['rows']:
            receipt = self.repo / row['receipt']
            if audit.sha256_file(receipt) != row['receipt_sha256']: raise HarnessPlanError('changed library receipt')
            data = json.loads(receipt.read_text())
            self.receipt_modules.update({m['module']: m for m in data['modules']})
        self.lean_sha = audit.sha256_file(tc/'bin/lean')
        for rel, digest in self.matrix['tool_binaries_reverified'].items():
            if audit.sha256_file(tc/rel) != digest: raise HarnessPlanError(f'changed tool: {rel}')
        self.inspector = library_cache/'bin/inspect_module'
        meta = json.loads((library_cache/'bin/inspect_module.meta.json').read_text())
        if (audit.sha256_file(self.inspector) != meta['binary_sha256'] or meta['lean_sha256'] != self.lean_sha
                or audit.sha256_file(self.repo/'tools/proof-audit/inspect_module.lean') != meta['src_sha256']):
            raise HarnessPlanError('unbound official header reporter')
        self.headers, self.library_bindings, self.compiled = {}, {}, {}
        manifest = cli_oleans.parent/'build-objects-receipt.json'
        provenance = self.command(['node', str(self.repo/'packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs'),
            str(self.repo), str(cli_bin), str(cli_receipt), str(cli_config), str(manifest)], out/'cli-provider-provenance.json')
        if not provenance['ok']: raise HarnessPlanError('CLI artifact provider failed observed provenance: '+provenance['stderr'][-1200:])
        self.counter = out/'pinned-sources/LakeportCounter.lean'
        blob = subprocess.run(['git','show',f'{COUNTER_DELETION_COMMIT}^:{COUNTER_HISTORICAL_PATH}'],
                              cwd=repo, check=True, capture_output=True).stdout
        if hashlib.sha256(blob).hexdigest() != COUNTER_SOURCE_SHA256: raise HarnessPlanError('counter fixture pin mismatch')
        self.counter.parent.mkdir(exist_ok=True); self.counter.write_bytes(blob)
        self.memo_alias = out/'pinned-sources/AppMemoFixtures.lean'
        memo_source = self.repo/'examples/reactive-app-memo/Fixtures.lean'
        self.memo_alias.write_bytes(memo_source.read_bytes())
        write(out/'source-producers.json', {
            'counter': {'git_object': f'{COUNTER_DELETION_COMMIT}^:{COUNTER_HISTORICAL_PATH}',
                        'sha256': COUNTER_SOURCE_SHA256, 'materialized': str(self.counter)},
            'memo_alias': {'source': str(memo_source), 'sha256': audit.sha256_file(memo_source),
                           'materialized': str(self.memo_alias), 'bytes_unchanged': True}})

    def guard(self):
        audit.check_resource_guard(self.initial['cgroup_oom_kill'], self.out)
        allocated = 0
        for p in self.out.rglob('*'):
            try:
                if p.is_file() and not p.is_symlink():
                    allocated += p.stat().st_blocks * 512
            except FileNotFoundError:
                continue
        if allocated > 512*1024**2: raise audit.ResourceGuardHalt('harness stage exceeds 512 MiB cap')
        return True

    def env(self, overlay: Path | None = None) -> dict:
        env = os.environ.copy()
        env.update(PATH=f'{self.tc}/bin:{env.get("PATH", "")}', TMPDIR=str(self.out/'tmp'),
                   LEAN_NUM_THREADS='1', OMP_NUM_THREADS='1', OPENBLAS_NUM_THREADS='1',
                   LAKEPORT_TASK_DIR=str(self.out/'runtime-task'),
                   LAKEPORT_RUNTIME_CACHE_DIR=str(self.out/'runtime-cache'))
        roots = [self.library_cache/'olean', self.cli_oleans, self.tc/'lib/lean']
        env['LEAN_PATH'] = ':'.join(str(p) for p in ([overlay] if overlay else []) + roots)
        return env

    def command(self, argv: list[str], record: Path, overlay: Path | None = None) -> dict:
        result = audit.run_bounded(argv, self.env(overlay), timeout_s=self.timeout, rss_limit_mb=3072,
                                   cwd=self.repo, resource_guard=self.guard)
        write(record, {'command': argv, 'result': result})
        return result

    def preload_headers(self, paths: list[Path], chunk_size: int = 100) -> None:
        unique = [p.resolve() for p in dict.fromkeys(paths) if p.resolve() not in self.headers and p.is_file()]
        for idx in range(0, len(unique), chunk_size):
            batch = unique[idx:idx + chunk_size]
            digests = {}
            for p in batch:
                audit.require_disk_backed_path(p)
                digests[p] = audit.sha256_file(p)
            result = self.command([str(self.inspector), '--headers', *[str(p) for p in batch]],
                                  self.out/'headers'/f'batch_{idx:04d}.json')
            if not result['ok']:
                raise HarnessPlanError(f'official batched header failed: {result["stderr"][-800:]}')
            admitted = admit_headers(result['stdout'], {str(p) for p in batch})
            for p in batch:
                if audit.sha256_file(p) != digests[p]:
                    raise HarnessPlanError(f'source drift during header batch: {p}')
                self.headers[p] = {**admitted[str(p)], 'source_sha256': digests[p]}

    def header(self, path: Path) -> dict:
        path = path.resolve(); digest = audit.sha256_file(path)
        if path in self.headers:
            if self.headers[path]['source_sha256'] != digest: raise HarnessPlanError(f'source drift: {path}')
            return self.headers[path]
        audit.require_disk_backed_path(path)
        key = hashlib.sha256(str(path).encode()).hexdigest()[:20]
        result = self.command([str(self.inspector), '--headers', str(path)], self.out/'headers'/f'{key}.json')
        if not result['ok']: raise HarnessPlanError(f'official header failed: {path}: {result["stderr"][-800:]}')
        row = admit_headers(result['stdout'], {str(path)})[str(path)]
        self.headers[path] = {**row, 'source_sha256': digest}
        return self.headers[path]

    def bind_library(self, module: str, visiting: set | None = None) -> dict:
        if module in self.library_bindings: return self.library_bindings[module]
        visiting = set() if visiting is None else visiting
        if module in visiting: raise HarnessPlanError(f'library metadata cycle: {module}')
        visiting.add(module)
        source, receipt = self.libs[module], self.receipt_modules[module]
        if audit.sha256_file(self.repo/source['path']) != receipt['source_sha256']:
            raise HarnessPlanError(f'library source mismatch: {module}')
        relative = Path(*module.split('.')).with_suffix('.olean')
        canonical = self.library_cache/'olean'/relative
        meta = json.loads(Path(str(canonical)+'.audit_meta.json').read_text())
        if (meta['schema'] != 'lakeport.proof-audit.module-cache/2' or meta['module'] != module
                or meta['source_sha256'] != receipt['source_sha256'] or meta['lean_sha256'] != self.lean_sha):
            raise HarnessPlanError(f'library metadata mismatch: {module}')
        visible = next((p/relative for p in (self.library_cache/'olean',self.cli_oleans) if (p/relative).exists()),None)
        if visible is None: raise HarnessPlanError(f'missing pinned library artifact: {module}')
        split = 'olean.private' in meta['module_artifacts_sha256']
        artifacts = audit.module_artifact_digests(visible, split)
        if artifacts != meta['module_artifacts_sha256'] or artifacts['olean'] != receipt['olean_sha256']:
            raise HarnessPlanError(f'library artifact mismatch: {module}')
        actual_imports = set(self.header(self.repo/source['path'])['imports']) & set(self.receipt_modules)
        if actual_imports != set(meta['dep_artifacts_sha256']): raise HarnessPlanError(f'library import mismatch: {module}')
        for dependency, hashes in meta['dep_artifacts_sha256'].items():
            bound = self.bind_library(dependency, visiting)
            if hashes != bound['artifacts'] or meta['dep_build_keys'][dependency] != bound['build_key']:
                raise HarnessPlanError(f'transitive library mismatch: {module} -> {dependency}')
        bound = {'module': module, 'path': str(visible), 'source_sha256': receipt['source_sha256'],
                 'artifacts': artifacts, 'build_key': meta['build_key']}
        self.library_bindings[module] = bound; visiting.remove(module)
        return bound

    def plan(self) -> list[dict]:
        self.preload_headers([self.repo/h['path'] for h in self.selection]
                             + [self.repo/s['path'] for s in self.libs.values()])
        rows = []
        for harness in self.selection:
            row = {'path': harness['path'], 'package': harness['package'], 'source_sha256': harness['sha256']}
            try:
                if audit.sha256_file(self.repo/harness['path']) != harness['sha256']:
                    raise HarnessPlanError('harness source differs from inventory')
                aliases = {}
                if harness['package']=='lakeport-codec': aliases['LakeportCounter']=self.counter
                if harness['package']=='lakeport-app-memo': aliases['AppMemoFixtures']=self.memo_alias
                context = Context(self.repo,harness,self.libs,self.tc,aliases)
                header = self.header(self.repo/harness['path'])
                fixtures, leaves = context.closure(header['imports'],self.header)
                for source in leaves:
                    if source.kind=='library': self.bind_library(source.module)
                row.update(status='planned', fixture_sources=[{
                    'module':s.module,'path':str(s.path),'root':str(s.root),'kind':s.kind,
                    'source_sha256':self.header(s.path)['source_sha256']} for s in fixtures],
                    leaves=[{'module':s.module,'path':str(s.path),'kind':s.kind,
                             'sha256':audit.sha256_file(s.path)} for s in leaves],
                    context_key=hashlib.sha256(json.dumps([str(p) for p in context.roots],sort_keys=True).encode()).hexdigest()[:20])
            except (HarnessPlanError, ValueError, OSError) as error:
                row.update(status='planning_failed', error=str(error))
            rows.append(row)
            write(self.out/'plan.json', {'schema':'lakeport.harness-plan/1','scope':'all current_test_harness files',
                                        'selected':len(self.selection),'rows':rows})
        write(self.out/'library-bindings.json',self.library_bindings)
        return rows

    def compile_source(self, source: Source, group: Path) -> dict:
        header = self.header(source.path)
        output = group/'olean'/Path(*source.module.split('.')).with_suffix('.olean')
        key = (str(group), source.module)
        if key in self.compiled:
            previous = self.compiled[key]
            if previous['source_sha256'] != header['source_sha256']: raise HarnessPlanError('context source collision')
            if previous['ok'] and audit.module_artifact_digests(output, header['is_split_module']) != previous['module_artifacts_sha256']:
                raise HarnessPlanError('compiled fixture drift')
            return {**previous, 'reused': True}
        prepare_namespace_overlay(group/'olean', source.module, [self.library_cache/'olean', self.cli_oleans], output)
        output.parent.mkdir(parents=True, exist_ok=True)
        log = group/'commands'/f'{hashlib.sha256(source.module.encode()).hexdigest()[:20]}.json'
        cmd = [str(self.tc/'bin/lean'), '-j1', f'--root={source.root}', '-o', str(output), str(source.path)]
        result = self.command(cmd, log, group/'olean')
        row = {'module': source.module, 'source': str(source.path), 'source_sha256': header['source_sha256'],
               'ok': result['ok'], 'command_record': str(log), 'rc': result['rc'], 'reused': False,
               'budget_refused': result.get('budget_refused'), 'killed_reason': result.get('killed_reason'),
               'peak_rss_mb': result['peak_rss_mb'], 'wall_s': result['wall_s']}
        if audit.sha256_file(source.path) != header['source_sha256']: raise HarnessPlanError('source changed during compilation')
        if result['ok']:
            row['olean_sha256'] = audit.sha256_file(output)
            row['module_artifacts_sha256'] = audit.module_artifact_digests(output, header['is_split_module'])
        self.compiled[key] = row
        return row

    def _persist_compiled_fixtures(self) -> None:
        write(self.out / 'compiled-fixtures.json', {
            'schema': 'lakeport.harness-compiled-fixtures/1',
            'lean_sha256': self.lean_sha,
            'entries': [
                {'group': grp, 'module': mod, 'record': rec}
                for (grp, mod), rec in sorted(self.compiled.items())
            ],
        })

    def _load_verified_resume_state(self, plan: list[dict]) -> dict[str, dict]:
        """Re-verify previously compiled fixtures and completed harness rows on disk before reusing."""
        fixtures_path = self.out / 'compiled-fixtures.json'
        if fixtures_path.is_file():
            raw = json.loads(fixtures_path.read_text())
            if raw.get('lean_sha256') == self.lean_sha:
                for item in raw.get('entries', []):
                    grp, mod, rec = item['group'], item['module'], item['record']
                    src = Path(rec['source'])
                    if not src.is_file() or audit.sha256_file(src) != rec['source_sha256']:
                        continue
                    if rec.get('ok'):
                        out_olean = Path(grp) / 'olean' / Path(*mod.split('.')).with_suffix('.olean')
                        if not out_olean.is_file():
                            continue
                        is_split = 'olean.private' in (rec.get('module_artifacts_sha256') or {})
                        if audit.module_artifact_digests(out_olean, is_split) != rec.get('module_artifacts_sha256'):
                            continue
                    self.compiled[(grp, mod)] = rec

        verified_rows: dict[str, dict] = {}
        results_path = self.out / 'results.json'
        if results_path.is_file():
            by_path = {e['path']: e for e in plan}
            raw_res = json.loads(results_path.read_text())
            for prev in raw_res.get('rows', []):
                path = prev.get('path')
                entry = by_path.get(path)
                if entry is None:
                    continue
                if prev.get('source_sha256') != entry.get('source_sha256'):
                    continue
                status = prev.get('status')
                if status not in ('pass', 'compile_failed', 'fixture_compile_failed', 'planning_failed'):
                    continue
                if self.retry_timeouts and (prev.get('killed_reason') or '').startswith('walltime_timeout_'):
                    continue
                if prev.get('ok') is True:
                    if entry.get('status') != 'planned':
                        continue
                    target = self.repo / path
                    group = self.out / 'contexts' / entry['context_key']
                    out_olean = group / 'olean' / Path(*target.stem.split('.')).with_suffix('.olean')
                    if not out_olean.is_file():
                        continue
                    is_split = 'olean.private' in (prev.get('module_artifacts_sha256') or {})
                    if (audit.sha256_file(out_olean) != prev.get('olean_sha256')
                            or audit.module_artifact_digests(out_olean, is_split) != prev.get('module_artifacts_sha256')):
                        continue
                verified_rows[path] = {**prev, 'resumed_verified': True}
        return verified_rows

    def run(self, plan: list[dict], jobs: int = 1, time_budget: int = 0) -> list[dict]:
        deadline = (time.monotonic() + time_budget) if time_budget > 0 else None
        rows: list[dict | None] = [None] * len(plan)
        resumed = self._load_verified_resume_state(plan) if self.resume else {}
        ready: list[tuple[int, dict, Path]] = []
        by_context: dict[str, list[tuple[int, dict]]] = {}
        for idx, entry in enumerate(plan):
            if entry['path'] in resumed:
                rows[idx] = resumed[entry['path']]
                continue
            row = {k: entry[k] for k in ('path', 'package', 'source_sha256')}
            row.update(verification_layer='lean_4_35_elaboration_only', main_execution='not_invoked',
                       runtime_scope='embedded #guard/#eval directives execute during Lean elaboration; no native main, device or six-kernel replay claim')
            if entry['status'] != 'planned':
                row.update(ok=False, status='planning_failed', error=entry['error'])
                rows[idx] = row
                print(f'{entry["path"]}: {row["status"]}', flush=True)
            else:
                rows[idx] = row
                by_context.setdefault(entry['context_key'], []).append((idx, entry))

        if resumed:
            print(f'Resumed with {len(resumed)}/{len(plan)} hash-verified completed harnesses and {len(self.compiled)} verified fixtures.', flush=True)

        # Phase 1: compile shared fixture dependencies per context group (isolated directories).
        if jobs <= 1:
            for ctx_key, items in by_context.items():
                if deadline is not None and time.monotonic() >= deadline:
                    break
                group = self.out/'contexts'/ctx_key
                for idx, entry in items:
                    row = rows[idx]
                    assert row is not None
                    failed = None
                    try:
                        for item in entry['fixture_sources']:
                            result = self.compile_source(Source(item['module'], Path(item['path']), Path(item['root']), item['kind']), group)
                            if not result['ok']:
                                failed = result
                                break
                        if failed is not None:
                            row.update(ok=False, status='fixture_compile_failed', dependency=failed)
                            print(f'{entry["path"]}: {row["status"]}', flush=True)
                        else:
                            ready.append((idx, entry, group))
                    except (HarnessPlanError, ValueError, OSError) as error:
                        row.update(ok=False, status='admission_failed', error=str(error))
                        print(f'{entry["path"]}: {row["status"]}', flush=True)
                self._persist_compiled_fixtures()
        else:
            ctx_tasks = []
            for ctx_key, items in by_context.items():
                group = self.out/'contexts'/ctx_key
                entries_payload = []
                for idx, entry in items:
                    fixtures_payload = []
                    for item in entry['fixture_sources']:
                        h = self.header(Path(item['path']))
                        fixtures_payload.append({
                            'module': item['module'],
                            'path': item['path'],
                            'root': item['root'],
                            'kind': item['kind'],
                            'source_sha256': h['source_sha256'],
                            'is_split_module': h['is_split_module'],
                        })
                    entries_payload.append({'idx': idx, 'path': entry['path'], 'fixture_sources': fixtures_payload})
                precompiled = {mod: rec for (grp, mod), rec in self.compiled.items() if grp == str(group)}
                ctx_tasks.append({
                    'ctx_key': ctx_key,
                    'entries': entries_payload,
                    'precompiled': precompiled,
                    'repo': str(self.repo),
                    'tc': str(self.tc),
                    'out': str(self.out),
                    'library_cache': str(self.library_cache),
                    'cli_oleans': str(self.cli_oleans),
                    'group': str(group),
                    'timeout': self.timeout,
                    'initial_oom': self.initial['cgroup_oom_kill'],
                })
            ctx_tasks.sort(key=lambda t: sum(len(e['fixture_sources']) for e in t['entries']), reverse=True)
            with ProcessPoolExecutor(max_workers=jobs) as pool:
                pending_futs = set()
                task_iter = iter(ctx_tasks)
                while True:
                    while len(pending_futs) < jobs:
                        if deadline is not None and time.monotonic() >= deadline:
                            break
                        nxt = next(task_iter, None)
                        if nxt is None:
                            break
                        pending_futs.add(pool.submit(_compile_context_fixtures_worker, nxt))
                    if not pending_futs:
                        break
                    done_fut = next(as_completed(pending_futs))
                    pending_futs.remove(done_fut)
                    ctx_key, compiled_map, outcomes = done_fut.result()
                    group = self.out/'contexts'/ctx_key
                    for mod, crec in compiled_map.items():
                        self.compiled[(str(group), mod)] = crec
                    self._persist_compiled_fixtures()
                    for idx, status, detail in outcomes:
                        row = rows[idx]
                        assert row is not None
                        entry = plan[idx]
                        if status == 'ready':
                            ready.append((idx, entry, group))
                        elif status == 'fixture_compile_failed':
                            row.update(ok=False, status='fixture_compile_failed', dependency=detail)
                            print(f'{entry["path"]}: {row["status"]}', flush=True)
                        else:
                            row.update(ok=False, status='admission_failed', error=detail)
                            print(f'{entry["path"]}: {row["status"]}', flush=True)

        # Phase 2: elaborate independent target harnesses (bounded ProcessPoolExecutor <= 4, each lean -j1).
        if jobs <= 1:
            for idx, entry, group in ready:
                if deadline is not None and time.monotonic() >= deadline:
                    break
                row = rows[idx]
                assert row is not None
                try:
                    target = self.repo/entry['path']
                    result = self.compile_source(Source(target.stem, target, target.parent, 'harness'), group)
                    row.update(**result, status='pass' if result['ok'] else 'compile_failed')
                except (HarnessPlanError, ValueError, OSError) as error:
                    row.update(ok=False, status='admission_failed', error=str(error))
                completed = [r for r in rows if r is not None and 'status' in r]
                write(self.out/'results.json', {'schema': 'lakeport.harness-elaboration/1', 'rows': completed})
                print(f'{entry["path"]}: {row["status"]}', flush=True)
        else:
            tasks: list[dict] = []
            for idx, entry, group in ready:
                row = rows[idx]
                assert row is not None
                target = self.repo/entry['path']
                key = (str(group), target.stem)
                if key in self.compiled:
                    try:
                        result = self.compile_source(Source(target.stem, target, target.parent, 'harness'), group)
                        row.update(**result, status='pass' if result['ok'] else 'compile_failed')
                    except (HarnessPlanError, ValueError, OSError) as error:
                        row.update(ok=False, status='admission_failed', error=str(error))
                    completed = [r for r in rows if r is not None and 'status' in r]
                    write(self.out/'results.json', {'schema': 'lakeport.harness-elaboration/1', 'rows': completed})
                    print(f'{entry["path"]}: {row["status"]}', flush=True)
                    continue
                header = self.header(target)
                tasks.append({
                    'idx': idx,
                    'path': entry['path'],
                    'size': target.stat().st_size,
                    'repo': str(self.repo),
                    'tc': str(self.tc),
                    'out': str(self.out),
                    'library_cache': str(self.library_cache),
                    'cli_oleans': str(self.cli_oleans),
                    'group': str(group),
                    'source_path': str(target),
                    'source_root': str(target.parent),
                    'module': target.stem,
                    'source_sha256': header['source_sha256'],
                    'is_split_module': header['is_split_module'],
                    'timeout': self.timeout,
                    'initial_oom': self.initial['cgroup_oom_kill'],
                })
            # Schedule largest source files first (LPT) so long proofs start immediately.
            tasks.sort(key=lambda t: t['size'], reverse=True)
            with ProcessPoolExecutor(max_workers=jobs) as pool:
                pending_futs = set()
                task_iter = iter(tasks)
                while True:
                    while len(pending_futs) < jobs:
                        if deadline is not None and time.monotonic() >= deadline:
                            break
                        nxt = next(task_iter, None)
                        if nxt is None:
                            break
                        pending_futs.add(pool.submit(_elaborate_target_worker, nxt))
                    if not pending_futs:
                        break
                    done_fut = next(as_completed(pending_futs))
                    pending_futs.remove(done_fut)
                    idx, result, err = done_fut.result()
                    row = rows[idx]
                    assert row is not None
                    if err is not None:
                        row.update(ok=False, status='admission_failed', error=err)
                    else:
                        row.update(**result, status='pass' if result['ok'] else 'compile_failed')
                    completed = [r for r in rows if r is not None and 'status' in r]
                    write(self.out/'results.json', {'schema': 'lakeport.harness-elaboration/1', 'rows': completed})
                    print(f'{row["path"]}: {row["status"]}', flush=True)

        completed_rows = [r for r in rows if r is not None and 'status' in r]
        write(self.out/'results.json', {'schema': 'lakeport.harness-elaboration/1', 'rows': completed_rows})
        return completed_rows


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    for name in ('inventory', 'matrix', 'library-cache', 'cli-oleans', 'toolchain', 'out', 'cli-bin', 'cli-receipt', 'cli-config'):
        ap.add_argument('--'+name, type=Path, required=True)
    ap.add_argument('--plan-only', action='store_true')
    ap.add_argument('--timeout', type=int, default=300)
    ap.add_argument('--jobs', type=int, default=1)
    ap.add_argument('--resume', action='store_true')
    ap.add_argument('--retry-timeouts', action='store_true')
    ap.add_argument('--time-budget', type=int, default=0)
    args = ap.parse_args()
    if args.timeout <= 0: ap.error('timeout must be positive')
    if not (1 <= args.jobs <= 4): ap.error('jobs must be between 1 and 4')
    if args.time_budget < 0: ap.error('time-budget must be non-negative')
    runner = HarnessAuditor(audit.REPO_ROOT, args.inventory, args.matrix, args.library_cache, args.cli_oleans, args.toolchain, args.out, args.cli_bin, args.cli_receipt, args.cli_config, args.timeout, resume=args.resume, retry_timeouts=args.retry_timeouts)
    try:
        with audit.acquire_compile_locks_nonblocking('complete-standalone-harness-elaboration'):
            plan = runner.plan()
            rows = plan if args.plan_only else runner.run(plan, jobs=args.jobs, time_budget=args.time_budget)
        complete = len(rows) == len(runner.selection)
        ok = complete and (all(r['status'] == 'planned' for r in rows) if args.plan_only else all(r.get('ok') is True for r in rows))
        status_counts: dict[str, int] = {}
        for r in rows:
            st = r.get('status', 'unknown')
            status_counts[st] = status_counts.get(st, 0) + 1
        write(args.out/'summary.json', {'selected': len(runner.selection), 'completed_rows': len(rows), 'complete': complete,
              'ok': ok, 'plan_only': args.plan_only, 'jobs': args.jobs, 'resumed': args.resume,
              'status_counts': status_counts,
              'scope': 'Lean elaboration, not native main or six-kernel replay',
              'resources': audit.check_resource_guard(runner.initial['cgroup_oom_kill'], args.out)})
        if not complete:
            print(f'Partial batch pause: {len(rows)}/{len(runner.selection)} completed. Re-run with --resume.', flush=True)
            return 3
        return 0 if ok else 1
    except (audit.ResourceGuardHalt, audit.LockBusyRefusal) as error:
        write(args.out/'halt.json', {'reason': str(error), 'scope': 'not accepted', 'time': datetime.datetime.now(datetime.timezone.utc).isoformat()})
        print(str(error), flush=True); return 2


def _worker_guard(initial_oom: int, out: Path):
    def guard():
        audit.check_resource_guard(initial_oom, out)
        allocated = 0
        for p in out.rglob('*'):
            try:
                if p.is_file() and not p.is_symlink():
                    allocated += p.stat().st_blocks * 512
            except FileNotFoundError:
                continue
        if allocated > 512 * 1024**2:
            raise audit.ResourceGuardHalt('harness stage exceeds 512 MiB cap')
        return True
    return guard


def _worker_compile_one(repo: Path, tc: Path, out: Path, library_cache: Path, cli_oleans: Path,
                        group: Path, module: str, source_path: Path, source_root: Path,
                        source_sha256: str, is_split: bool, timeout: int, initial_oom: int,
                        do_overlay: bool) -> dict:
    output = group / 'olean' / Path(*module.split('.')).with_suffix('.olean')
    if do_overlay:
        prepare_namespace_overlay(group / 'olean', module, [library_cache / 'olean', cli_oleans], output)
    output.parent.mkdir(parents=True, exist_ok=True)
    log = group / 'commands' / f'{hashlib.sha256(module.encode()).hexdigest()[:20]}.json'
    cmd = [str(tc / 'bin/lean'), '-j1', f'--root={source_root}', '-o', str(output), str(source_path)]
    env = os.environ.copy()
    pid_tag = f'p-{os.getpid()}'
    env.update(PATH=f'{tc}/bin:{env.get("PATH", "")}', TMPDIR=str(out / 'tmp'),
               LEAN_NUM_THREADS='1', OMP_NUM_THREADS='1', OPENBLAS_NUM_THREADS='1',
               LAKEPORT_TASK_DIR=str(out / 'runtime-task' / pid_tag),
               LAKEPORT_RUNTIME_CACHE_DIR=str(out / 'runtime-cache' / pid_tag))
    roots = [group / 'olean', library_cache / 'olean', cli_oleans, tc / 'lib/lean']
    env['LEAN_PATH'] = ':'.join(str(p) for p in roots)
    result = audit.run_bounded(cmd, env, timeout_s=timeout, rss_limit_mb=3072, cwd=repo,
                               resource_guard=_worker_guard(initial_oom, out))
    write(log, {'command': cmd, 'result': result})
    row = {'module': module, 'source': str(source_path), 'source_sha256': source_sha256,
           'ok': result['ok'], 'command_record': str(log), 'rc': result['rc'], 'reused': False,
           'budget_refused': result.get('budget_refused'), 'killed_reason': result.get('killed_reason'),
           'peak_rss_mb': result['peak_rss_mb'], 'wall_s': result['wall_s']}
    if audit.sha256_file(source_path) != source_sha256:
        raise HarnessPlanError('source changed during compilation')
    if result['ok']:
        row['olean_sha256'] = audit.sha256_file(output)
        row['module_artifacts_sha256'] = audit.module_artifact_digests(output, is_split)
    return row


def _compile_context_fixtures_worker(task: dict) -> tuple[str, dict, list[tuple[int, str, object]]]:
    """Compile all fixture dependencies for a single isolated context_key sequentially."""
    ctx_key = task['ctx_key']
    repo = Path(task['repo'])
    tc = Path(task['tc'])
    out = Path(task['out'])
    library_cache = Path(task['library_cache'])
    cli_oleans = Path(task['cli_oleans'])
    group = Path(task['group'])
    timeout = task['timeout']
    initial_oom = task['initial_oom']

    compiled: dict[str, dict] = dict(task.get('precompiled') or {})
    outcomes: list[tuple[int, str, object]] = []
    for entry in task['entries']:
        idx = entry['idx']
        failed = None
        try:
            for item in entry['fixture_sources']:
                mod = item['module']
                if mod in compiled:
                    prev = compiled[mod]
                    if prev['source_sha256'] != item['source_sha256']:
                        raise HarnessPlanError('context source collision')
                    output = group / 'olean' / Path(*mod.split('.')).with_suffix('.olean')
                    if prev['ok'] and audit.module_artifact_digests(output, item['is_split_module']) != prev['module_artifacts_sha256']:
                        raise HarnessPlanError('compiled fixture drift')
                    res = {**prev, 'reused': True}
                else:
                    res = _worker_compile_one(
                        repo, tc, out, library_cache, cli_oleans, group, mod,
                        Path(item['path']), Path(item['root']), item['source_sha256'],
                        item['is_split_module'], timeout, initial_oom, do_overlay=True)
                    compiled[mod] = res
                if not res['ok']:
                    failed = res
                    break
            if failed is not None:
                outcomes.append((idx, 'fixture_compile_failed', failed))
            else:
                outcomes.append((idx, 'ready', None))
        except (HarnessPlanError, ValueError, OSError) as error:
            outcomes.append((idx, 'admission_failed', str(error)))
    return ctx_key, compiled, outcomes


def _elaborate_target_worker(task: dict) -> tuple[int, dict | None, str | None]:
    """Run a single harness elaboration inside a dedicated worker process main thread."""
    idx = task['idx']
    try:
        row = _worker_compile_one(
            Path(task['repo']), Path(task['tc']), Path(task['out']),
            Path(task['library_cache']), Path(task['cli_oleans']), Path(task['group']),
            task['module'], Path(task['source_path']), Path(task['source_root']),
            task['source_sha256'], task['is_split_module'], task['timeout'],
            task['initial_oom'], do_overlay=False)
        return idx, row, None
    except (HarnessPlanError, ValueError, OSError) as error:
        return idx, None, str(error)


if __name__ == '__main__':
    raise SystemExit(main())

