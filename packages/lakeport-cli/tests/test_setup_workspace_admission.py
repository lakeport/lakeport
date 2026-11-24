"""Setup harness workspace guards; no compiler, CLI or SDK packaging execution."""
from __future__ import annotations

import pathlib
import sys
import tempfile
import unittest
from unittest import mock

import setup_managed_runtime_test as setup


class SetupWorkspaceAdmissionTests(unittest.TestCase):
    def setUp(self):
        base = pathlib.Path('/home/ubuntu/.cache/lakeport/tasks')
        base.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix='setup-workspace-fixture-', dir=base)
        self.root = pathlib.Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)

    def test_existing_directory_is_preserved_before_any_cli_launch(self):
        work = self.root / 'existing'
        work.mkdir()
        marker = work / 'accepted-evidence'
        marker.write_bytes(b'preserve\x00exactly')
        argv = ['setup-test', '--cli-bin', sys.executable, '--work-dir', str(work)]
        with mock.patch.object(sys, 'argv', argv), mock.patch.object(setup, 'run_cli') as child:
            with self.assertRaisesRegex(ValueError, 'existing work directory'):
                setup.main()
            child.assert_not_called()
        self.assertEqual(marker.read_bytes(), b'preserve\x00exactly')

    def test_new_requested_and_default_workspaces_are_distinct_and_owned(self):
        requested = self.root / 'new' / 'requested'
        work, transient = setup.prepare_work_directory(requested)
        self.assertEqual(work, requested)
        self.assertFalse(transient)
        one, transient = setup.prepare_work_directory(None, self.root / 'defaults')
        two, _ = setup.prepare_work_directory(None, self.root / 'defaults')
        self.assertTrue(transient)
        self.assertNotEqual(one, two)
        self.assertTrue(one.is_dir() and two.is_dir())

    def test_symlink_destinations_and_shared_memory_ancestors_refuse_before_creation(self):
        target = pathlib.Path('/dev/shm') / ('lakeport-never-create-' + self.root.name)
        self.assertFalse(target.exists())
        direct = self.root / 'direct'
        direct.symlink_to(target, target_is_directory=True)
        hop = self.root / 'hop'
        hop.symlink_to(direct, target_is_directory=True)
        disk_target = self.root / 'disk-target'
        disk_link = self.root / 'disk-link'
        disk_link.symlink_to(disk_target, target_is_directory=True)
        for path in [target / 'child', direct, hop / 'child', disk_link]:
            with self.subTest(path=path), self.assertRaises(ValueError):
                setup.prepare_work_directory(path)
        with self.assertRaises(ValueError):
            setup.prepare_work_directory(None, hop / 'defaults')
        self.assertFalse(target.exists())
        self.assertFalse(disk_target.exists())

    def test_existing_summary_refuses_before_creating_workspace(self):
        summary = self.root / 'receipt.json'
        summary.write_bytes(b'{"accepted":true}\n')
        work = self.root / 'not-created'
        argv = ['setup-test', '--cli-bin', sys.executable, '--work-dir', str(work),
                '--summary-out', str(summary)]
        with mock.patch.object(sys, 'argv', argv), mock.patch.object(setup, 'run_cli') as child:
            with self.assertRaisesRegex(ValueError, 'existing summary evidence'):
                setup.main()
            child.assert_not_called()
        self.assertFalse(work.exists())
        self.assertEqual(summary.read_bytes(), b'{"accepted":true}\n')

    def test_summary_shared_memory_symlink_and_cycle_refuse(self):
        target = pathlib.Path('/dev/shm') / ('lakeport-never-write-' + self.root.name)
        link = self.root / 'evidence'
        link.symlink_to(target, target_is_directory=True)
        with self.assertRaises(ValueError):
            setup.new_summary_destination(link / 'receipt.json')
        a, b = self.root / 'cycle-a', self.root / 'cycle-b'
        a.symlink_to(b)
        b.symlink_to(a)
        with self.assertRaises((ValueError, RuntimeError, OSError)):
            setup.prepare_work_directory(a / 'child')
        self.assertFalse(target.exists())


if __name__ == '__main__':
    unittest.main()
