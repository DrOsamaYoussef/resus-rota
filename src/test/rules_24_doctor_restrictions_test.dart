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

// Rule 24, the half that was missing until 28 December 2026: "Which codes he
// works and which weekdays he works are properties of his row." The codes were
// the row's from the start; the days were a single boolean against the
// department's weekend, so a doctor who works Sundays, Tuesdays and Thursdays
// had nowhere to say so and was placed on any day.
DepartmentConfig _weekdayDepartment({Set<int>? days}) => DepartmentConfig(
      id: 'dept-weekdays',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {for (var day = 1; day <= 7; day++) day: ['D']},
      shiftCodes: [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day'),
      ],
      doctors: [
        // Four Sundays in February 2027: 7, 14, 21, 28.
        Doctor(
            id: 'doc-sunday',
            name: 'Dr Sunday',
            targetShifts: 4,
            allowedWeekdays: days ?? const {7}),
        Doctor(id: 'doc-all', name: 'Dr All', targetShifts: 20),
      ],
    );

String _drawn(MonthSchedule schedule) {
  final keys = schedule.days.keys.toList()..sort();
  return [
    for (final key in keys)
      '$key:${(schedule.days[key] ?? const []).map((s) => '${s.code}/${s.doctorId}').join(',')}'
  ].join('|');
}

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

  test('a doctor allowed one weekday is never placed on another', () {
    final schedule =
        RosterEngine(_weekdayDepartment(), seed: 202702).generate(2027, 2);
    final his = _hisShifts(schedule, 'doc-sunday');
    expect(his, isNotEmpty,
        reason: 'he works his own day, so the assertion below is about '
            'placement and not about a month he sat out');
    for (final shift in his) {
      expect(DateTime.parse(shift.key).weekday, 7,
          reason: '${shift.key} is not one of the days his row allows');
    }
  });

  test('an empty set of days and all seven days build the same month', () {
    final empty =
        RosterEngine(_weekdayDepartment(days: const {}), seed: 202702)
            .generate(2027, 2);
    final all = RosterEngine(
            _weekdayDepartment(days: const {1, 2, 3, 4, 5, 6, 7}),
            seed: 202702)
        .generate(2027, 2);
    expect(_drawn(all), _drawn(empty),
        reason: 'empty means every day, exactly as an empty allowedCodes means '
            'every code: a row saved before this field existed cannot move');
  });

  test('the days survive the file, and an old row loads as every day', () {
    const row = Doctor(
        id: 'd', name: 'D', targetShifts: 5, allowedWeekdays: {1, 3, 5});
    final back = Doctor.fromJson(row.toJson());
    expect(back.allowedWeekdays, {1, 3, 5});

    // A row written before the field existed: no key at all.
    final old = Doctor.fromJson(const <String, dynamic>{
      'id': 'd',
      'name': 'D',
      'targetShifts': 5,
      'allowedCodes': <String>[],
      'preferredCodes': <String>[],
      'unavailableDates': <String>[],
      'worksWeekends': true,
      'pins': <dynamic>[],
    });
    expect(old.allowedWeekdays, isEmpty);
    for (var day = 1; day <= 7; day++) {
      expect(old.worksOn(day, const [6, 7]), isTrue);
    }
    expect(back.worksOn(2, const [6, 7]), isFalse);
    expect(back.worksOn(3, const [6, 7]), isTrue);
    expect(back.worksOn(6, const [6, 7]), isFalse,
        reason: 'his days are an allow-list: Saturday is not on it');

    // And the department's weekend still stands on its own, for the row that
    // never set its own days: the two conditions are read together, not one
    // instead of the other.
    const noWeekends =
        Doctor(id: 'w', name: 'W', targetShifts: 5, worksWeekends: false);
    expect(noWeekends.worksOn(6, const [6, 7]), isFalse);
    expect(noWeekends.worksOn(1, const [6, 7]), isTrue);
  });
}
