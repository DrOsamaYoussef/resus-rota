// Rule 19: each shift code is a record. A code's label, its start and end times
// and its properties are data that can be changed, added or renamed from the
// panel; nothing about a code is a constant in the code.
//
// The assertion that fails if a code were built into the program: invent codes
// the app has never seen - other names, other times, other kinds - and require
// the month to carry them, and require their hours to be worked out from their
// own times rather than from anything else.
//
// The past-midnight case is in here on purpose. A code from 19:00 to 03:00 is
// eight hours, and a duration worked out as "end minus start" gives minus
// sixteen. It is the same arithmetic the whole app leans on, so it is asserted
// where the code's record is asserted.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Codes nothing in the app has ever heard of: a two-letter name, a long
/// evening, a teaching shift with no hours, and a supervision shift.
DepartmentConfig _invented() => const DepartmentConfig(
      id: 'dept-invented',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['QQ', 'ZZ'],
        2: ['QQ', 'ZZ'],
        3: ['QQ', 'ZZ'],
        4: ['QQ', 'ZZ'],
        5: ['QQ', 'ZZ'],
        6: ['QQ', 'ZZ'],
        7: ['QQ', 'ZZ'],
      },
      shiftCodes: [
        ShiftCode(code: 'QQ', startMin: 6 * 60, endMin: 14 * 60, label: 'Early'),
        ShiftCode(
            code: 'ZZ',
            label: 'Long evening',
            startMin: 19 * 60,
            endMin: 3 * 60,
            night: true),
        ShiftCode(
            code: 'TEACH',
            label: 'Teaching',
            startMin: 9 * 60,
            endMin: 11 * 60,
            noHours: true,
            kind: 'educational'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
      ],
    );

void main() {
  test('a code the app has never seen is carried by the month', () {
    final schedule = RosterEngine(_invented(), seed: 202702).generate(2027, 2);

    final codes = <String>{};
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        codes.add(slot.code);
      }
    }
    expect(codes.contains('QQ'), isTrue,
        reason: 'the cover asks for QQ, so the month carries QQ: a code is a '
            'record, not a name the program knows');
    expect(codes.contains('ZZ'), isTrue);
    expect(codes.difference({'QQ', 'ZZ'}), isEmpty);
  });

  test('a code\'s hours come from its own times, past midnight included', () {
    final config = _invented();
    final early = config.shiftByCode('QQ')!;
    final evening = config.shiftByCode('ZZ')!;

    expect(early.durationMinutes, 8 * 60);
    expect(evening.durationMinutes, 8 * 60,
        reason: '19:00 to 03:00 is eight hours, not minus sixteen: the code '
            'carries the times and the hours are worked out from them');
    expect(config.isNightShift('ZZ'), isTrue,
        reason: "the department's night definition, read from its own settings "
            "and the code's start, says which family it belongs to");
    expect(config.isNightShift('QQ'), isFalse);
  });

  test('a code\'s properties are the record\'s, and nothing else', () {
    final config = _invented();
    final teaching = config.shiftByCode('TEACH')!;

    expect(teaching.noHours, isTrue,
        reason: 'a teaching shift carries no hours, and the flag says so');
    expect(teaching.kind, 'educational');
    expect(teaching.isClinical, isFalse,
        reason: 'only a clinical shift covers a day, and the kind is data');
    expect(teaching.label, 'Teaching',
        reason: 'the label is what a head reads on the sheet');
  });

  test('renaming a code renames it in the month, with the times unchanged', () {
    // The same department with the same times under other names: if the month
    // follows the name, the name is data. If it did not, the grid would still
    // say QQ and the panel would be a decoration.
    const renamed = DepartmentConfig(
      id: 'dept-invented',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['AA', 'BB'],
        2: ['AA', 'BB'],
        3: ['AA', 'BB'],
        4: ['AA', 'BB'],
        5: ['AA', 'BB'],
        6: ['AA', 'BB'],
        7: ['AA', 'BB'],
      },
      shiftCodes: [
        ShiftCode(code: 'AA', startMin: 6 * 60, endMin: 14 * 60, label: 'Early'),
        ShiftCode(
            code: 'BB',
            label: 'Long evening',
            startMin: 19 * 60,
            endMin: 3 * 60,
            night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
      ],
    );

    final schedule = RosterEngine(renamed, seed: 202702).generate(2027, 2);
    final codes = <String>{};
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        codes.add(slot.code);
      }
    }
    expect(codes.difference({'AA', 'BB'}), isEmpty);
    expect(codes.contains('QQ'), isFalse,
        reason: 'the old name does not survive a rename: nothing in the program '
            'still knows it');
  });
}
