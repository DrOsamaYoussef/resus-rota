import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/engine/repair.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Rule 58, on a month that was generated rather than repaired.
///
/// Read off the live build on 22 Dec: a month built offline showed every doctor
/// under his number and, for each one, "13 against a number of 18, and nothing
/// says why it could not be repaired". The reason existed - repair.dart has
/// computed it all along, with the codes rest, blocks, noFreeDay, numberHeld,
/// surplus - and the validator reads it, but generation never wrote it, so the
/// Check screen could only report the absence.
///
/// This is the department that shows it: eight doctors at 18 against a cover of
/// three posts a day, so the month cannot reach their numbers and every one of
/// them ends short.

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A', 'B', 'C'],
        2: ['A', 'B', 'C'],
        3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'],
        5: ['A', 'B', 'C'],
        6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      // AMENDED 28 December 2026: the three codes say they carry no surplus.
      // `distributable` now starts true for a new code (his product decision of
      // 28 December: «ينزل مفتوح افتراضي»), and with the surplus placed this
      // month reached 144 of 144 - every doctor on his number - so there was
      // nothing short to explain and the test measured an empty list. The
      // month this test was written for is the one that cannot reach the
      // numbers: 93 cover posts against 144, eight doctors short. Measured:
      // not distributable 93/144 placed, 8 of 8 under; distributable 144/144.
      shiftCodes: const [
        ShiftCode(
            code: 'A',
            label: 'Morning',
            startMin: 7 * 60,
            endMin: 15 * 60,
            distributable: false),
        ShiftCode(
            code: 'B',
            label: 'Evening',
            startMin: 15 * 60,
            endMin: 23 * 60,
            distributable: false),
        ShiftCode(
            code: 'C',
            label: 'Night',
            startMin: 23 * 60,
            endMin: 7 * 60,
            distributable: false),
      ],
      rules: const DeptRules(minRestHours: 11),
      doctors: const [
        Doctor(id: 'd1', name: 'Doctor 1', targetShifts: 18),
        Doctor(id: 'd2', name: 'Doctor 2', targetShifts: 18),
        Doctor(id: 'd3', name: 'Doctor 3', targetShifts: 18),
        Doctor(id: 'd4', name: 'Doctor 4', targetShifts: 18),
        Doctor(id: 'd5', name: 'Doctor 5', targetShifts: 18),
        Doctor(id: 'd6', name: 'Doctor 6', targetShifts: 18),
        Doctor(id: 'd7', name: 'Doctor 7', targetShifts: 18),
        Doctor(id: 'd8', name: 'Doctor 8', targetShifts: 18),
      ],
    );

const _reasons = {
  shortByRest,
  shortByBlocks,
  shortByNoDay,
  shortByNoSpare,
  shortBySurplus,
};

void main() {
  test('a generated month names every doctor off his number with a reason',
      () async {
    final config = _department();
    final month = await const LocalGreedyEngine().generate(config, 2026, 12);

    final shortNotes = month.report.notes.where((n) => n.code == 'repairShort');
    expect(shortNotes, isNotEmpty,
        reason: 'the generator must record why a doctor is short');

    for (final note in shortNotes) {
      final reason = '${note.params['reason'] ?? ''}';
      expect(reason, isNotEmpty);
      expect(_reasons, contains(reason),
          reason: 'the reason must be the repair\'s own word, not a new one');
      expect(note.params['doctor'], isNotEmpty);
      expect(note.params['got'], isNotNull);
      expect(note.params['target'], isNotNull);
    }

    // Every doctor the report counts short has a note, and no note is invented
    // for a doctor who is on his number.
    final shortDoctors = month.report.perDoctor.entries
        .where((e) => e.value != (month.report.targets[e.key] ?? 0))
        .map((e) => e.key)
        .toSet();
    final noted = shortNotes.map((n) => '${n.params['doctorId']}').toSet();
    expect(noted, shortDoctors);
  });

  test('rule 58 stops saying that nothing says why', () async {
    final config = _department();
    final month = await const LocalGreedyEngine().generate(config, 2026, 12);
    final report = Validator(config, terms: month.terms).run(month);
    final rule58 = report.rules.firstWhere((r) => r.rule == 58);

    final silent = rule58.breaches
        .where((b) => b.key == 'numberUnrepaired')
        .toList();
    expect(silent, isEmpty,
        reason: 'every short doctor now carries a reason, so the '
            '"nothing says why" line must not appear');
  });
}
