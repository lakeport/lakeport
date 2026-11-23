"""Public preparation structure controls, never a protected benchmark run."""
import contextlib
import copy
import io
import json
from pathlib import Path
import unittest

import check_preparation as checker


class PreparationTests(unittest.TestCase):
    def setUp(self):
        self.manifest = Path(__file__).with_name('public-preparation.json')
        self.data = json.loads(self.manifest.read_text())

    def test_complete_public_preparation_cannot_certify_protected_run(self):
        self.assertEqual(checker.validate(self.data), [])
        with contextlib.redirect_stdout(io.StringIO()) as output:
            rc = checker.main([str(self.manifest), '--require-protected-run'])
        report = json.loads(output.getvalue())
        self.assertEqual(rc, 2)
        self.assertTrue(report['preparation_valid'])
        self.assertFalse(report['protected_run_accepted'])
        self.assertTrue(report['errors'])

    def test_status_isolation_budget_and_scope_cannot_be_promoted_by_manifest(self):
        for key, value in [('status','completed'),('confirmatory_eligible',True),('protected_run_ready',True),
                           ('hidden_oracles','passed'),('isolation','verified'),('common_run_budget',{})]:
            bad = copy.deepcopy(self.data); bad[key] = value
            with self.subTest(key=key): self.assertTrue(checker.validate(bad))

    def test_task_ids_missing_variant_and_all_error_witnesses_refused(self):
        bad = copy.deepcopy(self.data); bad['tasks'][1]['id']='P05'; self.assertTrue(checker.validate(bad))
        bad = copy.deepcopy(self.data); bad['tasks'][0]['bad_variant_outlines'].pop('wrong_effect_order'); self.assertTrue(checker.validate(bad))
        bad = copy.deepcopy(self.data)
        for row in bad['tasks'][0]['public_examples']: row['productive']=False
        self.assertTrue(checker.validate(bad))

    def test_missing_observations_unknown_clauses_and_artifacts_refused(self):
        for mutate in [lambda d:d['tasks'][0]['public_examples'][0].update({'observe':''}),
                       lambda d:d['tasks'][0]['public_examples'][0].update({'clauses':['invented']}),
                       lambda d:d['tasks'][0]['public_examples'][0].update({'productive':1}),
                       lambda d:d['required_run_artifacts'].pop(),lambda d:d.update({'unrun_gates':[]})]:
            bad=copy.deepcopy(self.data); mutate(bad); self.assertTrue(checker.validate(bad))

    def test_duplicate_json_keys_refused(self):
        with self.assertRaisesRegex(ValueError,'duplicate JSON key'):
            json.loads('{"protected_run_ready":true,"protected_run_ready":false}',object_pairs_hook=checker.unique_object)


if __name__ == '__main__':
    unittest.main()
