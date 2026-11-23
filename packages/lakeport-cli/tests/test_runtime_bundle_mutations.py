"""Small checksum-coherence tests; no tar/SDK/CLI/compiler execution."""
import ast
import json
import pathlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
from runtime_bundle_mutations import ARCHIVE, HISTORICAL, RELOCATION, MANIFEST, KINDS, encode, sha, mutate_closure_bijection, appended_object_member
from test_runtime_bundle_packager import make_ar, PKG_SH, TASK_BASE


class ClosureMutationTests(unittest.TestCase):
    def setUp(self):
        self.names = ['LakeportHost.Renderer.ExampleLongModule', 'Second']
        archive = make_ar([(n + '.o', b'\0asm\1\0\0\0') for n in self.names])
        hist = encode({'modules': [{'module': n, 'source_sha256': 'a' * 64} for n in self.names],
                       'archives': {'/original/archives/libComponentEntry2Closure.a': sha(archive)}})
        reloc = encode({'historical_receipt_sha256': sha(hist), 'closure_archive_sha256': sha(archive),
                        'module_count': 2, 'wasm_v1_archive_member_counts': {ARCHIVE: 2}})
        self.files = {ARCHIVE: archive, HISTORICAL: hist, RELOCATION: reloc}
        self.files[MANIFEST] = encode({'files': {n: sha(b) for n, b in self.files.items()}})
        body = next(b for b in re.findall(r"<<'PY'\n(.*?)\nPY", PKG_SH.read_text(), re.S)
                    if 'def inspect_wasm_ar_archive' in b)
        nodes = [n for n in ast.parse(body).body if
                 (isinstance(n, ast.FunctionDef) and n.name in {'classify_non_wasm_member', 'inspect_wasm_ar_archive'}) or
                 (isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id in
                  {'WASM_V1_MAGIC', 'AR_SPECIAL_MEMBERS'} for t in n.targets))]
        scope = {'pathlib': pathlib}
        exec(compile(ast.Module(body=nodes, type_ignores=[]), str(PKG_SH), 'exec'), scope)
        self.inspect = scope['inspect_wasm_ar_archive']

    def test_mutations_reach_bijection_checks_with_consistent_hashes(self):
        original = dict(self.files)
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='bijection-fixture-', dir=TASK_BASE) as work:
            path = Path(work) / 'archive.a'
            for kind in KINDS:
                with self.subTest(kind=kind):
                    result = mutate_closure_bijection(self.files, kind)
                    self.assertEqual(self.files, original)
                    manifest, hist, reloc = [json.loads(result[n]) for n in (MANIFEST, HISTORICAL, RELOCATION)]
                    for n in (ARCHIVE, HISTORICAL, RELOCATION):
                        self.assertEqual(manifest['files'][n], sha(result[n]))
                    self.assertEqual(reloc['historical_receipt_sha256'], sha(result[HISTORICAL]))
                    self.assertEqual(reloc['closure_archive_sha256'], sha(result[ARCHIVE]))
                    self.assertEqual(next(iter(hist['archives'].values())), sha(result[ARCHIVE]))
                    path.write_bytes(result[ARCHIVE])
                    members = self.inspect('fixture.a', path)
                    names = [row['module'] for row in hist['modules']]
                    self.assertEqual(reloc['module_count'], len(names))
                    self.assertEqual(reloc['wasm_v1_archive_member_counts'][ARCHIVE], len(members))
                    exact = len(names) == len(set(names)) and len(members) == len(set(members)) and set(members) == {n + '.o' for n in names}
                    self.assertFalse(exact, kind)
                    expected = [n + '.o' for n in self.names]
                    if kind == 'extra-object':
                        expected.append('LakeportFixtureUnattested.o')
                    elif kind == 'duplicate-object':
                        expected.append(self.names[0] + '.o')
                    self.assertEqual(members, expected, 'only the intended member delta is allowed')
                    if kind != 'duplicate-module-row':
                        self.assertTrue(result[ARCHIVE].startswith(original[ARCHIVE]))
                    # Independent real ar listing catches a second GNU // table,
                    # which the installer's streaming parser can otherwise accept.
                    if shutil.which('ar'):
                        listed = subprocess.run(['ar', 't', str(path)], check=True,
                                                capture_output=True, text=True, timeout=5)
                        self.assertEqual(listed.stdout.splitlines(), expected)

    def test_inline_names_preserve_unicode_lengths_and_member_alignment(self):
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='bsd-member-fixture-', dir=TASK_BASE) as work:
            path = Path(work) / 'archive.a'
            base = self.files[ARCHIVE]
            for name in ('秘密.module.o', 'x.o', 'ModuleWithAnEspeciallyLongName.o'):
                for payload in (b'\0asm\1\0\0\0', b'\0asm\1\0\0\0x'):
                    with self.subTest(name=name, length=len(payload)):
                        member = appended_object_member(name, payload)
                        self.assertEqual(len(member) % 2, 0)
                        path.write_bytes(base + member)
                        self.assertEqual(self.inspect('fixture.a', path),
                                         [n + '.o' for n in self.names] + [name])
                        if shutil.which('ar'):
                            listed = subprocess.run(['ar', 't', str(path)], check=True,
                                                    capture_output=True, text=True, timeout=5)
                            self.assertEqual(listed.stdout.splitlines(),
                                             [n + '.o' for n in self.names] + [name])
        for name in ('', 'dir/name.o', 'dir\\name.o', 'bad\nname.o', 'bad\0name.o'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                appended_object_member(name, b'\0asm\1\0\0\0')

    def test_invalid_kind_or_ambiguous_base_is_rejected(self):
        with self.assertRaises(ValueError): mutate_closure_bijection(self.files, 'unknown')
        hist = json.loads(self.files[HISTORICAL]); hist['modules'].append(hist['modules'][0])
        with self.assertRaises(ValueError): mutate_closure_bijection({**self.files, HISTORICAL: encode(hist)}, 'extra-object')
        hist = json.loads(self.files[HISTORICAL]); hist['archives']['/other/archives/libComponentEntry2Closure.a'] = 'b' * 64
        with self.assertRaises(ValueError): mutate_closure_bijection({**self.files, HISTORICAL: encode(hist)}, 'extra-object')


if __name__ == '__main__': unittest.main()
