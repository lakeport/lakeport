"""Bind the installer phase to recorded package bytes; no CLI or compiler runs."""
import hashlib
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

import setup_managed_runtime_test as setup


class SetupPhaseAdmissionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='setup-phase-control-', dir='/home/ubuntu/.cache/lakeport/tasks')
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.archive = self.root / 'lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz'
        self.archive.write_bytes(b'binding fixture, not a runtime archive')
        self.sha = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.manifest = {'schema': 'lakeport.release-manifest/1', 'version': '0.0.0-starter.1',
                         'target': 'linux-x64', 'runtime_bundle_schema': 'lakeport.runtime-bundle/2',
                         'runtime_bundle_contract_schema': 'lakeport.runtime-bundle-contract/1',
                         'artifacts': {self.archive.name: {'sha256': self.sha, 'bytes': self.archive.stat().st_size}}}
        (self.root / 'release-manifest.json').write_text(json.dumps(self.manifest))
        (self.root / 'SHA256SUMS.txt').write_text(f'{self.sha}  {self.archive.name}\n')

    def test_recorded_package_binding_and_archive_tamper(self):
        archive, binding = setup.verify_prepared_release(self.root, self.sha)
        self.assertEqual(archive, self.archive)
        self.assertEqual(binding['archive_sha256'], self.sha)
        self.archive.write_bytes(b'tampered')
        with self.assertRaisesRegex(ValueError, 'recorded SHA-256'):
            setup.verify_prepared_release(self.root, self.sha)

    def test_forged_release_metadata_refuses(self):
        self.manifest['artifacts'][self.archive.name]['bytes'] += 1
        (self.root / 'release-manifest.json').write_text(json.dumps(self.manifest))
        with self.assertRaisesRegex(ValueError, 'metadata'):
            setup.verify_prepared_release(self.root, self.sha)

    def test_duplicate_checksums_and_invalid_expected_digest_refuse(self):
        (self.root / 'SHA256SUMS.txt').write_text(f'{self.sha}  {self.archive.name}\n' * 2)
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            setup.verify_prepared_release(self.root, self.sha)
        with self.assertRaisesRegex(ValueError, 'lowercase hex'):
            setup.verify_prepared_release(self.root, 'bad')

    def test_phase_arguments_refuse_before_workspace_or_cli(self):
        work = self.root / 'never-created'
        argv = ['setup-test', '--cli-bin', sys.executable, '--work-dir', str(work), '--phase', 'install-build']
        with mock.patch.object(sys, 'argv', argv), mock.patch.object(setup, 'run_cli') as cli:
            with self.assertRaises(SystemExit):
                setup.main()
            cli.assert_not_called()
        self.assertFalse(work.exists())
