#!/usr/bin/env python3
"""Indexed bundle plumbing with compiler/export/checker doubles only."""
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


class IndexedBundleTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.obj = audit.ProofAuditor.__new__(audit.ProofAuditor)
        self.obj.evidence_dir = Path(self.temp.name) / 'evidence'
        self.obj.git_head = 'fixture-source'
        self.obj.bwrap = {'sandbox_usable': False}
        self.obj.rss_limit_mb = 3072
        self.obj.compile_timeout = self.obj.checker_timeout = 300
        self.modules = list(audit.INDEXED_RENDERER_MODULES)
        self.obj.mod_info = {m: {'path': m + '.lean'} for m in self.modules}
        self.required = [f'PlacementProof.subject{i}' for i in range(48)]
        self.obj.inventory = {'priority_new_obligations': {'renderer_fast_placement': {
            'fast_placement_regression_subjects': self.required}}}
        self.inspected = {m: {'theorems': [{'name': m + '.theorem', 'helper': False},
                                         {'name': m + '.ignored', 'helper': True}]}
                          for m in self.modules}
        self.inspected[self.modules[0]]['theorems'].extend(
            {'name': name, 'helper': False} for name in self.required)
        self.obj.compile_module = Mock(return_value={'ok': True, 'source_sha256': 'source-sha',
                                                     'olean_sha256': 'olean-sha'})
        self.obj.inspect_modules = Mock(side_effect=lambda _: copy.deepcopy(self.inspected))
        self.obj.compile_synthetic_root = Mock()
        self.obj._collect_transitive_sources = Mock(return_value=[{'path': 'dependency.lean'}])
        self.obj._toolchain_receipt_block = Mock(return_value={'fixture': True})
        self.obj.export_and_replay = Mock(side_effect=lambda **kw: {
            'subjects': {name: {'axioms': []} for name in kw['target_decls']},
            'export_ok': True, 'fixture_only': True})
        self.lock = patch.object(audit, 'acquire_compile_locks_nonblocking',
                                 return_value=contextlib.nullcontext())
        self.lock_mock = self.lock.start()
        self.addCleanup(self.lock.stop)

    def test_exact_modules_subjects_and_retained_export_are_wired(self):
        receipts = self.obj.audit_priority_bundles(['leanchecker'], {'renderer_indexed_base_diff'})
        receipt = receipts['renderer_indexed_base_diff']
        self.assertEqual([call.args[0] for call in self.obj.compile_module.call_args_list], self.modules)
        self.assertEqual(receipt['target_modules'], self.modules)
        self.assertIn('LakeportHost.Renderer.Operations', receipt['target_modules'])
        self.assertIn('LakeportHost.Renderer.Operations.theorem', self.obj.export_and_replay.call_args.kwargs['target_decls'])
        for module in ('LakeportHost.Renderer.Diff.Forest', 'LakeportHost.Renderer.Diff.RemoveCreate'):
            self.assertIn(module, receipt['target_modules'])
            self.assertIn(module + '.theorem', self.obj.export_and_replay.call_args.kwargs['target_decls'])
        self.assertEqual(len(receipt['source_files']), 10)
        self.assertEqual(receipt['fast_placement_regression_48_count'], 48)
        kw = self.obj.export_and_replay.call_args.kwargs
        self.assertEqual(kw['kernels'], ['leanchecker'])
        self.assertTrue(kw['keep_export'])
        self.assertTrue(set(self.required) <= set(kw['target_decls']))
        self.assertIn('FastInitialRegression.theorem', kw['target_decls'])
        self.assertFalse(any(name.endswith('.ignored') for name in kw['target_decls']))
        self.obj._collect_transitive_sources.assert_called_once_with(self.modules)
        self.lock_mock.assert_called_once_with('bundle:renderer_indexed_base_diff')
        path = self.obj.evidence_dir / 'bundles/renderer_indexed_base_diff.json'
        self.assertEqual(json.loads(path.read_text())['coverage_scope'],
                         'ten_modules_including_operations_forest_remove_create_and_fast_initial_regression')
        self.assertFalse((path.parent / 'renderer_fast_placement.json').exists())

    def test_missing_inventory_or_wrong_required_subject_count_refuses_before_compile(self):
        del self.obj.mod_info['FastInitialRegression']
        with self.assertRaisesRegex(RuntimeError, 'missing modules'):
            self.obj.audit_indexed_renderer_bundle([])
        self.obj.compile_module.assert_not_called()
        self.obj.mod_info['FastInitialRegression'] = {'path': 'test.lean'}
        self.required.pop()
        with self.assertRaisesRegex(RuntimeError, 'exact 48'):
            self.obj.audit_indexed_renderer_bundle([])
        self.obj.compile_module.assert_not_called()

    def test_failed_compile_never_exports(self):
        self.obj.compile_module.return_value = {'ok': False}
        with self.assertRaisesRegex(RuntimeError, 'failed to compile'):
            self.obj.audit_indexed_renderer_bundle([])
        self.obj.export_and_replay.assert_not_called()

    def test_inspector_omission_or_empty_module_never_exports(self):
        del self.inspected[self.modules[0]]
        with self.assertRaisesRegex(RuntimeError, 'module inventory mismatch'):
            self.obj.audit_indexed_renderer_bundle([])
        self.inspected[self.modules[0]] = {'theorems': []}
        with self.assertRaisesRegex(RuntimeError, 'no inspected theorem'):
            self.obj.audit_indexed_renderer_bundle([])
        self.obj.export_and_replay.assert_not_called()

    def test_missing_placement_subject_never_exports(self):
        self.inspected[self.modules[0]]['theorems'].pop()
        with self.assertRaisesRegex(RuntimeError, 'omitted placement'):
            self.obj.audit_indexed_renderer_bundle([])
        self.obj.export_and_replay.assert_not_called()

    def test_export_missing_or_extra_subject_cannot_write_bundle(self):
        for subjects in ({}, {'unexpected': {'axioms': []}}):
            self.obj.export_and_replay.side_effect = None
            self.obj.export_and_replay.return_value = {'subjects': subjects}
            with self.subTest(subjects=subjects), self.assertRaisesRegex(RuntimeError, 'export subject inventory'):
                self.obj.audit_indexed_renderer_bundle([])
            self.assertFalse((self.obj.evidence_dir / 'bundles/renderer_indexed_base_diff.json').exists())


if __name__ == '__main__':
    unittest.main()
