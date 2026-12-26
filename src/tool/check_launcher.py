#!/usr/bin/env python3
"""Check that the launcher activity the manifest names is a class that exists.

Why this exists: on 21 December 2026 an APK went to the owner's phone and crashed
on launch. The manifest named `.MainActivity`, which resolves against the Gradle
namespace to `com.resusrota.app.MainActivity`, while the only Kotlin source in the
tree declared `package com.example.resus_rota`. Nothing referenced the real class,
release shrinking dropped it, and the APK installed and then died with
ClassNotFoundException. Every check the gate had was green: the suite is widget
tests that never start an Android activity, and a package that disagrees with its
namespace compiles perfectly.

Two modes, because the fault can be caught at two different moments:

  --tree <dir>   before the build: the Kotlin package line against the namespace,
                 and the manifest activity against the source packages. Cheap, and
                 it fails before a runner spends ten minutes.
  --apk <file>   after the build: the launcher class against the dex. This is the
                 one that would have caught the shipped APK, because it reads the
                 artefact rather than the intention.

Exit 0 when the launcher resolves, 1 with a plain sentence when it does not, 2 on
a usage or parse error (so a broken check is never mistaken for a passing one).
"""

import argparse
import os
import re
import struct
import sys
import zipfile
from xml.sax.saxutils import escape


def die(msg, code=1):
    print("LAUNCHER CHECK FAILED: " + msg)
    sys.exit(code)


def ok(msg):
    print("launcher check: " + msg)


# ---------------------------------------------------------------- tree mode

def gradle_namespace(path):
    try:
        text = open(path, encoding="utf-8").read()
    except OSError as e:
        die("cannot read %s: %s" % (path, e), 2)
    ns = re.search(r'\bnamespace\s*=\s*"([^"]+)"', text)
    app_id = re.search(r'\bapplicationId\s*=\s*"([^"]+)"', text)
    if not ns:
        die("%s has no namespace = \"...\"; the manifest's relative activity names "
            "cannot be resolved without it" % path, 2)
    return ns.group(1), (app_id.group(1) if app_id else None)


def manifest_launcher(path):
    """The activity name carrying MAIN + LAUNCHER, as written in the manifest."""
    try:
        text = open(path, encoding="utf-8").read()
    except OSError as e:
        die("cannot read %s: %s" % (path, e), 2)
    activities = re.findall(r"<activity\b(.*?)</activity>", text, re.S)
    if not activities:
        die("%s declares no <activity> at all" % path, 2)
    for block in activities:
        if "android.intent.action.MAIN" in block and "android.intent.category.LAUNCHER" in block:
            m = re.search(r'android:name\s*=\s*"([^"]+)"', block)
            if not m:
                die("the launcher <activity> in %s has no android:name" % path, 2)
            return m.group(1)
    die("%s has no activity with MAIN + LAUNCHER, so nothing can launch the app" % path, 2)


def source_packages(root):
    """{package: set(class names)} for every Kotlin and Java file in the app module."""
    found = {}
    base = os.path.join(root, "android", "app", "src", "main")
    for dirpath, _dirnames, filenames in os.walk(base):
        for name in filenames:
            if not name.endswith((".kt", ".java")):
                continue
            path = os.path.join(dirpath, name)
            try:
                text = open(path, encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            pkg = re.search(r"^\s*package\s+([\w.]+)", text, re.M)
            cls = re.search(r"^\s*(?:public\s+|internal\s+|abstract\s+|final\s+|open\s+)*class\s+(\w+)", text, re.M)
            if not pkg or not cls:
                continue
            found.setdefault(pkg.group(1), set()).add(cls.group(1))
    return found


def tree_mode(root):
    gradle = os.path.join(root, "android", "app", "build.gradle.kts")
    if not os.path.exists(gradle):
        gradle = os.path.join(root, "android", "app", "build.gradle")
    namespace, app_id = gradle_namespace(gradle)
    manifest = os.path.join(root, "android", "app", "src", "main", "AndroidManifest.xml")
    raw = manifest_launcher(manifest)
    fq = raw if not raw.startswith(".") else namespace + raw
    pkg, _, cls = fq.rpartition(".")
    if not pkg:
        die("the manifest names the launcher %r, which is not a fully qualified class "
            "and has no leading dot to resolve against the namespace %s" % (raw, namespace), 1)
    if app_id and pkg != app_id:
        print("note: launcher package %s differs from applicationId %s - legal, but say why" % (pkg, app_id))
    pkgs = source_packages(root)
    have = pkgs.get(pkg, set())
    if cls in have:
        ok("tree: %s is declared in package %s (namespace %s)" % (fq, pkg, namespace))
        return 0
    near = sorted("%s.%s" % (p, c) for p, cs in pkgs.items() for c in cs if c == cls)
    hint = (" The class %s exists, in package %s - the manifest and the namespace are "
            "pointing at a package the source does not use." % (near[0], near[0].rpartition('.')[0])) if near else ""
    die("the manifest's launcher activity resolves to %s, and no source file in "
        "android/app/src/main declares that class.%s" % (fq, hint))


# ---------------------------------------------------------------- apk mode

def axml_elements(data):
    """Yield (tag, {attribute: value}) from a binary AndroidManifest.xml."""
    if len(data) < 8:
        die("AndroidManifest.xml inside the APK is too short to be a manifest", 2)
    strings = []
    off = 8
    while off + 8 <= len(data):
        ctype = struct.unpack_from("<H", data, off)[0]
        header = struct.unpack_from("<H", data, off + 2)[0]
        size = struct.unpack_from("<I", data, off + 4)[0]
        if size == 0:
            break
        if ctype == 0x0001:  # string pool
            count = struct.unpack_from("<I", data, off + 8)[0]
            flags = struct.unpack_from("<I", data, off + 16)[0]
            start = struct.unpack_from("<I", data, off + 20)[0]
            utf8 = bool(flags & (1 << 8))
            offsets = [struct.unpack_from("<I", data, off + 28 + 4 * i)[0] for i in range(count)]
            base = off + start
            for o in offsets:
                p = base + o
                if utf8:
                    n = data[p]
                    p += 1
                    if n & 0x80:
                        p += 1
                    n2 = data[p]
                    p += 1
                    if n2 & 0x80:
                        p += 1
                    strings.append(data[p:p + n2].decode("utf-8", "replace"))
                else:
                    n = struct.unpack_from("<H", data, p)[0]
                    p += 2
                    strings.append(data[p:p + n * 2].decode("utf-16-le", "replace"))
        elif ctype == 0x0102:  # start element
            ext = off + header
            name_i = struct.unpack_from("<I", data, ext + 4)[0]
            attr_start = struct.unpack_from("<H", data, ext + 8)[0]
            attr_size = struct.unpack_from("<H", data, ext + 10)[0]
            attr_count = struct.unpack_from("<H", data, ext + 12)[0]
            tag = strings[name_i] if name_i < len(strings) else "?"
            attrs = {}
            for i in range(attr_count):
                a = ext + attr_start + i * attr_size
                key_i = struct.unpack_from("<I", data, a + 4)[0]
                raw_i = struct.unpack_from("<I", data, a + 8)[0]
                value = struct.unpack_from("<I", data, a + 16)[0]
                key = strings[key_i] if key_i < len(strings) else "?"
                attrs[key] = strings[raw_i] if raw_i != 0xFFFFFFFF and raw_i < len(strings) else value
            yield tag, attrs
        off += size


def dex_class_names(data):
    if data[:4] != b"dex\n":
        die("classes.dex does not start with the dex magic", 2)
    string_ids_off = struct.unpack_from("<II", data, 56)[1]
    type_ids_off = struct.unpack_from("<II", data, 64)[1]
    class_defs_size, class_defs_off = struct.unpack_from("<II", data, 96)

    def string_at(i):
        off = struct.unpack_from("<I", data, string_ids_off + 4 * i)[0]
        p = off
        shift = 0
        while True:
            b = data[p]
            p += 1
            if not (b & 0x80):
                break
            shift += 7
        end = data.index(b"\x00", p)
        return data[p:end].decode("utf-8", "replace")

    def type_at(i):
        return string_at(struct.unpack_from("<I", data, type_ids_off + 4 * i)[0])

    return [type_at(struct.unpack_from("<I", data, class_defs_off + 32 * i)[0]) for i in range(class_defs_size)]


def apk_mode(path):
    if not os.path.exists(path):
        die("%s does not exist" % path, 2)
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        if "AndroidManifest.xml" not in names:
            die("%s carries no AndroidManifest.xml" % path, 2)
        elements = list(axml_elements(z.read("AndroidManifest.xml")))
        package = None
        activities = []
        current = None
        for tag, attrs in elements:
            if tag == "manifest":
                package = attrs.get("package")
            elif tag == "activity":
                current = {"name": attrs.get("name"), "main": False, "launcher": False}
                activities.append(current)
            elif tag == "action" and current is not None:
                if attrs.get("name") == "android.intent.action.MAIN":
                    current["main"] = True
            elif tag == "category" and current is not None:
                if attrs.get("name") == "android.intent.category.LAUNCHER":
                    current["launcher"] = True
        if not package:
            die("the manifest in %s names no package" % path, 2)
        launcher = None
        for a in activities:
            if a["main"] and a["launcher"]:
                launcher = a["name"]
                break
        if not launcher:
            die("the manifest in %s declares no MAIN+LAUNCHER activity, so the APK cannot "
                "be started at all" % path, 2)
        fq = launcher if not launcher.startswith(".") else package + launcher
        if "." not in fq:
            fq = package + "." + fq
        dexes = [n for n in names if re.match(r"classes\d*\.dex$", n)]
        if not dexes:
            die("%s carries no classes.dex" % path, 2)
        classes = set()
        for d in dexes:
            classes.update(dex_class_names(z.read(d)))
    want = "L" + fq.replace(".", "/") + ";"
    if want in classes:
        ok("apk: launcher %s is present in the dex (%d classes read from %s)"
           % (fq, len(classes), ", ".join(sorted(dexes))))
        return 0
    same_pkg = sorted(c for c in classes if c.startswith("L" + package.replace(".", "/") + "/"))
    hint = ""
    if not same_pkg:
        hint = (" The dex carries no class at all in the app package %s, which is what a "
                "release shrink does to a class nothing references." % package)
    elif len(same_pkg) <= 6:
        hint = " The app package in the dex carries only: %s." % ", ".join(same_pkg)
    die("the manifest in %s launches %s, and that class is not in the dex (%d classes "
        "across %s). Android throws ClassNotFoundException at start: the APK installs "
        "and cannot run.%s" % (path, fq, len(classes), ", ".join(sorted(dexes)), hint))


def main():
    ap = argparse.ArgumentParser(description="Check that the launcher activity exists.")
    ap.add_argument("--tree", help="root of the Flutter tree (pre-build check)")
    ap.add_argument("--apk", help="path to a built APK (post-build check)")
    args = ap.parse_args()
    if bool(args.tree) == bool(args.apk):
        print("usage: check_launcher.py --tree <dir> | --apk <file>", file=sys.stderr)
        return 2
    if args.tree:
        return tree_mode(args.tree)
    return apk_mode(args.apk)


if __name__ == "__main__":
    sys.exit(main())
