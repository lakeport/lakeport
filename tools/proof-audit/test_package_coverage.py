"""Scope reporting controls; these tests execute no Lean proof checker."""
import unittest
from audit import ProofAuditor


class PackageCoverageTests(unittest.TestCase):
    def test_cli_targets_every_library_module_including_zero_static_theorems(self):
        from unittest.mock import Mock
        runner = ProofAuditor.__new__(ProofAuditor)
        files = [
            {'module': 'LakeportCli.Build.LeanScheduler', 'theorems_total': 72, 'category': 'public_proof_library'},
            {'module': 'LakeportCli.WasmSplit', 'theorems_total': 4, 'category': 'public_proof_library'},
            {'module': 'LakeportCli.InitSemanticSpec', 'theorems_total': 48, 'category': 'public_proof_library'},
            {'module': 'LakeportCli.Main', 'theorems_total': 0, 'category': 'public_proof_library'},
            {'module': 'StandaloneTest', 'theorems_total': 3, 'category': 'current_test_harness'},
            {'module': None, 'theorems_total': 1, 'category': 'current_test_harness'},
        ]
        runner.pkg_info = {'lakeport-cli': {'files': files}}
        scope, note = runner._package_coverage_scope('lakeport-cli', files[:4], {})
        self.assertEqual(scope, 'complete_library')
        self.assertIn('All package library modules', note)
        class StopBeforeCompile(Exception):
            pass
        runner._topo_closure = Mock(side_effect=StopBeforeCompile)
        with self.assertRaises(StopBeforeCompile):
            runner.audit_package('lakeport-cli', [], False)
        self.assertEqual(runner._topo_closure.call_args.args[0], [
            'LakeportCli.Build.LeanScheduler', 'LakeportCli.WasmSplit',
            'LakeportCli.InitSemanticSpec', 'LakeportCli.Main',
        ])

    def test_full_library_and_example_exclusion_remain_explicit(self):
        runner = ProofAuditor.__new__(ProofAuditor)
        self.assertEqual(runner._package_coverage_scope('regular', [{'module': 'M'}], {})[0], 'complete_library')
        self.assertEqual(runner._package_coverage_scope('example', [{'module': 'M'}], {
            'counts_by_category': {'example_bound_library': {'files': 2}}
        })[0], 'complete_library_excl_example_bound')

class PackageSubjectAccountingTests(unittest.TestCase):
    def test_shared_equation_name_is_replayed_once_with_occurrences_retained(self):
        import pathlib
        import tempfile
        from unittest.mock import Mock
        shared = 'Shared.case._sparseCasesOn_1.else_eq'
        names = ['A', 'B']
        runner = ProofAuditor.__new__(ProofAuditor)
        files = [{'module': n, 'category': 'public_proof_library', 'theorems_total': 1} for n in names]
        runner.pkg_info = {'fixture': {'files': files, 'in_doc263_historical_28': False,
                                      'm7_library_trust_inventory': {}}}
        runner.mod_info = {n: {'path': n + '.lean', 'theorems_total': 1} for n in names}
        runner._topo_closure = lambda _: names
        runner.compile_module = lambda _: {'ok': True, 'cached': True, 'source_sha256': 'src', 'olean_sha256': 'olean'}
        runner._collect_transitive_sources = lambda _: []
        runner.inspect_modules = lambda _: {n: {
            'theorems_count': 1, 'theorems': [{'name': shared, 'private': False, 'helper': False,
                'helper_kind': 'user_theorem', 'axioms': []}],
            'axioms_declared': [], 'opaques_declared': [], 'non_safe_defs': [],
        } for n in names}
        runner.compile_synthetic_root = Mock()
        runner.export_and_replay = Mock(return_value={
            'export_ok': True, 'export_bytes': 1, 'export_sha256': 'export', 'ndjson_policy_ok': True,
            'subjects_count': 1, 'subjects': {shared: {}},
            'kernels': {'leanchecker': {'status': 'pass', 'wall_s': 0, 'peak_rss_mb': 0}},
        })
        runner._toolchain_receipt_block = lambda: {}
        runner.git_head = 'test'; runner.bwrap = {}; runner.rss_limit_mb = 3072
        runner.compile_timeout = 300; runner.checker_timeout = 300
        with tempfile.TemporaryDirectory() as td:
            runner.evidence_dir = pathlib.Path(td)
            receipt = runner.audit_package('fixture', ['leanchecker'], True)
        self.assertEqual(runner.export_and_replay.call_args.kwargs['target_decls'], [shared])
        self.assertEqual(receipt['non_helper_theorems_total'], 1)
        self.assertEqual(receipt['user_declared_theorems_kernel'], 1)
        self.assertEqual(receipt['non_helper_public_theorems'], 1)
        self.assertEqual(receipt['non_helper_theorem_occurrences_total'], 2)
        self.assertEqual(receipt['duplicate_non_helper_subject_occurrences'], {shared: 2})
        self.assertEqual(len(receipt['modules']), 2)


if __name__ == '__main__':
    unittest.main()
