#!/usr/bin/env python3
"""Command admission/result plumbing tests with recording doubles; no Lean/tools."""
import contextlib
import copy
import io
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit


def replay(kernels):
    return {'export_ok': True, 'ndjson_policy_ok': True, 'subjects_count': 1,
            'kernels': {name: {'ok': True, 'rc': 0} for name in kernels},
            'all_kernels_ok': bool(kernels)}


def package(kernels):
    return {'kernel_compile_and_axiom_ok': True, 'modules_targeted': 1,
            'modules_compiled_ok': 1, 'non_helper_theorems_total': 1,
            'coverage_scope': 'complete_library', 'replay': replay(kernels) if kernels else None}


class AuditCommandTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.inventory = self.root / 'inventory.json'
        self.inventory.write_text(json.dumps({'packages': [{'package': 'lakeport-core'}, {'package': 'new-inventory-package'}]}))
        self.counter = 0
        self.package_override = None
        self.bundle_override = None
        self.harnesses = [{'ok': True}]
        self.calls = []

    def tearDown(self):
        self.temp.cleanup()

    def run_command(self, extra, *, initialization_error=None, package_error=None):
        self.counter += 1
        evidence = self.root / f'evidence-{self.counter}'
        cache = self.root / f'cache-{self.counter}'
        def constructor(**kw):
            if initialization_error:
                raise initialization_error
            kw['evidence_dir'].mkdir()
            def bundles(*, kernels, selected):
                self.calls.append(('bundles', list(kernels), selected))
                if self.bundle_override is not None:
                    return self.bundle_override
                return {name: {'replay': replay(kernels)} for name in (selected or audit.SUPPORTED_BUNDLES)}
            def audit_package(*, pkg_name, kernels, keep_export):
                self.calls.append(('package', pkg_name, list(kernels)))
                if package_error:
                    raise package_error
                return copy.deepcopy(self.package_override) if self.package_override is not None else package(kernels)
            return SimpleNamespace(evidence_dir=kw['evidence_dir'], baseline_res={'cgroup_oom_kill': 11},
                                   peak_compile_rss_mb=0, peak_export_rss_mb=0, peak_checker_rss_mb=0,
                                   audit_priority_bundles=bundles, audit_package=audit_package,
                                   audit_test_harnesses=lambda: self.harnesses)
        construct = Mock(side_effect=constructor)
        guard = Mock(return_value={'cgroup_oom_kill': 11})
        with patch.object(audit, 'ProofAuditor', construct), patch.object(audit, 'check_resource_guard', guard), \
             patch.object(audit, 'read_resources', return_value={'stubbed': True}), \
             patch.object(audit, 'acquire_compile_locks_nonblocking', return_value=contextlib.nullcontext()), \
             contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            try:
                rc = audit.main(['--inventory', str(self.inventory), '--evidence-dir', str(evidence), '--cache-dir', str(cache), *extra])
            except SystemExit as error:
                rc = error.code
        result_path = evidence / 'run-result.json'
        result = json.loads(result_path.read_text()) if result_path.exists() else None
        return rc, result, construct, guard, evidence, cache

    def test_invalid_requests_and_nonfinite_budgets_do_nothing(self):
        for args in ([], ['--bundle', 'renderer_unknown'], ['--bundle', ','],
                     ['--bundle', 'scheduler,scheduler'], ['--bundle', 'scheduler,typo'],
                     ['--packages', 'not-a-package'], ['--packages', 'all,lakeport-core'],
                     ['--packages', ','], ['--bundle', 'scheduler', '--kernels', 'typo'],
                     ['--bundle', 'scheduler', '--kernels', ''],
                     ['--bundle', 'scheduler', '--kernels', 'leanchecker,leanchecker'],
                     ['--bundle', 'scheduler', '--kernels', 'none,leanchecker'],
                     ['--bundle', 'scheduler', '--rss-limit-mb', 'nan'],
                     ['--bundle', 'scheduler', '--rss-limit-mb', 'inf'],
                     ['--bundle', 'scheduler', '--rss-limit-mb', '0'],
                     ['--bundle', 'scheduler', '--rss-limit-mb', '4096'],
                     ['--bundle', 'scheduler', '--compile-timeout', '0'],
                     ['--bundle', 'scheduler', '--checker-timeout', '-1']):
            with self.subTest(args=args):
                rc, result, constructor, guard, evidence, cache = self.run_command(args)
                self.assertEqual(rc, 2)
                self.assertIsNone(result)
                constructor.assert_not_called()
                guard.assert_not_called()
                self.assertFalse(evidence.exists())
                self.assertFalse(cache.exists())

    def test_all_includes_new_packages_from_inventory(self):
        rc, result, *_ = self.run_command(['--packages', 'all', '--kernels', 'none'])
        self.assertEqual(rc, 0)
        self.assertEqual([x[1] for x in self.calls], ['lakeport-core', 'new-inventory-package'])
        self.assertEqual(result['requested_kernels'], [])

    def test_none_never_silently_runs_six_bundle_kernels(self):
        rc, result, *_ = self.run_command(['--bundle', 'scheduler', '--kernels', 'none'])
        self.assertEqual(rc, 0)
        self.assertEqual(self.calls, [('bundles', [], {'scheduler'})])
        self.assertEqual(result['units'][0]['kernels_executed'], [])

    def test_indexed_renderer_is_an_explicit_supported_selector(self):
        rc, result, *_ = self.run_command(['--bundle', 'renderer_indexed_base_diff', '--kernels', 'none'])
        self.assertEqual(rc, 0)
        self.assertEqual(self.calls, [('bundles', [], {'renderer_indexed_base_diff'})])
        self.assertEqual(result['units'][0]['name'], 'renderer_indexed_base_diff')

    def test_initializer_is_an_explicit_supported_selector(self):
        rc, result, *_ = self.run_command(['--bundle', 'initializer_semantics', '--kernels', 'none'])
        self.assertEqual(rc, 0)
        self.assertEqual(self.calls, [('bundles', [], {'initializer_semantics'})])
        self.assertEqual(result['units'][0]['name'], 'initializer_semantics')
        self.assertEqual(result['units'][0]['kernels_executed'], [])

    def test_contradictory_success_counters_do_not_hide_kernel_failure(self):
        self.package_override = package(audit.ALL_KERNELS)
        self.package_override['replay'].update(all_kernels_ok=True, kernels_passed_count=6)
        self.package_override['replay']['kernels']['nanoda_bin'] = {'ok': False, 'rc': -6, 'status': 'checker_limit_stack_overflow'}
        rc, result, *_ = self.run_command(['--packages', 'lakeport-core'])
        self.assertEqual(rc, 1)
        self.assertFalse(result['requested_checks_passed'])
        self.assertIn('nanoda_bin', ' '.join(result['units'][0]['errors']))

    def test_compile_axiom_and_harness_failures_propagate(self):
        for field, value in [('kernel_compile_and_axiom_ok', False), ('modules_compiled_ok', 0)]:
            with self.subTest(field=field):
                self.package_override = package([])
                self.package_override[field] = value
                rc, result, *_ = self.run_command(['--packages', 'lakeport-core', '--kernels', 'none'])
                self.assertEqual(rc, 1)
                self.assertFalse(result['units'][0]['ok'])
        self.harnesses = [{'ok': False, 'status': 'dependency_compile_failed'}]
        rc, result, *_ = self.run_command(['--test-harnesses'])
        self.assertEqual(rc, 1)
        self.assertFalse(result['requested_checks_passed'])

    def test_export_policy_and_missing_kernel_rows_cannot_pass(self):
        for mutation in ('export', 'policy', 'missing_kernel', 'extra_kernel', 'empty_subjects', 'bool_rc'):
            bad = package(['leanchecker'])
            if mutation == 'export': bad['replay']['export_ok'] = False
            if mutation == 'policy': bad['replay']['ndjson_policy_ok'] = False
            if mutation == 'missing_kernel': bad['replay']['kernels'] = {}
            if mutation == 'extra_kernel': bad['replay']['kernels']['nanoda_bin'] = {'ok': True, 'rc': 0}
            if mutation == 'empty_subjects': bad['replay']['subjects_count'] = 0
            if mutation == 'bool_rc': bad['replay']['kernels']['leanchecker']['rc'] = False
            with self.subTest(mutation=mutation):
                self.assertFalse(audit.audit_unit_result('package', 'fixture', bad, ['leanchecker'])['ok'])

    def test_a_requested_bundle_cannot_disappear(self):
        self.bundle_override = {}
        rc, result, *_ = self.run_command(['--bundle', 'scheduler'])
        self.assertEqual(rc, 1)
        self.assertFalse(result['requested_checks_passed'])

    def test_resource_and_lock_refusals_keep_distinct_exit_codes(self):
        rc, *_ = self.run_command(['--packages', 'lakeport-core'], initialization_error=audit.ResourceGuardHalt('fixture guard refusal'))
        self.assertEqual(rc, 2)
        rc, result, *_ = self.run_command(['--packages', 'lakeport-core'], package_error=audit.LockBusyRefusal('fixture lock busy'))
        self.assertEqual(rc, 3)
        self.assertFalse(result['requested_checks_passed'])

    def test_zero_theorem_package_has_explicit_zero_replay_scope(self):
        self.package_override = {'kernel_compile_and_axiom_ok': True, 'modules_targeted': 0,
                                 'modules_compiled_ok': 0, 'non_helper_theorems_total': 0,
                                 'coverage_scope': 'no_library_modules_test_only', 'replay': None}
        rc, result, *_ = self.run_command(['--packages', 'lakeport-core'])
        self.assertEqual(rc, 0)
        row = result['units'][0]
        self.assertEqual(row['coverage_scope'], 'no_library_modules_test_only')
        self.assertEqual(row['theorem_subjects'], 0)
        self.assertEqual(row['kernels_executed'], [])

    def test_programmatic_unknown_bundle_rejected_before_mkdir(self):
        evidence = self.root / 'uncreated'
        obj = SimpleNamespace(evidence_dir=evidence)
        with self.assertRaises(ValueError):
            audit.ProofAuditor.audit_priority_bundles(obj, [], selected={'typo'})
        self.assertFalse(evidence.exists())


if __name__ == '__main__':
    unittest.main()
