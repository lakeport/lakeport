"""Installer harness network and fixture-retirement controls; no compiler or CLI."""
import json
import os
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock

import setup_managed_runtime_test as setup


class LocalNetworkGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='setup-network-control-', dir='/home/ubuntu/.cache/lakeport/tasks')
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.tools = setup.install_local_network_guard(self.root)

    def test_external_download_and_git_clone_refuse_before_real_tool(self):
        for tool, args in [('curl', ['https://example.invalid/never']),
                           ('git', ['clone', 'https://example.invalid/never'])]:
            result = subprocess.run([str(self.tools / tool), *args], capture_output=True, text=True)
            self.assertEqual(result.returncode, 97)
            self.assertIn('SETUP_TEST_EXTERNAL_NETWORK_REFUSED', result.stderr)
        rows = [json.loads(line) for line in (self.tools / 'refusals.jsonl').read_text().splitlines()]
        self.assertEqual([row['tool'] for row in rows], ['curl', 'git'])

    def test_local_file_download_and_local_git_probe_execute_real_tools(self):
        source = self.root / 'source'; source.write_text('local fixture\n')
        result = subprocess.run([str(self.tools / 'curl'), '-fsS', source.as_uri()], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, 'local fixture\n')
        result = subprocess.run([str(self.tools / 'git'), '--version'], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('git version', result.stdout)
        with mock.patch.object(setup, 'NETWORK_GUARD_BIN', self.tools):
            self.assertTrue(setup.clean_env()['PATH'].startswith(str(self.tools) + ':'))

    def test_redundant_install_metadata_is_preserved_before_retirement(self):
        home = self.root / 'home'; tc = home / 'toolchains'
        runtime = tc / 'runtime-generations/one'; (runtime / 'closure').mkdir(parents=True)
        (tc / 'runtime').symlink_to('runtime-generations/one')
        for rel in ['toolchain.json', 'runtime/manifest.json', 'runtime/closure/receipt.json',
                    'runtime/closure/historical-receipt.json', 'runtime/closure/relocation-manifest.json']:
            (tc / rel).write_text(rel + '\n')
        evidence = self.root / 'retained'
        setup.retire_routing_fixture(home, evidence)
        self.assertFalse(home.exists())
        self.assertEqual((evidence / 'runtime/closure/receipt.json').read_text(), 'runtime/closure/receipt.json\n')
        self.assertEqual((evidence / 'runtime-link.txt').read_text(), 'runtime-generations/one\n')

    def test_retirement_refuses_non_sibling_or_symlink_root(self):
        home = self.root / 'home'; home.mkdir()
        link = self.root / 'link'; link.symlink_to(home)
        for source, target in [(link, self.root / 'evidence'), (home, self.root / 'other/evidence')]:
            with self.assertRaises(ValueError):
                setup.retire_routing_fixture(source, target)
        self.assertTrue(home.is_dir())
