#!/usr/bin/env python3
"""Lightweight admission fixtures; no compiler/checker/shared lock use."""
import pathlib
import tempfile
import unittest
from unittest.mock import patch

from audit import ProofAuditor, ResourceGuardHalt, check_resource_guard, read_cgroup_resources, read_resources

GIB = 1024 ** 3


class ResourceGuardTests(unittest.TestCase):
    def test_leaf_and_ancestor_limits_are_both_enforced(self):
        with tempfile.TemporaryDirectory() as name:
            root = pathlib.Path(name)
            membership = root / 'membership'
            membership.write_text('0::/parent/leaf\n')
            mount = root / 'cgroup'
            mount.mkdir()
            for rel, maximum, usage, oom in [('parent', 56 * GIB, 35 * GIB, 11),
                                             ('parent/leaf', 20 * GIB, 5 * GIB, 0)]:
                directory = mount / rel
                directory.mkdir()
                (directory / 'memory.max').write_text(str(maximum))
                (directory / 'memory.current').write_text(str(usage))
                (directory / 'memory.stat').write_text(f'inactive_file {9 * GIB}\nanon {GIB}\n')
                (directory / 'memory.events').write_text(f'oom_kill {oom}\n')
            def snapshot(): return read_cgroup_resources(membership, mount)
            observed = snapshot()
            self.assertEqual(observed['cgroup_headroom_gib'], 15)
            self.assertEqual(observed['cgroup_effective_headroom_gib'], 24)
            self.assertEqual(observed['cgroup_oom_kill'], 11)
            with patch('audit.read_resources', return_value={**observed, 'mem_available_gib': 48, 'disk_free_gib': 20}):
                with self.assertRaisesRegex(ResourceGuardHalt, 'raw cgroup headroom'):
                    check_resource_guard(11)
            (mount / 'parent/leaf/memory.max').write_text('max')
            self.assertEqual(snapshot()['cgroup_headroom_gib'], 21)
            (mount / 'parent/memory.current').write_text(str(41 * GIB))
            self.assertEqual(snapshot()['cgroup_headroom_gib'], 15)
            (mount / 'parent/memory.current').unlink()
            with patch('audit.read_cgroup_resources', side_effect=OSError('controller unreadable')):
                with self.assertRaisesRegex(ResourceGuardHalt, 'cannot read admission data'):
                    read_resources(root)

    def test_exact_thresholds_and_oom_counter_changes_refuse(self):
        good = {'mem_available_gib':16, 'cgroup_headroom_gib':16,
                'disk_free_gib':10, 'cgroup_oom_kill':11,
                'cgroup_effective_headroom_gib':30, 'cgroup_anon_gib':1}
        for field in ['mem_available_gib', 'cgroup_headroom_gib', 'disk_free_gib']:
            with self.subTest(field=field), patch('audit.read_resources', return_value={**good, field:good[field]-0.000001}):
                with self.assertRaises(ResourceGuardHalt): check_resource_guard(11)
        for count in [0, 12]:
            with self.subTest(oom=count), patch('audit.read_resources', return_value={**good, 'cgroup_oom_kill':count}):
                with self.assertRaisesRegex(ResourceGuardHalt, 'oom_kill changed'): check_resource_guard(11)

    def test_unified_membership_required_and_cannot_escape_mount(self):
        with tempfile.TemporaryDirectory() as name:
            root = pathlib.Path(name)
            membership = root / 'membership'
            for value in ['1:memory:/legacy\n', '0::/../escape\n']:
                membership.write_text(value)
                with self.subTest(value=value), self.assertRaises(ValueError):
                    read_cgroup_resources(membership, root / 'cgroup')

    def test_shm_probe_refused_and_absent_probe_is_not_created(self):
        fake_cgroup = {'cgroup_headroom_gib':20, 'cgroup_oom_kill':11}
        with tempfile.TemporaryDirectory() as name, patch('audit.read_cgroup_resources', return_value=fake_cgroup):
            root = pathlib.Path(name)
            absent = root / 'not-created' / 'probe'
            read_resources(absent)
            self.assertFalse(absent.exists())
            (root / 'link').symlink_to('/dev/shm/absent-proof-guard-test')
            with self.assertRaisesRegex(ResourceGuardHalt, '/dev/shm'):
                read_resources(root / 'link' / 'output')

    def test_auditor_refuses_bad_paths_before_creating_any_directories(self):
        with tempfile.TemporaryDirectory() as name:
            root = pathlib.Path(name)
            link = root / 'link'
            link.symlink_to('/dev/shm/absent-proof-guard-test')
            for cache, evidence in [(link / 'cache', root / 'evidence'),
                                    (root / 'cache', link / 'evidence')]:
                with self.subTest(cache=cache), self.assertRaisesRegex(ResourceGuardHalt, '/dev/shm'):
                    ProofAuditor(root / 'toolchain', cache, evidence, root / 'inventory',
                                 1, 1, 128, False, False)
                self.assertFalse((root / 'cache').exists())
                self.assertFalse((root / 'evidence').exists())


if __name__ == '__main__': unittest.main()
