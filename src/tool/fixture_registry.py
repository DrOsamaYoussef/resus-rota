#!/usr/bin/env python3
"""The fixture registry: which departments the suite builds, and from where.

    tool/fixture_registry.py --write     write the fixtures and the registry
    tool/fixture_registry.py --check     fail if the tree, the fixtures and the
                                         registry disagree

Why this exists: the gate reported "47 months across 47 departments", and until
this file there was nothing in the repo that could say WHICH 47. The number came
from a table typed by hand, and a gate that cannot be regenerated from the tree
is not a gate.

What changed on 30 December 2026: the registry no longer indexes the test files
as text. A regex over Dart could say that a department was mentioned; it could
not say what the department is, and it could not be run. The departments are now
exported as DepartmentConfig JSON by tool/export_fixture_configs.py, one file
per configuration, in the shape of assets/fixtures/example_department.json, and
this registry indexes those files. Every number below is counted from them:

    departments   distinct department ids with at least one fixture
    fixtures      the JSON files, one per configuration the suite builds
    builds        RosterEngine(...).generate(year, month) calls that resolve to
                  a fixture, with their seed
    unresolved    definitions and builds this tool could not read, each named

`--check` regenerates the export in memory and compares it with what is
committed: a department added, removed, moved to another file, given another
month or seed, or edited in a way that changes its JSON makes the check fail and
names the fixture. That is what keeps this from becoming the hand-kept table
with a registry's clothes on.
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import export_fixture_configs as export  # noqa: E402

ROOT = export.ROOT
FIX = export.FIX
OUT = os.path.join(ROOT, 'tool', 'fixture_registry.json')
INDEX = os.path.join(ROOT, 'tool', 'fixture_export.json')


def build():
    """(registry, {fixture file name: its JSON text}) read from the tree."""
    index = export.build_index()
    files = {}
    for item in index['fixtures']:
        path = os.path.join(FIX, item['file'])
        data = export.fixture_for(item['file'])
        files[item['file']] = json.dumps(data, indent=2) + '\n'

    builds_by_fixture = {}
    for b in index['builds']:
        builds_by_fixture.setdefault(b['fixture'], []).append({
            'year': b['year'], 'month': b['month'], 'seed': b['seed'],
            'file': b['file'], 'line': b['line']})

    departments = {}
    for item in index['fixtures']:
        dep = departments.setdefault(item['id'], {'id': item['id'],
                                                  'fixtures': [], 'builds': []})
        dep['fixtures'].append(item['file'])
        dep['fixtures'].sort()
        for b in builds_by_fixture.get(item['file'], []):
            entry = dict(b)
            entry['fixture'] = item['file']
            dep['builds'].append(entry)

    registry = {
        'departments': [departments[k] for k in sorted(departments)],
        'fixtures': [{'file': item['file'], 'id': item['id'],
                      'doctors': item['doctors'], 'sources': item['sources']}
                     for item in index['fixtures']],
        'counts': index['counts'],
        'unresolved': index['unresolved'],
        'unresolved_builds': index['unresolved_builds'],
    }
    measured = measure()
    if measured is not None:
        registry['measurements'] = measured
        registry['counts']['measured'] = measured['counts']['fixtures']
        registry['counts']['measured_clean'] = measured['counts']['clean']
        registry['counts']['measured_with_failures'] = measured['counts']['with_failures']
    return registry, files


def measure():
    """The engine run over the fixtures, when tool/measure_fixtures.py has run.

    The registry carries the result so that the number a report quotes - how
    many months were built, how many departments, how many failed and on what -
    is counted from the fixtures and their run, never typed.
    """
    path = os.path.join(ROOT, 'tool', 'fixture_measurements.json')
    if not os.path.exists(path):
        return None
    data = json.load(open(path))
    return {'counts': data['counts'],
            'failures_by_check': {k: v['count']
                                  for k, v in data['failures_by_check'].items()}}


def main(argv):
    registry, files = build()
    if '--write' in argv:
        os.makedirs(FIX, exist_ok=True)
        for name, text in files.items():
            with open(os.path.join(FIX, name), 'w') as fh:
                fh.write(text)
        with open(OUT, 'w') as fh:
            json.dump(registry, fh, indent=1, sort_keys=True)
            fh.write('\n')
        c = registry['counts']
        print(f"wrote {c['fixtures']} fixtures over {c['departments']} departments, "
              f"{c['builds']} builds; {c['unresolved']} definitions and "
              f"{c['builds_unresolved']} builds unresolved")
        if 'measurements' in registry:
            m = registry['measurements']['counts']
            print(f"  measured {m['fixtures']}: {m['clean']} clean, "
                  f"{m['with_failures']} with failures, "
                  f"{m['engine_errors']} engine errors")
        return 0
    if '--check' in argv:
        problems = []
        if not os.path.exists(OUT):
            print(f'no registry at {OUT} - run --write')
            return 2
        held = json.load(open(OUT))
        for name, text in files.items():
            path = os.path.join(FIX, name)
            if not os.path.exists(path):
                problems.append(f'fixture missing from the tree: {name}')
                continue
            if open(path).read() != text:
                problems.append(f'fixture differs from the tree: {name}')
        known = {item['file'] for item in registry['fixtures']}
        extra = [n for n in os.listdir(FIX)
                 if n.endswith('.json') and n not in known
                 and n not in ('example_department.json', 'example_ward.json',
                               'one_breach.json')]
        for name in sorted(extra):
            problems.append(f'fixture in the tree, not from any definition: {name}')
        if held.get('counts') != registry['counts']:
            problems.append(f"counts differ: tree={registry['counts']} "
                            f"registry={held.get('counts')}")
        held_dep = {d['id']: d for d in held.get('departments', [])}
        tree_dep = {d['id']: d for d in registry['departments']}
        for ident in sorted(set(tree_dep) - set(held_dep)):
            problems.append(f'department in the tree, not in the registry: {ident}')
        for ident in sorted(set(held_dep) - set(tree_dep)):
            problems.append(f'department in the registry, not in the tree: {ident}')
        for ident in sorted(set(held_dep) & set(tree_dep)):
            a, b = tree_dep[ident], held_dep[ident]
            if sorted(a['fixtures']) != sorted(b['fixtures']):
                problems.append(f'{ident} fixtures changed: tree={a["fixtures"]} '
                                f'registry={b["fixtures"]}')
            # 2 Jan 2027: the line and the file are part of a build. Without
            # them a call that moved to another line, or to another file,
            # compared equal - the registry kept pointing at a line that no
            # longer holds the call, and the check still said it matched.
            ka = sorted((x['fixture'], x['year'], x['month'], x['seed'],
                         x.get('file'), x.get('line'))
                        for x in a['builds'])
            kb = sorted((x['fixture'], x['year'], x['month'], x['seed'],
                         x.get('file'), x.get('line'))
                        for x in b['builds'])
            if ka != kb:
                problems.append(f'{ident} builds changed: tree={ka} registry={kb}')
        # 2 Jan 2027: the two lists this tool exists to name. counts carries
        # only their size, so a definition that became unresolved in place -
        # one name resolved, another broke - kept the count and passed.
        for key in ('unresolved', 'unresolved_builds'):
            ka = sorted(json.dumps(x, sort_keys=True)
                        for x in registry.get(key) or [])
            kb = sorted(json.dumps(x, sort_keys=True)
                        for x in held.get(key) or [])
            if ka != kb:
                only_tree = [x for x in ka if x not in kb][:3]
                only_held = [x for x in kb if x not in ka][:3]
                problems.append(
                    f'{key} changed: tree has {len(ka)}, registry has {len(kb)}; '
                    f'not in the registry: {only_tree}; '
                    f'not in the tree: {only_held}')
        if problems:
            for line in problems:
                print(line)
            return 1
        c = registry['counts']
        print(f"registry matches the tree: {c['fixtures']} fixtures over "
              f"{c['departments']} departments, {c['builds']} builds, "
              f"{c['unresolved']} unresolved definitions, "
              f"{c['builds_unresolved']} unresolved builds")
        if 'measurements' in registry:
            m = registry['measurements']['counts']
            print(f"  measured {m['fixtures']}: {m['clean']} clean, "
                  f"{m['with_failures']} with failures, "
                  f"{m['engine_errors']} engine errors")
        return 0
    print(__doc__)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
