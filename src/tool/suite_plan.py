#!/usr/bin/env python3
"""The suite's schedule, built from its own timings.

    python3 tool/suite_plan.py build/suite

Reads timings.tsv (one line per run: start index, file count, seconds, exit,
first file) and prints the plan: files known to need a call of their own, files
that can be batched, files never timed, and the estimated total. A run that took
its whole cap is a lower bound, not a duration, and is marked as such.
"""
import glob
import os
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else 'build/suite'
CAP = 110
FILES = sorted(glob.glob('test/*.dart'))


def main():
    path = os.path.join(OUT, 'timings.tsv')
    if not os.path.exists(path):
        print('no timings yet')
        return
    timed = {}
    for line in open(path, encoding='utf-8'):
        parts = line.rstrip('\n').split('\t')
        if len(parts) < 5:
            continue
        start, count, seconds, code, first = parts[0], int(parts[1]), int(parts[2]), parts[3], parts[4]
        try:
            start = int(start)
        except ValueError:
            continue
        if count == 1 and start < len(FILES):
            # A single-file run is that file's own duration, unless it was cut.
            timed[FILES[start]] = (seconds, code == '124')
    slow = sorted([(s, f, cut) for f, (s, cut) in timed.items() if s >= 20 or cut],
                  reverse=True)
    fast = sorted([(s, f) for f, (s, cut) in timed.items() if s < 20 and not cut])
    unknown = [f for f in FILES if f not in timed]
    est = sum(s for s, _, _ in slow) + sum(s for s, _ in fast) + 20 * len(unknown)
    print(f'files {len(FILES)} · timed {len(timed)} · unknown {len(unknown)}')
    print(f'slow (own call): {len(slow)}')
    for s, f, cut in slow:
        print(f'  {s:>4}s{" (cut - lower bound)" if cut else ""}  {f}')
    print(f'fast (batchable): {len(fast)} · median '
          f'{sorted(s for s, _ in fast)[len(fast)//2] if fast else 0}s')
    print(f'estimated total at {CAP}s caps: {est // 60}m {est % 60}s '
          f'(plus ~4s startup per call)')


if __name__ == '__main__':
    main()
