import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import verify_lean_axioms as checker


class LeanAxiomPolicyTests(unittest.TestCase):
    fixture = '#print axioms App.first\n#print axioms App.second\n'
    clean = "'App.first' depends on axioms: [propext,\nClassical.choice, Quot.sound]\n'App.second' does not depend on any axioms\n"

    def test_complete_multiline_standard_records(self):
        self.assertEqual(checker.verify(self.clean, self.fixture)['subjects'], ['App.first', 'App.second'])

    def test_missing_malformed_unexpected_and_duplicate_records_refused(self):
        for log in ('', self.clean.split("'App.second'")[0], self.clean + self.clean,
                    self.clean.replace('App.first', 'Other.first'),
                    self.clean + "'App.first' depends on axioms: [Hidden.custom]\n",
                    self.clean + "'App.first' depends on axioms: [unterminated\n"):
            with self.subTest(log=log), self.assertRaises(ValueError):
                checker.verify(log, self.fixture)

    def test_all_nonstandard_axioms_refused(self):
        for axiom in ('sorryAx', 'Lean.ofReduceBool', 'Lean.trustCompiler', 'Undeclared.localAxiom'):
            with self.subTest(axiom=axiom), self.assertRaises(ValueError):
                checker.verify(self.clean.replace('Quot.sound', axiom), self.fixture)

    def test_expected_subject_list_cannot_be_empty_duplicate_or_unqualified(self):
        for fixture in ('', '#print axioms shortName\n', self.fixture + self.fixture):
            with self.subTest(fixture=fixture), self.assertRaises(ValueError):
                checker.verify(self.clean, fixture)


if __name__ == '__main__':
    unittest.main()
