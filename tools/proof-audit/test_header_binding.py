"""Pure reporter-envelope controls; no parser/compiler/replay coverage."""
import json
import unittest

from header_binding import HeaderBindingError, admit_headers, check_compiled_imports, admit_inspected_modules


class HeaderBindingTests(unittest.TestCase):
    def payload(self, rows):
        return json.dumps({'schema': 'lakeport.proof-audit.headers/1', 'headers': rows})

    def row(self, path='a.lean', imports=None):
        return {'path': path, 'imports': ['Sub.Mod', 'Dep Space', 'Dep_α'] if imports is None else imports, 'is_split_module': True}

    def test_exact_rows_normalized_names_and_duplicate_imports(self):
        rows = admit_headers(self.payload([self.row(imports=['Sub.Mod','Sub.Mod','Dep_α'])]), {'a.lean'})
        self.assertEqual(rows['a.lean']['imports'], ['Sub.Mod','Dep_α'])

    def test_missing_extra_or_duplicate_rows_refused(self):
        for rows in ([], [self.row('other.lean')], [self.row(),self.row()], [self.row(),self.row('other.lean')]):
            with self.subTest(rows=rows), self.assertRaises(HeaderBindingError): admit_headers(self.payload(rows), {'a.lean'})

    def test_malformed_flags_names_and_envelopes_refused(self):
        for row in ({**self.row(),'is_split_module':1}, {**self.row(),'imports':None}, {**self.row(),'imports':[1]},
                    {**self.row(),'imports':['']}, {**self.row(),'imports':['../escape']},
                    {**self.row(),'imports':['A..B']}, {**self.row(),'imports':['A\\B']}, {**self.row(),'extra':True}):
            with self.subTest(row=row), self.assertRaises(HeaderBindingError): admit_headers(self.payload([row]), {'a.lean'})
        for text in ('{}', '[]', '{"schema":"lakeport.proof-audit.headers/1","schema":"lakeport.proof-audit.headers/1","headers":[]}',
                     self.payload([self.row()]).replace('"is_split_module": true', '"is_split_module": true, "is_split_module": true')):
            with self.assertRaises(HeaderBindingError): admit_headers(text, {'a.lean'})

    def test_compiled_repository_imports_and_split_flag_must_match(self):
        info = self.row(imports=['Dep', 'Init'])
        check_compiled_imports('M', {'imports':['Dep','Init','External.Toolchain'], 'is_split_module':True}, info, {'M','Dep','Missed'})
        for data in ({'imports':['Dep','Missed'], 'is_split_module':True}, {'imports':[], 'is_split_module':True},
                     {'imports':['Dep'], 'is_split_module':False}, {'imports':['Dep']}, {'imports':None,'is_split_module':True}):
            with self.subTest(data=data), self.assertRaises(HeaderBindingError): check_compiled_imports('M',data,info,{'M','Dep','Missed'})

    def test_inspection_envelope_requires_exact_module_set(self):
        info = {'M':self.row(imports=['Dep']), 'Dep':self.row(imports=[])}
        good = {'M':{'imports':['Dep'], 'is_split_module':True, 'theorems':[]}}
        self.assertEqual(admit_inspected_modules(json.dumps(good), {'M'}, info), good)
        for bad in ({}, {**good,'Extra':{}}, {'M':[]}, {'M':{'imports':[], 'is_split_module':True}}):
            with self.assertRaises(HeaderBindingError): admit_inspected_modules(json.dumps(bad), {'M'}, info)

    def test_example_bound_library_deferred_at_bind_but_refused_at_compile(self):
        import pathlib, tempfile
        from unittest import mock
        import audit as pa

        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            src_ex = root / 'ExampleBound.lean'
            src_reg = root / 'Regular.lean'
            src_ex.write_text('import MissingExample\n', encoding='utf-8')
            src_reg.write_text('import MissingDep\n', encoding='utf-8')
            tc = root / 'tc'
            (tc / 'lib/lean').mkdir(parents=True)

            def make_runner(mod_info):
                r = pa.ProofAuditor.__new__(pa.ProofAuditor)
                r.mod_info = mod_info
                r.tc_dir = tc
                r.cache_dir = root
                r.olean_dir = root / 'olean'
                r.tmp_dir = root / 'tmp'
                r.compile_timeout = 30
                r.rss_limit_mb = 512.0
                r.baseline_oom_kill = {}
                r.compiled_ok = {}
                r.compile_failed = {}
                r._ensure_inspector_bin = lambda: root / 'inspect_module'
                return r

            # Regular module with unaccounted import must fail immediately in _bind_official_headers.
            reg_runner = make_runner({
                'Regular': {
                    'path': 'Regular.lean',
                    'abs_path': src_reg,
                    'sha256': pa.sha256_file(src_reg),
                    'category': 'package_library',
                    'imports': [],
                },
            })
            reg_out = self.payload([{'path': str(src_reg), 'imports': ['MissingDep'], 'is_split_module': False}])
            with mock.patch.object(pa, 'check_resource_guard'), \
                 mock.patch.object(pa, 'run_bounded', return_value={'ok': True, 'stdout': reg_out, 'stderr': ''}):
                with self.assertRaisesRegex(RuntimeError, 'Unaccounted header dependency: Regular imports MissingDep'):
                    reg_runner._bind_official_headers()

            # example_bound_library is allowed through _bind_official_headers so unrelated bundles can run,
            # but compile_module still refuses its unaccounted import unconditionally.
            ex_runner = make_runner({
                'ExampleBound': {
                    'path': 'ExampleBound.lean',
                    'abs_path': src_ex,
                    'sha256': pa.sha256_file(src_ex),
                    'category': 'example_bound_library',
                    'imports': [],
                },
            })
            ex_out = self.payload([{'path': str(src_ex), 'imports': ['MissingExample'], 'is_split_module': False}])
            with mock.patch.object(pa, 'check_resource_guard'), \
                 mock.patch.object(pa, 'run_bounded', return_value={'ok': True, 'stdout': ex_out, 'stderr': ''}):
                ex_runner._bind_official_headers()
            self.assertEqual(ex_runner.mod_info['ExampleBound']['imports'], ['MissingExample'])
            with self.assertRaisesRegex(RuntimeError, 'Unaccounted header dependency: ExampleBound imports MissingExample'):
                ex_runner.compile_module('ExampleBound')


if __name__ == '__main__':
    unittest.main()
