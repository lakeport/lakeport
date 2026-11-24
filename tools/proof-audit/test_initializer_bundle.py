#!/usr/bin/env python3
"""Initializer bundle admission doubles; no Lean, exporter or kernel execution."""
import contextlib
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit


class InitializerBundleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.obj = audit.ProofAuditor.__new__(audit.ProofAuditor)
        self.obj.evidence_dir = Path(tmp.name)
        self.obj.git_head = 'fixture'
        self.obj.bwrap = {'sandbox_usable': False}
        self.obj.rss_limit_mb = 3072
        self.obj.compile_timeout = self.obj.checker_timeout = 300
        self.modules = list(audit.INITIALIZER_MODULES)
        self.obj.mod_info = {m: {'path': m + '.lean'} for m in self.modules}
        self.inspected = {m: {'theorems': [
            {'name': m + '.public_subject', 'helper': False, 'private': False},
            {'name': m + '.private_subject', 'helper': False, 'private': True},
            {'name': m + '.helper', 'helper': True}]} for m in self.modules}
        self.inspected['LakeportCli.InitArtifactBridge']['theorems'] = []
        for name in audit.INITIALIZER_REQUIRED_SUBJECTS:
            module = name.rsplit('.', 1)[0]
            self.inspected[module]['theorems'].append({'name': name, 'helper': False})
        self.obj.compile_module = Mock(return_value={'ok': True, 'source_sha256': 'source', 'olean_sha256': 'olean'})
        self.obj.inspect_modules = Mock(side_effect=lambda _: copy.deepcopy(self.inspected))
        self.obj.compile_synthetic_root = Mock()
        self.obj._collect_transitive_sources = Mock(return_value=[{'path': 'dep.lean'}])
        self.obj._toolchain_receipt_block = Mock(return_value={'fixture': True})
        self.obj.export_and_replay = Mock(side_effect=lambda **kw: {
            'subjects': {n: {'axioms': []} for n in kw['target_decls']}, 'export_ok': True})
        lock = patch.object(audit, 'acquire_compile_locks_nonblocking', return_value=contextlib.nullcontext())
        self.lock = lock.start()
        self.addCleanup(lock.stop)

    def test_exact_production_modules_and_private_subjects_are_exported(self):
        result = self.obj.audit_priority_bundles(['leanchecker'], {'initializer_semantics'})
        row = result['initializer_semantics']
        self.assertEqual(row['target_modules'], self.modules)
        self.assertEqual([c.args[0] for c in self.obj.compile_module.call_args_list], self.modules)
        targets = self.obj.export_and_replay.call_args.kwargs['target_decls']
        self.assertTrue(set(audit.INITIALIZER_REQUIRED_SUBJECTS) <= set(targets))
        self.assertIn('LakeportCli.InitSemanticSpec.private_subject', targets)
        self.assertFalse(any(n.endswith('.helper') for n in targets))
        self.assertEqual(self.obj.export_and_replay.call_args.kwargs['kernels'], ['leanchecker'])
        self.assertTrue(self.obj.export_and_replay.call_args.kwargs['keep_export'])
        self.obj._collect_transitive_sources.assert_called_once_with(self.modules)
        self.lock.assert_called_once_with('bundle:initializer_semantics')
        self.assertEqual(json.loads((self.obj.evidence_dir / 'bundles/initializer_semantics.json').read_text())['replay'], row['replay'])

    def test_missing_inventory_and_compile_failure_never_export(self):
        del self.obj.mod_info[self.modules[0]]
        with self.assertRaisesRegex(RuntimeError, 'missing modules'):
            self.obj.audit_initializer_bundle([])
        self.obj.compile_module.assert_not_called()
        self.obj.mod_info[self.modules[0]] = {'path': 'fixture.lean'}
        self.obj.compile_module.return_value = {'ok': False}
        with self.assertRaisesRegex(RuntimeError, 'failed to compile'):
            self.obj.audit_initializer_bundle([])
        self.obj.export_and_replay.assert_not_called()

    def test_inspector_omissions_and_empty_semantic_module_refuse(self):
        saved = self.inspected.pop(self.modules[0])
        with self.assertRaisesRegex(RuntimeError, 'module inventory mismatch'):
            self.obj.audit_initializer_bundle([])
        self.inspected[self.modules[0]] = {'theorems': []}
        with self.assertRaisesRegex(RuntimeError, 'no inspected theorem'):
            self.obj.audit_initializer_bundle([])
        self.inspected[self.modules[0]] = saved
        saved['theorems'] = [t for t in saved['theorems'] if t['name'] not in audit.INITIALIZER_REQUIRED_SUBJECTS]
        with self.assertRaisesRegex(RuntimeError, 'omitted required'):
            self.obj.audit_initializer_bundle([])
        self.obj.export_and_replay.assert_not_called()

    def test_missing_or_extra_export_subject_refuses_receipt(self):
        for subjects in ({}, {'extra': {'axioms': []}}):
            self.obj.export_and_replay.side_effect = None
            self.obj.export_and_replay.return_value = {'subjects': subjects}
            with self.subTest(subjects=subjects), self.assertRaisesRegex(RuntimeError, 'export subject inventory'):
                self.obj.audit_initializer_bundle([])
            self.assertFalse((self.obj.evidence_dir / 'bundles/initializer_semantics.json').exists())


if __name__ == '__main__':
    unittest.main()
