// The four pictures of 31 December: the screen he was stuck on, and the three
// ways the wait now ends.
//
// At 06:58 he pressed generate and the engine's container was replaced under the
// job. The spinner never stopped and the generate button stayed greyed until he
// reloaded the page. These run the real app against a scripted engine (the
// store's test seam, null in production) and take a picture of each state.
//
// The pictures are goldens: `flutter test --update-goldens
// test/generate_stopped_screens_test.dart` writes them to test/ui_sweep/.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/config.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart' show GenerationStatus;
import 'package:resus_rota/src/engine/ledger.dart' show YearLedger;
import 'package:resus_rota/src/store/store.dart';

const Size phone = Size(390, 844);

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-stuck',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [5, 6],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
      ],
      rules: DeptRules(),
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 15),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 15),
      ],
    );

/// The app's own font, so the picture is one a person can read. Without it the
/// test framework draws every glyph as a block.
Future<void> loadAppFont() async {
  final loader = FontLoader('Tajawal');
  for (final path in [
    'assets/fonts/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal-Bold.ttf'
  ]) {
    final data = await rootBundle.load(path);
    loader.addFont(Future.value(ByteData.view(data.buffer)));
  }
  await loader.load();
  // The icon font too. Without it every icon is drawn as an empty box, which
  // is a fact about the test and not about the app: the first thing a reader
  // would see is a screen with no icons and he would not get as far as the
  // sentence. The SDK ships the font; the test reads it from disk.
  final icons = File(
      '/workspace/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await iconLoader.load();
  }
}

http.Response _accepted() => http.Response('{"jobId":"job-1"}', 202,
    headers: const {'content-type': 'application/json'});
http.Response _running() => http.Response('{"status":"running"}', 200,
    headers: const {'content-type': 'application/json'});
http.Response _gone() => http.Response('{"status":"unknown"}', 404,
    headers: const {'content-type': 'application/json'});
http.Response _failed() => http.Response('{"status":"failed"}', 200,
    headers: const {'content-type': 'application/json'});

/// One response for the solve, then `poll` for every poll after it.
class _ScriptedEngine extends http.BaseClient {
  http.Response Function() poll;
  int calls = 0;
  _ScriptedEngine(this.poll);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    final response = calls == 1 ? _accepted() : poll();
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

class _SilentEngine extends http.BaseClient {
  int calls = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    if (calls == 1) {
      final accepted = _accepted();
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(accepted.body)),
        accepted.statusCode,
        headers: accepted.headers,
        request: request,
      );
    }
    throw http.ClientException('the server stopped answering');
  }
}

/// The page's own engine, which builds nothing here: a widget test runs on one
/// thread with a faked clock, and the real generator spawns an isolate. It
/// answers the way a page engine that could not build the month answers, so the
/// screen reaches the end of the route instead of waiting on a thread that never
/// runs.
class _NoLocalMonth extends BackgroundGeneration {
  @override
  Future<MonthSchedule?> run(DepartmentConfig config, int year, int month,
          {int seed = 0,
          MonthSchedule? previousMonth,
          MonthSchedule? existing,
          DateTime? frozenUntil,
          YearLedger? ledger,
          int attempts = 600,
          void Function(int done, int total)? onProgress,
          void Function(GenerationStatus status)? onStatus}) async =>
      null;
}

Future<AppStore> _store(http.Client client, {Duration? silence}) async {
  // The app only asks the server when the build carries an ENGINE_URL, and a
  // test build carries none. Without this the four screens below were the
  // offline path wearing the server's name: the scripted client was never
  // called and "Building the month" never appeared.
  AppConfig.hasServerOverride = true;
  addTearDown(() => AppConfig.hasServerOverride = null);
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  store.engineClient = client;
  store.engineSilenceLimit = silence;
  store.generation = _NoLocalMonth();
  await store.load();
  await store.saveDepartment(_department());
  await store.setActiveDepartment('dept-stuck');
  return store;
}

/// Opens the month screen and presses the button, then pumps `rounds` polls.
Future<FilledButton?> _press(WidgetTester tester, AppStore store,
    {int rounds = 3}) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ResusRotaApp(store: store));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 2800));
  await tester.tap(find.text('Month').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final generate = find.text('Generate');
  final confirm = find.text('Keep all the defaults');
  await tester
      .tap(generate.evaluate().isNotEmpty ? generate.first : confirm.first);
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 800));
  }
  await tester.pump(const Duration(milliseconds: 400));
  final buttons = find.byType(FilledButton).evaluate().toList();
  if (buttons.isEmpty) return null;
  // The month screen's own button is the one on it; the bar's other filled
  // buttons belong to tabs that are not on screen.
  return buttons.first.widget as FilledButton;
}

void main() {
  testWidgets('the screen while the job is running: spinner, button greyed',
      (tester) async {
    await loadAppFont();
    final engine = _ScriptedEngine(_running);
    final store = await _store(engine);
    await _press(tester, store, rounds: 3);
    expect(find.text('Building the month'), findsWidgets,
        reason: 'while the month is building the screen says so');
    final generatingButton = tester
        .widgetList<FilledButton>(find.byType(FilledButton))
        .where((b) => b.onPressed == null);
    expect(generatingButton, isNotEmpty,
        reason: 'the button that started it cannot be pressed again');
    await expectLater(find.byType(ResusRotaApp),
        matchesGoldenFile('ui_sweep/generate-running-390.png'));
    // Let it end, so the test does not leave a poll timer behind: a timer still
    // pending when the tree is disposed is a failed test, and this one is about
    // the picture.
    engine.poll = _gone;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 800));
    }
  });

  testWidgets('the job is gone: the sentence, and the button is back',
      (tester) async {
    await loadAppFont();
    final store = await _store(_ScriptedEngine(_gone));
    final button = await _press(tester, store, rounds: 6);
    expect(button, isNotNull);
    expect(button!.onPressed, isNotNull,
        reason: 'a stopped generation gives the button back');
    await expectLater(find.byType(ResusRotaApp),
        matchesGoldenFile('ui_sweep/generate-lost-job-390.png'));
  });

  testWidgets('the server reports the job failed: its own sentence',
      (tester) async {
    await loadAppFont();
    final store = await _store(_ScriptedEngine(_failed));
    final button = await _press(tester, store, rounds: 6);
    expect(button!.onPressed, isNotNull);
    await expectLater(find.byType(ResusRotaApp),
        matchesGoldenFile('ui_sweep/generate-job-failed-390.png'));
  });

  testWidgets('the server goes silent: the wait ends on the bound',
      (tester) async {
    await loadAppFont();
    final store = await _store(_SilentEngine(), silence: Duration.zero);
    final button = await _press(tester, store, rounds: 6);
    expect(button!.onPressed, isNotNull);
    await expectLater(find.byType(ResusRotaApp),
        matchesGoldenFile('ui_sweep/generate-server-silent-390.png'));
  });
}
