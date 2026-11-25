"""Source-resolution controls only; no Lean compilation or harness execution."""
import pathlib
import tempfile
import unittest
from harness_audit import prepare_namespace_overlay
from harness_plan import Context, HarnessPlanError, select_harnesses


class HarnessPlanTests(unittest.TestCase):
    def test_selection_is_complete_and_keeps_current_failures_selected(self):
        inv = {'packages': [{'package': 'p', 'files': [
            {'path': 'p/tests/A.lean', 'category': 'current_test_harness'},
            {'path': 'p/tests/Fail.lean', 'category': 'current_test_harness'},
            {'path': 'p/Old.lean', 'category': 'deliberate_negative_or_canary_fixture'},
            {'path': 'p/Lib.lean', 'category': 'public_proof_library'},
        ]}]}
        self.assertEqual([x['path'] for x in select_harnesses(inv)], ['p/tests/A.lean', 'p/tests/Fail.lean'])
        inv['packages'][0]['files'].append(inv['packages'][0]['files'][0])
        with self.assertRaises(HarnessPlanError): select_harnesses(inv)

    def test_local_closure_and_explicit_library_and_stock_leaves(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td); tests = root/'pkg/tests'; tests.mkdir(parents=True)
            (tests/'A.lean').touch(); (tests/'B.lean').touch()
            tc = root/'tc'; (tc/'lib/lean').mkdir(parents=True); (tc/'lib/lean/Init.olean').touch()
            lib = {'Lib': {'path': 'pkg/Lib.lean', 'src_root': 'pkg', 'category': 'public_proof_library'}}
            context = Context(root, {'path': 'pkg/tests/Top.lean', 'package': 'p'}, lib, tc)
            headers = {'A.lean': {'imports': ['B','Lib']}, 'B.lean': {'imports': ['Init']}}
            fixtures, leaves = context.closure(['A'], lambda p: headers[p.name])
            self.assertEqual([s.module for s in fixtures], ['B','A'])
            self.assertEqual({s.module for s in leaves}, {'Lib','Init'})
            self.assertEqual(context.resolve('Lib').kind, 'library')

    def test_missing_ambiguous_and_cyclic_imports_fail_closed(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td); a=root/'a'; b=root/'b'; a.mkdir(); b.mkdir()
            (a/'M.lean').touch(); (b/'M.lean').touch()
            c=Context(root, {'path':'a/Top.lean','package':'p'}, {}, root/'tc')
            with self.assertRaises(HarnessPlanError): c.resolve('Missing')
            c.roots=[a,b]
            with self.assertRaises(HarnessPlanError): c.resolve('M')
            c.roots=[a]
            with self.assertRaises(HarnessPlanError): c.closure(['M'],lambda _: {'imports':['M']})
            for name in ['../escape','A..B','A/B']:
                with self.assertRaises(ValueError): c.resolve(name)

    def test_alias_and_example_dependency_do_not_widen_library_classification(self):
        with tempfile.TemporaryDirectory() as td:
            root=pathlib.Path(td); alias=root/'Aliased.lean'; alias.touch()
            lib={'Example': {'path':'examples/Example.lean','src_root':'examples','category':'example_bound_library'}}
            c=Context(root,{'path':'p/Test.lean','package':'p'},lib,root/'tc',{'Alias':alias})
            self.assertEqual(c.resolve('Alias').kind,'aliased_fixture')
            self.assertEqual(c.resolve('Example').kind,'example_fixture')
            self.assertEqual(lib['Example']['category'],'example_bound_library')

    def test_namespace_overlay_mirrors_siblings_without_shadowing_or_overwriting_target(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            base1 = root / 'lib_olean'
            base2 = root / 'cli_olean'
            overlay = root / 'overlay'
            (base1 / 'LakeportWeb' / 'Wire').mkdir(parents=True)
            (base2 / 'LakeportWeb').mkdir(parents=True)
            (base1 / 'LakeportWeb.olean').write_bytes(b'top')
            (base1 / 'LakeportWeb' / 'Consumer.olean').write_bytes(b'lib-consumer')
            (base1 / 'LakeportWeb' / 'Consumer.olean.audit_meta.json').write_text('{}')
            (base1 / 'LakeportWeb' / 'Wire' / 'Sub.olean.private').write_bytes(b'priv')
            (base1 / 'LakeportWeb' / 'Wire' / 'Sub.ir').write_bytes(b'ir')
            (base1 / 'LakeportWeb' / 'Wire' / 'Sub.ir.sig').write_bytes(b'irsig')
            (base1 / 'LakeportWeb' / 'Entry.olean').write_bytes(b'stale-target')
            (base2 / 'LakeportWeb' / 'Consumer.olean').write_bytes(b'lower-priority')
            (base2 / 'LakeportWeb' / 'CliOnly.olean').write_bytes(b'cli-only')

            output = overlay / 'LakeportWeb' / 'Entry.olean'
            prepare_namespace_overlay(overlay, 'LakeportWeb.Entry', [base1, base2], output)

            self.assertTrue((overlay / 'LakeportWeb.olean').is_symlink())
            self.assertEqual((overlay / 'LakeportWeb' / 'Consumer.olean').read_bytes(), b'lib-consumer')
            self.assertEqual((overlay / 'LakeportWeb' / 'Wire' / 'Sub.olean.private').read_bytes(), b'priv')
            self.assertEqual((overlay / 'LakeportWeb' / 'Wire' / 'Sub.ir').read_bytes(), b'ir')
            self.assertEqual((overlay / 'LakeportWeb' / 'Wire' / 'Sub.ir.sig').read_bytes(), b'irsig')
            self.assertEqual((overlay / 'LakeportWeb' / 'CliOnly.olean').read_bytes(), b'cli-only')
            self.assertFalse((overlay / 'LakeportWeb' / 'Consumer.olean.audit_meta.json').exists())
            self.assertFalse(output.exists() or output.is_symlink())

            # Compiling a sibling later unlinks any pre-existing symlink at that target path.
            consumer_out = overlay / 'LakeportWeb' / 'Consumer.olean'
            self.assertTrue(consumer_out.is_symlink())
            prepare_namespace_overlay(overlay, 'LakeportWeb.Consumer', [base1, base2], consumer_out)
            self.assertFalse(consumer_out.exists() or consumer_out.is_symlink())

            # Single-segment modules do not create package overlays.
            overlay2 = root / 'overlay2'
            prepare_namespace_overlay(overlay2, 'LakeportWeb', [base1], overlay2 / 'LakeportWeb.olean')
            self.assertFalse(overlay2.exists())


if __name__ == '__main__': unittest.main()
