"""Diagnostic classification only; these controls do not execute a logical kernel."""
import unittest
from audit import classify_kernel_status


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


if __name__ == '__main__':
    unittest.main()
