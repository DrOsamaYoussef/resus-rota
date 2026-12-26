import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Writes the sheet where the department can reach it and returns the path.
Future<String?> deliverSheet(String filename, String contents,
    {bool print = true}) async {
  final dir = await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/exports');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  final file = File('${folder.path}/$filename');
  await file.writeAsString(contents);
  return file.path;
}

/// Writes a backup where the department can reach it and returns the path.
Future<String?> deliverBackup(String filename, String contents) async {
  final dir = await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/backups');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  final file = File('${folder.path}/$filename');
  await file.writeAsString(contents);
  return file.path;
}

/// Writes a workbook the app built, where the department can reach it. Bytes,
/// not text: an .xlsx is a zip and would be damaged by a string round trip.
Future<String?> deliverWorkbook(String filename, Uint8List bytes) async {
  final dir = await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/exports');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  final file = File('${folder.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
