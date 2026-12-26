#!/usr/bin/env python3
"""check_identity.py — a render and a build draw the mark from one file.

Written 22 December 2026, after 326 renders went to the owner carrying a mark the
build had already replaced. The pipeline was hand-written HTML outside the
repository, so no gate could see it. This is the gate, and it runs where the
renders are produced.

What it refuses:

  1. NO SOURCE.  The tree's identity assets are missing or unreadable.
  2. A RENDER ON ANOTHER MARK.  A splash image in the render output does not
     match any frame the tree ships, by pixel signature. This is the fault that
     shipped: the renders drew the pulse alone on #08201E while the tree drew the
     pulse with its gold barb and the 3x3 grid above it on #1E4D3B.
  3. A HAND-DRAWN MARK.  A generator in the render directory draws the mark
     itself, or points at an identity image that is not the tree's asset.

Exit 0 when every render is on the shipped mark, 1 with a plain sentence per
failure, 2 on a usage or parse error, so a broken check is never read as a pass.

Usage:
  python3 check_identity.py --tree <tree dir> --renders <render output dir> [--generators <dir>]

  --tree        a checkout or extracted tree of the app (the build's source)
  --renders     the directory the renders are written to
  --generators  the directory the render generators live in (default: /tmp/design)

The identity source is assets/splash/splash_{en,ar}_{0,250,550,900}.webp, read by
lib/src/ui/splash.dart. If a build ever moves it, move IDENTITY_DIR with it, in
one place, here.
"""

import argparse
import hashlib
import os
import re
import sys

IDENTITY_DIR = os.path.join('assets', 'splash')
IDENTITY_GLOB = ('splash_en_900.webp', 'splash_ar_900.webp',
                 'splash_en_0.webp', 'splash_ar_0.webp',
                 'splash_en_250.webp', 'splash_ar_250.webp',
                 'splash_en_550.webp', 'splash_ar_550.webp')
SIG = 32          # signature is SIG x SIG greyscale
TOLERANCE = 10.0  # mean absolute difference per channel, 0..255


def die(msg, code=1):
    print('IDENTITY CHECK FAILED: ' + msg)
    sys.exit(code)


def ok(msg):
    print('ok: ' + msg)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def signature(path):
    """A 32x32 greyscale signature. Compares the picture, not the container, so a
    webp frame and a png render of the same frame agree."""
    try:
        from PIL import Image
    except ImportError:
        die('Pillow is not installed; this check needs it to read the pictures', 2)
    with Image.open(path) as im:
        im = im.convert('L').resize((SIG, SIG), Image.LANCZOS)
        return list(im.tobytes())


def distance(a, b):
    return sum(abs(x - y) for x, y in zip(a, b)) / float(len(a))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--tree', required=True)
    ap.add_argument('--renders', required=True)
    ap.add_argument('--generators', default='/tmp/design')
    ap.add_argument('--pattern',
                    default=r'^splash-(en|ar)-(0|250|550|900)ms(-[a-z0-9-]+)?\.png$',
                    help='which files in --renders are the app\'s own splash renders; '
                         'default is the pipeline\'s naming convention')
    ap.add_argument('--all-splash', action='store_true',
                    help='also scan every file with splash in its name, including '
                         'direction studies and contact sheets')
    args = ap.parse_args()

    # 1. the source of the mark
    frames = []
    for name in IDENTITY_GLOB:
        path = os.path.join(args.tree, IDENTITY_DIR, name)
        if not os.path.isfile(path):
            die('the tree has no identity frame at %s. The mark has one source; '
                'find it before trusting any render.' % path)
        frames.append((name, path, signature(path), sha256(path)))
    ok('%d identity frames in the tree; splash_en_900.webp sha256 %s'
       % (len(frames), frames[0][3][:16] + '…'))

    # 2. every splash render is on one of those frames
    if not os.path.isdir(args.renders):
        die('no render directory at %s' % args.renders, 2)
    checked = 0
    bad_renders = 0
    failures = []
    pat = re.compile(args.pattern)
    for name in sorted(os.listdir(args.renders)):
        if not name.lower().endswith(('.png', '.webp')):
            continue
        if args.all_splash:
            if 'splash' not in name.lower():
                continue
        elif not pat.search(name):
            continue
        path = os.path.join(args.renders, name)
        try:
            sig = signature(path)
        except Exception as exc:
            failures.append('%s: unreadable (%s)' % (name, exc))
            continue
        best = min(frames, key=lambda f: distance(sig, f[2]))
        d = distance(sig, best[2])
        checked += 1
        if d > TOLERANCE:
            bad_renders += 1
            failures.append('%s: closest shipped frame is %s at distance %.1f, over the '
                            'tolerance of %.1f. This render is on another mark.'
                            % (name, best[0], d, TOLERANCE))

    # 3. no generator draws the mark itself
    gen_dir = args.generators
    if os.path.isdir(gen_dir):
        allowed = set(os.path.join(args.tree, IDENTITY_DIR, n) for n in IDENTITY_GLOB)
        for root, _dirs, files in os.walk(gen_dir):
            for name in files:
                if not name.endswith('.py') or name == 'check_identity.py':
                    continue
                p = os.path.join(root, name)
                try:
                    text = open(p, encoding='utf-8', errors='replace').read()
                except OSError:
                    continue
                low = text.lower()
                draws_mark = ('barb' in low and 'polyline' in low) or 'markgeom' in low
                if draws_mark:
                    failures.append('%s: draws the mark itself. Take the asset from %s, '
                                    'do not redraw it.' % (p, IDENTITY_DIR))
                for token in ('splash_en_', 'splash_ar_', 'assets/splash'):
                    if token in low and not any(a in text for a in allowed):
                        failures.append('%s: points at an identity image that is not the '
                                        'tree\'s asset.' % p)
                        break

    if failures:
        for f in failures:
            print('FAIL ' + f)
        die('%d of %d splash renders are not on the shipped mark, and %d generator '
            'problems were found.' % (bad_renders, checked, len(failures) - bad_renders))
    ok('%d splash renders, all on the shipped mark' % checked)


if __name__ == '__main__':
    main()
