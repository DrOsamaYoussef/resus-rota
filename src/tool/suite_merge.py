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


LITERAL = re.compile(r"\s*(?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\")")


def declared():
    """Every test name a file declares, with adjacent literals joined.

    A Dart test name is often written as several literals on several lines -
    'one half, ' 'the other half' - and the runner reports the joined sentence.
    Reading only the first literal made 181 real results fall out of every
    column into "unknown", which is the same class of mistake as the shared ids:
    a number that describes the parser, not the suite.
    """
    out = []
    for path in sorted(glob.glob('test/*.dart')):
        src = open(path, encoding='utf-8').read()
        for m in re.finditer(r"\b(?:testWidgets|test)\(", src):
            pos = m.end()
            parts = []
            while True:
                lit = LITERAL.match(src, pos)
                if not lit:
                    break
                parts.append(lit.group(1) if lit.group(1) is not None else lit.group(2))
                pos = lit.end()
            if parts:
                out.append((path, norm(''.join(parts))))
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


def expected_actual(text):
    """The two lines a failing `expect` writes, pulled out of the error body.

    The head's word, 29 December 12:57: the warden knows a test fell and not
    where it fell, because the export carried no expected/actual. The runner
    puts both in the error event: `Expected: <one line>`, `Actual: <one line>`,
    then the reason. A failure that is not an expect - an exception, a missing
    element - has neither line, and the columns stay empty rather than being
    filled with the message: "no expected value" and "expected nothing" are
    different facts.
    """
    out = {'expected': '', 'actual': ''}
    lines = (text or '').splitlines()
    for i, line in enumerate(lines):
        t = line.strip()
        for key in ('Expected:', 'Actual:'):
            if t.startswith(key):
                value = t[len(key):].strip()
                # A multi-line expectation continues on the indented lines that
                # follow, until a line that starts a new label.
                j = i + 1
                while j < len(lines):
                    nxt = lines[j]
                    if not nxt.strip():
                        break
                    if nxt.strip().startswith(('Expected:', 'Actual:',
                                               'Which:', 'Which means')):
                        break
                    if not nxt.startswith(('  ', '\t')):
                        break
                    value = (value + ' ' + nxt.strip()).strip()
                    j += 1
                out['expected' if key == 'Expected:' else 'actual'] = value
    return out


def chunks():
    started, finished, errors, seconds = {}, {}, {}, {}
    start_time = {}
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
                if isinstance(e.get('time'), int):
                    start_time[(tag, test.get('id'))] = e['time']
            elif t == 'testDone':
                if e.get('hidden'):
                    continue
                finished[(tag, e.get('testID'))] = (e.get('result', ''),
                                                    bool(e.get('skipped')))
                start = start_time.get((tag, e.get('testID')))
                if isinstance(start, int) and isinstance(e.get('time'), int):
                    seconds[(tag, e.get('testID'))] = (e['time'] - start) / 1000.0
            elif t == 'error':
                # Several errors can land on one test; the first is the one the
                # failure is about, and the ones after it are usually the same
                # assertion reported again by the framework.
                errors.setdefault((tag, e.get('testID')), e.get('error', ''))
    return started, finished, errors, seconds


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
    started, finished, errors, seconds = chunks()
    # The runner prefixes a group name to the test's own, so a declared name is
    # matched as a SUFFIX of what the runner reported. Exact matches win; a
    # declared name with more than one suffix match is left ambiguous and said
    # so rather than guessed.
    by_name = {}
    for tid, name in started.items():
        by_name.setdefault(name, []).append(tid)

    def ids_for(declared_name):
        if declared_name in by_name:
            return by_name[declared_name], 'exact'
        hits = []
        for name, tids in by_name.items():
            if name.endswith(' ' + declared_name):
                hits.extend(tids)
        return hits, ('suffix' if len(hits) == 1 else
                      ('ambiguous' if hits else 'none'))

    lists = {'pass': [], 'fail': [], 'timeout': [], 'notrun': []}
    fail_detail = []
    seen = set()
    matched_runner_names = set()
    ambiguous = []
    for path, name in decl:
        seen.add(name)
        ids, how = ids_for(name)
        for tid in ids:
            matched_runner_names.add(started.get(tid, ''))
        if how == 'ambiguous':
            ambiguous.append((path, name, len(ids)))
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
            for tid in ids:
                if tid in finished and finished[tid][0] != 'success':
                    fail_detail.append({
                        'file': path,
                        'test': name,
                        'seconds': round(seconds.get(tid, 0.0), 1),
                        **expected_actual(errors.get(tid, '')),
                        'error': (errors.get(tid, '').strip().splitlines() or [''])[0],
                    })
                    break

    # A test the runner reported but the tree does not declare cannot be counted
    # as any of the four: it is named in a fifth list so it is never lost.
    # A runner name the tree does not declare. Compared against the names that
    # were MATCHED, not against the declared strings: a group-prefixed name
    # matched to its declaration is not unknown, and comparing the two forms
    # directly reported 153 matched tests as unplaceable.
    extra = sorted(set(started.values()) - matched_runner_names
                   - {'(setUpAll)', '(tearDownAll)'})
    for key, rows in lists.items():
        with open(os.path.join(OUT, f'{key}.txt'), 'w', encoding='utf-8') as f:
            for row in rows:
                f.write(' :: '.join(row) + '\n')
    with open(os.path.join(OUT, 'unknown.txt'), 'w', encoding='utf-8') as f:
        for name in extra:
            f.write(name + '\n')

    # The export the warden asked for on 29 December: every failing test with
    # what it expected and what it got, so a failure is readable without opening
    # the JSON. Seconds are there because a failure that took 0.1 s and one that
    # took 60 s are different findings.
    with open(os.path.join(OUT, 'failures.csv'), 'w', encoding='utf-8') as f:
        f.write('file,test,expected,actual,seconds,error\n')
        for row in fail_detail:
            cells = [row['file'], row['test'], row['expected'], row['actual'],
                     f"{row['seconds']}", row['error']]
            f.write(','.join('"' + c.replace('"', '""') + '"' for c in cells)
                    + '\n')

    stamp = build_stamp()
    with open(os.path.join(OUT, 'build.txt'), 'w', encoding='utf-8') as f:
        f.write(stamp)
    print(stamp.strip())
    print('declared {} · pass {} · fail {} · timeout {} · not-run {} · unknown {}'
          ' · ambiguous {}'
          .format(len(decl), len(lists['pass']), len(lists['fail']),
                  len(lists['timeout']), len(lists['notrun']), len(extra),
                  len(ambiguous)))


if __name__ == '__main__':
    main()
