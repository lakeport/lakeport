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


if __name__ == '__main__':
    unittest.main()
