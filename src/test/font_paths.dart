// v1038 (2 Jan 2027): THE FONT PATH WAS WRITTEN BY HAND, AND A MISSING FONT WAS SKIPPED IN SILENCE.
// Eight test files listed '/workspace/sdk/flutter/...' and '/workspace/toolchain/flutter/...' and did `continue` when the
// directory was not there. On a box where the SDK lives anywhere else the loader quietly did nothing, the screen was drawn in
// a fallback font, and the golden failed with a 25% pixel difference that looked like a layout defect. Measured 2 Jan 09:31:
// neither path exists on this box; the fonts are at /workspace/flutter-new/bin/cache/artifacts/material_fonts.
// The directory is now derived from the running Dart executable, and a missing font throws instead of skipping: a test that
// lies in silence is worse than a test that fails.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show FontLoader;

/// The Flutter SDK's material_fonts directory, derived from the dart executable running the test.
/// Throws when it cannot be found, or when one of [required] is not in it.
String materialFontsDir({List<String> required = const ['Roboto-Regular.ttf', 'MaterialIcons-Regular.otf']}) {
  /* v1038 (2 Jan 09:36): THE EXECUTABLE IS NOT ALWAYS THE DART BINARY. Under `flutter test` it is the engine's tester
     (…/bin/cache/artifacts/engine/…), so counting parents from it produced …/cache/artifacts/artifacts/material_fonts.
     Walk up from the executable and take the first ancestor that actually holds artifacts/material_fonts. */
  var d = Directory(File(Platform.resolvedExecutable).absolute.path).parent;
  String? dir;
  for (var i = 0; i < 8; i++) {
    final candidate = '${d.path}/artifacts/material_fonts';
    if (Directory(candidate).existsSync()) { dir = candidate; break; }
    if (d.parent.path == d.path) break;
    d = d.parent;
  }
  if (dir == null) {
    throw StateError('material_fonts not found above ${Platform.resolvedExecutable}: a golden rendered without the real '
        'fonts is not evidence.');
  }
  for (final f in required) {
    if (!File('$dir/$f').existsSync()) {
      throw StateError('font $f is missing from $dir: the test would draw a fallback face and the golden would be a lie.');
    }
  }
  return dir;
}

/// Loads the golden fonts and throws when any face is missing. One loader for every golden test: the count of files that
/// actually loaded is what decides, not the existence of an object, and the error names the missing file and the directory
/// the path was derived from.
Future<void> loadGoldenFonts({String assetRoot = '.'}) async {
  final dir = materialFontsDir(required: const ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'MaterialIcons-Regular.otf']);
  var roboto = 0;
  final rl = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    final p = '$dir/$f';
    if (!File(p).existsSync()) throw StateError('golden font missing: $f in $dir');
    rl.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    roboto++;
  }
  await rl.load();
  var tajawal = 0;
  final tl = FontLoader('Tajawal');
  for (final f in ['Tajawal-Regular.ttf', 'Tajawal-Bold.ttf']) {
    final p = '$assetRoot/assets/fonts/$f';
    if (!File(p).existsSync()) throw StateError('golden font missing: $f at $p');
    tl.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    tajawal++;
  }
  await tl.load();
  final icons = '$dir/MaterialIcons-Regular.otf';
  if (!File(icons).existsSync()) throw StateError('golden font missing: MaterialIcons-Regular.otf in $dir');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(File(icons).readAsBytesSync().buffer)))).load();
  if (roboto < 3 || tajawal < 2) {
    throw StateError('golden fonts missing: roboto $roboto/3, tajawal $tajawal/2 - the picture would be drawn in the fallback font');
  }
}
