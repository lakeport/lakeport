"""No compilers: challenge rejection, trace comparison and safe runner entry."""
import argparse
import contextlib
import difflib
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import initializer_cache_fixtures as fixtures


class InitializerHarnessTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(
            dir='/home/ubuntu/.cache/lakeport/tasks', prefix='initializer-harness-test-')
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def audit_source(self, source, *, base=None, name='packages/lakeport-cli/tests/LintFixture.lean'):
        target = self.root / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if base is not None:
            target.write_text(base)
        else:
            target.unlink(missing_ok=True)
        body = ''.join(difflib.unified_diff((base or '').splitlines(keepends=True),
                                          source.splitlines(keepends=True),
                                          fromfile='a/' + name if base is not None else '/dev/null',
                                          tofile='b/' + name))
        candidate = self.root / 'source.patch'
        mode = 'new file mode 100644\n' if base is None else ''
        candidate.write_text(f'diff --git a/{name} b/{name}\n' + mode + body)
        return fixtures.audit_patch(self.root, candidate)

    def test_inline_block_comment_does_not_hide_code_on_either_side(self):
        for source in ['/- note -/ theorem bad : False := by sorry\n',
                       'axiom bad : False /- note -/\n',
                       '/- note -/ unsafe def bad : Nat := 0\n']:
            with self.subTest(source=source), self.assertRaisesRegex(AssertionError, 'Forbidden proof'):
                self.audit_source(source)

    def test_all_forbidden_tokens_checked_after_nested_comments(self):
        for token in fixtures.FORBIDDEN_PROOF_TOKENS:
            with self.subTest(token=token), self.assertRaisesRegex(AssertionError, token):
                self.audit_source(f'/- outer /- inner -/ end -/ #check {token}\n')

    def test_axiom_and_unsafe_declarations_are_explicitly_rejected(self):
        for source in ['axiom bad : False\n', 'unsafe def bad : Nat := 0\n']:
            with self.subTest(source=source), self.assertRaisesRegex(AssertionError, 'Forbidden proof'):
                self.audit_source(source)

    def test_strings_characters_and_nested_comment_text_are_not_code(self):
        source = ('/- axiom /- unsafe -/ sorry -/\n'
                  'def s := "unsafe /- sorry -/ -- axiom"\n'
                  'def raw := r###"unsafe " sorry /- axiom -/"###\n'
                  'def c := \'/\'\n'
                  'def msg := s!"{{unsafe}} /- sorry -/"\n')
        result = self.audit_source(source)
        self.assertEqual(result['forbidden_proof_shortcuts'], 0)
        self.assertIn('not macro elaboration or kernel admission', result['source_lint_scope'])

    def test_interpolation_expressions_are_not_hidden_as_string_text(self):
        for source in ['def msg := s!"{(by sorry : String)}"\n',
                       'def msg := s! /- comment -/ "{(by sorry : String)}"\n',
                       'def msg := s!"{({ value := (by sorry : Nat) })}"\n']:
            with self.subTest(source=source), self.assertRaisesRegex(AssertionError, 'sorry'):
                self.audit_source(source)

    def test_complete_file_comment_context_is_used_across_hunks(self):
        base = '/-\nold documentation\n-/\ndef x := 0\n'
        self.audit_source('/-\nunsafe axiom sorry\n-/\ndef x := 1\n', base=base)

    def test_unterminated_lexical_forms_refuse(self):
        for source in ['/- unfinished\n', 'def s := "unfinished\n', 'def s := r#"unfinished\n']:
            with self.subTest(source=source), self.assertRaisesRegex(AssertionError, 'Unterminated'):
                self.audit_source(source)

    def test_source_path_suffix_and_traversal_cannot_extend_ownership(self):
        for name in ['packages/lakeport-cli/src/LakeportCli/WasmCache.lean.extra',
                     'packages/lakeport-cli/tests/../not-owned.lean']:
            with self.subTest(name=name), self.assertRaisesRegex(AssertionError, 'ownership boundary'):
                self.audit_source('def x := 0\n', name=name)

    def test_symlinked_source_is_not_read_or_reconstructed(self):
        name = 'packages/lakeport-cli/tests/Alias.lean'
        target = self.root / name
        target.parent.mkdir(parents=True)
        outside_scope = self.root / 'not-owned-by-patch.lean'
        outside_scope.write_text('must not be read')
        target.symlink_to(outside_scope)
        candidate = self.root / 'alias.patch'
        candidate.write_text(f'diff --git a/{name} b/{name}\n')
        with patch.object(fixtures, 'apply_unified_diff_in_memory') as reconstruct:
            with self.assertRaisesRegex(AssertionError, 'Symlinked patch source'):
                fixtures.audit_patch(self.root, candidate)
            reconstruct.assert_not_called()

    def test_quoted_extra_file_cannot_disappear_from_ownership_audit(self):
        self.audit_source('def x := 0\n')
        candidate = self.root / 'source.patch'
        with candidate.open('a') as out:
            out.write('diff --git "a/unowned file.lean" "b/unowned file.lean"\n'
                      'new file mode 100644\n--- /dev/null\n+++ "b/unowned file.lean"\n'
                      '@@ -0,0 +1 @@\n+def unowned := 0\n')
        with self.assertRaisesRegex(AssertionError, 'Unsupported patch filename'):
            fixtures.audit_patch(self.root, candidate)

    def test_destination_permission_cannot_authorize_renaming_unowned_source(self):
        old = 'packages/lakeport-cli/src/LakeportCli/Toolchain.lean'
        new = 'packages/lakeport-cli/tests/Renamed.lean'
        source = self.root / old
        source.parent.mkdir(parents=True)
        source.write_text('def x := 0\n')
        candidate = self.root / 'rename.patch'
        candidate.write_text(f'diff --git a/{old} b/{new}\nsimilarity index 100%\n'
                             f'rename from {old}\nrename to {new}\n')
        with self.assertRaisesRegex(AssertionError, 'renames/copies'):
            fixtures.audit_patch(self.root, candidate)

    def test_missing_optimized_planner_refuses_before_outputs_or_compiler(self):
        out = self.root / 'must-not-exist'
        args = argparse.Namespace(awk_script=None, out_dir=str(out))
        with patch.object(fixtures, 'guarded_run') as run:
            with self.assertRaisesRegex(ValueError, '--awk-script'):
                fixtures.run_differential_wave(args)
            run.assert_not_called()
        self.assertFalse(out.exists())

    def test_equal_exit_does_not_hide_stdout_stderr_or_order_change(self):
        reference = subprocess.CompletedProcess([], 0, 'first\nsecond\n', '')
        for optimized in [subprocess.CompletedProcess([], 0, 'second\nfirst\n', ''),
                          subprocess.CompletedProcess([], 0, reference.stdout, 'lost-effect'),
                          subprocess.CompletedProcess([], 1, reference.stdout, '')]:
            self.assertFalse(fixtures.trace_matches(reference, optimized))
        self.assertTrue(fixtures.trace_matches(reference, reference))
        for status in [1, -11]:
            failed = subprocess.CompletedProcess([], status, '', '')
            self.assertFalse(fixtures.trace_matches(failed, failed))

    def test_all_corpus_categories_reject_trace_drift_with_equal_exits(self):
        # Exercise the real corpus loop, with recording tool doubles; no C runs.
        awk = self.root / 'planner.awk'
        awk.write_text('fixture')
        args = argparse.Namespace(out_dir=str(self.root), awk_script=str(awk),
                                  cc='recording-cc', ar='recording-ar', nm='recording-nm')

        def recorded(cmd, **kwargs):
            parts = [str(x) for x in cmd]
            if '-o' in parts:
                Path(parts[parts.index('-o') + 1]).write_text('tool-double')
            if parts[0] == 'recording-ar':
                Path(parts[2]).write_text('archive-double')
            stdout = 'changed-trace' if Path(parts[0]).name == 'pruned' else 'reference-trace'
            return subprocess.CompletedProcess(cmd, 0, stdout, '')

        with patch.object(fixtures, 'guarded_run', side_effect=recorded), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(fixtures._run_differential_locked(args), 1)
        import json
        receipt = json.loads((self.root / 'differential-wave-receipt.json').read_text())
        self.assertFalse(receipt['ok'])
        self.assertEqual(len(receipt['results']), 7)
        self.assertTrue(all(not item['trace_matches'] for item in receipt['results']))
        self.assertIn('documented_soundness_boundary', {r['category'] for r in receipt['results']})

    def test_compiler_helper_cannot_run_without_guarded_entry(self):
        with self.assertRaisesRegex(RuntimeError, 'guarded differential'):
            fixtures.guarded_run(['must-not-execute'])

    def test_nested_output_alias_cannot_escape_owned_task(self):
        alias = self.root / 'diff-build'
        alias.symlink_to('/dev/shm')
        with self.assertRaises(ValueError):
            fixtures.owned_output_path(self.root, alias / 'must-not-exist')
        alias.unlink()
        other = self.root / 'outside'
        other.mkdir()
        owned = self.root / 'owned'
        owned.mkdir()
        (owned / 'diff-build').symlink_to(other)
        with self.assertRaisesRegex(ValueError, 'escapes owned'):
            fixtures.owned_output_path(owned, owned / 'diff-build' / 'case')

    def test_full_wave_requires_bound_inputs_and_never_applies_source_patch(self):
        script = Path(__file__).with_name('run_initializer_cache_wave.sh')
        out = self.root / 'must-not-exist'
        for extra in [[], ['--apply-patch']]:
            result = subprocess.run(['bash', str(script), '--mode', 'full-wave',
                                     '--task-dir', str(out), *extra],
                                    capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 2)
            self.assertIn('UNRUN', result.stderr)
            self.assertFalse(out.exists())

    def test_symlink_shared_memory_refuses_before_target_creation(self):
        script = Path(__file__).with_name('run_initializer_cache_wave.sh')
        link = self.root / 'alias'
        link.symlink_to('/dev/shm')
        out = link / ('lakeport-should-not-exist-' + self.root.name)
        result = subprocess.run(['bash', str(script), '--task-dir', str(out)],
                                capture_output=True, text=True, timeout=5)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(out.exists())


if __name__ == '__main__':
    unittest.main()
