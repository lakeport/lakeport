#!/usr/bin/env python3
"""Reject proof-evidence omissions and unexpected axioms without executing Lean."""
import unittest

from verify_axiom_log import verify

FIXTURE = '#print axioms first\n#print axioms second\n#print axioms third\n'
LOG = """'LakeportStorage.Sqlite.first' depends on axioms: [propext,
 Classical.choice,
 Quot.sound]
'LakeportStorage.Sqlite.second' does not depend on any axioms
'LakeportStorage.Sqlite.third' depends on axioms: []
FIXTURE_QUERY={}
"""


class AxiomLogTests(unittest.TestCase):
    def test_complete_multiline_and_no_axioms(self):
        self.assertEqual(verify(LOG, FIXTURE)['subject_count'], 3)
        self.assertEqual(verify(LOG, FIXTURE)['axiom_union'], ['Classical.choice', 'Quot.sound', 'propext'])

    def test_missing_duplicate_wrong_subject_or_truncated_record(self):
        for log in [LOG.replace("'LakeportStorage.Sqlite.third' depends on axioms: []\n", ''),
                    LOG + "'LakeportStorage.Sqlite.third' depends on axioms: []\n",
                    LOG.replace('Sqlite.third', 'Sqlite.wrong'),
                    LOG.replace('Quot.sound]', 'Quot.sound')]:
            with self.subTest(log=log), self.assertRaises(ValueError): verify(log, FIXTURE)

    def test_custom_and_forbidden_axioms_in_continuation_line(self):
        for axiom in ['sorryAx', 'Custom.trustMe', 'Lean.ofReduceBool', 'Lean.trustCompiler', '']:
            log = LOG.replace('Quot.sound]', axiom + ']')
            with self.subTest(axiom=axiom), self.assertRaises(ValueError): verify(log, FIXTURE)

    def test_empty_or_duplicate_subject_inventory_rejected(self):
        for fixture in ['', FIXTURE + '#print axioms first\n']:
            with self.subTest(fixture=fixture), self.assertRaises(ValueError): verify(LOG, fixture)


if __name__ == '__main__': unittest.main()
