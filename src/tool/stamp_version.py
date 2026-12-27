"""Stamp the built web bundle with what it is.

Flutter writes build/web/version.json from pubspec, so every build of the same
pubspec carries the same words: the site can serve a new bundle and still say
0.1.0 / 1. That is why a deploy could not be identified except by bundle size.

This runs after `flutter build web` and writes three things into that file, from
the tree, not from a hand:

  build_id      the first 12 characters of the commit the bundle was built from
  built_at      the moment the stamp was written, ISO 8601 with the offset
  build_number  the previous number plus one, kept in build/build_number.txt

A build that is not stamped says so instead of guessing: outside a git tree, or
with a dirty tree, build_id carries the reason.
"""
import json, subprocess, sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(__file__).resolve().parent.parent
version_file = root / 'build' / 'web' / 'version.json'
counter = root / 'build' / 'build_number.txt'
if not version_file.exists():
    sys.exit('no build/web/version.json - run flutter build web first')


def git(*args):
    try:
        return subprocess.run(['git', *args], cwd=root, capture_output=True,
                              text=True, check=True).stdout.strip()
    except Exception:
        return ''


commit = git('rev-parse', '--short=12', 'HEAD')
dirty = git('status', '--porcelain')
if not commit:
    build_id = 'unstamped: not a git tree'
elif dirty:
    build_id = commit + '-dirty'
else:
    build_id = commit

number = 1
if counter.exists():
    try:
        number = int(counter.read_text().strip() or '1') + 1
    except ValueError:
        number = 1
counter.parent.mkdir(parents=True, exist_ok=True)
counter.write_text(f'{number}\n')

doc = json.loads(version_file.read_text())
doc['build_id'] = build_id
doc['built_at'] = datetime.now(timezone.utc).astimezone().isoformat(timespec='seconds')
doc['build_number'] = str(number)
version_file.write_text(json.dumps(doc, indent=2) + '\n')
print('stamped', version_file)
print(json.dumps(doc, indent=2))
