#!/usr/bin/env python3
"""Hash the LIVE rules document, never a local copy of it.

    tools google-docs get --document-id <id> --json > /tmp/rules_live.json
    tools workspace put --path /tmp/rules_live.json
    python3 tool/rules_hash.py /tmp/rules_live.json

Method (document version 1.24): for each rule in number order its heading and
then its paragraphs; then the engine and verification section, every line in
order including its title; then the settings table row by row, one line each
with the cells joined by a single space. Every line whitespace-collapsed, joined
by a single newline, UTF-8, SHA-256. The appendix is not hashed.

A local copy older than STALE_MINUTES is refused rather than hashed: a hash check
that reads its own copy is the one failure a hash check exists to prevent.
"""
import hashlib
import json
import os
import re
import sys
import time

STALE_MINUTES = 15
EXPECTED_VERSION = '1.24'
EXPECTED_HASH = '8b063e58258c96f267ae6662477c821417499400f5dbab01cbdb30f50880e5ef'


def collapse(t):
    return re.sub(r'\s+', ' ', t).strip()


def para_text(p):
    return ''.join(e.get('textRun', {}).get('content', '')
                   for e in p.get('elements', []))


def walk(content, out):
    for el in content:
        if 'paragraph' in el:
            out.append(para_text(el['paragraph']))
        elif 'table' in el:
            for row in el['table'].get('tableRows', []):
                cells = []
                for c in row.get('tableCells', []):
                    parts = []
                    walk(c.get('content', []), parts)
                    cells.append(collapse(' '.join(parts)))
                out.append('| ' + ' | '.join(cells) + ' |')
        elif 'tableOfContents' in el:
            walk(el['tableOfContents'].get('content', []), out)


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else '/tmp/rules_live.json'
    expected = sys.argv[2] if len(sys.argv) > 2 else EXPECTED_HASH
    age = (time.time() - os.path.getmtime(path)) / 60.0
    if age > STALE_MINUTES:
        print(f'REFUSED: {path} is {age:.0f} minutes old; fetch the live document')
        sys.exit(2)
    doc = json.load(open(path))['document']
    lines = []
    tabs = doc.get('tabs') or []
    if tabs:
        for tab in tabs:
            walk((tab.get('documentTab') or {}).get('body', {}).get('content', []),
                 lines)
    else:
        walk(doc.get('body', {}).get('content', []), lines)
    lines = [collapse(l) for l in lines]
    lines = [l for l in lines if l]
    for i, l in enumerate(lines):
        if l.lower().startswith('appendix'):
            lines = lines[:i]
            break
    rules, current = {}, None
    for line in lines:
        if (re.match(r'^Rules \d+ to \d+', line) or line == '1. The rules'
                or line.startswith('2. Engine and verification')
                or line.startswith('3. The department settings')):
            current = None
            continue
        m = re.match(r'^(\d{1,2})\.\s+(.+)$', line)
        if m and 1 <= int(m.group(1)) <= 76 and not line.startswith('|'):
            n = int(m.group(1))
            rules.setdefault(n, [line, []])
            rules[n][0] = line
            current = n
            continue
        if current is not None and not line.startswith('|'):
            rules[current][1].append(line)
    mech, collecting = [], False
    for line in lines:
        if line.startswith('2. Engine and verification mechanism'):
            collecting = True
            mech.append(line)
        elif line.startswith('3. The department settings'):
            collecting = False
        elif collecting and not line.startswith('|'):
            mech.append(line)
    out = []
    for n in sorted(rules):
        out.append(rules[n][0])
        out.extend(rules[n][1])
    out.extend(mech)
    srows = [l for l in lines if re.match(r'^\| S\d+', l)]
    for row in srows:
        cells = [c for c in (collapse(x) for x in row.strip('|').split('|')) if c]
        out.append(' '.join(cells))
    digest = hashlib.sha256('\n'.join(out).encode('utf-8')).hexdigest()
    version = next((m.group(1) for l in lines
                    for m in [re.search(r'Version (\d+\.\d+)', l)] if m), None)
    print(f'live document version {version}: rules {len(rules)}  '
          f'settings rows {len(srows)}  lines {len(out)}  sha256 {digest}')
    ok = digest == expected
    print('MATCH' if ok else f'MISMATCH expected {expected}')
    if version != EXPECTED_VERSION:
        print(f'BUILD IS BEHIND: document is {version}, build written against '
              f'{EXPECTED_VERSION}')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
