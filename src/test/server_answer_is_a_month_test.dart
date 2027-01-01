// The head's decision of 30 December 2026 22:38, tested against a real answer.
//
//   1. a month with clean == true is accepted, even when the engine calls it
//      FEASIBLE rather than OPTIMAL;
//   2. a month with clean == false is kept as a draft and carries what it
//      broke, and approval is the head's;
//   3. proven is not a condition of acceptance;
//   4. the wait is capped at 300 seconds;
//   5. the only refusal is the engine's own.
//
// The clean answer below is not invented: it is the body the live engine
// returned on 1 January 2027 for the head's own January (job
// beb42c9e4752424fb06057f8806cc762, a two-minute budget): 129 posts filled,
// status FEASIBLE, clean true, and no `proven` field at all. The build that was
// serving refused it - which is the defect this test exists to keep closed.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  final config =
      DepartmentConfig.fromJson(_json('test/data/server_answer_config.json'));

  group('the head\'s decision of 30 December, on a real engine answer', () {
    test('a clean FEASIBLE month with no proven flag is a month, not a refusal',
        () {
      final body = _json('test/data/server_answer_feasible_clean.json');
      expect(body['status'], 'FEASIBLE',
          reason: 'the engine bounded by a budget answers FEASIBLE');
      expect(body.containsKey('proven'), isFalse,
          reason: 'the live answer carries no proven flag at all');
      expect(body['clean'], isTrue);

      final month = provenMonth(config, 2027, 1, body);

      expect(body['posts'], 129,
          reason: "the engine's own count of the posts it filled");
      expect(month.report.filled,
          (body['assignments'] as List).length,
          reason: 'every assignment the engine sent is in the month it '
              'returns - the app does not drop the ones it did not expect');
      expect(month.state, MonthState.draft,
          reason: 'a built month is a draft until the head approves it');
      expect(month.report.notes.map((n) => n.code), isNot(contains('draftBrokeRules')),
          reason: 'a clean month is not marked as one that broke rules');
    });

    test('a broken OPTIMAL month comes out as a draft carrying what it broke',
        () {
      final body = _json('test/data/server_answer_feasible_clean.json');
      // The same month, turned into the case the old gate would have accepted
      // silently: the engine says OPTIMAL, and the month is broken.
      body['status'] = 'OPTIMAL';
      body['clean'] = false;
      body['breaches'] = [for (var i = 0; i < 66; i++) 'breach $i'];
      body['uncoveredCount'] = 62;

      final month = provenMonth(config, 2027, 1, body);

      expect(month.state, MonthState.draft,
          reason: 'point 2: a month that broke rules is a draft, never a '
              'silent acceptance');
      expect(month.report.breaches.length, 66,
          reason: "the engine's own breach lines travel with the month");
      final note = month.report.notes
          .firstWhere((n) => n.code == 'draftBrokeRules');
      expect(note.params['breaches'], 66);
      expect(note.params['uncovered'], 62,
          reason: 'the uncovered count is the engine\'s number');
    });

    test('the wait is capped at 300 seconds', () {
      expect(RemoteEngine(Uri.parse('https://engine.resuspass.com')).timeout,
          const Duration(seconds: 300),
          reason: 'point 4: a head on a spinner waits five minutes, not ten');
    });

    test('an answer that carries no month at all is still refused', () {
      final body = _json('test/data/server_answer_feasible_clean.json');
      body.remove('assignments');
      body['status'] = 'FAILED';

      expect(
          () => provenMonth(config, 2027, 1, body),
          throwsA(isA<EngineRefused>()),
          reason: 'a stopped solve must not become a month with every post '
              'open and every open post looking like work');
    });
  });
}
