import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The build left the screen's thread; it must not leave the month behind.
///
/// BackgroundGeneration did not carry previousMonth at all, and RosterEngine
/// uses it: rule 16 reads the tail of the month before so rest and run limits
/// are checked across the edge. A background build without it returns a
/// different month than the store used to produce - a silent change to the
/// roster, dressed up as a fix for a frozen screen. These two compare the paths
/// month for month through their own JSON, so a difference shows as a diff.
///
/// One field is neutralised before the comparison and nothing else is: takenAt
/// is the wall clock when the month was generated (month_inputs.dart sets it
/// from DateTime.now()), so two builds seconds apart can never agree on it.
/// Comparing it made these tests fail on every run and measure nothing. Both
/// sides get one fixed value, every other path is compared in full, and every
/// path that still differs is printed before the test fails.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-bg',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
          Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        ],
      );

  /// The JSON as it crosses the isolate boundary, with the generation clock set
  /// to one fixed value. A JSON round trip, so both sides are compared as the
  /// same shape they are actually serialised to.
  Map<String, dynamic> neutral(Map<String, dynamic> json) {
    final copy = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
    final terms = copy['terms'];
    if (terms is Map<String, dynamic> && terms.containsKey('takenAt')) {
      terms['takenAt'] = '1970-01-01T00:00:00';
    }
    // The search's own clock is the second wall-clock the month now carries:
    // how long it took and how many attempts it spent. Both are properties of
    // the run, not of the month, and two runs of the same inputs cannot agree on
    // them - so they are neutralised the same way takenAt is, and for the same
    // reason. Every other path still has to match exactly.
    final report = copy['report'];
    if (report is Map<String, dynamic>) {
      if (report.containsKey('searchMs')) report['searchMs'] = 0;
      if (report.containsKey('searchAttempts')) report['searchAttempts'] = 0;
    }
    return copy;
  }

  /// Every path whose value differs, named in full - not a truncated value, not
  /// just the first key. An empty list is the proof that the only field that
  /// ever differed between the two paths was the clock.
  List<String> differingPaths(Object? a, Object? b, [String path = '']) {
    if (a is Map && b is Map) {
      final keys = <Object>{...a.keys, ...b.keys}.toList()
        ..sort((x, y) => x.toString().compareTo(y.toString()));
      final out = <String>[];
      for (final key in keys) {
        final sub = path.isEmpty ? '$key' : '$path.$key';
        if (!a.containsKey(key) || !b.containsKey(key)) {
          out.add(sub);
        } else {
          out.addAll(differingPaths(a[key], b[key], sub));
        }
      }
      return out;
    }
    if (a is List && b is List) {
      final out = <String>[];
      if (a.length != b.length) out.add('$path.length');
      final n = a.length < b.length ? a.length : b.length;
      for (var i = 0; i < n; i++) {
        out.addAll(differingPaths(a[i], b[i], '$path[$i]'));
      }
      return out;
    }
    return a == b ? const <String>[] : <String>[path];
  }

  /// Prints every differing path, then fails on any of them.
  void expectSameMonth(
    Map<String, dynamic> directJson,
    Map<String, dynamic> backgroundJson,
    String reason,
  ) {
    final paths = differingPaths(directJson, backgroundJson);
    for (final path in paths) {
      // ignore: avoid_print
      print('DIFF PATH $path');
    }
    expect(paths, isEmpty, reason: '$reason. Differing paths: $paths');
    expect(backgroundJson, equals(directJson), reason: reason);
  }

  test('the background build is the same month as the direct build', () async {
    final previous =
        RosterEngine(department(), seed: 202611).generate(2026, 11);
    final direct = RosterEngine(department(),
            seed: 202612, previousMonth: previous)
        .generate(2026, 12);

    final background = await BackgroundGeneration()
        .run(department(), 2026, 12, seed: 202612, previousMonth: previous);

    expect(background, isNotNull,
        reason: 'the background build answered with nothing');
    expectSameMonth(
      neutral(direct.toJson()),
      neutral(background!.toJson()),
      'the month changed when the build left the screen thread: '
      'previousMonth did not travel with it',
    );
  });

  test('with no month before, both paths still agree', () async {
    final direct =
        RosterEngine(department(), seed: 202612).generate(2026, 12);
    final background =
        await BackgroundGeneration().run(department(), 2026, 12, seed: 202612);

    expect(background, isNotNull);
    expectSameMonth(
      neutral(direct.toJson()),
      neutral(background!.toJson()),
      'the two paths disagree even with no month before',
    );
  });
}
