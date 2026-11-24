"""Known-distribution statistics and admission controls; no compiler or Wasm runs."""
import importlib.util
import contextlib
import io
import tempfile
from unittest.mock import patch
import json
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('renderer_compare_summary', Path(__file__).with_name('summarize-renderer-compare.py'))
summary = importlib.util.module_from_spec(spec)
spec.loader.exec_module(summary)


def corpus():
    lines = []
    for n in (100, 500, 1000):
        cases = ['noop', 'text-edit-1', 'text-edit-10pct', 'text-edit-100pct', 'head-to-tail', 'del+prepend-10pct']
        if n < 1000:
            cases += ['reverse', 'random-42']
        for case in cases:
            lines.append(f'COMPARE|n={n}:{case}|ops=3|prior_med_us=51|opt_med_us=50|samples=100|checksum=808|prior_us={json.dumps(list(range(1, 101)))}|opt_us={json.dumps(list(range(100)))}')
    return ('\n'.join(lines + ['MODE0_COMPARE_OK']) + '\n').encode()


class RendererCompareSummaryTests(unittest.TestCase):
    def test_known_quantiles_preserve_all_samples_and_median_convention(self):
        result = summary.summarize(corpus())
        self.assertEqual(result['workload_count'], 22)
        first = result['workloads'][0]
        self.assertEqual((first['prior']['p50'], first['prior']['p95']), (50, 95))
        self.assertEqual((first['optimized']['p50'], first['optimized']['p95']), (49, 94))
        self.assertEqual((first['prior']['first_half_p50'], first['prior']['second_half_p50']), (25, 75))
        self.assertEqual(len(first['prior']['raw_us']), 100)
        self.assertIn('not_final', result['scope'])

    def test_incomplete_duplicate_wrong_checksum_or_counts_refuse(self):
        raw = corpus()
        for bad in [raw[:-1], b'noise\n' + raw, raw.replace(b'checksum=808', b'checksum=807', 1),
                    raw.replace(b'samples=100', b'samples=99', 1), raw.replace(b'prior_med_us=51', b'prior_med_us=50', 1),
                    raw.replace(b'n=100:text-edit-1', b'n=100:noop', 1), raw[raw.index(b'\n') + 1:]]:
            with self.subTest(bad=bad[:60]), self.assertRaises(ValueError):
                summary.summarize(bad)

    def test_zero_quantization_does_not_create_infinite_ratio(self):
        raw = corpus().replace(json.dumps(list(range(100))).encode(), json.dumps([0] * 100).encode()).replace(b'opt_med_us=50', b'opt_med_us=0')
        first = summary.summarize(raw)['workloads'][0]
        self.assertEqual(first['optimized']['zero_count'], 100)
        self.assertIsNone(first['p50_ratio_prior_over_optimized'])

    def test_percentiles_refuse_boolean_float_negative_and_empty_observations(self):
        for values in ([], [True], [1.0], [-1]):
            with self.assertRaises(ValueError): summary.percentile(values, 95)
        for numerator in (0, -1, 101, True, 0.95):
            with self.assertRaises(ValueError): summary.percentile([1], numerator)
        for samples in (0, -1, True, 100.0):
            with self.assertRaises(ValueError): summary.summarize(corpus(), samples)

    def test_cli_cannot_overwrite_raw_input_or_existing_evidence(self):
        base = Path.home() / '.cache/lakeport/tasks/renderer-summary-unit'
        base.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=base) as temp:
            raw = Path(temp) / 'raw.log'
            raw.write_bytes(corpus())
            existing = Path(temp) / 'summary.json'
            existing.write_text('preserve existing evidence')
            for destination in (raw, existing):
                with patch('sys.argv', ['summary', str(raw), '--output', str(destination)]), contextlib.redirect_stderr(io.StringIO()):
                    with self.assertRaises(SystemExit) as error:
                        summary.main()
                    self.assertEqual(error.exception.code, 2)
            self.assertEqual(raw.read_bytes(), corpus())
            self.assertEqual(existing.read_text(), 'preserve existing evidence')

    def test_cli_refuses_shared_memory_and_output_symlinks_before_write(self):
        base = Path.home() / '.cache/lakeport/tasks/renderer-summary-unit'
        base.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=base) as temp:
            raw = Path(temp) / 'raw.log'
            raw.write_bytes(corpus())
            link = Path(temp) / 'output-link'
            link.symlink_to(raw)
            for args in ([str(raw), '--output', str(link)],
                         [str(raw), '--output', '/dev/shm/renderer-summary-refusal'],
                         ['/dev/shm/renderer-summary-refusal']):
                with patch('sys.argv', ['summary', *args]), contextlib.redirect_stderr(io.StringIO()):
                    with self.assertRaises(SystemExit) as error:
                        summary.main()
                    self.assertEqual(error.exception.code, 2)
            self.assertEqual(raw.read_bytes(), corpus())


if __name__ == '__main__':
    unittest.main()
