#!/usr/bin/env python3
"""Falsification checks for candidate extraction, coverage and stale receipts."""
import sys
sys.dont_write_bytecode = True
from pathlib import Path
import tempfile
import unittest
import json
import os
import subprocess
import tailwind_default_census as census


class CensusTests(unittest.TestCase):
    def test_classes_from_selectors_not_values_or_attribute_text(self):
        css = r'''.w-1\/2, .\32 xl\:p-4 { width: 50%; content: ".fake"; }
[data-x=".also-fake"] .-translate-x-1\/2 { transform: translateX(-50%); }'''
        found = census.css_classes(css, Path('real.css'))
        self.assertEqual(found, {'w-1/2', '2xl:p-4', '-translate-x-1/2'})

    def test_nested_candidate_and_missing_candidate_differ(self):
        rules = [{'chain': [{'classes': ['space-x-4']}], 'decls': [['--str', 'fake', 0]]}]
        found = census.native_class_rules(rules)
        self.assertEqual(found['space-x-4'], [0])
        self.assertFalse(found.get('fake'))
        self.assertFalse(found.get('not-emitted'))

    def test_shards_cover_unique_input_once_without_family_starvation(self):
        entries = [dict(candidate=f'a-{i}', family='a') for i in range(300)]
        entries += [dict(candidate='b-only', family='b')]
        shards = census.make_shards(entries, 128)
        self.assertEqual([s['family'] for s in shards[:2]], ['a', 'b'])
        self.assertTrue(all(len(s['candidates']) <= 128 for s in shards))
        flat = [c for s in shards for c in s['candidates']]
        self.assertEqual(sorted(flat), sorted(e['candidate'] for e in entries))
        self.assertEqual(len(flat), len(set(flat)))

    def test_resume_rejects_changed_subject_and_mutated_artifacts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            output, receipt = root / 'output.css', root / 'receipt.json'
            output.write_text('.real {color:red}')
            identity = {'compilerHash': 'one', 'candidateHash': 'two'}
            receipt.write_text(json.dumps(dict(identity=identity, complete=True, outputHashes={'output.css': census.file_hash(output)})))
            self.assertTrue(census.receipt_valid(receipt, identity))
            self.assertFalse(census.receipt_valid(receipt, dict(identity, compilerHash='new')))
            output.write_text('.not-the-same {color:red}')
            self.assertFalse(census.receipt_valid(receipt, identity))

    @unittest.skipUnless(os.environ.get('LAKEPORT_CENSUS_TEST_TAILWIND') and os.environ.get('LAKEPORT_CENSUS_TEST_LAKEPORT'),
                         'set explicit official Tailwind and pinned Lakeport paths for repository-discovery integration')
    def test_real_baseline_discovers_repo_from_external_cwd_and_binds_subject(self):
        # The original failure happened only when the pinned executable and cwd
        # were both outside the repository. Exercise that actual process route.
        with tempfile.TemporaryDirectory() as directory:
            external = Path(directory)
            completed = subprocess.run([sys.executable, str(Path(census.__file__).resolve()),
                '--tailwind', os.environ['LAKEPORT_CENSUS_TEST_TAILWIND'],
                '--lakeport', os.environ['LAKEPORT_CENSUS_TEST_LAKEPORT'],
                '--output', str(external / 'census'), '--max-shards', '0', '--byte-budget-mib', '128'],
                cwd=external, capture_output=True, text=True, timeout=60)
            self.assertEqual(completed.returncode, 0, completed.stderr)
            pointer = json.loads((external / 'census/latest-run.json').read_text())
            report = json.loads(Path(pointer['report']).read_text())
            self.assertEqual(report['runSubject']['repositoryRoot'], str(census.ROOT))
            self.assertTrue(report['compilerStableAcrossInvocation'])
            for mode in ('nested', 'optimized'):
                self.assertNotEqual(report['baseline'][mode]['gate'], 'lakeport_compile_failed')
            self.assertEqual(report['attemptedUniqueCandidates'], 0)


if __name__ == '__main__':
    # Test temporary files obey the project task-storage policy.
    task = Path('/home/ubuntu/.cache/lakeport/tasks/css-tailwind-census/tmp')
    task.mkdir(parents=True, exist_ok=True)
    tempfile.tempdir = str(task)
    unittest.main()
