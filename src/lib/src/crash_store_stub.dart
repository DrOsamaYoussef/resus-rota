/// The web build has no documents directory and no files. The crash text is
/// still shown on screen; there is simply nowhere on a browser tab to keep it.
Future<void> writeCrash(String text) async {}

Future<String> crashLogPath() async => '';

Future<String?> readCrash() async => null;
