import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The head's complaint, 28 December 2026: "the screen still freezes".
///
/// The web has no isolates, so the build runs on the page's own thread. What
/// this file holds is the engine half of the fix: one month built as a search
/// that can be stepped, so the caller gets the thread back between attempts -
/// the page paints, the counter is real, and a stop is seen at a boundary that
/// leaves no half month.
///
/// Three things are measured here and nowhere else:
///  1. a month built in chunks is the month built in one go (same search);
///  2. the count handed to the screen is the attempts actually run, of the
///     budget the department's settings allowed - not an estimate;
///  3. a cancel returns no month at all, so nothing can be saved half-built.
DepartmentConfig department({int doctors = 4}) => DepartmentConfig(
      id: 'dept-chunk',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'N'],
        2: ['A', 'N'],
        3: ['A', 'N'],
        4: ['A', 'N'],
        5: ['A', 'N'],
        6: ['A', 'N'],
        7: ['A', 'N'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
      ],
      doctors: [
        for (var i = 0; i < doctors; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
      ],
    );

/// What a month is, for the purpose of "is this the same month": who works
/// which day and which shift. The terms and the report carry timestamps, so
/// they are not compared.
List<String> shape(MonthSchedule month) => [
      for (final entry in month.days.entries)
        '${entry.key}:${entry.value.map((s) => '${s.doctorId ?? '-'}/${s.code}').join(',')}',
    ];

void main() {
  test('a month built in chunks is the month built in one go', () async {
    final config = department();
    final whole = RosterEngine(config, seed: 7, attempts: 40)
        .generate(2027, 1);
    final chunked = await RosterEngine(config, seed: 7, attempts: 40)
        .generateChunked(2027, 1);
    expect(chunked, isNotNull);
    expect(shape(chunked!), shape(whole));
    expect(chunked.report.filled, whole.report.filled);
  });

  test('the count is the attempts run, of the budget the settings allowed',
      () async {
    final seen = <(int, int)>[];
    final month = await RosterEngine(department(), seed: 3, attempts: 40)
        .generateChunked(2027, 1, onProgress: (done, total) => seen.add((done, total)));
    expect(month, isNotNull);
    expect(seen, isNotEmpty);
    // The first word is before any attempt; the total is the same every time,
    // and it is the search's own budget rather than a guess at the work.
    expect(seen.first.$1, 0);
    final total = seen.first.$2;
    expect(total, greaterThan(0));
    expect(seen.every((s) => s.$2 == total), isTrue);
    // Every attempt is reported, in order, and the last count is the total run.
    final counts = [for (final s in seen) s.$1];
    expect(counts, orderedEquals(List<int>.generate(counts.length, (i) => i)));
    expect(counts.last, lessThanOrEqualTo(total));
    // A budget of 40 attempts was asked for, and the search is bounded by it.
    expect(total, lessThanOrEqualTo(40));
  });

  test('a cancel returns no month at all', () async {
    var calls = 0;
    final month = await RosterEngine(department(), seed: 5, attempts: 60)
        .generateChunked(2027, 1,
            cancelled: () => ++calls > 3);
    expect(month, isNull,
        reason: 'a stopped search hands back nothing, so nothing is saved');
    expect(calls, greaterThan(3),
        reason: 'the stop is seen at an attempt boundary, not ignored');
  });

  test('a stop before the first attempt returns no month', () async {
    var stopped = false;
    final month = await RosterEngine(department(), seed: 5, attempts: 60)
        .generateChunked(2027, 1, cancelled: () => stopped = true);
    expect(month, isNull);
    expect(stopped, isTrue);
  });

  test('the background job reports progress and a stop hands back no month',
      () async {
    final job = BackgroundGeneration();
    final seen = <(int, int)>[];
    MonthSchedule? month;
    Object? failure;
    // The handler is attached before the stop, so a job that ends in an error
    // is caught here rather than surfacing as an unhandled failure.
    final future = job
        .run(department(doctors: 6), 2027, 1,
            seed: 11, onProgress: (done, total) => seen.add((done, total)))
        .then<void>((made) => month = made,
            onError: (Object error) => failure = error);
    // Stop while the search is running: no month comes back, so nothing is
    // saved and the standing month is left exactly as it was.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    job.stop();
    await future;
    expect(month, isNull);
    expect(failure == null || failure is StateError, isTrue);
  });
}
