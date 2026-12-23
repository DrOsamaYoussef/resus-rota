// Rule 24: a doctor's restrictions are a record of that doctor. Which codes he
// works and which weekdays he works are properties of his row, not rules of the
// department.
//
// The assertion that fails if they became department-wide: two doctors in the
// same department with opposite restrictions, and each month read for both. One
// works days only, the other nights only and never at a weekend. If the
// restriction had leaked into the department, both doctors would be held to the
// same one and one of the two assertions below would fail.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-restrictions',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['D', 'N'],
        2: ['D', 'N'],
        3: ['D', 'N'],
        4: ['D', 'N'],
        5: ['D', 'N'],
        6: ['D', 'N'],
        7: ['D', 'N'],
      },
      shiftCodes: [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day'),
        ShiftCode(
            code: 'N',
            label: 'Night',
            startMin: 20 * 60,
            endMin: 8 * 60,
            night: true),
      ],
      doctors: [
        // Days only, weekends included.
        Doctor(
            id: 'doc-days',
            name: 'Dr One',
            targetShifts: 20,
            allowedCodes: ['D']),
        // Nights only, and never at a weekend.
        Doctor(
            id: 'doc-nights',
            name: 'Dr Two',
            targetShifts: 8,
            allowedCodes: ['N'],
            worksWeekends: false),
      ],
    );

/// Every (date, code) a doctor holds.
List<MapEntry<String, String>> _hisShifts(MonthSchedule s, String doctorId) => [
      for (final entry in s.days.entries)
        for (final slot in entry.value)
          if (slot.doctorId == doctorId) MapEntry(entry.key, slot.code),
    ];

void main() {
  test('a doctor works the codes his own row allows, and no others', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    final days = _hisShifts(schedule, 'doc-days');
    final nights = _hisShifts(schedule, 'doc-nights');

    expect(days, isNotEmpty, reason: 'he is working this month');
    expect(nights, isNotEmpty, reason: 'and so is the other doctor');

    expect(days.every((s) => s.value == 'D'), isTrue,
        reason: 'Dr One is allowed days only, so a night on his row is the '
            'restriction being ignored');
    expect(nights.every((s) => s.value == 'N'), isTrue,
        reason: 'Dr Two is allowed nights only, and the same department still '
            'lets the other doctor work days - which is the rule: the '
            'restriction is his row, not the department');
  });

  test('a doctor who does not work weekends is never placed at one', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    for (final shift in _hisShifts(schedule, 'doc-nights')) {
      final date = DateTime.parse(shift.key);
      expect(const [6, 7].contains(date.weekday), isFalse,
          reason: '${shift.key} is a weekend day and his row says he does not '
              'work weekends');
    }
  });

  test('the other doctor in the same department is not held to it', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    final weekendDays = _hisShifts(schedule, 'doc-days')
        .where((s) => const [6, 7].contains(DateTime.parse(s.key).weekday));
    expect(weekendDays, isNotEmpty,
        reason: 'Dr One works weekends: if he did not, the restriction would '
            'have leaked from Dr Two\'s row into the department');
  });
}
