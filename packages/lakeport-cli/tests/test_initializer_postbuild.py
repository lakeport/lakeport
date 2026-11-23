import argparse
import contextlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import initializer_cache_postbuild as wave


class PostbuildAdmissionTests(unittest.TestCase):
    fixture = '''namespace LakeportCli.WasmCache.Proofs
theorem localWitness : True := True.intro
#print axioms localWitness
#print axioms importedLaw
end LakeportCli.WasmCache.Proofs
'''
    clean = ("'LakeportCli.WasmCache.Proofs.localWitness' does not depend on any axioms\n"
             "'LakeportCli.WasmCache.importedLaw' depends on axioms: [propext,\nQuot.sound]\n")

    def test_complete_multiline_standard_axiom_log(self):
        result = wave.verify_axioms(self.clean, self.fixture)
        self.assertEqual(len(result['subjects']), 2)
        self.assertEqual(result['axioms'], ['Quot.sound', 'propext'])

    def test_missing_duplicate_wrong_subject_and_custom_axioms_refused(self):
        for log in ['', self.clean.splitlines()[0], self.clean + self.clean,
                    self.clean.replace('WasmCache.importedLaw', 'Other.importedLaw'),
                    self.clean.replace('Quot.sound', 'Injected.customAxiom'),
                    self.clean.replace('Quot.sound', 'sorryAx'),
                    self.clean.replace('Quot.sound', 'Lean.ofReduceBool')]:
            with self.subTest(log=log), self.assertRaises(ValueError):
                wave.verify_axioms(log, self.fixture)

    def test_empty_or_duplicate_expected_subjects_refused(self):
        for fixture in ['', self.fixture + '#print axioms localWitness\n']:
            with self.assertRaises(ValueError):
                wave.verify_axioms(self.clean, fixture)

    def test_missing_build_inputs_refuse_before_output_creation(self):
        with tempfile.TemporaryDirectory(dir='/home/ubuntu/.cache/lakeport/tasks') as tmp:
            out = Path(tmp) / 'must-not-exist'
            args = argparse.Namespace(out_dir=str(out), cli_build_dir=None, cli_bin=None,
                                      cli_receipt=None, toolchain_config=None)
            with self.assertRaisesRegex(ValueError, 'cli-build-dir'):
                wave.run(args)
            self.assertFalse(out.exists())

    def test_object_format_and_target_must_match_the_host(self):
        with tempfile.TemporaryDirectory(dir='/home/ubuntu/.cache/lakeport/tasks') as tmp:
            obj = Path(tmp) / 'case.o'
            valid = bytearray(20)
            valid[:6] = b'\x7fELF\x02\x01'
            valid[16:18] = (1).to_bytes(2, 'little')
            valid[18:20] = (62).to_bytes(2, 'little')
            with patch.object(wave.platform, 'machine', return_value='x86_64'):
                obj.write_bytes(valid)
                wave.verify_object(obj)
                for offset, value in [(4, 1), (5, 2), (16, 2), (18, 183)]:
                    bad = bytearray(valid)
                    bad[offset] = value
                    obj.write_bytes(bad)
                    with self.assertRaises(ValueError):
                        wave.verify_object(obj)

                for bad in [b'', b'\0asm\1\0\0\0', b'BC\xc0\xde', valid[:18]]:
                    obj.write_bytes(bad)
                    with self.assertRaises(ValueError):
                        wave.verify_object(obj)

    def test_build_inventory_excludes_main_and_strays_and_checks_c_stamp(self):
        with tempfile.TemporaryDirectory(dir='/home/ubuntu/.cache/lakeport/tasks') as tmp:
            repo, build = Path(tmp) / 'repo', Path(tmp) / 'build'
            cli = repo / 'packages/lakeport-cli'
            cli.mkdir(parents=True)
            (cli / 'build.sh').write_text('MODULES=(\n  Ffi\n  WasmCache\n)\n')
            header = bytearray(20)
            header[:6] = b'\x7fELF\x02\x01'
            header[16:18] = (1).to_bytes(2, 'little')
            header[18:20] = (62).to_bytes(2, 'little')
            for name in ['Ffi', 'WasmCache']:
                for path, data in [(cli / ('src/LakeportCli/' + name + '.lean'), b'source'),
                                   (build / ('c/' + name + '.c'), b'generated-c'),
                                   (build / ('obj/' + name + '.o'), header),
                                   (build / ('olean/LakeportCli/' + name + '.olean'), b'olean')]:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(data)
                (build / ('obj/' + name + '.sha')).write_text(wave.digest(build / ('c/' + name + '.c')))
            (build / 'obj/cli_ffi.o').write_bytes(header)
            (build / 'obj/Main.o').write_bytes(b'wrong-main')
            (build / 'obj/stray.o').write_bytes(b'stray')
            with patch.object(wave.platform, 'machine', return_value='x86_64'):
                objects, manifest = wave.build_objects(repo, build)
                self.assertEqual({Path(p).name for p in objects}, {'Ffi.o', 'WasmCache.o', 'cli_ffi.o'})
                self.assertEqual(set(manifest), {'Ffi', 'WasmCache', 'cli_ffi'})
                (build / 'obj/WasmCache.sha').write_text('bad-stamp')
                with self.assertRaisesRegex(ValueError, 'stamp mismatch'):
                    wave.build_objects(repo, build)


if __name__ == '__main__':
    unittest.main()
