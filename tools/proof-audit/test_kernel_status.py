"""Diagnostic classification only; these controls do not execute a logical kernel."""
import pathlib
import unittest
from audit import (
    LEAN4LEAN_FUEL_CONFIG,
    REQUIRED_SPLIT_GUARD_SUBJECTS,
    SUPPORTED_BUNDLES,
    build_lean4lean_cmd,
    classify_kernel_status,
)


class KernelStatusTests(unittest.TestCase):
    def row(self, stderr='', **changes):
        return {'ok': False, 'rc': -6, 'stdout': '', 'stderr': stderr, **changes}

    def test_abort_without_stack_diagnostic_remains_failure(self):
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row()), 'fail')
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row(
            "thread 'main' panicked: assertion failed: proof is not well typed")), 'fail')

    def test_explicit_rust_stack_overflow_is_a_checker_limit(self):
        text = "\nthread 'main' (1) has overflowed its stack\nfatal runtime error: stack overflow, aborting\n"
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row(text)), 'checker_limit_stack_overflow')
        self.assertEqual(classify_kernel_status('leanchecker', self.row(text)), 'fail')
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row('has overflowed its stack')), 'fail')

    def test_pass_and_enforced_budget_have_priority(self):
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row(ok=True, rc=0)), 'pass')
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row(budget_refused=True)), 'budget_refused')
        self.assertEqual(classify_kernel_status('nanoda_bin', self.row(killed_reason='rss limit')), 'budget_refused')

    def test_lean4lean_command_uses_explicit_finite_fuel_bounds(self):
        self.assertEqual(
            set(LEAN4LEAN_FUEL_CONFIG),
            {'whnf', 'whnfEager', 'lazyDelta', 'etaExpand', 'recDepth', 'inductiveFuel'},
        )
        for field, value in LEAN4LEAN_FUEL_CONFIG.items():
            self.assertIsInstance(value, int, field)
            self.assertGreater(value, 0, field)
        cmd = build_lean4lean_cmd(pathlib.Path('/tc/bin/lean4lean'), pathlib.Path('/tmp/pkg.ndjson'))
        self.assertEqual(cmd[0], '/tc/bin/lean4lean')
        self.assertEqual(cmd[-2:], ['--import', '/tmp/pkg.ndjson'])
        for field, value in LEAN4LEAN_FUEL_CONFIG.items():
            self.assertIn(f'--config:{field}={value}', cmd[1:-2])

    def test_required_split_guards_bundle_and_subjects_registered(self):
        self.assertIn('required_split_guards', SUPPORTED_BUNDLES)
        self.assertEqual(
            set(REQUIRED_SPLIT_GUARD_SUBJECTS),
            {
                'LakeportCli.WasmSplit.admitSplitOutcome_required_failure',
                'LakeportCli.WasmSplit.admitSplitOutcome_required_success',
                'LakeportCli.WasmSplit.admitSplitOutcome_auto',
                'LakeportCli.WasmSplit.makeSplitStartupDescriptor_rejects_bad_digest',
                'LakeportCli.WasmSplit.makeSplitStartupDescriptorForMode_rejects_bad_digest',
                'LakeportCli.WasmSplit.admitSplitPlan_sound_disjoint',
                'LakeportCli.WasmSplit.admitSplitPlan_sound_init_closed',
                'LakeportCli.WasmSplit.admitSplitPlan_sound_placeholder_safe',
            },
        )


if __name__ == '__main__':
    unittest.main()
