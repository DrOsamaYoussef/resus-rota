import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The search runs its whole budget and the month is chosen from the pool.
///
/// This replaces `test/search_pool_test.dart`, which asserted rule 51's count on
/// a month that fills. The engine writes that note only when the month is
/// declared short, so on a full month the count is absent and the assertion was
/// reading a note that is never written - `Expected: <7>, Actual: <0>`. The
/// fixture here is short on purpose, which is the only month where the count
/// exists to be asserted.
///
/// Nothing in this file has been run: there is no Dart or Flutter toolchain in
/// the environment it was written in. CI runs `flutter test` and is the proof.
///
/// What it proves: the retry loop has no early exit, so every arrangement in
/// the schedule is tried, and a longer search is never worse than a short one
/// on the doctors' numbers or on the cover. What it does not prove: that the
/// chosen month is the best of all possible months - only that it is the best
/// of the ones tried, which is what a bounded search can claim.
///
/// The fixture is a month the numbers cannot fill, on purpose. Rule 51's count
/// is written only when the month is declared short ("how many arrangements
/// were tried before it was declared short"), so a full month carries no such
/// note and an assertion on it there would be asserting a note the engine does
/// not write - which is what a full-month fixture got wrong the first time.
/// Twenty-three weekdays of cover against a capacity of ten: the month is
/// short however it is arranged, which is what makes rule 51's count appear.
DepartmentConfig _shortMonth() => DepartmentConfig(
      id: 'dept-pool',
      name: 'Pool',
      hospital: 'Test',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
      ],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 5),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 5),
      ],
    );

int _arrangementsTried(MonthSchedule schedule) {
  for (final note in schedule.report.notes) {
    if (note.code == 'arrangementsTried') return note.params['value'] as int;
  }
  return 0;
}

/// |worked - number| for every doctor, which is the deviation stage 1 and
/// stage 2 are measured on.
List<int> _deviations(MonthSchedule schedule) => [
      for (final entry in schedule.report.perDoctor.entries)
        (entry.value - (schedule.report.targets[entry.key] ?? 0)).abs(),
    ];

int _largest(List<int> values) =>
    values.isEmpty ? 0 : values.reduce((a, b) => a > b ? a : b);

int _sum(List<int> values) => values.fold(0, (a, b) => a + b);

void main() {
  group('the search runs its whole schedule', () {
    test('a full budget tries every arrangement, not the first clean one', () {
      final schedule =
          RosterEngine(_shortMonth(), seed: 202612, attempts: 600)
              .generate(2026, 12);
      // The schedule the loop walks: three plain orders, then the biased pairs
      // `1/1`, `2/1`, `1/2`, `2/2` - seven distinct arrangements in total at a
      // budget of 600. A month kept after one or two was kept before the
      // schedule had run.
      expect(_arrangementsTried(schedule), 7);
    });

    test('a one-attempt budget reports the one arrangement it ran', () {
      final schedule =
          RosterEngine(_shortMonth(), seed: 202612, attempts: 1)
              .generate(2026, 12);
      expect(_arrangementsTried(schedule), 1);
    });
  });

  group('searching longer cannot make the month worse', () {
    test('the doctors\' numbers are no worse on a full budget', () {
      final one = RosterEngine(_shortMonth(), seed: 202612, attempts: 1)
          .generate(2026, 12);
      final many = RosterEngine(_shortMonth(), seed: 202612, attempts: 600)
          .generate(2026, 12);
      // Same seed, same first attempt: the two months differ only in how many
      // attempts were allowed. Stage 1 is the largest deviation, stage 2 the
      // sum, and the pool keeps the best of each, so neither can go up.
      expect(_largest(_deviations(many)),
          lessThanOrEqualTo(_largest(_deviations(one))));
      expect(_sum(_deviations(many)), lessThanOrEqualTo(_sum(_deviations(one))));
    });

    test('the cover is no worse on a full budget', () {
      final one = RosterEngine(_shortMonth(), seed: 202612, attempts: 1)
          .generate(2026, 12);
      final many = RosterEngine(_shortMonth(), seed: 202612, attempts: 600)
          .generate(2026, 12);
      expect(many.report.filled, greaterThanOrEqualTo(one.report.filled));
      expect(many.report.breaches.length,
          lessThanOrEqualTo(one.report.breaches.length));
    });
  });
}
