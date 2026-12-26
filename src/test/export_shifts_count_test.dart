// A code that carries no hours counts in the doctor's own Shifts column and not
// in the day's headcount.
//
// His word, 26 December 2026: «ايوه صح» - the no-hours code counts in the
// doctor's Shifts column, and the doctors holding it are not in the day's
// number. Before this test nothing said which of the two was meant, and the
// printed sheet had no headcount row at all.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'S', startMin: 0, endMin: 0, noHours: true),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
      ],
    );

/// One doctor, one code every day: A on the even days, S on the odd ones. So
/// sixteen shifts and fifteen no-hours days, and the two counts cannot agree by
/// accident.
MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    days['2026-12-${d.toString().padLeft(2, '0')}'] = [
      Slot(code: d.isEven ? 'A' : 'S', doctorId: 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 15),
    terms: const MonthTerms(numbers: {'doc-alpha': 14}),
    solverVersion: 'test',
  );
}

String _sheet() {
  final config = _department();
  return Exporter.html(config, _month(),
      labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
      paperSize: 'A4');
}

String _row(String sheet, String cls) {
  final start = sheet.indexOf('<tr class="$cls"');
  expect(start, greaterThan(-1), reason: 'the sheet carries a "$cls" row');
  return sheet.substring(start, sheet.indexOf('</tr>', start));
}

void main() {
  test('the Shifts column counts every code, the no-hours one included', () {
    expect(_sheet(), contains('<td class="tot">31</td>'),
        reason: 'the doctor holds 31 codes - 16 A and 15 S - and the Shifts '
            'column is his own count, so it says 31');
  });

  test('the on-duty row leaves the no-hours code out', () {
    final od = _row(_sheet(), 'od');
    expect(RegExp(r'>1</td>').allMatches(od).length, 16,
        reason: 'the sixteen even days carry A, so one doctor is on duty');
    expect(RegExp(r'>0</td>').allMatches(od).length, 15,
        reason: 'the fifteen odd days carry S, which has no hours, so nobody '
            'is counted on them');
  });

  test('the no-hours code prints in its own ink', () {
    expect(_sheet(), contains(Exporter.inkNoHours),
        reason: 'S prints in the muted ink, so the letter says what the code '
            'is without a fill behind it');
  });

  test('the sheet carries no covered row', () {
    final sheet = _sheet();
    expect(sheet.contains('class="cover"'), isFalse);
    expect(sheet.contains('<tfoot'), isFalse,
        reason: 'the covered row is off the printed sheet and nothing took its '
            'place in a footer');
  });
}
