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


if __name__ == '__main__':
    unittest.main()
