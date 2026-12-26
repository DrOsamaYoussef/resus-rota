import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where the last crash is kept, on the device, next to the app's own data.
///
/// A crash that leaves no trace is the reason a first-run fault took a night of
/// readings to chase. The file is appended to, never overwritten, so a second
/// crash does not erase the first.
const String crashFileName = 'crash.log';

Future<String?> _path() async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$crashFileName';
  } catch (_) {
    return null;
  }
}

Future<void> writeCrash(String text) async {
  try {
    final path = await _path();
    if (path == null) return;
    await File(path).writeAsString(
      '--- ${DateTime.now().toIso8601String()} ---\n$text\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {
    // A crash handler that throws is worse than no crash handler.
  }
}

Future<String> crashLogPath() async => (await _path()) ?? '';

Future<String?> readCrash() async {
  try {
    final path = await _path();
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}
