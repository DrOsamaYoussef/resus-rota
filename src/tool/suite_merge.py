#!/usr/bin/env python3
"""The four lists, from the chunks the suite was run in.

    python3 tool/suite_merge.py build/suite

Reads every build/suite/chunk-*.json written by tool/suite_chunk.sh, plus the
tests declared in test/*.dart, and writes:

  pass.txt     started and finished successfully
  fail.txt     started and finished with a failure or an error
  timeout.txt  started and never finished (the file was cut at the cap)
  notrun.txt   declared in a file no chunk reached, or declared and never started

A test that did not run is never a pass, and a file cut at the cap is never a
failure: a timeout and a failure are different facts about different things.
"""
import glob
import json
import os
import re
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else 'build/suite'


def norm(s):
    s = s.replace("\\'", "'").replace('\\"', '"')
    s = s.replace('\u200f', '').replace('\u200e', '')
    return re.sub(r'\s+', ' ', s).strip()


def declared():
    out = []
    for path in sorted(glob.glob('test/*.dart')):
        src = open(path, encoding='utf-8').read()
        for m in re.finditer(
                r"\b(?:testWidgets|test)\(\s*(?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\")",
                src):
            name = m.group(1) if m.group(1) is not None else m.group(2)
            out.append((path, norm(name)))
    return out


def cut_files():
    """The files inside a chunk the clock cut.

    Scoped to that chunk's own slice of the sorted file list: a cut chunk says
    nothing about a file in a different chunk, and treating every unstarted test
    in the tree as a timeout turned 78 passes into 633 timeouts once.
    """
    order = sorted(glob.glob('test/*.dart'))
    cut = set()
    for marker in glob.glob(os.path.join(OUT, 'cut-*')):
        try:
            start = int(os.path.basename(marker).split('-')[1])
            size = int(open(marker).read().strip() or '0')
        except Exception:
            continue
        cut.update(order[start:start + size])
    return cut


def chunks():
    started, finished = {}, {}
    for path in sorted(glob.glob(os.path.join(OUT, 'chunk-*.json'))):
        # Test ids are per process: every chunk numbers its tests from the same
        # start, so an id alone collides across chunks and the last chunk read
        # overwrote the rest. The file name is part of the key.
        tag = os.path.basename(path)
        for line in open(path, encoding='utf-8', errors='replace'):
            line = line.strip()
            if not line.startswith('{'):
                continue
            try:
                e = json.loads(line)
            except Exception:
                continue
            t = e.get('type')
            if t == 'testStart':
                test = e.get('test') or {}
                name = test.get('name', '')
                if name.startswith('loading '):
                    continue
                started[(tag, test.get('id'))] = norm(name)
            elif t == 'testDone':
                if e.get('hidden'):
                    continue
                finished[(tag, e.get('testID'))] = (e.get('result', ''),
                                                    bool(e.get('skipped')))
    return started, finished


def build_stamp():
    """Which tree these lists came from, written into the output itself.

    A list without its build is a list that can be mistaken for another tree's -
    which is exactly what happened once tonight: chunks from two trees were
    merged and the numbers described neither of them.
    """
    import subprocess
    def run(*args):
        try:
            return subprocess.run(args, capture_output=True, text=True,
                                  timeout=20).stdout.strip()
        except Exception:
            return ''
    head = run('git', 'rev-parse', 'HEAD')
    dirty = run('git', 'status', '--porcelain')
    return (f'commit {head or "unknown"}\n'
            f'dirty {"yes" if dirty else "no"}\n'
            f'files {len(dirty.splitlines()) if dirty else 0} changed\n')


def main():
    decl = declared()
    cut = cut_files()
    started, finished = chunks()
    by_name = {}
    for tid, name in started.items():
        by_name.setdefault(name, []).append(tid)

    lists = {'pass': [], 'fail': [], 'timeout': [], 'notrun': []}
    seen = set()
    for path, name in decl:
        seen.add(name)
        ids = by_name.get(name) or []
        verdict = None
        for tid in ids:
            if tid in finished:
                verdict = finished[tid]
                break
        if verdict is None:
            # Started with no verdict is a timeout; never started is not-run -
            # and inside a chunk the clock cut, never started is also a timeout,
            # because that file was in the queue when the time ran out.
            if ids or path in cut:
                lists['timeout'].append((path, name))
            else:
                lists['notrun'].append((path, name))
        elif verdict[1]:
            lists['notrun'].append((path, name + ' (skipped)'))
        elif verdict[0] == 'success':
            lists['pass'].append((path, name))
        elif path in cut:
            # The runner reports an error for a test whose isolate was killed
            # with the chunk. That is the clock, not the test: a cut chunk's
            # non-success is a timeout, and calling it a failure would put a red
            # mark on a test nobody saw finish.
            lists['timeout'].append((path, name))
        else:
            lists['fail'].append((path, name, verdict[0]))

    # A test the runner reported but the tree does not declare cannot be counted
    # as any of the four: it is named in a fifth list so it is never lost.
    extra = sorted(set(started.values()) - seen)
    for key, rows in lists.items():
        with open(os.path.join(OUT, f'{key}.txt'), 'w', encoding='utf-8') as f:
            for row in rows:
                f.write(' :: '.join(row) + '\n')
    with open(os.path.join(OUT, 'unknown.txt'), 'w', encoding='utf-8') as f:
        for name in extra:
            f.write(name + '\n')

    stamp = build_stamp()
    with open(os.path.join(OUT, 'build.txt'), 'w', encoding='utf-8') as f:
        f.write(stamp)
    print(stamp.strip())
    print('declared {} · pass {} · fail {} · timeout {} · not-run {} · unknown {}'
          .format(len(decl), len(lists['pass']), len(lists['fail']),
                  len(lists['timeout']), len(lists['notrun']), len(extra)))


if __name__ == '__main__':
    main()
