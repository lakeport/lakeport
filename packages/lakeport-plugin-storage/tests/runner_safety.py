#!/usr/bin/env python3
"""Read-only Linux admission checks for the storage test runner."""
import argparse
import json
from pathlib import Path
import os
import sys

GIB = 1024 ** 3


def disk_path(raw):
    path = Path(raw).resolve()
    if path == Path('/dev/shm') or Path('/dev/shm') in path.parents:
        raise ValueError('REFUSED: scratch must not resolve into /dev/shm')
    return path


def resources(cache, proc=Path('/proc'), cgroup_root=Path('/sys/fs/cgroup')):
    mem = next(int(line.split()[1]) * 1024 for line in
               (proc / 'meminfo').read_text().splitlines() if line.startswith('MemAvailable:'))
    entries = [line[3:] for line in (proc / 'self/cgroup').read_text().splitlines()
               if line.startswith('0::')]
    if len(entries) != 1:
        raise ValueError('REFUSED: cannot resolve unified cgroup membership')
    root = cgroup_root.resolve()
    current = (root / entries[0].lstrip('/')).resolve()
    if current != root and root not in current.parents:
        raise ValueError('REFUSED: cgroup membership escapes mount')
    limits = []
    events = {}
    while True:
        # The cgroup v2 mount root has no memory controller files on this host.
        if current == root and not (current / 'memory.max').exists():
            break
        maximum = (current / 'memory.max').read_text().strip()
        usage = int((current / 'memory.current').read_text().strip())
        if maximum != 'max':
            limits.append({'path': str(current), 'headroom_bytes': int(maximum) - usage})
        event_lines = (current / 'memory.events').read_text().splitlines()
        events[str(current)] = next(int(line.split()[1]) for line in event_lines
                                    if line.startswith('oom_kill '))
        if current == root:
            break
        current = current.parent
    probe = disk_path(cache)
    while not probe.exists():
        probe = probe.parent
    stat = os.statvfs(probe)
    return {'mem_available_bytes': mem, 'finite_cgroup_limits': limits,
            'cgroup_headroom_bytes': min((item['headroom_bytes'] for item in limits), default=None),
            'oom_kill_by_cgroup': events, 'disk_free_bytes': stat.f_bavail * stat.f_frsize}


def admit(result, baseline=None):
    if result['mem_available_bytes'] < 16 * GIB:
        raise ValueError('REFUSED: host MemAvailable below 16 GiB')
    headroom = result['cgroup_headroom_bytes']
    if headroom is not None and headroom < 16 * GIB:
        raise ValueError('REFUSED: raw ancestor cgroup headroom below 16 GiB')
    if result['disk_free_bytes'] < 10 * GIB:
        raise ValueError('REFUSED: disk free below 10 GiB')
    if baseline:
        for path, count in baseline['oom_kill_by_cgroup'].items():
            if path not in result['oom_kill_by_cgroup'] or result['oom_kill_by_cgroup'][path] > count:
                raise ValueError('REFUSED: cgroup changed or oom_kill increased')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['paths', 'resources'])
    parser.add_argument('cache')
    parser.add_argument('--baseline')
    args = parser.parse_args()
    try:
        disk_path(args.cache)
        if args.mode == 'resources':
            result = resources(args.cache)
            print(json.dumps(result), flush=True)
            admit(result, json.loads(args.baseline) if args.baseline else None)
    except (OSError, ValueError, StopIteration) as error:
        print(str(error), file=sys.stderr)
        return 75
    return 0


if __name__ == '__main__':
    sys.exit(main())
