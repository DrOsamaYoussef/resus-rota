import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 67 items 4, 5 and 6.
///
/// Nothing in this file has been run: there is no Dart or Flutter toolchain in
/// the environment it was written in. CI runs `flutter test` and is the proof.
///
/// What it proves: an absence is paid for out of the surplus before anything is
/// distributed, whatever surplus is left is still placed, and the engine never
/// puts a doctor above his number - recorded by the month rather than left to
/// the candidate filter that prevents it.
/// What it does not prove: that the remainder goes to the rows the department
/// ranked first. That is the surplus order's own test and it is already there.
DepartmentConfig _threeDoctors() => DepartmentConfig(
      id: 'dept-67',
      name: 'Absence',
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 19 * 60, distributable: true),
      ],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 12),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 12),
        Doctor(id: 'd3', name: 'Dr Three', targetShifts: 12),
      ],
    );

/// December 2026: 23 weekdays of cover, so a capacity of 36 carries 13 posts of
/// surplus. The absence takes d1 out for the whole month, so his twelve shifts
/// are owed and twelve of the thirteen surplus posts go to paying for them.
MonthSchedule _month({bool absent = false}) => RosterEngine(
      _threeDoctors(),
      seed: 202612,
      absences: absent
          ? const [
              MonthAbsence(
                  doctorId: 'd1', from: '2026-12-01', reason: 'test absence')
            ]
          : const [],
    ).generate(2026, 12);

bool _hasNote(MonthSchedule schedule, String code) =>
    schedule.report.notes.any((n) => n.code == code);

void main() {
  group('rule 67 item 4 and 5: the surplus pays for the absence first', () {
    test('the absence reduces the surplus rather than the cover', () {
      final full = _month();
      final away = _month(absent: true);
      expect(full.report.surplus, greaterThan(0));
      expect(away.report.surplus, lessThan(full.report.surplus));
      expect(away.report.surplus, greaterThanOrEqualTo(0));
      // The cover is not what paid: the posts the department asked for are still
      // held, and the deficit shows up as surplus that was never carried.
      expect(away.report.filled, greaterThanOrEqualTo(away.report.baseRequirement));
    });

    test('whatever surplus remains is still placed', () {
      final away = _month(absent: true);
      expect(away.report.surplusPlaced, away.report.surplus);
      expect(away.report.surplusUnplaced, 0);
    });
  });

  group('rule 67 item 6: the engine does not place overtime', () {
    test('no doctor is above his number by the engine\'s doing', () {
      for (final schedule in [_month(), _month(absent: true)]) {
        for (final entry in schedule.report.perDoctor.entries) {
          expect(entry.value, lessThanOrEqualTo(
              schedule.report.targets[entry.key] ?? 0),
              reason: 'doctor ${entry.key} was placed above his number');
        }
        // With capacity covering the minimum, an above-number placement would
        // be a defect and would carry its own code. Its absence is the record.
        expect(_hasNote(schedule, 'overtimeWithoutShortfall'), isFalse);
        expect(_hasNote(schedule, 'overtimeLastResort'), isFalse);
      }
    });
  });
}
