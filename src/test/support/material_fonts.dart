import 'dart:io';

/// Where Flutter keeps the fonts it ships.
///
/// The path is not the same on every machine: CI puts the SDK under the
/// runner's tool cache, a developer's checkout is wherever they put it. A test
/// that hardcodes one machine's path passes on that machine and fails with a
/// PathNotFoundException everywhere else, which is what four capture tests did.
///
/// The directory is found, not assumed: FLUTTER_ROOT when the tool sets it, the
/// SDK the running test belongs to, and the path a previous version hardcoded,
/// in that order. If none of them exists the test fails by name with the list
/// it tried, rather than with a bare file error.
String materialFontsDir() {
  final candidates = <String>[];
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) {
    candidates.add('$root/bin/cache/artifacts/material_fonts');
  }
  // The test runs on a dart that lives inside the SDK:
  // <flutter>/bin/cache/dart-sdk/bin/dart, so walking up finds <flutter>.
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 5; i++) {
    candidates.add('${dir.path}/bin/cache/artifacts/material_fonts');
    if (dir.path == dir.parent.path) break;
    dir = dir.parent;
  }
  candidates.add('/workspace/flutter/bin/cache/artifacts/material_fonts');
  for (final c in candidates) {
    if (Directory(c).existsSync()) return c;
  }
  throw StateError(
      'the material fonts were not found. Tried: ${candidates.join(", ")}');
}
