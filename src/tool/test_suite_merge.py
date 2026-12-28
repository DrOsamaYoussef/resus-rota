#!/usr/bin/env python3
"""The merge's own test: a cut chunk marks its files, and nothing else.

    python3 tool/test_suite_merge.py

The bug this exists for shipped nothing, but it nearly did: the first merge
turned every unstarted test in the tree into a timeout as soon as one chunk was
cut, and reported 633 timeouts where 78 tests had passed. A number that is true
about the tool and false about the app is the kind this lane must not produce,
so the rule is pinned here rather than trusted.

It builds a throw-away directory with three chunk files - one clean, one cut,
one never written at all - and asserts:

  * a test that finished successfully is a pass;
  * a test that started and never finished is a timeout;
  * an unstarted test in the CUT chunk's files is a timeout;
  * an unstarted test in a file of another chunk is NOT a timeout (not-run).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.dirname(HERE)


def write_chunk(path, events):
    with open(path, 'w', encoding='utf-8') as f:
        for e in events:
            f.write(json.dumps(e) + '\n')


def main():
    work = tempfile.mkdtemp(prefix='merge-test-')
    try:
        out = os.path.join(work, 'out')
        os.makedirs(out)
        # A tree of three files, in sorted order, so chunk indices are known.
        for name in ('a_first', 'b_cut', 'c_later'):
            with open(os.path.join(work, f'test_{name}.dart'), 'w') as f:
                f.write(f"void main() {{ test('{name} one', () {{}});"
                        f" test('{name} two', () {{}}); }}\n")
        # chunk 0: a_first, both tests pass.
        write_chunk(os.path.join(out, 'chunk-0.json'), [
            {'type': 'testStart', 'test': {'id': 1, 'name': 'a_first one'}},
            {'type': 'testDone', 'testID': 1, 'result': 'success'},
            {'type': 'testStart', 'test': {'id': 2, 'name': 'a_first two'}},
            {'type': 'testDone', 'testID': 2, 'result': 'success'},
        ])
        # chunk 1: b_cut, one test starts and never finishes, the other never
        # starts; the chunk is marked cut with its own size.
        write_chunk(os.path.join(out, 'chunk-1.json'), [
            {'type': 'testStart', 'test': {'id': 3, 'name': 'b_cut one'}},
        ])
        open(os.path.join(out, 'cut-1'), 'w').write('1')
        # c_later has no chunk at all: never reached.

        # The merge reads test/*.dart relative to the current directory.
        fake = os.path.join(work, 'repo')
        os.makedirs(os.path.join(fake, 'test'))
        for name in ('a_first', 'b_cut', 'c_later'):
            shutil.copy(os.path.join(work, f'test_{name}.dart'),
                        os.path.join(fake, 'test', f'{name}_test.dart'))
        shutil.copy(os.path.join(HERE, 'suite_merge.py'),
                    os.path.join(fake, 'suite_merge.py'))
        subprocess.run([sys.executable, 'suite_merge.py', out], cwd=fake,
                       check=True, capture_output=True, text=True)

        def lines(name):
            path = os.path.join(out, name)
            if not os.path.exists(path):
                return []
            return [l.strip() for l in open(path, encoding='utf-8') if l.strip()]

        passed = lines('pass.txt')
        timeout = lines('timeout.txt')
        notrun = lines('notrun.txt')

        assert len(passed) == 2, f'expected 2 passes, got {passed}'
        assert any('b_cut one' in l for l in timeout), \
            f'a test that started and never finished must be a timeout: {timeout}'
        assert any('b_cut two' in l for l in timeout), \
            f'an unstarted test in a CUT chunk is a timeout: {timeout}'
        assert not any('c_later' in l for l in timeout), \
            f'a file outside the cut chunk is NOT a timeout: {timeout}'
        assert any('c_later one' in l for l in notrun), \
            f'a file never reached is not-run: {notrun}'
        print('suite_merge: 4 assertions PASS')
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    main()
