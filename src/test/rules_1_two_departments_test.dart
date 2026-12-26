// Rule 1: the app's rules hold for any department. Every value a department
// owns is a setting, never a figure written into the code.
//
// The only assertion that fails when that stops being true is a second
// department. One department proves the month; two that share no code, no
// cover, no weekend and no doctor prove the month was built from the settings
// rather than from a figure baked into the program. Each test builds both and
// then reads each month against its own department only.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

const int _year = 2027;
const int _month = 2;

/// February 2027 is twenty-eight days, so each month's arithmetic is easy to
/// read: two posts a day is 56, one post a day is 28.
DepartmentConfig _first() => const DepartmentConfig(
      id: 'dept-first',
      name: 'Emergency Department',
      hospital: 'First Hospital',
      headName: 'Dr One',
      weekendDays: [6, 7],
      coverage: {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
      ],
    );

/// Shares nothing with the first: other codes, other lengths, another weekend,
/// one post a day instead of two, and doctors of its own.
DepartmentConfig _second() => const DepartmentConfig(
      id: 'dept-second',
      name: 'Medical Assessment Unit',
      hospital: 'Second Hospital',
      headName: 'Dr Three',
      weekendDays: [5, 6],
      coverage: {
        1: ['X'],
        2: ['X'],
        3: ['X'],
        4: ['X'],
        5: ['X'],
        6: ['X'],
        7: ['X'],
      },
      shiftCodes: [
        ShiftCode(code: 'X', startMin: 8 * 60, endMin: 16 * 60),
        ShiftCode(code: 'Y', startMin: 20 * 60, endMin: 4 * 60, night: true),
      ],
      doctors: [
        Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        Doctor(id: 'doc-five', name: 'Dr Five', targetShifts: 14),
      ],
    );

void main() {
  test('each department gets the month its own settings ask for', () {
    final first = RosterEngine(_first(), seed: 202702).generate(_year, _month);
    final second = RosterEngine(_second(), seed: 202702).generate(_year, _month);

    final firstCodes = <String>{};
    final secondCodes = <String>{};
    for (final slots in first.days.values) {
      for (final slot in slots) {
        firstCodes.add(slot.code);
      }
    }
    for (final slots in second.days.values) {
      for (final slot in slots) {
        secondCodes.add(slot.code);
      }
    }

    expect(firstCodes.difference({'A', 'B*'}), isEmpty,
        reason: "the first department's month carries only its own codes");
    expect(secondCodes.difference({'X', 'Y'}), isEmpty,
        reason: "the second department's month carries only its own codes, so "
            'no code of the first leaked into it');

    // The cover each day asks for is the department's own: two posts a day
    // against one. A month built from a figure written into the program would
    // give both departments the same number of posts.
    for (final entry in first.days.entries) {
      expect(entry.value.length, 2,
          reason: 'the first department asks for two posts on ${entry.key}');
    }
    for (final entry in second.days.entries) {
      expect(entry.value.length, 1,
          reason: 'the second department asks for one post on ${entry.key}');
    }

    expect(first.report.capacity, 56,
        reason: "the first department's own numbers: 28 and 28");
    expect(second.report.capacity, 28,
        reason: "the second department's own numbers: 14 and 14");
  });

  test('a department built after another is not handed its doctors', () {
    // Order matters to nothing but the app's memory: build the second first,
    // then the first, and each month must still hold only its own doctors.
    final second = RosterEngine(_second(), seed: 202702).generate(_year, _month);
    final first = RosterEngine(_first(), seed: 202702).generate(_year, _month);

    Set<String> namesIn(MonthSchedule s) => {
          for (final slots in s.days.values)
            for (final slot in slots)
              if (slot.doctorId != null) slot.doctorId!,
        };

    expect(namesIn(first).intersection(namesIn(second)), isEmpty,
        reason: 'the two departments share no doctor, and a month built after '
            'another must not be handed its people');
    expect(namesIn(second).difference({'doc-four', 'doc-five'}), isEmpty);
    expect(namesIn(first).difference({'doc-one', 'doc-two'}), isEmpty);
  });
}
