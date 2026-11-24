#!/usr/bin/env python3
"""Fixture-only source/dependency admission checks; no compiler execution."""
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import source_inventory as inventory


class SourceInventoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        for rel in inventory.ROOTS:
            directory = self.repo / rel
            directory.mkdir(parents=True)
            (directory / "sentinel.h").write_text("/* source */\n")
        self.source = self.repo / inventory.ROOTS[0] / "sentinel.h"
        self.build = self.root / "build"
        self.build.mkdir()
        self.obj = self.build / "fixture.o"
        self.obj.write_bytes(b"fixture, not a compiled object")
        self.dep = self.build / "fixture.o.d"
        self.dep.write_text(f"{self.obj}: {self.source}\n")

    def test_capture_and_verify_include_unlisted_header(self):
        extra = self.repo / inventory.ROOTS[2] / "unlisted.inc"
        extra.write_text("/* previously omitted */")
        before = inventory.snapshot(self.repo)
        result = inventory.verify(self.repo, before, self.build)
        self.assertIn(str(extra.relative_to(self.repo)), result["source_inventory"]["files_sha256"])
        self.assertIn(str(self.source), result["user_dependencies_sha256"])
        self.assertEqual(len(result["dependency_files_sha256"]), 1)

    def test_mutation_addition_and_deletion_refuse(self):
        before = inventory.snapshot(self.repo)
        self.source.write_text("changed")
        with self.assertRaisesRegex(ValueError, "changed"):
            inventory.verify(self.repo, before, self.build)
        before = inventory.snapshot(self.repo)
        extra = self.source.with_name("new.h")
        extra.write_text("new")
        with self.assertRaisesRegex(ValueError, "changed"):
            inventory.verify(self.repo, before, self.build)
        before = inventory.snapshot(self.repo)
        extra.unlink()
        with self.assertRaisesRegex(ValueError, "changed"):
            inventory.verify(self.repo, before, self.build)

    def test_symlink_and_missing_tree_refuse(self):
        self.source.unlink()
        self.source.symlink_to(self.obj)
        with self.assertRaisesRegex(ValueError, "symlink"):
            inventory.snapshot(self.repo)
        self.source.unlink()
        with self.assertRaisesRegex(ValueError, "missing declared"):
            inventory.snapshot(self.repo)

    def test_missing_dependencies_and_outside_repository_inventory_refuse(self):
        before = inventory.snapshot(self.repo)
        self.dep.unlink()
        with self.assertRaisesRegex(ValueError, "Missing compiler"):
            inventory.verify(self.repo, before, self.build)
        outside = self.repo / "not-captured.h"
        outside.write_text("outside")
        self.dep.write_text(f"{self.obj}: {outside}\n")
        with self.assertRaisesRegex(ValueError, "outside captured"):
            inventory.verify(self.repo, before, self.build)
        self.dep.write_text(f"{self.obj}: {self.source}\n")
        self.obj.with_name("unrecorded.o").write_bytes(b"fixture")
        with self.assertRaisesRegex(ValueError, "lacks compiler dependency"):
            inventory.verify(self.repo, before, self.build)

    def test_make_escapes_and_malformed_rules(self):
        self.assertEqual(inventory.dependencies("/obj: /a\\ b /c\\#d /d$$e \\\n /x\\:y\n"),
                         ["/a b", "/c#d", "/d$e", "/x:y"])
        for text in ("", "/obj:", "/obj: $(shell bad)", "/obj: /a\n/other: /b", "/obj: /a#bad", "/obj: /bad\\"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                inventory.dependencies(text)


if __name__ == "__main__":
    unittest.main()
