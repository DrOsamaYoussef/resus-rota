#!/usr/bin/env python3
"""The fixture registry: which departments the suite builds, from which file.

    tool/fixture_registry.py --write     write tool/fixture_registry.json
    tool/fixture_registry.py --check     fail if the tree and the registry differ

Why this exists: the gate reports "47 months across 47 departments", and until
this file there was nothing in the repo that could say WHICH 47 - the numbers
came from a table typed by hand, and a gate that cannot be regenerated from the
tree is not a gate. The departments are defined inside the test files (202
`DepartmentConfig(` definitions across 171 files, most of them a base
department plus a `copyWith` for that one test), so the registry does not move
them: it indexes them. Every entry is read from the tree, so the registry
cannot drift ahead of it - `--check` fails when a department appears in one and
not the other.

The entry is a department id, the files that define it, and the builds the
suite asks of it (year, month, seed) where the call is written plainly enough
to read. A build that this cannot resolve is left out and counted, never
guessed.
"""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST = os.path.join(ROOT, 'test')
OUT = os.path.join(ROOT, 'tool', 'fixture_registry.json')

DEF = re.compile(r'DepartmentConfig\(')
ID_IN_DEF = re.compile(r"id:\s*'([^']+)'")
BUILD = re.compile(
    r'RosterEngine\(\s*([A-Za-z_][\w\.]*(?:\(\))?)[^,]*,\s*seed:\s*(\d+)\s*\)'
    r'\s*\.generate\(\s*(\d+)\s*,\s*(\d+)')
GEN = re.compile(r'\.generate\s*\(')


def scan():
    departments = {}
    unresolved = 0
    builds_total = 0
    for name in sorted(os.listdir(TEST)):
        if not name.endswith('.dart'):
            continue
        path = os.path.join(TEST, name)
        text = open(path).read()
        builds_total += len(GEN.findall(text))
        resolved = BUILD.findall(text)
        unresolved += len(GEN.findall(text)) - len(resolved)
        for expr, seed, year, month in resolved:
            key = f'{year}-{int(month):02d}'
            for dep in departments.values():
                pass
        # department ids: the first `id:` inside each DepartmentConfig(...) call
        for m in DEF.finditer(text):
            window = text[m.end():m.end() + 800]
            idm = ID_IN_DEF.search(window)
            if not idm:
                continue
            dep = idm.group(1)
            entry = departments.setdefault(dep, {'id': dep, 'files': [],
                                                 'builds': []})
            if name not in entry['files']:
                entry['files'].append(name)
            for expr, seed, year, month in resolved:
                b = {'file': name, 'config': expr, 'year': int(year),
                     'month': int(month), 'seed': int(seed)}
                if b not in entry['builds']:
                    entry['builds'].append(b)
    out = {
        'departments': [departments[k] for k in sorted(departments)],
        'counts': {
            'departments': len(departments),
            'test_files': len([n for n in os.listdir(TEST)
                               if n.endswith('.dart')]),
            'generate_calls': builds_total,
            'generate_calls_resolved': builds_total - unresolved,
            'generate_calls_unresolved': unresolved,
        },
    }
    return out


def main(argv):
    data = scan()
    if '--write' in argv:
        with open(OUT, 'w') as f:
            json.dump(data, f, indent=1, sort_keys=True)
            f.write('\n')
        c = data['counts']
        print(f"wrote {OUT}: {c['departments']} departments, "
              f"{c['generate_calls']} generate() calls "
              f"({c['generate_calls_resolved']} resolved, "
              f"{c['generate_calls_unresolved']} not)")
        return 0
    if '--check' in argv:
        if not os.path.exists(OUT):
            print(f"no registry at {OUT} - run --write")
            return 2
        held = json.load(open(OUT))
        tree = {d['id']: d for d in data['departments']}
        reg = {d['id']: d for d in held['departments']}
        problems = []
        for d in sorted(set(tree) - set(reg)):
            problems.append(f'in the tree, not in the registry: {d}')
        for d in sorted(set(reg) - set(tree)):
            problems.append(f'in the registry, not in the tree: {d}')
        # A department that moved file, or whose build changed, is a different
        # fixture even though its id is the same. Comparing ids alone would
        # accept a tree that builds something else under the same name, which is
        # the hand-kept table wearing a registry's clothes.
        for d in sorted(set(tree) & set(reg)):
            tf = sorted(tree[d]['files'])
            rf = sorted(reg[d]['files'])
            if tf != rf:
                problems.append(f'{d} moved file: tree={tf} registry={rf}')
            tb = sorted((b['file'], b['year'], b['month'], b['seed'])
                        for b in tree[d]['builds'])
            rb = sorted((b['file'], b['year'], b['month'], b['seed'])
                        for b in reg[d]['builds'])
            if tb != rb:
                problems.append(f'{d} builds changed: tree={tb} registry={rb}')
        if problems:
            for line in problems:
                print(line)
            return 1
        print(f"registry matches the tree: {len(tree)} departments")
        return 0
    print(__doc__)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
