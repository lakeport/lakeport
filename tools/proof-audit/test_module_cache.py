#!/usr/bin/env python3
"""Cache artifact admission with synthetic bytes and compiler doubles only."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit


class ModuleCacheTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.a = object.__new__(audit.ProofAuditor)
        a = self.a
        a.cache_dir = self.root / 'own'; a.cache_dir.mkdir()
        a.olean_dir = a.cache_dir / 'olean'; a.olean_dir.mkdir()
        a.borrow_olean_dir = self.root / 'borrow'; a.borrow_olean_dir.mkdir()
        a.tc_dir = self.root / 'tc'; a.tmp_dir = self.root / 'tmp'
        a.lean_sha = 'fixture-lean-sha'; a.baseline_oom_kill = 11
        a.compile_timeout = 10; a.rss_limit_mb = 100; a.peak_compile_rss_mb = 0
        a.compiled_ok = {}; a.compile_failed = {}; a.mod_info = {}

    def tearDown(self):
        self.temp.cleanup()

    def write_artifacts(self, olean, split=True, payload=b'fixture'):
        olean.parent.mkdir(parents=True, exist_ok=True)
        for name, path in audit.module_artifact_candidates(olean).items():
            if split or name == 'olean': path.write_bytes(payload + name.encode())
        return audit.module_artifact_digests(olean, split)

    def borrow_fixture(self):
        src = self.a._olean_path('M', self.a.borrow_olean_dir)
        digests = self.write_artifacts(src)
        meta = {'schema': audit.MODULE_CACHE_SCHEMA, 'build_key': 'expected',
                'olean_sha256': digests['olean'], 'module_artifacts_sha256': digests}
        meta_path = Path(str(src) + '.audit_meta.json')
        meta_path.write_text(json.dumps(meta))
        return src, meta_path, meta

    def borrow(self):
        dest = self.a._olean_path('M')
        return self.a._try_borrow_olean('M', 'expected', True, dest, Path(str(dest) + '.audit_meta.json'))

    def test_borrow_copies_all_bound_companions_without_mutating_source(self):
        src, meta_path, meta = self.borrow_fixture()
        before = {p.name: p.read_bytes() for p in src.parent.iterdir()}
        self.assertEqual(self.borrow(), meta)
        self.assertEqual(audit.module_artifact_digests(self.a._olean_path('M'), True), meta['module_artifacts_sha256'])
        self.assertEqual(before, {p.name: p.read_bytes() for p in src.parent.iterdir()})

    def test_each_companion_tamper_missing_and_legacy_metadata_refused(self):
        for name in ('olean', 'ir', 'ir.sig', 'olean.private', 'olean.server'):
            src, meta_path, meta = self.borrow_fixture()
            path = audit.module_artifact_candidates(src)[name]
            path.write_bytes(b'tampered')
            self.assertIsNone(self.borrow(), name)
            src, meta_path, meta = self.borrow_fixture()
            audit.module_artifact_candidates(src)[name].unlink()
            self.assertIsNone(self.borrow(), name)
        src, meta_path, meta = self.borrow_fixture()
        meta.pop('schema'); meta.pop('module_artifacts_sha256')
        meta_path.write_text(json.dumps(meta))
        self.assertIsNone(self.borrow())

    def test_borrow_detects_copy_mutation_and_refuses_symlink_outputs(self):
        src, _, _ = self.borrow_fixture()
        original = audit.shutil.copy2
        def corrupt(source, target):
            original(source, target)
            if str(source).endswith('.private'): Path(target).write_bytes(b'changed during copy')
        with patch.object(audit.shutil, 'copy2', side_effect=corrupt):
            self.assertIsNone(self.borrow())
        dest = self.a._olean_path('M')
        self.assertFalse(any(p.exists() for p in audit.module_artifact_candidates(dest).values()))
        self.assertFalse(Path(str(dest) + '.audit_meta.json').exists())
        victim = self.root / 'victim'; victim.write_bytes(b'preserved')
        dest.symlink_to(victim)
        self.assertIsNone(self.borrow())
        self.assertEqual(victim.read_bytes(), b'preserved')
        dest.unlink()
        # Symlink on metadata or a later companion must fail before copying any artifact.
        dest_meta = Path(str(dest) + '.audit_meta.json')
        dest_meta.symlink_to(victim)
        self.assertIsNone(self.borrow())
        self.assertFalse(any(p.exists() for p in audit.module_artifact_candidates(dest).values()))
        self.assertEqual(victim.read_bytes(), b'preserved')
        dest_meta.unlink()
        # Non-regular destination entry (directory) must not receive copied files inside it.
        priv_dir = Path(str(dest) + '.private'); priv_dir.mkdir()
        self.assertIsNone(self.borrow())
        self.assertEqual(list(priv_dir.iterdir()), [])
        self.assertFalse(dest.exists())
        priv_dir.rmdir()
        # Self-borrow must return None without deleting source artifacts.
        self.a.borrow_olean_dir = self.a.olean_dir
        self.write_artifacts(dest, True, b'self')
        dig = audit.module_artifact_digests(dest, True)
        dest_meta.write_text(json.dumps({'schema': audit.MODULE_CACHE_SCHEMA, 'build_key': 'expected',
                                         'olean_sha256': dig['olean'], 'module_artifacts_sha256': dig}))
        self.assertIsNone(self.borrow())
        self.assertEqual(audit.module_artifact_digests(dest, True), dig)

    def add_module(self, name, *, split=True, imports=(), source='-- synthetic source, never compiled\n'):
        src = self.root / f'{name}.lean'; src.write_text(source)
        self.a.mod_info[name] = {'abs_path': src, 'sha256': audit.sha256_file(src),
                                 'path': src.name, 'is_split_module': split, 'imports': list(imports)}

    def compile_double(self, cmd, *args, **kwargs):
        output = Path(cmd[cmd.index('-o') + 1])
        self.write_artifacts(output, self.a.mod_info[output.stem]['is_split_module'])
        return {'ok': True, 'rc': 0, 'wall_s': 0.01, 'peak_rss_mb': 1, 'stderr': '', 'stdout': ''}

    def compile(self, name):
        with patch.object(audit, 'check_resource_guard'), \
             patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda cmd: cmd), \
             patch.object(audit, 'run_bounded', side_effect=self.compile_double) as compiler:
            result = self.a.compile_module(name)
        return result, compiler.call_count

    def test_local_cache_checks_each_companion_and_same_run_memo(self):
        self.add_module('M')
        first, calls = self.compile('M'); self.assertEqual(calls, 1)
        self.a.compiled_ok.clear()
        cached, calls = self.compile('M'); self.assertEqual(calls, 0); self.assertTrue(cached['cached'])
        for name in ('ir', 'ir.sig', 'olean.private', 'olean.server'):
            path = audit.module_artifact_candidates(self.a._olean_path('M'))[name]
            path.write_bytes(b'tampered')
            with self.assertRaisesRegex(RuntimeError, 'changed during audit'): self.compile('M')
            self.a.compiled_ok.clear()
            rebuilt, calls = self.compile('M'); self.assertEqual(calls, 1); self.assertFalse(rebuilt['cached'])

    def test_dependency_private_bytes_participate_in_parent_key(self):
        self.add_module('Dep'); self.add_module('Parent', imports=['Dep'])
        self.compile('Parent')
        meta_path = Path(str(self.a._olean_path('Parent')) + '.audit_meta.json')
        old = json.loads(meta_path.read_text())
        # Simulate a separately verified dependency build with the same public
        # olean and changed private proof bytes, not an unadmitted tamper.
        dep_ole = self.a._olean_path('Dep')
        Path(str(dep_ole) + '.private').write_bytes(b'new verified private object')
        dep_meta_path = Path(str(dep_ole) + '.audit_meta.json')
        dep_meta = json.loads(dep_meta_path.read_text())
        dep_meta['module_artifacts_sha256'] = audit.module_artifact_digests(dep_ole, True)
        dep_meta_path.write_text(json.dumps(dep_meta))
        self.a.compiled_ok.clear()
        _, calls = self.compile('Parent'); self.assertEqual(calls, 1)
        new = json.loads(meta_path.read_text())
        self.assertEqual(old['dep_olean_sha256'], new['dep_olean_sha256'])
        self.assertNotEqual(old['build_key'], new['build_key'])

    def test_transitive_dependency_change_invalidates_parent_despite_identical_mid_outputs(self):
        self.add_module('Base', source='-- base v1\n')
        self.add_module('Mid', imports=['Base'], source='import Base\n')
        self.add_module('Parent', imports=['Mid'], source='import Mid\n')
        base_payload = [b'base-v1']
        rebuilt = []
        def stable_mid_compile(cmd, *args, **kwargs):
            output = Path(cmd[cmd.index('-o') + 1])
            mod = output.stem
            rebuilt.append(mod)
            payload = base_payload[0] if mod == 'Base' else b'identical-' + mod.encode()
            self.write_artifacts(output, True, payload)
            return {'ok': True, 'rc': 0, 'wall_s': 0.01, 'peak_rss_mb': 1, 'stderr': '', 'stdout': ''}
        with patch.object(audit, 'check_resource_guard'), \
             patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda cmd: cmd), \
             patch.object(audit, 'run_bounded', side_effect=stable_mid_compile):
            first = self.a.compile_module('Parent')
        self.assertEqual(rebuilt, ['Base', 'Mid', 'Parent'])
        rebuilt.clear()
        # Mutate Base so Mid rebuilds with byte-identical artifacts; Parent must still miss cache.
        self.add_module('Base', source='-- base v2\n')
        base_payload[0] = b'base-v2'
        self.a.compiled_ok.clear()
        with patch.object(audit, 'check_resource_guard'), \
             patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda cmd: cmd), \
             patch.object(audit, 'run_bounded', side_effect=stable_mid_compile):
            second = self.a.compile_module('Parent')
        self.assertEqual(rebuilt, ['Base', 'Mid', 'Parent'])
        self.assertFalse(second['cached'])
        self.assertNotEqual(first['build_key'], second['build_key'])

    def test_same_run_memo_rechecks_transitive_artifacts_and_source(self):
        self.add_module('Base')
        self.add_module('Mid', imports=['Base'])
        self.add_module('Parent', imports=['Mid'])
        self.compile('Mid')
        # Tamper transitive dependency private artifact while Mid is memoized.
        priv = Path(str(self.a._olean_path('Base')) + '.private')
        orig_priv = priv.read_bytes()
        priv.write_bytes(b'corrupted-transitive-private')
        with self.assertRaisesRegex(RuntimeError, 'changed during audit'):
            self.compile('Parent')
        priv.write_bytes(orig_priv)
        # Mutate memoized Mid source file on disk while Mid is memoized.
        mid_src = self.a.mod_info['Mid']['abs_path']
        mid_src.write_text('-- mutated after memo\n')
        with self.assertRaisesRegex(RuntimeError, 'Source file changed during audit'):
            self.compile('Parent')

    def test_stale_companions_cleared_before_recompile_and_split_transition(self):
        self.add_module('M', split=True, source='-- split v1\n')
        self.compile('M')
        # Source changes; partial compiler writes only .olean -> stale companions must NOT be reused!
        self.add_module('M', split=True, source='-- split v2\n')
        self.a.compiled_ok.clear()
        ole = self.a._olean_path('M')
        def partial(*args, **kwargs):
            ole.write_bytes(b'new-olean-only')
            return {'ok': True, 'rc': 0, 'wall_s': 0.01, 'peak_rss_mb': 1, 'stderr': '', 'stdout': ''}
        with patch.object(audit, 'check_resource_guard'), \
             patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda x: x), \
             patch.object(audit, 'run_bounded', side_effect=partial), \
             self.assertRaisesRegex(ValueError, 'incomplete'):
            self.a.compile_module('M')
        self.assertFalse(any(p.exists() for p in audit.module_artifact_candidates(ole).values()))
        self.assertFalse(Path(str(ole) + '.audit_meta.json').exists())
        # Rebuild as split, then transition to non-split: stale companions must be cleared cleanly.
        self.compile('M')
        self.add_module('M', split=False, source='-- non-split v3\n')
        self.a.compiled_ok.clear()
        rebuilt, calls = self.compile('M')
        self.assertEqual(calls, 1)
        self.assertEqual(set(rebuilt['module_artifacts_sha256']), {'olean'})
        # Failed compile cleans up any partial output and leaves no stale artifacts.
        self.add_module('M', split=False, source='-- failing v4\n')
        self.a.compiled_ok.clear()
        def fail_after_write(*args, **kwargs):
            ole.write_bytes(b'partial-failed')
            return {'ok': False, 'rc': 1, 'killed_reason': None, 'budget_refused': False, 'lock_busy': False,
                    'wall_s': 0.01, 'peak_rss_mb': 1, 'stderr': 'err', 'stdout': ''}
        with patch.object(audit, 'check_resource_guard'), \
             patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda x: x), \
             patch.object(audit, 'run_bounded', side_effect=fail_after_write):
            failed = self.a.compile_module('M')
        self.assertFalse(failed['ok'])
        self.assertFalse(ole.exists())
        self.assertFalse(Path(str(ole) + '.audit_meta.json').exists())

    def test_non_split_stray_companions_and_partial_compiler_outputs_refused(self):
        ole = self.a._olean_path('M'); self.write_artifacts(ole, False)
        Path(str(ole) + '.private').write_bytes(b'stray')
        with self.assertRaisesRegex(ValueError, 'unexpected'): audit.module_artifact_digests(ole, False)
        self.add_module('M')
        def incomplete(*args, **kwargs):
            ole.write_bytes(b'new main only')
            return {'ok': True, 'rc': 0, 'wall_s': .01, 'peak_rss_mb': 1, 'stderr': '', 'stdout': ''}
        with patch.object(audit, 'check_resource_guard'), patch.object(audit, '_wrap_flock_nonblocking', side_effect=lambda x: x), \
             patch.object(audit, 'run_bounded', side_effect=incomplete), self.assertRaisesRegex(ValueError, 'incomplete'):
            self.a.compile_module('M')
        self.assertFalse(Path(str(ole) + '.audit_meta.json').exists())

    def test_output_symlinks_refused_before_compiler_invocation(self):
        self.add_module('M')
        victim = self.root / 'victim'; victim.write_bytes(b'preserved')
        for name, output in audit.module_artifact_candidates(self.a._olean_path('M')).items():
            output.parent.mkdir(parents=True, exist_ok=True); output.symlink_to(victim)
            with patch.object(audit, 'check_resource_guard'), patch.object(audit, 'run_bounded') as compiler, \
                 self.assertRaisesRegex(ValueError, 'symlinked compiler output'):
                self.a.compile_module('M')
            compiler.assert_not_called()
            self.assertEqual(victim.read_bytes(), b'preserved')
            output.unlink()


if __name__ == '__main__':
    unittest.main()
