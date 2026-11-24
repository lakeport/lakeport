#!/usr/bin/env python3
"""Strict summary of retained renderer COMPARE logs; never runs a benchmark.

Results are empirical single-process fixed-order microbenchmarks. More samples
alone do not establish independent trials, browser performance or final admission.
"""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path

spec = importlib.util.spec_from_file_location('renderer_compare_runner', Path(__file__).with_name('run-renderer-tailrec-stress.py'))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


def percentile(values, numerator, denominator=100):
    if (not isinstance(values, (list, tuple)) or not values or any(type(x) is not int or x < 0 for x in values) or
            type(numerator) is not int or type(denominator) is not int or
            not 0 < numerator <= denominator):
        raise ValueError('percentile requires nonnegative integer observations and a positive rational quantile')
    index = (len(values) * numerator + denominator - 1) // denominator - 1
    return sorted(values)[index]


def describe(values):
    midpoint = len(values) // 2
    return {'count': len(values), 'unit': 'microseconds_truncated_by_harness',
            'min': min(values), 'p50': percentile(values, 50), 'p95': percentile(values, 95),
            'max': max(values), 'zero_count': values.count(0),
            'first_half_p50': percentile(values[:midpoint], 50) if midpoint else None,
            'second_half_p50': percentile(values[midpoint:], 50), 'raw_us': values}


def summarize(raw, samples=100):
    if type(samples) is not int or samples <= 0:
        raise ValueError('samples must be a positive integer')
    if not isinstance(raw, bytes) or not raw.endswith(b'\n'):
        raise ValueError('complete raw UTF-8 stdout with a final newline is required')
    text = raw.decode('utf-8')
    if not runner.run_completed(f'wasm:compare:{samples}', {'ok': True, 'stdout': text}):
        raise ValueError('renderer workload, sample, median, checksum or completion-marker admission failed')
    workloads = []
    for line in text.splitlines()[:-1]:
        parts = line.split('|')
        fields = dict(part.split('=', 1) for part in parts[2:])
        prior = describe(json.loads(fields['prior_us']))
        optimized = describe(json.loads(fields['opt_us']))
        workloads.append({'workload': parts[1], 'ops': int(fields['ops']),
                          'sink_checksum': int(fields['checksum']), 'prior': prior, 'optimized': optimized,
                          'p50_ratio_prior_over_optimized': prior['p50'] / optimized['p50'] if optimized['p50'] else None})
    return {'schema': 'lakeport.renderer-compare-summary/1',
            'scope': 'single_process_fixed_prior_first_microbenchmark_not_final_performance_admission',
            'raw_stdout_sha256': hashlib.sha256(raw).hexdigest(), 'workload_count': len(workloads),
            'samples_per_algorithm_per_workload': samples,
            'quantile_method': 'nearest_rank_ceil_n_times_q_no_outlier_removal',
            'harness_median_note': 'Original printed medians use the upper middle item; independently validated before nearest-rank reporting.',
            'algorithm_labels': {'prior': 'priorEmitWithPlaceFast_in_same_binary', 'optimized': 'Complete.emit_in_same_binary'},
            'limitations': ['fixed prior-then-optimized order', 'one warmup per workload',
                           'correlated observations in one process', 'uncontrolled host/JIT/GC/environment effects',
                           'harness truncates individual durations to integer microseconds',
                           'no build, startup, DOM/FPS, physical hardware or cross-host performance claim'],
            'workloads': workloads}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stdout', type=Path)
    parser.add_argument('--samples', type=int, default=100)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    try:
        source = runner.disk_path(args.stdout)
        if args.output is not None and args.output.is_symlink():
            raise ValueError('output symlinks are refused')
        destination = runner.disk_path(args.output) if args.output is not None else None
        result = summarize(source.read_bytes(), args.samples)
        payload = json.dumps(result, indent=2) + '\n'
        if destination is None:
            print(payload, end='')
        else:
            destination.parent.mkdir(parents=True, exist_ok=True)
            # A summary must never overwrite its raw input or another evidence record.
            with destination.open('x') as stream:
                stream.write(payload)
    except (ValueError, OSError, OverflowError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
