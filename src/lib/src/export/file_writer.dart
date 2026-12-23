import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Puts an export file where the department can reach it. Kept apart from the
/// exporter itself so the sheet can be built, measured and tested without a
/// device or a plugin.
class ExportFileWriter {
  static Future<String> write(String filename, String contents) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/exports');
    if (!folder.existsSync()) folder.createSync(recursive: true);
    final file = File('${folder.path}/$filename');
    await file.writeAsString(contents);
    return file.path;
  }
}
