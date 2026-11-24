"""Scope reporting controls; these tests execute no Lean proof checker."""
import unittest
from audit import ProofAuditor


class PackageCoverageTests(unittest.TestCase):
    def test_cli_reports_excluded_theorems_without_claiming_bundle_coverage(self):
        runner = ProofAuditor.__new__(ProofAuditor)
        scope, note = runner._package_coverage_scope('lakeport-cli', [
            {'module': 'LakeportCli.Build.LeanScheduler', 'theorems_total': 72},
            {'module': 'LakeportCli.WasmSplit', 'theorems_total': 4},
            {'module': 'LakeportCli.InitSemanticSpec', 'theorems_total': 48},
            {'module': 'LakeportCli.Main', 'theorems_total': 0},
        ], {})
        self.assertEqual(scope, 'selected_proof_module_only')
        self.assertIn('52 static theorem declarations', note)
        self.assertIn('not full CLI proof coverage', note)
        self.assertIn('verified independently', note)

    def test_full_library_and_example_exclusion_remain_explicit(self):
        runner = ProofAuditor.__new__(ProofAuditor)
        self.assertEqual(runner._package_coverage_scope('regular', [{'module': 'M'}], {})[0], 'complete_library')
        self.assertEqual(runner._package_coverage_scope('example', [{'module': 'M'}], {
            'counts_by_category': {'example_bound_library': {'files': 2}}
        })[0], 'complete_library_excl_example_bound')


if __name__ == '__main__':
    unittest.main()
