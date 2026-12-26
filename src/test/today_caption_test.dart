import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// The Today screen's month caption follows the record, not the device.
///
/// It used to be one fixed sentence about the department setup being built
/// offline, and it stayed on screen after a real server build had replaced the
/// month: the record said ortools/cpsat and the line above it said offline. These
/// tests hold the three states apart - no month, a provisional month, a month the
/// server built - and they read the words out of the app's own map, so a caption
/// that drifts from the record fails here.
///
/// A month as the record holds it, with nothing in it but the two facts the
/// caption reads.
MonthSchedule _month({required bool provisional, required String solver}) =>
    MonthSchedule(
      year: 2026,
      month: 12,
      days: const {},
      report: const GenerationReport(required: 0, filled: 0),
      provisional: provisional,
      solverVersion: solver,
    );

void main() {
  // An empty map is enough for English: L10n.t falls back to the English map, so
  // these are the real sentences a doctor reads, not keys. It is NOT enough for
  // Arabic: the same fallback answers in English, so an Arabic instance built
  // with `{}` makes a test named for Arabic assert English sentences. The Arabic
  // tests below load the shipped map through the delegate instead.
  const en = L10n(Locale('en'), <String, String>{});

  test('with no month the caption names the state, not the setup', () {
    // This assertion used to pin the setup hint, "The month is built from the
    // department setup, offline." - a sentence that never shipped on this line.
    // The screen says "This month has not been built yet.", which is a state; the
    // hint is an instruction and it lives beside the button that builds a month.
    // The test was wrong, so the test moves.
    expect(buildCaption(en, null), 'This month has not been built yet.');
  });

  test('a month the server built names the engine, and never says offline', () {
    final server = _month(provisional: false, solver: 'ortools-9.15.6755/cpsat-1');
    final caption = buildCaption(en, server);

    expect(caption, contains('ortools-9.15.6755/cpsat-1'),
        reason: 'the caption names the engine the record names');
    expect(caption, isNot(contains('offline')),
        reason: 'a month built on the server is not built offline');
    expect(caption, isNot(contains('{engine}')),
        reason: 'the placeholder is filled, not printed');
  });

  test('a provisional month says it was built here, by the fallback', () {
    final fallback = _month(provisional: true, solver: 'local-greedy-1');
    final caption = buildCaption(en, fallback);

    expect(caption, contains('offline'));
    expect(caption, isNot(contains('local-greedy-1')),
        reason: 'the fallback caption does not dress itself up as an engine');
  });

  test('the Arabic caption exists for both states', () async {
    // The shipped map, loaded the way the app loads it. An instance built with
    // an empty map answers in English through the fallback, and an earlier
    // version of this test did exactly that: it was named for Arabic, it read
    // English, and one of its assertions could not fail because the English
    // sentence never contains the word "generateHint".
    final arabic = await L10nDelegate().load(const Locale('ar'));
    final server = _month(provisional: false, solver: 'ortools-9.15.6755/cpsat-1');
    final fallback = _month(provisional: true, solver: 'local-greedy-1');

    expect(arabic.locale.languageCode, 'ar');
    expect(arabic.t('todayNoMonth'), isNot('todayNoMonth'),
        reason: 'the key is in the Arabic map, so t() does not fall through to '
            'the key itself');

    expect(buildCaption(arabic, server), contains('ortools-9.15.6755/cpsat-1'));
    expect(buildCaption(arabic, server), isNot(contains('offline')),
        reason: 'the Arabic sentence for a server month does not say offline');

    expect(buildCaption(arabic, fallback), isNot(contains('{engine}')));
    expect(buildCaption(arabic, fallback), isNot(''));

    final none = buildCaption(arabic, null);
    expect(none.trim(), isNotEmpty,
        reason: 'the no-month caption is a sentence, not an empty line');
    expect(none, isNot('This month has not been built yet.'),
        reason: 'the no-month sentence is translated, not borrowed from the '
            'English map');
  });
}
